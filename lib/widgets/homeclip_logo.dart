import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Which logo artwork to draw.
///
/// [auto] follows the ambient [Theme] brightness, so the logo switches to the
/// dark-mode artwork automatically whenever the app is in dark mode.
enum HomeClipLogoVariant { auto, light, dark }

/// The HomeClip mark: a metal paperclip as the dot of a Wi-Fi symbol on an
/// almost black (OLED) tile – the same artwork in light and dark mode.
///
/// Drawn with a [CustomPainter] from the same 1024×1024 geometry as the app
/// icons (tool/branding/logo.py), so it is pixel-sharp at any size and needs
/// no image assets or SVG plugin.
class HomeClipLogo extends StatelessWidget {
  const HomeClipLogo({
    super.key,
    this.size = 40,
    this.variant = HomeClipLogoVariant.auto,
    this.showTile = true,
  });

  final double size;
  final HomeClipLogoVariant variant;

  /// false draws only the glyph (no rounded background tile).
  final bool showTile;

  @override
  Widget build(BuildContext context) {
    final dark = switch (variant) {
      HomeClipLogoVariant.auto =>
        Theme.of(context).brightness == Brightness.dark,
      HomeClipLogoVariant.light => false,
      HomeClipLogoVariant.dark => true,
    };
    return Semantics(
      label: 'HomeClip Logo',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: HomeClipLogoPainter(
            dark: dark,
            showTile: showTile,
            glyphColor: showTile ? null : Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// Logo + "HomeClip" wordmark, used in app bars and on the setup screen.
class HomeClipWordmark extends StatelessWidget {
  const HomeClipWordmark({super.key, this.logoSize = 30, this.textStyle});

  final double logoSize;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = textStyle ??
        theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.9,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HomeClipLogo(size: logoSize),
        SizedBox(width: logoSize * 0.34),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Home'),
              TextSpan(
                text: 'Clip',
                // Geist two-tone wordmark: ink + muted gray.
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          style: style,
        ),
      ],
    );
  }
}

class HomeClipLogoPainter extends CustomPainter {
  const HomeClipLogoPainter({
    required this.dark,
    this.showTile = true,
    this.glyphColor,
  });

  /// Kept for API/tests; since 0.11.0 both modes use the OLED artwork.
  final bool dark;
  final bool showTile;
  final Color? glyphColor;

  // Palette (keep in sync with tool/branding/logo.py).
  static const indigo = Color(0xFF4F46E5);
  static const violet = Color(0xFF7C6CFF);
  static const cyan = Color(0xFF5EE7F5);
  static const bgTop = Color(0xFF16171C);
  static const bgBottom = Color(0xFF000000);
  static const glow = Color(0xFF6D5CFF);
  static const waveA = Color(0xFF8E7DFF);
  static const waveB = Color(0xFF5EE7F5);
  static const edge = Color(0xFF4A5061);
  static const metal = [Color(0xFFFFFFFF), Color(0xFFB7BECD), Color(0xFFE9EDF5), Color(0xFF8E96A8)];
  static const metalStops = [0.0, 0.45, 0.7, 1.0];

  static const _canvas = 1024.0;
  static const _tileRadius = 230.0;
  static const _wire = 44.0;
  static const _outline = 50.0;
  static const _highlight = 9.0;
  static const _arcWidth = 54.0;

  /// Paperclip ("Gem" clip) as one wire, numbers from logo.clip_points().
  static Path clipPath() => Path()
    ..moveTo(607, 474)
    ..lineTo(607, 707)
    ..arcToPoint(const Offset(417, 707), radius: const Radius.circular(95))
    ..lineTo(417, 455.5)
    ..arcToPoint(const Offset(544, 455.5), radius: const Radius.circular(63.5))
    ..lineTo(544, 694.4)
    ..arcToPoint(const Offset(480, 694.4), radius: const Radius.circular(32))
    ..lineTo(480, 515);

  /// The two Wi-Fi arcs (centre 512/425, radii 172 and 298, ±50°).
  static Path arcsPath() {
    final path = Path();
    for (final r in const [172.0, 298.0]) {
      final x0 = 512 - r * 0.766;
      final x1 = 512 + r * 0.766;
      final y = 425 - r * 0.643;
      path
        ..moveTo(x0, y)
        ..arcToPoint(Offset(x1, y), radius: Radius.circular(r));
    }
    return path;
  }

  static Paint _stroke(double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / _canvas;
    canvas.save();
    canvas.translate(
      (size.width - _canvas * scale) / 2,
      (size.height - _canvas * scale) / 2,
    );
    canvas.scale(scale);

    const full = Rect.fromLTWH(0, 0, _canvas, _canvas);
    if (showTile) {
      final tile = RRect.fromRectAndRadius(full, const Radius.circular(_tileRadius));
      canvas.save();
      canvas.clipRRect(tile);
      canvas.drawRect(
        full,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bgTop, bgBottom],
          ).createShader(full),
      );
      canvas.drawRect(
        full,
        Paint()
          ..shader = RadialGradient(
            radius: 0.5,
            colors: [glow.withValues(alpha: 0.22), glow.withValues(alpha: 0)],
          ).createShader(full),
      );
      canvas.restore();
      canvas.drawRRect(
        tile.deflate(4),
        _stroke(8)..color = Colors.white.withValues(alpha: 0.10),
      );
    }

    final clip = clipPath();
    final arcs = arcsPath();
    if (glyphColor != null) {
      canvas.drawPath(arcs, _stroke(_arcWidth)..color = glyphColor!);
      canvas.drawPath(clip, _stroke(_wire)..color = glyphColor!);
    } else {
      canvas.drawPath(
        arcs,
        _stroke(_arcWidth)
          ..shader = ui.Gradient.linear(
            const Offset(0.2 * _canvas, 0.2 * _canvas),
            const Offset(0.8 * _canvas, 0.5 * _canvas),
            const [waveA, waveB],
          ),
      );
      canvas.drawPath(clip, _stroke(_outline)..color = edge);
      canvas.drawPath(
        clip,
        _stroke(_wire)
          ..shader = ui.Gradient.linear(
            const Offset(0.3 * _canvas, 0.42 * _canvas),
            const Offset(0.7 * _canvas, 0.82 * _canvas),
            metal,
            metalStops,
          ),
      );
      canvas.drawPath(
        clip.shift(const Offset(-8, -6)),
        _stroke(_highlight)..color = Colors.white.withValues(alpha: 0.85),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(HomeClipLogoPainter oldDelegate) =>
      oldDelegate.dark != dark ||
      oldDelegate.showTile != showTile ||
      oldDelegate.glyphColor != glyphColor;
}
