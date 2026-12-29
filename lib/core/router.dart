import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'endpoints.dart';
import 'identity.dart';
import 'settings.dart';

class ActiveRoute {
  const ActiveRoute(this.base, {required this.isLan});
  final Uri base;
  final bool isLan;
}

/// Choisit LAN ou WAN au lancement, au retour au premier plan et à chaque
/// changement réseau. Aucune sonde périodique.
///
/// Si le serveur signe son ping, sa clé publique est apprise via le WAN (HTTPS)
/// et le LAN n'est utilisé que sur signature valide.
class ConnectionRouter extends ChangeNotifier with WidgetsBindingObserver {
  ConnectionRouter(this.settings);

  Settings settings;
  ActiveRoute? current;
  bool probing = false;
  Future<void>? _pending;
  bool _again = false;
  StreamSubscription<List<ConnectivityResult>>? _sub;

  /// Adresse publique dont le serveur ne signe pas encore son ping.
  String? _unsigned;

  bool get lanVerified => settings.pinnedKey != null;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _sub = Connectivity().onConnectivityChanged.listen((_) => _revalidate());
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _revalidate();
  }

  /// Le réseau a pu changer : on n'envoie plus rien sur l'ancienne route LAN
  /// avant de l'avoir revérifiée.
  void _revalidate() {
    if (current?.isLan ?? false) current = null;
    refresh();
  }

  /// Attend la fin d'une sonde en cours.
  Future<void> settled() => _pending ?? Future.value();

  /// Un appel pendant une sonde en cours relance une sonde après celle-ci.
  Future<void> refresh() {
    if (_pending != null) {
      _again = true;
      return _pending!;
    }
    return _pending = _run().whenComplete(() => _pending = null);
  }

  Future<void> _run() async {
    probing = true;
    notifyListeners();
    do {
      _again = false;
      current = await _select();
    } while (_again);
    probing = false;
    notifyListeners();
  }

  Future<ActiveRoute?> _select() async {
    final lan = parseLan(settings.lanUrl);
    final wan = parsePublic(settings.publicUrl);
    final lanRoute = lan == null ? null : ActiveRoute(lan, isLan: true);
    final wanRoute = wan == null ? null : ActiveRoute(wan, isLan: false);
    switch (settings.mode) {
      case RouteMode.wan:
        return wanRoute;
      case RouteMode.lan:
        if (lan == null) return null;
        if (settings.pinnedKey == null) await _pin(wan);
        if (settings.pinnedKey == null) return lanRoute;
        return await _checkLan(lan, wan) ? lanRoute : null;
      case RouteMode.auto:
        if (lan != null && await _onLocalNetwork()) {
          if (settings.pinnedKey == null) await _pin(wan);
          if (await _checkLan(lan, wan)) return lanRoute;
        }
        // Sans adresse publique, on ne bascule pas à l'aveugle sur le LAN.
        return wanRoute;
    }
  }

  Future<bool> _checkLan(Uri lan, Uri? wan) async {
    final nonce = newNonce();
    final json = await _ping(lan, nonce, const Duration(milliseconds: 800));
    if (json == null) return false;
    final key = settings.pinnedKey;
    if (key == null) return true;
    if (await verifyPing(json, nonce, key)) return true;
    // La clé a pu être régénérée : seul le WAN fait autorité.
    await _pin(wan);
    final fresh = settings.pinnedKey;
    return fresh != null && fresh != key && await verifyPing(json, nonce, fresh);
  }

  Future<void> _pin(Uri? wan) async {
    if (wan == null || _unsigned == settings.publicUrl) return;
    final nonce = newNonce();
    final json = await _ping(wan, nonce, const Duration(seconds: 3), headers: {
      if (settings.cfId.isNotEmpty) 'CF-Access-Client-Id': settings.cfId,
      if (settings.cfSecret.isNotEmpty) 'CF-Access-Client-Secret': settings.cfSecret,
    });
    if (json == null) return;
    final key = json['key'];
    if (key is! String) {
      _unsigned = settings.publicUrl;
      return;
    }
    if (await verifyPing(json, nonce, key)) {
      settings
        ..pingKey = key
        ..pingFor = settings.publicUrl;
      await settings.save();
    }
  }

  /// En données mobiles, inutile (et risqué) de sonder une adresse privée.
  Future<bool> _onLocalNetwork() async {
    final c = await Connectivity().checkConnectivity();
    return c.contains(ConnectivityResult.wifi) ||
        c.contains(ConnectivityResult.ethernet) ||
        c.contains(ConnectivityResult.vpn);
  }

  /// Sonde sans jeton. Renvoie le JSON seulement si c'est bien Nasbox.
  static Future<Map<dynamic, dynamic>?> _ping(Uri base, String nonce, Duration timeout,
      {Map<String, String> headers = const {}}) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse('$base/api/v1/ping?nonce=$nonce'))
        ..followRedirects = false
        ..headers.addAll(headers);
      return await () async {
        final res = await http.Response.fromStream(await client.send(request));
        final json = jsonDecode(res.body);
        return res.statusCode == 200 && json is Map && json['app'] == 'nasbox' ? json : null;
      }()
          .timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }
}
