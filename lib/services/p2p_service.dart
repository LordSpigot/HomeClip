import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nsd/nsd.dart';

import '../models/clip_item.dart';
import '../models/hlc.dart';
import '../models/peer.dart';
import 'frame_io.dart';
import 'secure_codec.dart';
import 'storage_service.dart';
import 'settings_service.dart';

class P2PService {
  P2PService({
    required this.settings,
    required this.storage,
    required this.clock,
    required this.onChanged,
  }) : codec = SecureCodec(settings.networkKey);

  static const protocolVersion = '4';
  static const serviceType = '_homeclip._tcp';
  static const fixedPort = 45873;
  static const chunkSize = 192 * 1024;

  /// Safety-net interval for a full metadata sync while in the foreground.
  /// Changes are pushed immediately via 'poke'; this only catches misses.
  static const maintenanceInterval = Duration(seconds: 45);

  final AppSettings settings;
  final StorageService storage;
  final HybridLogicalClock clock;
  final VoidCallback onChanged;
  final SecureCodec codec;

  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSub;
  Registration? _registration;
  Discovery? _discovery;
  Timer? _maintenanceTimer;
  Future<void>? _startFuture;

  bool _started = false;
  bool _syncing = false;
  bool _discovering = false;
  bool _stopping = false;
  bool _paused = false;
  bool _serverClosed = false;
  bool _resyncRequested = false;
  final Map<String, Future<void>> _downloading = {};

  final Set<String> _manualTargets = {};
  final Set<String> _connecting = {};
  final Map<String, int> _failedConnections = {};
  final Map<String, PeerEndpoint> _peers = {};
  final Map<String, String> _serviceToDevice = {};
  final Map<String, DateTime> _lastServiceAttempt = {};

  int servicesFound = 0;
  int servicesLost = 0;
  int servicesIgnored = 0;
  int handshakeSucceeded = 0;
  int handshakeFailed = 0;
  int syncSucceeded = 0;
  int syncFailed = 0;
  String? registrationError;
  String? discoveryError;

  List<String> localAddresses = [];
  String status = 'Noch nicht gestartet';

  int get localPort => _server?.port ?? 0;
  bool get scanning => _discovering;
  bool get syncing => _syncing;
  bool get started => _started;
  List<PeerEndpoint> get peers => _peers.values.toList(growable: false);

  String get _roomPrefix => 'hc-${settings.roomHash.substring(0, 8)}-';
  String get _serviceName {
    final compact = settings.deviceId.replaceAll('-', '');
    final tail = compact.length >= 8 ? compact.substring(0, 8) : compact;
    return '$_roomPrefix$tail';
  }

  String get diagnosticSummary {
    final registrationState = _registration == null
        ? 'Dienst nicht veröffentlicht'
        : 'Dienst veröffentlicht';
    final discoveryState = _discovery == null
        ? 'DNS-SD nicht aktiv'
        : 'DNS-SD aktiv';
    final errors = <String>[
      if (registrationError != null) 'Registrierung: $registrationError',
      if (discoveryError != null) 'Suche: $discoveryError',
    ];
    final suffix = errors.isEmpty ? '' : ' · ${errors.join(' · ')}';
    return '$registrationState · $discoveryState · Dienste gefunden '
        '$servicesFound / verloren $servicesLost / ignoriert $servicesIgnored '
        '· Handshakes $handshakeSucceeded erfolgreich / $handshakeFailed fehlgeschlagen '
        '· Sync $syncSucceeded erfolgreich / $syncFailed fehlgeschlagen$suffix';
  }

  void seedManualTargets(Iterable<String> targets) {
    _manualTargets.addAll(targets.where((value) => value.trim().isNotEmpty));
  }

  Future<void> start() {
    if (_started) return Future<void>.value();
    final running = _startFuture;
    if (running != null) return running;

    final future = _startInternal();
    _startFuture = future;
    return future;
  }

  Future<void> _startInternal() async {
    status = 'Starte HomeClip-Netzwerk …';
    onChanged();

    try {
      _server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        fixedPort,
        shared: false,
      ).timeout(const Duration(seconds: 4));
      _listenServer();

      await _loadLocalAddresses();
      _started = true;
      _updateStatus();
      onChanged();

      // DNS-SD/Bonjour is started only after the Flutter UI is visible. On
      // iOS this is the user-visible Local Network permission trigger.
      await _ensureNsdStarted();
      unawaited(_refreshManualTargets());
      unawaited(syncNow());

      _startMaintenance();
    } on SocketException catch (e) {
      await _cleanup();
      _startFuture = null;
      throw StateError(
        'TCP-Port $fixedPort konnte nicht geöffnet werden: ${e.message}. '
        'Prüfe, ob bereits eine andere HomeClip-Instanz läuft.',
      );
    } catch (e) {
      await _cleanup();
      _startFuture = null;
      rethrow;
    }
  }

  void _listenServer() {
    _serverClosed = false;
    _serverSub = _server!.listen(
      (socket) => unawaited(_handleSocket(socket)),
      onError: (Object e) {
        discoveryError = 'TCP-Server: $e';
        _serverClosed = true;
        onChanged();
      },
      // iOS reclaims listening sockets of suspended apps. Remember that, so
      // the server is bound again when the app returns to the foreground.
      onDone: () => _serverClosed = true,
    );
  }

  void _startMaintenance() {
    _maintenanceTimer?.cancel();
    _maintenanceTimer = Timer.periodic(maintenanceInterval, (_) {
      if (_paused) return;
      unawaited(_refreshManualTargets());
      unawaited(syncNow());
    });
  }

  /// Rebinds TCP 45873 if the OS closed the listening socket (iOS/Android
  /// after suspension, Windows after a network adapter reset).
  Future<void> _ensureServer() async {
    if (!_serverClosed || _stopping) return;
    try {
      await _serverSub?.cancel();
    } catch (_) {}
    try {
      await _server?.close();
    } catch (_) {}
    try {
      _server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        fixedPort,
        shared: false,
      ).timeout(const Duration(seconds: 4));
      _listenServer();
      discoveryError = null;
    } catch (e) {
      _server = null;
      _serverSub = null;
      discoveryError = 'TCP-Server konnte nicht neu gestartet werden: $e';
    }
    onChanged();
  }

  /// App went to the background (mobile) – stop periodic network work so
  /// HomeClip does not wake the radio every few seconds and drain battery.
  void pauseForBackground() {
    if (!_started || _paused) return;
    _paused = true;
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
  }

  Future<void> _ensureNsdStarted() async {
    if (_stopping) return;

    if (_registration == null) {
      try {
        _registration = await register(
          Service(
            name: _serviceName,
            type: serviceType,
            port: fixedPort,
          ),
        ).timeout(const Duration(seconds: 8));
        registrationError = null;
      } on TimeoutException {
        registrationError = 'Zeitüberschreitung beim Veröffentlichen';
      } catch (e) {
        registrationError = '$e';
      }
      onChanged();
    }

    if (_discovery == null) {
      try {
        final discovery = await startDiscovery(
          serviceType,
          autoResolve: true,
          ipLookupType: IpLookupType.any,
        ).timeout(const Duration(seconds: 8));
        discovery.addServiceListener(_onServiceEvent);
        _discovery = discovery;
        discoveryError = null;

        for (final service in discovery.services) {
          unawaited(_handleFoundService(service));
        }
      } on TimeoutException {
        discoveryError = 'Zeitüberschreitung beim Start der DNS-SD-Suche';
      } catch (e) {
        discoveryError = '$e';
      }
      onChanged();
    }

    _updateStatus();
    onChanged();
  }

  void _onServiceEvent(Service service, ServiceStatus serviceStatus) {
    if (_stopping) return;
    if (serviceStatus == ServiceStatus.found) {
      servicesFound++;
      unawaited(_handleFoundService(service));
    } else if (serviceStatus == ServiceStatus.lost) {
      servicesLost++;
      final name = service.name;
      if (name != null) {
        final deviceId = _serviceToDevice.remove(name);
        if (deviceId != null) {
          _peers.remove(deviceId);
          _updateStatus();
        }
      }
      onChanged();
    }
  }

  Future<void> _handleFoundService(Service service) async {
    final String? name = service.name;
    final String? host = service.host;
    final int? port = service.port;
    if (name == null ||
        !name.startsWith(_roomPrefix) ||
        name.startsWith(_serviceName) ||
        host == null ||
        host.isEmpty ||
        port == null ||
        port < 1 ||
        port > 65535) {
      servicesIgnored++;
      onChanged();
      return;
    }

    final now = DateTime.now();
    final last = _lastServiceAttempt[name];
    if (last != null && now.difference(last).inSeconds < 5) return;
    _lastServiceAttempt[name] = now;

    try {
      final result = await _connectHost(
        host: host,
        port: port,
        remember: false,
        connectTimeout: const Duration(seconds: 3),
        requestTimeout: const Duration(seconds: 4),
        syncAfterConnect: true,
        quiet: true,
      );
      if (result.deviceId != null) {
        _serviceToDevice[name] = result.deviceId!;
      }
    } catch (_) {
      // Discovery remains active. A later service callback/manual refresh can
      // retry without blocking the UI or scanning the whole subnet.
    }
  }

  Future<void> _loadLocalAddresses() async {
    final addresses = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      ).timeout(const Duration(seconds: 5));
      for (final network in interfaces) {
        for (final address in network.addresses) {
          if (_isPrivateIPv4(address.address)) addresses.add(address.address);
        }
      }
    } catch (_) {
      // Hostname fallback below.
    }

    if (addresses.isEmpty) {
      try {
        final fallback = await InternetAddress.lookup(
          Platform.localHostname,
          type: InternetAddressType.IPv4,
        ).timeout(const Duration(seconds: 3));
        for (final address in fallback) {
          if (_isPrivateIPv4(address.address)) addresses.add(address.address);
        }
      } catch (_) {}
    }

    localAddresses = addresses.toList(growable: false)..sort();
    onChanged();
  }

  static bool _isPrivateIPv4(String address) {
    final ip = InternetAddress.tryParse(address);
    if (ip == null || ip.type != InternetAddressType.IPv4) return false;
    final bytes = ip.rawAddress;
    return bytes[0] == 10 ||
        (bytes[0] == 192 && bytes[1] == 168) ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31);
  }

  Future<String> discoverNow() async {
    if (_discovering) return 'Gerätesuche läuft bereits.';
    _discovering = true;
    status = 'Prüfe HomeClip-Dienste …';
    onChanged();
    try {
      await _ensureNsdStarted();
      final discovery = _discovery;
      if (discovery != null) {
        for (final service in discovery.services) {
          await _handleFoundService(service);
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      _updateStatus();
      if (_peers.isNotEmpty) unawaited(syncNow());
      if (_discovery == null) {
        return 'DNS-SD konnte nicht gestartet werden. Direktverbindung per IP '
            'bleibt möglich. ${discoveryError ?? ''}'.trim();
      }
      return _peers.isEmpty
          ? 'DNS-SD ist aktiv. Noch kein passendes HomeClip-Gerät verbunden.'
          : '${_peers.length} HomeClip-Gerät(e) verbunden.';
    } finally {
      _discovering = false;
      onChanged();
    }
  }

  Future<void> refreshAfterResume() async {
    if (!_started || _stopping) return;
    final wasPaused = _paused;
    _paused = false;
    if (_maintenanceTimer == null) _startMaintenance();
    await _ensureServer();
    if (wasPaused) {
      // Addresses may have changed (other Wi-Fi, DHCP renewal).
      await _loadLocalAddresses();
    }
    await _ensureNsdStarted();
    unawaited(_refreshManualTargets());
    unawaited(syncNow());
  }

  Future<String> connectDirect(String input) async {
    final endpoint = input.trim().replaceFirst(RegExp(r'^homeclip://'), '');
    final pieces = endpoint.split(':');
    if (pieces.isEmpty || pieces.length > 2 || !_isPrivateIPv4(pieces.first)) {
      throw const FormatException(
        'Bitte eine private LAN-IP eingeben, z. B. 192.168.178.20:45873',
      );
    }
    final port = pieces.length == 2 ? int.tryParse(pieces[1]) : fixedPort;
    if (port == null || port < 1 || port > 65535) {
      throw const FormatException('Ungültiger TCP-Port.');
    }
    final result = await _connectHost(
      host: pieces.first,
      port: port,
      remember: true,
      connectTimeout: const Duration(seconds: 4),
      requestTimeout: const Duration(seconds: 6),
      syncAfterConnect: true,
      quiet: false,
    );
    return result.message;
  }

  Future<_ConnectResult> _connectHost({
    required String host,
    required int port,
    required bool remember,
    required Duration connectTimeout,
    required Duration requestTimeout,
    required bool syncAfterConnect,
    required bool quiet,
  }) async {
    final target = '$host:$port';
    if (!_connecting.add(target)) {
      return _ConnectResult('Verbindung zu $target läuft bereits.', null);
    }

    try {
      final provisional = PeerEndpoint(
        deviceId: target,
        name: target,
        host: host,
        port: port,
      );
      final reply = await _requestSingle(
        provisional,
        {
          't': 'hello',
          'v': protocolVersion,
          'device': settings.deviceId,
          'name': settings.deviceName,
          'port': fixedPort,
        },
        connectTimeout: connectTimeout,
        requestTimeout: requestTimeout,
      );

      if (reply['t'] != 'hello' || reply['v'] != protocolVersion) {
        throw StateError(
          'Gegenstelle antwortet nicht mit HomeClip-Protokoll v$protocolVersion.',
        );
      }
      final remoteId = reply['device'] as String?;
      final remoteName = reply['name'] as String?;
      final remotePort = (reply['port'] as num?)?.toInt() ?? port;
      if (remoteId == null || remoteId.isEmpty || remoteName == null) {
        throw StateError('Ungültige Antwort der Gegenstelle.');
      }
      if (remoteId == settings.deviceId) {
        throw StateError('Das ist dieses Gerät selbst.');
      }

      _peers[remoteId] = PeerEndpoint(
        deviceId: remoteId,
        name: remoteName,
        host: host,
        port: remotePort,
      );
      _failedConnections.remove(remoteId);
      handshakeSucceeded++;
      if (remember && _isPrivateIPv4(host)) _manualTargets.add('$host:$port');
      if (!quiet) status = 'Verbunden mit $remoteName';
      onChanged();
      if (syncAfterConnect) unawaited(syncNow());
      return _ConnectResult('Verbunden mit $remoteName ($target)', remoteId);
    } on SocketException catch (e) {
      handshakeFailed++;
      throw StateError('TCP $target nicht erreichbar: ${e.message}.');
    } on TimeoutException {
      handshakeFailed++;
      throw StateError('Zeitüberschreitung zu $target.');
    } catch (e) {
      handshakeFailed++;
      throw StateError(
        'HomeClip-Handshake mit $target fehlgeschlagen: $e. '
        'Prüfe, ob beide Geräte denselben Schlüssel verwenden.',
      );
    } finally {
      _connecting.remove(target);
      onChanged();
    }
  }

  Future<void> _refreshManualTargets() async {
    final targets = _manualTargets.toList(growable: false);
    for (final target in targets) {
      final pieces = target.split(':');
      if (pieces.isEmpty || !_isPrivateIPv4(pieces.first)) continue;
      final port = pieces.length > 1 ? int.tryParse(pieces[1]) : fixedPort;
      if (port == null) continue;
      try {
        await _connectHost(
          host: pieces.first,
          port: port,
          remember: false,
          connectTimeout: const Duration(seconds: 2),
          requestTimeout: const Duration(seconds: 3),
          syncAfterConnect: false,
          quiet: true,
        );
      } catch (_) {
        // Offline peers remain remembered for the next foreground/retry cycle.
      }
    }
  }

  Future<void> notifyPeers() async {
    // In parallel: one offline peer must not delay the others by its timeout.
    await Future.wait(peers.map((peer) async {
      try {
        await _requestSingle(
          peer,
          {
            't': 'poke',
            'device': settings.deviceId,
            'name': settings.deviceName,
            'port': fixedPort,
          },
          connectTimeout: const Duration(seconds: 2),
          requestTimeout: const Duration(seconds: 3),
        );
      } catch (_) {}
    }));
  }

  void _updateStatus() {
    if (!_started && _server == null) {
      status = 'Noch nicht gestartet';
    } else if (_peers.isEmpty) {
      status = _discovery == null
          ? 'LAN aktiv · TCP $fixedPort · DNS-SD nicht verfügbar'
          : 'LAN aktiv · DNS-SD aktiv · warte auf HomeClip-Geräte';
    } else {
      status = 'Masterlos verbunden mit ${_peers.length} Gerät(en)';
    }
  }

  Future<void> syncNow() async {
    // A run without known peers does no network work and must not flash the
    // sync indicator or rebuild the app twice just to iterate an empty list.
    if (!_started || _peers.isEmpty) return;
    if (_syncing) {
      // Remember the request instead of dropping it: a change that arrives
      // while a run is in progress is synced right after it.
      _resyncRequested = true;
      return;
    }
    _syncing = true;
    _resyncRequested = false;
    onChanged();
    try {
      for (final peer in peers) {
        try {
          await _syncPeer(peer).timeout(const Duration(seconds: 12));
          _failedConnections.remove(peer.deviceId);
          syncSucceeded++;
        } catch (_) {
          syncFailed++;
          final failures = (_failedConnections[peer.deviceId] ?? 0) + 1;
          _failedConnections[peer.deviceId] = failures;
          if (failures >= 3) {
            _peers.remove(peer.deviceId);
            _updateStatus();
            onChanged();
          }
        }
      }
    } finally {
      _syncing = false;
      onChanged();
    }
    if (_resyncRequested && !_stopping) {
      _resyncRequested = false;
      unawaited(syncNow());
    }
  }

  Future<void> _syncPeer(PeerEndpoint peer) async {
    final response = await _requestSingle(
      peer,
      {
        't': 'sync',
        'device': settings.deviceId,
        'name': settings.deviceName,
        'port': fixedPort,
        'items': storage.allItems.map((item) => item.toNetworkJson()).toList(),
      },
      requestTimeout: const Duration(seconds: 10),
    );
    if (response['t'] != 'sync') return;
    final entries = response['items'] as List<dynamic>? ?? const [];
    final result = await _mergeRemoteEntries(entries);
    // Not awaited: a large auto-download used to run inside the 12 s sync
    // timeout, count as a failed sync and, after three runs, drop the peer.
    if (result.downloads.isNotEmpty) {
      unawaited(_autoDownload(result.downloads, peer));
    }
  }

  /// Merges a remote metadata list. Returns whether local state changed and
  /// which payloads should be fetched automatically from that peer.
  Future<_MergeResult> _mergeRemoteEntries(List<dynamic> entries) async {
    final remoteItems = <ClipItem>[];
    final hasPayload = <String, bool>{};

    for (final raw in entries) {
      final map = Map<String, dynamic>.from(raw as Map);
      final remoteHasPayload = map.remove('hasPayload') == true;
      final remote = ClipItem.fromJson(map);
      clock.observeEncoded(remote.revisionHlc);
      remoteItems.add(remote);
      hasPayload[remote.id] = remoteHasPayload;
    }

    final changed = await storage.mergeRemoteBatch(remoteItems);
    if (changed.isNotEmpty) onChanged();

    final downloads = <String>[];
    for (final remote in remoteItems) {
      final local = storage.byId(remote.id);
      if (local == null || local.isDeleted || local.isText) continue;
      if (!local.hasLocalPayload &&
          hasPayload[remote.id] == true &&
          local.sizeBytes <= settings.autoDownloadBytes &&
          !_downloading.containsKey(remote.id)) {
        downloads.add(remote.id);
      }
    }
    return _MergeResult(changed: changed.isNotEmpty, downloads: downloads);
  }

  Future<void> _autoDownload(List<String> ids, PeerEndpoint peer) async {
    for (final id in ids) {
      if (_stopping) return;
      try {
        await download(id, preferredPeer: peer);
      } catch (_) {
        // Metadata remains available; payload can be downloaded later.
      }
    }
  }

  Future<void> download(String id, {PeerEndpoint? preferredPeer}) {
    // A manual "Laden" while the same file is already being fetched
    // automatically waits for that transfer instead of starting a second one.
    final running = _downloading[id];
    if (running != null) return running;
    final future = _downloadAny(id, preferredPeer: preferredPeer)
        .whenComplete(() => _downloading.remove(id));
    _downloading[id] = future;
    return future;
  }

  Future<void> _downloadAny(String id, {PeerEndpoint? preferredPeer}) async {
    final candidates = <PeerEndpoint>[
      if (preferredPeer != null) preferredPeer,
      ...peers.where((peer) => peer.deviceId != preferredPeer?.deviceId),
    ];
    for (final peer in candidates) {
      try {
        final ok = await _downloadFromPeer(peer, id)
            .timeout(const Duration(minutes: 30));
        if (ok) {
          onChanged();
          return;
        }
      } catch (_) {
        // Try another equal peer. No device is authoritative/master.
      }
    }
    throw StateError('Datei ist derzeit auf keinem erreichbaren Gerät verfügbar.');
  }

  Future<bool> _downloadFromPeer(PeerEndpoint peer, String id) async {
    final socket = await Socket.connect(
      peer.host,
      peer.port,
      timeout: const Duration(seconds: 4),
    );
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    final chunks = StreamController<List<int>>();
    final metaReady = Completer<ClipItem?>();
    final done = Completer<bool>();
    Timer? idle;

    // Ends the transfer exactly once. 0.6 awaited chunks.close() here, which
    // never completes while nobody listens (e.g. 'missing'), so a missing
    // file blocked the download for ten minutes. A dropped connection also
    // used to count as success and kept a truncated file.
    void finish(bool ok, [Object? error]) {
      idle?.cancel();
      if (!metaReady.isCompleted) metaReady.complete(null);
      if (!chunks.isClosed) {
        if (!ok) chunks.addError(error ?? StateError('Übertragung abgebrochen'));
        unawaited(chunks.close());
      }
      if (!done.isCompleted) done.complete(ok);
    }

    void touch() {
      idle?.cancel();
      idle = Timer(const Duration(seconds: 30), () {
        finish(false, StateError('Gegenstelle sendet seit 30 s keine Daten.'));
      });
    }

    final subscription = reader.frames.listen(
      (frame) {
        touch();
        switch (frame['t']) {
          case 'file_meta':
            final item = ClipItem.fromJson(
              Map<String, dynamic>.from(frame['item'] as Map),
            );
            clock.observeEncoded(item.revisionHlc);
            if (!metaReady.isCompleted) metaReady.complete(item);
          case 'chunk':
            if (!chunks.isClosed) {
              chunks.add(base64Decode(frame['data'] as String));
            }
          case 'done':
            finish(true);
          case 'missing':
            finish(false, StateError('Datei fehlt auf ${peer.name}.'));
          case 'error':
            finish(
              false,
              StateError(frame['message'] as String? ?? 'Peer error'),
            );
        }
      },
      onError: (Object e, StackTrace st) => finish(false, e),
      onDone: () => finish(
        false,
        StateError('Verbindung vor Ende der Übertragung getrennt.'),
      ),
    );

    try {
      touch();
      await writer.send({'t': 'get', 'id': id});
      final metadata = await metaReady.future;
      if (metadata == null) return false;
      // Attach the error handler right away, so a failing disk write is
      // never reported as an uncaught error while the transfer still runs.
      final writeError = storage
          .writePayload(metadata, chunks.stream)
          .then<Object?>((_) => null, onError: (Object e) => e);
      final ok = await done.future;
      final error = await writeError;
      return ok && error == null;
    } finally {
      idle?.cancel();
      await subscription.cancel();
      socket.destroy();
    }
  }

  Future<Map<String, dynamic>> _requestSingle(
    PeerEndpoint peer,
    Map<String, dynamic> request, {
    Duration connectTimeout = const Duration(seconds: 4),
    Duration requestTimeout = const Duration(seconds: 6),
  }) async {
    final socket = await Socket.connect(
      peer.host,
      peer.port,
      timeout: connectTimeout,
    );
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    final completer = Completer<Map<String, dynamic>>();
    late final StreamSubscription<Map<String, dynamic>> sub;
    sub = reader.frames.listen(
      (frame) {
        if (!completer.isCompleted) completer.complete(frame);
      },
      onError: (Object e, StackTrace st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(StateError('Peer disconnected'));
        }
      },
    );

    try {
      await writer.send(request);
      return await completer.future.timeout(requestTimeout);
    } finally {
      await sub.cancel();
      socket.destroy();
    }
  }

  void _registerInboundPeer(Socket socket, Map<String, dynamic> request) {
    final remoteId = request['device'] as String?;
    final remoteName = request['name'] as String?;
    final remotePort = (request['port'] as num?)?.toInt() ?? fixedPort;
    if (remoteId == null ||
        remoteId.isEmpty ||
        remoteId == settings.deviceId ||
        remoteName == null ||
        remotePort < 1 ||
        remotePort > 65535) {
      return;
    }
    final remoteHost = socket.remoteAddress.address;
    _peers[remoteId] = PeerEndpoint(
      deviceId: remoteId,
      name: remoteName,
      host: remoteHost,
      port: remotePort,
    );
    _failedConnections.remove(remoteId);
    _updateStatus();
    onChanged();
  }

  Future<void> _handleSocket(Socket socket) async {
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    try {
      final request = await reader.frames.first.timeout(
        const Duration(seconds: 6),
      );
      switch (request['t']) {
        case 'hello':
          if (request['v'] != protocolVersion) {
            await writer.send({
              't': 'error',
              'message': 'Protocol mismatch',
            });
            break;
          }
          _registerInboundPeer(socket, request);
          await writer.send({
            't': 'hello',
            'v': protocolVersion,
            'device': settings.deviceId,
            'name': settings.deviceName,
            'port': fixedPort,
          });
          unawaited(syncNow());
          break;
        case 'sync':
          _registerInboundPeer(socket, request);
          final entries = request['items'] as List<dynamic>? ?? const [];
          final result = await _mergeRemoteEntries(entries);
          await writer.send({
            't': 'sync',
            'items': storage.allItems
                .map((item) => item.toNetworkJson())
                .toList(),
          });
          // The reply already carries our complete state to the requester.
          // 0.6 answered every inbound sync with a sync of its own, so two
          // devices kept syncing each other in an endless ping-pong (constant
          // CPU, network and battery load). Only propagate real changes to
          // the other peers, and fetch new payloads from the sender directly.
          if (result.changed) unawaited(syncNow());
          final sender = _peers[request['device']];
          if (sender != null && result.downloads.isNotEmpty) {
            unawaited(_autoDownload(result.downloads, sender));
          }
          break;
        case 'poke':
          _registerInboundPeer(socket, request);
          await writer.send({'t': 'ok'});
          unawaited(syncNow());
          break;
        case 'get':
          final id = request['id'] as String?;
          final item = id == null ? null : storage.byId(id);
          final path = item == null ? null : storage.payloadPath(item);
          if (item == null ||
              item.isDeleted ||
              item.isText ||
              path == null ||
              !await File(path).exists()) {
            await writer.send({'t': 'missing'});
            break;
          }
          await writer.send({
            't': 'file_meta',
            'item': item.toJson(includeLocal: false),
          });
          // Read full chunks instead of the 64 KB pieces of openRead(): fewer,
          // larger frames mean less per-frame crypto/isolate overhead.
          final file = await File(path).open();
          try {
            var sequence = 0;
            while (true) {
              final bytes = await file.read(chunkSize);
              if (bytes.isEmpty) break;
              await writer.send({
                't': 'chunk',
                'seq': sequence++,
                'data': base64Encode(bytes),
              });
            }
          } finally {
            await file.close();
          }
          await writer.send({'t': 'done'});
          break;
        default:
          await writer.send({'t': 'error', 'message': 'Unknown request'});
      }
    } catch (_) {
      // Wrong key, malformed request or disconnected peer: drop connection.
    } finally {
      socket.destroy();
    }
  }

  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
    await _cleanup();
    _peers.clear();
    _serviceToDevice.clear();
    _connecting.clear();
    _failedConnections.clear();
    _paused = false;
    _started = false;
    _startFuture = null;
    status = 'Gestoppt';
    _stopping = false;
    onChanged();
  }

  Future<void> _cleanup() async {
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) {
      try {
        await stopDiscovery(discovery).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    final registration = _registration;
    _registration = null;
    if (registration != null) {
      try {
        await unregister(registration).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    try {
      await _serverSub?.cancel();
    } catch (_) {}
    _serverSub = null;
    try {
      await _server?.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    _server = null;
  }
}

class _MergeResult {
  const _MergeResult({required this.changed, required this.downloads});
  final bool changed;
  final List<String> downloads;
}

class _ConnectResult {
  const _ConnectResult(this.message, this.deviceId);
  final String message;
  final String? deviceId;
}

typedef VoidCallback = void Function();
