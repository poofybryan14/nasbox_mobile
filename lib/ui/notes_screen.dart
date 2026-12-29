import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/note_format.dart';
import '../main.dart';
import 'dialogs.dart';
import 'download.dart';
import 'notes_folder_screen.dart';
import 'route_chip.dart';
import 'shares_screen.dart';
import 'theme.dart';

typedef Note = Map<String, dynamic>;

bool _pinned(Note n) => n['pinned'] == 1 || n['pinned'] == true;

/// PUT remplace tous les champs : les valeurs non éditées repartent à l'identique.
Map<String, Object?> _payload(Note n) => {
      'title': n['title'] ?? '',
      'body': n['body'] ?? '',
      'color': n['color'] ?? '',
      'tags': n['tags'] ?? '',
      'pinned': _pinned(n),
    };

Future<List<Note>> _fetch(NasApi api) async =>
    (await api.getJson('/notes') as List? ?? []).cast<Note>();

void _warn(BuildContext context, String body) {
  if (body.isEmpty) return;
  final warning = (jsonDecode(body) as Map)['warning'];
  if (warning is String && warning.isNotEmpty) toast(context, warning);
}

/// Couleur `#rrggbb` choisie dans le web.
Color _color(Object? value) {
  final hex = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch('$value')?[1];
  return hex == null ? NasColors.border : Color(0xFF000000 | int.parse(hex, radix: 16));
}

String _fileName(Note n) {
  final title = '${n['title'] ?? ''}'.replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_').trim();
  return title.isEmpty ? 'note' : title;
}

class NotesScreen extends StatefulWidget {
  const NotesScreen(this.services, {super.key});
  final Services services;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  NasApi get api => widget.services.api;
  List<Note>? notes;
  String? error;
  String filter = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final list = await _fetch(api);
      // Épinglées d'abord, sinon l'ordre du serveur.
      final sorted = [...list.where(_pinned), ...list.where((n) => !_pinned(n))];
      if (mounted) {
        setState(() {
          notes = sorted;
          error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) await load();
  }

  Future<void> _togglePin(Note note) => _guard(() async {
        // Repart de la version la plus récente pour ne rien écraser.
        final fresh = (await _fetch(api)).where((n) => n['id'] == note['id']).firstOrNull;
        if (fresh == null) return;
        final res = await api.sendJson('PUT', '/notes/${fresh['id']}',
            {..._payload(fresh), 'pinned': !_pinned(fresh)});
        if (mounted) _warn(context, res.body);
      });

  Future<void> _edit([Note? note]) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => NoteEditor(api,
                note ?? {'title': '', 'body': '', 'color': '#27344f', 'tags': '', 'pinned': 0})));
    if (mounted) await load();
  }

  Future<void> _menu(String action, Note n) async {
    final id = n['id'];
    switch (action) {
      case 'pin':
        await _togglePin(n);
      case 'duplicate':
        await _guard(() async {
          final res = await api.send('POST', '/notes/$id/duplicate');
          if (mounted) _warn(context, res.body);
        });
      case 'txt':
        await saveToDevice(context, api, '${_fileName(n)}.txt', endpoint: '/notes/$id/txt');
      case 'share':
        await _guard(() async {
          final res = await api.send('POST', '/notes/$id/file');
          final path = (jsonDecode(res.body) as Map)['path'] as String? ?? '';
          if (!mounted) return;
          if (path.isEmpty) {
            toast(context, 'Pas de fichier miroir pour cette note.');
          } else {
            await createShare(context, widget.services, path);
          }
        });
      case 'delete':
        if (await confirm(context, 'Supprimer la note ?', '${n['title']}', 'Supprimer')) {
          await _guard(() => api.send('DELETE', '/notes/$id'));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = filter.toLowerCase();
    final visible = notes
        ?.where((n) =>
            q.isEmpty ||
            '${n['title']} ${htmlToText('${n['body']}')} ${n['tags']}'.toLowerCase().contains(q))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Notes'), actions: [
        RouteChip(widget.services.router),
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'zip') {
              await saveToDevice(context, api, 'notes.zip', endpoint: '/notes/export');
            } else {
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => NotesFolderScreen(widget.services)));
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'zip', child: Text('Exporter tout (ZIP)')),
            PopupMenuItem(value: 'folder', child: Text('Dossier miroir')),
          ],
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Filtrer', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => filter = v),
          ),
        ),
        Expanded(
          child: error != null
              ? Center(child: TextButton(onPressed: load, child: Text('$error\nRéessayer')))
              : visible == null
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: load,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final n = visible[i];
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            shape: nasShape(12, _color(n['color'])),
                            child: ListTile(
                              leading: _pinned(n) ? const Icon(Icons.push_pin) : null,
                              title: Text('${n['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(htmlToText('${n['body']}'),
                                  maxLines: 3, overflow: TextOverflow.ellipsis),
                              onTap: () => _edit(n),
                              trailing: PopupMenuButton<String>(
                                onSelected: (v) => _menu(v, n),
                                itemBuilder: (_) => [
                                  PopupMenuItem(value: 'pin', child: Text(_pinned(n) ? 'Désépingler' : 'Épingler')),
                                  const PopupMenuItem(value: 'duplicate', child: Text('Dupliquer')),
                                  const PopupMenuItem(value: 'txt', child: Text('Exporter en TXT')),
                                  const PopupMenuItem(value: 'share', child: Text('Partager par lien')),
                                  const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
      floatingActionButton:
          FloatingActionButton(onPressed: _edit, child: const Icon(Icons.add)),
    );
  }
}

class NoteEditor extends StatefulWidget {
  const NoteEditor(this.api, this.note, {super.key});
  final NasApi api;
  final Note note;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late Note base = widget.note;
  late final initialTitle = '${base['title'] ?? ''}';
  late final initialText = htmlToText('${base['body'] ?? ''}');
  late final initialTags = '${base['tags'] ?? ''}';
  late final title = TextEditingController(text: initialTitle);
  late final text = TextEditingController(text: initialText);
  late final tags = TextEditingController(text: initialTags);
  late bool pinned = _pinned(base);

  /// Une note mise en forme reste en lecture seule tant qu'on ne l'accepte pas.
  late bool locked = !isPlain('${base['body'] ?? ''}');
  bool busy = false;

  bool get dirty =>
      title.text != initialTitle ||
      text.text != initialText ||
      tags.text != initialTags ||
      pinned != _pinned(base);

  @override
  void dispose() {
    title.dispose();
    text.dispose();
    tags.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (busy) return;
    setState(() => busy = true);
    final next = <String, Object?>{
      ..._payload(base),
      'title': title.text,
      // Corps inchangé : renvoyé tel quel, mise en forme comprise.
      if (text.text != initialText) 'body': textToHtml(text.text),
      'tags': tags.text,
      'pinned': pinned,
    };
    try {
      var id = base['id'];
      if (id != null) {
        // Le serveur ne détecte pas les modifications concurrentes.
        final fresh = (await _fetch(widget.api)).where((n) => n['id'] == id).firstOrNull;
        if (!mounted) return;
        if (fresh == null) {
          id = null;
        } else if (fresh['body'] != base['body'] || fresh['title'] != base['title']) {
          if (!await confirm(context, 'Note modifiée ailleurs',
              'Elle a changé depuis son ouverture. Écraser cette version ?', 'Écraser')) {
            setState(() => busy = false);
            return;
          }
        }
      }
      final res = id == null
          ? await widget.api.sendJson('POST', '/notes', next)
          : await widget.api.sendJson('PUT', '/notes/$id', next);
      if (!mounted) return;
      _warn(context, res.body);
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      toast(context, e.isNetwork ? '${e.message} Vérifie la liste avant de réenregistrer.' : e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!dirty || await confirm(context, 'Abandonner les modifications ?', '', 'Abandonner')) {
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(actions: [
          IconButton(
            icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => setState(() => pinned = !pinned),
          ),
          IconButton(icon: const Icon(Icons.check), onPressed: busy ? null : _save),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Titre')),
          TextField(controller: tags, decoration: const InputDecoration(labelText: 'Étiquettes')),
          const SizedBox(height: 12),
          if (locked) ...[
            OutlinedButton(
              onPressed: () async {
                if (await confirm(context, 'Modifier en texte simple ?',
                    'Gras, soulignement, listes et tailles seront perdus à l\'enregistrement.', 'Continuer')) {
                  setState(() => locked = false);
                }
              },
              child: const Text('Note mise en forme : modifier le texte'),
            ),
            const SizedBox(height: 12),
            SelectableText.rich(TextSpan(children: [
              for (final r in parseRuns('${base['body']}'))
                TextSpan(
                  text: r.text,
                  style: TextStyle(
                    fontWeight: r.bold || r.size == 't' ? FontWeight.bold : null,
                    decoration: r.underline ? TextDecoration.underline : null,
                    fontSize: switch (r.size) { 's' => 12, 'l' => 18, 't' => 24, _ => 14 },
                  ),
                ),
            ])),
          ] else
            TextField(
              controller: text,
              maxLines: null,
              minLines: 12,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
        ]),
      ),
    );
  }
}
