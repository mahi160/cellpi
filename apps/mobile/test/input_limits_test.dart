import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/questionnaire_draft.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/widgets/question_panel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final emoji in [false, true]) {
    for (final kind in ['prompt', 'input', 'questionnaire']) {
      testWidgets('$kind retains over-limit input and allows correction (emoji: $emoji)', (
        tester,
      ) async {
        const channel = MethodChannel('flutter_foreground_task/methods');
        final sent = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          if (call.method == 'sendData') sent.add(call.arguments);
          return null;
        });
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
        });
        final store = CellPiStore();
        addTearDown(store.dispose);
        for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
          callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
        }
        store.apply(
          SessionsMessage([
            const SessionSummary(
              id: 'session',
              pid: 1,
              cwd: '/work',
              project: 'project',
              tmux: null,
              model: null,
              status: SessionStatus.idle,
              lastLine: '',
              updatedAt: 0,
            ),
          ]),
        );
        if (kind != 'prompt') {
          store.apply(
            QuestionMessage(
              'session',
              Question(
                id: 'question',
                kind: kind == 'input'
                    ? QuestionKind.input
                    : QuestionKind.questionnaire,
                title: 'Your answer',
                answerable: true,
                items: kind == 'input'
                    ? null
                    : [
                        QuestionnaireItem(
                          id: 'item',
                          label: 'Item',
                          prompt: 'Tell us more',
                          options: [],
                          allowOther: true,
                        ),
                      ],
              ),
            ),
          );
        }
        await tester.pumpWidget(
          MaterialApp(home: ChatScreen(sessionId: 'session', store: store)),
        );
        final limit = emoji ? '${'x' * 19998}😀' : 'x' * 20000;
        final tooLong = 'x$limit';
        await tester.enterText(find.byType(TextField), tooLong);
        await tester.pumpAndSettle();
        expect(
          tester.widget<EditableText>(find.byType(EditableText)).controller.text,
          tooLong,
        );
        expect(find.textContaining('20,000 UTF-16 units'), findsOneWidget);
        final send = kind == 'questionnaire'
            ? find.text('Submit')
            : find.byTooltip(kind == 'prompt' ? 'Send prompt' : 'Send answer');
        await tester.ensureVisible(send);
        await tester.tap(send);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        final type = kind == 'prompt' ? 'prompt' : 'answer';
        expect(
          sent.whereType<Map>().where((message) => message['t'] == type),
          isEmpty,
        );

        await tester.ensureVisible(find.byType(TextField));
        await tester.enterText(
          find.byType(TextField),
          kind == 'input' ? limit : ' $limit ',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('20,000 UTF-16 units'), findsNothing);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(
          sent.whereType<Map>().where((message) => message['t'] == type),
          [
            if (kind == 'prompt')
              {
                't': 'prompt',
                'sessionId': 'session',
                'text': limit,
                'requestId': isA<String>(),
              }
            else
              {
                't': 'answer',
                'sessionId': 'session',
                'questionId': 'question',
                'value': kind == 'input'
                    ? limit
                    : [
                        {'id': 'item', 'value': limit, 'label': limit},
                      ],
              },
          ],
        );
        await tester.pumpWidget(const SizedBox.shrink());
        // The store outlives the widget tree; stop its delivery timer.
        store.resetPairing();
      });
    }
  }

  testWidgets('oversized questionnaire presets explain why submission is blocked', (
    tester,
  ) async {
    final limit = '${'x' * 19998}😀';
    final item = QuestionnaireItem(
      id: 'item',
      label: 'Item',
      prompt: 'Choose',
      options: [
        QuestionOption(value: 'x$limit', label: 'Oversized option'),
        QuestionOption(value: limit, label: 'Valid option'),
      ],
      allowOther: false,
    );
    final question = Question(
      id: 'question',
      kind: QuestionKind.questionnaire,
      title: 'Choose a preset',
      items: [item],
      answerable: true,
    );
    final draft = QuestionnaireDraft([item]);
    addTearDown(draft.dispose);
    final sent = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuestionPanel(
            question: question,
            enabled: true,
            questionnaireDraft: (_) => draft,
            answer: (answer) => sent.add(answer.toJson()),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Oversized option'));
    await tester.pumpAndSettle();
    expect(find.textContaining('20,000 UTF-16 units'), findsOneWidget);
    await tester.tap(find.text('Submit'));
    expect(sent, isEmpty);
    await tester.tap(find.text('Valid option'));
    await tester.pumpAndSettle();
    expect(find.textContaining('20,000 UTF-16 units'), findsNothing);
    await tester.tap(find.text('Submit'));
    expect(sent, [
      [
        {'id': 'item', 'value': limit, 'label': 'Valid option'},
      ],
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('questionnaire preset labels use the same UTF-16 bound', () {
    final limit = '${'x' * 19998}😀';
    for (final (label, valid) in [(limit, true), ('x$limit', false)]) {
      final option = QuestionOption(value: 'value', label: label);
      final draft = QuestionnaireDraft([
        QuestionnaireItem(
          id: 'item',
          label: 'Item',
          prompt: 'Choose',
          options: [option],
          allowOther: false,
        ),
      ]);
      addTearDown(draft.dispose);
      draft.select(option);
      expect(draft.canAdvance, valid);
      expect(draft.limitError == null, valid);
      final answer = draft.advance();
      expect(answer != null, valid);
    }
  });
}
