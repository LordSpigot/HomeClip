import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Whether panels use a real backdrop blur on this platform (see GlassSurface).
bool glassBlurEnabled(BuildContext context) =>
    Theme.of(context).platform != TargetPlatform.android &&
    !MediaQuery.highContrastOf(context);

/// Lightweight Liquid-Glass-inspired panel. Pure Flutter, no native APIs.
///
/// Use sparingly (headers, sheets, grouped settings): every instance adds a
/// backdrop blur. List rows use the cheaper [GlassCard].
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
    final palette = HomeClipPalette.of(context);
    final fill = tint ?? palette.card;
    final shape = BorderRadius.circular(radius);
    final panel = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fill,
            fill.withValues(alpha: fill.a * (dark ? 0.72 : 0.78)),
          ],
        ),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Padding(padding: padding, child: child),
    );
    // Every BackdropFilter needs its own offscreen pass. On mid-range Android
    // GPUs several of them in a scrolling settings list cause dropped frames,
    // and the backdrop here is a calm gradient, so the blur is hardly visible.
    // Android therefore gets the same panel without blur.
    if (!glassBlurEnabled(context)) {
      return ClipRRect(borderRadius: shape, child: panel);
    }
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: panel,
      ),
    );
  }
}

/// Translucent card without blur, cheap enough for long lists.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.radius = 18,
    this.onTap,
    this.onLongPress,
    this.highlight,
  });

  final Widget child;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Optional accent used for a subtle glow on hover/focus (desktop).
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: shape,
        border: Border.all(color: palette.cardBorder),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF1B1F3B).withValues(alpha: 0.06),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          hoverColor: (highlight ?? Theme.of(context).colorScheme.primary)
              .withValues(alpha: 0.05),
          child: child,
        ),
      ),
    );
  }
}

/// Page background: calm canvas with two soft brand-coloured glows.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: palette.canvas),
        Positioned(
          right: -140,
          top: -180,
          child: _Glow(color: palette.glowA, size: 420),
        ),
        Positioned(
          left: -180,
          bottom: -200,
          child: _Glow(color: palette.glowB, size: 460),
        ),
        child,
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small uppercase section label used on settings / home screens.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Frosted background for app bars, so scrolled content blurs underneath.
class GlassBarBackground extends StatelessWidget {
  const GlassBarBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: ColoredBox(
          color: palette.canvas.withValues(alpha: .72),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
