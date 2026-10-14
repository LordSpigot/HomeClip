import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/clip_item.dart';

/// HomeClip colours that Material's ColorScheme has no slot for.
@immutable
class HomeClipPalette extends ThemeExtension<HomeClipPalette> {
  const HomeClipPalette({
    required this.canvas,
    required this.card,
    required this.cardBorder,
    required this.hairline,
    required this.muted,
    required this.online,
    required this.warning,
    required this.danger,
    required this.glowA,
    required this.glowB,
    required this.textKind,
    required this.imageKind,
    required this.videoKind,
    required this.fileKind,
  });

  /// Page background behind the glass layers.
  final Color canvas;

  /// Translucent card fill (clip entries, grouped settings).
  final Color card;
  final Color cardBorder;
  final Color hairline;
  final Color muted;
  final Color online;
  final Color warning;
  final Color danger;

  /// The two soft "aurora" glows painted by GlassBackdrop.
  final Color glowA;
  final Color glowB;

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
      Theme.of(context).extension<HomeClipPalette>() ??
      (Theme.of(context).brightness == Brightness.dark
          ? AppTheme.darkPalette
          : AppTheme.lightPalette);

  @override
  HomeClipPalette copyWith({
    Color? canvas,
    Color? card,
    Color? cardBorder,
    Color? hairline,
    Color? muted,
    Color? online,
    Color? warning,
    Color? danger,
    Color? glowA,
    Color? glowB,
    Color? textKind,
    Color? imageKind,
    Color? videoKind,
    Color? fileKind,
  }) =>
      HomeClipPalette(
        canvas: canvas ?? this.canvas,
        card: card ?? this.card,
        cardBorder: cardBorder ?? this.cardBorder,
        hairline: hairline ?? this.hairline,
        muted: muted ?? this.muted,
        online: online ?? this.online,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
        glowA: glowA ?? this.glowA,
        glowB: glowB ?? this.glowB,
        textKind: textKind ?? this.textKind,
        imageKind: imageKind ?? this.imageKind,
        videoKind: videoKind ?? this.videoKind,
        fileKind: fileKind ?? this.fileKind,
      );

  @override
  HomeClipPalette lerp(covariant HomeClipPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return HomeClipPalette(
      canvas: l(canvas, other.canvas),
      card: l(card, other.card),
      cardBorder: l(cardBorder, other.cardBorder),
      hairline: l(hairline, other.hairline),
      muted: l(muted, other.muted),
      online: l(online, other.online),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      glowA: l(glowA, other.glowA),
      glowB: l(glowB, other.glowB),
      textKind: l(textKind, other.textKind),
      imageKind: l(imageKind, other.imageKind),
      videoKind: l(videoKind, other.videoKind),
      fileKind: l(fileKind, other.fileKind),
    );
  }
}

class AppTheme {
  const AppTheme._();

  // Brand (matches the logo, see lib/widgets/homeclip_logo.dart).
  static const brandIndigo = Color(0xFF4F46E5);
  static const brandViolet = Color(0xFF7C6CFF);
  static const brandCyan = Color(0xFF5EE7F5);

  // Canvas colours - identical to the native splash screens so app start has
  // no colour flash (branding/platform/*).
  static const canvasLight = Color(0xFFF3F4F8);
  static const canvasDark = Color(0xFF050609);

  static const _inkDark = Color(0xFFECEEF6);
  static const _accentDark = Color(0xFFA5B0FF);

  static const darkPalette = HomeClipPalette(
    canvas: canvasDark,
    card: Color(0xB8141622),
    cardBorder: Color(0x1FFFFFFF),
    hairline: Color(0xFF22252F),
    muted: Color(0xFF8F95A3),
    online: Color(0xFF4ADE9B),
    warning: Color(0xFFF5B54C),
    danger: Color(0xFFFF6B6B),
    glowA: Color(0x527C6CFF),
    glowB: Color(0x2E3FC9D6),
    textKind: _accentDark,
    imageKind: Color(0xFFF5B54C),
    videoKind: Color(0xFFF7769A),
    fileKind: Color(0xFF5EC8EE),
  );

  static const lightPalette = HomeClipPalette(
    canvas: canvasLight,
    card: Color(0xD9FFFFFF),
    cardBorder: Color(0xE6FFFFFF),
    hairline: Color(0xFFDDE0E8),
    muted: Color(0xFF5E6472),
    online: Color(0xFF16A34A),
    warning: Color(0xFFB45309),
    danger: Color(0xFFDC2626),
    glowA: Color(0x407C6CFF),
    glowB: Color(0x3322C3D6),
    textKind: brandIndigo,
    imageKind: Color(0xFFC2700A),
    videoKind: Color(0xFFD12E5C),
    fileKind: Color(0xFF0E7EA8),
  );

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: _accentDark,
      onPrimary: Color(0xFF0B1040),
      primaryContainer: Color(0xFF262B66),
      onPrimaryContainer: Color(0xFFE0E3FF),
      secondary: brandCyan,
      onSecondary: Color(0xFF00262B),
      secondaryContainer: Color(0xFF161925),
      onSecondaryContainer: _inkDark,
      tertiary: Color(0xFF5EC8EE),
      onTertiary: Colors.black,
      error: Color(0xFFFF7A7A),
      onError: Colors.black,
      errorContainer: Color(0xFF3B1012),
      onErrorContainer: Color(0xFFFFDAD8),
      surface: canvasDark,
      onSurface: _inkDark,
      onSurfaceVariant: Color(0xFF8F95A3),
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: Color(0xFF0B0C12),
      surfaceContainer: Color(0xFF101219),
      surfaceContainerHigh: Color(0xFF161821),
      surfaceContainerHighest: Color(0xFF1D2029),
      outline: Color(0xFF3A3E4A),
      outlineVariant: Color(0xFF22252F),
      inverseSurface: _inkDark,
      onInverseSurface: Colors.black,
      inversePrimary: brandIndigo,
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );
    return _build(scheme, darkPalette);
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: brandIndigo,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFE2E1FF),
      onPrimaryContainer: Color(0xFF15106B),
      secondary: Color(0xFF0E7EA8),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFE6E8F0),
      onSecondaryContainer: Color(0xFF171A22),
      tertiary: Color(0xFF0E7EA8),
      onTertiary: Colors.white,
      error: Color(0xFFC62828),
      onError: Colors.white,
      errorContainer: Color(0xFFFFDAD6),
      onErrorContainer: Color(0xFF410002),
      surface: canvasLight,
      onSurface: Color(0xFF14161C),
      onSurfaceVariant: Color(0xFF5E6472),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF8F9FC),
      surfaceContainer: Color(0xFFEEF0F5),
      surfaceContainerHigh: Color(0xFFE8EAF0),
      surfaceContainerHighest: Color(0xFFE1E4EB),
      outline: Color(0xFFB4B9C4),
      outlineVariant: Color(0xFFDDE0E8),
      inverseSurface: Color(0xFF1A1C23),
      onInverseSurface: Color(0xFFF1F2F6),
      inversePrimary: _accentDark,
      surfaceTint: Colors.transparent,
    );
    return _build(scheme, lightPalette);
  }

  static ThemeData _build(ColorScheme scheme, HomeClipPalette palette) {
    final dark = scheme.brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.canvas,
      canvasColor: palette.canvas,
      dividerColor: palette.hairline,
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final radius12 = BorderRadius.circular(12);
    final buttonShape = RoundedRectangleBorder(borderRadius: radius12);
    final sheetColor = dark ? const Color(0xFF0C0D14) : Colors.white;

    return base.copyWith(
      extensions: [palette],
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -1.2,
        ),
        headlineSmall: text.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: text.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: palette.muted,
        ),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.4),
        bodySmall: text.bodySmall?.copyWith(color: palette.muted, height: 1.4),
        labelSmall: text.labelSmall?.copyWith(
          color: palette.muted,
          letterSpacing: 0.2,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 20,
        foregroundColor: scheme.onSurface,
        titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        systemOverlayStyle: overlayFor(scheme.brightness),
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: buttonShape,
          minimumSize: const Size(64, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          minimumSize: const Size(64, 50),
          side: BorderSide(color: palette.hairline),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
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
          shape: buttonShape,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: palette.cardBorder),
        backgroundColor: palette.card,
        selectedColor: scheme.primary.withValues(alpha: dark ? 0.24 : 0.14),
        checkmarkColor: scheme.primary,
        labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        showCheckmark: false,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: palette.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: dark ? palette.cardBorder : palette.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: dark ? 0 : 3,
        focusElevation: dark ? 0 : 4,
        hoverElevation: dark ? 0 : 4,
        highlightElevation: dark ? 0 : 5,
        extendedTextStyle: const TextStyle(fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: sheetColor,
        dragHandleColor: palette.muted.withValues(alpha: 0.5),
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          side: dark ? BorderSide(color: palette.hairline) : BorderSide.none,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: dark ? BorderSide(color: palette.hairline) : BorderSide.none,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dark ? scheme.surfaceContainerHigh : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.hairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? scheme.surfaceContainerHighest : scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: dark ? scheme.onSurface : scheme.onInverseSurface,
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: dark ? scheme.primary : _accentDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.muted,
        shape: RoundedRectangleBorder(borderRadius: radius12),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: palette.hairline,
        circularTrackColor: palette.hairline,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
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

  /// Transparent status bar, navigation bar matching the canvas.
  static SystemUiOverlayStyle overlayFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }
}
