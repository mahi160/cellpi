import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/widgets/question_dock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PendingQuestion pending(String sessionId, String questionId, {bool input = false}) => (
  session: SessionSummary(
    id: sessionId,
    pid: 1,
    cwd: '/work/$sessionId',
    project: sessionId,
    tmux: null,
    model: null,
    status: SessionStatus.waiting,
    lastLine: '',
    updatedAt: 0,
  ),
  question: Question(
    id: questionId,
    kind: input ? QuestionKind.input : QuestionKind.confirm,
    title: '$sessionId: $questionId',
    answerable: true,
  ),
);

void main() {
  testWidgets('confirm offers balanced Yes and No while other questions can cancel', (
    tester,
  ) async {
    final sent = <Object?>[];
    Future<void> show(QuestionKind kind, {bool enabled = true}) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: QuestionDock(
        pending: [(
          session: pending('build', 'q').session,
          question: Question(id: 'q', kind: kind, title: 'Release?',
            answerable: true, options: const ['Staging']),
        )],
        enabled: enabled,
        highlight: Colors.amber,
        answer: (_, _, value) => sent.add(value.toJson()),
        open: (_) {},
        questionnaireDraft: (_, _) => throw StateError('Unexpected questionnaire'),
      ))));
      await tester.pumpAndSettle();
    }

    await show(QuestionKind.confirm);
    final yes = find.widgetWithText(FilledButton, 'Yes');
    final no = find.widgetWithText(FilledButton, 'No');
    expect(tester.getSize(yes), tester.getSize(no));
    expect(tester.widget<FilledButton>(yes).style, tester.widget<FilledButton>(no).style);
    expect(find.text('Cancel'), findsNothing);
    await tester.tap(yes);
    await tester.tap(no);
    await show(QuestionKind.confirm, enabled: false);
    await tester.tap(yes);
    await tester.tap(no);
    expect(sent, [true, false]);
    for (final kind in [QuestionKind.select, QuestionKind.input]) {
      await show(kind);
      await tester.tap(find.text('Cancel'));
    }
    expect(sent, [true, false, null, null]);
  });

  testWidgets('dock preserves selection and routes answers across list changes', (
    tester,
  ) async {
    final answers = <(String, String, AnswerValue)>[];
    final opened = <String>[];
    Future<void> show(List<PendingQuestion> questions) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuestionDock(
              pending: questions,
              enabled: true,
              highlight: Colors.amber,
              answer: (sessionId, questionId, value) =>
                  answers.add((sessionId, questionId, value)),
              open: opened.add,
              questionnaireDraft: (_, _) =>
                  throw StateError('Unexpected questionnaire'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final a = pending('A', 'a');
    final b = pending('B', 'b');
    final c = pending('C', 'c');
    final d = pending('D', 'd');
    await show([a, b, c]);
    expect(find.text('A: a'), findsOneWidget);
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('B: b'), findsOneWidget);

    await show([c, a, b]);
    expect(find.text('B: b'), findsOneWidget);
    await show([d, c, a, b]);
    expect(find.text('B: b'), findsOneWidget);
    expect(find.text('4 of 4'), findsOneWidget);
    await tester.tap(find.text('Yes'));
    await tester.tap(find.text('B'));
    expect(answers.single.$1, 'B');
    expect(answers.single.$2, 'b');
    expect(answers.single.$3, isA<AnswerBool>().having((v) => v.value, 'value', true));
    expect(opened, ['B']);

    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('D: d'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous question'));
    await tester.pumpAndSettle();
    expect(find.text('B: b'), findsOneWidget);

    await show([d, c, a]);
    expect(find.text('A: a'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous question'));
    await tester.pumpAndSettle();
    expect(find.text('C: c'), findsOneWidget);
    await show([d, a]);
    expect(find.text('A: a'), findsOneWidget);
    await show([a]);
    expect(find.byTooltip('Next question'), findsNothing);
    await show([]);
    expect(find.byType(AnswerSheet), findsNothing);
    await show([b, a]);
    expect(find.text('B: b'), findsOneWidget);
  });

  testWidgets('same question ID in different sessions has separate selection and input', (
    tester,
  ) async {
    final answers = <(String, String)>[];
    Future<void> show(List<PendingQuestion> questions) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuestionDock(
              pending: questions,
              enabled: true,
              highlight: Colors.amber,
              answer: (sessionId, questionId, _) => answers.add((sessionId, questionId)),
              open: (_) {},
              questionnaireDraft: (_, _) =>
                  throw StateError('Unexpected questionnaire'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final a = pending('A', 'shared', input: true);
    final b = pending('B', 'shared', input: true);
    await show([a, b]);
    await tester.enterText(find.byType(TextField), 'Only for A');
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('B: shared'), findsOneWidget);
    expect(find.text('Only for A'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Only for B');
    await show([b, a]);
    expect(find.text('B: shared'), findsOneWidget);
    expect(find.text('Only for B'), findsOneWidget);
    await tester.tap(find.byTooltip('Send answer'));
    expect(answers, [('B', 'shared')]);
  });
}
