import 'package:flutter_test/flutter_test.dart';
import 'package:open_remote_app/main.dart';

void main() {
  test('Proof entspricht HMAC-SHA256 wie im Receiver', () {
    expect(authProof('key', 'The quick brown fox jumps over the lazy dog'),
        'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8');
  });

  test('jede Fehlerursache hat eine verständliche Meldung', () {
    for (final r in ['invalid_pin', 'invalid_token', 'locked']) {
      expect(authError(r), isNot(contains(r)));
    }
  });
}
