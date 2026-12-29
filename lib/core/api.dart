import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'paths.dart';
import 'router.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message, {this.offset});

  /// Offset attendu par le serveur : seul le 409 d'un chunk répond en JSON.
  final int? offset;

  /// 0 : erreur réseau ou délai dépassé (le serveur a peut-être agi).
  final int status;
  final String message;
  bool get isNetwork => status == 0 || status == 524;
  @override
  String toString() => message;
}

class Entry {
  Entry(this.name, this.dir, this.size, this.time, this.mount);
  factory Entry.fromJson(Map<String, dynamic> j) => Entry(
        j['name'] as String,
        j['dir'] as bool? ?? false,
        j['size'] as int? ?? 0,
        j['time'] as int? ?? 0,
        j['mount'] as bool? ?? false,
      );
  final String name;
  final bool dir, mount;
  final int size, time;
}

/// Client Bearer. Aucun cookie, aucun en-tête Origin / Sec-Fetch-Site.
/// X-Confirm n'est jamais ajouté ici : chaque appelant le passe après
/// confirmation de l'utilisateur.
class NasApi {
  NasApi(this.router);

  final ConnectionRouter router;
  final http.Client _client =
      IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 10));

  ActiveRoute get route {
    final r = router.current;
    if (r == null) throw ApiException(0, 'NAS injoignable.');
    return r;
  }

  /// Le service token Cloudflare n'est envoyé que vers l'adresse publique
  /// (jamais en clair sur le LAN).
  Map<String, String> headers([ActiveRoute? on]) {
    return {
      'Authorization': 'Bearer ${router.settings.token}',
      ...cloudflare(on ?? route),
    };
  }

  Map<String, String> cloudflare(ActiveRoute r) {
    final s = router.settings;
    return {
      if (!r.isLan && s.cfId.isNotEmpty) 'CF-Access-Client-Id': s.cfId,
      if (!r.isLan && s.cfSecret.isNotEmpty)
        'CF-Access-Client-Secret': s.cfSecret,
    };
  }

  Uri url(String endpoint, [Map<String, String> params = const {}, ActiveRoute? on]) {
    final q = params.isEmpty ? '' : '?${query(params)}';
    return Uri.parse('${(on ?? route).base}/api/v1$endpoint$q');
  }

  Future<http.StreamedResponse> open(
    String method,
    String endpoint, {
    Map<String, String> params = const {},
    Map<String, String> extra = const {},
    List<int>? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    await router.settled();
    final r = route;
    final request = http.Request(method, url(endpoint, params, r))
      ..followRedirects = false
      ..headers.addAll({...headers(r), ...extra});
    if (body != null) request.bodyBytes = body;
    try {
      return await _client.send(request).timeout(timeout);
    } on TimeoutException {
      router.refresh();
      throw ApiException(0, 'Délai dépassé.');
    } on Exception {
      router.refresh();
      throw ApiException(0, 'Connexion interrompue.');
    }
  }

  Future<http.Response> send(
    String method,
    String endpoint, {
    Map<String, String> params = const {},
    Map<String, String> extra = const {},
    List<int>? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final streamed = await open(method, endpoint,
        params: params, extra: extra, body: body, timeout: timeout);
    final http.Response res;
    try {
      res = await http.Response.fromStream(streamed).timeout(timeout);
    } on Exception {
      throw ApiException(0, 'Réponse interrompue.');
    }
    check(res.statusCode, res.headers, () => utf8.decode(res.bodyBytes, allowMalformed: true));
    return res;
  }

  void check(int status, Map<String, String> headers, String Function() body) {
    final html = (headers['content-type'] ?? '').startsWith('text/html');
    if ((status >= 300 && status < 400) || (html && (status == 200 || status == 403))) {
      throw ApiException(status == 200 ? 403 : status,
          'Réponse de Cloudflare Access : vérifie le service token.');
    }
    if (status >= 200 && status < 300) return;
    if (status == 524) throw ApiException(524, 'Délai Cloudflare dépassé (524).');
    if (status == 401) throw ApiException(401, 'Jeton API refusé.');
    // Les erreurs Nasbox sont en texte brut ; une page HTML vient d'un intermédiaire.
    if (html) throw ApiException(status, 'Erreur $status (page d\'un intermédiaire réseau).');
    final text = body().trim();
    if (status == 409 && text.startsWith('{')) {
      try {
        final offset = (jsonDecode(text) as Map)['offset'];
        if (offset is int) {
          throw ApiException(409, 'Envoi désynchronisé.', offset: offset);
        }
      } on FormatException {
        // Pas du JSON : traité comme du texte.
      }
    }
    const fallback = {
      409: 'Conflit : l\'élément existe déjà ou une opération est en cours.',
      413: 'Trop volumineux.',
      428: 'Confirmation manquante.',
      429: 'Trop de requêtes, réessaie dans un instant.',
      507: 'Cache SSD du NAS insuffisant.',
    };
    throw ApiException(status,
        text.isEmpty ? fallback[status] ?? 'Erreur $status.' : text);
  }

  Future<dynamic> getJson(String endpoint,
      [Map<String, String> params = const {}]) async {
    final res = await send('GET', endpoint, params: params);
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<http.Response> sendJson(String method, String endpoint, Object body) => send(
        method,
        endpoint,
        extra: {'Content-Type': 'application/json'},
        body: utf8.encode(jsonEncode(body)),
      );

  Future<List<Entry>> list(String path) async {
    final json = await getJson('/files', {'path': path}) as List? ?? [];
    final entries = [for (final e in json) Entry.fromJson(e as Map<String, dynamic>)];
    entries.sort((a, b) => a.dir != b.dir
        ? (a.dir ? -1 : 1)
        : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return entries;
  }

  Future<(List<Entry>, bool partial)> search(String q) async {
    final res = await send('GET', '/search', params: {'q': q});
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as List? ?? [];
    return (
      [for (final e in json) Entry.fromJson(e as Map<String, dynamic>)],
      res.headers['x-partial'] == '1',
    );
  }

  Future<void> mkdir(String path) =>
      send('POST', '/files/mkdir', params: {'path': path});

  /// Synchrone côté serveur : délai long, jamais de nouvelle tentative.
  Future<void> transfer(String from, String to,
          {required bool copy, required String op, bool overwrite = false}) =>
      send('POST', copy ? '/files/copy' : '/files/move',
          params: {
            'path': from,
            'to': to,
            'op': op,
            if (overwrite) 'overwrite': '1',
          },
          extra: {if (overwrite) 'X-Confirm': 'overwrite'},
          timeout: const Duration(hours: 2));

  Future<void> cancel(String op) =>
      send('POST', '/files/cancel', params: {'op': op});

  /// [confirm] : 'delete' (vers la corbeille) ou 'purge' (définitif).
  Future<void> delete(String path, {required String confirm}) => send(
      'DELETE', '/files',
      params: {'path': path},
      extra: {'X-Confirm': confirm},
      timeout: const Duration(minutes: 5));

  Future<String> restoreOrigin(String path) async =>
      (await getJson('/trash/restore', {'path': path}))['to'] as String;

  Future<void> restore(String path, String to, {bool overwrite = false}) =>
      send('POST', '/trash/restore',
          params: {'path': path, 'to': to, if (overwrite) 'overwrite': '1'},
          extra: {if (overwrite) 'X-Confirm': 'overwrite'},
          timeout: const Duration(minutes: 5));

  /// Contenu en mémoire, borné à [max] octets.
  Future<Uint8List> bytes(String path, {int max = 40 << 20}) async {
    final res = await open('GET', '/files/content',
        params: {'path': path}, extra: {});
    if (res.statusCode != 200) {
      final body = await res.stream.bytesToString();
      check(res.statusCode, res.headers, () => body);
      throw ApiException(res.statusCode, 'Réponse inattendue.');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
      out.add(chunk);
      if (out.length > max) {
        throw ApiException(413, 'Fichier trop volumineux pour un aperçu.');
      }
    }
    return out.takeBytes();
  }

  // --- Envois ---

  Future<void> putContent(String path, Uint8List data,
          {required bool overwrite, required Duration timeout}) =>
      send('PUT', '/files/content',
          params: {'path': path, if (overwrite) 'overwrite': '1'},
          extra: {if (overwrite) 'X-Confirm': 'overwrite'},
          body: data,
          timeout: timeout);

  Future<(String id, int chunk)> uploadInit(String path, int size,
      {required bool overwrite}) async {
    final res = await send('POST', '/files/upload/init',
        params: {
          'path': path,
          'size': '$size',
          if (overwrite) 'overwrite': '1',
        },
        extra: {if (overwrite) 'X-Confirm': 'overwrite'});
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return (j['id'] as String, j['chunk'] as int);
  }

  /// Renvoie l'offset attendu par le serveur après ce morceau.
  Future<int> uploadChunk(String id, String path, int offset, Uint8List data) async {
    try {
      await send('PUT', '/files/upload/chunk',
          params: {'id': id, 'path': path, 'offset': '$offset'},
          body: data,
          timeout: const Duration(seconds: 95));
      return offset + data.length;
    } on ApiException catch (e) {
      if (e.offset != null) return e.offset!;
      rethrow;
    }
  }

  Future<int> uploadOffset(String id, String path) async =>
      (await getJson('/files/upload/status', {'id': id, 'path': path}))['offset'] as int;

  Future<void> uploadComplete(String id, String path, Duration timeout) =>
      send('POST', '/files/upload/complete',
          params: {'id': id, 'path': path}, timeout: timeout);

  Future<void> uploadAbort(String id, String path) =>
      send('DELETE', '/files/upload', params: {'id': id, 'path': path});
}
