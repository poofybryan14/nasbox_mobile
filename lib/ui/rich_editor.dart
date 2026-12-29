import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'theme.dart';

/// Éditeur de app.html (contentEditable + safe()) dans une vue web locale :
/// même résultat que sur PC. Aucun accès réseau, aucune navigation.
class RichEditor extends StatefulWidget {
  const RichEditor({super.key, required this.body, required this.onChanged});
  final String body;

  /// Appelé seulement après une modification de l'utilisateur.
  final ValueChanged<String> onChanged;

  @override
  State<RichEditor> createState() => _RichEditorState();
}

class _RichEditorState extends State<RichEditor> {
  late final WebViewController controller;

  @override
  void initState() {
    super.initState();
    // '<' échappé : le corps ne peut pas refermer la balise <script>.
    final data = jsonEncode(widget.body).replaceAll('<', r'\u003c');
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(NasColors.background)
      ..setNavigationDelegate(NavigationDelegate(
          onNavigationRequest: (_) => NavigationDecision.prevent))
      ..addJavaScriptChannel('Note',
          onMessageReceived: (m) => widget.onChanged(m.message))
      ..loadHtmlString(_page.replaceFirst('__BODY__', data));
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}

const _page = r'''
<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';script-src 'unsafe-inline';style-src 'unsafe-inline'">
<style>
:root{color-scheme:dark}body{margin:0;background:#0f1624;color:#e6ecf7;font:14px/1.5 system-ui,sans-serif;display:flex;flex-direction:column;height:100vh}
nav{display:flex;flex-wrap:wrap;gap:6px;padding:6px 0}
button{font:inherit;color:inherit;background:#18223a;border:1px solid #27344f;border-radius:8px;padding:8px 12px}
#b{flex:1;min-height:0;overflow:auto;border:1px solid #27344f;border-radius:8px;padding:10px;outline:none}
p{margin:0}.s{font-size:12px}.l{font-size:18px}.t{font-size:24px;font-weight:700}
</style>
<nav id="tools"></nav><div id="b" contenteditable="true"></div>
<script>
const OK={B:'b',STRONG:'b',U:'u',OL:'ol',LI:'li',P:'p',DIV:'p',BR:'br'};
const el=(tag,...kids)=>{const e=document.createElement(tag);e.append(...kids);return e};
function safe(html){const walk=(from,to)=>{for(const n of from.childNodes){if(n.nodeType==3)to.append(n.textContent);else if(n.nodeType==1&&!/^(SCRIPT|STYLE)$/.test(n.tagName)){const t=OK[n.tagName];if(!t){walk(n,to);continue}
 const e=el(t);if((t=='p'||t=='li')&&/^[slt]$/.test(n.className))e.className=n.className;walk(n,e);to.append(e)}}};
 const out=el('div');walk(new DOMParser().parseFromString(html,'text/html').body,out);
 let p=null;for(const c of[...out.childNodes]){if(/^(P|OL)$/.test(c.nodeName))p=null;else{if(!p){p=el('p');c.before(p)}p.append(c)}}return out}
const toDom=b=>/^<(p|ol)\b/.test(b)?safe(b):el('div',...b.split('\n').map(l=>el('p',l||el('br'))));
const body=document.getElementById('b');
body.append(...toDom(__BODY__).childNodes);
const send=()=>Note.postMessage(safe(body.innerHTML).innerHTML);
body.oninput=send;
body.onpaste=e=>{e.preventDefault();document.execCommand('insertText',false,e.clipboardData.getData('text/plain'))};
body.ondrop=e=>e.preventDefault();
const tool=(label,fn)=>{const b=el('button',label);b.type='button';b.onmousedown=e=>e.preventDefault();b.onclick=fn;document.getElementById('tools').append(b)};
const cmd=(label,c)=>tool(label,()=>{body.focus();document.execCommand(c);send()});
const sized=(label,c)=>tool(label,()=>{let x=getSelection().anchorNode;x=(x?.nodeType==3?x.parentElement:x)?.closest('p,li,div');if(x&&x!=body&&body.contains(x)){x.className=c;send()}});
cmd('G','bold');cmd('S','underline');cmd('1.','insertOrderedList');sized('Petit','s');sized('Normal','');sized('Grand','l');sized('Titre','t');
</script>
''';
