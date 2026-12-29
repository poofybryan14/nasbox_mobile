import 'package:flutter/material.dart';

import 'core/admin.dart';
import 'core/api.dart';
import 'core/router.dart';
import 'core/settings.dart';
import 'core/thumbs.dart';
import 'core/transfers.dart';
import 'ui/browser_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Borne la mémoire des images décodées.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
  final router = ConnectionRouter(await Settings.load());
  final api = NasApi(router);
  final services =
      Services(router, api, AdminSession(api), TransferQueue(api), ThumbStore(api));
  router.start();
  runApp(NasboxApp(services));
}

class Services {
  Services(this.router, this.api, this.admin, this.transfers, this.thumbs);
  final ConnectionRouter router;
  final NasApi api;
  final AdminSession admin;
  final TransferQueue transfers;
  final ThumbStore thumbs;
}

class NasboxApp extends StatelessWidget {
  const NasboxApp(this.services, {super.key});
  final Services services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nasbox',
      debugShowCheckedModeBanner: false,
      theme: nasTheme(),
      // Android dessine derrière la barre de navigation : on la réserve partout.
      builder: (context, child) => ColoredBox(
        color: NasColors.background,
        child: SafeArea(top: false, child: child!),
      ),
      home: services.router.settings.isConfigured
          ? BrowserScreen(services)
          : SettingsScreen(services, first: true),
    );
  }
}
