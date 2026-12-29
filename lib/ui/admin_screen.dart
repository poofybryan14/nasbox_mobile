import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/paths.dart';
import '../core/platform.dart' as native;
import '../main.dart';
import 'admin_login.dart';
import 'dialogs.dart';
import 'route_chip.dart';
import 'theme.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen(this.services, {super.key});
  final Services services;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  Services get s => widget.services;
  List<dynamic> tokens = [];
  List<String> disks = [];
  Map<dynamic, dynamic>? thumbs;
  bool ready = false, busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run(() async {}));
  }

  /// Connexion si besoin, action unique (jamais répétée), puis rechargement.
  Future<void> _run(Future<void> Function() action) async {
    if (busy || !await ensureAdmin(context, s) || !mounted) return;
    setState(() => busy = true);
    try {
      await action();
      final t = await s.admin.getJson('/tokens') as List? ?? [];
      final c = await s.admin.getJson('/thumbs') as Map;
      final stats = await s.api.getJson('/stats') as Map;
      if (mounted) {
        setState(() {
          tokens = t;
          thumbs = c;
          disks = [for (final m in stats['mounts'] as List? ?? []) m['name'] as String];
          ready = true;
        });
      }
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _newToken() async {
    final name = await askName(context, 'Nom du jeton');
    if (name == null) return;
    await _run(() async {
      final res = await s.admin.request('POST', '/tokens', json: {'name': name});
      final token = (jsonDecode(res.body) as Map)['token'] as String;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('Jeton affiché une seule fois'),
          content: SelectableText(token),
          actions: [
            TextButton(
                onPressed: () => native.Platform.copy(token, sensitive: true), child: const Text('Copier')),
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Terminé')),
          ],
        ),
      );
    });
  }

  Future<void> _password() async {
    final current = TextEditingController(), next = TextEditingController(), again = TextEditingController();
    TextField field(TextEditingController c, String label) => TextField(
          controller: c,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(labelText: label),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Changer le mot de passe'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field(current, 'Actuel'),
            field(next, 'Nouveau (12 caractères min.)'),
            field(again, 'Confirmation'),
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Les autres sessions web seront fermées. Les jetons API restent valides.'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Changer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (next.text.length < 12 || next.text != again.text) {
      return toast(context, 'Mot de passe trop court ou confirmation différente.');
    }
    await _run(() async {
      await s.admin.request('POST', '/password', json: {'current': current.text, 'new': next.text});
      if (mounted) toast(context, 'Mot de passe changé.');
    });
  }

  Future<void> _editThumbs() async {
    var quality = '${thumbs!['quality'] ?? ''}';
    if (quality.isEmpty) quality = 'normal';
    final days = TextEditingController(text: '${thumbs!['days'] ?? 0}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Cache des miniatures'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<String>(
              value: quality,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 'eco', child: Text('Économique (240 px)')),
                DropdownMenuItem(value: 'normal', child: Text('Normale (360 px)')),
                DropdownMenuItem(value: 'high', child: Text('Haute (640 px)')),
              ],
              onChanged: (v) => set(() => quality = v!),
            ),
            TextField(
                controller: days,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jours avant purge (dossiers non consultés)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    final n = int.tryParse(days.text);
    if (ok != true || n == null || n < 0 || !mounted) return;
    if (n > 0 &&
        !await confirm(context, 'Purge immédiate',
            'Les miniatures « Fichiers » des dossiers non consultés depuis $n jour(s) seront supprimées maintenant.', 'Enregistrer')) {
      return;
    }
    await _run(() => s.admin.request('PUT', '/thumbs', json: {'quality': quality, 'days': n}));
  }

  Future<void> _purge(String title, String body, Future<void> Function() action) async {
    if (await confirm(context, title, body, 'Supprimer définitivement')) await _run(action);
  }

  @override
  Widget build(BuildContext context) {
    final cache = thumbs;
    return Scaffold(
      appBar: AppBar(title: const Text('Administration'), actions: [
        RouteChip(s.router),
        IconButton(
          tooltip: 'Se déconnecter',
          icon: const Icon(Icons.logout),
          onPressed: () async {
            final navigator = Navigator.of(context);
            try {
              await s.admin.logout();
            } on ApiException {
              // La session locale est oubliée dans tous les cas.
            }
            navigator.pop();
          },
        ),
      ]),
      body: !ready
          ? Center(
              child: busy
                  ? const CircularProgressIndicator()
                  : FilledButton(onPressed: () => _run(() async {}), child: const Text('Se connecter')))
          : ListView(children: [
              if (busy) const LinearProgressIndicator(),
              const ListTile(title: Text('Jetons API')),
              for (final t in tokens)
                ListTile(
                  leading: const Icon(Icons.key),
                  title: Text('${t['name']}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      if (await confirm(context, 'Révoquer « ${t['name']} » ?',
                          'Si c\'est le jeton de ce téléphone, l\'application perdra l\'accès.', 'Révoquer')) {
                        await _run(() => s.admin.request('DELETE', '/tokens/${t['id']}'));
                      }
                    },
                  ),
                ),
              ListTile(leading: const Icon(Icons.add), title: const Text('Créer un jeton'), onTap: _newToken),
              const Divider(),
              ListTile(leading: const Icon(Icons.password), title: const Text('Changer le mot de passe'), onTap: _password),
              const Divider(),
              if (cache != null)
                ListTile(
                  leading: const Icon(Icons.photo_size_select_small),
                  title: const Text('Cache des miniatures'),
                  subtitle: Text('${cache['count']} fichiers · ${formatSize((cache['bytes'] as num).toInt())}'),
                  onTap: _editThumbs,
                ),
              ListTile(
                leading: const Icon(Icons.cleaning_services),
                title: const Text('Vider le cache des miniatures'),
                onTap: () => _purge('Vider le cache ?', 'Toutes les miniatures, Photos comprises.',
                    () => s.admin.request('DELETE', '/thumbs', confirm: 'purge')),
              ),
              const Divider(),
              for (final d in disks)
                ListTile(
                  leading: const Icon(Icons.delete_forever, color: NasColors.danger),
                  title: Text('Vider la corbeille${d.isEmpty ? '' : ' de $d'}'),
                  onTap: () => _purge(
                      'Vider la corbeille ?',
                      '${d.isEmpty ? 'Corbeille' : d} : action irréversible.',
                      () => s.admin.request('POST', '/trash/empty',
                          params: {'mount': d}, confirm: 'purge', timeout: const Duration(minutes: 10))),
                ),
              ListTile(
                leading: const Icon(Icons.build),
                title: const Text('Nettoyer les envois abandonnés'),
                subtitle: const Text('Fichiers .part de plus de 24 h'),
                onTap: () => _purge('Lancer la maintenance ?', 'Les fichiers partiels anciens seront supprimés.', () async {
                  final res = await s.admin.request('POST', '/maintenance/clean',
                      confirm: 'purge', timeout: const Duration(minutes: 10));
                  if (mounted) toast(this.context, '${(jsonDecode(res.body) as Map)['removed']} fichier(s) supprimé(s).');
                }),
              ),
            ]),
    );
  }
}
