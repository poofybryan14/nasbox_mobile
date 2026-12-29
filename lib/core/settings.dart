import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum RouteMode { auto, lan, wan }

/// Toute la configuration est dans le stockage chiffré. Ne jamais la journaliser.
class Settings {
  Settings({
    this.lanUrl = '',
    this.publicUrl = '',
    this.token = '',
    this.cfId = '',
    this.cfSecret = '',
    this.mode = RouteMode.auto,
    this.pingKey = '',
    this.pingFor = '',
  });

  String lanUrl, publicUrl, token, cfId, cfSecret;
  RouteMode mode;

  /// Clé publique du ping signé, et adresse publique qui l'a fournie.
  String pingKey, pingFor;

  String? get pinnedKey => pingKey.isNotEmpty && pingFor == publicUrl ? pingKey : null;

  bool get isConfigured =>
      token.isNotEmpty && (lanUrl.isNotEmpty || publicUrl.isNotEmpty);

  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<Settings> load() async {
    final all = await _store.readAll();
    return Settings(
      lanUrl: all['lan'] ?? '',
      publicUrl: all['public'] ?? '',
      token: all['token'] ?? '',
      cfId: all['cfId'] ?? '',
      cfSecret: all['cfSecret'] ?? '',
      mode: RouteMode.values.asNameMap()[all['mode']] ?? RouteMode.auto,
      pingKey: all['pingKey'] ?? '',
      pingFor: all['pingFor'] ?? '',
    );
  }

  Future<void> save() async {
    final values = {
      'lan': lanUrl,
      'public': publicUrl,
      'token': token,
      'cfId': cfId,
      'cfSecret': cfSecret,
      'mode': mode.name,
      'pingKey': pingKey,
      'pingFor': pingFor,
    };
    for (final e in values.entries) {
      await _store.write(key: e.key, value: e.value);
    }
  }
}
