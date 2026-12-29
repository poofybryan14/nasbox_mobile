import 'package:flutter/material.dart';

import '../core/paths.dart';
import '../core/transfers.dart';
import 'dialogs.dart';

class TransfersScreen extends StatelessWidget {
  const TransfersScreen(this.queue, {super.key});
  final TransferQueue queue;

  static const _labels = {
    JobState.queued: 'En attente',
    JobState.running: 'Envoi',
    JobState.paused: 'En pause',
    JobState.verifying: 'Vérification sur le NAS',
    JobState.done: 'Terminé',
    JobState.failed: 'Échec',
    JobState.cancelled: 'Annulé',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transferts'), actions: [
        IconButton(icon: const Icon(Icons.clear_all), onPressed: queue.clearFinished),
      ]),
      body: ListenableBuilder(
        listenable: queue,
        builder: (context, _) => queue.jobs.isEmpty
            ? const Center(child: Text('Aucun transfert'))
            : ListView(children: [for (final j in queue.jobs) _tile(context, j)]),
      ),
    );
  }

  Widget _tile(BuildContext context, UploadJob j) {
    return ListTile(
      title: Text(baseName(j.target), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${_labels[j.state]} · ${formatSize(j.sent)} / ${formatSize(j.file.size)}'),
        if (j.error != null) Text(j.error!),
        if (!j.isFinished) LinearProgressIndicator(value: j.progress),
      ]),
      trailing: j.isFinished
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (j.state == JobState.queued || j.state == JobState.running)
                IconButton(icon: const Icon(Icons.pause), onPressed: () => queue.pause(j)),
              if (j.state == JobState.paused || j.state == JobState.failed)
                IconButton(icon: const Icon(Icons.play_arrow), onPressed: () => queue.resume(j)),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () async {
                  if (await confirm(context, 'Annuler l\'envoi ?', baseName(j.target), 'Annuler l\'envoi')) {
                    await queue.cancel(j);
                  }
                },
              ),
            ]),
    );
  }
}
