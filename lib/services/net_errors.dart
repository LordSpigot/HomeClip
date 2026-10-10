/// Network errors with a user-readable German message.
///
/// Every failure that reaches the UI should explain what went wrong instead of
/// silently retrying, so these exceptions carry finished sentences.
class HomeClipNetException implements Exception {
  const HomeClipNetException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The remote side sent a frame in the v0.4 JSON envelope format.
class LegacyPeerException extends HomeClipNetException {
  const LegacyPeerException()
      : super(
          'Die Gegenstelle verwendet eine ältere HomeClip-Version (0.4 oder '
          'älter). Bitte alle Geräte auf dieselbe Version aktualisieren.',
        );
}

/// AES-GCM authentication failed: the peer uses another network key.
class WrongKeyException extends HomeClipNetException {
  const WrongKeyException()
      : super(
          'Entschlüsselung fehlgeschlagen – die Gegenstelle verwendet einen '
          'anderen Netzwerkschlüssel.',
        );
}

class ProtocolException extends HomeClipNetException {
  const ProtocolException(super.message);
}

class PeerClosedException extends HomeClipNetException {
  const PeerClosedException()
      : super('Die Gegenstelle hat die Verbindung unerwartet geschlossen.');
}

class SelfConnectionException extends HomeClipNetException {
  const SelfConnectionException()
      : super('Diese Adresse gehört zu diesem Gerät selbst.');
}

/// The peer answered with an explicit error frame.
class RemoteErrorException extends HomeClipNetException {
  const RemoteErrorException(super.message, {this.code});

  final String? code;
}
