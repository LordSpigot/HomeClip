import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  static const protocolVersion = '2';
  static const discoveryPort = 45872;
  static const fixedPort = 45873;
  static const chunkSize = 192 * 1024;

  final AppSettings settings;
  final StorageService storage;
  final VoidCallback onChanged;
  final SecureCodec codec;

  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSub;
  RawDatagramSocket? _udp;
  StreamSubscription<RawSocketEvent>? _udpSub;
  Timer? _maintenanceTimer;
  Future<void>? _startFuture;

  bool _started = false;
  bool _syncing = false;
  bool _discovering = false;

  final Set<String> _manualTargets = {};
  final Set<String> _connecting = {};
  final Map<String, int> _failedConnections = {};
  final Map<String, PeerEndpoint> _peers = {};
  final Map<String, DateTime> _lastDiscoveryAttempt = {};

  int udpPacketsSent = 0;
  int udpPacketsReceived = 0;
  int discoveryAccepted = 0;
  int discoveryIgnored = 0;
  int handshakeSucceeded = 0;
  int handshakeFailed = 0;
  String? discoveryError;

  List<String> localAddresses = [];
  String status = 'Noch nicht gestartet';

  int get localPort => _server?.port ?? 0;
  bool get scanning => _discovering;
  bool get started => _started;
  List<PeerEndpoint> get peers => _peers.values.toList(growable: false);

  String get diagnosticSummary {
    final udpState = _udp == null ? 'UDP nicht verfügbar' : 'UDP $discoveryPort aktiv';
    final error = discoveryError == null ? '' : ' · Hinweis: $discoveryError';
    return '$udpState · Pakete gesendet $udpPacketsSent / empfangen '
        '$udpPacketsReceived · gültig $discoveryAccepted / ignoriert '
        '$discoveryIgnored · Handshakes $handshakeSucceeded erfolgreich / '
        '$handshakeFailed fehlgeschlagen$error';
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
      _serverSub = _server!.listen(
        (socket) => unawaited(_handleSocket(socket)),
        onError: (Object e) {
          discoveryError = 'TCP-Server: $e';
          onChanged();
        },
      );

      await _loadLocalAddresses();
      await _startUdpDiscovery();

      _started = true;
      _updateStatus();
      onChanged();

      // Foreground LAN traffic is intentional here. On iOS this is also the
      // operation that causes the Local Network privacy prompt to appear.
      unawaited(discoverNow());
      unawaited(_refreshManualTargets());

      _maintenanceTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        _sendDiscoveryPacket('announce');
        unawaited(_refreshManualTargets());
        unawaited(syncNow());
      });
    } on SocketException catch (e) {
      await _cleanupSockets();
      _startFuture = null;
      throw StateError(
        'TCP-Port $fixedPort konnte nicht geöffnet werden: ${e.message}. '
        'Prüfe, ob bereits eine andere HomeClip-Instanz läuft.',
      );
    } catch (e) {
      await _cleanupSockets();
      _startFuture = null;
      rethrow;
    }
  }

  Future<void> _startUdpDiscovery() async {
    if (_udp != null) return;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      ).timeout(const Duration(seconds: 4));
      socket.broadcastEnabled = true;
      _udp = socket;
      _udpSub = socket.listen(
        _onUdpEvent,
        onError: (Object e) {
          discoveryError = 'UDP-Discovery: $e';
          onChanged();
        },
      );
    } catch (e) {
      // TCP and manual direct connections still work if UDP discovery is not
      // available. Do not tear down the whole app because of discovery only.
      discoveryError = 'UDP $discoveryPort nicht verfügbar: $e';
      _udp?.close();
      _udp = null;
    }
  }

  void _onUdpEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _udp;
    if (socket == null) return;

    while (true) {
      final datagram = socket.receive();
      if (datagram == null) break;
      udpPacketsReceived++;
      _handleDatagram(datagram);
    }
    onChanged();
  }

  void _handleDatagram(Datagram datagram) {
    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map) {
        discoveryIgnored++;
        return;
      }
      message = Map<String, dynamic>.from(decoded);
    } catch (_) {
      discoveryIgnored++;
      return;
    }

    if (message['app'] != 'homeclip' ||
        message['v'] != protocolVersion ||
        message['room'] != settings.roomHash) {
      discoveryIgnored++;
      return;
    }

    final remoteId = message['device'] as String?;
    final remoteName = message['name'] as String?;
    final remotePort = message['tcp'] as int?;
    final kind = message['kind'] as String?;

    if (remoteId == null ||
        remoteId.isEmpty ||
        remoteId == settings.deviceId ||
        remoteName == null ||
        remotePort == null ||
        remotePort < 1 ||
        remotePort > 65535 ||
        !_isPrivateIPv4(datagram.address.address)) {
      discoveryIgnored++;
      return;
    }

    discoveryAccepted++;

    if (kind == 'discover') {
      _sendDiscoveryPacket(
        'announce',
        target: datagram.address,
        targetPort: datagram.port,
      );
    }

    unawaited(
      _connectDiscoveredPeer(
        remoteId: remoteId,
        host: datagram.address.address,
        port: remotePort,
      ),
    );
  }

  Future<void> _connectDiscoveredPeer({
    required String remoteId,
    required String host,
    required int port,
  }) async {
    final existing = _peers[remoteId];
    if (existing != null && existing.host == host && existing.port == port) {
      return;
    }

    final now = DateTime.now();
    final lastAttempt = _lastDiscoveryAttempt[remoteId];
    if (lastAttempt != null && now.difference(lastAttempt).inSeconds < 5) {
      return;
    }
    _lastDiscoveryAttempt[remoteId] = now;

    try {
      await connectDirect(
        '$host:$port',
        remember: false,
        connectTimeout: const Duration(seconds: 2),
        requestTimeout: const Duration(seconds: 3),
        syncAfterConnect: true,
        quiet: true,
      );
    } catch (_) {
      // A broadcast may arrive before the remote TCP listener is ready. The
      // next announcement will retry without generating a UI-blocking scan.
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
      // Use the hostname fallback below.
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
      } catch (_) {
        // Discovery can still use the limited broadcast address.
      }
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

  Set<InternetAddress> _broadcastTargets() {
    final targets = <InternetAddress>{InternetAddress('255.255.255.255')};
    for (final address in localAddresses) {
      final parts = address.split('.');
      if (parts.length == 4) {
        targets.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
      }
    }
    return targets;
  }

  Map<String, dynamic> _discoveryMessage(String kind) => {
        'app': 'homeclip',
        'v': protocolVersion,
        'kind': kind,
        'room': settings.roomHash,
        'device': settings.deviceId,
        'name': settings.deviceName,
        'tcp': fixedPort,
      };

  void _sendDiscoveryPacket(
    String kind, {
    InternetAddress? target,
    int? targetPort,
  }) {
    final socket = _udp;
    if (socket == null) return;
    final payload = utf8.encode(jsonEncode(_discoveryMessage(kind)));

    try {
      if (target != null) {
        socket.send(payload, target, targetPort ?? discoveryPort);
        udpPacketsSent++;
      } else {
        for (final destination in _broadcastTargets()) {
          socket.send(payload, destination, discoveryPort);
          udpPacketsSent++;
        }
      }
    } catch (e) {
      discoveryError = 'UDP-Senden: $e';
    }
    onChanged();
  }

  Future<String> discoverNow() async {
    if (_discovering) return 'Gerätesuche läuft bereits.';
    _discovering = true;
    status = 'Suche HomeClip-Geräte …';
    onChanged();

    try {
      if (localAddresses.isEmpty) await _loadLocalAddresses();
      if (_udp == null) await _startUdpDiscovery();
      if (_udp == null) {
        _updateStatus();
        return 'UDP-Discovery ist nicht verfügbar. Direktverbindung über '
            'IP-Adresse bleibt möglich.';
      }

      _sendDiscoveryPacket('discover');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      _sendDiscoveryPacket('discover');
      await Future<void>.delayed(const Duration(milliseconds: 750));
      _sendDiscoveryPacket('announce');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      _updateStatus();
      if (_peers.isNotEmpty) unawaited(syncNow());
      return _peers.isEmpty
          ? 'Discovery gesendet. Noch kein HomeClip-Gerät geantwortet.'
          : '${_peers.length} HomeClip-Gerät(e) verbunden.';
    } finally {
      _discovering = false;
      onChanged();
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
    if (!_connecting.add(target)) return 'Verbindung zu $target läuft bereits.';

    try {
      final provisional = PeerEndpoint(
        deviceId: target,
        name: target,
        host: pieces.first,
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
      handshakeSucceeded++;
      if (remember) _manualTargets.add(target);
      if (!quiet) status = 'Verbunden mit $remoteName';
      onChanged();
      if (syncAfterConnect) unawaited(syncNow());
      return 'Verbunden mit $remoteName ($target)';
    } on FormatException {
      rethrow;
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
    if (targets.isEmpty) return;
    await Future.wait(
      targets.map((target) async {
        try {
          await connectDirect(
            target,
            remember: false,
            connectTimeout: const Duration(seconds: 2),
            requestTimeout: const Duration(seconds: 3),
            syncAfterConnect: false,
            quiet: true,
          );
        } catch (_) {
          // Device may be offline. Keep endpoint for a later retry.
        }
      }),
      eagerError: false,
    );
  }

  Future<void> notifyPeers() async {
    final currentPeers = peers;
    if (currentPeers.isEmpty) return;
    await Future.wait(
      currentPeers.map((peer) async {
        try {
          await _requestSingle(
            peer,
            {'t': 'poke'},
            connectTimeout: const Duration(seconds: 2),
            requestTimeout: const Duration(seconds: 3),
          );
        } catch (_) {
          // Regular sync/liveness handling will clean up unavailable peers.
        }
      }),
      eagerError: false,
    );
  }

  void _updateStatus() {
    if (!_started && _server == null) {
      status = 'Noch nicht gestartet';
    } else if (_peers.isEmpty) {
      status = _udp == null
          ? 'LAN aktiv · TCP $fixedPort · Discovery eingeschränkt'
          : 'LAN aktiv · warte auf HomeClip-Geräte';
    } else {
      status = 'Verbunden mit ${_peers.length} Gerät(en)';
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
            _updateStatus();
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
    final entries = response['items'] as List<dynamic>? ?? const [];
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
      ...peers.where((peer) => peer.deviceId != preferredPeer?.deviceId),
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
        // Try the next reachable peer.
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
    ClipItem? metadata;
    Object? error;

    final done = Completer<bool>();
    late final StreamSubscription<Map<String, dynamic>> subscription;
    subscription = reader.frames.listen(
      (frame) async {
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
      },
      onError: (Object e, StackTrace st) async {
        error = e;
        await chunks.close();
        if (!done.isCompleted) done.complete(false);
      },
      onDone: () async {
        if (!chunks.isClosed) await chunks.close();
        if (!done.isCompleted) done.complete(metadata != null);
      },
    );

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

  Future<void> _handleSocket(Socket socket) async {
    final writer = FrameWriter(socket, codec);
    final reader = FrameReader(socket, codec)..start();
    try {
      final request = await reader.frames.first.timeout(
        const Duration(seconds: 5),
      );
      switch (request['t']) {
        case 'hello':
          final remoteId = request['device'] as String?;
          final remoteName = request['name'] as String?;
          final remotePort = request['port'] as int? ?? fixedPort;
          final remoteHost = socket.remoteAddress.address;

          if (remoteId != null &&
              remoteId.isNotEmpty &&
              remoteId != settings.deviceId &&
              remoteName != null &&
              remotePort > 0 &&
              remotePort <= 65535 &&
              _isPrivateIPv4(remoteHost)) {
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

          await writer.send({
            't': 'hello',
            'v': protocolVersion,
            'device': settings.deviceId,
            'name': settings.deviceName,
            'port': fixedPort,
          });
          if (remoteId != null && remoteId != settings.deviceId) {
            unawaited(syncNow());
          }
          break;
        case 'index':
          await writer.send({
            't': 'index',
            'items': storage.allItems.map((item) => item.toNetworkJson()).toList(),
          });
          break;
        case 'poke':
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
          final file = File(path);
          var sequence = 0;
          await for (final bytes in file.openRead()) {
            var offset = 0;
            while (offset < bytes.length) {
              final end = offset + chunkSize < bytes.length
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
      // Wrong key, malformed request or disconnected peer: drop connection.
    } finally {
      socket.destroy();
    }
  }

  Future<void> stop() async {
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
    await _cleanupSockets();
    _peers.clear();
    _connecting.clear();
    _failedConnections.clear();
    _started = false;
    _startFuture = null;
    status = 'Gestoppt';
    onChanged();
  }

  Future<void> _cleanupSockets() async {
    try {
      await _udpSub?.cancel();
    } catch (_) {}
    _udpSub = null;
    _udp?.close();
    _udp = null;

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

typedef VoidCallback = void Function();
