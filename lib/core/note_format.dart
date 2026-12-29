/// Format des notes : <p>, <br>, <b>, <u>, <ol>, <li> et class="s|l|t".
library;

final _tag = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9]*)([^<>]*)>');

/// Comme le web : seul un corps commençant par <p> ou <ol> est du HTML. Le reste
/// (anciennes notes) est du texte, chevrons et « &amp; » compris.
bool isHtml(String body) => RegExp(r'^<(p|ol)\b').hasMatch(body);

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
