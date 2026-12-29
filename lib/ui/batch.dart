import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';

/// Exécute les étapes une par une avec annulation. Renvoie false si annulé ;
/// une erreur arrête la série (aucune nouvelle tentative).
Future<bool> runBatch(
  BuildContext context,
  NasApi api,
  String title,
  List<(String, Future<void> Function(String op))> steps,
) async {
  if (steps.isEmpty) return true;
  final status = ValueNotifier('');
  var cancelled = false;
  var op = '';
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          ValueListenableBuilder(valueListenable: status, builder: (_, v, __) => Text(v)),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              api.cancel(op).catchError((_) {});
            },
            child: const Text('Annuler'),
          ),
        ],
      ),
    ),
  ));
  try {
    for (var i = 0; i < steps.length && !cancelled; i++) {
      op = 'mobile-${DateTime.now().microsecondsSinceEpoch}';
      status.value = '${i + 1}/${steps.length} : ${steps[i].$1}';
      await steps[i].$2(op);
    }
  } finally {
    navigator.pop();
  }
  return !cancelled;
}
