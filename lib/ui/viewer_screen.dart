import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/paths.dart';
import '../main.dart';
import 'dialogs.dart';
import 'download.dart';

void openFile(BuildContext context, Services s, String path, Entry entry) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => ViewerScreen(s, path, entry)));
}

class ViewerScreen extends StatelessWidget {
  const ViewerScreen(this.services, this.path, this.entry, {super.key});
  final Services services;
  final String path;
  final Entry entry;

  Future<void> _info(BuildContext context) async {
    try {
      final meta = await services.api.getJson('/files/meta', {'path': path}) as List;
      if (!context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (_) => ListView(children: [
          for (final pair in meta)
            ListTile(dense: true, title: Text('${pair[0]}'), subtitle: SelectableText('${pair[1]}')),
        ]),
      );
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = kindOf(entry.name);
    return Scaffold(
      appBar: AppBar(
        title: Text(entry.name),
        actions: [
          IconButton(icon: const Icon(Icons.info_outline), onPressed: () => _info(context)),
          IconButton(
            icon: const Icon(Icons.download),
            onPressed: () => saveToDevice(context, services.api, entry.name,
                params: {'path': path}, size: entry.size),
          ),
        ],
      ),
      body: switch (kind) {
        FileKind.image => _Original(services.api, path, entry.size, (bytes) => InteractiveViewer(
              maxScale: 8,
              child: Center(
                child: Image.memory(bytes,
                    cacheWidth: 2560,
                    errorBuilder: (_, __, ___) => const Text('Format non affichable.')),
              ),
            )),
        FileKind.text when entry.size <= 1 << 20 => _Loaded(
            services.api,
            path,
            (bytes) => SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(utf8.decode(bytes, allowMalformed: true)),
                )),
        FileKind.video => _Video(services.api, path),
        _ => Center(child: Text('${formatSize(entry.size)}\nPas d\'aperçu', textAlign: TextAlign.center)),
      },
    );
  }
}

/// Sur le WAN, un original lourd n'est chargé qu'à la demande.
class _Original extends StatefulWidget {
  const _Original(this.api, this.path, this.size, this.builder);
  final NasApi api;
  final String path;
  final int size;
  final Widget Function(Uint8List) builder;

  @override
  State<_Original> createState() => _OriginalState();
}

class _OriginalState extends State<_Original> {
  late bool load = widget.size <= 8 << 20 || (widget.api.router.current?.isLan ?? false);

  @override
  Widget build(BuildContext context) => load
      ? _Loaded(widget.api, widget.path, widget.builder)
      : Center(
          child: FilledButton(
            onPressed: () => setState(() => load = true),
            child: Text('Charger l\'original (${formatSize(widget.size)})'),
          ),
        );
}

class _Loaded extends StatefulWidget {
  const _Loaded(this.api, this.path, this.builder);
  final NasApi api;
  final String path;
  final Widget Function(Uint8List) builder;

  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  late final Future<Uint8List> data = widget.api.bytes(widget.path);

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: data,
        builder: (_, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return widget.builder(snap.data!);
        },
      );
}

class _Video extends StatefulWidget {
  const _Video(this.api, this.path);
  final NasApi api;
  final String path;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> with WidgetsBindingObserver {
  VideoPlayerController? controller;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  /// Pas de décodage ni de réseau en arrière-plan.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) controller?.pause();
  }

  Future<void> _open([Duration at = Duration.zero]) async {
    try {
      await widget.api.router.settled();
      final route = widget.api.route;
      final c = VideoPlayerController.networkUrl(
        widget.api.url('/files/content', {'path': widget.path, 'inline': '1'}, route),
        httpHeaders: widget.api.headers(route),
      );
      controller = c;
      await c.initialize();
      if (!mounted) return;
      await c.seekTo(at);
      await c.play();
      setState(() => error = null);
    } catch (_) {
      if (mounted) setState(() => error = 'Lecture impossible (réseau ou codec non pris en charge).');
    }
  }

  /// Rouvre sur la route active, à la même position.
  Future<void> _retry() async {
    final old = controller;
    final at = old?.value.position ?? Duration.zero;
    setState(() {
      controller = null;
      error = null;
    });
    await old?.dispose();
    await widget.api.router.refresh();
    if (mounted) await _open(at);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(error!, textAlign: TextAlign.center),
          TextButton(onPressed: _retry, child: const Text('Réessayer')),
        ]),
      );
    }
    if (c == null) return const Center(child: CircularProgressIndicator());
    return ValueListenableBuilder(
      valueListenable: c,
      builder: (_, value, __) {
        if (value.hasError) {
          return Center(child: TextButton(onPressed: _retry, child: const Text('Lecture interrompue. Reprendre')));
        }
        if (!value.isInitialized) return const Center(child: CircularProgressIndicator());
        return Column(children: [
          Expanded(
            child: GestureDetector(
              onTap: () => value.isPlaying ? c.pause() : c.play(),
              child: Center(child: AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(c))),
            ),
          ),
          VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
          IconButton(
            iconSize: 40,
            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
            onPressed: () => value.isPlaying ? c.pause() : c.play(),
          ),
          const SizedBox(height: 16),
        ]);
      },
    );
  }
}
