import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluorine/notifications/alerts.dart';
import 'package:fluorine/notifications/scoped_alerts.dart';

void main() {
  final payload = const ScopedAlertTarget('host', 'revision', 'session', 'question').encode();
  final response = NotificationResponse(
    notificationResponseType:
        NotificationResponseType.selectedNotificationAction,
    actionId: 'confirm:yes',
    payload: payload,
  );

  test('a quick answer is ignored when the service port is absent', () {
    expect(IsolateNameServer.lookupPortByName(taskPortName), isNull);
    expect(() => handleQuickAnswer(response), returnsNormally);
  });

  test(
    'a quick answer reaches the running service as an answer message',
    () async {
      final port = ReceivePort();
      addTearDown(port.close);
      expect(
        IsolateNameServer.registerPortWithName(port.sendPort, taskPortName),
        isTrue,
      );
      addTearDown(() => IsolateNameServer.removePortNameMapping(taskPortName));

      handleQuickAnswer(const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        actionId: 'confirm:no',
        payload: '{"sessionId":"session","questionId":"question"}',
      ));
      handleQuickAnswer(response);

      expect(await port.first.timeout(const Duration(seconds: 1)), {
        'type': 'quickAnswer',
        'target': payload,
        'message': {
          't': 'answer',
          'sessionId': 'session',
          'questionId': 'question',
          'value': true,
        },
      });
    },
  );
}
