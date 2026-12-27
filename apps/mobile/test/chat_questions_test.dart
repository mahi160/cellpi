import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('chat navigates questions, preserves identity and routes answers', (
    tester,
  ) async {
    final sent = mockTask(tester.binding.defaultBinaryMessenger);
    final store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    final view = Question(
      id: 'view',
      kind: QuestionKind.view,
      title: 'Terminal dialog',
      answerable: false,
    );
    final confirm = Question(
      id: 'confirm',
      kind: QuestionKind.confirm,
      title: 'Continue?',
      answerable: true,
    );
    final inserted = Question(
      id: 'inserted',
      kind: QuestionKind.view,
      title: 'Another terminal dialog',
      answerable: false,
    );
    fromBroker(
      SessionsMessage([
        const SessionSummary(
          id: 'session',
          pid: 1,
          cwd: '/work',
          project: 'project',
          tmux: null,
          model: null,
          status: SessionStatus.waiting,
          lastLine: '',
          updatedAt: 0,
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: sid('session'), store: store)),
    );
    await tester.pump();
    fromBroker(HistoryMessage('session', [], [view, confirm], []));
    await tester.pumpAndSettle();
    // Going to the background and back asks for history again.
    Future<void> reopen(List<Question> questions) async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
      fromBroker(HistoryMessage('session', [], questions, []));
    }
    expect(find.text('Terminal dialog'), findsOneWidget);
    expect(find.text('Answer in the terminal'), findsOneWidget);
    expect(find.text('Yes'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byTooltip('Send answer'), findsNothing);
    expect(find.text('pi is asking, 1 of 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous question'));
    await tester.pumpAndSettle();
    expect(find.text('Continue?'), findsOneWidget);
    expect(find.text('pi is asking, 2 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('Terminal dialog'), findsOneWidget);
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();

    await reopen([confirm, view]);
    await tester.pumpAndSettle();
    expect(find.text('Continue?'), findsOneWidget);
    expect(find.text('pi is asking, 1 of 2'), findsOneWidget);
    await reopen([inserted, confirm, view]);
    await tester.pumpAndSettle();
    expect(find.text('Continue?'), findsOneWidget);
    expect(find.text('pi is asking, 2 of 3'), findsOneWidget);
    await tester.tap(find.text('Yes'));
    await tester.pump();
    expect(
      sent.whereType<Map>().where((message) => message['t'] == 'answer'),
      [
        {
          't': 'answer',
          'sessionId': 'session',
          'questionId': 'confirm',
          'value': true,
        },
      ],
    );
    fromBroker(const QuestionClosedMessage('session', 'confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Terminal dialog'), findsOneWidget);
    fromBroker(const QuestionClosedMessage('session', 'view'));
    await tester.pumpAndSettle();
    expect(find.text('Another terminal dialog'), findsOneWidget);
    expect(find.byTooltip('Previous question'), findsNothing);
    expect(find.byTooltip('Next question'), findsNothing);
    expect(find.text('pi is asking'), findsOneWidget);
    fromBroker(const QuestionClosedMessage('session', 'inserted'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Write to pi instead'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
