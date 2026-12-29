import 'package:flutter/material.dart';

import '../core/paths.dart';

/// Couleurs reprises de app.html (variables CSS et règles).
abstract final class NasColors {
  static const background = Color(0xFF0F1624); // --bg
  static const card = Color(0xFF18223A); // --card
  static const border = Color(0xFF27344F); // --line
  static const accent = Color(0xFF4A9EFF); // --blue
  static const muted = Color(0xFF8D9BB5); // --mute
  static const text = Color(0xFFE6ECF7);
  static const onAccent = Color(0xFF08101F);
  static const selected = Color(0xFF1D3A66);
  static const icon = Color(0xFF8592A8);
  // Absents de la charte web.
  static const danger = Color(0xFFE5636B);
  static const lan = Color(0xFF3FBF7F);
}

/// Mêmes familles et couleurs d'icônes que l'explorateur web.
final _kinds = <(RegExp, IconData, Color)>[
  (RegExp(r'\.(jpe?g|png|gif|webp|avif|svg|heic)$', caseSensitive: false), Icons.image, const Color(0xFF3FBF7F)),
  (RegExp(r'\.(mp4|webm|mov|m4v|mkv|avi)$', caseSensitive: false), Icons.movie, const Color(0xFFE5636B)),
  (RegExp(r'\.(mp3|ogg|m4a|flac|wav)$', caseSensitive: false), Icons.music_note, const Color(0xFFB07CF0)),
  (RegExp(r'\.pdf$', caseSensitive: false), Icons.picture_as_pdf, const Color(0xFFD13438)),
  (RegExp(r'\.(txt|md|json|ya?ml|toml|ini|conf|env|log|csv|xml|html|css|js|py|go|java|sh|srt)$', caseSensitive: false), Icons.description, const Color(0xFF4A90D9)),
  (RegExp(r'\.(zip|rar|7z|tar|gz|xz|iso)$', caseSensitive: false), Icons.folder_zip, const Color(0xFFD9A441)),
];

Icon fileIcon(String name, {bool dir = false, bool mount = false}) {
  if (mount) return const Icon(Icons.storage, color: NasColors.accent);
  if (dir) return const Icon(Icons.folder, color: NasColors.accent);
  for (final (pattern, icon, color) in _kinds) {
    if (pattern.hasMatch(baseName(name))) return Icon(icon, color: color);
  }
  return const Icon(Icons.insert_drive_file, color: NasColors.icon);
}

RoundedRectangleBorder nasShape(double radius, [Color side = NasColors.border]) =>
    RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius), side: BorderSide(color: side));

ThemeData nasTheme() {
  const scheme = ColorScheme.dark(
    primary: NasColors.accent,
    onPrimary: NasColors.onAccent,
    secondary: NasColors.accent,
    onSecondary: NasColors.onAccent,
    secondaryContainer: NasColors.selected,
    onSecondaryContainer: NasColors.text,
    primaryContainer: NasColors.accent,
    onPrimaryContainer: NasColors.onAccent,
    surface: NasColors.background,
    onSurface: NasColors.text,
    onSurfaceVariant: NasColors.muted,
    surfaceContainerLow: NasColors.card,
    surfaceContainer: NasColors.card,
    surfaceContainerHigh: NasColors.card,
    surfaceContainerHighest: NasColors.card,
    outline: NasColors.border,
    outlineVariant: NasColors.border,
    error: NasColors.danger,
  );
  final button = nasShape(8);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: NasColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: NasColors.card,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: NasColors.border)),
    ),
    drawerTheme: const DrawerThemeData(backgroundColor: NasColors.background),
    cardTheme: CardThemeData(color: NasColors.card, elevation: 0, shape: nasShape(12)),
    dialogTheme: DialogThemeData(backgroundColor: NasColors.card, shape: nasShape(14)),
    popupMenuTheme: PopupMenuThemeData(color: NasColors.card, shape: nasShape(10)),
    chipTheme: ChipThemeData(backgroundColor: NasColors.card, shape: button),
    dividerTheme: const DividerThemeData(color: NasColors.border),
    listTileTheme: const ListTileThemeData(
      iconColor: NasColors.icon,
      selectedTileColor: NasColors.selected,
      selectedColor: NasColors.text,
      subtitleTextStyle: TextStyle(fontSize: 12, color: NasColors.muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: NasColors.background,
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NasColors.border)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NasColors.accent, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: button)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          foregroundColor: NasColors.text, backgroundColor: NasColors.card, shape: button),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: NasColors.accent, foregroundColor: NasColors.onAccent),
  );
}
