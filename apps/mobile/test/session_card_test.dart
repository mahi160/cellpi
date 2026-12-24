import 'dart:ui' show SemanticsAction;

import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:cellpi/widgets/session_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final width in [320.0, 412.0]) {
    for (final scale in [1.0, 2.0]) {
      final brightness = width == 320 ? Brightness.dark : Brightness.light;
      testWidgets('${brightness.name} session rows at ${width.toInt()} px and ${scale}x text', (
        tester,
      ) async {
        final tapped = <String>[];
        final clock = ValueNotifier(DateTime.utc(2026, 1, 1));
        addTearDown(clock.dispose);
        final now = clock.value.millisecondsSinceEpoch;
        final sessions = [
          for (final status in SessionStatus.values)
            SessionSummary(
              id: status.name,
              pid: 1,
              cwd: '/projects/really-long-${status.name}',
              project: 'Very long similar project name variant ${status.name}',
              tmux: status == SessionStatus.idle
                  ? null
                  : const TmuxInfo(
                      pane: '%1',
                      label: 'workspace:19 A very long tmux window label that must truncate',
                    ),
              model: null,
              status: status,
              lastLine: status == SessionStatus.idle
                  ? ''
                  : 'A very long preview that must not hide ${status.name}',
              updatedAt: now - const Duration(days: 120).inMilliseconds,
            ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(brightness),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: ListView(
                      children: [
                        for (final session in sessions)
                          SessionCard(
                            key: ValueKey(session.id),
                            session: session,
                            hostName: 'Long build server host name',
                            ageClock: clock,
                            onTap: () => tapped.add(session.id),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        for (final session in sessions) {
          final row = find.byKey(ValueKey(session.id));
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          final label = switch (session.status) {
            SessionStatus.idle => 'Idle',
            SessionStatus.working => 'Working',
            SessionStatus.waiting => 'Needs you',
            SessionStatus.error => 'Error',
          };
          Finder inside(String text) =>
              find.descendant(of: row, matching: find.text(text));
          final bounds = tester.getRect(row);
          for (final text in [label, '120d ago']) {
            final rect = tester.getRect(inside(text));
            expect(rect.left, greaterThanOrEqualTo(bounds.left));
            expect(rect.right, lessThanOrEqualTo(bounds.right));
          }
          expect(inside(session.project), findsOneWidget);
          expect(inside('Long build server host name'), findsOneWidget);
          expect(inside('No tmux'), findsNothing);
          if (session.tmux case final tmux?) {
            expect(inside(tmux.label), findsOneWidget);
          }
          if (session.lastLine.isNotEmpty) {
            expect(inside(session.lastLine), findsOneWidget);
          }
          final node = tester.getSemantics(row).getSemanticsData();
          expect(node.hasAction(SemanticsAction.tap), isTrue);
          expect(node.label, contains(session.project));
          await tester.tapAt(bounds.centerRight - const Offset(1, 0));
          expect(tapped.last, session.id);
          expect(tester.takeException(), isNull);
        }
        expect(tapped, sessions.map((session) => session.id));
      });
    }
  }
}
