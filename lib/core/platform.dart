import 'package:flutter/services.dart';

class LocalFile {
  LocalFile(this.uri, this.name, this.size);
  factory LocalFile.fromMap(Map<dynamic, dynamic> m) =>
      LocalFile(m['uri'] as String, m['name'] as String, m['size'] as int);
  final String uri, name;
  final int size;
}

/// Pont vers MainActivity.kt (URI de contenu, sélecteur, service).
class Platform {
  static const _channel = MethodChannel('nasbox/platform');

  static List<LocalFile> _files(List<dynamic>? raw) =>
      [for (final m in raw ?? const []) LocalFile.fromMap(m as Map)];

  static void onShared(void Function() callback) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') callback();
    });
  }

  /// Vide la file du menu « Partager ».
  static Future<List<LocalFile>> takeShared() async =>
      _files(await _channel.invokeListMethod('takeShared'));

  static Future<List<LocalFile>> pickFiles() async =>
      _files(await _channel.invokeListMethod('pickFiles'));

  static Future<Uint8List> read(String uri, int offset, int length) async =>
      (await _channel.invokeMethod<Uint8List>(
          'read', {'uri': uri, 'offset': offset, 'length': length}))!;

  /// Ouvre « Enregistrer sous » ; null si annulé.
  static Future<int?> createDocument(String name) =>
      _channel.invokeMethod<int>('create', {'name': name});

  static Future<void> write(int handle, Uint8List data) =>
      _channel.invokeMethod('write', {'handle': handle, 'data': data});

  static Future<void> close(int handle, {required bool keep}) =>
      _channel.invokeMethod('close', {'handle': handle, 'keep': keep});

  /// [sensitive] masque l'aperçu du presse-papiers (Android 13+).
  static Future<void> copy(String text, {bool sensitive = false}) =>
      _channel.invokeMethod('copy', {'text': text, 'sensitive': sensitive});

  static Future<void> shareText(String text) =>
      _channel.invokeMethod('shareText', {'text': text});

  static Future<void> service(bool active) =>
      _channel.invokeMethod('service', {'active': active});
}
