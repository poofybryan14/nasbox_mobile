import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/paths.dart';
import '../core/platform.dart' as native;
import '../core/transfers.dart';
import '../main.dart';
import 'batch.dart';
import 'drawer.dart';
import 'route_chip.dart';
import 'shares_screen.dart';
import 'theme.dart';
import 'thumb_view.dart';
import 'dialogs.dart';
import 'folder_picker.dart';
import 'search_screen.dart';
import 'transfers_screen.dart';
import 'viewer_screen.dart';

class BrowserScreen extends StatefulWidget {
  const BrowserScreen(this.services, {super.key, this.start = ''});
  final Services services;
  final String start;

  /// Demande à l'écran racine de revenir à la liste des disques.
  static final home = ValueNotifier(0);

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  Services get s => widget.services;
  NasApi get api => s.api;

  late String path = widget.start;
  List<Entry>? entries;
  String? error;
  final selected = <String>{};
  int _generation = 0;
  bool _handlingShare = false;
  String? _routeKey;
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    s.router.addListener(_onRoute);
    if (widget.start.isEmpty) {
      BrowserScreen.home.addListener(_goHome);
      native.Platform.onShared(_handleShared);
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleShared());
    }
    _onRoute();
  }

  @override
  void dispose() {
    s.router.removeListener(_onRoute);
    BrowserScreen.home.removeListener(_goHome);
    super.dispose();
  }

  void _onRoute() {
    if (!mounted) return;
    setState(() {});
    final key = s.router.current?.base.toString();
    // Pas de rechargement après une erreur sur la même route : éviterait une boucle.
    if (!s.router.probing && (key != _routeKey || (entries == null && error == null))) {
      _routeKey = key;
      load();
    }
  }

  void _goHome() {
    if (path.isNotEmpty) go('');
  }

  Future<void> load() async {
    final generation = ++_generation;
    try {
      final list = await api.list(path);
      if (!mounted || generation != _generation) return;
      setState(() {
        entries = list;
        error = null;
        selected.retainAll(list.map((e) => e.name));
      });
    } on ApiException catch (e) {
      if (mounted && generation == _generation) setState(() => error = e.message);
    }
  }

  void go(String to) {
    setState(() {
      path = to;
      entries = null;
      error = null;
      selected.clear();
    });
    load();
  }

  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) {
        toast(context, e.isNetwork ? '${e.message} Vérifie le dossier avant de relancer.' : e.message);
      }
    }
    if (mounted) await load();
  }

  // --- Envois ---

  Future<void> _handleShared() async {
    if (_handlingShare) return;
    _handlingShare = true;
    try {
      final files = await native.Platform.takeShared();
      if (files.isNotEmpty && mounted) await _upload(files, pickTarget: true);
    } finally {
      _handlingShare = false;
    }
  }

  Future<void> _upload(List<native.LocalFile> files, {bool pickTarget = false}) async {
    var dir = path;
    final needsPick = pickTarget || (path.isEmpty && (entries?.any((e) => e.mount) ?? true));
    if (needsPick) {
      final picked = await Navigator.push<String>(
          context,
          MaterialPageRoute(
              builder: (_) => FolderPicker(api, title: 'Envoyer ${files.length} fichier(s)', start: path)));
      if (picked == null) return;
      dir = picked;
    }
    if (!mounted) return;
    try {
      final existing = {for (final e in await api.list(dir)) e.name};
      if (!mounted) return;
      // Deux fichiers partagés de même nom ne doivent pas s'écraser.
      final names = <String>{};
      final planned = <(native.LocalFile, String)>[];
      for (final f in files) {
        final name = freeName(f.name.replaceAll('/', '_'), names, suffix: 'copie');
        names.add(name);
        planned.add((f, name));
      }
      final conflicts = names.where(existing.contains).toList();
      final replace = await resolveConflicts(context, conflicts);
      if (replace == null) return;
      s.transfers.add([
        for (final (f, name) in planned)
          if (!existing.contains(name) || replace.contains(name))
            UploadJob(f, joinPath(dir, name), overwrite: replace.contains(name)),
      ]);
      if (mounted) _openTransfers();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _openTransfers() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TransfersScreen(s.transfers)));
    if (mounted) await load();
  }

  // --- Actions sur la sélection ---

  List<Entry> get _selection =>
      entries?.where((e) => selected.contains(e.name) && !e.mount).toList() ?? [];

  Future<void> _delete() async {
    final items = _selection;
    final purge = isTrash(path) || items.any((e) => e.name == '.corbeille');
    final ok = await confirm(
      context,
      purge ? 'Supprimer définitivement ?' : 'Mettre à la corbeille ?',
      '${items.length} élément(s). ${purge ? 'Action irréversible.' : 'Les partages concernés seront révoqués.'}',
      purge ? 'Supprimer définitivement' : 'Mettre à la corbeille',
    );
    if (!ok) return;
    final from = path;
    await guard(() async {
      for (final e in items) {
        await api.delete(joinPath(from, e.name), confirm: purge ? 'purge' : 'delete');
      }
    });
  }

  Future<void> _rename() async {
    final old = _selection.single.name;
    final name = await askName(context, 'Renommer', old);
    if (name == null || name == old) return;
    await guard(() => api.transfer(joinPath(path, old), joinPath(path, name), copy: false, op: _op()));
  }

  String _op() => 'mobile-${DateTime.now().microsecondsSinceEpoch}';

  Future<void> _moveOrCopy({required bool copy}) async {
    final items = _selection;
    final from = path;
    final dest = await Navigator.push<String>(
        context,
        MaterialPageRoute(
            builder: (_) => FolderPicker(api, title: copy ? 'Copier vers' : 'Déplacer vers', start: from)));
    if (dest == null || !mounted) return;
    if (!copy && dest == from) return;
    if (items.any((e) => e.dir && isInside(dest, joinPath(from, e.name)))) {
      toast(context, 'Un dossier ne peut pas aller dans lui-même.');
      return;
    }
    await guard(() async {
      final existing = {for (final e in await api.list(dest)) e.name};
      if (!mounted) return;
      final same = dest == from;
      final replace = await resolveConflicts(context,
          same ? [] : [for (final e in items) if (existing.contains(e.name)) e.name]);
      if (replace == null || !mounted) return;
      final plan = <(String, String, bool)>[];
      for (final e in items) {
        var name = e.name;
        if (same) {
          name = freeName(name, existing);
          existing.add(name);
        } else if (existing.contains(name) && !replace.contains(name)) {
          continue;
        }
        plan.add((joinPath(from, e.name), joinPath(dest, name), replace.contains(name)));
      }
      if (!mounted) return;
      await runBatch(context, api, copy ? 'Copie en cours' : 'Déplacement en cours', [
        for (final (src, dst, overwrite) in plan)
          (
            baseName(src),
            (op) => api.transfer(src, dst, copy: copy, op: op, overwrite: overwrite),
          ),
      ]);
    });
  }

  Future<void> _restore() async {
    final item = _selection.single;
    final source = joinPath(path, item.name);
    await guard(() async {
      var to = await api.restoreOrigin(source);
      if (to.isEmpty) {
        if (!mounted) return;
        // La restauration reste sur le même disque.
        final disk = source.split('/').first;
        final dir = await Navigator.push<String>(context,
            MaterialPageRoute(builder: (_) => FolderPicker(api, title: 'Restaurer vers', start: disk)));
        if (dir == null) return;
        to = joinPath(dir, item.name);
      }
      try {
        await api.restore(source, to);
      } on ApiException catch (e) {
        if (e.status != 409 || !mounted) rethrow;
        if (await confirm(context, 'Remplacer ?', '$to existe déjà.', 'Remplacer')) {
          await api.restore(source, to, overwrite: true);
        }
      }
    });
  }

  Future<void> _newFolder() async {
    final name = await askName(context, 'Nouveau dossier');
    if (name != null) await guard(() => api.mkdir(joinPath(path, name)));
  }

  // --- Interface ---

  @override
  Widget build(BuildContext context) {
    final selecting = selected.isNotEmpty;
    final atMounts = path.isEmpty && (entries?.any((e) => e.mount) ?? true);
    final disk = path.split('/').first;
    return PopScope(
      canPop: !selecting && path == widget.start,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_scaffold.currentState?.isDrawerOpen ?? false) {
          _scaffold.currentState!.closeDrawer();
          return;
        }
        selecting ? setState(selected.clear) : go(parentOf(path));
      },
      child: Scaffold(
        key: _scaffold,
        drawer: widget.start.isEmpty && path.isEmpty && !selecting ? NasDrawer(s, onTransfers: _openTransfers) : null,
        appBar: selecting
            ? AppBar(
                leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(selected.clear)),
                title: Text('${selected.length}'),
                actions: [
                  if (selected.length == 1 && isTrash(path))
                    IconButton(tooltip: 'Restaurer', icon: const Icon(Icons.restore), onPressed: _restore),
                  if (selected.length == 1 && !isTrash(path))
                    IconButton(
                      tooltip: 'Partager par lien',
                      icon: const Icon(Icons.link),
                      onPressed: () => createShare(context, s, joinPath(path, selected.single)),
                    ),
                  if (selected.length == 1 && !isTrash(path))
                    IconButton(tooltip: 'Renommer', icon: const Icon(Icons.edit), onPressed: _rename),
                  if (!isTrash(path)) ...[
                    IconButton(tooltip: 'Déplacer', icon: const Icon(Icons.drive_file_move), onPressed: () => _moveOrCopy(copy: false)),
                    IconButton(tooltip: 'Copier', icon: const Icon(Icons.copy), onPressed: () => _moveOrCopy(copy: true)),
                  ],
                  IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete), onPressed: _delete),
                ],
              )
            : AppBar(
                // À la racine, null laisse apparaître le menu latéral.
                leading: path.isEmpty && widget.start.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Accueil',
                        icon: const Icon(Icons.home),
                        onPressed: () {
                          Navigator.of(context).popUntil((r) => r.isFirst);
                          BrowserScreen.home.value++;
                        },
                      ),
                title: Text(path.isEmpty ? 'Nasbox' : baseName(path)),
                actions: [
                  RouteChip(s.router),
                  IconButton(
                    icon: const Icon(Icons.search),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SearchScreen(s))),
                  ),
                  PopupMenuButton<void>(
                    itemBuilder: (_) => [
                      PopupMenuItem(onTap: _openTransfers, child: const Text('Transferts')),
                      if (!atMounts && !isTrash(path))
                        PopupMenuItem(
                            onTap: () => go(path.isEmpty ? '.corbeille' : '$disk/.corbeille'),
                            child: const Text('Corbeille du disque')),
                    ],
                  ),
                ],
              ),
        body: _body(),
        floatingActionButton: atMounts || isTrash(path) || selecting
            ? null
            : Column(mainAxisSize: MainAxisSize.min, children: [
                FloatingActionButton.small(
                    heroTag: 'mkdir', onPressed: _newFolder, child: const Icon(Icons.create_new_folder)),
                const SizedBox(height: 12),
                FloatingActionButton(
                  heroTag: 'send',
                  onPressed: () async {
                    final files = await native.Platform.pickFiles();
                    if (files.isNotEmpty && mounted) await _upload(files);
                  },
                  child: const Icon(Icons.upload),
                ),
              ]),
      ),
    );
  }

  Widget _body() {
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(error!, textAlign: TextAlign.center),
            TextButton(
                onPressed: () async {
                  await s.router.refresh();
                  await load();
                },
                child: const Text('Réessayer')),
          ]),
        ),
      );
    }
    final list = entries;
    if (list == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 140),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final e = list[i];
          final full = joinPath(path, e.name);
          void toggle() {
            // Ni les disques ni la corbeille elle-même ne sont sélectionnables.
            if (e.mount || e.name == '.corbeille') return;
            setState(() => selected.contains(e.name) ? selected.remove(e.name) : selected.add(e.name));
          }

          // Carte bordée, comme la vue liste du web.
          return Padding(
            key: ValueKey(full),
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: ListTile(
            tileColor: NasColors.card,
            shape: nasShape(12, selected.contains(e.name) ? NasColors.accent : NasColors.border),
            selected: selected.contains(e.name),
            leading: EntryIcon(s, full, e),
            title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: e.dir ? null : Text(formatSize(e.size)),
            onLongPress: toggle,
            onTap: () {
              if (selected.isNotEmpty) return toggle();
              if (e.dir) return go(full);
              openFile(context, s, full, e);
            },
            ),
          );
        },
      ),
    );
  }
}

class EntryIcon extends StatelessWidget {
  const EntryIcon(this.services, this.path, this.entry, {super.key});
  final Services services;
  final String path;
  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final kind = kindOf(entry.name, dir: entry.dir);
    final icon = fileIcon(entry.name, dir: entry.dir, mount: entry.mount);
    return SizedBox.square(
      dimension: 48,
      child: kind == FileKind.image || kind == FileKind.video
          ? ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: ThumbView(services.thumbs, services.thumbs.file(path, entry), fallback: icon),
            )
          : icon,
    );
  }
}
