import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:nsd/nsd.dart' as nsd;

import '../models/clip_item.dart';
import '../models/hlc.dart';
import '../models/peer.dart';
import 'frame_io.dart';
import 'net_errors.dart';
import 'secure_codec.dart';
import 'settings_service.dart';
import 'storage_service.dart';

typedef ChangeCallback = void Function();

/// Masterless HomeClip networking.
///
/// * Discovery: native DNS-SD/Bonjour (`_homeclip._tcp`). Every device
///   publishes its IPv4 addresses in the TXT record, so peers can connect by
///   IP and never depend on `.local` host name resolution (Android cannot
///   resolve those reliably).
/// * Transport: TCP [defaultPort], AES-256-GCM frames (see [SecureCodec]).
/// * Sync: one session per connection. Both sides compare a hash over all
///   `id → revision` pairs; only on mismatch the digests are exchanged and
///   exactly the missing/newer records travel – in both directions at once.
/// * Payloads: separate download queue, independent of the sync timeout.
/// * Everything is retried with backoff; nothing depends on a single lucky
///   discovery callback any more.
class P2PService {
  P2PService({
    required this.settings,
    required this.storage,
    required this.clock,
    required this.onChanged,
    this.port = defaultPort,
    this.enableDiscovery = true,
  }) : codec = SecureCodec(settings.networkKey);

  static const protocolVersion = '5';
  static const serviceType = '_homeclip._tcp';
  static const defaultPort = 45873;
  static const fixedPort = defaultPort;
  static const chunkSize = 256 * 1024;

  static const _connectTimeout = Duration(seconds: 3);
  static const _ioTimeout = Duration(seconds: 20);
  static const _maintenanceInterval = Duration(seconds: 30);
  static const _batchBytes = 512 * 1024;
  static final _validId = RegExp(r'^[A-Za-z0-9-]{1,64}$');
  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  AppSettings settings;
  final StorageService storage;
  final HybridLogicalClock clock;
  final ChangeCallback onChanged;
  final SecureCodec codec;
  final int port;
  final bool enableDiscovery;

  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSub;
  bool _serverAlive = false;
  Future<void>? _serverOp;
  nsd.Registration? _registration;
  nsd.Discovery? _discovery;
  String? _registeredIps;
  DateTime? _registrationRetryAt;
  DateTime? _discoveryRetryAt;
  bool _nsdBusy = false;

  Timer? _maintenanceTimer;
  Timer? _gossipTimer;
  Timer? _autoDownloadTimer;
  Future<void>? _startFuture;
  DateTime? _startedAt;

  bool _started = false;
  bool _stopping = false;
  bool _discovering = false;
  bool _maintenanceRunning = false;
  bool _targetQueueRunning = false;
  bool _autoDownloadRunning = false;

  final Map<String, PeerInfo> _peers = {};
  final Map<String, _Target> _targets = {};
  final Map<String, String> _knownNames = {};
  final Map<String, Future<bool>> _activeSyncs = {};
  final Set<String> _resyncRequested = {};
  final Map<String, Future<void>> _downloads = {};
  final Map<String, double> _progress = {};
  final Map<String, DateTime> _downloadBackoff = {};
  final Map<String, Set<String>> _payloadSources = {};
  final Set<String> _foreignRoomServices = {};
  final Set<String> _legacyHosts = {};
  final Set<String> _wrongKeyHosts = {};
  _Digest? _digestCache;
  DateTime _lastProgressNotify = _epoch;

  int servicesFound = 0;
  int servicesLost = 0;
  int handshakeSucceeded = 0;
  int handshakeFailed = 0;
  int syncSucceeded = 0;
  int syncFailed = 0;
  int inboundSessions = 0;
  int itemsReceived = 0;
  int itemsSent = 0;
  int invalidItems = 0;
  String? registrationError;
  String? discoveryError;
  String? serverError;
  String? lastInboundError;
  DateTime? lastSyncAt;

  List<String> localAddresses = [];

  // ---------------------------------------------------------------------------
  // Public state
  // ---------------------------------------------------------------------------

  int get localPort => _server?.port ?? 0;
  bool get scanning => _discovering;
  bool get started => _started;
  bool get syncing => _activeSyncs.isNotEmpty;
  bool get discoveryActive => _discovery != null;
  bool get registrationActive => _registration != null;
  bool get serverListening => _server != null && _serverAlive;
  int get foreignRoomCount => _foreignRoomServices.length;

  /// Peers that are currently reachable.
  List<PeerInfo> get peers =>
      _peers.values.where((p) => p.isOnline).toList(growable: false);

  /// All known peers, online first.
  List<PeerInfo> get knownPeers {
    final list = _peers.values.toList();
    list.sort((a, b) {
      if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<DiscoveryTargetView> get targets => _targets.values
      .where((t) => !t.isSelf)
      .map(
        (t) => DiscoveryTargetView(
          label: t.kind == _TargetKind.manual ? t.key : _shortServiceName(t.key),
          manual: t.kind == _TargetKind.manual,
          connected: t.deviceId != null && (_peers[t.deviceId]?.isOnline ?? false),
          deviceName: t.deviceId == null ? null : _knownNames[t.deviceId],
          error: t.lastError,
          attempts: t.attempts,
        ),
      )
      .toList(growable: false);

  bool isDownloading(String id) => _downloads.containsKey(id);
  double? downloadProgress(String id) => _progress[id];

  String? deviceNameFor(String deviceId) {
    if (deviceId == settings.deviceId) return null;
    return _knownNames[deviceId];
  }

  String get status {
    if (!_started) return _stopping ? 'Gestoppt' : 'Noch nicht gestartet';
    final online = peers.length;
    if (online > 0) {
      return online == 1
          ? 'Verbunden mit ${peers.first.name}'
          : 'Verbunden mit $online Geräten';
    }
    if (!serverListening) return 'TCP-Server nicht aktiv';
    if (_discovery == null) {
      return enableDiscovery
          ? 'Bereit · DNS-SD nicht verfügbar – Direktverbindung möglich'
          : 'Bereit · Direktverbindung';
    }
    return 'Bereit · suche HomeClip-Geräte …';
  }

  String get diagnosticSummary =>
      'Dienste gefunden $servicesFound / verloren $servicesLost · '
      'Handshakes $handshakeSucceeded ok / $handshakeFailed fehlgeschlagen · '
      'Sync $syncSucceeded ok / $syncFailed fehlgeschlagen · '
      'eingehend $inboundSessions · Einträge empfangen $itemsReceived / '
      'gesendet $itemsSent'
      '${invalidItems > 0 ? ' · ungültig $invalidItems' : ''}';

  /// Concrete, actionable hints for the diagnostics screen.
  List<String> get hints {
    final result = <String>[];
    if (serverError != null) {
      result.add('TCP-Server: $serverError');
    }
    if (_wrongKeyHosts.isNotEmpty) {
      result.add(
        'Ein Gerät (${_wrongKeyHosts.join(', ')}) verwendet einen anderen '
        'Netzwerkschlüssel. Schlüssel auf allen Geräten identisch eintragen.',
      );
    }
    if (_foreignRoomServices.isNotEmpty) {
      result.add(
        '${_foreignRoomServices.length} HomeClip-Gerät(e) mit anderem Schlüssel '
        'im Netz gefunden.',
      );
    }
    if (_legacyHosts.isNotEmpty) {
      result.add(
        'Veraltete HomeClip-Version auf ${_legacyHosts.join(', ')}. '
        'Bitte dort HomeClip aktualisieren.',
      );
    }
    if (Platform.isIOS &&
        (discoveryError != null ||
            _targets.values.any(
              (target) => target.lastError?.contains('erreichbar') ?? false,
            ))) {
      result.add(
        'iPhone/iPad: Einstellungen › Datenschutz & Sicherheit › Lokales '
        'Netzwerk › HomeClip muss eingeschaltet sein.',
      );
    }
    final startedAt = _startedAt;
    final runningLong = startedAt != null &&
        DateTime.now().difference(startedAt) > const Duration(seconds: 90);
    if (runningLong &&
        inboundSessions == 0 &&
        _peers.values.any((p) => p.lastOutboundOk != null)) {
      result.add(
        Platform.isWindows
            ? 'Noch keine eingehende Verbindung: Die Windows-Firewall blockiert '
                'vermutlich TCP $localPort. WLAN als „Privat“ einstufen und '
                'HomeClip für private Netzwerke zulassen.'
            : 'Noch keine eingehende Verbindung empfangen. Andere Geräte '
                'erreichen dieses Gerät eventuell nicht (Firewall/Gastnetz).',
      );
    }
    for (final peer in _peers.values) {
      if (peer.oneWayOnly) {
        result.add(
          '${peer.name} erreicht dieses Gerät, aber nicht umgekehrt '
          '(${peer.lastError ?? 'Verbindung blockiert'}). Firewall auf '
          '${peer.name} prüfen.',
        );
      }
    }
    final failing =
        _targets.values.where((target) => !target.isSelf && target.lastError != null);
    if (_discovery != null && _peers.isEmpty && failing.isNotEmpty) {
      result.add(
        'HomeClip-Gerät gefunden, Verbindung scheitert: ${failing.first.lastError}',
      );
    }
    return result;
  }

  void updateSettings(AppSettings value) {
    settings = value;
    _scheduleAutoDownloads();
  }

  void seedManualTargets(Iterable<String> values) {
    for (final value in values) {
      final endpoint = parseEndpoint(value);
      if (endpoint == null) continue;
      final key = '${endpoint.host}:${endpoint.port}';
      _targets.putIfAbsent(
        'manual:$key',
        () => _Target.manual(key, endpoint.host, endpoint.port),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> start() {
    if (_started) return Future<void>.value();
    final running = _startFuture;
    if (running != null) return running;
    final future = _startInternal();
    _startFuture = future;
    return future;
  }

  Future<void> _startInternal() async {
    _stopping = false;
    try {
      await _bindServer();
    } on SocketException catch (e) {
      _startFuture = null;
      throw StateError(
        'TCP-Port $port konnte nicht geöffnet werden: ${e.message}. '
        'Läuft HomeClip bereits in einem anderen Fenster?',
      );
    }
    _started = true;
    _startedAt = DateTime.now();
    await _refreshLocalAddresses();
    onChanged();

    // DNS-SD starts only now, after the first frame (see main.dart). On iOS
    // this is what presents the Local Network permission prompt.
    await _ensureNsd();
    _kickTargets();
    unawaited(_maintenance());
    _maintenanceTimer = Timer.periodic(
      _maintenanceInterval,
      (_) => unawaited(_maintenance()),
    );
  }

  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
    _gossipTimer?.cancel();
    _autoDownloadTimer?.cancel();
    await _stopNsd();
    await _closeServer();
    _peers.clear();
    _targets.removeWhere((_, t) => t.kind == _TargetKind.service);
    _started = false;
    _startFuture = null;
    onChanged();
  }

  /// Called when the app returns to the foreground.
  Future<void> refreshAfterResume({Duration? backgroundFor}) async {
    if (!_started || _stopping) return;
    final long = backgroundFor != null &&
        backgroundFor > const Duration(seconds: 20);
    // iOS reclaims listening sockets and Bonjour state of suspended apps.
    if (long && Platform.isIOS) {
      await _closeServer();
      await _stopNsd();
      _registrationRetryAt = null;
      _discoveryRetryAt = null;
    }
    for (final target in _targets.values) {
      target.nextAttempt = _epoch;
    }
    await _maintenance(forcePeers: true);
  }

  // ---------------------------------------------------------------------------
  // TCP server
  // ---------------------------------------------------------------------------

  Future<void> _bindServer() async {
    final server = await ServerSocket.bind(
      InternetAddress.anyIPv4,
      port,
      shared: false,
    ).timeout(const Duration(seconds: 4));
    _server = server;
    _serverAlive = true;
    serverError = null;
    _serverSub = server.listen(
      (socket) => unawaited(_handleSocket(socket)),
      onError: (Object e) {
        _serverAlive = false;
        serverError = '$e';
        onChanged();
      },
      onDone: () {
        _serverAlive = false;
        if (!_stopping) {
          serverError ??= 'Vom System geschlossen – wird neu geöffnet.';
          onChanged();
        }
      },
      cancelOnError: true,
    );
  }

  Future<void> _ensureServer() {
    final running = _serverOp;
    if (running != null) return running;
    final op = _ensureServerInternal().whenComplete(() => _serverOp = null);
    _serverOp = op;
    return op;
  }

  Future<void> _ensureServerInternal() async {
    if (_server != null && _serverAlive) return;
    await _closeServer();
    try {
      await _bindServer();
    } catch (e) {
      serverError = 'TCP-Port $port lässt sich nicht öffnen: ${_describe(e)}';
    }
  }

  Future<void> _closeServer() async {
    final sub = _serverSub;
    _serverSub = null;
    final server = _server;
    _server = null;
    _serverAlive = false;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await server?.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Local addresses
  // ---------------------------------------------------------------------------

  static final RegExp _virtualAdapter = RegExp(
    r'vethernet|virtual|vmware|vbox|hyper-v|wsl|docker|tailscale|zerotier|'
    r'utun|tun\d|tap|bridge|vpn|loopback',
    caseSensitive: false,
  );
  static final RegExp _cellularAdapter = RegExp(
    r'pdp_ip|rmnet|ccmni|wwan|mobile',
    caseSensitive: false,
  );

  Future<void> _refreshLocalAddresses() async {
    final scored = <String, int>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      ).timeout(const Duration(seconds: 5));
      for (final network in interfaces) {
        final name = network.name;
        var score = 10;
        if (_virtualAdapter.hasMatch(name)) score = 1;
        if (_cellularAdapter.hasMatch(name)) score = 2;
        for (final address in network.addresses) {
          if (isPrivateIPv4(address.address)) {
            scored[address.address] = score;
          }
        }
      }
    } catch (_) {
      // Hostname fallback below.
    }
    if (scored.isEmpty) {
      try {
        final fallback = await InternetAddress.lookup(
          Platform.localHostname,
          type: InternetAddressType.IPv4,
        ).timeout(const Duration(seconds: 3));
        for (final address in fallback) {
          if (isPrivateIPv4(address.address)) scored[address.address] = 5;
        }
      } catch (_) {}
    }
    final list = scored.keys.toList()
      ..sort((a, b) {
        final byScore = scored[b]!.compareTo(scored[a]!);
        return byScore != 0 ? byScore : a.compareTo(b);
      });
    localAddresses = list;

    // Re-publish when the advertised addresses changed (Wi-Fi switch, DHCP).
    final advertised = _advertisedIps();
    if (_registration != null && _registeredIps != advertised) {
      final registration = _registration;
      _registration = null;
      try {
        await nsd.unregister(registration!).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
  }

  String _advertisedIps() => localAddresses.take(4).join(',');

  static bool isPrivateIPv4(String address) {
    final ip = InternetAddress.tryParse(address);
    if (ip == null || ip.type != InternetAddressType.IPv4) return false;
    final bytes = ip.rawAddress;
    return bytes[0] == 10 ||
        (bytes[0] == 192 && bytes[1] == 168) ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31);
  }

  /// Orders connection candidates: same subnet as one of our interfaces
  /// first, then other private IPv4, host names, and finally the rest.
  List<String> _rankHosts(Iterable<String> hosts, {String? preferred}) {
    final locals = localAddresses
        .map(InternetAddress.tryParse)
        .whereType<InternetAddress>()
        .map((a) => a.rawAddress)
        .toList();
    int score(String host) {
      if (host == preferred) return 100;
      final ip = InternetAddress.tryParse(host);
      if (ip == null) return 3;
      if (ip.type != InternetAddressType.IPv4) return -10;
      final b = ip.rawAddress;
      if (b[0] == 127) return -5;
      if (b[0] == 169 && b[1] == 254) return -2;
      var best = 0;
      for (final local in locals) {
        var shared = 0;
        while (shared < 3 && local[shared] == b[shared]) {
          shared++;
        }
        final value = shared == 3 ? 20 : shared * 2;
        if (value > best) best = value;
      }
      return best + (isPrivateIPv4(host) ? 1 : 0);
    }

    final unique = hosts.where((h) => h.isNotEmpty).toSet().toList();
    unique.sort((a, b) => score(b).compareTo(score(a)));
    return unique;
  }

  // ---------------------------------------------------------------------------
  // DNS-SD
  // ---------------------------------------------------------------------------

  String get _roomPrefix => 'hc-${settings.roomHash.substring(0, 8)}-';

  String get _serviceName {
    final compact = settings.deviceId.replaceAll('-', '');
    final tail = compact.length >= 8 ? compact.substring(0, 8) : compact;
    return '$_roomPrefix$tail';
  }

  String _shortServiceName(String name) =>
      name.startsWith(_roomPrefix) ? 'DNS-SD ${name.substring(_roomPrefix.length)}' : name;

  static Uint8List _bytes(String value) => Uint8List.fromList(utf8.encode(value));

  Map<String, Uint8List?> _txtRecord() => {
        'id': _bytes(settings.deviceId),
        'v': _bytes(protocolVersion),
        if (localAddresses.isNotEmpty) 'ip': _bytes(_advertisedIps()),
      };

  bool _due(DateTime? retryAt) =>
      retryAt == null || !DateTime.now().isBefore(retryAt);

  Future<void> _ensureNsd() async {
    if (!enableDiscovery || _stopping || !_started || _nsdBusy) return;
    _nsdBusy = true;
    try {
      if (_registration == null && _due(_registrationRetryAt)) {
        final ips = _advertisedIps();
        try {
          _registration = await nsd
              .register(
                nsd.Service(
                  name: _serviceName,
                  type: serviceType,
                  port: localPort,
                  txt: _txtRecord(),
                ),
              )
              .timeout(const Duration(seconds: 10));
        } catch (_) {
          // Some platform implementations reject TXT records: publish without.
          _registration = await nsd
              .register(
                nsd.Service(name: _serviceName, type: serviceType, port: localPort),
              )
              .timeout(const Duration(seconds: 10));
        }
        _registeredIps = ips;
        registrationError = null;
        _registrationRetryAt = null;
      }
    } catch (e) {
      registrationError = _describeNsdError(e);
      _registrationRetryAt = DateTime.now().add(const Duration(seconds: 30));
    }

    try {
      if (_discovery == null && _due(_discoveryRetryAt)) {
        // autoResolve off + no plugin-side IP lookup: resolution happens in
        // our own serialised, retried queue below.
        final discovery = await nsd
            .startDiscovery(
              serviceType,
              autoResolve: false,
              ipLookupType: nsd.IpLookupType.none,
            )
            .timeout(const Duration(seconds: 10));
        discovery.addServiceListener(_onServiceEvent);
        _discovery = discovery;
        discoveryError = null;
        _discoveryRetryAt = null;
        for (final service in discovery.services) {
          _onFound(service);
        }
      }
    } catch (e) {
      discoveryError = _describeNsdError(e);
      _discoveryRetryAt = DateTime.now().add(const Duration(seconds: 30));
    } finally {
      _nsdBusy = false;
      onChanged();
    }
  }

  Future<void> _stopNsd() async {
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) {
      try {
        await nsd.stopDiscovery(discovery).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    final registration = _registration;
    _registration = null;
    if (registration != null) {
      try {
        await nsd.unregister(registration).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
  }

  String _describeNsdError(Object e) {
    if (e is TimeoutException) return 'Zeitüberschreitung';
    final text = '$e';
    final lower = text.toLowerCase();
    if (Platform.isIOS &&
        (text.contains('-65570') ||
            text.contains('-72008') ||
            lower.contains('noauth') ||
            lower.contains('policy'))) {
      return 'iOS verweigert den Zugriff auf das lokale Netzwerk';
    }
    return text;
  }

  FutureOr<void> _onServiceEvent(
    nsd.Service service,
    nsd.ServiceStatus serviceStatus,
  ) {
    if (_stopping) return null;
    final name = service.name;
    if (name == null) return null;
    if (serviceStatus == nsd.ServiceStatus.found) {
      servicesFound++;
      _onFound(service);
    } else if (serviceStatus == nsd.ServiceStatus.lost) {
      servicesLost++;
      final target = _targets.remove('service:$name');
      final peer = target?.deviceId == null ? null : _peers[target!.deviceId];
      // Android reports spurious "lost" events. Verify instead of dropping.
      if (peer != null) unawaited(_syncPeer(peer));
    }
    onChanged();
    return null;
  }

  void _onFound(nsd.Service service) {
    final name = service.name;
    if (name == null || !name.startsWith('hc-')) return;
    if (!name.startsWith(_roomPrefix)) {
      _foreignRoomServices.add(name);
      return;
    }
    if (name.startsWith(_serviceName)) return; // this device
    final key = 'service:$name';
    final target = _targets.putIfAbsent(key, () => _Target.service(name, service));
    target.service = service;
    target.nextAttempt = _epoch;
    _kickTargets();
  }

  // ---------------------------------------------------------------------------
  // Target queue (discovered services + manual endpoints), serialised
  // ---------------------------------------------------------------------------

  void _kickTargets() {
    if (_targetQueueRunning || !_started || _stopping) return;
    _targetQueueRunning = true;
    unawaited(_processTargets());
  }

  Future<void> _processTargets() async {
    try {
      while (_started && !_stopping) {
        final now = DateTime.now();
        _Target? next;
        for (final target in _targets.values) {
          if (target.isSelf || now.isBefore(target.nextAttempt)) continue;
          final peer = target.deviceId == null ? null : _peers[target.deviceId];
          if (peer != null && peer.isOnline) {
            target.nextAttempt = now.add(_maintenanceInterval);
            continue;
          }
          next = target;
          break;
        }
        if (next == null) break;
        await _attemptTarget(next);
      }
    } finally {
      _targetQueueRunning = false;
    }
  }

  Future<void> _attemptTarget(_Target target) async {
    target.attempts++;
    try {
      late final List<String> hosts;
      late final int targetPort;
      if (target.kind == _TargetKind.manual) {
        hosts = [target.host!];
        targetPort = target.port!;
      } else {
        var service = target.service!;
        final hasAddress = (service.host?.isNotEmpty ?? false) ||
            (service.addresses?.isNotEmpty ?? false) ||
            _txtString(service, 'ip') != null;
        if (service.port == null || !hasAddress) {
          service = await nsd.resolve(service).timeout(const Duration(seconds: 8));
          target.service = service;
        }
        if (_txtString(service, 'id') == settings.deviceId) {
          target.isSelf = true;
          return;
        }
        hosts = await _candidateHosts(service);
        targetPort = service.port ?? defaultPort;
        if (hosts.isEmpty) {
          throw const ProtocolException(
            'Dienst gefunden, aber ohne nutzbare IPv4-Adresse.',
          );
        }
      }
      final peer = await _connectAndSync(
        hosts,
        targetPort,
        source: target.kind == _TargetKind.manual
            ? PeerSource.manual
            : PeerSource.discovery,
      );
      target.deviceId = peer.deviceId;
      target.failures = 0;
      target.lastError = null;
      target.nextAttempt = DateTime.now().add(_maintenanceInterval);
    } on SelfConnectionException {
      target.isSelf = true;
    } catch (e) {
      target.failures++;
      target.lastError = _describe(e);
      target.nextAttempt = DateTime.now().add(_backoff(target.failures));
      // Force a fresh resolve next time; the address may have changed.
      final service = target.service;
      if (service != null && target.failures.isEven) {
        target.service = nsd.Service(name: service.name, type: service.type);
      }
    }
    onChanged();
  }

  String? _txtString(nsd.Service service, String key) {
    final value = service.txt?[key];
    if (value == null) return null;
    try {
      return utf8.decode(value);
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> _candidateHosts(nsd.Service service) async {
    final found = <String>{};
    final txtIps = _txtString(service, 'ip');
    if (txtIps != null) {
      for (final raw in txtIps.split(',')) {
        final ip = InternetAddress.tryParse(raw.trim());
        if (ip != null && ip.type == InternetAddressType.IPv4) found.add(ip.address);
      }
    }
    for (final address in service.addresses ?? const <InternetAddress>[]) {
      if (address.type == InternetAddressType.IPv4) found.add(address.address);
    }
    final host = service.host;
    if (host != null && host.isNotEmpty) {
      final name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
      final literal = InternetAddress.tryParse(name);
      if (literal != null) {
        if (literal.type == InternetAddressType.IPv4) found.add(literal.address);
      } else if (found.isEmpty) {
        try {
          final resolved = await InternetAddress.lookup(
            name,
            type: InternetAddressType.IPv4,
          ).timeout(const Duration(seconds: 4));
          for (final address in resolved) {
            found.add(address.address);
          }
        } catch (_) {}
        if (found.isEmpty) found.add(name);
      }
    }
    return _rankHosts(found);
  }

  /// 15 s, 30 s, 60 s, 120 s, then 4–5 min between attempts.
  Duration _backoff(int failures) {
    final step = failures < 1 ? 1 : (failures > 5 ? 5 : failures);
    final seconds = 15 * (1 << (step - 1));
    return Duration(seconds: seconds > 300 ? 300 : seconds);
  }

  // ---------------------------------------------------------------------------
  // Maintenance
  // ---------------------------------------------------------------------------

  Future<void> _maintenance({bool forcePeers = false}) async {
    if (!_started || _stopping || _maintenanceRunning) return;
    _maintenanceRunning = true;
    try {
      await _ensureServer();
      await _refreshLocalAddresses();
      await _ensureNsd();
      _kickTargets();
      await _syncPeers(force: forcePeers);
      _prunePeers();
      _scheduleAutoDownloads();
    } catch (e) {
      lastInboundError = 'Wartung: ${_describe(e)}';
    } finally {
      _maintenanceRunning = false;
      onChanged();
    }
  }

  void _prunePeers() {
    final now = DateTime.now();
    _peers.removeWhere((_, peer) {
      final contact = peer.lastContact;
      return contact == null ||
          now.difference(contact) > const Duration(minutes: 30);
    });
  }

  // ---------------------------------------------------------------------------
  // Public actions
  // ---------------------------------------------------------------------------

  /// User-triggered check: retries everything immediately.
  Future<String> discoverNow() async {
    if (_discovering) return 'Prüfung läuft bereits.';
    _discovering = true;
    onChanged();
    try {
      _registrationRetryAt = null;
      _discoveryRetryAt = null;
      for (final target in _targets.values) {
        target.nextAttempt = _epoch;
      }
      await _ensureServer();
      await _refreshLocalAddresses();
      await _ensureNsd();
      _kickTargets();
      await _syncPeers(force: true).timeout(
        const Duration(seconds: 6),
        onTimeout: () {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final online = peers;
      if (online.isNotEmpty) {
        return '${online.length} Gerät(e) online: '
            '${online.map((p) => p.name).join(', ')}.';
      }
      if (enableDiscovery && _discovery == null) {
        return 'DNS-SD konnte nicht gestartet werden'
            '${discoveryError == null ? '' : ' ($discoveryError)'}. '
            'Direktverbindung per IP bleibt möglich.';
      }
      final failing = _targets.values
          .where((t) => !t.isSelf && t.lastError != null)
          .toList();
      if (failing.isNotEmpty) {
        return 'HomeClip-Gerät gefunden, aber nicht erreichbar: '
            '${failing.first.lastError}';
      }
      if (_foreignRoomServices.isNotEmpty) {
        return 'Nur HomeClip-Geräte mit anderem Netzwerkschlüssel gefunden.';
      }
      return 'DNS-SD ist aktiv, aber noch kein anderes HomeClip-Gerät mit '
          'diesem Schlüssel gefunden.';
    } finally {
      _discovering = false;
      onChanged();
    }
  }

  static ({String host, int port})? parseEndpoint(String input) {
    final value = input.trim().replaceFirst(RegExp(r'^homeclip://'), '');
    final pieces = value.split(':');
    if (pieces.isEmpty || pieces.length > 2 || !isPrivateIPv4(pieces.first)) {
      return null;
    }
    final portValue = pieces.length == 2 ? int.tryParse(pieces[1]) : defaultPort;
    if (portValue == null || portValue < 1 || portValue > 65535) return null;
    return (host: pieces.first, port: portValue);
  }

  Future<String> connectDirect(String input) async {
    final endpoint = parseEndpoint(input);
    if (endpoint == null) {
      throw const FormatException(
        'Bitte eine private LAN-IP eingeben, z. B. 192.168.178.20:45873',
      );
    }
    final key = '${endpoint.host}:${endpoint.port}';
    final target = _targets.putIfAbsent(
      'manual:$key',
      () => _Target.manual(key, endpoint.host, endpoint.port),
    );
    try {
      final peer = await connectEndpoint(endpoint.host, endpoint.port,
          source: PeerSource.manual);
      target.deviceId = peer.deviceId;
      target.failures = 0;
      target.lastError = null;
      target.nextAttempt = DateTime.now().add(_maintenanceInterval);
      return 'Verbunden mit ${peer.name} ($key) – Abgleich abgeschlossen.';
    } on SelfConnectionException {
      _targets.remove('manual:$key');
      rethrow;
    } catch (e) {
      target.failures++;
      target.lastError = _describe(e);
      target.nextAttempt = DateTime.now().add(_backoff(target.failures));
      rethrow;
    }
  }

  /// Connects to [host]:[port], handshakes and synchronises once.
  Future<PeerInfo> connectEndpoint(
    String host,
    int port, {
    PeerSource source = PeerSource.manual,
  }) =>
      _connectAndSync([host], port, source: source);

  /// Pushes local changes to every reachable peer right away.
  Future<void> notifyPeers() => _syncPeers(force: true, onlineOnly: true);

  /// Synchronises with all known peers (pull-to-refresh / sync button).
  Future<void> syncNow() => _syncPeers(force: true);

  // ---------------------------------------------------------------------------
  // Outbound sync
  // ---------------------------------------------------------------------------

  Future<void> _syncPeers({bool force = false, bool onlineOnly = false}) async {
    if (!_started || _stopping) return;
    final now = DateTime.now();
    final due = _peers.values.where((peer) {
      if (onlineOnly && !peer.isOnline) return false;
      if (force) return true;
      final next = peer.nextAttempt;
      return next == null || !now.isBefore(next);
    }).toList();
    if (due.isEmpty) return;
    await Future.wait(due.map(_syncPeer));
  }

  /// One sync per peer at a time; a request during a running sync is
  /// remembered and executed right after, so no change is ever dropped.
  Future<bool> _syncPeer(PeerInfo peer) {
    final running = _activeSyncs[peer.deviceId];
    if (running != null) {
      _resyncRequested.add(peer.deviceId);
      return running;
    }
    final future = _syncPeerLoop(peer);
    _activeSyncs[peer.deviceId] = future;
    onChanged();
    return future.whenComplete(() {
      _activeSyncs.remove(peer.deviceId);
      onChanged();
    });
  }

  Future<bool> _syncPeerLoop(PeerInfo peer) async {
    var ok = false;
    do {
      _resyncRequested.remove(peer.deviceId);
      ok = await _syncPeerOnce(peer);
    } while (ok && !_stopping && _resyncRequested.contains(peer.deviceId));
    return ok;
  }

  Future<bool> _syncPeerOnce(PeerInfo peer) async {
    final hosts = _rankHosts(
      [peer.host, ...peer.candidates],
      preferred: peer.failures == 0 ? peer.host : null,
    );
    try {
      final result = await _connectAndSync(
        hosts,
        peer.port,
        source: peer.sources.isEmpty ? PeerSource.discovery : peer.sources.first,
        expectedDeviceId: peer.deviceId,
      );
      return result.deviceId == peer.deviceId;
    } catch (e) {
      peer.failures++;
      peer.lastError = _describe(e);
      peer.nextAttempt = DateTime.now().add(_backoff(peer.failures));
      return false;
    }
  }

  Future<FrameConnection?> _tryConnect(
    String host,
    int port,
    void Function(Object error) onError,
  ) async {
    try {
      return await FrameConnection.connect(
        host,
        port,
        codec,
        timeout: _connectTimeout,
      );
    } catch (e) {
      onError(e);
      return null;
    }
  }

  Future<PeerInfo> _connectAndSync(
    List<String> hosts,
    int port, {
    required PeerSource source,
    String? expectedDeviceId,
  }) async {
    Object? lastError;
    for (final host in hosts) {
      final conn = await _tryConnect(host, port, (e) => lastError = e);
      if (conn == null) continue;
      try {
        final remote = await _clientSession(conn);
        handshakeSucceeded++;
        syncSucceeded++;
        lastSyncAt = DateTime.now();
        final peer = _upsertPeer(remote, host: host, source: source);
        for (final candidate in hosts) {
          if (candidate != host) peer.addCandidate(candidate);
        }
        peer.addCandidate(host);
        peer.host = host;
        peer.lastOutboundOk = DateTime.now();
        peer.failures = 0;
        peer.lastError = null;
        peer.nextAttempt = DateTime.now().add(_maintenanceInterval);
        if (expectedDeviceId != null && remote.deviceId != expectedDeviceId) {
          // The address now belongs to another device (DHCP reassignment).
          _peers[expectedDeviceId]?.candidates.remove(host);
          lastError = const ProtocolException(
            'Adresse gehört inzwischen zu einem anderen Gerät.',
          );
          continue;
        }
        return peer;
      } catch (e) {
        lastError = e;
        if (e is LegacyPeerException) _legacyHosts.add(host);
        if (e is WrongKeyException) _wrongKeyHosts.add(host);
        if (e is! SelfConnectionException) {
          handshakeFailed++;
          syncFailed++;
        }
        // Wrong key, old version or our own address: other IPs won't help.
        if (e is HomeClipNetException && e is! PeerClosedException) rethrow;
      } finally {
        await conn.close();
      }
    }
    final error = lastError;
    if (error is HomeClipNetException) throw error;
    throw HomeClipNetException(
      '${hosts.length == 1 ? hosts.first : hosts.join(' / ')}:$port – '
      '${error == null ? 'keine Adresse verfügbar' : _describe(error)}',
    );
  }

  PeerInfo _upsertPeer(
    _RemoteHello remote, {
    required String host,
    required PeerSource source,
  }) {
    final peer = _peers.putIfAbsent(
      remote.deviceId,
      () => PeerInfo(
        deviceId: remote.deviceId,
        name: remote.name,
        host: host,
        port: remote.port,
      ),
    );
    peer.name = remote.name;
    peer.port = remote.port;
    peer.sources.add(source);
    _knownNames[remote.deviceId] = remote.name;
    return peer;
  }

  Map<String, dynamic> _helloMessage(String digestHash) => {
        't': 'hello',
        'v': protocolVersion,
        'device': settings.deviceId,
        'name': settings.deviceName,
        'port': localPort,
        'digest': digestHash,
      };

  Future<Map<String, dynamic>> _nextMap(
    FrameConnection conn, {
    Duration timeout = _ioTimeout,
  }) async {
    final frame = await conn.next(timeout: timeout);
    if (frame == null) throw const PeerClosedException();
    final message = frame.map;
    if (message['t'] == 'error') {
      final text = message['message'];
      final code = message['code'];
      if (code == 'self') throw const SelfConnectionException();
      throw RemoteErrorException(
        text is String ? 'Gegenstelle meldet: $text' : 'Gegenstelle meldet einen Fehler.',
        code: code is String ? code : null,
      );
    }
    return message;
  }

  /// Client side of a sync session.
  Future<_RemoteHello> _clientSession(FrameConnection conn) async {
    final digest = _localDigest();
    await conn.send(_helloMessage(digest.hash));
    final reply = await _nextMap(conn);
    if (reply['t'] != 'hello') {
      throw const ProtocolException('Gegenstelle antwortet nicht mit HomeClip.');
    }
    final remote = _RemoteHello.parse(reply, fallbackPort: conn.socket.remotePort);
    if (remote.deviceId == settings.deviceId) {
      throw const SelfConnectionException();
    }
    _knownNames[remote.deviceId] = remote.name;

    if (reply['digest'] == digest.hash) {
      await conn.send({'t': 'bye'});
      return remote;
    }

    await conn.send({'t': 'digest', 'entries': digest.entries});
    final incoming = <dynamic>[];
    var wanted = const <dynamic>[];
    var gotWant = false;
    while (!gotWant) {
      final message = await _nextMap(conn);
      final type = message['t'];
      if (type == 'items') {
        incoming.addAll(message['items'] as List<dynamic>? ?? const []);
      } else if (type == 'want') {
        wanted = message['ids'] as List<dynamic>? ?? const [];
        gotWant = true;
      } else {
        throw ProtocolException('Unerwartete Nachricht „$type“ im Abgleich.');
      }
    }

    await _mergeIncoming(incoming, remote.deviceId);

    final outgoing = <ClipItem>[];
    for (final id in wanted) {
      if (id is! String) continue;
      final item = storage.byId(id);
      if (item != null) outgoing.add(item);
    }
    for (final batch in _batches(outgoing)) {
      await conn.send({'t': 'items', 'items': batch});
    }
    itemsSent += outgoing.length;
    await conn.send({'t': 'end'});
    final done = await _nextMap(conn);
    if (done['t'] != 'ok') {
      throw const ProtocolException('Abgleich wurde nicht bestätigt.');
    }
    return remote;
  }

  // ---------------------------------------------------------------------------
  // Inbound
  // ---------------------------------------------------------------------------

  Future<void> _handleSocket(Socket socket) async {
    if (_stopping) {
      socket.destroy();
      return;
    }
    final conn = FrameConnection(socket, codec);
    try {
      final first = await conn.next(timeout: const Duration(seconds: 8));
      if (first == null) return;
      final message = first.map;
      switch (message['t']) {
        case 'hello':
          await _serveSyncSession(conn, message);
        case 'get':
          await _serveGet(conn, message);
        default:
          await conn.send({'t': 'error', 'message': 'Unbekannte Anfrage'});
      }
      await conn.close();
    } on LegacyPeerException {
      _legacyHosts.add(conn.remoteHost);
      try {
        await conn.sendLegacy({
          't': 'error',
          'message': 'Dieses Gerät benötigt HomeClip 0.5 oder neuer – '
              'bitte aktualisieren.',
        });
        await conn.close();
      } catch (_) {}
    } on WrongKeyException {
      _wrongKeyHosts.add(conn.remoteHost);
      try {
        await conn.sendKeyMismatch();
        await conn.close();
      } catch (_) {}
    } catch (e) {
      lastInboundError = '${conn.remoteHost}: ${_describe(e)}';
    } finally {
      conn.destroy();
      onChanged();
    }
  }

  Future<void> _serveSyncSession(
    FrameConnection conn,
    Map<String, dynamic> hello,
  ) async {
    final remote = _RemoteHello.parse(hello, fallbackPort: defaultPort);
    if (remote.deviceId == settings.deviceId) {
      await conn.send({
        't': 'error',
        'code': 'self',
        'message': 'Verbindung zu sich selbst',
      });
      return;
    }
    inboundSessions++;
    final peer = _upsertPeer(remote, host: conn.remoteHost, source: PeerSource.inbound);
    peer.addCandidate(conn.remoteHost);
    // Keep a working outbound address; otherwise learn the inbound one.
    if (peer.lastOutboundOk == null || peer.failures > 0) {
      peer.host = conn.remoteHost;
    }
    peer.lastInbound = DateTime.now();

    final digest = _localDigest();
    await conn.send(_helloMessage(digest.hash));
    final request = await _nextMap(conn);
    if (request['t'] == 'bye') {
      lastSyncAt = DateTime.now();
      return;
    }
    if (request['t'] != 'digest') {
      throw const ProtocolException('Digest erwartet.');
    }
    final theirs = request['entries'] is Map
        ? Map<String, dynamic>.from(request['entries'] as Map)
        : <String, dynamic>{};

    final send = <ClipItem>[];
    for (final item in storage.allItems) {
      final rev = theirs[item.id];
      if (rev is! String || HlcStamp.compareEncoded(item.revisionHlc, rev) > 0) {
        send.add(item);
      }
    }
    final want = <String>[];
    for (final entry in theirs.entries) {
      final rev = entry.value;
      if (rev is! String || !_validId.hasMatch(entry.key)) continue;
      final local = storage.byId(entry.key);
      if (local == null || HlcStamp.compareEncoded(rev, local.revisionHlc) > 0) {
        want.add(entry.key);
      }
    }

    for (final batch in _batches(send)) {
      await conn.send({'t': 'items', 'items': batch});
    }
    itemsSent += send.length;
    await conn.send({'t': 'want', 'ids': want});

    final incoming = <dynamic>[];
    while (true) {
      final message = await _nextMap(conn);
      if (message['t'] == 'end') break;
      if (message['t'] != 'items') {
        throw ProtocolException('Unerwartete Nachricht „${message['t']}“.');
      }
      incoming.addAll(message['items'] as List<dynamic>? ?? const []);
    }
    await _mergeIncoming(incoming, remote.deviceId);
    await conn.send({'t': 'ok'});
    lastSyncAt = DateTime.now();
    syncSucceeded++;
  }

  Future<void> _serveGet(
    FrameConnection conn,
    Map<String, dynamic> request,
  ) async {
    final id = request['id'];
    final item = id is String ? storage.byId(id) : null;
    final path = item == null ? null : storage.payloadPath(item);
    if (item == null ||
        item.isDeleted ||
        item.isText ||
        path == null ||
        !await File(path).exists()) {
      await conn.send({'t': 'missing'});
      return;
    }
    final file = File(path);
    final size = await file.length();
    await conn.send({
      't': 'file_meta',
      'size': size,
      'revisionHlc': item.revisionHlc,
    });
    final buffer = BytesBuilder(copy: false);
    await for (final data in file.openRead()) {
      buffer.add(data);
      if (buffer.length >= chunkSize) {
        await conn.sendBytes(buffer.takeBytes());
      }
    }
    if (buffer.isNotEmpty) await conn.sendBytes(buffer.takeBytes());
    await conn.send({'t': 'done', 'size': size});
    final peer = _peers[request['device']];
    if (peer != null) peer.lastInbound = DateTime.now();
  }

  // ---------------------------------------------------------------------------
  // Merge + digest
  // ---------------------------------------------------------------------------

  _Digest _localDigest() {
    final cached = _digestCache;
    if (cached != null && cached.version == storage.version) return cached;
    final entries = <String, String>{
      for (final item in storage.allItems) item.id: item.revisionHlc,
    };
    final keys = entries.keys.toList()..sort();
    final buffer = StringBuffer();
    for (final key in keys) {
      buffer
        ..write(key)
        ..write('=')
        ..write(entries[key])
        ..write('\n');
    }
    final hash = sha256.convert(utf8.encode(buffer.toString())).toString();
    final digest = _Digest(storage.version, hash, entries);
    _digestCache = digest;
    return digest;
  }

  Iterable<List<Map<String, dynamic>>> _batches(Iterable<ClipItem> items) sync* {
    var batch = <Map<String, dynamic>>[];
    var size = 0;
    for (final item in items) {
      final estimate = 320 +
          (item.text?.length ?? 0) * 2 +
          (item.fileName?.length ?? 0) * 2 +
          (item.mimeType?.length ?? 0);
      if (batch.isNotEmpty && size + estimate > _batchBytes) {
        yield batch;
        batch = <Map<String, dynamic>>[];
        size = 0;
      }
      batch.add(item.toNetworkJson());
      size += estimate;
    }
    if (batch.isNotEmpty) yield batch;
  }

  Future<void> _mergeIncoming(List<dynamic> raw, String sourceDeviceId) async {
    if (raw.isEmpty) return;
    final items = <ClipItem>[];
    for (final entry in raw) {
      if (entry is! Map) {
        invalidItems++;
        continue;
      }
      try {
        final map = Map<String, dynamic>.from(entry);
        final hasPayload = map.remove('hasPayload') == true;
        map.remove('localFileName');
        final item = ClipItem.fromJson(map);
        if (!_validId.hasMatch(item.id)) {
          invalidItems++;
          continue;
        }
        clock.observeEncoded(item.revisionHlc);
        items.add(item);
        if (hasPayload) {
          _payloadSources.putIfAbsent(item.id, () => <String>{}).add(sourceDeviceId);
        }
      } catch (_) {
        invalidItems++;
      }
    }
    itemsReceived += items.length;
    if (items.isEmpty) return;
    final changed = await storage.mergeRemoteBatch(items);
    if (changed.isEmpty) return;
    onChanged();
    _scheduleGossip();
    _scheduleAutoDownloads();
  }

  /// Forwards fresh changes to the other peers, so devices that cannot reach
  /// each other directly still converge. Terminates by itself: once all
  /// digests match, sessions end after the hello exchange.
  void _scheduleGossip() {
    _gossipTimer?.cancel();
    _gossipTimer = Timer(const Duration(milliseconds: 1200), () {
      unawaited(_syncPeers(force: true, onlineOnly: true));
    });
  }

  // ---------------------------------------------------------------------------
  // Payload downloads
  // ---------------------------------------------------------------------------

  void _scheduleAutoDownloads() {
    if (!_started || _stopping) return;
    _autoDownloadTimer?.cancel();
    _autoDownloadTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_runAutoDownloads()),
    );
  }

  Future<void> _runAutoDownloads() async {
    if (_autoDownloadRunning || !_started) return;
    _autoDownloadRunning = true;
    try {
      while (_started && !_stopping) {
        final next = _nextAutoDownload();
        if (next == null) break;
        try {
          await download(next.id);
        } catch (_) {
          // Visible on the card via "Laden"; retried later with backoff.
        }
        final after = storage.byId(next.id);
        if (after == null || !after.hasLocalPayload) {
          _downloadBackoff[next.id] =
              DateTime.now().add(const Duration(minutes: 2));
        }
      }
    } finally {
      _autoDownloadRunning = false;
    }
  }

  ClipItem? _nextAutoDownload() {
    if (peers.isEmpty) return null;
    final now = DateTime.now();
    for (final item in storage.visibleItems) {
      if (item.isText || item.hasLocalPayload) continue;
      if (item.sizeBytes > settings.autoDownloadBytes) continue;
      if (_downloads.containsKey(item.id)) continue;
      final retry = _downloadBackoff[item.id];
      if (retry != null && now.isBefore(retry)) continue;
      return item;
    }
    return null;
  }

  Future<void> download(String id) {
    final running = _downloads[id];
    if (running != null) return running;
    final future = _downloadInternal(id).whenComplete(() {
      _downloads.remove(id);
      _progress.remove(id);
      onChanged();
    });
    _downloads[id] = future;
    _progress[id] = 0;
    onChanged();
    return future;
  }

  Future<void> _downloadInternal(String id) async {
    final item = storage.byId(id);
    if (item == null || item.isDeleted) {
      throw const HomeClipNetException('Der Eintrag existiert nicht mehr.');
    }
    if (item.hasLocalPayload) return;
    final sources = _payloadSources[id] ?? const <String>{};
    final candidates = peers.toList()
      ..sort((a, b) {
        final aHas = sources.contains(a.deviceId) ? 0 : 1;
        final bHas = sources.contains(b.deviceId) ? 0 : 1;
        return aHas.compareTo(bHas);
      });
    if (candidates.isEmpty) {
      throw const HomeClipNetException(
        'Kein anderes Gerät online, das die Datei liefern könnte.',
      );
    }
    Object? lastError;
    for (final peer in candidates) {
      try {
        if (await _downloadFrom(peer, item)) return;
      } catch (e) {
        lastError = e;
      }
    }
    throw HomeClipNetException(
      lastError == null
          ? 'Die Datei liegt derzeit auf keinem erreichbaren Gerät.'
          : 'Download fehlgeschlagen: ${_describe(lastError)}',
    );
  }

  Future<bool> _downloadFrom(PeerInfo peer, ClipItem item) async {
    final conn = await FrameConnection.connect(
      peer.host,
      peer.port,
      codec,
      timeout: const Duration(seconds: 4),
    );
    StreamController<List<int>>? sink;
    Future<ClipItem?>? write;
    try {
      await conn.send({
        't': 'get',
        'v': protocolVersion,
        'device': settings.deviceId,
        'id': item.id,
      });
      final meta = await _nextMap(conn);
      if (meta['t'] == 'missing') return false;
      if (meta['t'] != 'file_meta') {
        throw const ProtocolException('Unerwartete Antwort auf Dateianfrage.');
      }
      final size = (meta['size'] as num?)?.toInt() ?? -1;

      final controller = StreamController<List<int>>();
      sink = controller;
      final writeFuture = storage.writePayload(item, controller.stream);
      write = writeFuture;
      // Mark as handled; the error is awaited below.
      unawaited(writeFuture.then((_) {}, onError: (Object _) {}));

      var received = 0;
      while (true) {
        final frame = await conn.next(timeout: const Duration(seconds: 30));
        if (frame == null) throw const PeerClosedException();
        final bytes = frame.bytes;
        if (bytes != null) {
          received += bytes.length;
          if (size >= 0 && received > size) {
            throw const ProtocolException('Mehr Daten als angekündigt.');
          }
          controller.add(bytes);
          _progress[item.id] = size > 0 ? received / size : 0;
          _notifyProgress();
          continue;
        }
        final message = frame.map;
        if (message['t'] == 'done') break;
        if (message['t'] == 'error') {
          throw RemoteErrorException('Gegenstelle meldet: ${message['message']}');
        }
        throw ProtocolException('Unerwartete Nachricht „${message['t']}“.');
      }
      if (size >= 0 && received != size) {
        throw ProtocolException(
          'Unvollständige Datei ($received von $size Bytes).',
        );
      }
      await controller.close();
      final stored = await writeFuture;
      peer.lastOutboundOk = DateTime.now();
      return stored != null;
    } catch (e) {
      final controller = sink;
      if (controller != null && !controller.isClosed) {
        controller.addError(e);
        await controller.close();
      }
      final pending = write;
      if (pending != null) {
        try {
          await pending;
        } catch (_) {}
      }
      rethrow;
    } finally {
      conn.destroy();
    }
  }

  void _notifyProgress() {
    final now = DateTime.now();
    if (now.difference(_lastProgressNotify) > const Duration(milliseconds: 120)) {
      _lastProgressNotify = now;
      onChanged();
    }
  }

  // ---------------------------------------------------------------------------
  // Error texts
  // ---------------------------------------------------------------------------

  String _describe(Object error) {
    if (error is HomeClipNetException) return error.message;
    if (error is TimeoutException) return 'Zeitüberschreitung';
    if (error is SocketException) {
      final code = error.osError?.errorCode;
      final text = '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
      if (code == 111 || code == 61 || code == 10061 || text.contains('refused')) {
        return 'Verbindung abgelehnt (HomeClip läuft dort nicht oder Firewall)';
      }
      if (code == 110 || code == 60 || code == 10060 || text.contains('timed out')) {
        return 'Zeitüberschreitung (Gerät schläft, anderes Netz oder Firewall)';
      }
      if (code == 113 || code == 65 || code == 10065 || text.contains('no route')) {
        return Platform.isIOS
            ? 'Host nicht erreichbar – iOS-Freigabe „Lokales Netzwerk“ prüfen'
            : 'Host nicht erreichbar';
      }
      if (code == 101 || code == 51 || code == 10051) {
        return 'Netzwerk nicht erreichbar';
      }
      if (text.contains('host lookup') || text.contains('nodename')) {
        return 'Gerätename konnte nicht aufgelöst werden';
      }
      final detail = error.osError?.message;
      return detail == null || detail.isEmpty
          ? error.message
          : '${error.message} ($detail)';
    }
    return '$error';
  }
}

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

class DiscoveryTargetView {
  const DiscoveryTargetView({
    required this.label,
    required this.manual,
    required this.connected,
    required this.attempts,
    this.deviceName,
    this.error,
  });

  final String label;
  final bool manual;
  final bool connected;
  final int attempts;
  final String? deviceName;
  final String? error;
}

enum _TargetKind { service, manual }

class _Target {
  _Target.service(this.key, nsd.Service this.service)
      : kind = _TargetKind.service,
        host = null,
        port = null;

  _Target.manual(this.key, String this.host, int this.port)
      : kind = _TargetKind.manual,
        service = null;

  final _TargetKind kind;
  final String key;
  nsd.Service? service;
  final String? host;
  final int? port;
  String? deviceId;
  bool isSelf = false;
  int failures = 0;
  int attempts = 0;
  DateTime nextAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  String? lastError;
}

class _RemoteHello {
  const _RemoteHello(this.deviceId, this.name, this.port);

  final String deviceId;
  final String name;
  final int port;

  static _RemoteHello parse(
    Map<String, dynamic> message, {
    required int fallbackPort,
  }) {
    final version = message['v'];
    if (version != P2PService.protocolVersion) {
      throw ProtocolException(
        'Gegenstelle spricht HomeClip-Protokoll v$version, erwartet '
        'v${P2PService.protocolVersion}. Bitte alle Geräte aktualisieren.',
      );
    }
    final id = message['device'];
    final name = message['name'];
    final port = message['port'];
    if (id is! String || id.isEmpty || id.length > 80) {
      throw const ProtocolException('Ungültige Geräte-ID der Gegenstelle.');
    }
    final portValue = port is num ? port.toInt() : fallbackPort;
    return _RemoteHello(
      id,
      name is String && name.trim().isNotEmpty ? name.trim() : 'HomeClip-Gerät',
      portValue >= 1 && portValue <= 65535 ? portValue : fallbackPort,
    );
  }
}

class _Digest {
  const _Digest(this.version, this.hash, this.entries);

  final int version;
  final String hash;
  final Map<String, String> entries;
}
