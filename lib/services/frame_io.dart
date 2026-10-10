import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'net_errors.dart';
import 'secure_codec.dart';

/// One decrypted HomeClip frame: either a JSON message or raw bytes.
class Frame {
  const Frame.json(Map<String, dynamic> this.json) : bytes = null;
  const Frame.binary(Uint8List this.bytes) : json = null;

  final Map<String, dynamic>? json;
  final Uint8List? bytes;

  bool get isBinary => bytes != null;
  String? get type => json?['t'] as String?;

  Map<String, dynamic> get map =>
      json ??
      (throw const ProtocolException(
        'Nachricht erwartet, aber Binärdaten erhalten.',
      ));
}

/// Length-prefixed, encrypted request/response channel over one TCP socket.
///
/// Unlike the v0.4 reader this is pull based ([next]) with a chunk queue and
/// socket backpressure, so large transfers neither copy the whole buffer per
/// frame nor grow memory without bound.
class FrameConnection {
  FrameConnection(this.socket, this.codec, {this.maxFrameBytes = _defaultMax})
      : remoteHost = _remoteOf(socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    _subscription = socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  static const int _defaultMax = 32 * 1024 * 1024;
  static const int _pauseAbove = 8 * 1024 * 1024;
  static const int _resumeBelow = 2 * 1024 * 1024;

  static Future<FrameConnection> connect(
    String host,
    int port,
    SecureCodec codec, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    return FrameConnection(socket, codec);
  }

  final Socket socket;
  final SecureCodec codec;
  final int maxFrameBytes;
  final String remoteHost;

  final ListQueue<Uint8List> _chunks = ListQueue<Uint8List>();
  final Completer<void> _finished = Completer<void>();
  late final StreamSubscription<Uint8List> _subscription;
  Future<void> _writeChain = Future<void>.value();
  Completer<void>? _waiter;
  Object? _error;
  int _buffered = 0;
  bool _done = false;
  bool _closed = false;

  static String _remoteOf(Socket socket) {
    try {
      return socket.remoteAddress.address;
    } catch (_) {
      return '?';
    }
  }

  void _onData(Uint8List data) {
    if (data.isEmpty) return;
    _chunks.add(data);
    _buffered += data.length;
    if (_buffered > _pauseAbove && !_subscription.isPaused) {
      _subscription.pause();
    }
    _wake();
  }

  void _onError(Object error, StackTrace stackTrace) {
    _error ??= error;
    _done = true;
    if (!_finished.isCompleted) _finished.complete();
    _wake();
  }

  void _onDone() {
    _done = true;
    if (!_finished.isCompleted) _finished.complete();
    _wake();
  }

  void _wake() {
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  /// Waits until [count] bytes are buffered. Returns false on EOF/error.
  Future<bool> _fill(int count) async {
    while (_buffered < count) {
      if (_done || _closed || _error != null) return false;
      if (_subscription.isPaused) _subscription.resume();
      final waiter = Completer<void>();
      _waiter = waiter;
      await waiter.future;
    }
    return true;
  }

  Uint8List _take(int count) {
    if (_chunks.first.length == count) {
      _buffered -= count;
      _maybeResume();
      return _chunks.removeFirst();
    }
    final out = Uint8List(count);
    var offset = 0;
    while (offset < count) {
      final head = _chunks.removeFirst();
      final take = math.min(head.length, count - offset);
      out.setRange(offset, offset + take, head);
      offset += take;
      if (take < head.length) {
        _chunks.addFirst(Uint8List.sublistView(head, take));
      }
    }
    _buffered -= count;
    _maybeResume();
    return out;
  }

  void _maybeResume() {
    if (_buffered < _resumeBelow && _subscription.isPaused) {
      _subscription.resume();
    }
  }

  /// Reads the next frame. Returns null when the peer closed the connection
  /// cleanly between two frames.
  Future<Frame?> next({Duration timeout = const Duration(seconds: 20)}) =>
      _next().timeout(timeout);

  Future<Frame?> _next() async {
    if (!await _fill(4)) {
      if (_buffered == 0 && _error == null) return null;
      throw _error ?? const PeerClosedException();
    }
    final header = _take(4);
    final length = ByteData.sublistView(header).getUint32(0, Endian.big);
    if (length == 0 || length > maxFrameBytes) {
      throw ProtocolException('Ungültige Frame-Länge ($length Bytes).');
    }
    if (!await _fill(length)) throw _error ?? const PeerClosedException();
    final body = _take(length);
    final (kind, payload) = await codec.open(body);
    switch (kind) {
      case SecureCodec.kindJson:
        final decoded = jsonDecode(utf8.decode(payload));
        if (decoded is! Map) {
          throw const ProtocolException('Ungültige Nachricht empfangen.');
        }
        return Frame.json(Map<String, dynamic>.from(decoded));
      case SecureCodec.kindBinary:
        return Frame.binary(payload);
      default:
        throw ProtocolException('Unbekannter Frame-Typ $kind.');
    }
  }

  Future<void> send(Map<String, dynamic> message) => _enqueue(
        () => codec.seal(SecureCodec.kindJson, utf8.encode(jsonEncode(message))),
      );

  Future<void> sendBytes(List<int> data) =>
      _enqueue(() => codec.seal(SecureCodec.kindBinary, data));

  /// Tells the peer that its frames do not decrypt with our key.
  Future<void> sendKeyMismatch() => _enqueue(
        () async => Uint8List.fromList(const [SecureCodec.keyMismatchMarker]),
      );

  /// Answers a v0.4 peer in its own format.
  Future<void> sendLegacy(Map<String, dynamic> message) =>
      _enqueue(() => codec.sealLegacyJson(message));

  Future<void> _enqueue(Future<Uint8List> Function() build) {
    final next = _writeChain.then((_) async {
      if (_closed) throw const PeerClosedException();
      final body = await build();
      final frame = Uint8List(4 + body.length);
      ByteData.sublistView(frame, 0, 4).setUint32(0, body.length, Endian.big);
      frame.setRange(4, frame.length, body);
      socket.add(frame);
      await socket.flush();
    });
    _writeChain = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  /// Graceful close: flush, half-close and give the peer a moment to read the
  /// last frame and close its side. Avoids TCP resets that could drop data.
  Future<void> close({Duration linger = const Duration(seconds: 2)}) async {
    if (_closed) return;
    try {
      await _writeChain.timeout(const Duration(seconds: 5));
    } catch (_) {}
    _closed = true;
    try {
      await socket.close().timeout(linger);
    } catch (_) {}
    if (!_done) {
      try {
        await _finished.future.timeout(linger);
      } catch (_) {}
    }
    destroy();
  }

  void destroy() {
    _closed = true;
    try {
      socket.destroy();
    } catch (_) {}
    unawaited(_subscription.cancel());
    if (!_finished.isCompleted) _finished.complete();
    _wake();
  }
}
