import 'dart:async';

import 'package:fluorine/protocol/json.dart';
import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/screens/sessions_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('only the top foreground chat opens and refreshes', (
    tester,
  ) async {
    const taskChannel = MethodChannel('flutter_foreground_task/methods');
    const updateChannel = MethodChannel('dev.fluorine/update');
    final sent = <JsonMap>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(taskChannel, (call) async {
      if (call.arguments case final Map<Object?, Object?> args
          when call.method == 'sendData') {
        sent.add({
          for (final entry in args.entries)
            if (entry.key case final String key) key: entry.value,
        });
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      updateChannel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    final store = FluorineStore();
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(taskChannel, null);
      messenger.setMockMethodCallHandler(updateChannel, null);
    });

    void receive(JsonMap data) {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback(data);
      }
    }

    void connection(String state) =>
        receive({'type': 'connection', 'state': state, 'host': 'mac'});
    void broker(JsonMap message) =>
        receive({'type': 'broker', 'message': message});
    void directory() => broker({
      't': 'sessions',
      'visibleChat': true,
      'sessions': [
        for (final id in ['one', 'two'])
          {
            'id': id,
            'pid': 1,
            'cwd': '/work/$id',
            'project': id,
            'tmux': null,
            'model': null,
            'status': 'idle',
            'lastLine': '',
            'updatedAt': 0,
          },
      ],
    });
    JsonMap item(String text) => {
      'id': text,
      'role': 'notice',
      'text': text,
      'ts': 0,
    };
    void history(String sessionId, String requestId, String text) => broker({
      't': 'history',
      'sessionId': sessionId,
      'requestId': requestId,
      'items': [item(text)],
      'questions': [],
      'commands': [],
    });
    void live(String sessionId, String text) =>
        broker({'t': 'item', 'sessionId': sessionId, 'item': item(text)});
    String latestOpen(String id) {
      final message = sent.last;
      expect(message, containsPair('t', 'open'));
      expect(message, containsPair('sessionId', id));
      return message.read<String>('requestId');
    }

    Iterable<Object?> actionsSince(int index) =>
        sent.skip(index).map((message) => message['t']);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    connection('connected');
    directory();
    await tester.pumpWidget(MaterialApp(home: SessionsScreen(store: store)));
    await tester.pumpAndSettle();
    expect(sent.where((message) => message['t'] == 'open'), isEmpty);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    void push(String id) => unawaited(
      navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => ChatScreen(sessionId: id, store: store),
        ),
      ),
    );

    push('one');
    await tester.pumpAndSettle();
    final first = latestOpen('one');
    var since = sent.length;
    push('two');
    await tester.pumpAndSettle();
    final second = latestOpen('two');
    expect(actionsSince(since), ['close', 'open']);
    since = sent.length;
    navigator.pop();
    await tester.pumpAndSettle();
    final back = latestOpen('one');
    expect(back, isNot(first));
    expect(actionsSince(since), ['close', 'open']);

    history('two', second, 'Popped chat reply');
    history('one', first, 'Stale first reply');
    await tester.pump();
    expect(find.text('Loading conversation…'), findsOneWidget);
    expect(store.itemsFor('two'), isEmpty);
    history('one', back, 'Intervening history');
    live('one', 'Fresh live item');
    live('two', 'Wrong chat item');
    await tester.pumpAndSettle();
    expect(find.text('Intervening history'), findsOneWidget);
    expect(find.text('Fresh live item'), findsOneWidget);
    expect(store.itemsFor('two'), isEmpty);

    since = sent.length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(actionsSince(since), isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(actionsSince(since), ['close']);
    live('one', 'Late background item');
    expect(store.itemsFor('one').map((entry) => entry.text), [
      'Intervening history',
      'Fresh live item',
    ]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final foreground = latestOpen('one');
    expect(foreground, isNot(back));
    expect(actionsSince(since), ['close', 'open']);

    since = sent.length;
    connection('retrying');
    connection('connected');
    await tester.pump();
    expect(actionsSince(since), isEmpty);
    directory();
    await tester.pump();
    final reconnected = latestOpen('one');
    expect(reconnected, isNot(foreground));
    expect(actionsSince(since), ['open']);

    since = sent.length;
    navigator.pop();
    await tester.pumpAndSettle();
    expect(actionsSince(since), ['close']);
    history('one', reconnected, 'Late reply with no chat');
    broker({
      't': 'question',
      'sessionId': 'two',
      'question': {
        'id': 'q',
        'kind': 'confirm',
        'title': 'Global question',
        'answerable': true,
      },
    });
    await tester.pumpAndSettle();
    expect(find.text('Global question'), findsOneWidget);
    expect(
      store.itemsFor('one').map((entry) => entry.text),
      isNot(contains('Late reply with no chat')),
    );
    expect(actionsSince(since), ['close']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
