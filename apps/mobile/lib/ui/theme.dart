import 'package:material_ui/material_ui.dart';

const sansFamily = 'PlexSans';
const monoFamily = 'PlexMono';

/// The fill of primary actions in both appearances; [onAccent] is its ink.
const accent = Color(0xffffb547);
const onAccent = Color(0xff1c1300);

const _deviceDark = [
  Color(0xffb9a2ff),
  Color(0xffff93c9),
  Color(0xffc5d96b),
  Color(0xff8db4ff),
];
const _deviceLight = [
  Color(0xff6236c9),
  Color(0xffa81f68),
  Color(0xff56660a),
  Color(0xff2456c4),
];

Color _ink(ColorScheme colors, Color dark, Color light) => readableOn(
  colors.brightness == Brightness.dark ? dark : light,
  colors.surface,
);

Color warningInk(ColorScheme colors) =>
    _ink(colors, accent, const Color(0xff8a5300));

Color workingInk(ColorScheme colors) =>
    _ink(colors, const Color(0xff5bd0e8), const Color(0xff00687e));

Color successInk(ColorScheme colors) =>
    _ink(colors, const Color(0xff8ddf9f), const Color(0xff1c6b35));

/// The colour of the host in [slot]; show the host's name beside it.
Color deviceInk(int slot, ColorScheme colors) => _ink(
  colors,
  _deviceDark[slot % _deviceDark.length],
  _deviceLight[slot % _deviceLight.length],
);

/// A ring, so that selection and focus don't rest on a fill alone.
BorderSide cueSide(
  ColorScheme colors,
  Set<WidgetState> states, {
  required bool selected,
}) => states.contains(WidgetState.focused)
    ? BorderSide(color: colors.onSurface, width: selected ? 3 : 2)
    : selected
    ? BorderSide(color: colors.primary, width: 2)
    : BorderSide.none;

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

ColorScheme _scheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  Color pick(int inDark, int inLight) => Color(dark ? inDark : inLight);
  final surface = pick(0xff1e2230, 0xffeef0f6);
  final primary = pick(0xffffb547, 0xff8a5300);
  final error = pick(0xffff8a80, 0xffb3261e);
  return ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
      .copyWith(
        surface: surface,
        onSurface: pick(0xffe8ebf5, 0xff141829),
        onSurfaceVariant: pick(0xffadb4cd, 0xff4c536d),
        surfaceContainerLowest: pick(0xff1a1e2b, 0xffffffff),
        surfaceContainerLow: pick(0xff232838, 0xfff8f9fc),
        surfaceContainer: pick(0xff282d3f, 0xffffffff),
        surfaceContainerHigh: pick(0xff333950, 0xffe6e9f2),
        surfaceContainerHighest: pick(0xff3d445e, 0xffdde1ec),
        outline: pick(0xff767ea0, 0xff7a819c),
        outlineVariant: pick(0xff3a4058, 0xffd5d9e6),
        primary: primary,
        onPrimary: contrastInk(primary),
        primaryContainer: pick(0xff4d3d1d, 0xffffe2b0),
        onPrimaryContainer: pick(0xffffdfae, 0xff2b1a00),
        secondaryContainer: pick(0xff3d445e, 0xffdde1ec),
        onSecondaryContainer: pick(0xffe8ebf5, 0xff141829),
        error: error,
        onError: contrastInk(error),
      );
}

ThemeData buildTheme(Brightness brightness) {
  final colors = _scheme(brightness);
  const corner = BorderRadius.all(Radius.circular(14));
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        borderSide: BorderSide(color: color, width: width),
      );
  final material = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: sansFamily,
    scaffoldBackgroundColor: colors.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surfaceContainer,
      shape: const RoundedRectangleBorder(borderRadius: corner),
    ),
    chipTheme: const ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: corner),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        shape: const RoundedRectangleBorder(borderRadius: corner),
      ),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surfaceContainer,
      hintStyle: TextStyle(
        color: readableOn(colors.onSurfaceVariant, colors.surfaceContainer),
      ),
      errorStyle: TextStyle(color: colors.error),
      border: field(colors.outlineVariant),
      enabledBorder: field(colors.outlineVariant),
      disabledBorder: field(colors.outlineVariant),
      focusedBorder: field(colors.primary, 2),
      errorBorder: field(colors.error),
      focusedErrorBorder: field(colors.error, 2),
    ),
  );
  final type = material.textTheme;
  TextStyle? mono(TextStyle? style, double size) => style?.copyWith(
    fontFamily: monoFamily,
    fontSize: size,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: 0,
  );
  TextStyle? sans(TextStyle? style, double size, [double height = 1.4]) =>
      style?.copyWith(fontSize: size, height: height, letterSpacing: 0);
  final textTheme = type.copyWith(
    headlineMedium: mono(type.headlineMedium, 26),
    headlineSmall: mono(type.headlineSmall, 22),
    titleLarge: mono(type.titleLarge, 20),
    titleMedium: mono(type.titleMedium, 17),
    titleSmall: mono(type.titleSmall, 15),
    bodyLarge: sans(type.bodyLarge, 16, 1.45),
    bodyMedium: sans(type.bodyMedium, 16),
    bodySmall: sans(type.bodySmall, 14, 1.35),
    labelLarge: sans(type.labelLarge, 15)?.copyWith(fontWeight: FontWeight.w600),
    labelMedium: mono(type.labelMedium, 13),
  );
  return material.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarThemeData(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: colors.onSurface),
    ),
  );
}
