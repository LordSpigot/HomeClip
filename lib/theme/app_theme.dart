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

// 0.13 design, after Vercel's "Geist" system (awesome-design-md/vercel):
// * monochrome: ink on black (dark) or near-white (light); the primary
//   action is an ink pill, not a colour;
// * colour only where it means something (entry kinds, status) and the logo
//   gradient only at large scale (empty state, setup), never as a swatch;
// * hairline borders instead of shadows in dark mode, faint stacked
//   shadows in light mode;
// * Geist for text (weight <= 600, negative tracking on headings) and Geist
//   Mono for technical labels: sizes, times, section eyebrows.
class AppTheme {
  const AppTheme._();

  // Brand (logo: Wi-Fi arcs violet -> cyan).
  static const brandIndigo = Color(0xFF5B4BE8);
  static const brandViolet = Color(0xFF8E7DFF);
  static const brandCyan = Color(0xFF5EE7F5);

  /// Logo gradient: only for large, atmospheric areas.
  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brandViolet, brandCyan],
  );

  static const fontFamily = 'Geist';
  static const monoFamily = 'GeistMono';

  /// Technical label style (sizes, times, counters, eyebrows).
  static TextStyle mono(BuildContext context, {double size = 12, Color? color, FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontFamily: monoFamily,
        fontSize: size,
        height: 1.35,
        fontWeight: weight,
        letterSpacing: 0,
        color: color ?? HomeClipPalette.of(context).muted,
      );

  // Canvas colours - identical to the native splash screens (branding/).
  static const canvasLight = Color(0xFFFAFAFA);
  static const canvasDark = Color(0xFF000000);

  static const _inkDark = Color(0xFFEDEDED);
  static const _inkLight = Color(0xFF171717);
  static const _accentDark = Color(0xFFA99BFF);

  static const darkPalette = HomeClipPalette(
    canvas: canvasDark,
    card: Color(0xFF0A0A0A),
    cardBorder: Color(0xFF1F1F1F),
    hairline: Color(0xFF1A1A1A),
    muted: Color(0xFFA1A1A1),
    online: Color(0xFF3DDC97),
    warning: Color(0xFFF5A623),
    danger: Color(0xFFFF4D4D),
    glowA: Color(0x00000000),
    glowB: Color(0x00000000),
    textKind: Color(0xFF52A8FF),
    imageKind: Color(0xFFF5A623),
    videoKind: Color(0xFFF75F8F),
    fileKind: Color(0xFF50E3C2),
  );

  static const lightPalette = HomeClipPalette(
    canvas: canvasLight,
    card: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFEBEBEB),
    hairline: Color(0xFFEBEBEB),
    muted: Color(0xFF666666),
    online: Color(0xFF0F8B5F),
    warning: Color(0xFFAB570A),
    danger: Color(0xFFEE0000),
    glowA: Color(0x00000000),
    glowB: Color(0x00000000),
    textKind: Color(0xFF0070F3),
    imageKind: Color(0xFFAB570A),
    videoKind: Color(0xFFC41562),
    fileKind: Color(0xFF0F8B74),
  );

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: _inkDark,
      onPrimary: Color(0xFF0A0A0A),
      primaryContainer: Color(0xFF1F1F1F),
      onPrimaryContainer: _inkDark,
      secondary: Color(0xFFA1A1A1),
      onSecondary: Colors.black,
      secondaryContainer: Color(0xFF1A1A1A),
      onSecondaryContainer: _inkDark,
      tertiary: brandCyan,
      onTertiary: Colors.black,
      error: Color(0xFFFF4D4D),
      onError: Colors.black,
      errorContainer: Color(0xFF3B0D0D),
      onErrorContainer: Color(0xFFFFD6D6),
      surface: canvasDark,
      onSurface: _inkDark,
      onSurfaceVariant: Color(0xFFA1A1A1),
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: Color(0xFF0A0A0A),
      surfaceContainer: Color(0xFF111111),
      surfaceContainerHigh: Color(0xFF1A1A1A),
      surfaceContainerHighest: Color(0xFF1F1F1F),
      outline: Color(0xFF333333),
      outlineVariant: Color(0xFF1F1F1F),
      inverseSurface: _inkDark,
      onInverseSurface: Color(0xFF0A0A0A),
      inversePrimary: _inkLight,
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );
    return _build(scheme, darkPalette);
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: _inkLight,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFF2F2F2),
      onPrimaryContainer: _inkLight,
      secondary: Color(0xFF4D4D4D),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFF2F2F2),
      onSecondaryContainer: _inkLight,
      tertiary: Color(0xFF0070F3),
      onTertiary: Colors.white,
      error: Color(0xFFEE0000),
      onError: Colors.white,
      errorContainer: Color(0xFFF7D4D6),
      onErrorContainer: Color(0xFFC50000),
      surface: canvasLight,
      onSurface: _inkLight,
      onSurfaceVariant: Color(0xFF666666),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFFAFAFA),
      surfaceContainer: Color(0xFFF5F5F5),
      surfaceContainerHigh: Color(0xFFF0F0F0),
      surfaceContainerHighest: Color(0xFFEBEBEB),
      outline: Color(0xFFA1A1A1),
      outlineVariant: Color(0xFFEBEBEB),
      inverseSurface: _inkLight,
      onInverseSurface: Color(0xFFF2F2F2),
      inversePrimary: _inkDark,
      surfaceTint: Colors.transparent,
    );
    return _build(scheme, lightPalette);
  }

  /// Vercel-style stacked shadow for raised cards in light mode.
  static const lightCardShadow = [
    BoxShadow(color: Color(0x05000000), offset: Offset(0, 1), blurRadius: 1),
    BoxShadow(color: Color(0x0A000000), offset: Offset(0, 2), blurRadius: 2),
  ];

  static const lightFloatShadow = [
    BoxShadow(color: Color(0x0A000000), offset: Offset(0, 2), blurRadius: 2),
    BoxShadow(color: Color(0x0F000000), offset: Offset(0, 8), blurRadius: 16, spreadRadius: -4),
  ];

  static ThemeData _build(ColorScheme scheme, HomeClipPalette palette) {
    final dark = scheme.brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: palette.canvas,
      canvasColor: palette.canvas,
      dividerColor: palette.hairline,
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
      fontFamily: fontFamily,
    );
    final radius8 = BorderRadius.circular(8);
    const pill = StadiumBorder();
    final sheetColor = dark ? const Color(0xFF0A0A0A) : Colors.white;
    final hairlineSide = BorderSide(color: palette.cardBorder);

    return base.copyWith(
      extensions: [palette],
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -1.6),
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -1.2),
        headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.96),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.6),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.3),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.2, color: palette.muted),
        bodyLarge: text.bodyLarge?.copyWith(height: 1.5),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.45, letterSpacing: -0.15),
        bodySmall: text.bodySmall?.copyWith(color: palette.muted, height: 1.4),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.1),
        labelMedium: text.labelMedium?.copyWith(fontWeight: FontWeight.w500),
        labelSmall: text.labelSmall?.copyWith(color: palette.muted, letterSpacing: 0),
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
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.6),
        systemOverlayStyle: overlayFor(scheme.brightness),
      ),
      dividerTheme: DividerThemeData(color: palette.hairline, thickness: 1, space: 1),
      // Primary action: ink pill (white on black / black on white).
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: pill,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: pill,
          minimumSize: const Size(64, 48),
          foregroundColor: scheme.onSurface,
          backgroundColor: palette.card,
          side: hairlineSide,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500, fontSize: 15),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: pill,
          foregroundColor: scheme.onSurface,
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurface,
          hoverColor: scheme.onSurface.withValues(alpha: .06),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          side: hairlineSide,
          backgroundColor: palette.card,
          foregroundColor: palette.muted,
          selectedBackgroundColor: scheme.onSurface,
          selectedForegroundColor: scheme.surface,
          shape: RoundedRectangleBorder(borderRadius: radius8),
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: hairlineSide,
        backgroundColor: palette.card,
        selectedColor: scheme.onSurface,
        secondarySelectedColor: scheme.onSurface,
        checkmarkColor: scheme.surface,
        labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w500),
        secondaryLabelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w500, color: scheme.surface),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        showCheckmark: false,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: palette.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(borderRadius: radius8, borderSide: hairlineSide),
        enabledBorder: OutlineInputBorder(borderRadius: radius8, borderSide: hairlineSide),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius8,
          borderSide: BorderSide(color: scheme.onSurface.withValues(alpha: .6), width: 1.2),
        ),
        hintStyle: TextStyle(color: palette.muted),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        extendedTextStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500),
        shape: const StadiumBorder(),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? scheme.surface : palette.muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? scheme.onSurface : palette.card,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Colors.transparent : palette.cardBorder,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: palette.muted, width: 1.4),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: sheetColor,
        dragHandleColor: palette.muted.withValues(alpha: 0.4),
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          side: dark ? BorderSide(color: palette.cardBorder) : BorderSide.none,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.cardBorder),
        ),
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.6),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dark ? const Color(0xFF0A0A0A) : Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: dark ? 0 : 6,
        shadowColor: Colors.black.withValues(alpha: .25),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: hairlineSide),
        textStyle: text.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: dark ? const Color(0xFF111111) : _inkLight,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: dark ? _inkDark : const Color(0xFFF2F2F2),
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: dark ? _accentDark : brandCyan,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: dark ? hairlineSide : BorderSide.none,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.muted,
        shape: RoundedRectangleBorder(borderRadius: radius8),
        titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.2),
        subtitleTextStyle: text.bodySmall?.copyWith(color: palette.muted),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.onSurface,
        linearTrackColor: palette.hairline,
        circularTrackColor: palette.hairline,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF1A1A1A) : _inkLight,
          borderRadius: BorderRadius.circular(6),
          border: dark ? Border.all(color: palette.cardBorder) : null,
        ),
        textStyle: TextStyle(fontFamily: fontFamily, fontSize: 12, color: dark ? _inkDark : Colors.white),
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
