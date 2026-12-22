import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../protocol/json.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';

const taskPortName = 'fluorine.task';
final _plugin = FlutterLocalNotificationsPlugin();

/// Tests turn this on to drive the Android plugin on the host.
@visibleForTesting
bool alertsEnabled = Platform.isAndroid;

final class AlertTarget {
  const AlertTarget(this.sessionId, [this.questionId]);
  final String sessionId;
  final String? questionId;

  String encode() => jsonEncode({
    'sessionId': sessionId,
    if (questionId != null) 'questionId': questionId,
  });

  static AlertTarget? decode(String? payload) {
    if (payload == null) return null;
    try {
      final map = jsonObject(jsonDecode(payload));
      final id = map.read<String>('sessionId');
      return id.isEmpty
          ? null
          : AlertTarget(id, map.readOptional<String>('questionId'));
    } on FormatException {
      return null;
    }
  }
}

int alertId(String id, {bool question = false}) {
  // Keep IDs identical across the service and UI engines, and across restarts.
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode('${question ? 'q' : 's'}:$id')) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

String _selectionAction(String option) =>
    'select:${base64UrlEncode(utf8.encode(option))}';

AnswerValue? _actionAnswer(String? id) {
  if (id == 'confirm:yes') return const AnswerBool(true);
  if (id == 'confirm:no') return const AnswerBool(false);
  if (id == null || !id.startsWith('select:')) return null;
  try {
    return AnswerText(
      utf8.decode(base64Url.decode(id.substring('select:'.length))),
    );
  } on FormatException {
    return null;
  }
}

@pragma('vm:entry-point')
void handleQuickAnswer(NotificationResponse response) {
  final target = AlertTarget.decode(response.payload);
  final value = _actionAnswer(response.actionId);
  final port = IsolateNameServer.lookupPortByName(taskPortName);
  if (target == null || value == null || port == null) return;
  if (target.questionId case final questionId?) {
    port.send(AnswerMessage(target.sessionId, questionId, value).toJson());
  }
}

Future<NotificationResponse?> initializeAlerts({
  void Function(NotificationResponse)? onResponse,
}) async {
  if (!alertsEnabled) return null;
  try {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_fluorine_alert'),
      ),
      onDidReceiveNotificationResponse: onResponse,
      onDidReceiveBackgroundNotificationResponse: handleQuickAnswer,
    );
    if (onResponse != null) {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        return launch?.notificationResponse;
      }
    }
  } on PlatformException {
    return null;
  }
  return null;
}

Future<void> showAlert(NotifyMessage message) async {
  final question = message.question;
  final target = AlertTarget(message.sessionId, question?.id);
  final options = question?.options;
  final actions = question?.answerable != true
      ? const <AndroidNotificationAction>[]
      : switch (question?.kind) {
          QuestionKind.confirm => const [
            AndroidNotificationAction(
              'confirm:yes',
              'Yes',
              cancelNotification: false,
            ),
            AndroidNotificationAction(
              'confirm:no',
              'No',
              cancelNotification: false,
            ),
          ],
          QuestionKind.select when options != null && options.length <= 3 => [
            for (final option in options)
              AndroidNotificationAction(
                _selectionAction(option),
                option,
                cancelNotification: false,
              ),
          ],
          _ => const <AndroidNotificationAction>[],
        };
  try {
    await _plugin.show(
      id: alertId(
        question?.id ?? message.sessionId,
        question: question != null,
      ),
      title: message.title,
      body: message.body,
      payload: target.encode(),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'alerts',
          'Pi session alerts',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          tag: question?.id, // Lets a listing of active alerts name the question.
          actions: actions, // Only the broker can confirm that an answer closed the question.
        ),
      ),
    );
  } on PlatformException {
    // Notifications are optional; the socket must stay connected.
  }
}

Future<void> cancelAllAlerts() async {
  if (!alertsEnabled) return;
  try {
    await _plugin.cancelAll();
  } on PlatformException {
    // Stale alerts open an ended session, so this is safe to skip.
  }
}

Future<void> cancelAlert(String id, {bool question = false}) async {
  if (!alertsEnabled) return;
  try {
    await _plugin.cancel(
      id: alertId(id, question: question),
      tag: question ? id : null,
    );
  } on PlatformException {
    // The notification may already have been removed by Android.
  }
}

/// Cancels question alerts whose question is not in [pending].
Future<void> cancelStaleAlerts(Set<String> pending) async {
  if (!alertsEnabled) return;
  try {
    for (final alert in await _plugin.getActiveNotifications()) {
      // Only question alerts are tagged.
      if (alert case ActiveNotification(:final id?, :final tag?)
          when !pending.contains(tag)) {
        await _plugin.cancel(id: id, tag: tag);
      }
    }
  } on PlatformException {
    // A stale alert opens a chat that says the question has closed.
  }
}
