import 'package:flutter/material.dart';

/// Which logo artwork to draw.
///
/// [auto] follows the ambient [Theme] brightness, so the logo switches to the
/// dark-mode artwork automatically whenever the app is in dark mode.
enum HomeClipLogoVariant { auto, light, dark }

/// The HomeClip mark: a house outline holding two clipboard lines.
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
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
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
                style: TextStyle(color: theme.colorScheme.primary),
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

  final bool dark;
  final bool showTile;
  final Color? glyphColor;

  // Brand palette (keep in sync with tool/branding/logo.py).
  static const indigo = Color(0xFF4F46E5);
  static const violet = Color(0xFF7C6CFF);
  static const cyan = Color(0xFF5EE7F5);
  static const nightTop = Color(0xFF151A33);
  static const nightBottom = Color(0xFF05060B);
  static const glyphDarkA = Color(0xFFB9C2FF);
  static const glyphDarkB = Color(0xFF7DE9F7);

  static const _canvas = 1024.0;
  static const _tileRadius = 230.0;
  static const _stroke = 60.0;
  static const _line1 = Rect.fromLTWH(392, 526, 240, 48);
  static const _line2 = Rect.fromLTWH(392, 618, 160, 48);

  static Path housePath() => Path()
    ..moveTo(300, 444)
    ..lineTo(512, 266)
    ..lineTo(724, 444)
    ..lineTo(724, 702)
    ..quadraticBezierTo(724, 758, 668, 758)
    ..lineTo(356, 758)
    ..quadraticBezierTo(300, 758, 300, 702)
    ..close();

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
      final tile = RRect.fromRectAndRadius(
        full,
        const Radius.circular(_tileRadius),
      );
      canvas.save();
      canvas.clipRRect(tile);
      if (dark) {
        canvas.drawRect(
          full,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [nightTop, nightBottom],
            ).createShader(full),
        );
        canvas.drawRect(
          full,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(0, -0.16),
              radius: 0.55,
              colors: [
                violet.withValues(alpha: 0.38),
                violet.withValues(alpha: 0),
              ],
            ).createShader(full),
        );
      } else {
        canvas.drawRect(
          full,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [violet, indigo],
            ).createShader(full),
        );
        canvas.drawRect(
          full,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.5, -0.7),
              radius: 0.9,
              colors: [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0),
              ],
              stops: const [0, 0.6],
            ).createShader(full),
        );
      }
      canvas.restore();
      if (dark) {
        canvas.drawRRect(
          tile.deflate(5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..color = Colors.white.withValues(alpha: 0.14),
        );
      }
    }

    final house = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final Paint line1;
    final Paint line2;
    if (glyphColor != null) {
      house.color = glyphColor!;
      line1 = Paint()..color = glyphColor!;
      line2 = Paint()..color = glyphColor!.withValues(alpha: 0.6);
    } else if (dark) {
      house.shader = const LinearGradient(
        begin: Alignment(-0.6, -0.6),
        end: Alignment(0.6, 0.7),
        colors: [glyphDarkA, glyphDarkB],
      ).createShader(full);
      line1 = Paint()..color = cyan;
      line2 = Paint()..color = glyphDarkA;
    } else {
      house.color = Colors.white;
      line1 = Paint()..color = cyan;
      line2 = Paint()..color = Colors.white;
    }
    canvas.drawPath(housePath(), house);
    canvas.drawRRect(
      RRect.fromRectAndRadius(_line1, const Radius.circular(24)),
      line1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(_line2, const Radius.circular(24)),
      line2,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(HomeClipLogoPainter oldDelegate) =>
      oldDelegate.dark != dark ||
      oldDelegate.showTile != showTile ||
      oldDelegate.glyphColor != glyphColor;
}
