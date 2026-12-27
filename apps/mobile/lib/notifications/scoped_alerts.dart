import 'dart:async';
import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/input_limits.dart';
import '../protocol/json.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';

final class ScopedAlertTarget {
  const ScopedAlertTarget(
    this.hostId,
    this.pairingRevision,
    this.sessionId, [
    this.questionId,
  ]);

  final String hostId;
  final String pairingRevision;
  final String sessionId;
  final String? questionId;

  String encode() => jsonEncode({
    'type': 'cellpi.scoped-alert.v1',
    'hostId': hostId,
    'pairingRevision': pairingRevision,
    'sessionId': sessionId,
    if (questionId != null) 'questionId': questionId,
  });

  static ScopedAlertTarget? decode(String? payload) {
    if (payload == null) return null;
    try {
      final map = jsonObject(jsonDecode(payload));
      if (map.read<String>('type') != 'cellpi.scoped-alert.v1') return null;
      final host = map.read<String>('hostId');
      final revision = map.read<String>('pairingRevision');
      final session = map.read<String>('sessionId');
      final question = map.readOptional<String>('questionId');
      if (host.isEmpty ||
          revision.isEmpty ||
          session.isEmpty ||
          question == '') {
        return null;
      }
      return ScopedAlertTarget(host, revision, session, question);
    } on FormatException {
      return null;
    }
  }
}

final class ScopedAlerts {
  ScopedAlerts(this._plugin, this._preferences);

  final FlutterLocalNotificationsPlugin _plugin;
  final SharedPreferencesAsync _preferences;
  static Future<void> _pending = Future.value();
  static const _migrationKey = 'scopedAlerts.migrated.v1';
  static const _lastIdKey = 'scopedAlerts.lastId.v1';
  static const _maxId = 0x0fffffff;

  Future<void> _serialize(Future<void> Function() operation) {
    final next = _pending.then((_) async {
      try {
        await operation();
      } catch (_) {
        return;
      }
    });
    _pending = next;
    return next;
  }

  Future<void> _migrate() async {
    if (await _preferences.getBool(_migrationKey) == true) return;
    for (final alert in await _plugin.getActiveNotifications()) {
      if (alert.channelId == 'alerts' &&
          ScopedAlertTarget.decode(alert.tag) == null) {
        if (alert.id == null) throw StateError('Missing notification ID');
        await _plugin.cancel(id: alert.id!, tag: alert.tag);
      }
    }
    await _preferences.setBool(_migrationKey, true);
  }

  Future<void> initialize() => _serialize(_migrate);

  Future<void> show(
    NotifyMessage message,
    ScopedAlertTarget target, {
    required String hostName,
  }) => _serialize(() async {
    await _migrate();
    final tag = target.encode();
    if (ScopedAlertTarget.decode(tag) == null ||
        message.sessionId != target.sessionId ||
        message.question?.id != target.questionId) {
      return;
    }
    final active = await _plugin.getActiveNotifications();
    int? id;
    for (final alert in active) {
      if (alert.channelId == 'alerts' && alert.tag == tag && alert.id != null) {
        id = alert.id;
        break;
      }
    }
    if (id == null) {
      final last = await _preferences.getInt(_lastIdKey) ?? 0;
      if (last < 0 || last >= _maxId) return;
      id = last + 1;
      await _preferences.setInt(_lastIdKey, id);
    }
    final question = message.question;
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
                if (textLimitError(option) == null)
                  AndroidNotificationAction(
                    'select:${base64UrlEncode(utf8.encode(option))}',
                    option,
                    cancelNotification: false,
                  ),
            ],
            _ => const <AndroidNotificationAction>[],
          };
    await _plugin.show(
      id: id,
      title: message.title,
      body: '$hostName · ${message.body}',
      payload: tag,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'alerts',
          'Pi session alerts',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          tag: tag,
          actions: actions,
        ),
      ),
    );
  });

  Future<void> cancel(ScopedAlertTarget target) => _serialize(() async {
    await _migrate();
    await _cancelWhere((candidate) => candidate.encode() == target.encode());
  });

  Future<void> cancelQuestion(ScopedAlertTarget target) =>
      target.questionId == null ? Future.value() : cancel(target);

  Future<void> reconcileQuestions(
    String hostId,
    String pairingRevision,
    Set<(String, String)> pending,
  ) => _serialize(() async {
    await _migrate();
    await _cancelWhere(
      (target) =>
          target.hostId == hostId &&
          target.pairingRevision == pairingRevision &&
          target.questionId != null &&
          !pending.contains((target.sessionId, target.questionId!)),
    );
  });

  /// Cancels question alerts for sessions the host no longer lists.
  Future<void> retainSessions(
    String hostId,
    String pairingRevision,
    Set<String> live,
  ) => _serialize(() async {
    await _migrate();
    await _cancelWhere(
      (target) =>
          target.hostId == hostId &&
          target.pairingRevision == pairingRevision &&
          target.questionId != null &&
          !live.contains(target.sessionId),
    );
  });

  Future<void> retainHosts(Set<(String, String)> current) =>
      _serialize(() async {
        await _migrate();
        await _cancelWhere(
          (target) =>
              !current.contains((target.hostId, target.pairingRevision)),
        );
      });

  Future<void> cancelHost(String hostId, String pairingRevision) =>
      _serialize(() async {
        await _migrate();
        await _cancelWhere(
          (target) =>
              target.hostId == hostId &&
              target.pairingRevision == pairingRevision,
        );
      });

  Future<void> _cancelWhere(bool Function(ScopedAlertTarget) matches) async {
    for (final alert in await _plugin.getActiveNotifications()) {
      final target = ScopedAlertTarget.decode(alert.tag);
      if (alert.channelId == 'alerts' &&
          alert.id != null &&
          target != null &&
          matches(target)) {
        await _plugin.cancel(id: alert.id!, tag: alert.tag);
      }
    }
  }
}
