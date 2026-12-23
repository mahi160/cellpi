import 'dart:collection';

import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/screens/sessions_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:fluorine/ui/session_journal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

SessionSummary session(
  String id,
  int updatedAt, {
  String? label,
  SessionStatus status = SessionStatus.idle,
}) => SessionSummary(
  id: id,
  pid: updatedAt,
  cwd: '/work/$id',
  project: id,
  tmux: label == null ? null : TmuxInfo(pane: '%$updatedAt', label: label),
  model: null,
  status: status,
  lastLine: '',
  updatedAt: updatedAt,
);

class _ObservedDirectory extends ListBase<SessionSummary> {
  _ObservedDirectory(this.source, this.onRead);
  final List<SessionSummary> source;
  final void Function() onRead;

  @override
  int get length => source.length;

  @override
  set length(int value) => throw UnsupportedError('Read-only directory');

  @override
  SessionSummary operator [](int index) {
    onRead();
    return source[index];
  }

  @override
  void operator []=(int index, SessionSummary value) =>
      throw UnsupportedError('Read-only directory');
}

class _ObservedStore extends FluorineStore {
  _ObservedDirectory? _snapshot;
  int lookups = 0;
  int sessionReads = 0;

  @override
  List<SessionSummary> get sessions {
    lookups++;
    final source = super.sessions;
    final snapshot = _snapshot;
    if (snapshot != null && identical(source, snapshot.source)) return snapshot;
    return _snapshot = _ObservedDirectory(source, () => sessionReads++);
  }
}

Question _question(String id) => Question(
  id: id,
  kind: QuestionKind.confirm,
  title: 'Question for $id',
  answerable: true,
);

void main() {
  final sessions = [
    session('not-tmux', 8),
    session('ruby-root', 6, label: 'ruby:2 dev'),
    session('fluorine', 7, label: 'fluorine:2 dev'),
    session(
      'ruby-edit',
      3,
      label: 'ruby:5 wm-ruby-edit',
      status: SessionStatus.waiting,
    ),
    session(
      'ruby-server',
      5,
      label: 'ruby:7 wm-ruby-server',
      status: SessionStatus.working,
    ),
  ];

  test('tmux siblings share a heading and everything is newest first', () {
    final journal = sessionJournal(sessions);
    expect(journal.map((entry) => entry.workspace), [null, null, 'ruby']);
    expect(
      journal.map(
        (entry) => entry.sessions.map((session) => session.id).toList(),
      ),
      [
        ['not-tmux'],
        ['fluorine'],
        ['ruby-root', 'ruby-server', 'ruby-edit'],
      ],
    );
  });

  test('equal timestamps preserve input order even when sorting is needed', () {
    final first = session('first', 9, label: 'work:2 first');
    final solo = session('solo', 9);
    final next = session('next', 9, label: 'work:4 next');
    final old = session('old', 1);
    for (final input in [
      [solo, first, next, old],
      [solo, first, old, next],
    ]) {
      expect(sessionJournal(input).map((entry) => entry.sessions), [
        [solo],
        [first, next],
        [old],
      ]);
    }
  });

  testWidgets('journal survives redraws and refreshes with the directory', (
    tester,
  ) async {
    const task = MethodChannel('flutter_foreground_task/methods');
    const update = MethodChannel('dev.fluorine/update');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(task, (_) async => null);
    messenger.setMockMethodCallHandler(
      update,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    final store = _ObservedStore();
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(task, null);
      messenger.setMockMethodCallHandler(update, null);
    });
    final solo = session('solo', 5);
    final first = session('work-a', 4, label: 'work:2 dev');
    final second = session('work-b', 3, label: 'work:3 edit');
    store.apply(SessionsMessage([solo, first, second]));
    await tester.pumpWidget(MaterialApp(home: SessionsScreen(store: store)));
    await tester.pumpAndSettle();

    Finder row(String label) =>
        find.descendant(of: find.byType(ListView), matching: find.text(label));
    final workspace = row('work');
    expect(
      tester.getTopLeft(row('solo')).dy,
      lessThan(tester.getTopLeft(workspace).dy),
    );
    await tester.tap(workspace);
    await tester.pumpAndSettle();
    expect(row(first.id), findsNothing);

    final reads = store.sessionReads;
    final lookups = store.lookups;
    store.apply(QuestionMessage(solo.id, _question(solo.id)));
    store.apply(QuestionMessage(second.id, _question(second.id)));
    await tester.pumpAndSettle();
    expect(find.text('Question for solo'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(store.lookups, greaterThan(lookups));
    expect(store.sessionReads, reads);

    final newest = session(second.id, 9, label: 'work:3 edit');
    store.apply(SessionsMessage([newest, solo, first]));
    await tester.pumpAndSettle();
    expect(store.sessionReads, greaterThan(reads));
    expect(
      tester.getTopLeft(workspace).dy,
      lessThan(tester.getTopLeft(row('solo')).dy),
    );
    expect(row(first.id), findsNothing);
    expect(find.text('Question for solo'), findsOneWidget);
    expect(find.text('2 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('Question for work-b'), findsOneWidget);

    final moved = session(second.id, 9, label: 'other:3 edit');
    store.apply(SessionsMessage([moved, solo, first]));
    await tester.pumpAndSettle();
    expect(workspace, findsNothing);
    expect(row(first.id), findsOneWidget);
    expect(find.text('Question for work-b'), findsOneWidget);
    store.apply(SessionsMessage([solo, first]));
    await tester.pumpAndSettle();
    expect(row(second.id), findsNothing);
    expect(find.text('Question for solo'), findsOneWidget);

    store.resetPairing();
    await tester.pumpAndSettle();
    expect(row('solo'), findsNothing);
    expect(find.text('Question for solo'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('age ticks leave the directory alone', (tester) async {
    const task = MethodChannel('flutter_foreground_task/methods');
    const update = MethodChannel('dev.fluorine/update');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(task, (_) async => null);
    messenger.setMockMethodCallHandler(
      update,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    final store = _ObservedStore();
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(task, null);
      messenger.setMockMethodCallHandler(update, null);
    });
    var clockReads = 0;
    DateTime clock() {
      clockReads++;
      return tester.binding.clock.now();
    }

    final start = clock();
    int past(Duration duration) =>
        start.subtract(duration).millisecondsSinceEpoch;
    store.apply(
      SessionsMessage([
        session('future', past(const Duration(hours: -1))),
        session('minute', past(const Duration(seconds: 50))),
        session('hour', past(const Duration(minutes: 59, seconds: 50))),
        session('day', past(const Duration(hours: 23, minutes: 59, seconds: 50))),
      ]),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(home: SessionsScreen(store: store, now: clock)),
    );
    await tester.pumpAndSettle();
    expect(find.text('now'), findsNWidgets(2));
    expect(find.text('59m ago'), findsOneWidget);
    expect(find.text('23h ago'), findsOneWidget);
    final lookups = store.lookups;
    final beforeTick = clockReads;

    await tester.pump(const Duration(seconds: 15));
    expect(clockReads, beforeTick + 1);
    expect(find.text('now'), findsOneWidget);
    expect(find.text('1m ago'), findsOneWidget);
    expect(find.text('1h ago'), findsOneWidget);
    expect(find.text('1d ago'), findsOneWidget);
    expect(store.lookups, lookups);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    final hiddenReads = clockReads;
    await tester.pump(const Duration(minutes: 2));
    expect(clockReads, hiddenReads);
    expect(find.text('1m ago'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('3m ago'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    final disposedReads = clockReads;
    await tester.pump(const Duration(minutes: 1));
    expect(clockReads, disposedReads);
  });
}
