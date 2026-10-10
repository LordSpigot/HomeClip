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
    status = 'Veröffentliche Gerät über Bonjour …';
    onChanged();
    _broadcast = BonsoirBroadcast(service: service);
    await _broadcast!.initialize();
    await _broadcast!.start();

    status = 'Suche Geräte im lokalen Netzwerk …';
    onChanged();
    _discovery = BonsoirDiscovery(type: serviceType);
    await _discovery!.initialize();
    _discoverySub = _discovery!.eventStream!.listen(_onDiscoveryEvent);
    await _discovery!.start();

    status = 'Bonjour aktiv · TCP ${_server!.port}';
    onChanged();
    _syncTimer = Timer.periodic(const Duration(seconds: 4), (_) => syncNow());
  }

  Future<void> stop() async {
    _syncTimer?.cancel();
    await _discoverySub?.cancel();
    await _discovery?.stop();
    await _broadcast?.stop();
    await _server?.close();
  }

  Future<void> _onDiscoveryEvent(BonsoirDiscoveryEvent event) async {
    final service = event.service;
    if (service == null) return;

    if (event is BonsoirDiscoveryServiceFoundEvent) {
      await service.resolve(_discovery!.serviceResolver);
      return;
    }

    if (event is BonsoirDiscoveryServiceResolvedEvent ||
        event is BonsoirDiscoveryServiceUpdatedEvent) {
      final deviceId = service.attributes['device'];
      final room = service.attributes['room'];
      if (deviceId == null || deviceId == settings.deviceId || room != settings.roomHash) return;
      final addresses = service.hostAddresses.where((a) => a.isNotEmpty).toList();
      if (addresses.isEmpty) return;
      final host = addresses.firstWhere(
        (a) => InternetAddress.tryParse(a)?.type == InternetAddressType.IPv4,
        orElse: () => addresses.first,
      );
      _peers[deviceId] = PeerEndpoint(
        deviceId: deviceId,
        name: service.name,
        host: host,
        port: service.port,
      );
      status = 'Verbunden mit ${_peers.length} Gerät(en)';
      onChanged();
      unawaited(syncNow());
      return;
    }

    if (event is BonsoirDiscoveryServiceLostEvent) {
      final deviceId = service.attributes['device'];
      if (deviceId != null) {
        _peers.remove(deviceId);
        status = _peers.isEmpty
            ? 'Bonjour aktiv · keine anderen Geräte gefunden'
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
        } catch (_) {
          // Peer may have gone offline between discovery and sync.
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
