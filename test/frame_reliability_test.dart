import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/services/frame_io.dart';
import 'package:homeclip/services/secure_codec.dart';

/// Regression tests for 0.7: frames sent right before the peer closes the
/// connection must all arrive (0.6 could drop the final file chunk / 'done'),
/// and large frames take the background-isolate crypto path.
void main() {
  Future<(ServerSocket, Socket, Socket)> connectedPair() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = Completer<Socket>();
    server.listen(accepted.complete);
    final client = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
    final peer = await accepted.future.timeout(const Duration(seconds: 2));
    return (server, client, peer);
  }

  test('all frames written before close are delivered', () async {
    final (server, client, peer) = await connectedPair();
    final codec = SecureCodec('homeclip-reliability-key');
    final reader = FrameReader(client, codec)..start();
    final writer = FrameWriter(peer, codec);
    try {
      final received = reader.frames.toList();
      for (var i = 0; i < 25; i++) {
        await writer.send({'t': 'chunk', 'seq': i});
      }
      await writer.send({'t': 'done'});
      // Close immediately after the last write, exactly like the 'get'
      // handler does after streaming a file.
      peer.destroy();

      final frames = await received.timeout(const Duration(seconds: 5));
      expect(frames.length, 26);
      expect(frames.last['t'], 'done');
      expect(frames.first['seq'], 0);
      expect(frames[24]['seq'], 24);
    } finally {
      client.destroy();
      await server.close();
    }
  });

  test('large frames round-trip through the background isolate', () async {
    final (server, client, peer) = await connectedPair();
    final codec = SecureCodec('homeclip-reliability-key');
    final reader = FrameReader(client, codec)..start();
    final writer = FrameWriter(peer, codec);
    try {
      // Well above SecureCodec.backgroundThresholdBytes and above the old
      // 2 MB frame limit of 0.6.
      final big = 'x' * (3 * 1024 * 1024);
      final first = reader.frames.first.timeout(const Duration(seconds: 20));
      await writer.send({'t': 'sync', 'payload': big});
      final frame = await first;
      expect(frame['t'], 'sync');
      expect((frame['payload'] as String).length, big.length);
    } finally {
      peer.destroy();
      client.destroy();
      await server.close();
    }
  });

  test('wrong key still fails for large frames', () async {
    final big = {'t': 'chunk', 'data': 'y' * (200 * 1024)};
    final encrypted = await SecureCodec('room-a').encryptJson(big);
    expect(encrypted.length, greaterThan(SecureCodec.backgroundThresholdBytes));
    await expectLater(SecureCodec('room-b').decryptJson(encrypted), throwsA(anything));
  });
}
