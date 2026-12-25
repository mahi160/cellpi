import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cellpi/connection/pairing_store.dart';
import 'package:cellpi/notifications/alerts.dart';
import 'package:cellpi/screens/hosts_screen.dart';
import 'package:cellpi/screens/pair_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:cellpi/update/updater.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _deliver(Map<String, Object?> data) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback(data);
  }
}

final _code = jsonEncode({
  'v': 2,
  'k': base64Encode(List.filled(32, 7)),
  'p': 47821,
  'h': ['mac.local'],
  'id': 'b6f535e4-ce71-40b3-ae66-06b102aeeb28',
  'name': 'mac.local',
});

/// A 360x640 phone with text at twice the size.
void _smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const tasks = MethodChannel('flutter_foreground_task/methods');

  void mock(MethodChannel channel, Future<Object?> Function(MethodCall) reply) {
    messenger.setMockMethodCallHandler(channel, reply);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    // Saving a host asks Android for the model.
    mock(const MethodChannel('dev.cellpi/update'), (_) async => 'Phone');
  });

  testWidgets('a newcomer sees the setup steps and can copy them', (
    tester,
  ) async {
    _smallPhone(tester);
    final semantics = tester.ensureSemantics();
    final copied = <Object?>[];
    mock(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text']);
      }
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: PairScreen(onPaired: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final tooltip in [
      'Copy pi install npm:pi-cellpi',
      'Copy /cellpi pair',
    ]) {
      await tester.ensureVisible(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Copy link'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, [
      'pi install npm:pi-cellpi',
      '/cellpi pair',
      'https://github.com/mahi160/cellpi',
    ]);

    ScaffoldMessenger.of(tester.element(find.byType(PairScreen)))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Paste pairing code'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.text('Paste pairing code'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel(RegExp('Pairing code')), findsWidgets);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('a saved host hides the setup steps', (tester) async {
    await savedHosts.add(parsePairingCode(_code)!);
    await tester.pumpWidget(MaterialApp(home: PairScreen(onPaired: () {})));
    await tester.pumpAndSettle();
    expect(find.text('/cellpi pair'), findsOneWidget);
    expect(find.text('pi install npm:pi-cellpi'), findsNothing);
  });

  testWidgets('a pasted code pairs like a scan and bad text is not echoed', (
    tester,
  ) async {
    var paired = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    PairScreen(manageHost: true, onPaired: () => paired++),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    mock(tasks, (call) async => call.method == 'isRunningService' ? true : null);
    Future<void> paste(String text) async {
      await tester.ensureVisible(find.text('Paste pairing code'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paste pairing code'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.autofillHints, isNull);
      await tester.enterText(find.byType(TextField), text);
      await tester.tap(find.text('Pair'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await paste('secret nonsense');
    expect(find.text('Not a CellPi pairing code. Copy all of it.'), findsOne);
    expect(find.textContaining('secret'), findsOne); // only the field itself
    expect(await savedHosts.load(), isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Wrapped by the terminal, mid-value.
    final wrapped = '  ${_code.substring(0, 25)}\n  ${_code.substring(25)}\n';
    await paste(wrapped);
    expect(paired, 1);
    expect((await savedHosts.load()).single.pairing?.payload.hosts, ['mac.local']);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await paste(_code);
    expect(find.text('This host is already saved.'), findsOne);
    expect(paired, 1);
  });

  testWidgets('a host removed while disconnected leaves the store', (
    tester,
  ) async {
    final saved = await savedHosts.add(parsePairingCode(_code)!);
    mock(tasks, (call) async {
      return call.method == 'isRunningService' ? false : null;
    });
    final store = CellPiStore();
    addTearDown(store.dispose);
    _deliver({
      'type': 'host',
      'hostId': saved.id,
      'revision': saved.pairingRevision,
      'name': saved.name,
      'color': 0,
      'state': 'disconnected',
      'host': null,
    });
    await tester.pumpWidget(MaterialApp(home: HostsScreen(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage mac.local'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(store.hosts, isEmpty);
    expect(find.text('mac.local'), findsNothing);
  });

  testWidgets('says alerts are off until Android allows them', (tester) async {
    alertsEnabled = true;
    addTearDown(() => alertsEnabled = false);
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    var allowed = false;
    final calls = <String>[];
    mock(const MethodChannel('dexterous.com/flutter/local_notifications'), (
      call,
    ) async {
      calls.add(call.method);
      return call.method == 'areNotificationsEnabled' ? allowed : true;
    });
    final store = CellPiStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SessionsScreen(store: store, checkRelease: () async => null),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open notification settings'));
    await tester.pumpAndSettle();
    expect(calls, contains('openAppNotificationSettings'));

    allowed = true;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Open notification settings'), findsNothing);
  });

  test('a silent release server fails the update check', () async {
    HttpOverrides.global = null;
    mock(const MethodChannel('dev.cellpi/update'), (_) async => '1.0.0');
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) => addTearDown(socket.destroy));
    await expectLater(
      checkForUpdate(
        from: Uri.parse('http://127.0.0.1:${server.port}/'),
        patience: const Duration(milliseconds: 300),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });
}
