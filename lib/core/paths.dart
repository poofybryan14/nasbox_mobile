/// Chemins Nasbox : `disque/chemin/relatif`, sans slash initial ni final.
String joinPath(String dir, String name) => dir.isEmpty ? name : '$dir/$name';

String parentOf(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

String baseName(String path) => path.substring(path.lastIndexOf('/') + 1);

bool isInside(String path, String dir) => path == dir || path.startsWith('$dir/');

bool isTrash(String path) => path.split('/').contains('.corbeille');

/// Chaque paramètre est encodé avec encodeComponent (%20 et non '+').
String query(Map<String, String> params) => params.entries
    .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
    .join('&');

/// `nom (copie).ext`, puis `nom (copie 2).ext`, etc.
String freeName(String name, Set<String> taken, {String suffix = 'copie'}) {
  if (!taken.contains(name)) return name;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var n = 1;; n++) {
    final candidate = '$stem ($suffix${n == 1 ? '' : ' $n'})$ext';
    if (!taken.contains(candidate)) return candidate;
  }
}

enum FileKind { folder, image, video, text, other }

FileKind kindOf(String name, {bool dir = false}) {
  if (dir) return FileKind.folder;
  final ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
  if (const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic'}.contains(ext)) {
    return FileKind.image;
  }
  if (const {'mp4', 'webm', 'mov', 'm4v', 'mkv'}.contains(ext)) {
    return FileKind.video;
  }
  if (const {'txt', 'md', 'log', 'json', 'csv'}.contains(ext)) {
    return FileKind.text;
  }
  return FileKind.other;
}

String formatSize(int bytes) {
  const units = ['o', 'Ko', 'Mo', 'Go', 'To'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 || v >= 100 ? 0 : 1)} ${units[i]}';
}
