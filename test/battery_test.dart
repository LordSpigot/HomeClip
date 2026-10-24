import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/battery_info.dart';
import 'package:homeclip/services/battery_service.dart';

void main() {
  group('ChargeEstimator', () {
    final t0 = DateTime.utc(2026, 10, 24, 12);

    test('needs some history before estimating', () {
      final e = ChargeEstimator()..add(t0, 40, charging: true);
      expect(e.minutesToFull(40), isNull);
      e.add(t0.add(const Duration(minutes: 1)), 41, charging: true);
      expect(e.minutesToFull(41), isNull, reason: 'only 1 % and 1 min so far');
    });

    test('1 % per minute from 40 %: 40 min to 80 %, then half speed', () {
      final e = ChargeEstimator();
      for (var i = 0; i <= 10; i++) {
        e.add(t0.add(Duration(minutes: i)), 40 + i, charging: true);
      }
      // At 50 %: 30 min fast (to 80 %) + 20 % at half speed (40 min) = 70 min.
      expect(e.minutesToFull(50), 70);
    });

    test('speed measured above 80 % is used as is', () {
      final e = ChargeEstimator();
      for (var i = 0; i <= 10; i++) {
        e.add(t0.add(Duration(minutes: i * 2)), 82 + i, charging: true);
      }
      // 0.5 % per minute, 8 % left.
      expect(e.minutesToFull(92), 16);
    });

    test('unplugging resets the history', () {
      final e = ChargeEstimator();
      for (var i = 0; i <= 5; i++) {
        e.add(t0.add(Duration(minutes: i)), 40 + i, charging: true);
      }
      e.add(t0.add(const Duration(minutes: 6)), 45, charging: false);
      e.add(t0.add(const Duration(minutes: 7)), 45, charging: true);
      expect(e.minutesToFull(45), isNull);
    });
  });

  group('BatteryInfo', () {
    test('round-trips through the network format', () {
      final info = BatteryInfo(
        level: 64,
        state: ChargeState.charging,
        measuredAt: DateTime.utc(2026, 10, 24, 12),
        minutesToFull: 42,
        estimated: true,
      );
      final parsed = BatteryInfo.tryParse(info.toJson())!;
      expect(parsed.level, 64);
      expect(parsed.state, ChargeState.charging);
      expect(parsed.minutesToFull, 42);
      expect(parsed.estimated, isTrue);
      expect(describeBattery(parsed), '64 % · lädt · voll in ca. 42 min');
    });

    test('garbage from other versions never throws', () {
      expect(BatteryInfo.tryParse('nope'), isNull);
      final odd = BatteryInfo.tryParse({'l': 250, 's': 'warp', 'm': -5})!;
      expect(odd.level, 100);
      expect(odd.state, ChargeState.unknown);
      expect(odd.minutesToFull, isNull);
    });

    test('human readable texts', () {
      expect(formatChargeDuration(75), '1 h 15 min');
      expect(formatChargeDuration(60), '1 h');
      final pc = BatteryInfo(level: null, state: ChargeState.noBattery, measuredAt: DateTime.utc(2026));
      expect(describeBattery(pc), 'Netzbetrieb (kein Akku)');
    });
  });
}
