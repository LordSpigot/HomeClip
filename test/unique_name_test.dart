import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/services/app_controller.dart';

void main() {
  final now = DateTime(2026, 10, 24, 20, 15, 3);

  String name(String original, {ClipKind kind = ClipKind.image, Set<String> taken = const {}}) =>
      AppController.uniqueFileName(original, kind: kind, now: now, taken: taken);

  test('distinct original names are kept', () {
    expect(name('IMG_4711.jpg'), 'IMG_4711.jpg');
    expect(name('Urlaub.png'), 'Urlaub.png');
  });

  test('generic phone names become date-time names', () {
    expect(name('image.jpg'), 'Foto 2026-10-24 20.15.03.jpg');
    expect(name('FullSizeRender.jpeg'), 'Foto 2026-10-24 20.15.03.jpeg');
    expect(name('video.mov', kind: ClipKind.video), 'Video 2026-10-24 20.15.03.mov');
  });

  test('a name already in the list is never reused', () {
    expect(name('IMG_4711.jpg', taken: {'img_4711.jpg'}), 'Foto 2026-10-24 20.15.03.jpg');
    expect(
      name('image.jpg', taken: {'foto 2026-10-24 20.15.03.jpg'}),
      'Foto 2026-10-24 20.15.03 (2).jpg',
    );
    expect(name('Bericht.pdf', kind: ClipKind.file, taken: {'bericht.pdf'}), 'Bericht (2).pdf');
  });

  test('checksum survives the network format', () {
    final item = ClipItem(
      id: 'a',
      kind: ClipKind.image,
      createdAt: DateTime.utc(2026),
      createdHlc: '1',
      revisionHlc: '1',
      originDeviceId: 'd',
      fileName: 'x.jpg',
      sha256: 'abc',
    );
    final parsed = ClipItem.fromJson(Map<String, dynamic>.from(item.toNetworkJson())..remove('hasPayload'));
    expect(parsed.sha256, 'abc');
    expect(parsed.copyWith(localFileName: 'y').sha256, 'abc');
  });
}
