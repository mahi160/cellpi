import 'package:material_ui/material_ui.dart';

const _teal = Color(0xff08796e);

Color warningInk(ColorScheme colors) => readableOn(
  colors.brightness == Brightness.dark
      ? const Color(0xffffcb86)
      : const Color(0xff795100),
  colors.surface,
);

Color successInk(ColorScheme colors) => readableOn(
  colors.brightness == Brightness.dark
      ? const Color(0xff9bd9ab)
      : const Color(0xff286438),
  colors.surface,
);

Color contrastInk(Color fill) {
  final light = fill.computeLuminance() + .05;
  return light / .05 >= 1.05 / light ? Colors.black : Colors.white;
}

double _contrast(Color foreground, Color surface) {
  final ink = foreground.computeLuminance() + .05;
  final paper = surface.computeLuminance() + .05;
  return ink > paper ? ink / paper : paper / ink;
}

Color readableOn(Color foreground, Color surface) {
  if (_contrast(foreground, surface) >= 4.5) return foreground;
  final ink = contrastInk(surface);
  var low = 1;
  var high = 255;
  while (low < high) {
    final alpha = (low + high) ~/ 2;
    final mixed = Color.alphaBlend(ink.withAlpha(alpha), foreground);
    if (_contrast(mixed, surface) >= 4.5) {
      high = alpha;
    } else {
      low = alpha + 1;
    }
  }
  return Color.alphaBlend(ink.withAlpha(low), foreground);
}

ThemeData buildTheme(Brightness brightness) {
  final base = ColorScheme.fromSeed(seedColor: _teal, brightness: brightness);
  final primary = readableOn(base.primary, base.surface);
  final error = readableOn(base.error, base.surface);
  final colors = base.copyWith(
    primary: primary,
    onPrimary: contrastInk(primary),
    error: error,
    onError: contrastInk(error),
    onSurfaceVariant: readableOn(base.onSurfaceVariant, base.surface),
  );
  final material = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    cardTheme: const CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    chipTheme: const ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surfaceContainer,
      hintStyle: TextStyle(
        color: readableOn(colors.onSurfaceVariant, colors.surfaceContainer),
      ),
      errorStyle: TextStyle(color: error),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
    ),
  );
  final type = material.textTheme;
  final textTheme = type.copyWith(
    headlineMedium: type.headlineMedium?.copyWith(
      fontSize: 32,
      fontWeight: FontWeight.w700,
    ),
    titleLarge: type.titleLarge?.copyWith(fontSize: 24),
    titleMedium: type.titleMedium?.copyWith(fontSize: 20),
    titleSmall: type.titleSmall?.copyWith(fontSize: 17),
    bodyLarge: type.bodyLarge?.copyWith(fontSize: 18, height: 1.4),
    bodyMedium: type.bodyMedium?.copyWith(fontSize: 18, height: 1.4),
    bodySmall: type.bodySmall?.copyWith(fontSize: 15, height: 1.35),
    labelLarge: type.labelLarge?.copyWith(fontSize: 15),
    labelMedium: type.labelMedium?.copyWith(fontSize: 15),
  );
  return material.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        color: colors.onSurface,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
