import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/services/frame_io.dart';
import 'package:homeclip/services/net_errors.dart';
import 'package:homeclip/services/secure_codec.dart';

void main() {
  test('encrypted JSON and binary frames work over TCP loopback', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final codec = SecureCodec('homeclip-test-key');
    final blob = Uint8List.fromList(List<int>.generate(300000, (i) => i % 251));

    final serverDone = Completer<void>();
    final serverSubscription = server.listen((socket) async {
      final conn = FrameConnection(socket, codec);
      try {
        final request = (await conn.next(timeout: const Duration(seconds: 2)))!;
        expect(request.type, 'hello');
        expect(request.map['device'], 'peer-a');
        await conn.send({'t': 'hello', 'device': 'peer-b', 'name': 'Peer B'});
        await conn.sendBytes(blob);
        await conn.close();
        if (!serverDone.isCompleted) serverDone.complete();
      } catch (e, st) {
        if (!serverDone.isCompleted) serverDone.completeError(e, st);
        conn.destroy();
      }
    });

    final client = await FrameConnection.connect(
      InternetAddress.loopbackIPv4.address,
      server.port,
      codec,
    );
    await client.send({'t': 'hello', 'device': 'peer-a'});
    final response = (await client.next(timeout: const Duration(seconds: 2)))!;
    expect(response.map['device'], 'peer-b');
    expect(response.map['name'], 'Peer B');
    final binary = (await client.next(timeout: const Duration(seconds: 2)))!;
    expect(binary.isBinary, isTrue);
    expect(binary.bytes, blob);
    // Clean close between frames returns null instead of throwing.
    expect(await client.next(timeout: const Duration(seconds: 3)), isNull);

    await serverDone.future.timeout(const Duration(seconds: 3));
    client.destroy();
    await serverSubscription.cancel();
    await server.close();
  });

  test('different network keys cannot decrypt each other', () async {
    final sender = SecureCodec('room-a');
    final receiver = SecureCodec('room-b');
    final sealed = await sender.seal(SecureCodec.kindJson, [1, 2, 3]);
    await expectLater(
      receiver.open(sealed),
      throwsA(isA<WrongKeyException>()),
    );
  });

  test('v0.4 envelopes are recognised as outdated peers', () async {
    final codec = SecureCodec('room-a');
    final legacy = await codec.sealLegacyJson({'t': 'hello'});
    await expectLater(
      codec.open(legacy),
      throwsA(isA<LegacyPeerException>()),
    );
  });
}
