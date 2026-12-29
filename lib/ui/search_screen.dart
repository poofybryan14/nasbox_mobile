import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/paths.dart';
import '../main.dart';
import 'browser_screen.dart';
import 'theme.dart';
import 'viewer_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen(this.services, {super.key});
  final Services services;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  List<Entry> results = [];
  bool busy = false;
  String? message;

  /// Lancée à la validation seulement : une recherche à la fois côté serveur.
  Future<void> search(String q) async {
    if (q.trim().length < 2 || busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final (list, partial) = await widget.services.api.search(q.trim());
      results = list;
      message = partial ? 'Résultats partiels' : (list.isEmpty ? 'Aucun résultat' : null);
    } on ApiException catch (e) {
      message = e.message;
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Rechercher (2 caractères min.)'),
          onSubmitted: search,
        ),
      ),
      body: Column(children: [
        if (busy) const LinearProgressIndicator(),
        if (message != null) Padding(padding: const EdgeInsets.all(8), child: Text(message!)),
        Expanded(
          child: ListView.builder(
            itemCount: results.length,
            itemBuilder: (context, i) {
              // Ici `name` contient le chemin complet.
              final r = results[i];
              final entry = Entry(baseName(r.name), r.dir, r.size, r.time, false);
              return ListTile(
                leading: fileIcon(entry.name, dir: r.dir),
                title: Text(entry.name),
                subtitle: Text(parentOf(r.name)),
                onTap: () => r.dir
                    ? Navigator.push(context,
                        MaterialPageRoute(builder: (_) => BrowserScreen(widget.services, start: r.name)))
                    : openFile(context, widget.services, r.name, entry),
              );
            },
          ),
        ),
      ]),
    );
  }
}
