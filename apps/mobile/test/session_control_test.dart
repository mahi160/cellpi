import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  late CellPiStore store;
  late List<Map<Object?, Object?>> messages;
  List<String> sent() => [
    for (final message in messages)
      if (message case {'t': final String t, 'sessionId': final String id}
          when t == 'new_session' || t == 'end_session')
        '$t $id',
  ];

  void sessions(List<String> ids, {String status = 'idle', bool control = true}) =>
      broker({
          't': 'sessions',
          'sessions': [
            for (final id in ids)
              {
                'id': id,
                'pid': 7,
                'cwd': '/test',
                'project': id,
                'tmux': null,
                'model': null,
                if (control) 'control': true,
                'status': status,
                'lastLine': '',
                'updatedAt': 0,
              },
          ],
      });

  Future<void> open(
    WidgetTester tester, {
    String status = 'idle',
    bool control = true,
  }) async {
    messages = mockTask(tester.binding.defaultBinaryMessenger);
    store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    sessions(['old'], status: status, control: control);
    await tester.pumpWidget(
      MaterialApp(
        home: const Text('inbox'),
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ChatScreen(
            sessionId: settings.arguments! as String,
            store: store,
          ),
        ),
      ),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed(
      ChatScreen.route,
      arguments: sid('old'),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip('Session options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a new session moves the chat to it', (tester) async {
    await open(tester);
    await choose(tester, 'New session');
    expect(sent(), ['new_session old']);

    sessions([]);
    await tester.pump();
    expect(find.text('Starting a new session…'), findsOneWidget);
    sessions(['fresh']);
    await tester.pumpAndSettle();
    expect(find.text('fresh'), findsOneWidget);
    expect(find.text('Starting a new session…'), findsNothing);
  });

  testWidgets('a new session that never appears is reported', (tester) async {
    await open(tester);
    await choose(tester, 'New session');
    await tester.pump(const Duration(seconds: 10));
    expect(find.text("Couldn't start a new session."), findsOneWidget);
  });

  testWidgets('closing and replacing a working session ask first', (tester) async {
    await open(tester, status: 'working');
    for (final item in ['New session', 'Close session']) {
      await choose(tester, item);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
    expect(sent(), isEmpty);

    await choose(tester, 'Close session');
    await tester.tap(find.widgetWithText(FilledButton, 'Close session'));
    await tester.pumpAndSettle();
    expect(sent(), ['end_session old']);
    expect(find.text('inbox'), findsOneWidget);
  });

  testWidgets('a session without control offers neither', (tester) async {
    await open(tester, control: false);
    expect(find.byTooltip('Session options'), findsNothing);
  });
}
