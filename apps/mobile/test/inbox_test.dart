import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/widgets/device_segment.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _host(String id, String name, int color, {String state = 'connected'}) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback({
      'type': 'host',
      'hostId': id,
      'revision': id,
      'name': name,
      'color': color,
      'state': state,
      'host': '$id.local',
    });
  }
}

void _broker(String hostId, Map<String, Object?> message) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback({
      'type': 'broker',
      'hostId': hostId,
      'revision': hostId,
      'message': message,
    });
  }
}

void _sessions(String hostId, Map<String, String> statuses) => _broker(hostId, {
  't': 'sessions',
  'sessions': [
    for (final MapEntry(:key, :value) in statuses.entries)
      {
        'id': key,
        'pid': 1,
        'cwd': '/$key',
        'project': key,
        'tmux': null,
        'model': null,
        'status': value,
        'lastLine': '',
        'updatedAt': 0,
      },
  ],
});

void _ask(String hostId, String sessionId, String title, {String kind = 'confirm'}) =>
    _broker(hostId, {
      't': 'question',
      'sessionId': sessionId,
      'question': {'id': 'q', 'kind': kind, 'title': title, 'answerable': true},
    });

Finder heading(String text) =>
    find.descendant(of: find.byType(ListView), matching: find.text(text));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late CellPiStore store;
  late List<Object?> sent;

  setUp(() {
    const task = MethodChannel('flutter_foreground_task/methods');
    const update = MethodChannel('dev.cellpi/update');
    final messenger = binding.defaultBinaryMessenger;
    sent = [];
    messenger.setMockMethodCallHandler(task, (call) async {
      if (call.arguments case {'message': final Map<Object?, Object?> message}) {
        if (message['t'] == 'answer') sent.add(call.arguments);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      update,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    store = CellPiStore();
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(task, null);
      messenger.setMockMethodCallHandler(update, null);
    });
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: SessionsScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('sections order sessions by what they need', (tester) async {
    // Tall enough for every row to be built.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    _host('mac', 'Mac', 0);
    _sessions('mac', {
      'quiet': 'idle',
      'busy': 'working',
      'stuck': 'waiting',
      'broken': 'error',
    });
    await show(tester);
    final order = [
      for (final text in ['stuck', 'busy', 'quiet', 'broken']) top(tester, text),
    ];
    expect(order, [...order]..sort());
    expect(heading('Earlier'), findsOneWidget);
    expect(find.byType(DeviceSegment), findsNothing);

    // A disconnected host's sessions are no longer working or waiting.
    _host('mac', 'Mac', 0, state: 'retrying');
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsNWidgets(4));
    expect(heading('Needs you'), findsNothing);
    expect(heading('Working'), findsNothing);
  });

  testWidgets('the state filter shows one section and keeps typed answers', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    _host('mac', 'Mac', 0);
    _sessions('mac', {'stuck': 'waiting', 'busy': 'working', 'quiet': 'idle'});
    _ask('mac', 'stuck', 'Name the build', kind: 'input');
    await show(tester);
    await tester.enterText(find.byType(TextField), 'Preview');
    Finder chip(String label) => find.widgetWithText(FilterChip, label);

    await tester.tap(chip('Working'));
    await tester.pumpAndSettle();
    expect(find.text('busy'), findsOneWidget);
    expect(find.text('quiet'), findsNothing);
    expect(find.text('Name the build'), findsNothing);
    // The hidden question still says it is waiting.
    expect(chip('Needs you · 1'), findsOneWidget);

    await tester.tap(chip('Working'));
    await tester.pumpAndSettle();
    expect(find.text('quiet'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('a new question never moves a card, and answers go to their own', (
    tester,
  ) async {
    _host('mac', 'Mac', 0);
    _sessions('mac', {'first': 'waiting', 'second': 'waiting'});
    _ask('mac', 'second', 'Ship second?');
    await show(tester);
    final before = top(tester, 'Ship second?');

    // The newer question belongs to the session listed first.
    _ask('mac', 'first', 'Ship first?');
    await tester.pumpAndSettle();
    expect(top(tester, 'Ship second?'), before);
    expect(top(tester, 'Ship first?'), greaterThan(before));

    final yes = find.widgetWithText(FilledButton, 'Yes').first;
    final no = find.widgetWithText(FilledButton, 'No').first;
    expect(tester.getSize(yes), tester.getSize(no));
    expect(tester.widget<FilledButton>(yes).style, tester.widget<FilledButton>(no).style);
    expect(find.text('Cancel'), findsNothing);
    await tester.tap(yes);
    expect(sent.single, {
      'hostId': 'mac',
      'revision': 'mac',
      'message': containsPair('sessionId', 'second'),
    });

    _broker('mac', {'t': 'question_closed', 'sessionId': 'second', 'questionId': 'q'});
    await tester.pumpAndSettle();
    expect(find.text('Ship second?'), findsNothing);
    expect(find.text('Ship first?'), findsOneWidget);
  });

  testWidgets('an offline host\'s question waits and returns with its answer', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    _host('mac', 'mbp', 0);
    _host('linux', 'devbox', 1);
    _sessions('mac', {'phone': 'waiting'});
    _sessions('linux', {'site': 'waiting'});
    _ask('mac', 'phone', 'Name the build', kind: 'input');
    _ask('linux', 'site', 'Deploy?');
    await show(tester);
    await tester.enterText(find.byType(TextField), 'Preview');
    Finder chip(String label) => find.widgetWithText(FilterChip, label);
    expect(chip('Needs you · 2'), findsOneWidget);

    _host('mac', 'mbp', 0, state: 'retrying');
    await tester.pumpAndSettle();
    expect(find.text('Name the build'), findsNothing);
    expect(find.text('Deploy?'), findsOneWidget);
    expect(chip('Needs you · 1'), findsOneWidget);
    expect(heading('Earlier'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);

    _host('mac', 'mbp', 0);
    _sessions('mac', {'phone': 'waiting'});
    _ask('mac', 'phone', 'Name the build', kind: 'input');
    await tester.pumpAndSettle();
    expect(chip('Needs you · 2'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('the device segment filters without losing answers or counts', (
    tester,
  ) async {
    _host('mac', 'mbp', 0);
    _host('linux', 'devbox', 1);
    _sessions('mac', {'phone': 'waiting'});
    _sessions('linux', {'site': 'working'});
    _ask('mac', 'phone', 'Name the build', kind: 'input');
    await show(tester);
    await tester.enterText(find.byType(TextField), 'Preview');

    Finder segment(String name) => find.widgetWithText(TextButton, name);
    expect(
      find.descendant(of: segment('All'), matching: find.text('1')),
      findsOneWidget,
    );
    await tester.tap(segment('devbox'));
    await tester.pumpAndSettle();
    expect(find.text('Name the build'), findsNothing);
    expect(heading('Needs you'), findsNothing);
    expect(find.text('site'), findsOneWidget);
    // The hidden device still says it is waiting.
    expect(
      find.descendant(of: segment('mbp'), matching: find.text('1')),
      findsOneWidget,
    );

    await tester.tap(segment('mbp'));
    await tester.pumpAndSettle();
    expect(find.text('site'), findsNothing);
    expect(find.text('Preview'), findsOneWidget);

    // Removing the filtered host returns to All.
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'hostRemoved', 'hostId': 'mac', 'revision': 'mac'});
    }
    await tester.pumpAndSettle();
    expect(find.byType(DeviceSegment), findsNothing);
    expect(find.text('site'), findsOneWidget);
  });

  testWidgets('a typed answer survives scrolling out of view', (tester) async {
    _host('mac', 'Mac', 0);
    _sessions('mac', {
      'ask': 'waiting',
      for (var i = 0; i < 30; i++) 'build-$i': 'idle',
    });
    _ask('mac', 'ask', 'Name it', kind: 'input');
    await show(tester);
    await tester.enterText(find.byType(TextField), 'Keep me');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('Keep me'), findsOneWidget);
  });

  for (final (count, scale) in [(2, 1.0), (2, 2.0), (3, 1.0), (3, 2.0)]) {
    testWidgets('$count hosts fit without scrolling at ${scale}x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 700);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final names = [
        'Salauddins-MacBook-Pro.local',
        'devbox',
        'build-server.local',
      ].take(count).toList();
      for (final (i, name) in names.indexed) {
        _host('host$i', name, i);
        _sessions('host$i', {'ask$i': 'waiting'});
      }
      await show(tester);
      for (final name in ['All', ...names]) {
        final button = tester.getRect(find.widgetWithText(TextButton, name));
        expect(button.left, greaterThanOrEqualTo(0), reason: name);
        expect(button.right, lessThanOrEqualTo(320), reason: name);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cards and segment fit a narrow phone at twice the text size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    _host('mac', 'A very long host name for a MacBook Pro', 0);
    _host('linux', 'Another long build server name', 1);
    _host('third', 'third', 2);
    _sessions('mac', {'a-very-long-project-name-that-goes-on': 'waiting'});
    _ask('mac', 'a-very-long-project-name-that-goes-on', 'Continue?');
    await show(tester);
    expect(tester.takeException(), isNull);
  });
}
