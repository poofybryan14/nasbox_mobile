/// Format des notes : <p>, <br>, <b>, <u>, <ol>, <li> et class="s|l|t".
library;

final _tag = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9]*)([^<>]*)>');

/// Comme le web : seul un corps commençant par <p> ou <ol> est du HTML. Le reste
/// (anciennes notes) est du texte, chevrons et « &amp; » compris.
bool isHtml(String body) => RegExp(r'^<(p|ol)\b').hasMatch(body);

/// Vrai si le corps se modifie en texte simple sans rien perdre.
bool isPlain(String body) => !isHtml(body) || _tag.allMatches(body).every((m) {
      final name = m[2]!.toLowerCase();
      final attrs = m[3]!.trim();
      return (name == 'p' && attrs.isEmpty) || (name == 'br' && (attrs.isEmpty || attrs == '/'));
    });

String unescapeHtml(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#34;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

String htmlToText(String body) {
  if (!isHtml(body)) return body;
  var s = body
      .replaceAll(RegExp(r'>\s*\n\s*<'), '><')
      .replaceAll(RegExp(r'<br\s*/?></(p|li)>'), '</p>')
      .replaceAll(RegExp(r'</(p|li)>'), '\n')
      .replaceAll(RegExp(r'<br\s*/?>'), '\n')
      .replaceAll(_tag, '');
  if (s.endsWith('\n')) s = s.substring(0, s.length - 1);
  return unescapeHtml(s);
}

String textToHtml(String text) => text.split('\n').map((line) {
      final escaped =
          line.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
      return line.isEmpty ? '<p><br></p>' : '<p>$escaped</p>';
    }).join();

/// Fragment de texte pour l'affichage d'une note mise en forme.
typedef Run = ({String text, bool bold, bool underline, String size});

List<Run> parseRuns(String body) {
  if (!isHtml(body)) return [(text: body, bold: false, underline: false, size: '')];
  final runs = <Run>[];
  var bold = 0, underline = 0, item = 0, at = 0;
  var size = '';
  void add(String raw) {
    if (raw.isEmpty) return;
    runs.add((text: unescapeHtml(raw), bold: bold > 0, underline: underline > 0, size: size));
  }

  void newline() {
    if (runs.isNotEmpty && !runs.last.text.endsWith('\n')) add('\n');
  }

  for (final m in _tag.allMatches(body)) {
    add(body.substring(at, m.start).replaceAll('\n', ''));
    at = m.end;
    final closing = m[1] == '/';
    switch (m[2]!.toLowerCase()) {
      case 'b':
        bold += closing ? -1 : 1;
      case 'u':
        underline += closing ? -1 : 1;
      case 'br':
        add('\n');
      case 'ol':
        item = 0;
      case 'p' || 'li':
        if (closing) {
          newline();
          size = '';
        } else {
          size = RegExp(r'class="([slt])"').firstMatch(m[3]!)?[1] ?? '';
          if (m[2]!.toLowerCase() == 'li') add('${++item}. ');
        }
    }
  }
  add(body.substring(at));
  return runs;
}
