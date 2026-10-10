import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/clip_item.dart';

/// HomeClip colours that Material's ColorScheme has no slot for.
///
/// Dark mode is true OLED black: every large surface is #000000 so the panel
/// pixels stay off. Structure comes from hairlines, not from grey fills.
@immutable
class HomeClipPalette extends ThemeExtension<HomeClipPalette> {
  const HomeClipPalette({
    required this.card,
    required this.hairline,
    required this.muted,
    required this.online,
    required this.warning,
    required this.textKind,
    required this.imageKind,
    required this.videoKind,
    required this.fileKind,
  });

  final Color card;
  final Color hairline;
  final Color muted;
  final Color online;
  final Color warning;
  final Color textKind;
  final Color imageKind;
  final Color videoKind;
  final Color fileKind;

  Color kind(ClipKind kind) => switch (kind) {
        ClipKind.text => textKind,
        ClipKind.image => imageKind,
        ClipKind.video => videoKind,
        ClipKind.file => fileKind,
      };

  static HomeClipPalette of(BuildContext context) =>
      Theme.of(context).extension<HomeClipPalette>() ?? AppTheme._darkPalette;

  @override
  HomeClipPalette copyWith({
    Color? card,
    Color? hairline,
    Color? muted,
    Color? online,
    Color? warning,
    Color? textKind,
    Color? imageKind,
    Color? videoKind,
    Color? fileKind,
  }) =>
      HomeClipPalette(
        card: card ?? this.card,
        hairline: hairline ?? this.hairline,
        muted: muted ?? this.muted,
        online: online ?? this.online,
        warning: warning ?? this.warning,
        textKind: textKind ?? this.textKind,
        imageKind: imageKind ?? this.imageKind,
        videoKind: videoKind ?? this.videoKind,
        fileKind: fileKind ?? this.fileKind,
      );

  @override
  HomeClipPalette lerp(covariant HomeClipPalette? other, double t) {
    if (other == null) return this;
    return HomeClipPalette(
      card: Color.lerp(card, other.card, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      online: Color.lerp(online, other.online, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      textKind: Color.lerp(textKind, other.textKind, t)!,
      imageKind: Color.lerp(imageKind, other.imageKind, t)!,
      videoKind: Color.lerp(videoKind, other.videoKind, t)!,
      fileKind: Color.lerp(fileKind, other.fileKind, t)!,
    );
  }
}

class AppTheme {
  const AppTheme._();

  // Dark / OLED
  static const _black = Color(0xFF000000);
  static const _ink = Color(0xFFEDEEF1);
  static const _accentDark = Color(0xFF9AA6FF);

  // Light
  static const _paper = Color(0xFFF3F4F7);
  static const _accentLight = Color(0xFF3D4BD6);

  static const _darkPalette = HomeClipPalette(
    card: _black,
    hairline: Color(0xFF24262C),
    muted: Color(0xFF8E939C),
    online: Color(0xFF5BD69A),
    warning: Color(0xFFF2B24C),
    textKind: _accentDark,
    imageKind: Color(0xFFF2B24C),
    videoKind: Color(0xFFF2728C),
    fileKind: Color(0xFF63C3E8),
  );

  static const _lightPalette = HomeClipPalette(
    card: Color(0xFFFFFFFF),
    hairline: Color(0xFFDDE0E6),
    muted: Color(0xFF5F6570),
    online: Color(0xFF1E8E57),
    warning: Color(0xFFA86500),
    textKind: _accentLight,
    imageKind: Color(0xFFB87400),
    videoKind: Color(0xFFC2334F),
    fileKind: Color(0xFF0F7FA8),
  );

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: _accentDark,
      onPrimary: Color(0xFF0A0F3D),
      primaryContainer: Color(0xFF1A1F4A),
      onPrimaryContainer: Color(0xFFDDE1FF),
      secondary: Color(0xFFB4B9C3),
      onSecondary: _black,
      secondaryContainer: Color(0xFF16171B),
      onSecondaryContainer: _ink,
      tertiary: Color(0xFF63C3E8),
      onTertiary: _black,
      error: Color(0xFFFF7A7A),
      onError: _black,
      errorContainer: Color(0xFF3B1012),
      onErrorContainer: Color(0xFFFFDAD8),
      surface: _black,
      onSurface: _ink,
      onSurfaceVariant: Color(0xFF8E939C),
      surfaceContainerLowest: _black,
      surfaceContainerLow: _black,
      surfaceContainer: Color(0xFF0D0E10),
      surfaceContainerHigh: Color(0xFF141519),
      surfaceContainerHighest: Color(0xFF1B1D21),
      outline: Color(0xFF3A3D44),
      outlineVariant: Color(0xFF24262C),
      inverseSurface: _ink,
      onInverseSurface: _black,
      inversePrimary: _accentLight,
      shadow: _black,
      scrim: _black,
      surfaceTint: Colors.transparent,
    );
    return _build(scheme, _darkPalette);
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: _accentLight,
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFDFE2FF),
      onPrimaryContainer: Color(0xFF101A6B),
      secondary: Color(0xFF4F5560),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFE7E9EE),
      onSecondaryContainer: Color(0xFF1A1C21),
      tertiary: Color(0xFF0F7FA8),
      onTertiary: Color(0xFFFFFFFF),
      error: Color(0xFFC62828),
      onError: Color(0xFFFFFFFF),
      errorContainer: Color(0xFFFFDAD6),
      onErrorContainer: Color(0xFF410002),
      surface: _paper,
      onSurface: Color(0xFF15171B),
      onSurfaceVariant: Color(0xFF5F6570),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFF8F9FB),
      surfaceContainer: Color(0xFFEEF0F3),
      surfaceContainerHigh: Color(0xFFE8EAEE),
      surfaceContainerHighest: Color(0xFFE1E4E9),
      outline: Color(0xFFB5BAC3),
      outlineVariant: Color(0xFFDDE0E6),
      inverseSurface: Color(0xFF1A1C21),
      onInverseSurface: Color(0xFFF1F2F5),
      inversePrimary: _accentDark,
      surfaceTint: Colors.transparent,
    );
    return _build(scheme, _lightPalette);
  }

  static ThemeData _build(ColorScheme scheme, HomeClipPalette palette) {
    final dark = scheme.brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      dividerColor: palette.hairline,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return base.copyWith(
      extensions: [palette],
      textTheme: text.copyWith(
        headlineSmall: text.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: text.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: palette.muted,
        ),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.4),
        bodySmall: text.bodySmall?.copyWith(color: palette.muted),
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: buttonShape,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          side: BorderSide(color: palette.hairline),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: buttonShape),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          side: BorderSide(color: palette.hairline),
          selectedBackgroundColor: scheme.primary.withValues(alpha: 0.16),
          selectedForegroundColor: scheme.primary,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: dark ? 0 : 2,
        focusElevation: dark ? 0 : 3,
        hoverElevation: dark ? 0 : 3,
        highlightElevation: dark ? 0 : 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? _black : scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: dark ? _black : scheme.surfaceContainerLowest,
        dragHandleColor: palette.hairline,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          side: dark ? BorderSide(color: palette.hairline) : BorderSide.none,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.hairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? scheme.surfaceContainerHighest : scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: dark ? scheme.onSurface : scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: palette.hairline,
        circularTrackColor: palette.hairline,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? scheme.surfaceContainerHighest : scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(
          color: dark ? scheme.onSurface : scheme.onInverseSurface,
        ),
      ),
    );
  }

  /// System bars: black navigation bar in dark mode, matching the canvas.
  static SystemUiOverlayStyle overlayFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: dark ? _black : _paper,
      systemNavigationBarDividerColor: dark ? _black : _paper,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }
}
