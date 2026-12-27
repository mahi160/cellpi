import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  const unconfirmed =
      "Couldn't confirm that Pi got this. Check the chat before sending again.";
  late CellPiStore store;
  late List<Map<Object?, Object?>> sent;
  List<Map<Object?, Object?>> prompts() =>
      sent.where((message) => message['t'] == 'prompt').toList();

  Future<void> open(WidgetTester tester) async {
    sent = mockTask(tester.binding.defaultBinaryMessenger);
    store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    broker({
        't': 'sessions',
        'sessions': [
          {
            'id': 'session',
            'pid': 1,
            'cwd': '/test',
            'project': 'test',
            'tmux': null,
            'model': null,
            'status': 'idle',
            'lastLine': '',
            'updatedAt': 0,
          },
        ],
    });
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: sid('session'), store: store)),
    );
    await tester.pump();
  }

  String field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byTooltip('Send prompt'));
    await tester.pump();
  }

  Future<void> reply(
    WidgetTester tester,
    PromptOutcome outcome, {
    String? error,
    Object? requestId,
  }) async {
    broker({
        't': 'prompt_result',
        'sessionId': 'session',
        'requestId': requestId ?? prompts().last['requestId'],
        'outcome': outcome.name,
        'error': ?error,
    });
    await tester.pump();
  }

  testWidgets('keeps the text until accepted and sends once per tap', (
    tester,
  ) async {
    await open(tester);
    await send(tester, 'first');
    expect(field(tester), 'first');
    expect(find.text('Sending…'), findsOneWidget);
    await tester.tap(find.byTooltip('Send prompt'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(prompts(), hasLength(1));

    await reply(tester, PromptOutcome.accepted);
    expect(field(tester), isEmpty);
    expect(find.text('Sending…'), findsNothing);
  });

  testWidgets('never overwrites edits made while sending', (tester) async {
    await open(tester);
    await send(tester, 'first');
    await tester.enterText(find.byType(TextField), 'first and more');
    await reply(tester, PromptOutcome.accepted);
    expect(field(tester), 'first and more');
    expect(prompts(), hasLength(1));
  });

  testWidgets('tells a rejection from a lost reply and ignores late ones', (
    tester,
  ) async {
    await open(tester);
    await send(tester, 'first');
    await reply(tester, PromptOutcome.rejected, error: 'Pi is busy.');
    expect(field(tester), 'first');
    expect(find.text('Pi is busy.'), findsOneWidget);

    await tester.tap(find.byTooltip('Send prompt'));
    await tester.pump(const Duration(seconds: 10));
    expect(field(tester), 'first');
    expect(find.text(unconfirmed), findsOneWidget);
    await reply(tester, PromptOutcome.accepted);
    expect(field(tester), 'first');
    expect(prompts(), hasLength(2));
  });

  testWidgets('a lost connection leaves the draft for another try', (
    tester,
  ) async {
    await open(tester);
    await send(tester, 'first');
    final lost = prompts().last['requestId'];
    hostState('retrying');
    await tester.pump();
    expect(field(tester), 'first');
    expect(find.text(unconfirmed), findsOneWidget);

    hostState('connected');
    await tester.pump();
    expect(prompts(), hasLength(1));
    await reply(tester, PromptOutcome.accepted, requestId: lost);
    expect(field(tester), 'first');
  });

  testWidgets('leaving the chat keeps the draft and its result', (
    tester,
  ) async {
    await open(tester);
    await send(tester, 'first');
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await reply(tester, PromptOutcome.rejected, error: 'Pi is busy.');
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: sid('session'), store: store)),
    );
    await tester.pump();
    expect(field(tester), 'first');
    expect(find.text('Pi is busy.'), findsOneWidget);
  });
}
