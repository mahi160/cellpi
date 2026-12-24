import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/widgets/answer_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Question question(String id, {String? title}) => Question(
  id: id,
  kind: QuestionKind.confirm,
  title: title ?? 'Question $id',
  answerable: true,
);

void main() {
  for (final batched in [false, true]) {
    testWidgets('deferral follows question identity (batched: $batched)', (
      tester,
    ) async {
      const channel = MethodChannel('flutter_foreground_task/methods');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => null,
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
      });
      final store = CellPiStore();
      addTearDown(store.dispose);
      store.apply(QuestionMessage('session', question('A')));
      await tester.pumpWidget(
        MaterialApp(home: ChatScreen(sessionId: 'session', store: store)),
      );
      await tester.tap(find.byTooltip('Write to pi instead'));
      await tester.pumpAndSettle();

      store.apply(
        QuestionMessage('session', question('A', title: 'Updated A')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Updated A'), findsNothing);
      expect(find.text('Back to the question'), findsOneWidget);

      await tester.tap(find.text('Back to the question'));
      await tester.pumpAndSettle();
      expect(find.text('Updated A'), findsOneWidget);
      await tester.tap(find.byTooltip('Write to pi instead'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Back to the question'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(AnswerSheet), const Offset(0, 80),
          warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Updated A'), findsOneWidget);
      // Only the handle drags the sheet away.
      final handle = tester.getTopLeft(find.byType(AnswerSheet)) +
          const Offset(400, 14);
      await tester.dragFrom(handle, const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(find.text('Back to the question'), findsOneWidget);

      store.apply(const QuestionClosedMessage('session', 'A'));
      if (!batched) {
        await tester.pumpAndSettle();
        expect(find.text('Back to the question'), findsNothing);
        expect(find.byType(TextField), findsOneWidget);
      }
      store.apply(QuestionMessage('session', question('B')));
      await tester.pumpAndSettle();
      expect(find.text('Question B'), findsOneWidget);
      expect(find.text('Back to the question'), findsNothing);

      await tester.tap(find.byTooltip('Write to pi instead'));
      await tester.pumpAndSettle();
      store.apply(
        HistoryMessage('session', [], [question('A'), question('B')], []),
      );
      await tester.pumpAndSettle();
      expect(find.text('Back to the question'), findsOneWidget);
      await tester.tap(find.text('Back to the question'));
      await tester.pumpAndSettle();
      expect(find.text('Question B'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous question'));
      await tester.pumpAndSettle();
      expect(find.text('Question A'), findsOneWidget);
      await tester.tap(find.byTooltip('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Question B'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
