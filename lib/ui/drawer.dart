import 'package:flutter/material.dart';

import '../main.dart';
import 'admin_screen.dart';
import 'notes_screen.dart';
import 'photos_screen.dart';
import 'settings_screen.dart';
import 'shares_screen.dart';

/// Chaque section est créée à l'ouverture et libérée à la fermeture.
class NasDrawer extends StatelessWidget {
  const NasDrawer(this.services, {super.key, required this.onTransfers});
  final Services services;
  final VoidCallback onTransfers;

  @override
  Widget build(BuildContext context) {
    final navigator = Navigator.of(context);
    Widget item(IconData icon, String label, Widget Function() screen) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () {
            Scaffold.of(context).closeDrawer();
            navigator.push(MaterialPageRoute(builder: (_) => screen()));
          },
        );
    return Drawer(
      child: SafeArea(
        child: ListView(children: [
          const ListTile(title: Text('Nasbox', style: TextStyle(fontSize: 22))),
          item(Icons.photo_library, 'Photos', () => PhotosScreen(services)),
          item(Icons.sticky_note_2, 'Notes', () => NotesScreen(services)),
          item(Icons.link, 'Partages', () => SharesScreen(services)),
          ListTile(
            leading: const Icon(Icons.swap_vert),
            title: const Text('Transferts'),
            onTap: () {
              Scaffold.of(context).closeDrawer();
              onTransfers();
            },
          ),
          const Divider(),
          item(Icons.admin_panel_settings, 'Administration', () => AdminScreen(services)),
          item(Icons.settings, 'Réglages', () => SettingsScreen(services)),
        ]),
      ),
    );
  }
}
