import 'dart:async';

import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

class _CountingStore extends CellPiStore {
  final chatBuilds = <String, int>{};
  int browserBuilds = 0;

  @override
  List<ChatItem> itemsFor(String sessionId) {
    chatBuilds.update(sessionId, (count) => count + 1, ifAbsent: () => 1);
    return super.itemsFor(sessionId);
  }

  @override
  List<SessionSummary> get sessions {
    browserBuilds++;
    return super.sessions;
  }
}

SessionSummary _session(
  String id, {
  SessionStatus status = SessionStatus.idle,
  String preview = '',
}) => SessionSummary(
  id: id,
  pid: 1,
  cwd: '/work/$id',
  project: id,
  tmux: null,
  model: null,
  status: status,
  lastLine: preview,
  updatedAt: 0,
);

ChatItem _item(String id) =>
    ChatItem(id: id, role: ChatRole.notice, text: id, ts: 0);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _CountingStore store;

  setUp(() {
    const update = MethodChannel('dev.cellpi/update');
    final messenger = binding.defaultBinaryMessenger;
    mockTask(messenger);
    messenger.setMockMethodCallHandler(
      update,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    store = _CountingStore();
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(update, null);
    });
  });

  testWidgets('jump follows late layout without pulling a reader away', (tester) async {
    hostState('connected');
    fromBroker(SessionsMessage([_session('one'), _session('two')]));
    await tester.pumpWidget(MaterialApp(home: ChatScreen(sessionId: sid('one'), store: store)));
    await tester.pump();
    const tail = ChatItem(id: 'stream', role: ChatRole.assistant, text: 'Streaming', ts: 0);
    fromBroker(HistoryMessage('one', [
      for (var i = 0; i < 24; i++)
        ChatItem(id: '$i', role: ChatRole.notice,
          text: List.filled(i % 4 + 1, 'Earlier message $i').join('\n'), ts: 0),
      tail,
    ], [], []));
    await tester.pumpAndSettle();
    final scroll = tester.state<ScrollableState>(find.descendant(
      of: find.byType(ListView), matching: find.byType(Scrollable),
    ).first).position;
    expect(find.text('Streaming').hitTestable(), findsOneWidget);
    expect(scroll.extentAfter, 0);
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Jump to latest'), findsOneWidget);

    fromBroker(ItemMessage('two', _item('Different chat')));
    await tester.pumpAndSettle();
    expect(find.text('Jump to latest'), findsOneWidget);
    fromBroker(ItemMessage('one', ChatItem(id: tail.id, role: tail.role,
      text: List.filled(18, 'The reply expanded.').join('\n\n'), ts: 0)));
    await tester.pumpAndSettle();
    expect(find.text('New activity · Jump to latest'), findsOneWidget);
    expect(scroll.pixels, 0);
    fromBroker(ItemMessage('one', _item('Newest visible item')));
    await tester.pumpAndSettle();
    expect(scroll.pixels, 0);
    await tester.tap(find.text('New activity · Jump to latest'));
    await tester.pumpAndSettle();
    expect(find.text('Newest visible item').hitTestable(), findsOneWidget);
    expect(scroll.extentAfter, 0);
    expect(find.textContaining('Jump to latest'), findsNothing);

    fromBroker(ItemMessage('one', _item('Following again')));
    await tester.pumpAndSettle();
    expect(find.text('Following again').hitTestable(), findsOneWidget);
    expect(scroll.extentAfter, 0);
  });

  testWidgets('updates reach only interested screens', (tester) async {
    const first = 'one';
    const second = 'two';
    hostState('connected');
    fromBroker(SessionsMessage([_session(first), _session(second)]));
    final selected = ValueNotifier(1);
    final brightness = ValueNotifier(Brightness.light);
    addTearDown(selected.dispose);
    addTearDown(brightness.dispose);
    final views = [
      SessionsScreen(store: store),
      ChatScreen(sessionId: sid(first), store: store),
      ChatScreen(sessionId: sid(second), store: store),
    ];
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: brightness,
        builder: (_, _) => MaterialApp(
          theme: buildTheme(brightness.value),
          home: ValueListenableBuilder<int>(
            valueListenable: selected,
            builder: (_, index, _) => IndexedStack(index: index, children: views),
          ),
        ),
      ),
    );
    // The second chat asked last; then the first, whose items follow, asks again.
    await tester.pump();
    fromBroker(HistoryMessage(second, [], [], []));
    store.showChat(
      tester.state(find.byWidget(views[1], skipOffstage: false)),
      sid(first),
    );
    fromBroker(
      HistoryMessage(first, List.generate(30, (i) => _item('line $i')), [], []),
    );
    await tester.pumpAndSettle();

    Future<void> show(int index) async {
      selected.value = index;
      await tester.pumpAndSettle();
    }

    Finder inView(int index, Finder matching) =>
        find.descendant(of: find.byWidget(views[index]), matching: matching);
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: inView(1, find.byType(ListView)),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scroll.position.pixels, greaterThan(0));
    expect(scroll.position.extentAfter, 0);
    final browser = store.browserBuilds;
    final otherChat = store.chatBuilds[sid(second)] ?? 0;
    fromBroker(ItemMessage(first, _item('Followed live item')));
    await tester.pumpAndSettle();
    expect(find.text('Followed live item'), findsOneWidget);
    expect(scroll.position.extentAfter, 0);
    expect(store.browserBuilds, browser);
    expect(store.chatBuilds[sid(second)], otherChat);

    scroll.position.jumpTo(0);
    await tester.pumpAndSettle();
    fromBroker(ItemMessage(first, _item('New while reading')));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, 0);
    expect(store.browserBuilds, browser);
    expect(store.chatBuilds[sid(second)], otherChat);

    final thisChat = store.chatBuilds[sid(first)];
    final withPreview = _session(first, preview: 'New preview');
    fromBroker(SessionsMessage([withPreview, _session(second)]));
    await tester.pumpAndSettle();
    expect(store.browserBuilds, greaterThan(browser));
    expect(store.chatBuilds[sid(first)], thisChat);
    expect(store.chatBuilds[sid(second)], otherChat);

    final waiting = _session(second, status: SessionStatus.waiting);
    fromBroker(SessionsMessage([withPreview, waiting]));
    await tester.pumpAndSettle();
    expect(store.chatBuilds[sid(first)], thisChat);
    expect(store.chatBuilds[sid(second)], greaterThan(otherChat));
    final question = Question(
      id: 'q',
      kind: QuestionKind.confirm,
      title: 'Continue in two?',
      answerable: true,
    );
    fromBroker(QuestionMessage(second, question));
    await tester.pumpAndSettle();
    expect(store.chatBuilds[sid(first)], thisChat);

    await show(2);
    expect(inView(2, find.text('Continue in two?')), findsOneWidget);
    brightness.value = Brightness.dark;
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(inView(2, find.text('Needs you'))).style?.color,
      warningInk(buildTheme(Brightness.dark).colorScheme),
    );
    await show(0);
    expect(inView(0, find.text('Continue in two?')), findsOneWidget);
    expect(find.textContaining('New preview'), findsOneWidget);

    hostState('disconnected');
    await tester.pumpAndSettle();
    expect(find.text('Connection stopped'), findsOneWidget);
    await show(2);
    expect(
      inView(2, find.text('Reconnect to load this conversation.')),
      findsOneWidget,
    );
    hostState('connected');
    await tester.pumpAndSettle();
    expect(
      inView(2, find.text('Waiting for the session list…')),
      findsOneWidget,
    );
    // The cached question shows, and cannot be answered until it is replayed.
    expect(
      tester
          .widget<FilledButton>(inView(2, find.widgetWithText(FilledButton, 'Yes')))
          .onPressed,
      isNull,
    );
    fromBroker(SessionsMessage([withPreview]));
    await tester.pumpAndSettle();
    expect(find.text('This session has ended.'), findsOneWidget);

    removeHost();
    await tester.pumpAndSettle();
    expect(inView(2, find.text('This session has ended.')), findsOneWidget);
    await show(0);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.textContaining('New preview'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(store.watchedChatCount, 0);
  });

  testWidgets('repeated route disposal releases the session observer', (
    tester,
  ) async {
    hostState('connected');
    fromBroker(SessionsMessage([_session('one')]));
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    for (var i = 0; i < 3; i++) {
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => ChatScreen(sessionId: sid('one'), store: store),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.watchedChatCount, 1);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(store.watchedChatCount, 0);
      final builds = store.chatBuilds[sid('one')];
      fromBroker(
        QuestionMessage(
          'one',
          Question(
            id: 'after-pop-$i',
            kind: QuestionKind.confirm,
            title: 'After pop $i',
            answerable: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.chatBuilds[sid('one')], builds);
    }
  });
}
