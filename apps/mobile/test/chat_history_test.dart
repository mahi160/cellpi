import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('chat retries history and ignores stale results', (tester) async {
    const channel = MethodChannel('flutter_foreground_task/methods');
    final requests = <String>[];
    var closeRequests = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sendData') return null;
      if (call.arguments case {'t': 'open', 'requestId': final String id}) {
        requests.add(id);
      }
      if (call.arguments case {'t': 'close'}) closeRequests++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = FluorineStore();
    addTearDown(store.dispose);

    void receive(Map<String, Object?> data) {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback(data);
      }
    }

    void connection(String state) =>
        receive({'type': 'connection', 'state': state, 'host': 'mac'});
    void broker(Map<String, Object?> message) =>
        receive({'type': 'broker', 'message': message});
    void directory({bool live = true}) => broker({
      't': 'sessions',
      'sessions': [
        if (live)
          {
            'id': 'one',
            'pid': 1,
            'cwd': '/one',
            'project': 'one',
            'tmux': null,
            'model': null,
            'status': 'idle',
            'lastLine': '',
            'updatedAt': 0,
          },
      ],
    });
    Map<String, Object?> item(String text) => {
      'id': 'item',
      'role': 'assistant',
      'text': text,
      'ts': 1,
    };
    void history(String requestId, {String? text}) => broker({
      't': 'history',
      'sessionId': 'one',
      'requestId': requestId,
      'items': [if (text != null) item(text)],
      'questions': [],
      'commands': [],
    });

    connection('connected');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(sessionId: 'one', store: store),
      ),
    );
    expect(find.text('Waiting for the session list…'), findsOneWidget);
    expect(requests, isEmpty);

    directory();
    await tester.pump();
    final first = requests.single;
    expect(find.text('Loading conversation…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Could not load this conversation.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    final retry = requests.last;
    expect(retry, isNot(first));
    history(first, text: 'Stale history');
    await tester.pump();
    expect(find.text('Loading conversation…'), findsOneWidget);
    history(retry);
    await tester.pump();
    expect(find.text('Send a message to pi to start.'), findsOneWidget);
    broker({'t': 'item', 'sessionId': 'one', 'item': item('Live item')});
    await tester.pump();
    expect(find.text('Live item'), findsOneWidget);

    connection('connecting');
    connection('connected');
    await tester.pump();
    expect(find.text('Waiting for the session list…'), findsOneWidget);
    directory();
    await tester.pump();
    final reopened = requests.last;
    expect(reopened, isNot(retry));
    history(retry, text: 'Old connection');
    await tester.pump();
    expect(find.text('Loading conversation…'), findsOneWidget);

    broker({'t': 'history_error', 'sessionId': 'one', 'requestId': reopened});
    await tester.pump();
    expect(find.text('Could not load this conversation.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    final removed = requests.last;
    expect(removed, isNot(reopened));

    directory(live: false);
    history(removed, text: 'Removed session');
    await tester.pump();
    expect(find.text('This session has ended.'), findsOneWidget);
    expect(store.itemsFor('one'), isEmpty);
    expect(find.text('Retry'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(closeRequests, 0);
  });
}
