import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/platform.dart' as native;

/// Télécharge en flux vers l'emplacement choisi par l'utilisateur.
Future<void> saveToDevice(
  BuildContext context,
  NasApi api,
  String name, {
  String endpoint = '/files/content',
  Map<String, String> params = const {},
  int? size,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));
  int? handle;
  try {
    handle = await native.Platform.createDocument(name);
    if (handle == null) return;
    say('Téléchargement en cours…');
    final res = await api.open('GET', endpoint, params: params);
    if (res.statusCode != 200) {
      final body = await res.stream.bytesToString();
      api.check(res.statusCode, res.headers, () => body);
      throw ApiException(res.statusCode, 'Réponse inattendue.');
    }
    var received = 0;
    await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
      received += chunk.length;
      await native.Platform.write(
          handle, chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
    }
    final expected = size ?? res.contentLength;
    if (expected != null && received != expected) throw ApiException(0, 'Fichier incomplet.');
    await native.Platform.close(handle, keep: true);
    say('$name enregistré.');
  } catch (e) {
    if (handle != null) await native.Platform.close(handle, keep: false);
    say(e is ApiException ? e.message : 'Téléchargement impossible.');
  }
}
