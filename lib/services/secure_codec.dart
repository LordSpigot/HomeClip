import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

/// Keys derived from the network key ("Netzwerkschlüssel").
///
/// Since 0.12 (protocol 5) the key is stretched with Argon2id instead of a
/// single SHA-256. A short, self-made key can then no longer be tried
/// millions of times per second: every guess costs ~19 MB of memory and
/// noticeable CPU time. Derivation runs once per key in a background
/// isolate; AppController caches the result on the device.
class NetworkKeys {
  const NetworkKeys(this.cipherKey, this.roomHash);

  /// AES-256-GCM key for every frame.
  final Uint8List cipherKey;

  /// Public, non-secret label used in the DNS-SD service name, so devices
  /// of the same network find each other. Derived from the Argon2 output
  /// (0.11 published 32 bits of a plain SHA-256 of the key, which made an
  /// offline dictionary check of short keys cheap).
  final String roomHash;

  /// Fixed, public salt: every device must derive the same key without
  /// exchanging anything first.
  static const salt = 'HomeClip/protocol-5/network-key';

  // OWASP recommendation for Argon2id (m = 19 MiB, t = 2, p = 1).
  static const memoryKiB = 19456;
  static const iterations = 2;

  static Future<NetworkKeys> derive(String networkKey) =>
      Isolate.run(() => deriveNow(networkKey));

  static Future<NetworkKeys> deriveNow(String networkKey) async {
    final argon = Argon2id(
      parallelism: 1,
      memory: memoryKiB,
      iterations: iterations,
      hashLength: 32,
    );
    final secret = await argon.deriveKey(
      secretKey: SecretKey(utf8.encode(networkKey)),
      nonce: utf8.encode(salt),
    );
    return fromCipherKey(Uint8List.fromList(await secret.extractBytes()));
  }

  static NetworkKeys fromCipherKey(Uint8List cipherKey) {
    final room = sha256
        .convert([...utf8.encode('homeclip-room:'), ...cipherKey])
        .toString()
        .substring(0, 16);
    return NetworkKeys(cipherKey, room);
  }

  /// Cache id of a network key (so a changed key is derived again).
  static String fingerprint(String networkKey) =>
      sha256.convert(utf8.encode('$salt|$networkKey')).toString();

  /// Fast stand-in for tests only (no Argon2).
  static NetworkKeys forTesting(String networkKey) =>
      fromCipherKey(Uint8List.fromList(sha256.convert(utf8.encode(networkKey)).bytes));
}

/// Thrown for a frame of HomeClip 0.11 or older (protocol 4, JSON envelope).
class LegacyProtocolException implements Exception {
  const LegacyProtocolException();
  @override
  String toString() =>
      'Gerät mit älterer HomeClip-Version (bis 0.11) – bitte dort aktualisieren.';
}

/// AES-256-GCM envelope for every HomeClip frame (protocol 5).
///
/// Wire format of one encrypted frame:
///
///     'H' 0x05 | nonce (12) | ciphertext | mac (16)
///
/// Clear text: `uint32 jsonLength | json (UTF-8) | binary attachment`.
/// A frame map may carry raw bytes under [binaryKey] (file chunks). They
/// travel as they are instead of base64 inside the JSON: about 25 % less
/// data and no base64 encode/decode for every chunk.
///
/// Large frames are encrypted/decrypted in a short-lived background isolate;
/// small control frames stay inline because spawning an isolate would cost
/// more than the work itself.
class SecureCodec {
  SecureCodec.withKeys(NetworkKeys keys) : _keyBytes = keys.cipherKey;

  /// Test helper: plain SHA-256 instead of Argon2 (fast).
  SecureCodec(String passphrase) : _keyBytes = NetworkKeys.forTesting(passphrase).cipherKey;

  static const binaryKey = '_bin';
  static const magic = 0x48; // 'H'
  static const version = 0x05;

  /// Frames above this size are processed off the UI isolate.
  static const backgroundThresholdBytes = 48 * 1024;

  // Only plain bytes are kept so the key can be sent to a worker isolate.
  final Uint8List _keyBytes;

  Future<Uint8List> encryptJson(Map<String, dynamic> value) {
    final clear = _pack(value);
    if (clear.length < backgroundThresholdBytes) {
      return _encrypt(_keyBytes, clear);
    }
    return _encryptInBackground(_keyBytes, clear);
  }

  Future<Map<String, dynamic>> decryptJson(List<int> envelopeBytes) {
    final bytes =
        envelopeBytes is Uint8List ? envelopeBytes : Uint8List.fromList(envelopeBytes);
    if (bytes.isNotEmpty && bytes[0] == 0x7B) {
      // '{' = JSON envelope of protocol 4.
      return Future.error(const LegacyProtocolException());
    }
    if (bytes.length < backgroundThresholdBytes) {
      return _decrypt(_keyBytes, bytes);
    }
    return _decryptInBackground(_keyBytes, bytes);
  }

  // Static so the isolate closure captures nothing but key and data.
  static Future<Uint8List> _encryptInBackground(Uint8List key, Uint8List clear) =>
      Isolate.run(() => _encrypt(key, clear));

  static Future<Map<String, dynamic>> _decryptInBackground(Uint8List key, Uint8List bytes) =>
      Isolate.run(() => _decrypt(key, bytes));

  static Uint8List _pack(Map<String, dynamic> value) {
    Uint8List? binary;
    var map = value;
    final raw = value[binaryKey];
    if (raw != null) {
      binary = raw is Uint8List ? raw : Uint8List.fromList(raw as List<int>);
      map = Map<String, dynamic>.of(value)..remove(binaryKey);
    }
    final json = utf8.encode(jsonEncode(map));
    final out = Uint8List(4 + json.length + (binary?.length ?? 0));
    ByteData.sublistView(out).setUint32(0, json.length, Endian.big);
    out.setRange(4, 4 + json.length, json);
    if (binary != null) out.setRange(4 + json.length, out.length, binary);
    return out;
  }

  static Map<String, dynamic> _unpack(Uint8List clear) {
    if (clear.length < 4) throw const FormatException('Frame zu kurz');
    final jsonLength = ByteData.sublistView(clear, 0, 4).getUint32(0, Endian.big);
    if (4 + jsonLength > clear.length) throw const FormatException('Ungültiger Frame');
    final map = Map<String, dynamic>.from(
      jsonDecode(utf8.decode(Uint8List.sublistView(clear, 4, 4 + jsonLength))) as Map,
    );
    if (clear.length > 4 + jsonLength) {
      map[binaryKey] = Uint8List.sublistView(clear, 4 + jsonLength);
    }
    return map;
  }

  static Future<Uint8List> _encrypt(Uint8List key, Uint8List clear) async {
    final box = await AesGcm.with256bits().encrypt(
      clear,
      secretKey: SecretKey(key),
    );
    final out = Uint8List(2 + box.nonce.length + box.cipherText.length + box.mac.bytes.length);
    out[0] = magic;
    out[1] = version;
    var offset = 2;
    out.setRange(offset, offset += box.nonce.length, box.nonce);
    out.setRange(offset, offset += box.cipherText.length, box.cipherText);
    out.setRange(offset, out.length, box.mac.bytes);
    return out;
  }

  static Future<Map<String, dynamic>> _decrypt(Uint8List key, Uint8List bytes) async {
    const nonceLength = 12;
    const macLength = 16;
    if (bytes.length < 2 + nonceLength + macLength || bytes[0] != magic) {
      throw const FormatException('Kein HomeClip-Frame');
    }
    if (bytes[1] != version) {
      throw FormatException('HomeClip-Protokoll ${bytes[1]} wird nicht unterstützt');
    }
    final box = SecretBox(
      Uint8List.sublistView(bytes, 2 + nonceLength, bytes.length - macLength),
      nonce: Uint8List.sublistView(bytes, 2, 2 + nonceLength),
      mac: Mac(Uint8List.sublistView(bytes, bytes.length - macLength)),
    );
    final clear = await AesGcm.with256bits().decrypt(
      box,
      secretKey: SecretKey(key),
    );
    return _unpack(clear is Uint8List ? clear : Uint8List.fromList(clear));
  }
}
