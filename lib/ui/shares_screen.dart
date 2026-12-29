import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/endpoints.dart';
import '../core/paths.dart';
import '../core/platform.dart' as native;
import '../main.dart';
import 'dialogs.dart';
import 'folder_picker.dart';
import 'route_chip.dart';

/// Toujours l'adresse publique, jamais celle du LAN.
String? publicLink(Services s, String relative) {
  final base = parsePublic(s.router.settings.publicUrl);
  return base == null ? null : '$base$relative';
}

Future<void> createShare(BuildContext context, Services s, String path) async {
  if (publicLink(s, '') == null) {
    return toast(context, 'Configure d\'abord l\'adresse publique.');
  }
  // Un disque racine ne se partage pas.
  if (path.isEmpty) return;
  try {
    final disks = (await s.api.list('')).where((e) => e.mount).map((e) => e.name);
    if (disks.contains(path)) {
      if (context.mounted) toast(context, 'Un disque entier ne peut pas être partagé.');
      return;
    }
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
    return;
  }
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => _ShareForm(s, path)));
}

class _ShareForm extends StatefulWidget {
  const _ShareForm(this.services, this.path);
  final Services services;
  final String path;

  @override
  State<_ShareForm> createState() => _ShareFormState();
}

class _ShareFormState extends State<_ShareForm> {
  final password = TextEditingController();
  final hours = TextEditingController(text: '24');
  final maxMB = TextEditingController(text: '0');
  final perms = {'read'};
  bool busy = false;
  String? link;

  @override
  void dispose() {
    password.dispose();
    hours.dispose();
    maxMB.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final h = int.tryParse(hours.text), m = int.tryParse(maxMB.text);
    if (h == null || h < 0 || m == null || m < 0 || perms.isEmpty) {
      return toast(context, 'Vérifie les droits, la durée et la limite.');
    }
    setState(() => busy = true);
    try {
      final res = await widget.services.api.sendJson('POST', '/shares', {
        'path': widget.path,
        'perms': ['read', 'upload', 'modify'].where(perms.contains).join(','),
        'password': password.text,
        'hours': h,
        'maxMB': m,
      });
      final url = (jsonDecode(res.body) as Map)['url'] as String;
      if (mounted) setState(() => link = publicLink(widget.services, url));
    } on ApiException catch (e) {
      if (!mounted) return;
      toast(context, e.isNetwork ? '${e.message} Vérifie la liste des partages.' : e.message);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    const labels = {'read': 'Lecture', 'upload': 'Envoi', 'modify': 'Modification'};
    return Scaffold(
      appBar: AppBar(title: Text('Partager ${baseName(widget.path)}')),
      body: ListView(padding: const EdgeInsets.all(16), children: link != null
          ? [
              SelectableText(link!),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => native.Platform.shareText(link!), child: const Text('Envoyer le lien')),
              OutlinedButton(
                  onPressed: () async {
                    await native.Platform.copy(link!);
                    if (context.mounted) toast(context, 'Lien copié.');
                  },
                  child: const Text('Copier')),
            ]
          : [
              for (final e in labels.entries)
                CheckboxListTile(
                  title: Text(e.value),
                  value: perms.contains(e.key),
                  onChanged: (v) => setState(() => v! ? perms.add(e.key) : perms.remove(e.key)),
                ),
              TextField(
                controller: password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Mot de passe (facultatif)'),
              ),
              TextField(
                  controller: hours,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Durée en heures (0 = sans expiration)')),
              TextField(
                  controller: maxMB,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Limite par fichier en Mo (0 = illimité)')),
              const SizedBox(height: 16),
              FilledButton(onPressed: busy ? null : _create, child: const Text('Créer le lien')),
            ]),
    );
  }
}

class SharesScreen extends StatefulWidget {
  const SharesScreen(this.services, {super.key});
  final Services services;

  @override
  State<SharesScreen> createState() => _SharesScreenState();
}

class _SharesScreenState extends State<SharesScreen> {
  NasApi get api => widget.services.api;
  List<dynamic>? shares;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final list = await api.getJson('/shares') as List? ?? [];
      if (mounted) {
        setState(() {
          shares = list;
          error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  String _expiry(int seconds) {
    if (seconds == 0) return 'sans expiration';
    final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    final date = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return d.isBefore(DateTime.now()) ? 'expiré le $date' : 'jusqu\'au $date';
  }

  Future<void> _revoke(Map<dynamic, dynamic> share) async {
    if (!await confirm(context, 'Révoquer ce partage ?', '${share['path']}', 'Révoquer')) return;
    try {
      await api.send('DELETE', '/shares/${share['id']}');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) await load();
  }

  Future<void> _new() async {
    final dir = await Navigator.push<String>(context,
        MaterialPageRoute(builder: (_) => FolderPicker(api, title: 'Dossier à partager')));
    if (dir == null || !mounted) return;
    await createShare(context, widget.services, dir);
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final list = shares;
    return Scaffold(
      appBar: AppBar(title: const Text('Partages'), actions: [RouteChip(widget.services.router)]),
      body: error != null
          ? Center(child: TextButton(onPressed: load, child: Text('$error\nRéessayer')))
          : list == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final share = list[i] as Map;
                      final link = publicLink(widget.services, '/s/${share['token']}');
                      return ListTile(
                        title: Text('${share['path']}'),
                        subtitle: Text('${share['perms']} · ${_expiry((share['expires'] as num).toInt())}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (link != null)
                            IconButton(icon: const Icon(Icons.share), onPressed: () => native.Platform.shareText(link)),
                          IconButton(icon: const Icon(Icons.link_off), onPressed: () => _revoke(share)),
                        ]),
                      );
                    },
                  ),
                ),
      floatingActionButton: FloatingActionButton(onPressed: _new, child: const Icon(Icons.add)),
    );
  }
}
