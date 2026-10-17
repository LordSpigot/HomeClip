import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'secure_codec.dart';

/// Upper bound for one encrypted frame.
///
/// 0.6.x accepted 2 MB, which a long text history could exceed in a single
/// `sync` frame; the receiving peer then dropped the connection on every
/// attempt and the peer disappeared after three failures. Text entries are
/// capped at [maxTextChars] (see AppController), so 32 MB leaves room for a
/// large history while still rejecting garbage length prefixes.
const maxFrameBytes = 32 * 1024 * 1024;

class FrameWriter {
  FrameWriter(this.socket, this.codec);

  final Socket socket;
  final SecureCodec codec;

  Future<void> send(Map<String, dynamic> value) async {
    final payload = await codec.encryptJson(value);
    final frame = Uint8List(4 + payload.length);
    ByteData.sublistView(frame).setUint32(0, payload.length, Endian.big);
    frame.setRange(4, frame.length, payload);
    // One write per frame: avoids a tiny 4-byte TCP segment per message.
    socket.add(frame);
    await socket.flush();
  }
}

class FrameReader {
  FrameReader(this.socket, this.codec);

  static const _initialCapacity = 64 * 1024;

  final Socket socket;
  final SecureCodec codec;
  final StreamController<Map<String, dynamic>> _controller = StreamController();
  StreamSubscription<List<int>>? _subscription;

  // Contiguous byte buffer with read/write cursors. The previous List<int>
  // stored every byte as a boxed element and used removeRange(0, n) per
  // frame, which is O(buffer) and very slow for 256 KB file chunks.
  Uint8List _buffer = Uint8List(_initialCapacity);
  int _start = 0;
  int _end = 0;

  bool _draining = false;
  bool _newDataDuringDrain = false;
  bool _socketDone = false;

  Stream<Map<String, dynamic>> get frames => _controller.stream;

  int get _available => _end - _start;

  void start() {
    _subscription = socket.listen(
      (data) {
        _append(data);
        _newDataDuringDrain = true;
        _scheduleDrain();
      },
      onDone: () {
        // A peer typically writes its last frames and closes immediately.
        // Closing the stream right here (as 0.6 did) could drop frames that
        // were still waiting in the buffer, e.g. the final file chunk or the
        // 'done' marker. Drain first, then close.
        _socketDone = true;
        _scheduleDrain();
      },
      onError: (Object error, StackTrace stack) {
        if (!_controller.isClosed) _controller.addError(error, stack);
      },
      cancelOnError: true,
    );
  }

  void _append(List<int> data) {
    if (data.isEmpty) return;
    if (_end + data.length > _buffer.length) {
      final available = _available;
      final needed = available + data.length;
      if (needed <= _buffer.length) {
        // Enough room once consumed bytes are dropped: compact in place.
        _buffer.setRange(0, available, _buffer, _start);
      } else {
        var capacity = _buffer.length;
        while (capacity < needed) {
          capacity *= 2;
        }
        final grown = Uint8List(capacity)
          ..setRange(0, available, _buffer, _start);
        _buffer = grown;
      }
      _start = 0;
      _end = available;
    }
    _buffer.setRange(_end, _end + data.length, data);
    _end += data.length;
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
      if (_newDataDuringDrain && !_controller.isClosed) {
        _scheduleDrain();
      } else if (_socketDone && !_controller.isClosed) {
        unawaited(_controller.close());
      }
    }
  }

  Future<void> _drain() async {
    while (_available >= 4 && !_controller.isClosed) {
      final length = ByteData.sublistView(_buffer, _start, _start + 4)
          .getUint32(0, Endian.big);
      if (length <= 0 || length > maxFrameBytes) {
        _controller.addError(StateError('Invalid frame length: $length'));
        await close();
        return;
      }
      if (_available < 4 + length) {
        // TCP is a byte stream. Wait for the socket callback to supply the
        // missing bytes instead of immediately trying this same header again.
        return;
      }
      // sublist copies, so later appends cannot change the payload while it
      // is being decrypted asynchronously.
      final payload = _buffer.sublist(_start + 4, _start + 4 + length);
      _start += 4 + length;
      if (_start == _end) {
        _start = 0;
        _end = 0;
        // Give memory of a large transfer back once the buffer is empty.
        if (_buffer.length > 4 * 1024 * 1024) {
          _buffer = Uint8List(_initialCapacity);
        }
      }
      try {
        final frame = await codec.decryptJson(payload);
        if (_controller.isClosed) return;
        _controller.add(frame);
      } catch (e, st) {
        if (!_controller.isClosed) _controller.addError(e, st);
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
