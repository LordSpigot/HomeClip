import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/screens/home_screen.dart';
import 'package:homeclip/screens/setup_screen.dart';
import 'package:homeclip/services/app_controller.dart';
import 'package:homeclip/services/settings_service.dart';
import 'package:homeclip/theme/app_theme.dart';
import 'package:homeclip/widgets/format.dart';
import 'package:homeclip/widgets/homeclip_logo.dart';

HomeClipLogoPainter _painter(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(of: find.byType(HomeClipLogo), matching: find.byType(CustomPaint)),
  );
  return paint.painter! as HomeClipLogoPainter;
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

void main() {
  group('HomeClipLogo', () {
    testWidgets('uses the dark artwork in dark mode', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(body: Center(child: HomeClipLogo(size: 64))),
      ));
      expect(_painter(tester).dark, isTrue);
    });

    testWidgets('uses the light artwork in light mode', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: Center(child: HomeClipLogo(size: 64))),
      ));
      expect(_painter(tester).dark, isFalse);
    });

    testWidgets('explicit variant overrides the theme', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: HomeClipLogo(variant: HomeClipLogoVariant.dark),
        ),
      ));
      expect(_painter(tester).dark, isTrue);
    });

    testWidgets('wordmark shows the product name', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: Center(child: HomeClipWordmark())),
      ));
      expect(find.text('HomeClip', findRichText: true), findsOneWidget);
      expect(find.byType(HomeClipLogo), findsOneWidget);
    });
  });

  group('AppTheme', () {
    test('both themes carry the HomeClip palette', () {
      expect(AppTheme.light().extension<HomeClipPalette>(), isNotNull);
      expect(AppTheme.dark().extension<HomeClipPalette>(), isNotNull);
      expect(AppTheme.dark().brightness, Brightness.dark);
    });

    test('app canvas matches the native splash colours (no flash on start)', () {
      final light = File('branding/platform/android/app/src/main/res/values/colors.xml');
      final dark = File('branding/platform/android/app/src/main/res/values-night/colors.xml');
      // Only meaningful from the repository root (preflight job).
      if (!light.existsSync() || !dark.existsSync()) return;
      expect(light.readAsStringSync(), contains(_hex(AppTheme.canvasLight)));
      expect(dark.readAsStringSync(), contains(_hex(AppTheme.canvasDark)));
    });
  });

  group('format', () {
    final now = DateTime(2026, 10, 14, 15, 30);

    test('relative day labels', () {
      expect(formatWhen(DateTime(2026, 10, 14, 9, 5), now: now), 'Heute 09:05');
      expect(formatWhen(DateTime(2026, 10, 13, 23, 59), now: now), 'Gestern 23:59');
      expect(formatWhen(DateTime(2026, 10, 1, 8, 0), now: now), '01.10. · 08:00');
      expect(formatWhen(DateTime(2025, 12, 24, 18, 0), now: now), '24.12.2025 · 18:00');
    });

    test('day buckets', () {
      expect(dayBucket(DateTime(2026, 10, 14, 1), now: now), 'Heute');
      expect(dayBucket(DateTime(2026, 10, 13, 22), now: now), 'Gestern');
      expect(dayBucket(DateTime(2026, 10, 10), now: now), 'Diese Woche');
      expect(dayBucket(DateTime(2026, 9, 20), now: now), 'Diesen Monat');
      expect(dayBucket(DateTime(2026, 1, 1), now: now), 'Älter');
    });

    test('byte sizes', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    });

    test('link detection', () {
      expect(looksLikeUrl('https://example.org/a'), isTrue);
      expect(looksLikeUrl('www.example.org'), isTrue);
      expect(looksLikeUrl('Kein Link hier'), isFalse);
    });
  });

  testWidgets('setup screen shows the logo and rejects short keys', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final controller = AppController(SettingsService());
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: SetupScreen(controller: controller),
    ));
    expect(find.byType(HomeClipLogo), findsOneWidget);
    await tester.tap(find.text('Los geht’s'));
    await tester.pump();
    expect(find.text('Bitte mindestens 12 Zeichen verwenden.'), findsOneWidget);
  });

  testWidgets('home screen renders header and empty state', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final controller = AppController(SettingsService());
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: HomeScreen(controller: controller),
    ));
    expect(find.byType(HomeClipWordmark), findsOneWidget);
    expect(find.text('Deine Ablage ist leer.'), findsOneWidget);
    expect(find.text('Hinzufügen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
