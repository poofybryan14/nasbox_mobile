import 'package:flutter/material.dart';

import '../core/router.dart';
import '../core/settings.dart';
import 'theme.dart';

/// Route active (LAN/WAN), mode forcé signalé par un cadenas, et menu.
class RouteChip extends StatelessWidget {
  const RouteChip(this.router, {super.key});
  final ConnectionRouter router;

  static const _modes = ['Automatique', 'Forcer le LAN', 'Forcer le WAN'];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: router,
        builder: (context, _) {
          final r = router.current;
          final forced = router.settings.mode != RouteMode.auto;
          final (label, color) = router.probing
              ? ('…', NasColors.muted)
              : r == null
                  ? ('Hors ligne', NasColors.danger)
                  : r.isLan
                      ? ('LAN', NasColors.lan)
                      : ('WAN', NasColors.accent);
          return PopupMenuButton<int>(
            tooltip: 'Route réseau',
            onSelected: (i) async {
              if (i >= 0) {
                router.settings.mode = RouteMode.values[i];
                await router.settings.save();
              }
              await router.refresh();
            },
            itemBuilder: (_) => [
              if (r != null)
                PopupMenuItem(
                  enabled: false,
                  child: Text(r.isLan
                      ? '${r.base.host} · ${router.lanVerified ? 'NAS vérifié' : 'NAS non vérifié'}'
                      : r.base.host),
                ),
              for (final m in RouteMode.values)
                CheckedPopupMenuItem(
                  value: m.index,
                  checked: router.settings.mode == m,
                  child: Text(_modes[m.index]),
                ),
              const PopupMenuItem(value: -1, child: Text('Retester')),
            ],
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Chip(
                avatar: Icon(forced ? Icons.lock : Icons.circle, size: 12, color: color),
                label: Text(label),
              ),
            ),
          );
        },
      );
}
