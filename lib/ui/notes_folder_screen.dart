import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/paths.dart';
import '../main.dart';
import 'admin_login.dart';
import 'batch.dart';
import 'dialogs.dart';
import 'folder_picker.dart';

class NotesFolderScreen extends StatefulWidget {
  const NotesFolderScreen(this.services, {super.key});
  final Services services;

  @override
  State<NotesFolderScreen> createState() => _NotesFolderScreenState();
}

class _NotesFolderScreenState extends State<NotesFolderScreen> {
  Services get s => widget.services;
  String? current;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final path = (await s.api.getJson('/notes/folder') as Map)['path'] as String? ?? '';
      if (mounted) setState(() => current = path);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _choose() async {
    final path = await Navigator.push<String>(context,
        MaterialPageRoute(builder: (_) => FolderPicker(s.api, title: 'Nouveau dossier des notes')));
    if (path == null || !mounted) return;
    // Comme le web : « . » = racine (sans disques), '' = miroir désactivé.
    await _change(path.isEmpty ? '.' : path);
  }

  Future<void> _change(String path) async {
    final old = current!;
    if (path == old) return toast(context, 'C\'est déjà le dossier actuel.');
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Que faire des fichiers actuels ?'), children: [
        // Sans ancien miroir, rien à déplacer ; miroir désactivé, pas de destination.
        if (old.isNotEmpty && path.isNotEmpty)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'move'), child: const Text('Déplacer vers le nouveau dossier')),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'keep'), child: const Text('Les laisser en place')),
        SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'delete'), child: const Text('Supprimer les notes et leurs fichiers')),
      ]),
    );
    if (mode == null || !mounted) return;
    if (mode == 'delete' &&
        !await confirm(context, 'Supprimer toutes les notes ?',
            'Les notes sont supprimées, leurs miroirs vont à la corbeille et une copie .txt reste dans /config/corbeille.', 'Supprimer les notes')) {
      return;
    }
    // Session obtenue avant de toucher au moindre fichier.
    if (!mounted || !await ensureAdmin(context, s) || !mounted) return;
    setState(() => busy = true);
    var moved = 0;
    try {
      if (mode == 'move' && !await _move(path, () => moved++)) {
        if (mounted) toast(context, 'Interrompu : $moved fichier(s) déjà déplacé(s), dossier inchangé.');
      } else {
        if (!mounted || !await ensureAdmin(context, s)) return;
        final res = await s.admin.request('PUT', '/notes/folder',
            json: {'path': path, 'mode': mode},
            confirm: mode == 'delete' ? 'delete' : null,
            timeout: const Duration(minutes: 5));
        final warning =
            res.body.isEmpty ? null : (jsonDecode(res.body) as Map)['warning'] as String?;
        if (mounted) {
          toast(context,
              warning == null || warning.isEmpty ? 'Dossier des notes mis à jour.' : warning);
        }
      }
    } on ApiException catch (e) {
      if (mounted) {
        toast(context, moved > 0 ? '${e.message} $moved fichier(s) déjà déplacé(s).' : e.message);
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await _load();
      }
    }
  }

  /// Déplace les miroirs un par un. Le PUT n'a lieu que si tout a réussi.
  Future<bool> _move(String target, VoidCallback onMoved) async {
    final dest = target == '.' ? '' : target;
    final files = (await s.admin.getJson('/notes/files') as List? ?? []).cast<String>();
    final existing = {for (final e in await s.api.list(dest)) e.name};
    final conflicts = [for (final f in files) if (existing.contains(baseName(f))) baseName(f)];
    if (conflicts.isNotEmpty) {
      throw ApiException(409,
          'Déjà présents dans la destination : ${conflicts.take(3).join(', ')}. Rien n\'a été déplacé.');
    }
    if (!mounted) return false;
    return runBatch(context, s.api, 'Déplacement des notes', [
      for (final f in files)
        (
          baseName(f),
          (op) async {
            await s.api.transfer(f, joinPath(dest, baseName(f)), copy: false, op: op);
            onMoved();
          },
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final path = current;
    return Scaffold(
      appBar: AppBar(title: const Text('Dossier miroir des notes')),
      body: path == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(path.isEmpty ? 'Miroir désactivé' : path == '.' ? 'Racine' : path),
              const SizedBox(height: 16),
              FilledButton(onPressed: busy ? null : _choose, child: const Text('Changer de dossier')),
              if (path.isNotEmpty)
                OutlinedButton(onPressed: busy ? null : () => _change(''), child: const Text('Désactiver le miroir')),
            ]),
    );
  }
}
