import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('chat drafts survive questions and stay local to their route', (
    tester,
  ) async {
    final sent = mockTask(tester.binding.defaultBinaryMessenger);
    final store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    fromBroker(
      SessionsMessage([
        for (final id in ['first', 'second'])
          SessionSummary(
            id: id,
            pid: 1,
            cwd: '/project',
            project: id,
            tmux: null,
            model: null,
            status: SessionStatus.idle,
            lastLine: '',
            updatedAt: 0,
          ),
      ]),
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: ChatScreen(sessionId: sid('first'), store: store),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Keep this draft');
    const draft = TextEditingValue(
      text: 'Keep this draft',
      selection: TextSelection.collapsed(offset: 5),
    );
    tester.testTextInput.updateEditingValue(draft);
    await tester.pump();

    fromBroker(
      QuestionMessage(
        'first',
        Question(
          id: 'question',
          kind: QuestionKind.confirm,
          title: 'Continue?',
          answerable: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Continue?'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    TextEditingValue editingValue() =>
        tester.widget<EditableText>(find.byType(EditableText)).controller.value;

    for (var toggle = 0; toggle < 2; toggle++) {
      await tester.tap(find.byTooltip('Write to pi instead'));
      await tester.pumpAndSettle();
      expect(editingValue(), draft);
      await tester.tap(find.text('Back to the question'));
      await tester.pumpAndSettle();
    }
    fromBroker(const QuestionClosedMessage('first', 'question'));
    await tester.pumpAndSettle();
    expect(editingValue(), draft);
    expect(
      sent.whereType<Map>().where((message) => message['t'] == 'prompt'),
      isEmpty,
    );

    navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => ChatScreen(sessionId: sid('second'), store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(editingValue().text, isEmpty);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(editingValue(), draft);

    await tester.tap(find.byTooltip('Send prompt'));
    await tester.pumpAndSettle();
    expect(editingValue().text, draft.text);
    final prompt = sent.whereType<Map>().singleWhere(
      (message) => message['t'] == 'prompt',
    );
    expect(prompt, {
      't': 'prompt',
      'sessionId': 'first',
      'text': draft.text,
      'requestId': isA<String>(),
    });
    fromBroker(
      PromptResultMessage(
        'first',
        prompt['requestId'] as String,
        PromptOutcome.accepted,
      ),
    );
    await tester.pump();
    expect(editingValue().text, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
