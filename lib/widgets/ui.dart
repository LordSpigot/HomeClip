import 'package:flutter/material.dart';

import '../screens/network_diagnostics_screen.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';

/// Content width on desktop/tablet; phones use the full width.
const double kContentMaxWidth = 760;

class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kContentMaxWidth),
          child: child,
        ),
      );
}

/// Black (dark) or white (light) surface outlined by a hairline.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Optional coloured edge on the left (kind of clip, warnings).
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final content = Padding(padding: padding, child: child);
    // A Material (not a DecoratedBox) so ink ripples of children stay visible.
    return Material(
      color: palette.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.hairline),
      ),
      child: accent == null
            ? content
            : Stack(
                children: [
                  content,
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 3,
                    child: ColoredBox(color: accent!),
                  ),
                ],
              ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 8});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

/// Compact network state in the app bar. Tapping opens the diagnostics.
class NetworkPill extends StatelessWidget {
  const NetworkPill({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final peers = controller.peerCount;
    final p2p = controller.p2p;

    late final Color color;
    late final String label;
    if (p2p == null && controller.lastError != null) {
      color = scheme.error;
      label = 'Offline';
    } else if (p2p == null || !p2p.started) {
      color = palette.muted;
      label = 'Startet';
    } else if (peers > 0) {
      color = palette.online;
      label = peers == 1 ? '1 Gerät' : '$peers Geräte';
    } else {
      color = palette.warning;
      label = 'Keine Geräte';
    }

    return Semantics(
      button: true,
      label: 'Netzwerk: ${controller.networkStatus}',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => NetworkDiagnosticsScreen(controller: controller),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (controller.syncing)
                SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: color),
                )
              else
                StatusDot(color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration fieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  Widget? suffixIcon,
}) {
  final palette = HomeClipPalette.of(context);
  final scheme = Theme.of(context).colorScheme;
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: palette.card,
    border: border(palette.hairline),
    enabledBorder: border(palette.hairline),
    focusedBorder: border(scheme.primary, 1.6),
  );
}

String relativeTime(DateTime? value) {
  if (value == null) return 'nie';
  final diff = DateTime.now().difference(value);
  if (diff.inSeconds < 5) return 'gerade eben';
  if (diff.inSeconds < 60) return 'vor ${diff.inSeconds} s';
  if (diff.inMinutes < 60) return 'vor ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'vor ${diff.inHours} h';
  return 'vor ${diff.inDays} Tag${diff.inDays == 1 ? '' : 'en'}';
}

String clockLabel(DateTime local) {
  final now = DateTime.now();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final days = today.difference(day).inDays;
  if (days == 0) return 'Heute $hh:$mm';
  if (days == 1) return 'Gestern $hh:$mm';
  final dd = local.day.toString().padLeft(2, '0');
  final mo = local.month.toString().padLeft(2, '0');
  return local.year == now.year
      ? '$dd.$mo. $hh:$mm'
      : '$dd.$mo.${local.year} $hh:$mm';
}

String formatBytes(int bytes) {
  String fixed(double value, int digits) =>
      value.toStringAsFixed(digits).replaceAll('.', ',');
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${fixed(bytes / 1024, 0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${fixed(bytes / 1024 / 1024, 1)} MB';
  return '${fixed(bytes / 1024 / 1024 / 1024, 2)} GB';
}
