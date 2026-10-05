class PeerEndpoint {
  const PeerEndpoint({
    required this.deviceId,
    required this.name,
    required this.host,
    required this.port,
  });

  final String deviceId;
  final String name;
  final String host;
  final int port;

  @override
  String toString() => '$name ($host:$port)';
}
