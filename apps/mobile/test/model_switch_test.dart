import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const tasks = MethodChannel('flutter_foreground_task/methods');
  late CellPiStore store;
  late List<Map<Object?, Object?>> sent;

  void deliver(Map<String, Object?> data) {
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback(data);
    }
  }

  void broker(Map<String, Object?> message) =>
      deliver({'type': 'broker', 'message': message});

  void session(String model, String thinking) => broker({
    't': 'sessions',
    'sessions': [
      {
        'id': 'session',
        'pid': 1,
        'cwd': '/test',
        'project': 'test',
        'tmux': null,
        'model': model,
        'thinking': thinking,
        'context': {'tokens': thinking == 'off' ? null : 42000, 'window': 200000},
        'status': 'idle',
        'lastLine': '',
        'updatedAt': 0,
      },
    ],
  });

  Future<void> open(WidgetTester tester, {bool withModels = true}) async {
    sent = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(tasks, (call) async {
      if (call.method == 'sendData') {
        if (call.arguments case final Map<Object?, Object?> data) sent.add(data);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(tasks, null),
    );
    store = CellPiStore();
    addTearDown(store.dispose);
    deliver({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    session('anthropic/claude-sonnet', 'high');
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: 'session', store: store)),
    );
    await tester.pump();
    final request = sent.lastWhere((message) => message['t'] == 'open');
    broker({
      't': 'history',
      'sessionId': 'session',
      'requestId': request['requestId'],
      'items': <Object?>[],
      'questions': <Object?>[],
      'commands': <Object?>[],
      if (withModels)
        'models': [
          {
            'ref': 'anthropic/claude-sonnet',
            'name': 'Claude Sonnet',
            'levels': ['off', 'high'],
          },
          {'ref': 'openai/gpt', 'name': 'GPT', 'levels': ['off']},
        ],
    });
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Change model or thinking'));
    await tester.pumpAndSettle();
  }

  testWidgets('the header shows the model and thinking level and changes both', (tester) async {
    await open(tester);
    expect(find.text('anthropic · claude-sonnet'), findsOneWidget);
    expect(find.text('high · 42k / 200k (21%)'), findsOneWidget);

    await openSheet(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'off'));
    await tester.pumpAndSettle();
    expect(sent.last, {'t': 'configure', 'sessionId': 'session', 'thinking': 'off'});
    // Resubscribed first, so Pi's notice can reach the chat.
    expect(sent[sent.length - 2]['t'], 'open');

    await openSheet(tester);
    await tester.tap(find.text('GPT'));
    await tester.pumpAndSettle();
    expect(sent.last, {'t': 'configure', 'sessionId': 'session', 'model': 'openai/gpt'});

    // The header follows what Pi reports, not what was tapped.
    expect(find.text('anthropic · claude-sonnet'), findsOneWidget);
    expect(find.text('high · 42k / 200k (21%)'), findsOneWidget);
    session('openai/gpt', 'off');
    await tester.pumpAndSettle();
    expect(find.text('openai · gpt'), findsOneWidget);
    expect(find.text('thinking off · ? / 200k'), findsOneWidget);
    await openSheet(tester);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('the header and sheet fit a narrow screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester);
    expect(tester.takeException(), isNull);
    await openSheet(tester);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('GPT'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a session without a model list shows the model but cannot switch', (tester) async {
    await open(tester, withModels: false);
    expect(find.text('anthropic · claude-sonnet'), findsOneWidget);
    expect(find.text('high · 42k / 200k (21%)'), findsOneWidget);
    expect(find.byTooltip('Change model or thinking'), findsNothing);
  });
}
