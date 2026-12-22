import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('flutter_foreground_task/methods');
  const closed = 'The question from that notification has closed.';
  Question confirm(String id) => Question(
    id: id,
    kind: QuestionKind.confirm,
    title: 'Question $id',
    answerable: true,
  );
  final session = SessionSummary.fromJson({
    'id': 'session',
    'pid': 1,
    'cwd': '/project',
    'project': 'project',
    'tmux': null,
    'model': null,
    'status': 'waiting',
    'lastLine': '',
    'updatedAt': 0,
  });

  late FluorineStore store;
  late List<Map<Object?, Object?>> sent;

  void receive(Map<String, Object?> data) {
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback(data);
    }
  }

  Future<void> openChat(WidgetTester tester, String? questionId) async {
    sent = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'sendData' && call.arguments is Map) {
        sent.add(call.arguments as Map);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    store = FluorineStore();
    addTearDown(store.dispose);
    receive({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    store.apply(SessionsMessage([session]));
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          sessionId: 'session',
          questionId: questionId,
          store: store,
        ),
      ),
    );
  }

  Future<void> loadHistory(WidgetTester tester, List<Question> questions) async {
    final request = sent.lastWhere((message) => message['t'] == 'open');
    store.apply(
      HistoryMessage(
        'session',
        [],
        questions,
        [],
        requestId: request['requestId'] as String,
      ),
    );
    await tester.pump();
  }

  testWidgets('selects the notified question, showing no other while loading', (
    tester,
  ) async {
    await openChat(tester, 'second');
    store.apply(QuestionMessage('session', confirm('first')));
    await tester.pump();
    expect(find.text('Question first'), findsNothing);
    expect(find.text(closed), findsNothing);

    await loadHistory(tester, [confirm('first'), confirm('second')]);
    expect(find.text('Question second'), findsOneWidget);
    expect(find.text('pi is asking, 2 of 2'), findsOneWidget);
    expect(find.text(closed), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('says so when the notified question has closed', (tester) async {
    await openChat(tester, 'gone');
    await loadHistory(tester, [confirm('first')]);
    expect(find.text(closed), findsOneWidget);
    expect(find.text('Question first'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an alert without a question opens the first one', (
    tester,
  ) async {
    await openChat(tester, null);
    await loadHistory(tester, [confirm('first'), confirm('second')]);
    expect(find.text('Question first'), findsOneWidget);
    expect(find.text(closed), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
