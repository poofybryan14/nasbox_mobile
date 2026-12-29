import 'package:flutter_test/flutter_test.dart';
import 'package:nasbox_mobile/core/endpoints.dart';
import 'package:nasbox_mobile/core/paths.dart';

void main() {
  test('cleartext réservé aux adresses privées', () {
    expect(parseLan('http://192.168.1.10:8080/'), isNotNull);
    expect(parseLan('http://172.31.0.2'), isNotNull);
    expect(parseLan('http://172.32.0.2'), isNull);
    expect(parseLan('http://8.8.8.8'), isNull);
    expect(parseLan('http://192.168.1.10.evil.com'), isNull);
    expect(parsePublic('http://nas.example.org'), isNull);
    expect(parsePublic('https://nas.example.org'), isNotNull);
  });

  test('encodage des chemins', () {
    expect(query({'path': 'hdd3to/a b+c&d#é.jpg'}),
        'path=hdd3to%2Fa%20b%2Bc%26d%23%C3%A9.jpg');
  });

  test('noms de copie', () {
    expect(freeName('a.jpg', {'a.jpg'}), 'a (copie).jpg');
    expect(freeName('a.jpg', {'a.jpg', 'a (copie).jpg'}), 'a (copie 2).jpg');
    expect(freeName('.env', {'.env'}), '.env (copie)');
  });
}
