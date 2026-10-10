import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/models/hlc.dart';
import 'package:homeclip/models/merge_policy.dart';

ClipItem item({
  required String revision,
  DateTime? deletedAt,
}) {
  final created = DateTime.utc(2026, 10, 10, 10);
  return ClipItem(
    id: 'same-id',
    kind: ClipKind.text,
    createdAt: created,
    createdHlc: HlcStamp.legacy(created, 'origin'),
    revisionHlc: revision,
    originDeviceId: 'origin',
    text: 'hello',
    deletedAt: deletedAt,
  );
}

void main() {
  test('newer revision wins regardless of which peer owns it', () {
    const older = HlcStamp(wallMillis: 100, counter: 0, nodeId: 'windows');
    const newer = HlcStamp(wallMillis: 101, counter: 0, nodeId: 'iphone');
    expect(
      MergePolicy.incomingWins(
        item(revision: older.encode()),
        item(revision: newer.encode()),
      ),
      isTrue,
    );
  });

  test('newer tombstone beats stale live record', () {
    const live = HlcStamp(wallMillis: 100, counter: 0, nodeId: 'windows');
    const deleted = HlcStamp(wallMillis: 105, counter: 0, nodeId: 'iphone');
    expect(
      MergePolicy.incomingWins(
        item(revision: live.encode()),
        item(
          revision: deleted.encode(),
          deletedAt: DateTime.utc(2026, 10, 10, 11),
        ),
      ),
      isTrue,
    );
  });

  test('stale live record cannot resurrect newer tombstone', () {
    const tombstone = HlcStamp(wallMillis: 105, counter: 0, nodeId: 'iphone');
    const stale = HlcStamp(wallMillis: 100, counter: 0, nodeId: 'windows');
    expect(
      MergePolicy.incomingWins(
        item(
          revision: tombstone.encode(),
          deletedAt: DateTime.utc(2026, 10, 10, 11),
        ),
        item(revision: stale.encode()),
      ),
      isFalse,
    );
  });

  test('legacy v0.3 records receive deterministic HLC fields', () {
    final legacyItem = ClipItem.fromJson({
      'id': 'legacy',
      'kind': 'text',
      'createdAt': '2026-10-10T10:00:00.000Z',
      'originDeviceId': 'old-device',
      'text': 'old',
      'sizeBytes': 3,
    });
    expect(legacyItem.createdHlc, isNotEmpty);
    expect(legacyItem.revisionHlc, legacyItem.createdHlc);
  });
}
