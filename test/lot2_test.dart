import 'package:flutter_test/flutter_test.dart';
import 'package:nasbox_mobile/core/identity.dart';
import 'package:nasbox_mobile/core/note_format.dart';

void main() {
  test('aperçu d\'une note mise en forme', () {
    expect(htmlToText('<p>a &lt; b &amp; c</p><p><br></p><p><b>d</b></p>'), 'a < b & c\n\nd');
  });

  test('ancienne note : texte conservé tel quel', () {
    expect(htmlToText('A &amp; <b>'), 'A &amp; <b>');
  });

  // Vecteur produit par backend/ping_signed_test.go (TestVector).
  test('signature du ping Go', () async {
    const key = '6kpsY+KcUgq+9VB7Ey7F+ZVHdq6+vnuSQh7qaRRG0iw=';
    const sig = 'lsKMaQ4xfeEL9taAgqGMrtDlwtduB80VhT7ANbfGAsX6VaXbkzi0qo7883gr6OpTs8i6p6wGrBxCkIaHcra0CQ==';
    final nonce = '0f' * 16;
    expect(await verifyPing({'sig': sig}, nonce, key), isTrue);
    expect(await verifyPing({'sig': sig}, '0e' * 16, key), isFalse);
    expect(await verifyPing({}, nonce, key), isFalse);
  });
}
