import 'dart:async';
import 'dart:convert';

import 'package:fluorine/connection/pairing_store.dart';
import 'package:fluorine/connection/service.dart';
import 'package:fluorine/main.dart';
import 'package:fluorine/notifications/alerts.dart';
import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/screens/pair_screen.dart';
import 'package:fluorine/screens/sessions_screen.dart';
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

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final code = jsonEncode({
    'v': 1,
    'k': base64Encode(List.filled(32, 0)),
    'p': 47821,
    'h': ['mac.local'],
  });
  final alert = NotificationResponse(
    notificationResponseType: NotificationResponseType.selectedNotification,
    payload: const AlertTarget('session').encode(),
  );
  const taskChannel = MethodChannel('flutter_foreground_task/methods');
  const updateChannel = MethodChannel('dev.fluorine/update');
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
    FlutterSecureStorage.setMockInitialValues({'pairing': code});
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
    final network = find.textContaining('your phone can reach your Mac');
    final handshake = find.textContaining('pairing could not be confirmed');
    final repair = find.widgetWithText(TextButton, 'Re-pair');
    final connect = find.widgetWithText(TextButton, 'Connect');

    expect(find.text('Searching for the Mac…'), findsOneWidget);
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
    expect(find.text('Searching for the Mac…'), findsOneWidget);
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

    camera.captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
    await tester.pumpAndSettle();
    expect(find.byType(SessionsScreen), findsOneWidget);
    tapAlert(alert);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connecting', 'host': null});
    }
    await tester.pumpAndSettle();
    expect(find.text('Searching for the Mac…'), findsOneWidget);
    tapAlert(alert);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('re-pairing keeps the old pairing until a new code is saved', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'pairing': code});
    final newKey = base64Encode(List.filled(32, 1));
    final newCode = jsonEncode({
      'v': 1,
      'k': newKey,
      'p': 47821,
      'h': ['mac.local'],
    });
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
      callback({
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
    expect(find.text('Not a fluorine code'), findsOneWidget);
    await expectUntouched();

    FlutterSecureStoragePlatform.instance = _ReadOnlyStorage({'pairing': code});
    await scan(newCode);
    expect(find.text('Could not complete pairing.'), findsOneWidget);
    await expectUntouched();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Could not complete pairing.'), findsNothing);
    expect(find.text('project'), findsOneWidget);

    FlutterSecureStorage.setMockInitialValues({'pairing': code});
    await repair('Continue');
    await scan(newCode);
    expect(find.byType(PairScreen), findsNothing);
    expect(find.byType(SessionsScreen), findsOneWidget);
    expect(find.text('project'), findsNothing);
    expect((await loadPairing())?.key, newKey);
    expect(
      serviceCalls.where((call) => call.endsWith('Service')),
      containsAllInOrder(['stopService', 'startService']),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('alerts reuse the visible chat and open other sessions', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'pairing': code});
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
        callback(data);
      }
    }

    NotificationResponse tap(String sessionId, [String? questionId]) =>
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: AlertTarget(sessionId, questionId).encode(),
        );
    final chats = find.byType(ChatScreen, skipOffstage: false);
    String visibleSession() =>
        tester.widget<ChatScreen>(find.byType(ChatScreen)).sessionId;

    receive({'type': 'connection', 'state': 'connected', 'host': 'mac'});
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
    await tester.pumpAndSettle();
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

    tapAlert(tap('other'));
    await tester.pumpAndSettle();
    expect(chats, findsNWidgets(2));
    expect(visibleSession(), 'other');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(visibleSession(), 'session');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(chats, findsNothing);
    expect(find.byType(SessionsScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed startup retries without reopening the app', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'pairing': code});
    serviceRunning = false;
    failStart = true;
    await tester.pumpWidget(
      MainApp(startAlerts: ({required onResponse}) async => null),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not start Fluorine.'), findsOneWidget);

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
    expect(find.textContaining('Android settings'), findsOneWidget);
    expect(camera.starts, 1);

    // The permission dialog only makes the app inactive.
    await move([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(camera.starts, 1);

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

    camera.captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
    await tester.pumpAndSettle();
    expect(find.byType(SessionsScreen), findsOneWidget);
    expect(storage.writes, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('launch alert waits for existing pairing to initialize', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'pairing': code});
    final ready = Completer<bool>();
    serviceCheck = ready.future;
    final questionAlert = NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: const AlertTarget('session', 'second').encode(),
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
    expect((chat.sessionId, chat.questionId), ('session', 'second'));
  });
}
