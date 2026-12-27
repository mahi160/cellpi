import 'dart:async';
import 'dart:convert';

import 'package:cellpi/connection/host_session.dart';
import 'package:cellpi/connection/pairing_store.dart';
import 'package:cellpi/connection/service.dart';
import 'package:cellpi/main.dart';
import 'package:cellpi/notifications/scoped_alerts.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/screens/hosts_screen.dart';
import 'package:cellpi/screens/pair_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Camera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast();
  MobileScannerErrorCode? failure;
  int starts = 0;

  @override
  Stream<BarcodeCapture?> get barcodesStream => captures.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox.shrink();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    starts++;
    if (failure case final code?) {
      throw MobileScannerException(errorCode: code);
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(320, 320),
    );
  }
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class _CountingStorage extends TestFlutterSecureStoragePlatform {
  _CountingStorage(super.data);
  int writes = 0;

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) {
    writes++;
    return super.write(key: key, value: value, options: options);
  }
}

class _ReadOnlyStorage extends TestFlutterSecureStoragePlatform {
  _ReadOnlyStorage(super.data);

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => throw PlatformException(code: 'full');
}

const _macId = 'b6f535e4-ce71-40b3-ae66-06b102aeeb28';

/// Storage holding one paired host, with local ID and revision `legacy`.
Map<String, String> _saved(String code) => {
  'savedHosts': jsonEncode({
    'version': 1,
    'hosts': [
      {
        'id': 'legacy',
        'revision': 'legacy',
        'payload': jsonDecode(code),
        'device': base64Encode(List.filled(32, 9)),
        'model': 'Phone',
      },
    ],
  }),
};

/// Chooses the camera on the pairing screen, unless it is already on.
Future<void> _chooseScan(WidgetTester tester) async {
  final choice = find.text('Scan QR code');
  if (choice.evaluate().isEmpty) return;
  await tester.ensureVisible(choice);
  await tester.pumpAndSettle();
  await tester.tap(choice);
  await tester.pumpAndSettle();
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final code = jsonEncode({
    'v': 2,
    'k': base64Encode(List.filled(32, 0)),
    'p': 47821,
    'h': ['mac.local'],
    'id': _macId,
    'name': 'mac.local',
  });
  final alert = NotificationResponse(
    notificationResponseType: NotificationResponseType.selectedNotification,
    payload: jsonEncode({'sessionId': 'session'}),
  );
  const taskChannel = MethodChannel('flutter_foreground_task/methods');
  const updateChannel = MethodChannel('dev.cellpi/update');
  late _Camera camera;
  late void Function(NotificationResponse) tapAlert;
  late bool serviceRunning;
  late List<String> serviceCalls;
  late bool failStart;
  Future<bool>? serviceCheck;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final previousCamera = MobileScannerPlatform.instance;
    camera = _Camera();
    MobileScannerPlatform.instance = camera;
    serviceRunning = true;
    serviceCalls = [];
    failStart = false;
    serviceCheck = null;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(taskChannel, (call) async {
      serviceCalls.add(call.method);
      switch (call.method) {
        case 'isRunningService':
          return await serviceCheck ?? serviceRunning;
        case 'stopService':
          serviceRunning = false;
        case 'startService' when failStart:
          throw PlatformException(code: 'unavailable');
        case 'checkNotificationPermission':
          return NotificationPermission.granted.index;
        case 'isIgnoringBatteryOptimizations':
          return true;
      }
      return null;
    });
    final previousSkip = FlutterForegroundTask.skipServiceResponseCheck;
    FlutterForegroundTask.skipServiceResponseCheck = true;
    initializeConnectionService();
    messenger.setMockMethodCallHandler(
      updateChannel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    addTearDown(() async {
      MobileScannerPlatform.instance = previousCamera;
      await camera.captures.close();
      FlutterForegroundTask.skipServiceResponseCheck = previousSkip;
      messenger.setMockMethodCallHandler(taskChannel, null);
      messenger.setMockMethodCallHandler(updateChannel, null);
    });
  });

  testWidgets('connection feedback guides retries, stop and recovery', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();

    Future<void> connection(String state, {String? host}) async {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback({'type': 'connection', 'state': state, 'host': host});
      }
      await tester.pumpAndSettle();
    }

    final retrying = find.text('Retrying connection…');
    final network = find.textContaining('your phone can reach the host');
    final handshake = find.textContaining('pairing could not be confirmed');
    final repair = find.widgetWithText(TextButton, 'Re-pair');
    final connect = find.widgetWithText(TextButton, 'Connect');

    expect(find.text('Searching for hosts…'), findsOneWidget);
    await connection('retrying');
    expect(retrying, findsOneWidget);
    expect(network, findsOneWidget);
    expect(repair, findsNothing);
    expect(connect, findsNothing);

    await connection('retryingHandshake');
    expect(retrying, findsOneWidget);
    expect(network, findsNothing);
    expect(handshake, findsOneWidget);
    await tester.tap(repair);
    await tester.pumpAndSettle();
    expect(find.text('Pair again?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await connection('connected', host: 'mac.local');
    expect(find.text('Connected to mac.local'), findsOneWidget);
    expect(handshake, findsNothing);
    expect(repair, findsNothing);

    await connection('retrying');
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(serviceCalls, contains('stopService'));
    await connection('disconnected');
    expect(find.text('Connection stopped'), findsOneWidget);
    expect(network, findsNothing);

    await tester.tap(connect);
    await tester.pumpAndSettle();
    expect(serviceCalls, containsAllInOrder(['stopService', 'startService']));
    await connection('connecting');
    expect(find.text('Searching for hosts…'), findsOneWidget);
    expect(connect, findsNothing);
    await connection('connected', host: 'mac.local');
    expect(find.text('Connected to mac.local'), findsOneWidget);
    expect(retrying, findsNothing);
  });

  testWidgets('alert navigation follows live pairing state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MainApp(
        startAlerts: ({required onResponse}) async {
          tapAlert = onResponse;
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PairScreen), findsOneWidget);
    tapAlert(alert);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);

    await _chooseScan(tester);
    camera.captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
    await tester.pumpAndSettle();
    expect(find.byType(SessionsScreen), findsOneWidget);
    tapAlert(alert);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    final host = (await savedHosts.load()).single;
    final currentAlert = NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: ScopedAlertTarget(
        host.id,
        host.pairingRevision,
        'session',
      ).encode(),
    );
    tapAlert(currentAlert);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connecting', 'host': null});
    }
    await tester.pumpAndSettle();
    expect(find.text('Searching for hosts…'), findsOneWidget);
    tapAlert(currentAlert);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('re-pairing keeps the old pairing until a new code is saved', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    final newKey = base64Encode(List.filled(32, 1));
    final newCode = jsonEncode({
      'v': 2,
      'k': newKey,
      'p': 47821,
      'h': ['mac.local'],
      'id': _macId,
      'name': 'mac.local',
    });
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'host', 'state': 'connected', 'host': 'mac',
        'hostId': 'legacy', 'revision': 'legacy', 'name': 'Mac'});
      callback({
        'type': 'broker', 'hostId': 'legacy', 'revision': 'legacy',
        'message': {
          't': 'sessions',
          'sessions': [
            {
              'id': 'session',
              'pid': 1,
              'cwd': '/project',
              'project': 'project',
              'tmux': null,
              'model': null,
              'status': 'idle',
              'lastLine': '',
              'updatedAt': 0,
            },
          ],
        },
      });
    }
    await tester.pumpAndSettle();
    serviceCalls.clear();

    Future<void> repair(String choice) async {
      await tester.tap(find.byTooltip('Show menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Re-pair'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }

    Future<void> scan(String value) async {
      await _chooseScan(tester);
      camera.captures.add(
        BarcodeCapture(barcodes: [Barcode(rawValue: value)]),
      );
      await tester.pumpAndSettle();
    }

    Future<void> expectUntouched() async {
      expect((await loadPairing())?.key, base64Encode(List.filled(32, 0)));
      expect(serviceCalls, isNot(contains('stopService')));
    }

    await repair('Cancel');
    expect(find.byType(PairScreen), findsNothing);

    await repair('Continue');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('project'), findsOneWidget);
    await expectUntouched();

    await repair('Continue');
    await scan('https://example.test');
    expect(find.text('Not a CellPi pairing code'), findsOneWidget);
    await expectUntouched();

    FlutterSecureStoragePlatform.instance = _ReadOnlyStorage(_saved(code));
    await scan(newCode);
    expect(find.text('Could not complete pairing.'), findsOneWidget);
    await expectUntouched();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Could not complete pairing.'), findsNothing);
    expect(find.text('project'), findsOneWidget);

    FlutterSecureStorage.setMockInitialValues(_saved(code));
    await repair('Continue');
    await scan(newCode);
    expect(find.byType(PairScreen), findsNothing);
    expect(find.byType(SessionsScreen), findsOneWidget);
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'hostRemoved', 'hostId': 'legacy', 'revision': 'legacy'});
    }
    await tester.pumpAndSettle();
    expect(find.text('project'), findsNothing);
    expect((await loadPairing())?.key, newKey);
    expect(serviceCalls, isNot(contains('stopService')));
    expect(serviceCalls, contains('sendData'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('alerts reuse one chat but separate identical sessions on other hosts', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    final linux = await savedHosts.add(parsePairingCode(jsonEncode({
      'v': 2,
      'k': base64Encode(List.filled(32, 2)),
      'p': 47821,
      'h': ['linux.local'],
      'id': '34061388-de7b-46f3-b1ae-5015088a2852',
      'name': 'linux.local',
    }))!);
    await tester.pumpWidget(
      MainApp(
        startAlerts: ({required onResponse}) async {
          tapAlert = onResponse;
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();
    void receive(Map<String, Object?> data) {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback({'hostId': 'legacy', 'revision': 'legacy', ...data});
      }
    }

    NotificationResponse tap(String sessionId, [String? questionId]) =>
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: ScopedAlertTarget('legacy', 'legacy', sessionId, questionId).encode(),
        );
    final chats = find.byType(ChatScreen, skipOffstage: false);
    String visibleSession() =>
        tester.widget<ChatScreen>(find.byType(ChatScreen)).sessionId;

    receive({'type': 'host', 'state': 'connected', 'host': 'mac', 'name': 'Mac'});
    receive({
      'type': 'broker',
      'message': {
        't': 'sessions',
        'sessions': [
          {
            'id': 'session',
            'pid': 1,
            'cwd': '/project',
            'project': 'project',
            'tmux': null,
            'model': null,
            'status': 'idle',
            'lastLine': '',
            'updatedAt': 0,
          },
        ],
      },
    });
    final linuxScope = {'hostId': linux.id, 'revision': linux.pairingRevision};
    receive({
      ...linuxScope,
      'type': 'host',
      'state': 'connected',
      'host': 'ubuntu.local',
      'name': 'Build server',
    });
    receive({
      ...linuxScope,
      'type': 'broker',
      'message': {
        't': 'sessions',
        'sessions': [
          {
            'id': 'session',
            'pid': 1,
            'cwd': '/build',
            'project': 'Release pipeline',
            'tmux': null,
            'model': null,
            'status': 'waiting',
            'lastLine': 'Packaging is ready',
            'updatedAt': 1,
          },
        ],
      },
    });
    receive({
      ...linuxScope,
      'type': 'broker',
      'message': {
        't': 'question',
        'sessionId': 'session',
        'question': {
          'id': 'first',
          'kind': 'confirm',
          'title': 'Publish the build?',
          'answerable': true,
        },
      },
    });
    await tester.pumpAndSettle();
    // The device segment, plus the Mac's row.
    expect(find.text('Build server'), findsOneWidget);
    expect(find.text('Mac'), findsNWidgets(2));
    // A session with a question is its card, not also a row.
    expect(find.text('Packaging is ready'), findsNothing);
    expect(find.text('Publish the build?'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Release pipeline').first).dy,
      lessThan(tester.getTopLeft(find.text('project')).dy),
    );
    await tester.tap(find.text('project'));
    await tester.pumpAndSettle();
    for (final id in ['first', 'second']) {
      receive({
        'type': 'broker',
        'message': {
          't': 'question',
          'sessionId': 'session',
          'question': {
            'id': id,
            'kind': 'confirm',
            'title': 'Question $id',
            'answerable': true,
          },
        },
      });
    }
    await tester.pumpAndSettle();
    expect(find.text('Question first'), findsOneWidget);

    // Two taps before a frame, as with rapid taps.
    tapAlert(tap('session', 'second'));
    tapAlert(tap('session', 'second'));
    await tester.pumpAndSettle();
    expect(chats, findsOneWidget);
    expect(find.text('Question second'), findsOneWidget);

    tapAlert(NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: ScopedAlertTarget(linux.id, linux.pairingRevision, 'session').encode(),
    ));
    await tester.pumpAndSettle();
    expect(chats, findsNWidgets(2));
    expect(visibleSession(), localSessionId(linux.id, 'session'));
    expect(find.text('Build server'), findsOneWidget);
    expect(find.text('Publish the build?'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(visibleSession(), localSessionId('legacy', 'session'));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(chats, findsNothing);
    expect(find.byType(SessionsScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manage hosts adds Linux without replacing the Mac', (tester) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    final linuxCode = jsonEncode({
      'v': 2,
      'k': base64Encode(List.filled(32, 3)),
      'p': 47821,
      'h': ['ubuntu.example.ts.net'],
      'id': '34061388-de7b-46f3-b1ae-5015088a2852',
      'name': 'Ubuntu',
    });
    await tester.pumpWidget(MainApp(startAlerts: ({required onResponse}) async => null));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage hosts'));
    await tester.pumpAndSettle();
    expect(find.byType(HostsScreen), findsOneWidget);
    expect(find.text('mac.local'), findsOneWidget);

    Future<void> scan(String value) async {
      await _chooseScan(tester);
      camera.captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: value)]));
      await tester.pumpAndSettle();
    }

    serviceCalls.clear();
    await tester.tap(find.text('Add host'));
    await tester.pumpAndSettle();
    await scan(linuxCode);
    expect(find.byType(HostsScreen), findsOneWidget);
    expect(find.text('mac.local'), findsOneWidget);
    expect(find.text('Ubuntu'), findsOneWidget);
    expect(serviceCalls, isNot(contains('stopService')));
    expect((await savedHosts.load()).map((host) => host.name), ['mac.local', 'Ubuntu']);

    await tester.tap(find.text('Add host'));
    await tester.pumpAndSettle();
    await scan(linuxCode);
    expect(find.text('This host is already saved.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage Ubuntu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Build server');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Build server'), findsOneWidget);

    await tester.tap(find.byTooltip('Manage Build server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Re-pair'));
    await tester.pumpAndSettle();
    await scan(code);
    expect(find.text('This host is already saved.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final before = (await savedHosts.load()).last;
    await tester.tap(find.byTooltip('Manage Build server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Re-pair'));
    await tester.pumpAndSettle();
    serviceCalls.clear();
    await scan(linuxCode);
    expect(find.byType(PairScreen), findsNothing);
    expect(find.text('This host is already saved.'), findsNothing);
    expect(serviceCalls, contains('sendData'));
    final after = (await savedHosts.load()).last;
    expect(after.pairing?.deviceKey, before.pairing?.deviceKey);
    expect(after.pairingRevision, before.pairingRevision);

    await tester.tap(find.byTooltip('Manage Build server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Build server?'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Build server'), findsNothing);
    expect((await savedHosts.load()).single.name, 'mac.local');
  });

  testWidgets('appearance follows Android until an override is saved', (tester) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    Future<void> launch() async {
      await tester.pumpWidget(MainApp(startAlerts: ({required onResponse}) async => null));
      await tester.pumpAndSettle();
    }
    Future<void> select(String choice) async {
      await tester.tap(find.byTooltip('Show menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    Brightness brightness() => Theme.of(tester.element(find.byType(SessionsScreen))).brightness;

    await launch();
    expect(brightness(), Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
    await select('Light');
    expect(brightness(), Brightness.light);
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'host.local'});
      callback({'type': 'broker', 'message': {'t': 'theme', 'theme': {}}});
    }
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);

    await tester.pumpWidget(const SizedBox.shrink());
    await launch();
    expect(brightness(), Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await select('Dark');
    expect(brightness(), Brightness.dark);
  });

  testWidgets('the first host added after removing all starts the service', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage hosts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage mac.local'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();

    serviceRunning = false;
    serviceCalls.clear();
    await tester.tap(find.text('Add host'));
    await tester.pumpAndSettle();
    await _chooseScan(tester);
    camera.captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
    await tester.pumpAndSettle();
    expect(find.byType(HostsScreen), findsOneWidget);
    expect(serviceCalls.where((call) => call == 'startService'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a damaged entry does not keep the other hosts from starting', (
    tester,
  ) async {
    final values = _saved(code);
    final stored = jsonDecode(values['savedHosts']!) as Map<String, Object?>;
    final good = (stored['hosts']! as List<Object?>).single;
    Map<String, String> holding(List<Object?> hosts) => {
      'savedHosts': jsonEncode({'version': 1, 'hosts': hosts}),
    };

    FlutterSecureStorage.setMockInitialValues(holding(['damaged']));
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Could not read saved hosts. Nothing was changed.'),
      findsOneWidget,
    );
    expect(find.byType(PairScreen), findsNothing);

    FlutterSecureStorage.setMockInitialValues(holding(['damaged', good]));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionsScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Manage hosts'));
    await tester.pumpAndSettle();
    expect(find.text('mac.local'), findsOneWidget);
    expect(find.byType(StorageNotice), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed startup retries without reopening the app', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    serviceRunning = false;
    failStart = true;
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not start CellPi.'), findsOneWidget);

    serviceCalls.clear();
    failStart = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionsScreen), findsOneWidget);
    expect(serviceCalls.where((call) => call == 'startService'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a denied camera recovers and saves one pairing', (
    tester,
  ) async {
    final storage = _CountingStorage({});
    FlutterSecureStoragePlatform.instance = storage;
    camera.failure = MobileScannerErrorCode.permissionDenied;
    Future<void> move(List<AppLifecycleState> states) async {
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    await move([AppLifecycleState.resumed]);
    // Nothing touches the camera, or asks for it, until scanning is chosen.
    expect(camera.starts, 0);
    expect(find.byType(MobileScanner), findsNothing);
    expect(find.text('Paste code'), findsOneWidget);
    await _chooseScan(tester);
    expect(find.text('Paste code'), findsOneWidget);
    expect(find.textContaining('Android settings'), findsOneWidget);
    expect(camera.starts, 1);

    // The permission dialog only makes the app inactive.
    await move([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(camera.starts, 1);

    await tester.ensureVisible(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(camera.starts, 2);

    // Granting access in Settings and returning.
    camera.failure = null;
    await move([
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(camera.starts, 3);
    expect(find.textContaining('Android settings'), findsNothing);

    await _chooseScan(tester);
    camera.captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
    await tester.pumpAndSettle();
    expect(find.byType(SessionsScreen), findsOneWidget);
    expect(storage.writes, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('launch alert waits for existing pairing to initialize', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    final ready = Completer<bool>();
    serviceCheck = ready.future;
    final questionAlert = NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: const ScopedAlertTarget('legacy', 'legacy', 'session', 'second').encode(),
    );
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => questionAlert),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(ChatScreen), findsNothing);
    ready.complete(true);
    await tester.pumpAndSettle();
    final chat = tester.widget<ChatScreen>(find.byType(ChatScreen));
    expect((chat.sessionId, chat.questionId), (localSessionId('legacy', 'session'), 'second'));
  });

  testWidgets('Disconnect lasts across launches until Connect', (tester) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    Future<void> launch() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MainApp(
          startAlerts: ({required onResponse}) async {
            tapAlert = onResponse;
            return null;
          },
        ),
      );
      await tester.pumpAndSettle();
    }

    await launch();
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();

    serviceCalls.clear();
    await launch();
    tapAlert(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: const ScopedAlertTarget('legacy', 'legacy', 'session').encode(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.text('Connection stopped'), findsOneWidget);
    expect(serviceCalls, isNot(contains('startService')));

    await tester.tap(find.widgetWithText(TextButton, 'Connect'));
    await tester.pumpAndSettle();
    expect(serviceCalls, contains('startService'));

    serviceCalls.clear();
    serviceRunning = false;
    await launch();
    expect(serviceCalls, contains('startService'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a saved host is not shown as paired until it lists sessions', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(_saved(code));
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    Future<void> report(String state, {required bool paired}) async {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback({'type': 'host', 'hostId': 'legacy', 'revision': 'legacy',
          'name': 'Mac', 'state': state, 'host': null, 'paired': paired});
      }
      await tester.pumpAndSettle();
    }

    await report('retryingHandshake', paired: false);
    expect(find.textContaining('Saved, not yet paired. The code'), findsOneWidget);
    await tester.tap(find.byTooltip('Manage hosts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved, not yet paired'), findsOneWidget);
    await report('outdated', paired: false);
    expect(find.textContaining('Saved, not yet paired. Update'), findsOneWidget);
    await report('retrying', paired: true);
    expect(find.textContaining('not yet paired'), findsNothing);
    expect(find.text('Retrying connection…'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
