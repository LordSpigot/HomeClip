import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/models/clip_item.dart';
import 'package:homeclip/models/hlc.dart';
import 'package:homeclip/services/net_errors.dart';
import 'package:homeclip/services/p2p_service.dart';
import 'package:homeclip/services/settings_service.dart';
import 'package:homeclip/services/storage_service.dart';

const _key = 'homeclip-shared-test-key';

class _Node {
  _Node(this.p2p, this.storage, this.clock);
  final P2PService p2p;
  final StorageService storage;
  final HybridLogicalClock clock;
}

Future<_Node> _startNode(String id, {String key = _key}) async {
  final dir = await Directory.systemTemp.createTemp('homeclip-$id-');
  final storage = StorageService();
  await storage.initialize(baseDirectory: dir);
  final clock = HybridLogicalClock(id);
  final p2p = P2PService(
    settings: AppSettings(
      deviceId: id,
      deviceName: 'Node $id',
      networkKey: key,
      themeMode: 'system',
      autoDownloadBytes: 50 * 1024 * 1024,
    ),
    storage: storage,
    clock: clock,
    onChanged: () {},
    port: 0,
    enableDiscovery: false,
  );
  await p2p.start();
  addTearDown(p2p.stop);
  return _Node(p2p, storage, clock);
}

ClipItem _text(_Node node, String origin, String id, String text) {
  final stamp = node.clock.tick().encode();
  return ClipItem(
    id: id,
    kind: ClipKind.text,
    createdAt: DateTime.now().toUtc(),
    createdHlc: stamp,
    revisionHlc: stamp,
    originDeviceId: origin,
    text: text,
    sizeBytes: text.length,
  );
}

void main() {
  test('peers sync both ways, transfer files and propagate deletions',
      () async {
    final a = await _startNode('node-a');
    final b = await _startNode('node-b');

    await a.storage.upsertLocal(_text(a, 'node-a', 'text-a', 'hello from a'));

    final sourceDir = await Directory.systemTemp.createTemp('homeclip-src-');
    final source = File('${sourceDir.path}${Platform.pathSeparator}photo.jpg');
    final bytes = List<int>.generate(700000, (i) => (i * 31) & 0xff);
    await source.writeAsBytes(bytes);
    final stamp = b.clock.tick().encode();
    await b.storage.importFile(
      ClipItem(
        id: 'file-b',
        kind: ClipKind.image,
        createdAt: DateTime.now().toUtc(),
        createdHlc: stamp,
        revisionHlc: stamp,
        originDeviceId: 'node-b',
        fileName: 'photo.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: bytes.length,
      ),
      source.path,
    );

    final peer = await a.p2p.connectEndpoint('127.0.0.1', b.p2p.localPort);
    expect(peer.deviceId, 'node-b');
    expect(a.storage.byId('file-b'), isNotNull);
    expect(b.storage.byId('text-a')?.text, 'hello from a');
    // B learned A from the inbound session.
    expect(b.p2p.peers.map((p) => p.deviceId), contains('node-a'));

    await a.p2p.download('file-b');
    final local = a.storage.byId('file-b')!;
    expect(local.hasLocalPayload, isTrue);
    expect(await File(a.storage.payloadPath(local)!).readAsBytes(), bytes);

    // Deletion on B reaches A through B's own outbound sync.
    await b.storage.markDeleted('text-a', revisionHlc: b.clock.tick().encode());
    await b.p2p.syncNow();
    expect(a.storage.byId('text-a')!.isDeleted, isTrue);

    // Equal state: the session ends after the hello exchange.
    final sentBefore = a.p2p.itemsSent;
    await a.p2p.syncNow();
    expect(a.p2p.itemsSent, sentBefore);
    expect(a.p2p.peers.length, 1);
  });

  test('a peer with another key gets a clear error', () async {
    final a = await _startNode('node-a');
    final c = await _startNode('node-c', key: 'a-completely-different-key');
    await expectLater(
      c.p2p.connectEndpoint('127.0.0.1', a.p2p.localPort),
      throwsA(isA<WrongKeyException>()),
    );
    expect(a.p2p.peers, isEmpty);
  });

  test('direct endpoints accept private IPv4 only', () {
    expect(P2PService.parseEndpoint('192.168.178.20')?.port, 45873);
    expect(P2PService.parseEndpoint('homeclip://10.0.0.5:5000')?.port, 5000);
    expect(P2PService.parseEndpoint('8.8.8.8:45873'), isNull);
    expect(P2PService.parseEndpoint('192.168.1.2:99999'), isNull);
  });
}
