import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// Flat surfaces after Vercel's Geist system: hairline-bordered panels on a
// true-black (OLED) or near-white canvas, faint stacked shadows only in
// light mode. The widget names are historical ("glass"); there is no blur.

/// Kept for compatibility; blur is no longer used.
bool glassBlurEnabled(BuildContext context) => false;

/// Grouped panel (settings groups, sheets, previews).
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = 12,
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint ?? palette.card,
        borderRadius: shape,
        border: Border.all(color: palette.cardBorder),
        boxShadow: dark || tint != null ? null : AppTheme.lightCardShadow,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Tappable card for list rows and tiles.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.radius = 12,
    this.onTap,
    this.onLongPress,
    this.highlight,
    this.selected = false,
  });

  final Widget child;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Accent for hover/press feedback.
  final Color? highlight;

  /// Selection mode: accent border + tint.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final accent = highlight ?? scheme.onSurface;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: selected ? Color.alphaBlend(scheme.onSurface.withValues(alpha: .06), palette.card) : palette.card,
        borderRadius: shape,
        border: Border.all(
          color: selected ? scheme.onSurface.withValues(alpha: .7) : palette.cardBorder,
          width: selected ? 1.4 : 1,
        ),
        boxShadow: dark ? null : AppTheme.lightCardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          hoverColor: scheme.onSurface.withValues(alpha: dark ? 0.04 : 0.025),
          splashColor: accent.withValues(alpha: 0.08),
          highlightColor: scheme.onSurface.withValues(alpha: 0.04),
          child: child,
        ),
      ),
    );
  }
}

/// Page background: the plain canvas (true black in dark mode).
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: HomeClipPalette.of(context).canvas, child: child);
  }
}

/// Small uppercase section label used on settings / home screens.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // Geist: eyebrows are the one place for uppercase, set in mono.
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: AppTheme.mono(context, size: 11.5, weight: FontWeight.w500)
                  .copyWith(letterSpacing: 0.6),
            ),
          ),
          if (trailing != null)
            DefaultTextStyle.merge(style: AppTheme.mono(context, size: 11.5), child: trailing!),
        ],
      ),
    );
  }
}

/// Solid app bar background with a hairline at the bottom.
class GlassBarBackground extends StatelessWidget {
  const GlassBarBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(bottom: BorderSide(color: palette.hairline)),
      ),
      child: const SizedBox.expand(),
    );
  }
}

/// Small ink pill (inverted colours), e.g. the selection count.
class BrandBadge extends StatelessWidget {
  const BrandBadge({super.key, required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 9, vertical: 3)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.onSurface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: padding,
        child: DefaultTextStyle.merge(
          style: AppTheme.mono(context, size: 12.5, weight: FontWeight.w500, color: scheme.surface),
          child: IconTheme.merge(data: IconThemeData(color: scheme.surface, size: 16), child: child),
        ),
      ),
    );
  }
}

/// The logo gradient as a large, soft atmosphere behind hero content
/// (empty state, setup). Geist rule: the gradient is decoration at large
/// scale only, never a small swatch.
class BrandMesh extends StatelessWidget {
  const BrandMesh({super.key, this.size = 280, this.opacity = 1});
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final strength = (dark ? 0.30 : 0.22) * opacity;
    return IgnorePointer(
      child: SizedBox(
        width: size * 1.6,
        height: size,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: size * .1,
              child: _blob(AppTheme.brandViolet.withValues(alpha: strength), size * .8),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: _blob(AppTheme.brandCyan.withValues(alpha: strength * .8), size * .75),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _blob(Color color, double d) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      );
}
