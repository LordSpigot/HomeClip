import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/models/hlc.dart';
import 'package:homeclip/services/secure_codec.dart';
import 'package:homeclip/services/storage_service.dart';

ClipItem entry(String id, {String rev = 'a', bool pinned = false}) {
  final stamp = HlcStamp.legacy(DateTime.utc(2026, 11, 19), 'dev-$rev');
  return ClipItem(
    id: id,
    kind: ClipKind.text,
    createdAt: DateTime.utc(2026, 11, 19),
    createdHlc: stamp,
    revisionHlc: stamp,
    originDeviceId: 'dev',
    text: 'Text $id',
    pinned: pinned,
  );
}

/// Protocol 5 (HomeClip 0.12): binary frames, Argon2 keys, delta sync.
void main() {
  group('SecureCodec v5', () {
    test('binary attachment travels as raw bytes', () async {
      final codec = SecureCodec('room');
      final bytes = Uint8List.fromList(List.generate(70000, (i) => i % 251));
      final frame = await codec.encryptJson({'t': 'chunk', 'seq': 3, SecureCodec.binaryKey: bytes});
      // No base64: the frame is only a little larger than the data itself.
      expect(frame.length, lessThan(bytes.length + 200));
      expect(frame[0], SecureCodec.magic);
      expect(frame[1], SecureCodec.version);
      final back = await codec.decryptJson(frame);
      expect(back['t'], 'chunk');
      expect(back['seq'], 3);
      expect(back[SecureCodec.binaryKey], bytes);
    });

    test('frames without attachment have no binary key', () async {
      final codec = SecureCodec('room');
      final back = await codec.decryptJson(await codec.encryptJson({'t': 'hello'}));
      expect(back.containsKey(SecureCodec.binaryKey), isFalse);
    });

    test('old JSON envelope (HomeClip 0.11) is recognised', () async {
      final legacy = utf8.encode(jsonEncode({'n': 'AA==', 'c': 'AA==', 'm': 'AA=='}));
      await expectLater(
        SecureCodec('room').decryptJson(legacy),
        throwsA(isA<LegacyProtocolException>()),
      );
    });

    test('wrong key fails', () async {
      final frame = await SecureCodec('room-a').encryptJson({'t': 'hello'});
      await expectLater(SecureCodec('room-b').decryptJson(frame), throwsA(anything));
    });
  });

  group('Argon2 network keys', () {
    test('same key gives the same result on every device, others differ', () async {
      final a = await NetworkKeys.deriveNow('mein-schluessel');
      final b = await NetworkKeys.deriveNow('mein-schluessel');
      final c = await NetworkKeys.deriveNow('mein-schluesseL');
      expect(a.cipherKey, b.cipherKey);
      expect(a.roomHash, b.roomHash);
      expect(a.cipherKey, isNot(c.cipherKey));
      expect(a.cipherKey.length, 32);
      expect(a.roomHash.length, 16);
    });

    test('cached key bytes rebuild the same keys', () async {
      final a = await NetworkKeys.deriveNow('abc-123-xyz');
      final b = NetworkKeys.fromCipherKey(Uint8List.fromList(a.cipherKey));
      expect(b.roomHash, a.roomHash);
    });
  });

  group('delta sync', () {
    test('only changed entries are listed after a sequence number', () async {
      final storage = StorageService();
      await storage.upsertLocal(entry('one'));
      await storage.upsertLocal(entry('two'));
      final seq = storage.syncSeq;
      expect(storage.changesSince(0).length, 2);
      expect(storage.changesSince(seq), isEmpty);

      await storage.upsertLocal(entry('two', rev: 'b', pinned: true));
      final changes = storage.changesSince(seq);
      expect(changes.single['id'], 'two');
      expect(changes.single['pinned'], isTrue);
      expect(storage.syncSeq, greaterThan(seq));
    });

    test('every start has a new epoch', () {
      expect(StorageService().syncEpoch, isNot(StorageService().syncEpoch));
    });
  });

  test('pinned flag survives JSON and merging, pinned entries sort first', () async {
    final pinned = ClipItem.fromJson(entry('p', pinned: true).toJson());
    expect(pinned.pinned, isTrue);
    expect(entry('x').toJson().containsKey('pinned'), isFalse);

    final storage = StorageService();
    await storage.upsertLocal(entry('old'));
    await storage.mergeRemoteBatch([entry('old', rev: 'z', pinned: true)]);
    expect(storage.byId('old')!.pinned, isTrue);
    await storage.upsertLocal(entry('new', rev: 'y'));
    expect(storage.visibleItems.first.id, 'old');
  });
}
