import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'api.dart';
import 'router.dart';

/// Client isolé pour les routes à session web : cookie seul, jamais de Bearer.
/// Le mot de passe n'est pas conservé ; le cookie reste en mémoire et n'est
/// envoyé qu'à l'adresse qui l'a délivré (jamais un cookie WAN sur le LAN).
class AdminSession {
  AdminSession(this.api);

  final NasApi api;
  final http.Client _client =
      IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 10));
  String? _cookie;
  Uri? _base;

  bool get loggedIn => _cookie != null && _base == api.router.current?.base;

  void forget() {
    _cookie = null;
    _base = null;
  }

  Future<void> login(String user, String password) async {
    forget();
    await api.router.settled();
    final route = api.route;
    final res = await _send(route, 'POST', '/login', json: {'user': user, 'password': password});
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw ApiException(res.statusCode, 'Identifiants refusés.');
    }
    if (res.statusCode == 429) {
      throw ApiException(429, 'Trop d\'essais : attends une minute.');
    }
    _check(res);
    final match = RegExp(r'(?:^|,\s*)session=([^;,]+)').firstMatch(res.headers['set-cookie'] ?? '');
    if (match == null) throw ApiException(401, 'Aucune session reçue.');
    _cookie = match.group(1);
    _base = route.base;
  }

  Future<http.Response> request(
    String method,
    String endpoint, {
    Map<String, String> params = const {},
    Object? json,
    String? confirm,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    await api.router.settled();
    if (!loggedIn) throw ApiException(401, 'Connexion administrateur requise.');
    final res = await _send(api.route, method, endpoint,
        params: params,
        json: json,
        timeout: timeout,
        headers: {'Cookie': 'session=$_cookie', if (confirm != null) 'X-Confirm': confirm});
    if (res.statusCode == 401) {
      forget();
      throw ApiException(401, 'Session expirée, reconnecte-toi.');
    }
    _check(res);
    return res;
  }

  Future<dynamic> getJson(String endpoint) async =>
      jsonDecode(utf8.decode((await request('GET', endpoint)).bodyBytes));

  Future<void> logout() async {
    try {
      if (loggedIn) await request('POST', '/logout');
    } finally {
      forget();
    }
  }

  void _check(http.Response res) => api.check(res.statusCode, res.headers,
      () => utf8.decode(res.bodyBytes, allowMalformed: true));

  Future<http.Response> _send(
    ActiveRoute route,
    String method,
    String endpoint, {
    Map<String, String> params = const {},
    Map<String, String> headers = const {},
    Object? json,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final request = http.Request(method, api.url(endpoint, params, route))
      ..followRedirects = false
      ..headers.addAll({...api.cloudflare(route), ...headers});
    if (json != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(json));
    }
    try {
      return await () async {
        return http.Response.fromStream(await _client.send(request));
      }()
          .timeout(timeout);
    } on TimeoutException {
      throw ApiException(0, 'Délai dépassé : vérifie l\'état avant de relancer.');
    } on Exception {
      api.router.refresh();
      throw ApiException(0, 'Connexion interrompue : vérifie l\'état avant de relancer.');
    }
  }
}
