enum PeerSource { discovery, manual, inbound }

/// A known equal HomeClip peer. There is no master; this only tracks how the
/// peer can be reached and how healthy the connection currently is.
class PeerInfo {
  PeerInfo({
    required this.deviceId,
    required this.name,
    required this.host,
    required this.port,
  });

  static const onlineWindow = Duration(seconds: 100);

  final String deviceId;
  String name;
  String host;
  int port;

  /// Addresses that reached this peer before, most recent last.
  final Set<String> candidates = <String>{};
  final Set<PeerSource> sources = <PeerSource>{};

  DateTime? lastOutboundOk;
  DateTime? lastInbound;
  DateTime? nextAttempt;
  String? lastError;
  int failures = 0;

  DateTime? get lastContact {
    final outbound = lastOutboundOk;
    final inbound = lastInbound;
    if (outbound == null) return inbound;
    if (inbound == null) return outbound;
    return outbound.isAfter(inbound) ? outbound : inbound;
  }

  bool _recent(DateTime? value) =>
      value != null && DateTime.now().difference(value) < onlineWindow;

  /// Online = recently reachable from here, or the peer recently reached us
  /// (e.g. when a firewall only blocks one direction).
  bool get isOnline =>
      (_recent(lastOutboundOk) && failures < 2) || _recent(lastInbound);

  /// Inbound works but our own connections fail: typical one-way firewall.
  bool get oneWayOnly =>
      _recent(lastInbound) && failures >= 2 && !_recent(lastOutboundOk);

  String get endpoint => '$host:$port';

  void addCandidate(String value) {
    candidates.remove(value);
    candidates.add(value);
    while (candidates.length > 8) {
      candidates.remove(candidates.first);
    }
  }

  @override
  String toString() => '$name ($host:$port)';
}
