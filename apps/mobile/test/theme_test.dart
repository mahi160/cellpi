import 'package:cellpi/connection/saved_hosts.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:cellpi/widgets/session_card.dart';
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
        workingInk(colors),
        successInk(colors),
        for (var slot = 0; slot < SavedHost.deviceColors; slot++)
          deviceInk(slot, colors),
      ]) {
        expect(_contrast(ink, colors.surface), greaterThanOrEqualTo(4.5));
        // Cards and panels sit on the container colour.
        expect(
          _contrast(readableOn(ink, colors.surfaceContainer), colors.surfaceContainer),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(_contrast(onAccent, accent), greaterThanOrEqualTo(4.5));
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
