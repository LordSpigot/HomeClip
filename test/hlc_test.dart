import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/hlc.dart';

void main() {
  test('HLC ticks are strictly monotonic on one node', () {
    final clock = HybridLogicalClock('node-a');
    final a = clock.tick();
    final b = clock.tick();
    expect(b.compareTo(a), greaterThan(0));
  });

  test('observing a future remote timestamp moves local clock forward', () {
    final clock = HybridLogicalClock('node-a');
    final remote = HlcStamp(
      wallMillis: DateTime.now().millisecondsSinceEpoch + 5000,
      counter: 9,
      nodeId: 'node-b',
    );
    clock.observe(remote);
    final next = clock.tick();
    expect(next.compareTo(remote), greaterThan(0));
  });

  test('encoded timestamps preserve comparison order', () {
    const a = HlcStamp(wallMillis: 100, counter: 1, nodeId: 'a');
    const b = HlcStamp(wallMillis: 100, counter: 2, nodeId: 'a');
    expect(HlcStamp.compareEncoded(a.encode(), b.encode()), lessThan(0));
  });
}
