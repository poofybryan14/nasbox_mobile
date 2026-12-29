/// Règles sur les deux adresses. Le HTTP en clair n'est accepté que vers une
/// adresse privée ; l'adresse publique est obligatoirement en HTTPS.
/// (dart:io n'applique pas la politique cleartext d'Android : le garde-fou est ici.)
bool isPrivateHost(String host) {
  if (host == 'localhost' || host.endsWith('.local') || host.endsWith('.lan')) {
    return true;
  }
  final parts = host.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
    return false;
  }
  final a = parts[0]!, b = parts[1]!;
  return a == 10 ||
      a == 127 ||
      (a == 192 && b == 168) ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 169 && b == 254);
}

Uri? _parse(String raw) {
  var s = raw.trim();
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  final u = Uri.tryParse(s);
  if (u == null || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
  if (u.hasQuery || u.hasFragment) return null;
  return u;
}

Uri? parseLan(String raw) {
  final u = _parse(raw);
  if (u == null) return null;
  if (u.scheme == 'https') return u;
  return u.scheme == 'http' && isPrivateHost(u.host) ? u : null;
}

Uri? parsePublic(String raw) {
  final u = _parse(raw);
  return u != null && u.scheme == 'https' ? u : null;
}
