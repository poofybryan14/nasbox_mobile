import 'package:flutter/material.dart';

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirm(BuildContext context, String title, String body, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

Future<String?> askName(BuildContext context, String title, [String initial = '']) async {
  final controller = TextEditingController(text: initial);
  final value = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('OK')),
      ],
    ),
  );
  final name = value?.trim();
  if (name == null || name.isEmpty || name == '.' || name == '..' || name.contains('/')) {
    return null;
  }
  return name;
}

/// Une seule fenêtre pour tous les conflits. Renvoie les noms à remplacer
/// (les autres sont ignorés), ou null pour « Tout annuler ».
Future<Set<String>?> resolveConflicts(BuildContext context, List<String> names) {
  if (names.isEmpty) return Future.value({});
  final replace = <String>{};
  return showDialog<Set<String>>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Éléments existants'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('L\'ancien élément part à la corbeille. Un dossier est remplacé sans fusion.'),
              for (final n in names)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(n),
                  subtitle: Text(replace.contains(n) ? 'Remplacer' : 'Ignorer'),
                  value: replace.contains(n),
                  onChanged: (v) => setState(() => v ? replace.add(n) : replace.remove(n)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tout annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, replace), child: const Text('Continuer')),
        ],
      ),
    ),
  );
}
