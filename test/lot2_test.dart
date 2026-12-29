import 'package:flutter_test/flutter_test.dart';
import 'package:nasbox_mobile/core/identity.dart';
import 'package:nasbox_mobile/core/note_format.dart';

void main() {
  test('texte simple : aller-retour', () {
    const text = 'a < b & c\n\n<b>pas du gras</b>';
    expect(isPlain(textToHtml(text)), isTrue);
    expect(htmlToText(textToHtml(text)), text);
  });

  test('détection de la mise en forme', () {
    expect(isPlain('ancienne note\nen texte'), isTrue);
    expect(isPlain('<p>a<br></p>'), isTrue);
    expect(isPlain('<p><b>a</b></p>'), isFalse);
    expect(isPlain('<p class="t">a</p>'), isFalse);
    expect(isPlain('<ol><li>a</li></ol>'), isFalse);
  });

  test('ancienne note : texte conservé tel quel', () {
    const legacy = 'A &amp; <b>';
    expect(htmlToText(legacy), legacy);
    expect(isPlain(legacy), isTrue);
  });

  test('rendu des listes numérotées', () {
    final text = parseRuns('<ol><li>a</li><li><b>b</b></li></ol>').map((r) => r.text).join();
    expect(text, '1. a\n2. b\n');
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
