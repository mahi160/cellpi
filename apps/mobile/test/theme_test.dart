import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/ui/theme.dart';
import 'package:fluorine/widgets/session_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color ink, Color paper) {
  final luminances = [ink.computeLuminance(), paper.computeLuminance()]..sort();
  return (luminances.last + .05) / (luminances.first + .05);
}

void main() {
  for (final brightness in Brightness.values) {
    test('${brightness.name} keeps CellPi semantic text readable', () {
      final theme = buildTheme(brightness);
      final colors = theme.colorScheme;
      for (final ink in [
        colors.onSurface,
        colors.onSurfaceVariant,
        colors.primary,
        colors.error,
        warningInk(colors),
        successInk(colors),
      ]) {
        expect(_contrast(ink, colors.surface), greaterThanOrEqualTo(4.5));
      }
      expect(
        _contrast(theme.inputDecorationTheme.hintStyle!.color!, colors.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
      for (final status in SessionStatus.values) {
        final (label, ink) = statusLabel(status, colors);
        expect(label, isNotEmpty);
        expect(_contrast(ink, colors.surface), greaterThanOrEqualTo(4.5));
      }
      expect(_contrast(colors.onPrimary, colors.primary), greaterThanOrEqualTo(4.5));
      expect(_contrast(colors.onError, colors.error), greaterThanOrEqualTo(4.5));
    });
  }
}
