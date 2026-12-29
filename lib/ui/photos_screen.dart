import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/paths.dart';
import '../main.dart';
import 'browser_screen.dart';
import 'dialogs.dart';
import 'folder_picker.dart';
import 'route_chip.dart';
import 'thumb_view.dart';
import 'viewer_screen.dart';

typedef Photo = ({String path, int size, int taken, String thumb});

/// Hors du fil d'interface : la liste n'est pas paginée.
List<Photo> _parse(Uint8List bytes) => [
      for (final p in (jsonDecode(utf8.decode(bytes)) as List? ?? const []))
        (
          path: p['path'] as String,
          size: (p['size'] as num?)?.toInt() ?? 0,
          taken: (p['taken'] as num?)?.toInt() ?? 0,
          thumb: p['thumb'] as String? ?? '',
        ),
    ];

const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];

class PhotosScreen extends StatefulWidget {
  const PhotosScreen(this.services, {super.key});
  final Services services;

  @override
  State<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends State<PhotosScreen> {
  Services get s => widget.services;
  NasApi get api => s.api;

  List<(String, List<Photo>)>? months;
  String? error;
  String? indexing;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    load();
    _checkIndex();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final res = await api.send('GET', '/photos', timeout: const Duration(seconds: 60));
      final photos = await compute(_parse, res.bodyBytes);
      // Déjà trié par le serveur : un seul passage pour grouper par mois.
      final grouped = <(String, List<Photo>)>[];
      for (final p in photos) {
        final d = DateTime.fromMillisecondsSinceEpoch(p.taken * 1000);
        final label = '${_months[d.month - 1]} ${d.year}';
        if (grouped.isEmpty || grouped.last.$1 != label) grouped.add((label, []));
        grouped.last.$2.add(p);
      }
      if (mounted) {
        setState(() {
          months = grouped;
          error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  /// Interroge l'indexation seulement tant qu'elle tourne et que l'écran est visible.
  Future<void> _checkIndex() async {
    _poll?.cancel();
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) {
      _poll = Timer(const Duration(seconds: 3), _checkIndex);
      return;
    }
    try {
      final j = await api.getJson('/photos/index') as Map;
      if (!mounted) return;
      final running = j['running'] == true;
      final wasRunning = indexing != null;
      setState(() => indexing = running ? 'Indexation : ${j['count']}' : null);
      if (running) {
        _poll = Timer(const Duration(seconds: 3), _checkIndex);
      } else if (wasRunning) {
        s.thumbs.invalidateIndex();
        await load();
      }
    } on ApiException {
      if (mounted) setState(() => indexing = null);
    }
  }

  Future<void> _index() async {
    try {
      await api.send('POST', '/photos/index');
      setState(() => indexing = 'Indexation…');
      _poll = Timer(const Duration(seconds: 1), _checkIndex);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _folders() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => _FoldersScreen(s)));
    s.thumbs.invalidateIndex();
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Photos'), actions: [
        RouteChip(s.router),
        IconButton(tooltip: 'Dossiers surveillés', icon: const Icon(Icons.folder_special), onPressed: _folders),
        IconButton(tooltip: 'Indexer', icon: const Icon(Icons.sync), onPressed: indexing == null ? _index : null),
      ]),
      body: Column(children: [
        if (indexing != null) ...[const LinearProgressIndicator(), Text(indexing!)],
        Expanded(child: _grid()),
      ]),
    );
  }

  Widget _grid() {
    if (error != null) {
      return Center(child: TextButton(onPressed: load, child: Text('$error\nRéessayer')));
    }
    final groups = months;
    if (groups == null) return const Center(child: CircularProgressIndicator());
    if (groups.isEmpty) {
      return const Center(child: Text('Aucune photo. Ajoute un dossier puis indexe.'));
    }
    return RefreshIndicator(
      onRefresh: load,
      child: CustomScrollView(slivers: [
        for (final (label, photos) in groups) ...[
          SliverToBoxAdapter(
            child: Padding(padding: const EdgeInsets.all(12), child: Text(label)),
          ),
          SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130, mainAxisSpacing: 2, crossAxisSpacing: 2),
            itemCount: photos.length,
            itemBuilder: (context, i) => _tile(photos[i]),
          ),
        ],
      ]),
    );
  }

  Widget _tile(Photo p) {
    final video = kindOf(p.path) == FileKind.video;
    return GestureDetector(
      key: ValueKey(p.path),
      onTap: () => openFile(
          context, s, p.path, Entry(baseName(p.path), false, p.size, p.taken, false)),
      child: Stack(fit: StackFit.expand, children: [
        ThumbView(
          s.thumbs,
          s.thumbs.gallery(p.path, p.thumb, p.size, p.taken),
          cacheWidth: 260,
          fallback: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Icon(video ? Icons.movie : Icons.image),
          ),
        ),
        if (video) const Align(alignment: Alignment.bottomRight, child: Icon(Icons.play_circle, size: 20)),
      ]),
    );
  }
}

class _FoldersScreen extends StatefulWidget {
  const _FoldersScreen(this.services);
  final Services services;

  @override
  State<_FoldersScreen> createState() => _FoldersScreenState();
}

class _FoldersScreenState extends State<_FoldersScreen> {
  NasApi get api => widget.services.api;
  List<dynamic>? folders;

  @override
  void initState() {
    super.initState();
    _run(() async {});
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      final list = await api.getJson('/photos/folders') as List? ?? [];
      if (mounted) setState(() => folders = list);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => folders ??= []);
      toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dossiers surveillés')),
      body: folders == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              for (final f in folders!)
                ListTile(
                  leading: const Icon(Icons.folder),
                  title: Text('${f['path']}'),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => BrowserScreen(widget.services, start: f['path'] as String))),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      if (await confirm(context, 'Ne plus suivre ?',
                          '${f['path']}\nLes fichiers originaux ne sont pas touchés.', 'Retirer')) {
                        await _run(() => api.send('DELETE', '/photos/folders/${f['id']}'));
                      }
                    },
                  ),
                ),
            ]),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final path = await Navigator.push<String>(context,
              MaterialPageRoute(builder: (_) => FolderPicker(api, title: 'Dossier à suivre')));
          if (path != null) {
            await _run(() => api.sendJson('POST', '/photos/folders', {'path': path}));
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
