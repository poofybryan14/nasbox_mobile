import 'package:flutter/material.dart';

import '../core/api.dart';
import '../main.dart';
import 'dialogs.dart';

/// Garantit une session web avant une route admin. Le mot de passe n'est ni
/// conservé ni journalisé.
Future<bool> ensureAdmin(BuildContext context, Services s) async {
  await s.router.settled();
  if (s.admin.loggedIn) return true;
  var user = '';
  try {
    user = (await s.api.getJson('/stats') as Map)['user'] as String? ?? '';
  } on ApiException {
    // Le champ reste à remplir à la main.
  }
  if (!context.mounted) return false;
  final name = TextEditingController(text: user);
  final password = TextEditingController();
  final route = s.router.current;
  final clear = route?.base.scheme == 'http';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Connexion administrateur'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autocorrect: false, decoration: const InputDecoration(labelText: 'Utilisateur')),
        TextField(
          controller: password,
          autofocus: true,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Mot de passe'),
        ),
        if (clear)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('LAN en HTTP : le mot de passe circulera en clair.'),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Se connecter')),
      ],
    ),
  );
  final secret = password.text;
  password.clear();
  if (ok != true) return false;
  // La route a pu changer pendant la saisie (LAN non annoncé à l'utilisateur).
  if (s.router.current?.base != route?.base) {
    if (context.mounted) toast(context, 'La route a changé, recommence.');
    return false;
  }
  try {
    await s.admin.login(name.text, secret);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
    return false;
  }
}
