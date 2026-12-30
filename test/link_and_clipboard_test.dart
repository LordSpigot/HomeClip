import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/services/app_controller.dart';
import 'package:homeclip/services/file_clipboard_service.dart';

ClipItem _text(String value) => ClipItem(
      id: 't',
      kind: ClipKind.text,
      createdAt: DateTime.utc(2026, 12, 30),
      createdHlc: '1',
      revisionHlc: '1',
      originDeviceId: 'a',
      text: value,
    );

void main() {
  test('a single web address is a link, other text is not', () {
    expect(AppController.linkOf(_text('https://example.org/a?b=1')), 'https://example.org/a?b=1');
    expect(AppController.linkOf(_text('  http://192.168.1.5:8080  ')), 'http://192.168.1.5:8080');
    expect(AppController.linkOf(_text('www.example.org')), 'https://www.example.org');
    expect(AppController.linkOf(_text('Schau mal https://example.org')), isNull);
    expect(AppController.linkOf(_text('https://a.org\nhttps://b.org')), isNull);
    expect(AppController.linkOf(_text('javascript:alert(1)')), isNull);
    expect(AppController.linkOf(_text('ftp://example.org')), isNull);
  });

  test('clipboard claim survives JSON (synced between devices)', () {
    final claimed = _text('x').copyWith(copiedBy: 'pc', copiedByName: 'Windows-PC', revisionHlc: '2');
    final parsed = ClipItem.fromJson(claimed.toJson());
    expect(parsed.copiedBy, 'pc');
    expect(parsed.copiedByName, 'Windows-PC');
    expect(parsed.copyWith(pinned: true).copiedBy, 'pc');
  });

  test('32-bit DIB without alpha becomes opaque RGBA, bottom-up rows flipped', () {
    // 2x2, bottom-up: first stored row is the bottom row.
    final pixels = Uint8List.fromList([
      // bottom row: blue, green (BGRA, alpha 0)
      255, 0, 0, 0, 0, 255, 0, 0,
      // top row: red, white
      0, 0, 255, 0, 255, 255, 255, 0,
    ]);
    final rgba = FileClipboardService.dibPixelsToRgba(pixels, 0, 2, 2, 32);
    expect(rgba.sublist(0, 4), [255, 0, 0, 255]); // top-left red
    expect(rgba.sublist(4, 8), [255, 255, 255, 255]); // top-right white
    expect(rgba.sublist(8, 12), [0, 0, 255, 255]); // bottom-left blue
    expect(rgba.sublist(12, 16), [0, 255, 0, 255]); // bottom-right green
  });

  test('24-bit DIB rows are padded to 4 bytes', () {
    // 1x2 top-down (negative height): each row 3 bytes + 1 padding.
    final pixels = Uint8List.fromList([0, 0, 255, 0, 0, 255, 0, 0]);
    final rgba = FileClipboardService.dibPixelsToRgba(pixels, 0, 1, -2, 24);
    expect(rgba, [255, 0, 0, 255, 0, 255, 0, 255]);
  });
}
