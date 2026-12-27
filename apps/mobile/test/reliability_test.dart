import 'dart:async';
import 'dart:convert';

import 'package:cellpi/connection/connector.dart';
import 'package:cellpi/connection/discovery.dart';
import 'package:cellpi/connection/host_session.dart';
import 'package:cellpi/connection/local_flags.dart';
import 'package:cellpi/connection/saved_hosts.dart';
import 'package:cellpi/connection/service.dart';
import 'package:cellpi/connection/task.dart';
import 'package:cellpi/protocol/json.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Connection extends BrokerConnector {
  _Connection()
    : super(
        hosts: const [],
        port: 47821,
        deviceKey: Uint8List(32),
        pairingCode: Uint8List(32),
        name: 'Phone',
        onStatus: (_) {},
        onMessage: (_) {},
      );

  int retries = 0;

  @override
  Future<void> run() async {}
  @override
  void retryNow() => retries++;
}

void _deliver(JsonMap data) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback(data);
  }
}

void _host(String state) => _deliver({
  'type': 'host',
  'hostId': 'mac',
  'revision': 'mac',
  'name': 'Mac',
  'color': 0,
  'state': state,
  'host': null,
});

void _broker(JsonMap message) => _deliver({
  'type': 'broker',
  'hostId': 'mac',
  'revision': 'mac',
  'message': message,
});

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const service = MethodChannel('flutter_foreground_task/methods');
  final messenger = binding.defaultBinaryMessenger;
  late List<String> calls;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});
    calls = [];
    messenger.setMockMethodCallHandler(service, (call) async {
      calls.add(call.method);
      return call.method == 'isRunningService' ? true : null;
    });
    final skip = FlutterForegroundTask.skipServiceResponseCheck;
    FlutterForegroundTask.skipServiceResponseCheck = true;
    addTearDown(() {
      FlutterForegroundTask.skipServiceResponseCheck = skip;
      messenger.setMockMethodCallHandler(service, null);
    });
  });

  testWidgets('retries back off to five minutes until told to retry', (
    tester,
  ) async {
    var failures = 0;
    final client = BrokerConnector(
      hosts: [],
      port: 1,
      deviceKey: Uint8List(32),
      pairingCode: Uint8List(32),
      name: 'Phone',
      onStatus: (status) {
        if (status.state == BrokerState.retrying) failures++;
      },
      onMessage: (_) {},
    );
    unawaited(client.run());
    await tester.pump();
    Future<void> retriesAfter(int seconds) async {
      final before = failures;
      await tester.pump(Duration(seconds: seconds - 1));
      expect(failures, before, reason: 'retried before ${seconds}s');
      await tester.pump(const Duration(seconds: 1));
      expect(failures, before + 1, reason: 'no retry after ${seconds}s');
    }

    for (final seconds in [1, 2, 5, 10, 30, 60, 120, 300, 300]) {
      await retriesAfter(seconds);
    }
    final before = failures;
    client.retryNow();
    await tester.pump();
    expect(failures, before + 1);
    await retriesAfter(1);
    await retriesAfter(2);
    client.stop();
    await tester.pump();
  });

  // Only what Android is asked for; a real reboot is in CONTRIBUTING's checklist.
  test('the service asks Android to restart it after boot or update', () async {
    Object? started;
    messenger.setMockMethodCallHandler(service, (call) async {
      if (call.method == 'startService') started = call.arguments;
      return call.method == 'isRunningService' ? false : null;
    });
    initializeConnectionService();
    expect(await startService(), isA<ServiceRequestSuccess>());
    expect(started, containsPair('autoRunOnBoot', true));
    expect(started, containsPair('autoRunOnMyPackageReplaced', true));
    // Without it a restarted service has no task to run.
    expect(started, containsPair('callbackHandle', isNotNull));
  });

  testWidgets('a damaged entry is reported while the other hosts connect', (
    tester,
  ) async {
    final good = {
      'id': 'mac',
      'revision': 'mac',
      'device': base64Encode(List.filled(32, 2)),
      'model': 'Phone',
      'payload': {
        'v': 2,
        'k': base64Encode(List.filled(32, 1)),
        'p': 47821,
        'h': ['mac.local'],
        'id': 'b6f535e4-ce71-40b3-ae66-06b102aeeb28',
        'name': 'mac.local',
      },
    };
    void stored(List<Object?> hosts) =>
        FlutterSecureStorage.setMockInitialValues({
          'savedHosts': jsonEncode({'version': 1, 'hosts': hosts}),
        });
    const broken = {'id': 'linux', 'revision': 'linux'};
    stored([good, broken]);
    final store = CellPiStore();
    addTearDown(store.dispose);
    final connections = <_Connection>[];
    final task = CellPiTask(
      hostStore: SavedHostStore(),
      connect: (_, _, _) {
        connections.add(_Connection());
        return connections.last;
      },
    );
    // The task reports over a real port.
    Future<void> settle(Future<void> Function() action) async {
      await tester.runAsync(() async {
        await action();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
    }

    Future<void> reload() =>
        settle(() async => task.onReceiveData(reloadHosts));

    await settle(() async {
      FlutterForegroundTask.initCommunicationPort();
      await task.onStart(DateTime.now(), TaskStarter.values.first);
    });
    expect(store.hosts.keys, ['mac']);
    expect(store.storageFailed.value, isTrue);
    expect(connections, hasLength(1));

    // Damaged since it connected: not removed, so it stays up.
    stored([
      {'id': 'mac', 'revision': 'mac'},
    ]);
    await reload();
    expect(store.hosts.keys, ['mac']);

    // Really removed, with only the damaged entry left.
    stored([broken]);
    await reload();
    expect(store.hosts, isEmpty);
    expect(store.storageFailed.value, isTrue);
    expect(calls, isNot(contains('stopService')));

    stored([good]);
    await reload();
    expect(store.hosts.keys, ['mac']);
    expect(store.storageFailed.value, isFalse);
    await task.onDestroy(DateTime.now(), false);
  });

  test('the service stops when no host is saved', () async {
    final task = CellPiTask(hostStore: SavedHostStore());
    await task.onStart(DateTime.now(), TaskStarter.values.first);
    await pumpEventQueue();
    expect(calls, contains('stopService'));
    expect(calls, isNot(contains('updateService')));
    await task.onDestroy(DateTime.now(), false);
  });

  test('the notification button keeps the service stopped after a reboot', () async {
    final hosts = SavedHostStore();
    await hosts.add(
      PairingPayload.fromJson({
        'v': 2,
        'p': 47821,
        'k': base64Encode(List.filled(32, 1)),
        'h': ['mac.local'],
        'id': 'b6f535e4-ce71-40b3-ae66-06b102aeeb28',
        'name': 'mac',
      }),
    );
    var connections = 0;
    CellPiTask task() => CellPiTask(
      hostStore: hosts,
      connect: (_, _, _) {
        connections++;
        return _Connection();
      },
    );
    task().onNotificationButtonPressed(disconnectButton);
    await pumpEventQueue();
    expect(await isDisconnected(), isTrue);
    calls.clear();

    final rebooted = task();
    await rebooted.onStart(DateTime.now(), TaskStarter.system);
    await pumpEventQueue();
    expect(calls, contains('stopService'));
    expect(connections, 0);
    await rebooted.onDestroy(DateTime.now(), false);
  });

  test('removing the last host stops the service', () async {
    final hosts = SavedHostStore();
    final saved = await hosts.add(
      PairingPayload.fromJson({
        'v': 2,
        'p': 47821,
        'k': base64Encode(List.filled(32, 1)),
        'h': ['mac.local'],
        'id': 'b6f535e4-ce71-40b3-ae66-06b102aeeb28',
        'name': 'mac',
      }),
    );
    final connection = _Connection();
    final task = CellPiTask(hostStore: hosts, connect: (_, _, _) => connection);
    await task.onStart(DateTime.now(), TaskStarter.values.first);
    await pumpEventQueue();
    expect(calls, isNot(contains('stopService')));

    task.onReceiveData(attachUi);
    task.onReceiveData(retryHosts);
    expect(connection.retries, 2);
    task.onReceiveData(requestSnapshot);
    expect(connection.retries, 2);

    await hosts.remove(saved.id);
    task.onReceiveData(reloadHosts);
    await pumpEventQueue();
    expect(calls, contains('stopService'));
    await task.onDestroy(DateTime.now(), false);
  });

  testWidgets('a host from before device keys is shown, not connected', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      'savedHosts': jsonEncode({
        'version': 1,
        'hosts': [
          {
            'id': 'mac',
            'revision': 'mac',
            'name': 'Studio',
            'payload': {
              'v': 1,
              'p': 47821,
              'k': base64Encode(List.filled(32, 1)),
              'h': ['mac.local'],
            },
          },
        ],
      }),
    });
    final store = CellPiStore();
    addTearDown(store.dispose);
    final task = CellPiTask(hostStore: SavedHostStore());
    // The task reports over a real port.
    await tester.runAsync(() async {
      FlutterForegroundTask.initCommunicationPort();
      await task.onStart(DateTime.now(), TaskStarter.values.first);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(store.hosts['mac']?.status.state, BrokerState.needsPairing);

    await tester.pumpWidget(
      MaterialApp(
        home: SessionsScreen(store: store, checkRelease: () async => null),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pair again'), findsOneWidget);
    expect(find.textContaining('re-pair it here'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Re-pair'), findsOneWidget);

    await tester.tap(find.byTooltip('Manage hosts'));
    await tester.pumpAndSettle();
    expect(find.text('Studio'), findsOneWidget);
    expect(find.text('Pair again to connect'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await task.onDestroy(DateTime.now(), false);
  });

  test('discovery emits IPv4 and routable IPv6 addresses', () async {
    const nsd = MethodChannel('com.haberey/nsd');
    Future<void> reply(String method, Map<Object?, Object?> arguments) =>
        messenger.handlePlatformMessage(
          nsd.name,
          nsd.codec.encodeMethodCall(MethodCall(method, arguments)),
          (_) {},
        );
    final addresses = {
      'four': '192.168.1.2',
      'six': 'fd00::2',
      'local': 'fe80::2',
    };
    messenger.setMockMethodCallHandler(nsd, (call) async {
      final arguments = call.arguments as Map<Object?, Object?>;
      final handle = arguments['handle'];
      switch (call.method) {
        case 'startDiscovery':
          Future(() async {
            await reply('onDiscoveryStartSuccessful', {'handle': handle});
            for (final name in addresses.keys) {
              await reply('onServiceDiscovered', {
                'handle': handle,
                'service.name': name,
                'service.type': '_cellpi._tcp',
              });
            }
          });
        case 'resolve':
          final name = arguments['service.name'];
          Future(
            () => reply('onResolveSuccessful', {
              'handle': handle,
              'service.name': name,
              'service.type': '_cellpi._tcp',
              'service.addresses': addresses[name],
            }),
          );
        case 'stopDiscovery':
          Future(() => reply('onDiscoveryStopSuccessful', {'handle': handle}));
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(nsd, null));
    expect(
      await discoverBrokers(window: const Duration(milliseconds: 200)).toList(),
      unorderedEquals(['192.168.1.2', 'fd00::2']),
    );
  });

  for (final chat in [false, true]) {
    testWidgets(
      'an unsent answer in the ${chat ? 'chat' : 'inbox'} says so and stays typed',
      (tester) async {
        const update = MethodChannel('dev.cellpi/update');
        messenger.setMockMethodCallHandler(
          update,
          (_) async => throw PlatformException(code: 'unavailable'),
        );
        final answers = <Object?>[];
        const service = MethodChannel('flutter_foreground_task/methods');
        messenger.setMockMethodCallHandler(service, (call) async {
          if (call.arguments case {'message': {'t': 'answer'}}) {
            answers.add(call.arguments);
          }
          return call.method == 'isRunningService' ? true : null;
        });
        final store = CellPiStore();
        addTearDown(() {
          store.dispose();
          messenger.setMockMethodCallHandler(update, null);
        });
        final id = localSessionId('mac', 'one');
        _host('connected');
        _broker({
          't': 'sessions',
          'sessions': [
            {
              'id': 'one',
              'pid': 1,
              'cwd': '/one',
              'project': 'one',
              'tmux': null,
              'model': null,
              'status': 'waiting',
              'lastLine': '',
              'updatedAt': 0,
            },
          ],
        });
        _broker({
          't': 'question',
          'sessionId': 'one',
          'question': {
            'id': 'q',
            'kind': 'input',
            'title': 'Name?',
            'answerable': true,
          },
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: chat
                ? ChatScreen(sessionId: id, store: store)
                : SessionsScreen(store: store),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.enterText(find.byType(TextField).first, 'typed answer');
        await tester.pump();

        // The host drops between the last frame and the tap.
        _host('retrying');
        await tester.tap(find.byTooltip('Send answer'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(find.text('Not connected. Not sent.'), findsOneWidget);
        expect(answers, isEmpty);
        if (chat) {
          expect(find.text('typed answer'), findsOneWidget);
        } else {
          // The offline host's card waits; its session is listed under Earlier.
          expect(find.text('typed answer'), findsNothing);
          expect(find.text('Needs you'), findsOneWidget); // only the filter
          expect(find.text('Offline'), findsOneWidget);
          _host('connected');
          await tester.pump();
          expect(find.text('typed answer'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
