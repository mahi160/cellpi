import 'package:fluorine/connection/connector.dart';
import 'package:fluorine/connection/task.dart';
import 'package:fluorine/notifications/alerts.dart';
import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  const service = MethodChannel('flutter_foreground_task/methods');
  // What Android is showing, as (id, tag).
  late List<(int, String?)> shown;
  late List<(int, String?)> cancelled;

  (int, String) alertFor(String questionId) =>
      (alertId(questionId, question: true), questionId);

  setUp(() {
    shown = [];
    cancelled = [];
    alertsEnabled = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(service, (_) async => null);
    messenger.setMockMethodCallHandler(notifications, (call) async {
      final arguments = call.arguments;
      switch (call.method) {
        case 'getActiveNotifications':
          return [
            for (final (id, tag) in shown) {'id': id, 'tag': tag},
          ];
        case 'show':
          final map = arguments as Map;
          shown.add((
            map['id'] as int,
            (map['platformSpecifics'] as Map)['tag'] as String?,
          ));
        case 'cancel':
          final map = arguments as Map;
          final alert = (map['id'] as int, map['tag'] as String?);
          cancelled.add(alert);
          shown.remove(alert);
      }
      return null;
    });
    addTearDown(() {
      alertsEnabled = false;
      messenger.setMockMethodCallHandler(service, null);
      messenger.setMockMethodCallHandler(notifications, null);
    });
  });

  Map<String, Object?> sessions(List<String> ids) => {
    't': 'sessions',
    'sessions': [
      for (final id in ids) {'id': id},
    ],
  };
  Map<String, Object?> question(String sessionId, String id) => {
    't': 'question',
    'sessionId': sessionId,
    'question': {'id': id},
  };
  Future<void> show(String? questionId) => showAlert(
    NotifyMessage(
      sessionId: 'one',
      kind: questionId == null ? NotifyKind.done : NotifyKind.waiting,
      title: 'title',
      body: 'body',
      question: questionId == null
          ? null
          : Question(
              id: questionId,
              kind: QuestionKind.confirm,
              title: 'Continue?',
              answerable: true,
            ),
    ),
  );

  testWidgets('cancels only alerts whose question is gone', (tester) async {
    final task = FluorineTask();
    Future<void> receive(List<Map<String, Object?>> messages) async {
      messages.forEach(task.forward);
      await tester.pumpAndSettle();
    }

    Future<void> replay(List<Map<String, Object?>> messages) async {
      task.publishStatus((state: BrokerState.connecting, host: null));
      task.publishStatus((state: BrokerState.connected, host: 'mac'));
      await receive([...messages, {'t': 'synced'}]);
    }

    await show(null);
    await show('closed-offline');
    await show('pending');
    final done = (alertId('one'), null);
    expect(shown, [done, alertFor('closed-offline'), alertFor('pending')]);

    task.publishStatus((state: BrokerState.connecting, host: null));
    await tester.pumpAndSettle();
    expect(cancelled, isEmpty, reason: 'a disconnect proves nothing');

    await replay([
      sessions(['one', 'two']),
      question('two', 'pending'),
    ]);
    expect(cancelled, [alertFor('closed-offline')]);

    await receive([sessions(['one', 'two'])]);
    await replay([
      sessions(['one', 'two']),
      question('two', 'pending'),
    ]);
    expect(cancelled, [alertFor('closed-offline')]);

    await receive([sessions(['one']), sessions(['one'])]);
    expect(cancelled, [alertFor('closed-offline'), alertFor('pending')]);
    expect(shown, [done]);
  });
}
