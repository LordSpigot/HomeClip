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
  bool _newDataDuringDrain = false;

  Stream<Map<String, dynamic>> get frames => _controller.stream;

  void start() {
    _subscription = socket.listen(
      (data) {
        _buffer.addAll(data);
        _newDataDuringDrain = true;
        _scheduleDrain();
      },
      onDone: () => _controller.close(),
      onError: _controller.addError,
      cancelOnError: true,
    );
  }

  void _scheduleDrain() {
    if (_draining || _controller.isClosed) return;
    _draining = true;
    unawaited(_processAvailable());
  }

  Future<void> _processAvailable() async {
    try {
      do {
        // Another pass is needed only if NEW socket bytes arrive while the
        // current asynchronous decrypt is running. An incomplete frame alone
        // must NEVER schedule another pass (that would busy-loop the UI).
        _newDataDuringDrain = false;
        await _drain();
      } while (_newDataDuringDrain && !_controller.isClosed);
    } catch (error, stack) {
      if (!_controller.isClosed) _controller.addError(error, stack);
    } finally {
      _draining = false;
      // A packet may arrive between the last incomplete-frame check and
      // completion of this async method. Do not lose that wake-up.
      if (_newDataDuringDrain && !_controller.isClosed) _scheduleDrain();
    }
  }

  Future<void> _drain() async {
    while (_buffer.length >= 4 && !_controller.isClosed) {
      final header = Uint8List.fromList(_buffer.sublist(0, 4));
      final length = ByteData.sublistView(header).getUint32(0, Endian.big);
      if (length <= 0 || length > 2 * 1024 * 1024) {
        _controller.addError(StateError('Invalid frame length: $length'));
        await close();
        return;
      }
      if (_buffer.length < 4 + length) {
        // TCP is a byte stream. Wait for the socket callback to supply the
        // missing bytes instead of immediately trying this same header again.
        return;
      }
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
