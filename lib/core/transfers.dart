import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'paths.dart';
import 'platform.dart' as native;

enum JobState { queued, running, paused, verifying, done, failed, cancelled }

class UploadJob {
  UploadJob(this.file, this.target, {required this.overwrite});

  final native.LocalFile file;

  /// Chemin Nasbox complet.
  final String target;

  /// Vrai uniquement si l'utilisateur a choisi « Remplacer ».
  final bool overwrite;

  JobState state = JobState.queued;
  String? uploadId;
  String? error;
  int sent = 0;

  /// La fin d'envoi a été demandée mais la réponse n'est pas arrivée.
  bool completeSent = false;

  double get progress => file.size == 0 ? 0 : sent / file.size;
  bool get isFinished =>
      state == JobState.done || state == JobState.cancelled;
}

const _mib = 1 << 20;

/// File d'envois séquentielle. Les reprises fonctionnent tant que le processus
/// vit (les URI du menu « Partager » ne survivent pas à sa fermeture).
class TransferQueue extends ChangeNotifier {
  TransferQueue(this.api);

  final NasApi api;
  final List<UploadJob> jobs = [];
  bool _pumping = false;

  int get activeCount => jobs.where((j) => !j.isFinished).length;

  void add(Iterable<UploadJob> added) {
    jobs.addAll(added);
    notifyListeners();
    _pump();
  }

  void pause(UploadJob job) {
    if (job.state == JobState.queued || job.state == JobState.running) {
      job.state = JobState.paused;
      notifyListeners();
    }
  }

  void resume(UploadJob job) {
    if (job.state == JobState.paused || job.state == JobState.failed) {
      job
        ..state = JobState.queued
        ..error = null;
      notifyListeners();
      _pump();
    }
  }

  Future<void> cancel(UploadJob job) async {
    final wasRunning = job.state == JobState.running;
    job.state = JobState.cancelled;
    notifyListeners();
    // Si le job tourne, la boucle abandonne la session elle-même.
    if (!wasRunning) await _abort(job);
  }

  void clearFinished() {
    jobs.removeWhere((j) => j.isFinished);
    notifyListeners();
  }

  Future<void> _abort(UploadJob job) async {
    final id = job.uploadId;
    if (id == null || job.completeSent) return;
    try {
      await api.uploadAbort(id, job.target);
      job.uploadId = null;
    } on ApiException {
      // La session expire seule après 6 h.
    }
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    await _service(true);
    try {
      while (true) {
        final job = jobs.where((j) => j.state == JobState.queued).firstOrNull;
        if (job == null) break;
        job.state = JobState.running;
        notifyListeners();
        try {
          await _upload(job);
        } catch (e) {
          if (job.state == JobState.running ||
              job.state == JobState.verifying) {
            job
              ..state = JobState.failed
              ..error = e is ApiException ? e.message : 'Lecture du fichier impossible.';
          }
        }
        if (job.state == JobState.cancelled) await _abort(job);
        notifyListeners();
      }
    } finally {
      _pumping = false;
      await _service(false);
    }
    // Un ajout a pu arriver pendant l'arrêt du service.
    if (jobs.any((j) => j.state == JobState.queued)) unawaited(_pump());
  }

  Future<void> _service(bool active) async {
    try {
      await native.Platform.service(active);
    } catch (_) {
      // Le service n'est qu'un confort : l'envoi continue sans.
    }
  }

  Future<void> _upload(UploadJob job) async {
    // L'envoi a peut-être déjà abouti : vérifier avant de refaire quoi que ce soit.
    if (job.completeSent) return _verify(job);

    await api.router.settled();
    final size = job.file.size;
    final lan = api.route.isLan;
    // Sur le WAN, des requêtes courtes pour rester sous les ~100 s de Cloudflare.
    if (size <= (lan ? 32 : 8) * _mib && job.uploadId == null) {
      final data = size == 0
          ? Uint8List(0)
          : await native.Platform.read(job.file.uri, 0, size);
      if (job.state != JobState.running) return;
      try {
        await api.putContent(job.target, data,
            overwrite: job.overwrite,
            timeout: Duration(seconds: lan ? 300 : 95));
      } on ApiException catch (e) {
        if (!e.isNetwork) rethrow;
        job.completeSent = true;
        return _verify(job);
      }
      _finish(job);
      return;
    }

    var chunkMax = 16 * _mib;
    if (job.uploadId != null) {
      try {
        job.sent = await api.uploadOffset(job.uploadId!, job.target);
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
        job.uploadId = null; // Serveur redémarré ou session expirée.
      }
    }
    if (job.uploadId == null) {
      final (id, chunk) =
          await api.uploadInit(job.target, size, overwrite: job.overwrite);
      job
        ..uploadId = id
        ..sent = 0;
      chunkMax = chunk;
    }

    var failures = 0;
    while (job.sent < size) {
      if (job.state != JobState.running) return;
      final step = min(chunkMax, (api.route.isLan ? 16 : 4) * _mib);
      final data = await native.Platform.read(
          job.file.uri, job.sent, min(step, size - job.sent));
      if (data.isEmpty) throw StateError('fichier tronqué');
      try {
        job.sent = await api.uploadChunk(job.uploadId!, job.target, job.sent, data);
        failures = 0;
      } on ApiException catch (e) {
        // Reprise sûre : l'offset du serveur fait foi.
        if (!e.isNetwork || ++failures > 5) rethrow;
        await Future<void>.delayed(Duration(seconds: 2 * failures));
        await api.router.refresh();
        try {
          job.sent = await api.uploadOffset(job.uploadId!, job.target);
        } on ApiException catch (e2) {
          if (!e2.isNetwork) rethrow;
        }
      }
      notifyListeners();
    }
    if (job.state != JobState.running) return;

    job.completeSent = true;
    try {
      await api.uploadComplete(job.uploadId!, job.target,
          api.route.isLan ? const Duration(minutes: 30) : const Duration(seconds: 95));
    } on ApiException catch (e) {
      if (e.isNetwork) return _verify(job);
      job.completeSent = false;
      rethrow;
    }
    _finish(job);
  }

  /// Après un délai dépassé : on observe le dossier, sans rien renvoyer.
  Future<void> _verify(UploadJob job) async {
    if (job.overwrite) {
      // Un ancien fichier de même taille est indiscernable du nouveau.
      job
        ..state = JobState.failed
        ..error = 'Remplacement non confirmé : vérifie le dossier avant de relancer.';
      return;
    }
    job.state = JobState.verifying;
    notifyListeners();
    for (var i = 0; i < 24; i++) {
      try {
        final found = (await api.list(parentOf(job.target))).any(
            (e) => e.name == baseName(job.target) && e.size == job.file.size);
        if (found) return _finish(job);
      } on ApiException catch (e) {
        if (!e.isNetwork) rethrow;
      }
      if (job.state != JobState.verifying) return;
      await Future<void>.delayed(const Duration(seconds: 5));
    }
    // « Reprendre » relancera une vérification, puis un envoi neuf.
    job
      ..state = JobState.failed
      ..completeSent = false
      ..uploadId = null
      ..sent = 0
      ..error = 'Fichier absent du dossier. Tu peux relancer l\'envoi.';
  }

  void _finish(UploadJob job) {
    job
      ..sent = job.file.size
      ..state = JobState.done;
  }
}
