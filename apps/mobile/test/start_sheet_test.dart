import 'package:cellpi/connection/host_session.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _deliver(Map<String, Object?> data) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback(data);
  }
}

void _broker(Map<String, Object?> message) => _deliver({
  'type': 'broker',
  'hostId': 'box',
  'revision': 'box',
  'message': message,
});

void main() {
  testWidgets('searches folders, starts pi and opens its chat', (tester) async {
    const tasks = MethodChannel('flutter_foreground_task/methods');
    final sent = <Map<Object?, Object?>>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(tasks, (call) async {
      if (call.method == 'sendData') {
        if (call.arguments case {'message': final Map<Object?, Object?> data}) {
          sent.add(data);
        }
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(tasks, null));
    final store = CellPiStore();
    addTearDown(store.dispose);
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: SessionsScreen(store: store, checkRelease: () async => null),
        onGenerateRoute: (settings) {
          if (settings.name != ChatScreen.route) return null;
          opened = settings.arguments as String?;
          return MaterialPageRoute<void>(builder: (_) => const SizedBox());
        },
      ),
    );
    _deliver({
      'type': 'host',
      'hostId': 'box',
      'revision': 'box',
      'name': 'box',
      'color': 0,
      'state': 'connected',
      'host': 'box.local',
    });
    _broker({'t': 'sessions', 'sessions': <Object?>[]});
    await tester.pump();
    expect(find.byTooltip('Start pi'), findsNothing);

    _broker({'t': 'sessions', 'sessions': <Object?>[], 'canStart': true});
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Start pi'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), 'cell');
    await tester.pump(const Duration(milliseconds: 200));
    expect(sent.last['query'], 'cell');
    _broker({
      't': 'folders_result',
      'requestId': sent.last['requestId'],
      'folders': ['~/cellpi'],
    });
    await tester.pump();

    await tester.tap(find.text('~/cellpi'));
    await tester.pump();
    expect(sent.last['path'], '~/cellpi');
    _broker({
      't': 'start_result',
      'requestId': sent.last['requestId'],
      'error': 'tmux could not open the folder.',
    });
    await tester.pump();
    expect(find.text('tmux could not open the folder.'), findsOneWidget);

    Future<void> needTrust() async {
      await tester.tap(find.text('~/cellpi'));
      await tester.pump();
      expect(sent.last['trust'], isNull);
      _broker({
        't': 'start_result',
        'requestId': sent.last['requestId'],
        'needsTrust': true,
        'error': 'Update the CellPi app to start pi in a new folder.',
      });
      // The progress bar behind the dialog never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Trust this folder?'), findsOneWidget);
    }

    await needTrust();
    final before = sent.length;
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sent.length, before);

    await needTrust();
    await tester.tap(find.text('Trust and start'));
    await tester.pump();
    expect(sent.last['trust'], true);
    _broker({
      't': 'start_result',
      'requestId': sent.last['requestId'],
      'sessionId': 'new',
    });
    await tester.pumpAndSettle();
    expect(opened, localSessionId('box', 'new'));
    // The superseded first search is never answered; let it time out.
    await tester.pump(const Duration(seconds: 10));
  });
}
