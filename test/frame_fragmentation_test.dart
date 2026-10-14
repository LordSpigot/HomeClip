import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/services/frame_io.dart';
import 'package:homeclip/services/secure_codec.dart';

void main() {
  test('fragmented TCP header and payload do not freeze the event loop', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = Completer<Socket>();
    final subscription = server.listen(accepted.complete);
    final client = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
    final sender = await accepted.future.timeout(const Duration(seconds: 2));
    final codec = SecureCodec('test-fragmented-homeclip-frame');
    final reader = FrameReader(client, codec)..start();

    try {
      final received = reader.frames.first.timeout(const Duration(seconds: 3));
      final payload = await codec.encryptJson({'t': 'hello', 'number': 42});
      final header = (ByteData(4)..setUint32(0, payload.length, Endian.big))
          .buffer.asUint8List();

      // TCP may split a length prefix or the encrypted payload across reads.
      sender.add(header.sublist(0, 2));
      await sender.flush();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      sender.add(header.sublist(2));
      await sender.flush();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      sender.add(payload.sublist(0, 7));
      await sender.flush();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      sender.add(payload.sublist(7));
      await sender.flush();

      final frame = await received;
      expect(frame['t'], 'hello');
      expect(frame['number'], 42);
    } finally {
      sender.destroy();
      client.destroy();
      await subscription.cancel();
      await server.close();
    }
  });
}
