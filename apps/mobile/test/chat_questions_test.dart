import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('chat navigates questions, preserves identity and routes answers', (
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
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });
    final store = FluorineStore();
    addTearDown(store.dispose);
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    }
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
    store.apply(HistoryMessage('session', [], [view, confirm], []));
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: 'session', store: store)),
    );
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

    store.apply(HistoryMessage('session', [], [confirm, view], []));
    await tester.pumpAndSettle();
    expect(find.text('Continue?'), findsOneWidget);
    expect(find.text('pi is asking, 1 of 2'), findsOneWidget);
    store.apply(HistoryMessage('session', [], [inserted, confirm, view], []));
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
    store.apply(const QuestionClosedMessage('session', 'confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Terminal dialog'), findsOneWidget);
    store.apply(const QuestionClosedMessage('session', 'view'));
    await tester.pumpAndSettle();
    expect(find.text('Another terminal dialog'), findsOneWidget);
    expect(find.byTooltip('Previous question'), findsNothing);
    expect(find.byTooltip('Next question'), findsNothing);
    expect(find.text('pi is asking'), findsOneWidget);
    store.apply(const QuestionClosedMessage('session', 'inserted'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Write to pi instead'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
