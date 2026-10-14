import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'secure_codec.dart';

class FrameWriter {
  FrameWriter(this.socket, this.codec);

  final Socket socket;
  final SecureCodec codec;

  Future<void> send(Map<String, dynamic> value) async {
    final payload = await codec.encryptJson(value);
    final header = ByteData(4)..setUint32(0, payload.length, Endian.big);
    socket.add(header.buffer.asUint8List());
    socket.add(payload);
    await socket.flush();
  }
}

class FrameReader {
  FrameReader(this.socket, this.codec);

  final Socket socket;
  final SecureCodec codec;
  final List<int> _buffer = [];
  final StreamController<Map<String, dynamic>> _controller = StreamController();
  StreamSubscription<List<int>>? _subscription;
  bool _draining = false;

  Stream<Map<String, dynamic>> get frames => _controller.stream;

  void start() {
    _subscription = socket.listen(
      (data) {
        _buffer.addAll(data);
        _scheduleDrain();
      },
      onDone: () => _controller.close(),
      onError: _controller.addError,
      cancelOnError: true,
    );
  }

  void _scheduleDrain() {
    if (_draining) return;
    _draining = true;
    _drain().whenComplete(() {
      _draining = false;
      if (_buffer.length >= 4 && !_controller.isClosed) _scheduleDrain();
    });
  }

  Future<void> _drain() async {
    while (_buffer.length >= 4) {
      final header = Uint8List.fromList(_buffer.sublist(0, 4));
      final length = ByteData.sublistView(header).getUint32(0, Endian.big);
      if (length <= 0 || length > 2 * 1024 * 1024) {
        _controller.addError(StateError('Invalid frame length: $length'));
        await close();
        return;
      }
      if (_buffer.length < 4 + length) return;
      final payload = _buffer.sublist(4, 4 + length);
      _buffer.removeRange(0, 4 + length);
      try {
        _controller.add(await codec.decryptJson(payload));
      } catch (e, st) {
        _controller.addError(e, st);
        await close();
        return;
      }
    }
  }

  Future<void> close() async {
    await _subscription?.cancel();
    if (!_controller.isClosed) await _controller.close();
  }
}
