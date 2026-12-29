import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/endpoints.dart';
import '../core/settings.dart';
import '../main.dart';
import 'browser_screen.dart';
import 'dialogs.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.services, {super.key, this.first = false});
  final Services services;
  final bool first;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final Settings old = widget.services.router.settings;
  late final lan = TextEditingController(text: old.lanUrl);
  late final pub = TextEditingController(text: old.publicUrl);
  late final token = TextEditingController(text: old.token);
  late final cfId = TextEditingController(text: old.cfId);
  late final cfSecret = TextEditingController(text: old.cfSecret);
  bool busy = false;

  @override
  void dispose() {
    for (final c in [lan, pub, token, cfId, cfSecret]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (lan.text.trim().isNotEmpty && parseLan(lan.text) == null) {
      return toast(context, 'Adresse locale : http:// vers une IP privée, ou https://.');
    }
    if (pub.text.trim().isNotEmpty && parsePublic(pub.text) == null) {
      return toast(context, 'L\'adresse publique doit être en https://.');
    }
    final next = Settings(
      lanUrl: lan.text.trim(),
      publicUrl: pub.text.trim(),
      token: token.text.trim(),
      cfId: cfId.text.trim(),
      cfSecret: cfSecret.text.trim(),
      mode: old.mode,
      pingKey: old.pingKey,
      pingFor: old.pingFor,
    );
    if (!next.isConfigured) return toast(context, 'Il faut un jeton et au moins une adresse.');
    setState(() => busy = true);
    await next.save();
    widget.services.admin.forget();
    widget.services.thumbs.invalidateIndex();
    final router = widget.services.router..settings = next;
    await router.refresh();
    String? problem;
    try {
      await widget.services.api.getJson('/stats');
    } on ApiException catch (e) {
      problem = e.message;
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (problem != null) return toast(context, 'Enregistré, mais le test échoue : $problem');
    if (widget.first) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => BrowserScreen(widget.services)));
    } else {
      toast(context, 'Connexion réussie (${router.current!.isLan ? 'LAN' : 'WAN'}).');
    }
  }

  Widget _field(TextEditingController c, String label, {bool secret = false, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: secret ? TextInputType.visiblePassword : TextInputType.url,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connexion')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _field(lan, 'Adresse locale', hint: 'http://192.168.1.10:8080'),
        _field(pub, 'Adresse publique', hint: 'https://nas.exemple.be'),
        _field(token, 'Jeton API', secret: true),
        _field(cfId, 'CF-Access-Client-Id (facultatif)', secret: true),
        _field(cfSecret, 'CF-Access-Client-Secret (facultatif)', secret: true),
        if (old.pinnedKey != null)
          TextButton(
            onPressed: () async {
              old.pingKey = '';
              await old.save();
              if (context.mounted) setState(() {});
            },
            child: const Text('Oublier la clé du NAS (vérification LAN)'),
          ),
        const Text('En HTTP local, le jeton circule en clair : n\'utilise ce mode que sur un réseau de confiance.'),
        const SizedBox(height: 16),
        FilledButton(onPressed: busy ? null : _save, child: Text(busy ? 'Test…' : 'Enregistrer et tester')),
      ]),
    );
  }
}
