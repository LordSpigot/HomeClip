import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';

import '../models/clip_item.dart';
import '../models/peer.dart';
import 'frame_io.dart';
import 'secure_codec.dart';
import 'storage_service.dart';
import 'settings_service.dart';

class P2PService {
  P2PService({
    required this.settings,
    required this.storage,
    required this.onChanged,
  }) : codec = SecureCodec(settings.networkKey);

  static const serviceType = '_homeclip._tcp';
  static const protocolVersion = '1';
  static const chunkSize = 192 * 1024;
  static const fixedPort = 45873;

  final AppSettings settings;
  final StorageService storage;
  final VoidCallback onChanged;
  final SecureCodec codec;

  ServerSocket? _server;
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;
  Timer? _syncTimer;
  bool _syncing = false;
  bool _scanning = false;

  int discoveredServices = 0;
  int resolvedServices = 0;
  int ignoredServices = 0;
  int lastScanHosts = 0;
  int lastScanPeers = 0;
  String? discoveryError;

  final Set<String> _manualTargets = {};
  final Set<String> _connecting = {};
  final Map<String, int> _failedConnections = {};
  final Map<String, PeerEndpoint> _peers = {};

  List<String> localAddresses = [];
  String status = 'Startet …';

  int get localPort => _server?.port ?? 0;
  List<PeerEndpoint> get peers => _peers.values.toList(growable: false);
  bool get scanning => _scanning;

  String get diagnosticSummary {
    final bonjour =
        'Bonjour: gefunden $discoveredServices, aufgelöst $resolvedServices, ignoriert $ignoredServices';
    final scan = 'LAN-Scan: $lastScanHosts Hosts geprüft, $lastScanPeers HomeClip-Gerät(e) erreicht';
    final error = discoveryError == null ? '' : ' · $discoveryError';
    return '$bonjour · $scan$error';
  }

  void seedManualTargets(Iterable<String> targets) {
    _manualTargets.addAll(targets);
  }

  Future<void> _loadLocalAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      ).timeout(const Duration(seconds: 2));
      localAddresses = interfaces
          .expand((network) => network.addresses.map((ip) => ip.address))
          .where(_isPrivateIPv4)
          .toSet()
          .toList();
    } catch (_) {
      localAddresses = [];
    }
    onChanged();
  }

  static bool _isPrivateIPv4(String address) {
    final ip = InternetAddress.tryParse(address);
    if (ip == null || ip.type != InternetAddressType.IPv4) return false;
    final a = ip.rawAddress;
    return a[0] == 10 ||
        (a[0] == 192 && a[1] == 168) ||
        (a[0] == 172 && a[1] >= 16 && a[1] <= 31);
  }

  Future<void> start() async {
    status = 'Öffne HomeClip-Port $fixedPort …';
    onChanged();

    try {
      _server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        fixedPort,
        shared: false,
      ).timeout(const Duration(seconds: 3));
    } on SocketException catch (e) {
      throw StateError(
        'TCP-Port $fixedPort ist nicht verfügbar: ${e.message}. '
        'Bitte andere HomeClip-Instanzen schließen und erneut starten.',
      );
    }

    _server!.listen(_handleSocket);
    await _loadLocalAddresses();

    final service = BonsoirService(
      name: settings.deviceName,
      type: serviceType,
      port: fixedPort,
      attributes: {
        'v': protocolVersion,
        'room': settings.roomHash,
        'device': settings.deviceId,
      },
    );

    // Bonjour remains the fast path, but HomeClip no longer depends on it.
    // Every Bonjour operation is time-bounded so a broken Windows mDNS stack
    // cannot freeze the diagnostics UI.
    try {
      status = 'Veröffentliche Gerät über Bonjour …';
      onChanged();
      _broadcast = BonsoirBroadcast(service: service);
      await _broadcast!.initialize().timeout(const Duration(seconds: 3));
      await _broadcast!.start().timeout(const Duration(seconds: 3));
    } catch (e) {
      discoveryError = 'Bonjour-Ankündigung eingeschränkt: $e';
    }

    try {
      status = 'Suche Geräte im lokalen Netzwerk …';
      onChanged();
      _discovery = BonsoirDiscovery(type: serviceType);
      await _discovery!.initialize().timeout(const Duration(seconds: 3));
      _discoverySub = _discovery!.eventStream?.listen(
        (event) => unawaited(_onDiscoveryEvent(event)),
        onError: (Object e) {
          discoveryError = 'Bonjour-Listener: $e';
          onChanged();
        },
      );
      await _discovery!.start().timeout(const Duration(seconds: 3));
    } catch (e) {
      discoveryError = 'Bonjour-Suche eingeschränkt: $e';
    }

    status = discoveryError == null
        ? 'LAN aktiv · Bonjour + TCP $fixedPort'
        : 'LAN aktiv · TCP $fixedPort · Bonjour eingeschränkt';
    onChanged();

    // Direct /24 TCP probing is the robust cross-platform fallback. It uses
    // normal unicast connections, not multicast/broadcast, and therefore also
    // gives iOS a real foreground local-network operation that can trigger its
    // privacy prompt.
    unawaited(scanLan());
    unawaited(_refreshManualTargets());

    _syncTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(scanLan());
      unawaited(_refreshManualTargets());
      unawaited(syncNow());
    });
  }

  Future<void> stop() async {
    _syncTimer?.cancel();
    _syncTimer = null;
    await _discoverySub?.cancel();
    _discoverySub = null;

    // Do not let plugin shutdown block application teardown.
    final discovery = _discovery;
    final broadcast = _broadcast;
    _discovery = null;
    _broadcast = null;
    if (discovery != null) {
      unawaited(discovery.stop().catchError((_) {}));
    }
    if (broadcast != null) {
      unawaited(broadcast.stop().catchError((_) {}));
    }

    try {
      await _server?.close().timeout(const Duration(seconds: 1));
    } catch (_) {
      // Socket teardown must never freeze the UI.
    }
    _server = null;
    _peers.clear();
  }

  Future<String> scanLan() async {
    if (_scanning) return 'LAN-Suche läuft bereits';
    _scanning = true;
    lastScanHosts = 0;
    lastScanPeers = 0;
    status = 'Durchsuche das Heimnetz …';
    onChanged();

    try {
      if (localAddresses.isEmpty) await _loadLocalAddresses();
      if (localAddresses.isEmpty) {
        status = 'Keine private IPv4-Adresse gefunden';
        return 'Keine private IPv4-Adresse gefunden. WLAN/LAN prüfen.';
      }

      final own = localAddresses.toSet();
      final candidates = <String>{};
      for (final address in localAddresses) {
        final parts = address.split('.');
        if (parts.length != 4) continue;
        // Home networks are overwhelmingly /24. Scanning only the local /24
        // avoids multicast and keeps the fallback lightweight.
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        for (var i = 1; i <= 254; i++) {
          final host = '$prefix.$i';
          if (!own.contains(host)) candidates.add(host);
        }
      }

      final hosts = candidates.toList(growable: false);
      lastScanHosts = hosts.length;
      const batchSize = 48;
      var successes = 0;
      for (var offset = 0; offset < hosts.length; offset += batchSize) {
        final end = (offset + batchSize < hosts.length)
            ? offset + batchSize
            : hosts.length;
        final batch = hosts.sublist(offset, end);
        final results = await Future.wait(
          batch.map((host) => _probeHost(host)),
          eagerError: false,
        );
        successes += results.where((ok) => ok).length;
        lastScanPeers = successes;
        onChanged();
      }

      status = _peers.isEmpty
          ? 'LAN aktiv · keine HomeClip-Geräte erreichbar'
          : 'Verbunden mit ${_peers.length} Gerät(en)';
      onChanged();
      if (_peers.isNotEmpty) unawaited(syncNow());
      return 'LAN-Suche abgeschlossen: ${hosts.length} Hosts geprüft, '
          '${_peers.length} HomeClip-Gerät(e) verbunden.';
    } finally {
      _scanning = false;
      onChanged();
    }
  }

  Future<bool> _probeHost(String host) async {
    try {
      await connectDirect(
        '$host:$fixedPort',
        remember: false,
        connectTimeout: const Duration(milliseconds: 450),
        requestTimeout: const Duration(milliseconds: 900),
        syncAfterConnect: false,
        quiet: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> connectDirect(
    String input, {
    bool remember = true,
    Duration connectTimeout = const Duration(seconds: 4),
    Duration requestTimeout = const Duration(seconds: 6),
    bool syncAfterConnect = true,
    bool quiet = false,
  }) async {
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
    final target = '${pieces.first}:$port';
    if (!_connecting.add(target)) {
      return 'Verbindung zu $target läuft bereits';
    }
    try {
      final provisional = PeerEndpoint(
        deviceId: target,
        name: target,
        host: pieces.first,
        port: port,
      );
      final reply = await _requestSingle(
        provisional,
        {'t': 'hello'},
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
      if (remoteId == null || remoteId.isEmpty || remoteName == null) {
        throw StateError('Ungültige Antwort der Gegenstelle.');
      }
      if (remoteId == settings.deviceId) {
        throw StateError('Das ist dieses Gerät selbst.');
      }
      _peers[remoteId] = PeerEndpoint(
        deviceId: remoteId,
        name: remoteName,
        host: pieces.first,
        port: port,
      );
      _failedConnections.remove(remoteId);
      if (remember) _manualTargets.add(target);
      if (!quiet) status = 'Direkt verbunden: $remoteName';
      onChanged();
      if (syncAfterConnect) unawaited(syncNow());
      return 'Verbunden mit $remoteName ($target)';
    } on SocketException catch (e) {
      throw StateError(
        'TCP $target nicht erreichbar: ${e.message}. '
        'Windows-Firewall, IP und Port prüfen.',
      );
    } on TimeoutException {
      throw StateError(
        'Zeitüberschreitung zu $target. Firewall oder iOS-LAN-Freigabe prüfen.',
      );
    } on FormatException {
      rethrow;
    } catch (e) {
      throw StateError(
        'HomeClip-Handshake mit $target fehlgeschlagen: $e. '
        'Prüfe den Netzwerkschlüssel.',
      );
    } finally {
      _connecting.remove(target);
    }
  }

  Future<void> _refreshManualTargets() async {
    for (final target in _manualTargets.toList()) {
      try {
        await connectDirect(target, remember: false);
      } catch (_) {
        // Device may be offline. Keep saved endpoint for later retries.
      }
    }
  }

  Future<void> _onDiscoveryEvent(BonsoirDiscoveryEvent event) async {
    final service = event.service;
    if (service == null) return;

    if (event is BonsoirDiscoveryServiceFoundEvent) {
      discoveredServices++;
      onChanged();
      try {
        if (_discovery != null) {
          await service
              .resolve(_discovery!.serviceResolver)
              .timeout(const Duration(seconds: 2));
        }
      } catch (e) {
        discoveryError = 'Bonjour-Auflösung: $e';
        onChanged();
      }
      return;
    }

    if (event is BonsoirDiscoveryServiceResolvedEvent ||
        event is BonsoirDiscoveryServiceUpdatedEvent) {
      resolvedServices++;
      final deviceId = service.attributes['device'];
      final room = service.attributes['room'];
      if (deviceId == settings.deviceId ||
          (room != null && room != settings.roomHash)) {
        ignoredServices++;
        onChanged();
        return;
      }
      final addresses = service.hostAddresses.where(_isPrivateIPv4).toList();
      if (addresses.isEmpty) {
        ignoredServices++;
        discoveryError = 'Bonjour lieferte keinen nutzbaren LAN-IPv4-Host';
        onChanged();
        return;
      }
      for (final host in addresses) {
        try {
          await connectDirect(
            '$host:${service.port}',
            remember: false,
            connectTimeout: const Duration(seconds: 2),
            requestTimeout: const Duration(seconds: 3),
          );
          return;
        } catch (e) {
          discoveryError = 'Bonjour-Peer nicht erreichbar: $e';
        }
      }
      ignoredServices++;
      onChanged();
      return;
    }

    if (event is BonsoirDiscoveryServiceLostEvent) {
      final deviceId = service.attributes['device'];
      if (deviceId != null && _peers.remove(deviceId) != null) {
        status = _peers.isEmpty
            ? 'LAN aktiv · keine erreichbaren Geräte'
            : 'Verbunden mit ${_peers.length} Gerät(en)';
        onChanged();
      }
    }
  }

  Future<void> syncNow() async {
    if (_syncing) return;
    _syncing = true;
    try {
      for (final peer in peers) {
        try {
          await _syncPeer(peer).timeout(const Duration(seconds: 8));
          _failedConnections.remove(peer.deviceId);
        } catch (_) {
          final failures = (_failedConnections[peer.deviceId] ?? 0) + 1;
          _failedConnections[peer.deviceId] = failures;
          if (failures >= 3) {
            _peers.remove(peer.deviceId);
            onChanged();
          }
        }
      }
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncPeer(PeerEndpoint peer) async {
    final response = await _requestSingle(peer, {'t': 'index'});
    if (response['t'] != 'index') return;
    final entries = (response['items'] as List<dynamic>? ?? const []);
    for (final raw in entries) {
      final map = Map<String, dynamic>.from(raw as Map);
      final remoteHasPayload = map.remove('hasPayload') == true;
      final remote = ClipItem.fromJson(map);
      final local = storage.byId(remote.id);

      if (remote.isDeleted) {
        await storage.applyRemoteDelete(remote);
        continue;
      }

      if (local == null) {
        await storage.upsert(remote);
        if (!remote.isText &&
            remoteHasPayload &&
            remote.sizeBytes <= settings.autoDownloadBytes) {
          await download(remote.id, preferredPeer: peer);
        }
        continue;
      }

      if (!local.hasLocalPayload &&
          remoteHasPayload &&
          remote.sizeBytes <= settings.autoDownloadBytes) {
        await download(remote.id, preferredPeer: peer);
      }
    }
    onChanged();
  }

  Future<void> download(String id, {PeerEndpoint? preferredPeer}) async {
    final candidates = <PeerEndpoint>[
      if (preferredPeer != null) preferredPeer,
      ...peers.where((p) => p.deviceId != preferredPeer?.deviceId),
    ];
    for (final peer in candidates) {
      try {
        final ok = await _downloadFromPeer(peer, id)
            .timeout(const Duration(minutes: 10));
        if (ok) {
          onChanged();
          return;
        }
      } catch (_) {
        // Try next peer.
      }
    }
    throw StateError(
      'Datei ist derzeit auf keinem erreichbaren Gerät verfügbar.',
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
    ClipItem? metadata;
    Object? error;

    final done = Completer<bool>();
    late final StreamSubscription<Map<String, dynamic>> subscription;
    subscription = reader.frames.listen((frame) async {
      switch (frame['t']) {
        case 'file_meta':
          metadata = ClipItem.fromJson(
            Map<String, dynamic>.from(frame['item'] as Map),
          );
          break;
        case 'chunk':
          chunks.add(base64Decode(frame['data'] as String));
          break;
        case 'done':
          await chunks.close();
          if (!done.isCompleted) done.complete(true);
          break;
        case 'missing':
          await chunks.close();
          if (!done.isCompleted) done.complete(false);
          break;
        case 'error':
          error = StateError(frame['message'] as String? ?? 'Peer error');
          await chunks.close();
          if (!done.isCompleted) done.complete(false);
          break;
      }
    }, onError: (Object e, StackTrace st) async {
      error = e;
      await chunks.close();
      if (!done.isCompleted) done.complete(false);
    }, onDone: () async {
      if (!chunks.isClosed) await chunks.close();
      if (!done.isCompleted) done.complete(metadata != null);
    });

    await writer.send({'t': 'get', 'id': id});

    while (metadata == null && error == null && !done.isCompleted) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    if (error != null) throw error!;
    if (metadata == null) {
      final result = await done.future;
      await subscription.cancel();
      socket.destroy();
      return result;
    }

    final writeFuture = storage.writePayload(metadata!, chunks.stream);
    final result = await done.future;
    if (result) await writeFuture;
    await subscription.cancel();
    socket.destroy();
    return result;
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
    sub = reader.frames.listen((frame) {
      if (!completer.isCompleted) completer.complete(frame);
    }, onError: (Object e, StackTrace st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    }, onDone: () {
      if (!completer.isCompleted) {
        completer.completeError(StateError('Peer disconnected'));
      }
    });
    await writer.send(request);
    final result = await completer.future.timeout(requestTimeout);
    await sub.cancel();
    socket.destroy();
    return result;
  }

  Future<void> _handleSocket(Socket socket) async {
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    try {
      final request = await reader.frames.first.timeout(
        const Duration(seconds: 5),
      );
      switch (request['t']) {
        case 'hello':
          await writer.send({
            't': 'hello',
            'v': protocolVersion,
            'device': settings.deviceId,
            'name': settings.deviceName,
          });
          break;
        case 'index':
          await writer.send({
            't': 'index',
            'items': storage.allItems.map((e) => e.toNetworkJson()).toList(),
          });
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
          final file = File(path);
          var sequence = 0;
          await for (final bytes in file.openRead()) {
            var offset = 0;
            while (offset < bytes.length) {
              final end = (offset + chunkSize < bytes.length)
                  ? offset + chunkSize
                  : bytes.length;
              await writer.send({
                't': 'chunk',
                'seq': sequence++,
                'data': base64Encode(bytes.sublist(offset, end)),
              });
              offset = end;
            }
          }
          await writer.send({'t': 'done'});
          break;
        default:
          await writer.send({'t': 'error', 'message': 'Unknown request'});
      }
    } catch (_) {
      // Wrong key, malformed request or disconnected peer: silently drop.
    } finally {
      socket.destroy();
    }
  }
}

typedef VoidCallback = void Function();
