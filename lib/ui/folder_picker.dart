import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/paths.dart';
import 'theme.dart';

/// Renvoie le chemin du dossier choisi, ou null.
class FolderPicker extends StatefulWidget {
  const FolderPicker(this.api, {super.key, required this.title, this.start = ''});
  final NasApi api;
  final String title, start;

  @override
  State<FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<FolderPicker> {
  late String path = widget.start;
  late Future<List<Entry>> entries = fetch(path);
  bool rootIsDisks = true;

  Future<List<Entry>> fetch(String at) async {
    final list = await widget.api.list(at);
    if (at.isEmpty && mounted) {
      setState(() => rootIsDisks = list.any((e) => e.mount));
    }
    return list;
  }

  void go(String to) => setState(() {
        path = to;
        entries = fetch(to);
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(24),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Text(path.isEmpty ? 'Disques' : path),
          ),
        ),
      ),
      body: FutureBuilder(
        future: entries,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: TextButton(
                  onPressed: () => go(path), child: Text('${snap.error}\nRéessayer')),
            );
          }
          final list = snap.data!;
          return ListView(children: [
            if (path.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.arrow_upward),
                title: const Text('Dossier parent'),
                onTap: () => go(parentOf(path)),
              ),
            for (final e in list.where((e) => e.dir && e.name != '.corbeille'))
              ListTile(
                leading: fileIcon(e.name, dir: true, mount: e.mount),
                title: Text(e.name),
                onTap: () => go(joinPath(path, e.name)),
              ),
          ]);
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            // La liste des disques n'est pas une destination.
            onPressed: path.isEmpty && rootIsDisks ? null : () => Navigator.pop(context, path),
            child: const Text('Choisir ce dossier'),
          ),
        ),
      ),
    );
  }
}
