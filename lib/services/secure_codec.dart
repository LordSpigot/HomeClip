import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

class SecureCodec {
  SecureCodec(String networkKey)
      : _secretKey = SecretKey(sha256.convert(utf8.encode(networkKey)).bytes);

  final SecretKey _secretKey;
  final Cipher _cipher = AesGcm.with256bits();

  Future<Uint8List> encryptJson(Map<String, dynamic> value) async {
    final clear = utf8.encode(jsonEncode(value));
    final box = await _cipher.encrypt(clear, secretKey: _secretKey);
    final envelope = jsonEncode({
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    });
    return Uint8List.fromList(utf8.encode(envelope));
  }

  Future<Map<String, dynamic>> decryptJson(List<int> envelopeBytes) async {
    final envelope = jsonDecode(utf8.decode(envelopeBytes)) as Map<String, dynamic>;
    final box = SecretBox(
      base64Decode(envelope['c'] as String),
      nonce: base64Decode(envelope['n'] as String),
      mac: Mac(base64Decode(envelope['m'] as String)),
    );
    final clear = await _cipher.decrypt(box, secretKey: _secretKey);
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(clear)) as Map);
  }
}
