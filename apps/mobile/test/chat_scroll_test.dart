import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final long = List.generate(60, (i) => 'Paragraph $i of a long reply.').join('\n\n');
  final code = '```\n${List.generate(80, (i) => 'line $i').join('\n')}\n```';

  ChatItem item(int i, ChatRole role, String text) =>
      ChatItem(id: '$i', role: role, text: text, ts: i);

  final histories = <String, List<ChatItem>>{
    'many short messages': [
      for (var i = 0; i < 40; i++)
        item(i, i.isEven ? ChatRole.user : ChatRole.assistant, 'Message $i'),
    ],
    'one long reply': [item(0, ChatRole.assistant, long)],
    'one long code block': [item(0, ChatRole.assistant, code)],
    'one long prompt': [item(0, ChatRole.user, long)],
  };

  Future<CellPiStore> open(WidgetTester tester, List<ChatItem> items) async {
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
          status: SessionStatus.working,
          lastLine: '',
          updatedAt: 0,
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: 'session', store: store)),
    );
    await tester.pump();
    // Opening the chat asks for history again, so answer after it appears.
    store.apply(HistoryMessage('session', items, [], []));
    await tester.pumpAndSettle();
    return store;
  }

  ScrollPosition position(WidgetTester tester) =>
      tester.widget<ListView>(find.byType(ListView)).controller!.position;

  for (final MapEntry(:key, :value) in histories.entries) {
    testWidgets('a swipe scrolls up through $key', (tester) async {
      await open(tester, value);
      final before = position(tester).pixels;
      expect(before, position(tester).maxScrollExtent);
      await tester.timedDragFrom(
        tester.getCenter(find.byType(ListView)),
        const Offset(0, 300),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(position(tester).pixels, lessThan(before - 200));
    });
  }

  testWidgets('a slow swipe wins over replies that are still streaming', (
    tester,
  ) async {
    final items = histories['many short messages']!;
    final store = await open(tester, items);
    final before = position(tester).pixels;
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    await finger.moveBy(const Offset(0, 24));
    for (var step = 0; step < 20; step++) {
      await finger.moveBy(const Offset(0, 8));
      store.apply(
        ItemMessage('session', item(99, ChatRole.assistant, 'Reply ${'.' * step}')),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(position(tester).pixels, lessThan(before - 100));

    final reading = position(tester).pixels;
    store.apply(ItemMessage('session', item(100, ChatRole.assistant, 'More')));
    await tester.pumpAndSettle();
    expect(position(tester).pixels, reading);

    await tester.tap(find.textContaining('Jump to latest'));
    await tester.pumpAndSettle();
    expect(position(tester).extentAfter, 0);
  });

  testWidgets('jump to latest stops a fling', (tester) async {
    await open(tester, histories['many short messages']!);
    await tester.fling(find.byType(ListView), const Offset(0, 400), 3000);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.textContaining('Jump to latest'));
    await tester.pumpAndSettle();
    expect(position(tester).extentAfter, 0);
  });
}
