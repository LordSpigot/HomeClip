import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

/// AES-256-GCM envelope for every HomeClip frame.
///
/// Wire format is unchanged since v0.4 (JSON envelope with base64 nonce,
/// ciphertext and MAC), so 0.6.x peers stay compatible.
///
/// Performance (0.7): `package:cryptography` runs AES-GCM in pure Dart. For
/// file chunks and large sync lists that work used to run on the UI isolate
/// and caused visible stutter on Windows and older Android phones during
/// transfers. Large frames are now encrypted/decrypted in a short-lived
/// background isolate; small control frames stay inline because spawning an
/// isolate would cost more than the work itself.
class SecureCodec {
  SecureCodec(String networkKey)
      : _keyBytes = Uint8List.fromList(
          sha256.convert(utf8.encode(networkKey)).bytes,
        );

  /// Frames above this size are processed off the UI isolate.
  static const backgroundThresholdBytes = 48 * 1024;

  // Only plain bytes are kept so the key can be sent to a worker isolate.
  final Uint8List _keyBytes;

  Future<Uint8List> encryptJson(Map<String, dynamic> value) {
    final clear = utf8.encode(jsonEncode(value));
    if (clear.length < backgroundThresholdBytes) {
      return _encrypt(_keyBytes, clear);
    }
    return _encryptInBackground(_keyBytes, clear);
  }

  Future<Map<String, dynamic>> decryptJson(List<int> envelopeBytes) {
    if (envelopeBytes.length < backgroundThresholdBytes) {
      return _decrypt(_keyBytes, envelopeBytes);
    }
    return _decryptInBackground(
      _keyBytes,
      envelopeBytes is Uint8List
          ? envelopeBytes
          : Uint8List.fromList(envelopeBytes),
    );
  }

  // Static so the isolate closure captures nothing but key and data.
  static Future<Uint8List> _encryptInBackground(
    Uint8List key,
    Uint8List clear,
  ) =>
      Isolate.run(() => _encrypt(key, clear));

  static Future<Map<String, dynamic>> _decryptInBackground(
    Uint8List key,
    Uint8List bytes,
  ) =>
      Isolate.run(() => _decrypt(key, bytes));

  static Future<Uint8List> _encrypt(List<int> key, List<int> clear) async {
    final box = await AesGcm.with256bits().encrypt(
      clear,
      secretKey: SecretKey(key),
    );
    final envelope = jsonEncode({
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    });
    return Uint8List.fromList(utf8.encode(envelope));
  }

  static Future<Map<String, dynamic>> _decrypt(
    List<int> key,
    List<int> envelopeBytes,
  ) async {
    final envelope =
        jsonDecode(utf8.decode(envelopeBytes)) as Map<String, dynamic>;
    final box = SecretBox(
      base64Decode(envelope['c'] as String),
      nonce: base64Decode(envelope['n'] as String),
      mac: Mac(base64Decode(envelope['m'] as String)),
    );
    final clear = await AesGcm.with256bits().decrypt(
      box,
      secretKey: SecretKey(key),
    );
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(clear)) as Map);
  }
}
