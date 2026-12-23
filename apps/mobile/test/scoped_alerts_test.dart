import 'dart:convert';

import 'package:fluorine/notifications/alerts.dart';
import 'package:fluorine/notifications/scoped_alerts.dart';
import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final class FailingPreferences extends InMemorySharedPreferencesAsync {
  FailingPreferences() : super.empty();

  bool failWrites = true;

  @override
  Future<bool> setInt(String key, int value, SharedPreferencesOptions options) {
    if (failWrites) throw PlatformException(code: 'storage');
    return super.setInt(key, value, options);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late List<Map<String, Object?>> active;
  late List<Map> shown;
  late SharedPreferencesAsync preferences;
  late ScopedAlerts alerts;
  var failCancel = false;
  var failShow = false;

  setUp(() {
    active = [];
    shown = [];
    failCancel = false;
    failShow = false;
    alertsEnabled = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    preferences = SharedPreferencesAsync();
    alerts = ScopedAlerts(FlutterLocalNotificationsPlugin(), preferences);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'getActiveNotifications':
          return active;
        case 'cancel':
          if (failCancel) throw PlatformException(code: 'failed');
          final args = call.arguments as Map;
          active.removeWhere(
            (a) => a['id'] == args['id'] && a['tag'] == args['tag'],
          );
        case 'show':
          if (failShow) throw PlatformException(code: 'failed');
          final args = call.arguments as Map;
          shown.add(args);
          final tag = (args['platformSpecifics'] as Map)['tag'];
          active.removeWhere((a) => a['id'] == args['id'] && a['tag'] == tag);
          active.add({'id': args['id'], 'tag': tag, 'channelId': 'alerts'});
      }
      return null;
    });
    addTearDown(() {
      alertsEnabled = false;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
  });

  NotifyMessage message(
    ScopedAlertTarget target, {
    QuestionKind kind = QuestionKind.confirm,
  }) => NotifyMessage(
    sessionId: target.sessionId,
    kind: target.questionId == null ? NotifyKind.done : NotifyKind.waiting,
    title: 'title',
    body: 'body',
    question: target.questionId == null
        ? null
        : Question(
            id: target.questionId!,
            kind: kind,
            title: 'question',
            answerable: true,
            options: kind == QuestionKind.select ? ['one', 'two'] : null,
          ),
  );

  test('payload rejects legacy and malformed targets', () {
    const target = ScopedAlertTarget('host', 'revision', 'session', 'question');
    expect(
      ScopedAlertTarget.decode(target.encode())?.encode(),
      target.encode(),
    );
    for (final invalid in [
      null,
      '',
      '{}',
      '{"sessionId":"session"}',
      jsonEncode({
        'type': 'cellpi.scoped-alert.v1',
        'hostId': '',
        'pairingRevision': 'r',
        'sessionId': 's',
      }),
    ]) {
      expect(ScopedAlertTarget.decode(invalid), isNull);
    }
  });

  test(
    'migration cancels only legacy alerts, retries failure and persists marker',
    () async {
      const scoped = ScopedAlertTarget('h', 'r', 's');
      active.addAll([
        {'id': 9, 'tag': null, 'channelId': 'alerts'},
        {'id': 10, 'tag': 'old', 'channelId': 'alerts'},
        {'id': 11, 'tag': null, 'channelId': 'other'},
        {'id': 12, 'tag': scoped.encode(), 'channelId': 'alerts'},
      ]);
      failCancel = true;
      await alerts.initialize();
      expect(active.length, 4);
      expect(await preferences.getBool('scopedAlerts.migrated.v1'), isNull);
      failCancel = false;
      await alerts.initialize();
      expect(active.map((a) => a['id']), [11, 12]);
      active.add({'id': 13, 'tag': null, 'channelId': 'alerts'});
      await ScopedAlerts(
        FlutterLocalNotificationsPlugin(),
        preferences,
      ).initialize();
      expect(active.map((a) => a['id']), [11, 12, 13]);
    },
  );

  test('IDs are serialized, persisted and replaced only for the same active target', () async {
    const a = ScopedAlertTarget('a', 'r', 's', 'q');
    const b = ScopedAlertTarget('b', 'r', 's', 'q');
    await Future.wait([
      alerts.show(message(a), a, hostName: 'Mac'),
      ScopedAlerts(
        FlutterLocalNotificationsPlugin(),
        preferences,
      ).show(message(b), b, hostName: 'Linux'),
    ]);
    expect(shown.map((a) => a['id']), [1, 2]);
    expect(shown.first['body'], 'Mac · body');
    expect(
      ScopedAlertTarget.decode(shown.first['payload'] as String)?.encode(),
      a.encode(),
    );
    final specifics = shown.first['platformSpecifics'] as Map;
    expect((specifics['actions'] as List).map((a) => a['id']), [
      'confirm:yes',
      'confirm:no',
    ]);
    await alerts.show(
      message(a, kind: QuestionKind.select),
      a,
      hostName: 'Mac',
    );
    expect(shown.last['id'], 1);
    expect(
      ((shown.last['platformSpecifics'] as Map)['actions'] as List).map(
        (a) => a['id'],
      ),
      ['select:b25l', 'select:dHdv'],
    );
    await alerts.cancelQuestion(a);
    await ScopedAlerts(
      FlutterLocalNotificationsPlugin(),
      preferences,
    ).show(message(a), a, hostName: 'Mac');
    expect(shown.last['id'], 3);
  });

  test(
    'reconciliation and cancellation are scoped to pairing and exact question',
    () async {
      const a = ScopedAlertTarget('h', 'r', 's', 'q');
      const b = ScopedAlertTarget('h', 'r', 'other', 'q');
      const c = ScopedAlertTarget('h', 'new', 's', 'q');
      const d = ScopedAlertTarget('other', 'r', 's', 'q');
      const done = ScopedAlertTarget('h', 'r', 's');
      for (final target in [a, b, c, d, done]) {
        await alerts.show(message(target), target, hostName: 'host');
      }
      await alerts.reconcileQuestions('h', 'r', {('s', 'q')});
      expect(active.map((a) => a['tag']), isNot(contains(b.encode())));
      expect(active.length, 4);
      await alerts.cancelQuestion(a);
      expect(active.length, 3);
      await alerts.cancelHost('h', 'r');
      expect(
        active.map((a) => a['tag']),
        containsAll([c.encode(), d.encode()]),
      );
      expect(active.length, 2);
    },
  );

  test('storage failure drops alerts before showing', () async {
    final storage = FailingPreferences();
    SharedPreferencesAsyncPlatform.instance = storage;
    final scoped = ScopedAlerts(
      FlutterLocalNotificationsPlugin(),
      SharedPreferencesAsync(),
    );
    const target = ScopedAlertTarget('h', 'r', 's');
    await scoped.show(message(target), target, hostName: 'host');
    expect(shown, isEmpty);
    storage.failWrites = false;
    await scoped.show(message(target), target, hostName: 'host');
    expect(shown.single['id'], 1);
  });

  test('failed show consumes ID and exhaustion fails closed', () async {
    const a = ScopedAlertTarget('h', 'r', 's');
    failShow = true;
    await alerts.show(message(a), a, hostName: 'host');
    failShow = false;
    await alerts.show(message(a), a, hostName: 'host');
    expect(shown.single['id'], 2);
    await alerts.cancelHost('h', 'r');
    await preferences.setInt('scopedAlerts.lastId.v1', 0x0fffffff);
    await alerts.show(message(a), a, hostName: 'host');
    expect(shown.length, 1);
  });
}
