import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/widgets/sync_action_button.dart';

void main() {
  Widget screen({required bool syncing, required VoidCallback onPressed}) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SyncActionButton(
            syncing: syncing,
            onPressed: onPressed,
            tooltip: 'Synchronisieren',
          ),
        ),
      ),
    );
  }

  testWidgets('sync arrow stays mounted during syncing', (tester) async {
    var taps = 0;
    void trigger() => taps++;

    await tester.pumpWidget(screen(syncing: false, onPressed: trigger));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    expect(find.byKey(const Key('homeclip-sync-activity')), findsNothing);
    await tester.tap(find.byType(IconButton));
    expect(taps, 1);

    await tester.pumpWidget(screen(syncing: true, onPressed: trigger));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('homeclip-sync-activity')), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('homeclip-sync-activity')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byType(IconButton));
    expect(taps, 1, reason: 'A running sync cannot be started again');

    await tester.pumpWidget(screen(syncing: false, onPressed: trigger));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('homeclip-sync-activity')), findsNothing);
  });

  testWidgets('short background sync does not flash', (tester) async {
    await tester.pumpWidget(screen(syncing: false, onPressed: () {}));
    await tester.pumpWidget(screen(syncing: true, onPressed: () {}));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(screen(syncing: false, onPressed: () {}));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    expect(find.byKey(const Key('homeclip-sync-activity')), findsNothing);
    expect(tester.binding.transientCallbackCount, 0,
        reason: 'No endless UI animation should run while idle');
  });
}
