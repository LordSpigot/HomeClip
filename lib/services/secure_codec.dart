import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

import 'net_errors.dart';

/// AES-256-GCM sealing for HomeClip frames.
///
/// v5 frame body (after the 4-byte big-endian length prefix):
///
///     [0xC5 magic][12-byte nonce][ciphertext][16-byte GCM tag]
///
/// The plaintext starts with one kind byte: 1 = UTF-8 JSON, 2 = raw bytes.
/// Raw bytes are used for file chunks, so payloads are no longer base64
/// encoded twice (v0.4 needed ~1.8× the file size on the wire).
class SecureCodec {
  SecureCodec(String networkKey)
      : _secretKey = SecretKey(sha256.convert(utf8.encode(networkKey)).bytes);

  static const int magic = 0xC5;

  /// Unencrypted one-byte answer: "your frame did not decrypt with my key".
  /// Lets the other side show a precise error instead of a dropped socket.
  static const int keyMismatchMarker = 0xC6;
  static const int kindJson = 1;
  static const int kindBinary = 2;

  static const int _nonceLength = 12;
  static const int _macLength = 16;
  static const int _legacyFirstByte = 0x7B; // '{' of the v0.4 JSON envelope
  static final List<int> _aad = utf8.encode('homeclip/5');

  final SecretKey _secretKey;
  final AesGcm _cipher = AesGcm.with256bits();

  Future<Uint8List> seal(int kind, List<int> data) async {
    final clear = Uint8List(data.length + 1);
    clear[0] = kind;
    clear.setRange(1, clear.length, data);
    final box = await _cipher.encrypt(clear, secretKey: _secretKey, aad: _aad);
    final mac = box.mac.bytes;
    final out = Uint8List(
      1 + box.nonce.length + box.cipherText.length + mac.length,
    );
    var offset = 0;
    out[offset++] = magic;
    out.setAll(offset, box.nonce);
    offset += box.nonce.length;
    out.setAll(offset, box.cipherText);
    offset += box.cipherText.length;
    out.setAll(offset, mac);
    return out;
  }

  /// Returns the frame kind and its decrypted payload.
  Future<(int, Uint8List)> open(Uint8List body) async {
    if (body.isEmpty) throw const ProtocolException('Leerer Netzwerk-Frame.');
    if (body[0] == _legacyFirstByte) throw const LegacyPeerException();
    if (body[0] == keyMismatchMarker) throw const WrongKeyException();
    if (body[0] != magic || body.length < 1 + _nonceLength + _macLength + 1) {
      throw const ProtocolException(
        'Unbekanntes Datenformat – das ist kein HomeClip-Gerät.',
      );
    }
    final nonce = Uint8List.sublistView(body, 1, 1 + _nonceLength);
    final cipherText = Uint8List.sublistView(
      body,
      1 + _nonceLength,
      body.length - _macLength,
    );
    final mac = Mac(Uint8List.sublistView(body, body.length - _macLength));

    final List<int> clear;
    try {
      clear = await _cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: _secretKey,
        aad: _aad,
      );
    } catch (_) {
      throw const WrongKeyException();
    }
    if (clear.isEmpty) throw const ProtocolException('Leere Nachricht.');
    final bytes = clear is Uint8List ? clear : Uint8List.fromList(clear);
    return (bytes[0], Uint8List.sublistView(bytes, 1));
  }

  /// v0.4 JSON envelope. Only used to answer outdated peers with a readable
  /// error, so their UI tells the user to update.
  Future<Uint8List> sealLegacyJson(Map<String, dynamic> value) async {
    final clear = utf8.encode(jsonEncode(value));
    final box = await _cipher.encrypt(clear, secretKey: _secretKey);
    final envelope = jsonEncode({
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    });
    return Uint8List.fromList(utf8.encode(envelope));
  }
}
