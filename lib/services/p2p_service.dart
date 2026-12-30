import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:nsd/nsd.dart';

import '../models/battery_info.dart';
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
    required this.keys,
    this.batterySnapshot,
    this.onPeerBattery,
    this.onPeersRemembered,
  }) : codec = SecureCodec.withKeys(keys);

  /// Argon2-derived keys of the network key (see [NetworkKeys]).
  final NetworkKeys keys;

  /// This device's current battery, sent along with hello/sync/status.
  final BatteryInfo? Function()? batterySnapshot;

  /// A peer reported its battery (for low-battery warnings).
  final void Function(PeerEndpoint peer, BatteryInfo info)? onPeerBattery;

  /// Addresses of devices seen so far changed (0.15+), to be stored, so the
  /// next start / return from the background reconnects directly instead of
  /// waiting for Bonjour (which often takes long or misses an event).
  final void Function(Map<String, String> peers)? onPeersRemembered;

  /// Last battery report per peer device id.
  final Map<String, BatteryInfo> peerBattery = {};

  /// Peers running a HomeClip version without battery support.
  final Set<String> batteryUnsupported = {};

  /// Item ids that at least one other device reported as stored there
  /// (from sync answers or a confirmed push). Used to end the Android
  /// "keep serving" mode once every new file has arrived somewhere.
  final Set<String> deliveredIds = {};

  // ---- Delta sync state per peer device (memory only).
  // What of the peer's state we have merged: its epoch + change number.
  final Map<String, _Cursor> _theirCursor = {};
  // What of our state the peer has confirmed (only valid for our epoch).
  final Map<String, int> _ourAck = {};
  // Which entries the peer has the file of (complete after a full sync).
  final Map<String, Map<String, bool>> _remotePayloads = {};

  /// Address of a device that runs HomeClip 0.11 or older (protocol 4).
  String? legacyPeerHost;

  /// 5 (HomeClip 0.12): binary frames, Argon2 key, delta sync. Not
  /// compatible with 4 – all devices must be updated together.
  static const protocolVersion = '5';
  static const serviceType = '_homeclip._tcp';
  static const fixedPort = 45873;
  static const chunkSize = 512 * 1024;

  /// Safety-net interval for a full metadata sync while in the foreground.
  /// Changes are pushed immediately via 'poke'; this only catches misses.
  static const maintenanceInterval = Duration(seconds: 20);
  static const discoveryRecycleInterval = Duration(minutes: 5);
  static const addressCheckInterval = Duration(minutes: 1);
  static const maxConcurrentSyncs = 3;

  /// Updated by AppController whenever the user changes a setting, so the
  /// auto-download limit and device name apply immediately (in 0.7.1 they
  /// only took effect after restarting the app).
  AppSettings settings;
  final StorageService storage;
  final HybridLogicalClock clock;
  final VoidCallback onChanged;
  final SecureCodec codec;

  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSub;
  Registration? _registration;
  Discovery? _discovery;
  Timer? _maintenanceTimer;
  Timer? _pushRetry;
  Future<void>? _startFuture;
  Future<void>? _nsdStartFuture;
  Future<void>? _nsdRecycleFuture;
  // Serialize native register/discover/unregister operations. They are not
  // reentrant on every platform, particularly around Wi-Fi changes on iOS.
  Future<void> _nsdQueue = Future<void>.value();
  bool _maintenanceRunning = false;
  DateTime? _lastDiscoveryStarted;
  DateTime? _lastAddressCheck;
  DateTime? lastSuccessfulSync;
  int automaticRecoveryCount = 0;

  bool _started = false;
  bool _syncing = false;
  bool _discovering = false;
  bool _stopping = false;
  bool _paused = false;
  bool _serverClosed = false;
  bool _resyncRequested = false;
  final Map<String, Future<void>> _downloading = {};
  final Set<String> _uploading = {};

  final Set<String> _manualTargets = {};
  // device id -> "host:port" of every device seen (0.15+).
  final Map<String, String> _rememberedTargets = {};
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

  String get _roomPrefix => 'hc5-${keys.roomHash.substring(0, 8)}-';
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
    if (legacyPeerHost != null) {
      errors.add('Gerät $legacyPeerHost hat eine ältere HomeClip-Version (bis 0.11) – bitte aktualisieren');
    }
    final suffix = errors.isEmpty ? '' : ' · ${errors.join(' · ')}';
    final recovered = automaticRecoveryCount == 0
        ? ''
        : ' · Automatische Reparaturen $automaticRecoveryCount';
    final lastSync = lastSuccessfulSync == null
        ? 'noch nie'
        : lastSuccessfulSync!.toLocal().toString().substring(0, 19);
    return '$registrationState · $discoveryState · Letzter Sync $lastSync$recovered · Dienste gefunden '
        '$servicesFound / verloren $servicesLost / ignoriert $servicesIgnored '
        '· Handshakes $handshakeSucceeded erfolgreich / $handshakeFailed fehlgeschlagen '
        '· Sync $syncSucceeded erfolgreich / $syncFailed fehlgeschlagen$suffix';
  }

  void seedManualTargets(Iterable<String> targets) {
    _manualTargets.addAll(targets.where((value) => value.trim().isNotEmpty));
  }

  void seedRememberedPeers(Map<String, String> peers) {
    _rememberedTargets.addAll(peers);
  }

  void _rememberPeer(String deviceId, String host, int port) {
    if (!_isPrivateIPv4(host)) return;
    final target = '$host:$port';
    if (_rememberedTargets[deviceId] == target) return;
    _rememberedTargets[deviceId] = target;
    // Keep the list short: a home network has a handful of devices.
    while (_rememberedTargets.length > 12) {
      _rememberedTargets.remove(_rememberedTargets.keys.first);
    }
    onPeersRemembered?.call(Map.of(_rememberedTargets));
  }

  /// Transfers or a sync are running (iOS keeps the app alive a little
  /// longer after it was left while this is true).
  bool get busy => _syncing || _uploading.isNotEmpty || _downloading.isNotEmpty;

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
      _startMaintenance();
      unawaited(_maintenanceTick());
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
    _maintenanceTimer = Timer.periodic(
      maintenanceInterval,
      (_) => unawaited(_maintenanceTick()),
    );
  }

  /// Repairs discovery and reconnects automatically, even when there are no
  /// peers yet. Previous versions only called syncNow() here; with zero peers
  /// that was a no-op, so a missed Bonjour event required restarting the app.
  Future<void> _maintenanceTick() async {
    if (!_started || _paused || _stopping || _maintenanceRunning) return;
    _maintenanceRunning = true;
    try {
      await _ensureServer();
      final now = DateTime.now();
      if (_lastAddressCheck == null ||
          now.difference(_lastAddressCheck!) >= addressCheckInterval) {
        _lastAddressCheck = now;
        if (await _loadLocalAddresses()) {
          // Wi-Fi changes invalidate the native DNS-SD registration on some
          // iOS/Windows versions; reopen it on the new interface.
          await _recycleNsd();
        }
      }
      await _ensureNsdStarted();
      final discovery = _discovery;
      if (discovery != null) {
        // A service can remain in the discovery snapshot without emitting
        // another `found` event after its first handshake failed.
        for (final service in discovery.services.toList()) {
          unawaited(_handleFoundService(service));
        }
        if (_peers.isEmpty &&
            _lastDiscoveryStarted != null &&
            now.difference(_lastDiscoveryStarted!) >= discoveryRecycleInterval) {
          await _recycleNsd();
        }
      }
      await _refreshManualTargets();
      await syncNow();
    } catch (e) {
      discoveryError = 'Netzwerk-Wiederherstellung: $e';
      onChanged();
    } finally {
      _maintenanceRunning = false;
    }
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

  Future<void> _enqueueNsd(Future<void> Function() action) {
    final pending = _nsdQueue.then((_) => action());
    // Keep the queue usable even if an unexpected native plugin error occurs;
    // individual callers still receive the real error from `pending`.
    _nsdQueue = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<void> _ensureNsdStarted() {
    if (_stopping) return Future<void>.value();
    return _nsdStartFuture ??= _enqueueNsd(_startNsdInternal).whenComplete(() {
      _nsdStartFuture = null;
    });
  }

  Future<void> _startNsdInternal() async {
    if (_stopping || (_registration != null && _discovery != null)) return;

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
        _lastDiscoveryStarted = DateTime.now();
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

  /// Restart only the native service discovery (no TCP or storage restart).
  /// A broken Bonjour session must never force the user to restart HomeClip.
  Future<void> _recycleNsd() {
    if (_stopping) return Future<void>.value();
    return _nsdRecycleFuture ??= _enqueueNsd(_recycleNsdInternal)
        .whenComplete(() => _nsdRecycleFuture = null);
  }

  Future<void> _recycleNsdInternal() async {
    if (_stopping) return;
    try {
      final oldDiscovery = _discovery;
      _discovery = null;
      if (oldDiscovery != null) {
        try {
          await stopDiscovery(oldDiscovery).timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      final oldRegistration = _registration;
      _registration = null;
      if (oldRegistration != null) {
        try {
          await unregister(oldRegistration).timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      _lastServiceAttempt.clear();
      _serviceToDevice.clear();
      _lastDiscoveryStarted = DateTime.now();
      automaticRecoveryCount++;
      await _startNsdInternal();
    } finally {
      onChanged();
    }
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
        _lastServiceAttempt.removeWhere((key, _) => key.startsWith('$name|'));
        final deviceId = _serviceToDevice.remove(name);
        if (deviceId != null) {
          // An IP-based/manual connection may still be alive. Let the next
          // sync establish whether it really disappeared.
          unawaited(syncNow());
        }
      }
      onChanged();
    }
  }

  Future<void> _handleFoundService(Service service) async {
    if (_stopping || _paused) return;
    final String? name = service.name;
    // Prefer a resolved private IPv4 address over the mDNS host name: '.local'
    // names resolve slowly or not at all on many Windows and Android setups,
    // which made later file transfers to that peer fail.
    final String? host = service.addresses
            ?.map((address) => address.address)
            .where(_isPrivateIPv4)
            .firstOrNull ??
        service.host;
    final int? port = service.port;
    if (name == null ||
        !name.startsWith(_roomPrefix) ||
        name == _serviceName ||
        host == null ||
        host.isEmpty ||
        port == null ||
        port < 1 ||
        port > 65535) {
      servicesIgnored++;
      onChanged();
      return;
    }

    // A peer may already be known from an incoming TCP connection even
    // before its service name is mapped. Avoid needless extra handshakes.
    if (_peers.values.any((peer) => peer.host == host && peer.port == port)) {
      return;
    }

    final now = DateTime.now();
    // Include the resolved address: the first callback can contain a stale
    // .local hostname, followed immediately by a usable IPv4 resolution.
    final attemptKey = '$name|$host:$port';
    final last = _lastServiceAttempt[attemptKey];
    if (last != null && now.difference(last).inSeconds < 5) return;
    _lastServiceAttempt[attemptKey] = now;

    try {
      final result = await _connectHost(
        host: host,
        port: port,
        remember: false,
        connectTimeout: const Duration(seconds: 3),
        requestTimeout: const Duration(seconds: 4),
        syncAfterConnect: true,
      );
      if (result.deviceId != null) {
        _serviceToDevice[name] = result.deviceId!;
      }
    } catch (_) {
      // Discovery remains active. A later service callback/manual refresh can
      // retry without blocking the UI or scanning the whole subnet.
    }
  }

  Future<bool> _loadLocalAddresses() async {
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

    final updated = addresses.toList(growable: false)..sort();
    if (updated.join(',') == localAddresses.join(',')) return false;
    localAddresses = updated;
    onChanged();
    return true;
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
        await Future.wait(
          discovery.services.toList().map(_handleFoundService),
        );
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
    // 0.15+: reconnect to known devices right away and sync, before the
    // (slower) Bonjour restart below.
    await _refreshManualTargets();
    unawaited(syncNow());
    if (wasPaused) {
      // A suspended app may miss Bonjour events or a Wi-Fi change.
      final changed = await _loadLocalAddresses();
      if (changed || _peers.isEmpty) await _recycleNsd();
    }
    await _ensureNsdStarted();
    unawaited(_maintenanceTick());
  }

  /// User-initiated one-tap recovery for stalled discovery/network sessions.
  /// Existing clips and pairing keys are deliberately untouched.
  Future<String> repairConnections() async {
    if (!_started || _stopping) {
      throw StateError('HomeClip-Netzwerk ist nicht gestartet.');
    }
    await _ensureServer();
    await _loadLocalAddresses();
    await _recycleNsd();
    await _refreshManualTargets();
    final discovery = _discovery;
    if (discovery != null) {
      await Future.wait(discovery.services.toList().map(_handleFoundService));
    }
    await syncNow();
    _updateStatus();
    onChanged();
    return _peers.isEmpty
        ? 'Netzwerk neu initialisiert. Noch kein anderes HomeClip-Gerät erreichbar.'
        : 'Netzwerk repariert: ${_peers.length} Gerät(e) erreichbar.';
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
  }) async {
    final target = '$host:$port';
    if (_stopping) throw StateError('Netzwerk wird beendet.');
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
          ..._batteryField(),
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
      if (_stopping) throw StateError('Netzwerk wird beendet.');

      _peers[remoteId] = PeerEndpoint(
        deviceId: remoteId,
        name: remoteName,
        host: host,
        port: remotePort,
      );
      _noteBattery(remoteId, reply['battery']);
      _failedConnections.remove(remoteId);
      _rememberPeer(remoteId, host, remotePort);
      handshakeSucceeded++;
      if (remember && _isPrivateIPv4(host)) _manualTargets.add('$host:$port');
      _updateStatus();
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
    final targets = <String>{
      ..._manualTargets,
      // Devices seen before that are not connected right now.
      for (final entry in _rememberedTargets.entries)
        if (!_peers.containsKey(entry.key)) entry.value,
    }.toList(growable: false);
    await Future.wait(targets.map((target) async {
      if (_stopping || _paused) return;
      final pieces = target.split(':');
      if (pieces.isEmpty || !_isPrivateIPv4(pieces.first)) return;
      final port = pieces.length > 1 ? int.tryParse(pieces[1]) : fixedPort;
      if (port == null || port < 1 || port > 65535) return;
      if (_peers.values.any((peer) =>
          peer.host == pieces.first && peer.port == port)) {
        return;
      }
      try {
        await _connectHost(
          host: pieces.first,
          port: port,
          remember: false,
          connectTimeout: const Duration(seconds: 2),
          requestTimeout: const Duration(seconds: 3),
          syncAfterConnect: false,
          );
      } catch (_) {
        // Offline peers remain remembered for the next foreground/retry cycle.
      }
    }));
  }

  /// Called after every local change (text, photo, file, delete).
  ///
  /// 0.6 only sent a 'poke' and relied on the other device to pull, which
  /// often did not happen until the user pressed "Synchronisieren". Now the
  /// changing device pushes its state directly; the sync answer tells which
  /// peers still lack the new file, and the file is then pushed to them too
  /// (see [_offerPayloads]). This works even when the other device cannot
  /// open a connection back – e.g. an iPhone that is locked right after
  /// uploading a photo.
  Future<void> pushLocalChange() async {
    await syncNow();
    // One quick retry: Wi-Fi on phones often needs a moment after the file
    // picker or camera was in the foreground.
    _pushRetry?.cancel();
    _pushRetry = Timer(const Duration(seconds: 4), () {
      if (!_stopping && !_paused) unawaited(syncNow());
    });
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

  /// The sync button (0.15+): one tap is enough. Reconnects first (stored
  /// addresses, then Bonjour, then a Bonjour restart), waits for a sync
  /// that is already running and then syncs everything once more.
  Future<String> syncInteractive() async {
    if (!_started || _stopping) {
      throw StateError('HomeClip-Netzwerk ist nicht gestartet.');
    }
    _paused = false;
    if (_maintenanceTimer == null) _startMaintenance();
    await _ensureServer();
    await _refreshManualTargets();
    if (_peers.isEmpty) {
      await _ensureNsdStarted();
      final discovery = _discovery;
      if (discovery != null) {
        await Future.wait(discovery.services.toList().map(_handleFoundService));
      }
    }
    if (_peers.isEmpty) {
      await _recycleNsd();
      for (var i = 0; i < 10 && _peers.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final discovery = _discovery;
        if (discovery != null) {
          await Future.wait(discovery.services.toList().map(_handleFoundService));
        }
      }
    }
    if (_peers.isEmpty) {
      _updateStatus();
      onChanged();
      return 'Kein anderes HomeClip-Gerät erreichbar. Ist HomeClip dort offen '
          'und im selben WLAN?';
    }
    await _waitForSync();
    await syncNow();
    await _waitForSync();
    final count = _peers.length;
    return count == 1
        ? 'Synchronisiert mit ${_peers.values.first.name}'
        : 'Synchronisiert mit $count Geräten';
  }

  Future<void> _waitForSync() async {
    for (var i = 0; i < 60 && _syncing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> syncNow() async {
    // A run without known peers does no network work and must not flash the
    // sync indicator or rebuild the app twice just to iterate an empty list.
    if (!_started || _paused || _stopping || _peers.isEmpty) return;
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
      final snapshot = peers;
      var next = 0;
      Future<void> worker() async {
        while (next < snapshot.length && !_stopping && !_paused) {
          final peer = snapshot[next++];
          try {
            await _syncPeer(peer).timeout(const Duration(seconds: 12));
            _failedConnections.remove(peer.deviceId);
            syncSucceeded++;
            lastSuccessfulSync = DateTime.now();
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
      }
      await Future.wait(List.generate(
        snapshot.length < maxConcurrentSyncs
            ? snapshot.length
            : maxConcurrentSyncs,
        (_) => worker(),
      ));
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
    final id = peer.deviceId;
    // Only changes since what the peer confirmed last time; everything if
    // we do not know (first contact in this session, or after a restart).
    final since = _ourAck[id] ?? 0;
    final upTo = storage.syncSeq;
    final cursor = _theirCursor[id];
    final response = await _requestSingle(
      peer,
      {
        't': 'sync',
        'device': settings.deviceId,
        'name': settings.deviceName,
        'port': fixedPort,
        ..._batteryField(),
        'epoch': storage.syncEpoch,
        'seq': upTo,
        'since': since,
        'items': storage.changesSince(since),
        // Their state we already have: they only send what is newer.
        if (cursor != null && _remotePayloads.containsKey(id))
          'have': {'epoch': cursor.epoch, 'seq': cursor.seq},
      },
      requestTimeout: const Duration(seconds: 10),
    );
    if (response['t'] != 'sync') {
      throw StateError('Ungültige Sync-Antwort von ${peer.name}');
    }
    _noteBattery(id, response['battery']);
    if (response['resync'] == true) {
      // The peer restarted and lost track of our files: send everything.
      _ourAck.remove(id);
      _resyncRequested = true;
    } else {
      _ourAck[id] = upTo;
    }
    final entries = response['items'] as List<dynamic>? ?? const [];
    final result = await _mergeRemoteEntries(
      entries,
      peerId: id,
      full: response['full'] != false,
    );
    final epoch = response['epoch'] as String?;
    final seq = (response['seq'] as num?)?.toInt();
    if (epoch != null && seq != null) _theirCursor[id] = _Cursor(epoch, seq);
    // Not awaited: a large auto-download used to run inside the 12 s sync
    // timeout, count as a failed sync and, after three runs, drop the peer.
    if (result.downloads.isNotEmpty) {
      unawaited(_autoDownload(result.downloads, peer));
    }
    if (result.offers.isNotEmpty) {
      unawaited(_offerPayloads(peer, result.offers));
    }
  }

  /// Answer to an inbound 'sync': merges the sender's changes and returns
  /// ours since what the sender already has.
  Future<(Map<String, dynamic>, _MergeResult)> _answerSync(
    Map<String, dynamic> request,
  ) async {
    final id = request['device'] as String? ?? '';
    final since = (request['since'] as num?)?.toInt() ?? 0;
    // Delta from a peer whose file list we do not know (we restarted):
    // ask for one full list, otherwise we would offer it every file.
    final needFull = since > 0 && !_remotePayloads.containsKey(id);
    final entries = request['items'] as List<dynamic>? ?? const [];
    final result = await _mergeRemoteEntries(
      entries,
      peerId: id,
      full: since <= 0,
    );
    final epoch = request['epoch'] as String?;
    final seq = (request['seq'] as num?)?.toInt();
    if (epoch != null && seq != null && !needFull) {
      _theirCursor[id] = _Cursor(epoch, seq);
    }
    final have = request['have'];
    var from = 0;
    if (have is Map && have['epoch'] == storage.syncEpoch) {
      from = (have['seq'] as num?)?.toInt() ?? 0;
      if (from > 0) _ourAck[id] = from;
    }
    final upTo = storage.syncSeq;
    return (
      {
        't': 'sync',
        ..._batteryField(),
        'epoch': storage.syncEpoch,
        'seq': upTo,
        'full': from <= 0,
        if (needFull) 'resync': true,
        'items': storage.changesSince(from),
      },
      result,
    );
  }

  /// Merges remote metadata (a full list or only changes). Returns whether
  /// local state changed and which payloads to fetch from / offer to [peerId].
  Future<_MergeResult> _mergeRemoteEntries(
    List<dynamic> entries, {
    required String peerId,
    required bool full,
  }) async {
    final remoteItems = <ClipItem>[];
    final known = full ? <String, bool>{} : (_remotePayloads[peerId] ?? <String, bool>{});

    for (final raw in entries) {
      final map = Map<String, dynamic>.from(raw as Map);
      final remoteHasPayload = map.remove('hasPayload') == true;
      final remote = ClipItem.fromJson(map);
      clock.observeEncoded(remote.revisionHlc);
      remoteItems.add(remote);
      known[remote.id] = remoteHasPayload;
      if (remoteHasPayload) deliveredIds.add(remote.id);
    }
    if (peerId.isNotEmpty && (full || _remotePayloads.containsKey(peerId))) {
      _remotePayloads[peerId] = known;
    }

    final changed = await storage.mergeRemoteBatch(remoteItems);
    if (changed.isNotEmpty) onChanged();

    // Checked against everything we know about the peer, not only this
    // delta, so a failed download is retried on the next sync.
    final downloads = <String>[];
    for (final local in storage.allItems) {
      if (local.isDeleted || local.isText || local.hasLocalPayload) continue;
      if (known[local.id] == true &&
          local.sizeBytes <= settings.autoDownloadBytes &&
          !_downloading.containsKey(local.id)) {
        downloads.add(local.id);
      }
    }
    // Files we have but the other device lacks (or never heard of).
    final offers = _remotePayloads.containsKey(peerId)
        ? payloadOffersForRemote(storage.allItems, known)
        : const <String>[];
    return _MergeResult(
      changed: changed.isNotEmpty,
      downloads: downloads,
      offers: offers,
    );
  }

  /// Pure selection logic kept separate for regression testing. The
  /// receiver can still decline uploads that exceed its own limit.
  static List<String> payloadOffersForRemote(
    Iterable<ClipItem> localItems,
    Map<String, bool> remotePayloads,
  ) => [
    for (final local in localItems)
      if (!local.isDeleted &&
          !local.isText &&
          local.hasLocalPayload &&
          remotePayloads[local.id] != true)
        local.id,
  ];

  Future<void> _autoDownload(List<String> ids, PeerEndpoint peer) async {
    for (final id in ids) {
      if (_stopping) return;
      // May have arrived meanwhile through a push from the other device.
      if (storage.byId(id)?.hasLocalPayload ?? true) continue;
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
      ?preferredPeer,
      ...peers.where((peer) => peer.deviceId != preferredPeer?.deviceId),
    ];
    final reasons = <String>[];
    for (final peer in candidates) {
      try {
        final ok = await _downloadFromPeer(peer, id)
            .timeout(const Duration(minutes: 30));
        if (ok) {
          onChanged();
          return;
        }
        reasons.add('${peer.name}: Datei dort nicht vollständig vorhanden');
      } on SocketException {
        reasons.add('${peer.name}: nicht erreichbar');
      } on TimeoutException {
        reasons.add('${peer.name}: Zeitüberschreitung');
      } catch (e) {
        // Try another equal peer. No device is authoritative/master.
        reasons.add('${peer.name}: $e');
      }
    }
    // A pushed copy may have arrived meanwhile.
    if (storage.byId(id)?.hasLocalPayload == true) return;
    if (candidates.isEmpty) {
      throw StateError('Kein anderes Gerät verbunden.');
    }
    throw StateError(
      'Datei konnte nicht geladen werden (${reasons.join('; ')}). '
      'Öffne HomeClip auf dem Gerät, von dem die Datei stammt – sie wird '
      'dann automatisch übertragen.',
    );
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
            final data = frame[SecureCodec.binaryKey];
            if (!chunks.isClosed && data is Uint8List) chunks.add(data);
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
    _noteBattery(remoteId, request['battery']);
    _rememberPeer(remoteId, remoteHost, remotePort);
    _updateStatus();
    onChanged();
  }

  Map<String, dynamic> _batteryField() {
    final info = batterySnapshot?.call();
    return info == null ? const {} : {'battery': info.toJson()};
  }

  void _noteBattery(String deviceId, Object? raw) {
    final info = BatteryInfo.tryParse(raw);
    if (info == null) return;
    peerBattery[deviceId] = info;
    batteryUnsupported.remove(deviceId);
    final peer = _peers[deviceId];
    if (peer != null) onPeerBattery?.call(peer, info);
    onChanged();
  }

  /// Asks every connected device for its current battery ("anpingen").
  Future<void> pingBatteries() async {
    await Future.wait(peers.map((peer) async {
      try {
        final reply = await _requestSingle(
          peer,
          {
            't': 'status',
            'device': settings.deviceId,
            'name': settings.deviceName,
            'port': fixedPort,
            ..._batteryField(),
          },
          connectTimeout: const Duration(seconds: 3),
          requestTimeout: const Duration(seconds: 4),
        );
        if (reply['t'] == 'status') {
          _noteBattery(peer.deviceId, reply['battery']);
        } else if (reply['t'] == 'error') {
          // Older HomeClip answers 'Unknown request'.
          batteryUnsupported.add(peer.deviceId);
          onChanged();
        }
      } catch (_) {
        // Offline right now; the last report stays visible with its age.
      }
    }));
  }

  Future<void> _handleSocket(Socket socket) async {
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    // An iterator (not frames.first) so multi-frame requests like 'put' can
    // keep reading on the same connection.
    final frames = StreamIterator(reader.frames);
    try {
      if (!await frames.moveNext().timeout(const Duration(seconds: 6))) return;
      final request = frames.current;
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
            ..._batteryField(),
          });
          unawaited(syncNow());
          break;
        case 'status':
          _registerInboundPeer(socket, request);
          await writer.send({'t': 'status', ..._batteryField()});
          break;
        case 'sync':
          _registerInboundPeer(socket, request);
          final (reply, result) = await _answerSync(request);
          await writer.send(reply);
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
          if (sender != null && result.offers.isNotEmpty) {
            unawaited(_offerPayloads(sender, result.offers));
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
          await _sendFileChunks(writer, path);
          await writer.send({'t': 'done'});
          break;
        case 'put':
          _registerInboundPeer(socket, request);
          await _receivePut(request, frames, writer);
          break;
        default:
          await writer.send({'t': 'error', 'message': 'Unknown request'});
      }
    } on LegacyProtocolException {
      // HomeClip 0.11 or older: cannot talk to it, but tell the user.
      if (legacyPeerHost != socket.remoteAddress.address) {
        legacyPeerHost = socket.remoteAddress.address;
        onChanged();
      }
    } catch (_) {
      // Wrong key, malformed request or disconnected peer: drop connection.
    } finally {
      await frames.cancel();
      socket.destroy();
    }
  }

  /// Streams a payload file as 'chunk' frames. Full chunks instead of the
  /// 64 KB pieces of openRead(): fewer frames, less crypto overhead.
  Future<void> _sendFileChunks(FrameWriter writer, String path) async {
    final file = await File(path).open();
    try {
      var sequence = 0;
      while (true) {
        final bytes = await file.read(chunkSize);
        if (bytes.isEmpty) break;
        await writer.send({
          't': 'chunk',
          'seq': sequence++,
          SecureCodec.binaryKey: bytes,
        });
      }
    } finally {
      await file.close();
    }
  }

  /// Inbound 'put': another device pushes a file we do not have yet.
  Future<void> _receivePut(
    Map<String, dynamic> request,
    StreamIterator<Map<String, dynamic>> frames,
    FrameWriter writer,
  ) async {
    final meta = ClipItem.fromJson(
      Map<String, dynamic>.from(request['item'] as Map),
    );
    clock.observeEncoded(meta.revisionHlc);
    if (await storage.mergeRemoteBatch([meta]).then((c) => c.isNotEmpty)) {
      onChanged();
    }
    final local = storage.byId(meta.id);
    final accept = local != null &&
        !local.isDeleted &&
        !local.isText &&
        !local.hasLocalPayload &&
        !_downloading.containsKey(meta.id) &&
        meta.sizeBytes <= settings.autoDownloadBytes;
    if (!accept) {
      await writer.send({'t': 'decline'});
      return;
    }

    final finished = Completer<void>();
    _downloading[meta.id] = finished.future;
    final chunks = StreamController<List<int>>();
    try {
      await writer.send({'t': 'accept'});
      final written = storage
          .writePayload(meta, chunks.stream)
          .then<Object?>((_) => null, onError: (Object e) => e);
      var complete = false;
      try {
        while (await frames.moveNext().timeout(const Duration(seconds: 30))) {
          final frame = frames.current;
          if (frame['t'] == 'chunk') {
            final data = frame[SecureCodec.binaryKey];
            if (data is Uint8List) chunks.add(data);
          } else {
            complete = frame['t'] == 'done';
            break;
          }
        }
      } catch (_) {
        complete = false;
      }
      if (!complete) chunks.addError(StateError('Übertragung abgebrochen'));
      unawaited(chunks.close());
      final error = await written;
      final ok = complete && error == null;
      await writer.send(ok ? {'t': 'ok'} : {'t': 'error', 'message': '$error'});
      if (ok) onChanged();
    } finally {
      if (!chunks.isClosed) unawaited(chunks.close());
      _downloading.remove(meta.id);
      finished.complete();
    }
  }

  /// Pushes files the peer lacks. The receiver decides (its own size limit,
  /// already downloading, ...). 0.6 peers answer 'error' and simply keep
  /// pulling as before.
  Future<void> _offerPayloads(PeerEndpoint peer, List<String> ids) async {
    for (final id in ids) {
      if (_stopping) return;
      final key = '${peer.deviceId}/$id';
      if (!_uploading.add(key)) continue;
      try {
        await _uploadToPeer(peer, id).timeout(const Duration(minutes: 30));
      } catch (_) {
        // The peer can still pull the file itself later.
      } finally {
        _uploading.remove(key);
      }
    }
  }

  Future<void> _uploadToPeer(PeerEndpoint peer, String id) async {
    final item = storage.byId(id);
    final path = item == null ? null : storage.payloadPath(item);
    if (item == null || item.isDeleted || path == null) return;
    if (!await File(path).exists()) return;

    final socket = await Socket.connect(
      peer.host,
      peer.port,
      timeout: const Duration(seconds: 4),
    );
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    final frames = StreamIterator(reader.frames);
    try {
      await writer.send({
        't': 'put',
        'v': protocolVersion,
        'device': settings.deviceId,
        'name': settings.deviceName,
        'port': fixedPort,
        'item': item.toJson(includeLocal: false),
      });
      if (!await frames.moveNext().timeout(const Duration(seconds: 8))) return;
      if (frames.current['t'] != 'accept') return;
      await _sendFileChunks(writer, path);
      await writer.send({'t': 'done'});
      if (await frames.moveNext().timeout(const Duration(seconds: 30)) &&
          frames.current['t'] == 'ok') {
        deliveredIds.add(id);
        _remotePayloads[peer.deviceId]?[id] = true;
        onChanged();
      }
    } finally {
      await frames.cancel();
      socket.destroy();
    }
  }

  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
    _pushRetry?.cancel();
    await _nsdQueue;
    await _cleanup();
    _peers.clear();
    _serviceToDevice.clear();
    _lastServiceAttempt.clear();
    _lastDiscoveryStarted = null;
    _lastAddressCheck = null;
    _maintenanceRunning = false;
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
    _serverClosed = false;
  }
}

class _MergeResult {
  const _MergeResult({
    required this.changed,
    required this.downloads,
    required this.offers,
  });
  final bool changed;
  final List<String> downloads;
  final List<String> offers;
}

class _Cursor {
  const _Cursor(this.epoch, this.seq);
  final String epoch;
  final int seq;
}

class _ConnectResult {
  const _ConnectResult(this.message, this.deviceId);
  final String message;
  final String? deviceId;
}

typedef VoidCallback = void Function();
