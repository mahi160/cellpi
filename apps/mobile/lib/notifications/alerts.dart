import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/messages.dart';
import '../protocol/models.dart';
import 'scoped_alerts.dart';

const taskPortName = 'fluorine.task';
final _plugin = FlutterLocalNotificationsPlugin();
final scopedAlerts = ScopedAlerts(_plugin, SharedPreferencesAsync());

@visibleForTesting
bool alertsEnabled = Platform.isAndroid;

bool get canShowAlerts => alertsEnabled;

final class AlertTarget {
  const AlertTarget(this.sessionId, [this.questionId]);
  final String sessionId;
  final String? questionId;
}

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
  final target = ScopedAlertTarget.decode(response.payload);
  final value = _actionAnswer(response.actionId);
  final port = IsolateNameServer.lookupPortByName(taskPortName);
  if (target == null || value == null || port == null) return;
  if (target.questionId case final questionId?) {
    port.send({
      'type': 'quickAnswer',
      'target': target.encode(),
      'message': AnswerMessage(target.sessionId, questionId, value).toJson(),
    });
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
