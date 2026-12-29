import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'paths.dart';

/// Ce qu'il faut demander au serveur pour une vignette donnée.
class ThumbSpec {
  ThumbSpec(this.key, this.locate);
  final String key;
  final Future<(String, Map<String, String>)?> Function() locate;
}

/// Vignettes avec cache disque borné et 2 requêtes au plus. La dernière demande
/// passe en premier, et une vignette sortie de l'écran n'est plus demandée.
class ThumbStore {
  ThumbStore(this.api);

  final NasApi api;
  static const maxBytes = 60 << 20;

  final _missing = <String>{};
  final _inFlight = <String, Future<Uint8List?>>{};
  final _interest = <String, int>{};
  final _stack = <Completer<void>>[];
  int _running = 0;
  int _writes = 0;
  Future<Map<String, (String, int)>>? _photoIndex;
  Future<Directory>? _dir;

  void invalidateIndex() {
    _photoIndex = null;
    _missing.clear();
  }

  /// Fichier de l'explorateur : vidéo à la demande, image seulement si indexée.
  ThumbSpec file(String path, Entry e) =>
      ThumbSpec(_hash('$path|${e.size}|${e.time}'), () async {
        if (kindOf(e.name) == FileKind.video) return _video(path);
        final hit = (await (_photoIndex ??= _index()))[path];
        return hit == null || hit.$1.isEmpty || hit.$2 != e.size ? null : _photo(hit.$1);
      });

  /// Élément de la galerie.
  ThumbSpec gallery(String path, String thumb, int size, int taken) {
    final video = kindOf(path) == FileKind.video;
    return ThumbSpec(_hash('$path|$size|$taken'), () async {
      if (video) return _video(path);
      return thumb.isEmpty ? null : _photo(thumb);
    });
  }

  (String, Map<String, String>) _video(String path) => ('/files/thumb', {'path': path});
  (String, Map<String, String>) _photo(String thumb) =>
      ('/photos/thumb/${Uri.encodeComponent(thumb)}', const {});

  Future<Uint8List?> acquire(ThumbSpec spec) {
    _interest[spec.key] = (_interest[spec.key] ?? 0) + 1;
    if (_missing.contains(spec.key)) return Future.value();
    return _inFlight[spec.key] ??= _load(spec);
  }

  void release(ThumbSpec spec) {
    final n = (_interest[spec.key] ?? 1) - 1;
    n <= 0 ? _interest.remove(spec.key) : _interest[spec.key] = n;
  }

  Future<Directory> _open() async =>
      Directory('${(await getTemporaryDirectory()).path}/thumbs').create(recursive: true);

  Future<Uint8List?> _load(ThumbSpec spec) async {
    try {
      final dir = await (_dir ??= _open());
      final file = File('${dir.path}/${spec.key}');
      if (await file.exists()) {
        await file.setLastModified(DateTime.now());
        return await file.readAsBytes();
      }
      if (_running >= 2) {
        final gate = Completer<void>();
        _stack.add(gate);
        await gate.future;
      } else {
        _running++;
      }
      try {
        if (!_interest.containsKey(spec.key)) return null;
        final target = await spec.locate();
        if (target == null) return null;
        final res = await api.send('GET', target.$1,
            params: target.$2, timeout: const Duration(seconds: 90));
        await file.writeAsBytes(res.bodyBytes);
        if (++_writes % 40 == 1) await _trim(dir);
        return res.bodyBytes;
      } finally {
        if (_stack.isNotEmpty) {
          _stack.removeLast().complete();
        } else {
          _running--;
        }
      }
    } on ApiException catch (e) {
      if (e.status == 404) _missing.add(spec.key);
      return null;
    } on FileSystemException {
      return null;
    } finally {
      _inFlight.remove(spec.key);
    }
  }

  Future<Map<String, (String, int)>> _index() async {
    try {
      final list = await api.getJson('/photos') as List? ?? [];
      return {
        for (final p in list)
          p['path'] as String: (p['thumb'] as String? ?? '', (p['size'] as num?)?.toInt() ?? -1),
      };
    } on ApiException {
      _photoIndex = null;
      return {};
    }
  }

  Future<void> _trim(Directory dir) async {
    final files = [
      await for (final f in dir.list())
        if (f is File) (f, await f.stat()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var total = 0;
    for (final (f, stat) in files) {
      total += stat.size;
      if (total > maxBytes) await f.delete();
    }
  }

  /// FNV-1a : nom de fichier stable entre deux lancements.
  static String _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(s)) {
      h = (h ^ b) * 0x100000001b3;
    }
    return h.toRadixString(16);
  }
}
