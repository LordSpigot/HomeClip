/// Setup link shown as QR code: `homeclip://join?k=<Netzwerkschlüssel>`.
///
/// Whoever scans it joins the same HomeClip network, so the code is only
/// shown after an explicit tap in the settings.
class JoinLink {
  static const scheme = 'homeclip';

  static String build(String networkKey) =>
      Uri(scheme: scheme, host: 'join', queryParameters: {'k': networkKey}).toString();

  /// Returns the network key from a scanned/pasted link, the trimmed text
  /// itself if it is a plain key, or null for anything else (e.g. a URL).
  static String? parseKey(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    if (text.toLowerCase().startsWith('$scheme:')) {
      final uri = Uri.tryParse(text);
      final key = uri?.queryParameters['k']?.trim();
      return (key == null || key.isEmpty) ? null : key;
    }
    if (text.contains('://') || text.contains(RegExp(r'\s'))) return null;
    return text;
  }
}
