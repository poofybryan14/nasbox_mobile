import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/thumbs.dart';

/// Vignette qui signale au magasin quand elle quitte l'écran.
class ThumbView extends StatefulWidget {
  const ThumbView(this.store, this.spec, {super.key, required this.fallback, this.cacheWidth = 144});
  final ThumbStore store;
  final ThumbSpec spec;
  final Widget fallback;
  final int cacheWidth;

  @override
  State<ThumbView> createState() => _ThumbViewState();
}

class _ThumbViewState extends State<ThumbView> {
  late final ThumbSpec spec = widget.spec;
  late Future<Uint8List?> data;

  @override
  void initState() {
    super.initState();
    data = widget.store.acquire(spec);
  }

  @override
  void dispose() {
    widget.store.release(spec);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: data,
        builder: (_, snap) => snap.data == null
            ? widget.fallback
            : Image.memory(snap.data!,
                fit: BoxFit.cover,
                cacheWidth: widget.cacheWidth,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => widget.fallback),
      );
}
