import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/pairing/join_link.dart';

void main() {
  group('JoinLink', () {
    const key = 'Abc_DEF-1234567890xyzQ';

    test('round trip', () {
      final link = JoinLink.build(key);
      expect(link, startsWith('homeclip://join?k='));
      expect(JoinLink.parseKey(link), key);
    });

    test('plain key stays as it is', () {
      expect(JoinLink.parseKey('  $key \n'), key);
    });

    test('rejects foreign links and empty input', () {
      expect(JoinLink.parseKey('https://example.org/?k=$key'), isNull);
      expect(JoinLink.parseKey('homeclip://join'), isNull);
      expect(JoinLink.parseKey(''), isNull);
    });
  });
}
