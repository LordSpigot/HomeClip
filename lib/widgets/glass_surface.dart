import 'dart:ui';

import 'package:flutter/material.dart';

/// Lightweight Liquid-Glass-inspired treatment. No iOS private/native APIs.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = 22,
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = tint ?? (dark ? const Color(0xB51C1D27) : const Color(0xD4FFFFFF));
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [fill.withValues(alpha: dark ? 0.80 : 0.96), fill.withValues(alpha: dark ? 0.56 : 0.70)],
            ),
            border: Border.all(
              color: dark ? Colors.white.withValues(alpha: .13) : Colors.white.withValues(alpha: .9),
            ),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: dark ? const Color(0xFF08090D) : const Color(0xFFF1F4FA)),
        Positioned(
          right: -110,
          top: -165,
          child: IgnorePointer(child: Container(
            width: 340, height: 340,
            decoration: BoxDecoration(shape: BoxShape.circle,
              gradient: RadialGradient(colors: [const Color(0xFF7273DE).withValues(alpha: dark ? .27 : .23), Colors.transparent])),
          )),
        ),
        Positioned(
          left: -160,
          bottom: -160,
          child: IgnorePointer(child: Container(
            width: 380, height: 380,
            decoration: BoxDecoration(shape: BoxShape.circle,
              gradient: RadialGradient(colors: [const Color(0xFF3FC3CC).withValues(alpha: dark ? .13 : .19), Colors.transparent])),
          )),
        ),
        child,
      ],
    );
  }
}
