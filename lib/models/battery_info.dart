/// Battery snapshot of one device, exchanged between HomeClip peers.
enum ChargeState { charging, full, notCharging, discharging, noBattery, unknown }

class BatteryInfo {
  const BatteryInfo({
    required this.level,
    required this.state,
    required this.measuredAt,
    this.minutesToFull,
    this.estimated = false,
  });

  /// 0-100, null when the device has no battery or the level is unknown.
  final int? level;
  final ChargeState state;
  final DateTime measuredAt;

  /// Remaining time until 100 % while charging; null when unknown.
  final int? minutesToFull;

  /// true = computed from the charging history ("ca."), false = from the OS.
  final bool estimated;

  bool get isCharging => state == ChargeState.charging;

  Map<String, dynamic> toJson() => {
        if (level != null) 'l': level,
        's': state.name,
        'at': measuredAt.toUtc().toIso8601String(),
        if (minutesToFull != null) 'm': minutesToFull,
        if (estimated) 'e': true,
      };

  /// Lenient parser: unknown/garbled values from other versions never throw.
  static BatteryInfo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    try {
      final level = (raw['l'] as num?)?.toInt();
      final stateName = raw['s'] as String?;
      final state = ChargeState.values.firstWhere(
        (s) => s.name == stateName,
        orElse: () => ChargeState.unknown,
      );
      final at = DateTime.tryParse(raw['at'] as String? ?? '') ?? DateTime.now().toUtc();
      final minutes = (raw['m'] as num?)?.toInt();
      return BatteryInfo(
        level: level?.clamp(0, 100).toInt(),
        state: state,
        measuredAt: at,
        minutesToFull: minutes == null || minutes < 0 || minutes > 24 * 60 ? null : minutes,
        estimated: raw['e'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// "1 h 05 min", "40 min", "< 1 min".
String formatChargeDuration(int minutes) {
  if (minutes < 1) return '< 1 min';
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')} min';
}

/// One-line German summary, e.g. "87 % · lädt · voll in ca. 40 min".
String describeBattery(BatteryInfo info) {
  if (info.state == ChargeState.noBattery) return 'Netzbetrieb (kein Akku)';
  final parts = <String>[
    if (info.level != null) '${info.level} %',
  ];
  switch (info.state) {
    case ChargeState.charging:
      parts.add('lädt');
      final minutes = info.minutesToFull;
      if (minutes != null) {
        parts.add('voll in ${info.estimated ? 'ca. ' : ''}${formatChargeDuration(minutes)}');
      } else {
        parts.add('Restzeit wird ermittelt');
      }
    case ChargeState.full:
      parts.add('voll');
    case ChargeState.notCharging:
      parts.add('angesteckt, lädt nicht');
    case ChargeState.discharging:
      parts.add('Akkubetrieb');
    case ChargeState.noBattery:
    case ChargeState.unknown:
      break;
  }
  return parts.isEmpty ? 'Akkustand unbekannt' : parts.join(' · ');
}
