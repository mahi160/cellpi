import 'dart:async';

import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/screens/sessions_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:fluorine/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _CountingStore extends FluorineStore {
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

void _connection(String state) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback({'type': 'connection', 'state': state, 'host': 'mac'});
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _CountingStore store;

  setUp(() {
    const task = MethodChannel('flutter_foreground_task/methods');
    const update = MethodChannel('dev.fluorine/update');
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(task, (_) async => null);
    messenger.setMockMethodCallHandler(
      update,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    store = _CountingStore();
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(task, null);
      messenger.setMockMethodCallHandler(update, null);
    });
  });

  testWidgets('collapsed inbox dock keeps its question and draft while browsing', (
    tester,
  ) async {
    _connection('connected');
    final sessions = [_session('first'), _session('second'),
      for (var i = 0; i < 18; i++) _session('build-$i'),
    ];
    store.apply(SessionsMessage(sessions));
    store.apply(QuestionMessage('first', Question(id: 'a', kind: QuestionKind.confirm,
      title: 'Continue the first build?', answerable: true)));
    store.apply(QuestionMessage('second', Question(id: 'b', kind: QuestionKind.input,
      title: 'Name the second build', answerable: true)));
    await tester.pumpWidget(MaterialApp(home: SessionsScreen(store: store)));
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    final expandedHeight = tester.getSize(list).height;
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Preview build');
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Collapse questions'));
    await tester.pumpAndSettle();
    expect(find.text('2 pending questions'), findsOneWidget);
    expect(find.text('Name the second build'), findsNothing);
    final field = find.byType(EditableText, skipOffstage: false);
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.getSize(list).height, greaterThan(expandedHeight));
    await tester.drag(list, const Offset(0, -400));
    await tester.pumpAndSettle();
    final scroller = find.descendant(of: list, matching: find.byType(Scrollable));
    expect(tester.state<ScrollableState>(scroller).position.pixels, greaterThan(0));

    store.apply(SessionsMessage([sessions[1], sessions[0], ...sessions.skip(2)]));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Expand questions'));
    await tester.pumpAndSettle();
    expect(find.text('Name the second build'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('Preview build'), findsOneWidget);

    await tester.tap(find.byTooltip('Collapse questions'));
    await tester.pumpAndSettle();
    store.apply(const QuestionClosedMessage('second', 'b'));
    await tester.pumpAndSettle();
    expect(find.text('1 pending question'), findsOneWidget);
    await tester.tap(find.byTooltip('Expand questions'));
    await tester.pumpAndSettle();
    expect(find.text('Continue the first build?'), findsOneWidget);
    await tester.tap(find.byTooltip('Collapse questions'));
    store.apply(const QuestionClosedMessage('first', 'a'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Expand questions'), findsNothing);
    expect(find.textContaining('pending question'), findsNothing);
  });

  testWidgets('jump follows late layout without pulling a reader away', (tester) async {
    _connection('connected');
    store.apply(SessionsMessage([_session('one'), _session('two')]));
    await tester.pumpWidget(MaterialApp(home: ChatScreen(sessionId: 'one', store: store)));
    await tester.pump();
    const tail = ChatItem(id: 'stream', role: ChatRole.assistant, text: 'Streaming', ts: 0);
    store.apply(HistoryMessage('one', [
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

    store.apply(ItemMessage('two', _item('Different chat')));
    await tester.pumpAndSettle();
    expect(find.text('Jump to latest'), findsOneWidget);
    store.apply(ItemMessage('one', ChatItem(id: tail.id, role: tail.role,
      text: List.filled(18, 'The reply expanded.').join('\n\n'), ts: 0)));
    await tester.pumpAndSettle();
    expect(find.text('New activity · Jump to latest'), findsOneWidget);
    expect(scroll.pixels, 0);
    store.apply(ItemMessage('one', _item('Newest visible item')));
    await tester.pumpAndSettle();
    expect(scroll.pixels, 0);
    await tester.tap(find.text('New activity · Jump to latest'));
    await tester.pumpAndSettle();
    expect(find.text('Newest visible item').hitTestable(), findsOneWidget);
    expect(scroll.extentAfter, 0);
    expect(find.textContaining('Jump to latest'), findsNothing);

    store.apply(ItemMessage('one', _item('Following again')));
    await tester.pumpAndSettle();
    expect(find.text('Following again').hitTestable(), findsOneWidget);
    expect(scroll.extentAfter, 0);
  });

  testWidgets('updates reach only interested screens', (tester) async {
    const first = 'one';
    const second = 'two';
    _connection('connected');
    store.apply(SessionsMessage([_session(first), _session(second)]));
    final selected = ValueNotifier(1);
    final brightness = ValueNotifier(Brightness.light);
    addTearDown(selected.dispose);
    addTearDown(brightness.dispose);
    final views = [
      SessionsScreen(store: store),
      ChatScreen(sessionId: first, store: store),
      ChatScreen(sessionId: second, store: store),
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
    store.apply(
      HistoryMessage(first, List.generate(30, (i) => _item('line $i')), [], []),
    );
    store.apply(HistoryMessage(second, [], [], []));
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
    final otherChat = store.chatBuilds[second] ?? 0;
    store.apply(ItemMessage(first, _item('Followed live item')));
    await tester.pumpAndSettle();
    expect(find.text('Followed live item'), findsOneWidget);
    expect(scroll.position.extentAfter, 0);
    expect(store.browserBuilds, browser);
    expect(store.chatBuilds[second], otherChat);

    scroll.position.jumpTo(0);
    await tester.pumpAndSettle();
    store.apply(ItemMessage(first, _item('New while reading')));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, 0);
    expect(store.browserBuilds, browser);
    expect(store.chatBuilds[second], otherChat);

    final thisChat = store.chatBuilds[first];
    final withPreview = _session(first, preview: 'New preview');
    store.apply(SessionsMessage([withPreview, _session(second)]));
    await tester.pumpAndSettle();
    expect(store.browserBuilds, greaterThan(browser));
    expect(store.chatBuilds[first], thisChat);
    expect(store.chatBuilds[second], otherChat);

    final waiting = _session(second, status: SessionStatus.waiting);
    store.apply(SessionsMessage([withPreview, waiting]));
    await tester.pumpAndSettle();
    expect(store.chatBuilds[first], thisChat);
    expect(store.chatBuilds[second], greaterThan(otherChat));
    final question = Question(
      id: 'q',
      kind: QuestionKind.confirm,
      title: 'Continue in two?',
      answerable: true,
    );
    store.apply(QuestionMessage(second, question));
    await tester.pumpAndSettle();
    expect(store.chatBuilds[first], thisChat);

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

    _connection('disconnected');
    await tester.pumpAndSettle();
    expect(find.text('Connection stopped'), findsOneWidget);
    await show(2);
    expect(
      inView(2, find.text('Reconnect to load this conversation.')),
      findsOneWidget,
    );
    _connection('connected');
    await tester.pumpAndSettle();
    expect(
      inView(2, find.text('Waiting for the session list…')),
      findsOneWidget,
    );
    expect(find.text('Continue in two?'), findsNothing);
    store.apply(SessionsMessage([withPreview]));
    await tester.pumpAndSettle();
    expect(find.text('This session has ended.'), findsOneWidget);

    store.resetPairing();
    await tester.pumpAndSettle();
    expect(
      inView(2, find.text('Reconnect to load this conversation.')),
      findsOneWidget,
    );
    await show(0);
    expect(find.text('Searching for hosts…'), findsOneWidget);
    expect(find.textContaining('New preview'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(store.watchedChatCount, 0);
  });

  testWidgets('repeated route disposal releases the session observer', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    for (var i = 0; i < 3; i++) {
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => ChatScreen(sessionId: 'one', store: store),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.watchedChatCount, 1);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(store.watchedChatCount, 0);
      final builds = store.chatBuilds['one'];
      store.apply(ItemMessage('one', _item('After pop $i')));
      await tester.pumpAndSettle();
      expect(store.chatBuilds['one'], builds);
    }
  });
}
