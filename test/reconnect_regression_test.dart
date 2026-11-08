import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/services/p2p_service.dart';
import 'package:homeclip/services/storage_service.dart';

ClipItem file(String id, {bool local = true, bool deleted = false}) => ClipItem(
      id: id,
      kind: ClipKind.image,
      createdAt: DateTime.utc(2026, 11, 8),
      createdHlc: 'revision',
      revisionHlc: 'revision',
      originDeviceId: 'local',
      fileName: '$id.jpg',
      localFileName: local ? '$id.jpg' : null,
      deletedAt: deleted ? DateTime.utc(2026, 11, 8, 1) : null,
      sizeBytes: 1024,
    );

void main() {
  test('files absent from the remote index are actively offered', () {
    final offers = P2PService.payloadOffersForRemote(
      [file('new-file')],
      const {},
    );
    expect(offers, ['new-file']);
  });

  test('remote metadata without payload is offered the local copy', () {
    expect(
      P2PService.payloadOffersForRemote(
        [file('missing'), file('complete')],
        const {'missing': false, 'complete': true},
      ),
      ['missing'],
    );
  });

  test('missing local payload, deleted entries and text are never offered', () {
    final text = ClipItem(
      id: 'text',
      kind: ClipKind.text,
      createdAt: DateTime.utc(2026, 11, 8),
      createdHlc: 'revision',
      revisionHlc: 'revision',
      originDeviceId: 'local',
      text: 'hello',
    );
    expect(
      P2PService.payloadOffersForRemote(
        [file('remote-only', local: false), file('deleted', deleted: true), text],
        const {},
      ),
      isEmpty,
    );
  });

  test('unchanged metadata snapshot is reused and invalidated on writes', () async {
    final storage = StorageService();
    final empty = storage.networkSnapshot;
    expect(empty, isEmpty);

    await storage.upsertLocal(file('first'));
    final first = storage.networkSnapshot;
    expect(first.single['id'], 'first');
    expect(identical(first, storage.networkSnapshot), isTrue);

    await storage.upsertLocal(file('second'));
    final second = storage.networkSnapshot;
    expect(identical(first, second), isFalse);
    expect(second.length, 2);
    expect(first.length, 1); // old snapshots remain stable during encryption
  });
}
