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
  int discoveredServices = 0;
  int resolvedServices = 0;
  int ignoredServices = 0;
  String? discoveryError;
  final Set<String> _manualTargets = {};
  final Set<String> _connecting = {};
  final Map<String, int> _failedConnections = {};
  List<String> localAddresses = [];
  int get localPort => _server?.port ?? 0;
  String get diagnosticSummary =>
      'Bonjour: gefunden $discoveredServices, aufgelöst $resolvedServices, '
      'nicht übernommen $ignoredServices'
      '${discoveryError == null ? '' : ' · $discoveryError'}';

  void seedManualTargets(Iterable<String> targets) {
    _manualTargets.addAll(targets);
  }

  Future<void> _loadLocalAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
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

  // Manual fallback: use the existing encrypted TCP protocol. Never send the
  // room key in cleartext, and only allow private IPv4 LAN addresses.
  Future<String> connectDirect(String input, {bool remember = true}) async {
    final endpoint = input.trim().replaceFirst(RegExp(r'^homeclip://'), '');
    final pieces = endpoint.split(':');
    if (pieces.isEmpty || pieces.length > 2 || !_isPrivateIPv4(pieces.first)) {
      throw const FormatException('Bitte eine private LAN-IP eingeben, z. B. 192.168.178.20:45873');
    }
    final port = pieces.length == 2 ? int.tryParse(pieces[1]) : 45873;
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
      final reply = await _requestSingle(provisional, {'t': 'hello'})
          .timeout(const Duration(seconds: 7));
      if (reply['t'] != 'hello' || reply['v'] != protocolVersion) {
        throw StateError('Gegenstelle antwortet nicht mit HomeClip-Protokoll v$protocolVersion.');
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
      status = 'Direkt verbunden: $remoteName';
      onChanged();
      unawaited(syncNow());
      return 'Verbunden mit $remoteName ($target)';
    } on SocketException catch (e) {
      throw StateError('TCP $target nicht erreichbar: ${e.message}. Windows-Firewall, IP und Port prüfen.');
    } on TimeoutException {
      throw StateError('Zeitüberschreitung zu $target. Firewall oder iOS-LAN-Freigabe prüfen.');
    } on FormatException {
      rethrow;
    } catch (e) {
      throw StateError('HomeClip-Handshake mit $target fehlgeschlagen: $e. Prüfe den Netzwerkschlüssel.');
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
  String status = 'Startet …';
  final Map<String, PeerEndpoint> _peers = {};

  List<PeerEndpoint> get peers => _peers.values.toList(growable: false);

  Future<void> start() async {
    status = 'Öffne P2P-Port …';
    onChanged();
    try {
      _server = await ServerSocket.bind(InternetAddress.anyIPv4, 45873, shared: true);
    } catch (_) {
      _server = await ServerSocket.bind(InternetAddress.anyIPv4, 0, shared: true);
    }
    _server!.listen(_handleSocket);
    await _loadLocalAddresses();

    final service = BonsoirService(
      name: settings.deviceName,
      type: serviceType,
      port: _server!.port,
      attributes: {
        'v': protocolVersion,
        'room': settings.roomHash,
        'device': settings.deviceId,
      },
    );
    // Bonjour is optional. A permission denial must not stop the local TCP
    // listener, so manual encrypted IP pairing remains available.
    try {
      status = 'Veröffentliche Gerät über Bonjour …';
      onChanged();
      _broadcast = BonsoirBroadcast(service: service);
      await _broadcast!.initialize();
      await _broadcast!.start();
    } catch (e) {
      discoveryError = 'Bonjour-Ankündigung: $e';
    }
    try {
      status = 'Suche Geräte im lokalen Netzwerk …';
      onChanged();
      _discovery = BonsoirDiscovery(type: serviceType);
      await _discovery!.initialize();
      _discoverySub = _discovery!.eventStream!.listen(
        (event) => unawaited(_onDiscoveryEvent(event)),
        onError: (Object e) {
          discoveryError = 'Bonjour-Listener: $e';
          onChanged();
        },
      );
      await _discovery!.start();
    } catch (e) {
      discoveryError = 'Bonjour-Suche: $e';
    }
    status = discoveryError == null
        ? 'Bonjour aktiv · TCP ${_server!.port}'
        : 'TCP ${_server!.port} aktiv · Bonjour eingeschränkt';
    onChanged();
    _syncTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      unawaited(_refreshManualTargets());
      unawaited(syncNow());
    });
    unawaited(_refreshManualTargets());
  }

  Future<void> stop() async {
    _syncTimer?.cancel();
    await _discoverySub?.cancel();
    try {
      await _discovery?.stop();
    } catch (_) {
      // Bonjour may never have initialized (e.g. iOS permission denied).
    }
    try {
      await _broadcast?.stop();
    } catch (_) {
      // A failed broadcast must not block restarting TCP + manual pairing.
    }
    await _server?.close();
    _peers.clear();
  }

  Future<void> _onDiscoveryEvent(BonsoirDiscoveryEvent event) async {
    final service = event.service;
    if (service == null) return;

    if (event is BonsoirDiscoveryServiceFoundEvent) {
      discoveredServices++;
      onChanged();
      try {
        if (_discovery != null) {
          await service.resolve(_discovery!.serviceResolver);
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
      if (deviceId == settings.deviceId || (room != null && room != settings.roomHash)) {
        ignoredServices++;
        onChanged();
        return;
      }
      final addresses = service.hostAddresses.where(_isPrivateIPv4).toList();
      if (addresses.isEmpty) {
        ignoredServices++;
        discoveryError = 'Bonjour hat keinen nutzbaren LAN-IPv4-Host geliefert';
        onChanged();
        return;
      }
      for (final host in addresses) {
        try {
          // Authenticate through the encrypted channel; do not trust mDNS TXT.
          await connectDirect('$host:${service.port}', remember: false);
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
            ? 'Bonjour aktiv · keine erreichbaren Geräte'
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
        if (!remote.isText && remoteHasPayload && remote.sizeBytes <= settings.autoDownloadBytes) {
          await download(remote.id, preferredPeer: peer);
        }
        continue;
      }

      if (!local.hasLocalPayload && remoteHasPayload && remote.sizeBytes <= settings.autoDownloadBytes) {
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
        final ok = await _downloadFromPeer(peer, id).timeout(const Duration(minutes: 10));
        if (ok) {
          onChanged();
          return;
        }
      } catch (_) {
        // Try next peer.
      }
    }
    throw StateError('Datei ist derzeit auf keinem erreichbaren Gerät verfügbar.');
  }

  Future<bool> _downloadFromPeer(PeerEndpoint peer, String id) async {
    final socket = await Socket.connect(peer.host, peer.port, timeout: const Duration(seconds: 4));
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
          metadata = ClipItem.fromJson(Map<String, dynamic>.from(frame['item'] as Map));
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
    Map<String, dynamic> request,
  ) async {
    final socket = await Socket.connect(peer.host, peer.port, timeout: const Duration(seconds: 4));
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    final completer = Completer<Map<String, dynamic>>();
    late final StreamSubscription<Map<String, dynamic>> sub;
    sub = reader.frames.listen((frame) {
      if (!completer.isCompleted) completer.complete(frame);
    }, onError: (Object e, StackTrace st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    }, onDone: () {
      if (!completer.isCompleted) completer.completeError(StateError('Peer disconnected'));
    });
    await writer.send(request);
    final result = await completer.future.timeout(const Duration(seconds: 6));
    await sub.cancel();
    socket.destroy();
    return result;
  }

  Future<void> _handleSocket(Socket socket) async {
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    try {
      final request = await reader.frames.first.timeout(const Duration(seconds: 5));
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
          if (item == null || item.isDeleted || item.isText || path == null || !await File(path).exists()) {
            await writer.send({'t': 'missing'});
            break;
          }
          await writer.send({'t': 'file_meta', 'item': item.toJson(includeLocal: false)});
          final file = File(path);
          var sequence = 0;
          await for (final bytes in file.openRead()) {
            var offset = 0;
            while (offset < bytes.length) {
              final end = (offset + chunkSize < bytes.length) ? offset + chunkSize : bytes.length;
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
