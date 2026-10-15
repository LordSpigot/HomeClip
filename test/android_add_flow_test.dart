import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/screens/home_screen.dart';
import 'package:homeclip/services/app_controller.dart';
import 'package:homeclip/services/settings_service.dart';

void main() {
  void phoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('Android opens Add choices without reading the native clipboard',
      (tester) async {
    phoneSize(tester);
    var readCount = 0;
    final controller = AppController(SettingsService());

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: HomeScreen(
        controller: controller,
        clipboardTextReader: () async {
          readCount++;
          return 'Hallo vom Android-Handy';
        },
      ),
    ));

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(readCount, 0);
    expect(find.text('Zur Ablage hinzufügen'), findsOneWidget);
    expect(find.text('Aus Zwischenablage'), findsOneWidget);

    await tester.tap(find.text('Aus Zwischenablage'));
    await tester.pumpAndSettle();
    expect(readCount, 1);
    expect(find.text('Zwischenablage gefunden'), findsOneWidget);
    expect(find.text('Hallo vom Android-Handy'), findsOneWidget);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('A stalled Android clipboard falls back to manual input',
      (tester) async {
    phoneSize(tester);
    final stalledRead = Completer<String?>();
    final controller = AppController(SettingsService());
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: HomeScreen(
        controller: controller,
        clipboardTextReader: () => stalledRead.future,
      ),
    ));

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aus Zwischenablage'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Text hinzufügen'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
