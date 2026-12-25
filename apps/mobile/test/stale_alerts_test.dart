import 'dart:convert';

import 'package:cellpi/connection/connector.dart';
import 'package:cellpi/connection/host_session.dart';
import 'package:cellpi/connection/saved_hosts.dart';
import 'package:cellpi/connection/task.dart';
import 'package:cellpi/notifications/alerts.dart';
import 'package:cellpi/notifications/scoped_alerts.dart';
import 'package:cellpi/protocol/json.dart';
import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Connection extends BrokerConnector {
  _Connection(
    String name,
    void Function(BrokerStatus) status,
    void Function(JsonMap) message,
  ) : super(
        hosts: [name],
        port: 47821,
        deviceKey: Uint8List(32),
        pairingCode: Uint8List(32),
        name: 'Phone',
        onStatus: status,
        onMessage: message,
      );

  final sent = <AppMessage>[];
  bool stopped = false;

  @override
  Future<void> run() async => connect();
  @override
  void stop() => stopped = true;
  @override
  void send(AppMessage message) => sent.add(message);

  void connect() =>
      onStatus((state: BrokerState.connected, host: hosts.single));
  void disconnect() => onStatus((state: BrokerState.retrying, host: null));

  void snapshot(String project) => onMessage({
    't': 'sessions',
    'visibleChat': true,
    'sessions': [
      {
        'id': 'same-session',
        'pid': 42,
        'cwd': '/test',
        'project': project,
        'tmux': null,
        'model': null,
        'status': 'idle',
        'lastLine': '',
        'updatedAt': 0,
      },
    ],
  });

  void question() => onMessage({
    't': 'question',
    'sessionId': 'same-session',
    'question': {
      'id': 'same-question',
      'kind': 'confirm',
      'title': 'Continue?',
      'answerable': true,
    },
  });

  void closeQuestion() => onMessage({
    't': 'question_closed',
    'sessionId': 'same-session',
    'questionId': 'same-question',
  });

  void history(OpenMessage open, String text) => onMessage({
    't': 'history',
    'sessionId': open.sessionId,
    'requestId': open.requestId,
    'questions': <Object>[],
    'commands': <Object>[],
    'items': [
      {'id': 'chat', 'role': 'assistant', 'text': text, 'ts': 1},
    ],
  });
}

PairingPayload _pairing(int n, String name) => PairingPayload.fromJson({
  'v': 2,
  'p': 47821,
  'k': base64Encode(List.filled(32, n)),
  'h': ['$name.local'],
  'id': name == 'mac'
      ? 'b6f535e4-ce71-40b3-ae66-06b102aeeb28'
      : '34061388-de7b-46f3-b1ae-5015088a2852',
  'name': '$name.local',
});

Future<void> _until(bool Function() condition) async {
  final call = StackTrace.current.toString().split('\n')[1];
  for (var attempt = 0; attempt < 100 && !condition(); attempt++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(condition(), isTrue, reason: call);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const service = MethodChannel('flutter_foreground_task/methods');

  test('concurrent brokers route identical IDs and isolate reconnect, re-pair and removal', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final hosts = SavedHostStore();
    final mac = await hosts.add(_pairing(1, 'mac'));
    final linux = await hosts.add(_pairing(2, 'linux'));
    final macSession = localSessionId(mac.id, 'same-session');
    final linuxSession = localSessionId(linux.id, 'same-session');
    final connectors = <String, _Connection>{};
    final task = CellPiTask(
      hostStore: hosts,
      connect: (host, status, message) =>
          connectors[host.id] = _Connection(host.name, status, message),
    );
    final messenger = binding.defaultBinaryMessenger;
    const lock = MethodChannel('dev.cellpi/device_lock');
    messenger.setMockMethodCallHandler(lock, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(lock, null));
    messenger.setMockMethodCallHandler(service, (call) async {
      if (call.arguments case final Object data
          when call.method == 'sendData') {
        if (jsonDecode(jsonEncode(data)) case final Object decoded) {
          task.onReceiveData(decoded);
        }
      }
      return null;
    });
    FlutterForegroundTask.initCommunicationPort();
    final store = CellPiStore();
    addTearDown(() async {
      store.dispose();
      await task.onDestroy(DateTime.now(), false);
      messenger.setMockMethodCallHandler(service, null);
    });
    await task.onStart(DateTime.now(), TaskStarter.values.first);
    final a = connectors[mac.id]!;
    final b = connectors[linux.id]!;
    a.snapshot('mac');
    b.snapshot('linux');
    a.question();
    b.question();
    await _until(
      () =>
          store.sessions.length == 2 &&
          store.questionsFor(linuxSession).isNotEmpty,
    );
    expect(store.sessionFor(macSession)?.project, 'mac');
    expect(store.sessionFor(linuxSession)?.project, 'linux');
    expect(store.questionsFor(macSession).single.id, 'same-question');
    expect(
      store.questionnaireDraftFor(
        macSession,
        store.questionsFor(macSession).single,
      ),
      isNot(
        same(
          store.questionnaireDraftFor(
            linuxSession,
            store.questionsFor(linuxSession).single,
          ),
        ),
      ),
    );

    store.prompt(macSession, 'prompt');
    store.abort(linuxSession);
    store.answer(macSession, 'same-question', const AnswerBool(true));
    await _until(() => a.sent.length == 2 && b.sent.length == 1);
    expect(a.sent.map((message) => message.toJson()['t']), [
      'prompt',
      'answer',
    ]);
    expect(b.sent.single, isA<AbortMessage>());

    final owner = Object();
    store.showChat(owner, macSession);
    await _until(() => a.sent.whereType<OpenMessage>().isNotEmpty);
    final first = a.sent.whereType<OpenMessage>().single;
    store.showChat(owner, linuxSession);
    await _until(() => b.sent.whereType<OpenMessage>().isNotEmpty);
    expect(a.sent.last, isA<CloseMessage>());
    a.history(first, 'late history from Mac');
    b.history(b.sent.whereType<OpenMessage>().single, 'Linux history');
    await _until(
      () => store.historyState(linuxSession) == ChatHistoryState.loaded,
    );
    expect(store.itemsFor(macSession), isEmpty);
    expect(store.itemsFor(linuxSession).single.text, 'Linux history');

    void quick(SavedHost host) => handleQuickAnswer(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: 'confirm:yes',
        payload: ScopedAlertTarget(
          host.id,
          host.pairingRevision,
          'same-session',
          'same-question',
        ).encode(),
      ),
    );
    quick(linux);
    await _until(() => b.sent.whereType<AnswerMessage>().length == 1);
    expect(a.sent.whereType<AnswerMessage>(), hasLength(1));

    a.disconnect();
    await _until(
      () => store.historyState(macSession) == ChatHistoryState.reconnecting,
    );
    expect(store.promptDraftFor(macSession).sending, isFalse);
    expect(store.promptDraftFor(macSession).error, contains("Couldn't confirm"));
    store.prompt(macSession, 'offline');
    expect(store.promptDraftFor(macSession).error, 'Not connected. Not sent.');
    expect(store.historyState(linuxSession), ChatHistoryState.loaded);
    a.connect();
    a.snapshot('mac');
    a.onMessage({'t': 'synced'});
    await _until(() => store.questionsFor(macSession).isEmpty);
    expect(a.sent.whereType<PromptMessage>(), hasLength(1));
    store.prompt(macSession, 'again');
    await _until(() => a.sent.whereType<PromptMessage>().length == 2);
    a.onMessage({
      't': 'prompt_result',
      'sessionId': 'same-session',
      'requestId': a.sent.whereType<PromptMessage>().last.requestId,
      'outcome': 'rejected',
      'error': 'Pi is busy.',
    });
    await _until(() => !store.promptDraftFor(macSession).sending);
    expect(store.promptDraftFor(macSession).error, 'Pi is busy.');
    b.question();
    await _until(() => store.questionsFor(linuxSession).isNotEmpty);

    final updated = await hosts.repair(linux.id, _pairing(3, 'linux'));
    quick(linux);
    task.onReceiveData(reloadHosts);
    await _until(() => connectors[linux.id] != b);
    final newLinux = connectors[linux.id]!;
    newLinux.snapshot('new Linux');
    b.closeQuestion();
    b.snapshot('stale Linux');
    await _until(() => store.sessionFor(linuxSession)?.project == 'new Linux');
    expect(b.stopped, isTrue);
    expect(a.stopped, isFalse);
    expect(b.sent.whereType<AnswerMessage>(), hasLength(1));
    expect(store.hosts[linux.id]?.revision, updated.pairingRevision);
    expect(store.sessionFor(macSession)?.project, 'mac');

    await hosts.remove(linux.id);
    task.onReceiveData(reloadHosts);
    await _until(() => !store.hosts.containsKey(linux.id));
    expect(newLinux.stopped, isTrue);
    expect(store.sessions.single.id, macSession);
  });
}
