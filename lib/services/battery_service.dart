import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/services.dart';

import '../models/battery_info.dart';

/// Reads this device's battery and estimates the time until full.
///
/// * Level and charging state: battery_plus (Android, iOS, Windows).
/// * Time until full: Android 9+ reports it itself (BatteryManager, via a
///   small channel added to MainActivity by tool/patch_platforms.py). iOS and
///   Windows have no such value, so it is estimated from how fast the level
///   rose while the app was open ([ChargeEstimator]).
class BatteryService {
  BatteryService({Battery? battery}) : _battery = battery ?? Battery();

  static const _channel = MethodChannel('homeclip/battery');
  static const sampleInterval = Duration(minutes: 1);

  final Battery _battery;
  final ChargeEstimator _estimator = ChargeEstimator();
  StreamSubscription<BatteryState>? _stateSub;
  Timer? _timer;
  BatteryInfo? _latest;
  bool _unsupported = false;

  /// Last known snapshot (cheap, synchronous; sent along with every sync).
  BatteryInfo? get latest => _latest;

  /// Called after every new reading.
  void Function(BatteryInfo info)? onChanged;

  void start() {
    if (_timer != null || _unsupported) return;
    unawaited(refresh());
    _timer = Timer.periodic(sampleInterval, (_) => unawaited(refresh()));
    try {
      _stateSub = _battery.onBatteryStateChanged.listen(
        (_) => unawaited(refresh()),
        onError: (Object _) {},
      );
    } catch (_) {}
  }

  /// Mobile apps in the background: stop sampling (battery friendly).
  void pause() {
    _timer?.cancel();
    _timer = null;
    unawaited(_stateSub?.cancel());
    _stateSub = null;
  }

  Future<void> dispose() async {
    pause();
  }

  Future<BatteryInfo?> refresh() async {
    if (_unsupported) return _latest;
    try {
      final state = await _battery.batteryState.timeout(const Duration(seconds: 3));
      int? level;
      try {
        level = await _battery.batteryLevel.timeout(const Duration(seconds: 3));
      } catch (_) {
        level = null;
      }
      final now = DateTime.now().toUtc();
      var charge = _map(state);
      // Windows PCs without battery report an invalid level.
      if (level == null || level < 0 || level > 100) {
        level = null;
        if (Platform.isWindows) charge = ChargeState.noBattery;
      }
      if (level != null && level >= 100 && charge == ChargeState.charging) {
        charge = ChargeState.full;
      }

      int? minutes;
      var estimated = false;
      if (charge == ChargeState.charging && level != null) {
        _estimator.add(now, level, charging: true);
        minutes = await _systemMinutesToFull();
        if (minutes == null) {
          minutes = _estimator.minutesToFull(level);
          estimated = minutes != null;
        }
      } else {
        _estimator.add(now, level ?? 0, charging: false);
      }

      final info = BatteryInfo(
        level: level,
        state: charge,
        measuredAt: now,
        minutesToFull: minutes,
        estimated: estimated,
      );
      _latest = info;
      onChanged?.call(info);
      return info;
    } on MissingPluginException {
      _unsupported = true;
      return null;
    } catch (_) {
      return _latest;
    }
  }

  Future<int?> _systemMinutesToFull() async {
    if (!Platform.isAndroid) return null;
    try {
      final ms = await _channel.invokeMethod<int>('chargeTimeRemaining');
      if (ms == null || ms <= 0) return null;
      return (ms / 60000).ceil();
    } catch (_) {
      return null;
    }
  }

  static ChargeState _map(BatteryState state) => switch (state) {
        BatteryState.charging => ChargeState.charging,
        BatteryState.full => ChargeState.full,
        BatteryState.connectedNotCharging => ChargeState.notCharging,
        BatteryState.discharging => ChargeState.discharging,
        BatteryState.unknown => ChargeState.unknown,
      };
}

/// Estimates minutes until 100 % from the recent charging speed.
///
/// Uses the samples of the current charging session from the last 30
/// minutes. Needs at least 2 percentage points and 2 minutes of history.
/// Phones charge more slowly above 80 % (battery protection), so that part
/// is assumed to take twice as long per percent.
class ChargeEstimator {
  static const window = Duration(minutes: 30);
  static const minSpan = Duration(minutes: 2);
  static const minRise = 2;

  final List<(DateTime, int)> _samples = [];

  void add(DateTime at, int level, {required bool charging}) {
    if (!charging) {
      _samples.clear();
      return;
    }
    // A drop while "charging" (e.g. weak charger under load) restarts.
    if (_samples.isNotEmpty && level < _samples.last.$2) _samples.clear();
    _samples.add((at, level));
    _samples.removeWhere((s) => at.difference(s.$1) > window);
  }

  int? minutesToFull(int level) {
    if (_samples.length < 2 || level >= 100) return level >= 100 ? 0 : null;
    final first = _samples.first;
    final last = _samples.last;
    final rise = last.$2 - first.$2;
    final span = last.$1.difference(first.$1);
    if (rise < minRise || span < minSpan) return null;
    final perMinute = rise / (span.inSeconds / 60);
    if (perMinute <= 0) return null;
    final double minutes;
    if (first.$2 >= 80) {
      // Speed was measured in the slow phase already: use it as is.
      minutes = (100 - level) / perMinute;
    } else {
      // Measured in the fast phase; above 80 % assume half speed.
      final fast = level < 80 ? 80 - level : 0;
      final slow = 100 - level - fast;
      minutes = fast / perMinute + slow / (perMinute / 2);
    }
    if (minutes.isNaN || minutes.isInfinite || minutes > 24 * 60) return null;
    return minutes.ceil();
  }
}
