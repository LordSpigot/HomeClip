class HlcStamp implements Comparable<HlcStamp> {
  const HlcStamp({
    required this.wallMillis,
    required this.counter,
    required this.nodeId,
  });

  final int wallMillis;
  final int counter;
  final String nodeId;

  String encode() =>
      '${wallMillis.toString().padLeft(16, '0')}-'
      '${counter.toString().padLeft(8, '0')}-$nodeId';

  static HlcStamp parse(String value) {
    final first = value.indexOf('-');
    final second = first < 0 ? -1 : value.indexOf('-', first + 1);
    if (first <= 0 || second <= first + 1 || second >= value.length - 1) {
      throw FormatException('Invalid HLC stamp: $value');
    }
    return HlcStamp(
      wallMillis: int.parse(value.substring(0, first)),
      counter: int.parse(value.substring(first + 1, second)),
      nodeId: value.substring(second + 1),
    );
  }

  static String legacy(DateTime instant, String nodeId) => HlcStamp(
        wallMillis: instant.toUtc().millisecondsSinceEpoch,
        counter: 0,
        nodeId: nodeId,
      ).encode();

  static int compareEncoded(String a, String b) {
    try {
      return parse(a).compareTo(parse(b));
    } catch (_) {
      return a.compareTo(b);
    }
  }

  @override
  int compareTo(HlcStamp other) {
    final wall = wallMillis.compareTo(other.wallMillis);
    if (wall != 0) return wall;
    final logical = counter.compareTo(other.counter);
    if (logical != 0) return logical;
    return nodeId.compareTo(other.nodeId);
  }
}

class HybridLogicalClock {
  HybridLogicalClock(this.nodeId);

  final String nodeId;
  int _lastWallMillis = 0;
  int _counter = 0;

  HlcStamp tick() {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (now > _lastWallMillis) {
      _lastWallMillis = now;
      _counter = 0;
    } else {
      _counter++;
    }
    return HlcStamp(
      wallMillis: _lastWallMillis,
      counter: _counter,
      nodeId: nodeId,
    );
  }

  void observe(HlcStamp remote) {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final localWall = _lastWallMillis;
    final maxWall = [now, localWall, remote.wallMillis].reduce(
      (a, b) => a > b ? a : b,
    );

    if (maxWall == localWall && maxWall == remote.wallMillis) {
      _counter = (_counter > remote.counter ? _counter : remote.counter) + 1;
    } else if (maxWall == localWall) {
      _counter++;
    } else if (maxWall == remote.wallMillis) {
      _counter = remote.counter + 1;
    } else {
      _counter = 0;
    }
    _lastWallMillis = maxWall;
  }

  void observeEncoded(String? value) {
    if (value == null || value.isEmpty) return;
    try {
      observe(HlcStamp.parse(value));
    } catch (_) {
      // Ignore malformed legacy values. New local ticks remain valid.
    }
  }
}
