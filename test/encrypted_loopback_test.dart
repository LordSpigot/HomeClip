import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/services/frame_io.dart';
import 'package:homeclip/services/secure_codec.dart';

void main() {
  test('encrypted framed TCP request/response works over loopback', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final codec = SecureCodec('homeclip-test-key');

    final serverDone = Completer<void>();
    final serverSubscription = server.listen((socket) async {
      final reader = FrameReader(socket, codec)..start();
      final writer = FrameWriter(socket, codec);
      try {
        final request = await reader.frames.first.timeout(
          const Duration(seconds: 2),
        );
        expect(request['t'], 'hello');
        expect(request['device'], 'peer-a');
        await writer.send({
          't': 'hello',
          'device': 'peer-b',
          'name': 'Peer B',
        });
        if (!serverDone.isCompleted) serverDone.complete();
      } catch (e, st) {
        if (!serverDone.isCompleted) serverDone.completeError(e, st);
      } finally {
        socket.destroy();
      }
    });

    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
      timeout: const Duration(seconds: 2),
    );
    final clientReader = FrameReader(client, codec)..start();
    final clientWriter = FrameWriter(client, codec);

    await clientWriter.send({'t': 'hello', 'device': 'peer-a'});
    final response = await clientReader.frames.first.timeout(
      const Duration(seconds: 2),
    );

    expect(response['t'], 'hello');
    expect(response['device'], 'peer-b');
    expect(response['name'], 'Peer B');

    await serverDone.future.timeout(const Duration(seconds: 2));
    client.destroy();
    await serverSubscription.cancel();
    await server.close();
  });

  test('different network keys cannot decrypt each other', () async {
    final sender = SecureCodec('room-a');
    final receiver = SecureCodec('room-b');
    final encrypted = await sender.encryptJson({'t': 'hello'});

    await expectLater(
      receiver.decryptJson(encrypted),
      throwsA(anything),
    );
  });
}
