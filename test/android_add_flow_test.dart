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

  // pumpAndSettle can stop between two bottom sheets: the first route has
  // finished animating, but the async continuation has not yet pushed the
  // next route. Pump fake time in small increments until the expected sheet
  // is actually visible, or fail with a useful assertion.
  Future<void> waitForSheet(
    WidgetTester tester,
    Finder title, {
    int maxPumps = 80,
  }) async {
    for (var i = 0; i < maxPumps; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (title.evaluate().isNotEmpty) return;
    }
    expect(title, findsOneWidget,
        reason: 'Expected bottom sheet never became visible');
  }

  Widget screen({required Future<String?> Function() reader}) {
    return MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: HomeScreen(
        controller: AppController(SettingsService()),
        clipboardTextReader: reader,
      ),
    );
  }

  testWidgets('Android opens Add choices without reading the native clipboard',
      (tester) async {
    phoneSize(tester);
    var readCount = 0;

    await tester.pumpWidget(screen(reader: () async {
      readCount++;
      return 'Hallo vom Android-Handy';
    }));

    await tester.tap(find.byKey(const Key('homeclip-add')));
    await waitForSheet(tester, find.text('Zur Ablage hinzufügen'));
    await tester.pumpAndSettle();
    expect(readCount, 0,
        reason: 'Opening the menu must not access the Android clipboard');
    expect(find.text('Aus Zwischenablage'), findsOneWidget);

    await tester.tap(find.text('Aus Zwischenablage'));
    await waitForSheet(tester, find.text('Zwischenablage gefunden'));
    await tester.pumpAndSettle();
    expect(readCount, 1,
        reason: 'Clipboard should be read only after explicit selection');
    expect(find.text('Hallo vom Android-Handy'), findsOneWidget);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('A stalled Android clipboard falls back to manual input',
      (tester) async {
    phoneSize(tester);
    final stalledRead = Completer<String?>();
    await tester.pumpWidget(screen(reader: () => stalledRead.future));

    await tester.tap(find.byKey(const Key('homeclip-add')));
    await waitForSheet(tester, find.text('Zur Ablage hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aus Zwischenablage'));

    // Wait until the clipboard's own three-second timeout has run. Advancing
    // four seconds in one pump can finish the closing sheet *before* the
    // timeout even starts, falsely failing this test.
    await waitForSheet(tester, find.text('Text hinzufügen'));
    expect(find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextField),
    ), findsOneWidget,
        reason: 'The manual input sheet should contain one input field');
    expect(tester.takeException(), isNull);
  });
}
