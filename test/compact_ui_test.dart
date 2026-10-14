import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/models/hlc.dart';
import 'package:homeclip/services/app_controller.dart';
import 'package:homeclip/services/settings_service.dart';
import 'package:homeclip/widgets/clip_card.dart';
import 'package:homeclip/widgets/glass_surface.dart';

void main() {
  testWidgets('GlassSurface renders its child', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GlassSurface(child: Text('HomeClip')))));
    expect(find.text('HomeClip'), findsOneWidget);
  });

  testWidgets('compact text card shows a copy icon, not a copy label', (tester) async {
    final now = DateTime.now();
    final stamp = HlcStamp.legacy(now, 'device');
    final entry = ClipItem(
      id: 'local-1',
      kind: ClipKind.text,
      createdAt: now,
      createdHlc: stamp,
      revisionHlc: stamp,
      originDeviceId: 'device',
      text: 'Kurzer Text',
    );
    final controller = AppController(SettingsService());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ClipCard(item: entry, controller: controller))));
    expect(find.text('Kurzer Text'), findsOneWidget);
    expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
    expect(find.text('Kopieren'), findsNothing);
  });
}
