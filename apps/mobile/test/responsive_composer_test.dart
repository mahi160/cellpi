import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/widgets/composer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the working composer prioritizes input and actions above the keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(660, 424);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    const task = MethodChannel('flutter_foreground_task/methods');
    final bus = tester.binding.defaultBinaryMessenger;
    final sent = <Object?>[];
    bus.setMockMethodCallHandler(task, (call) async {
      if (call.arguments case {'t': 'prompt' || 'abort'}) {
        sent.add(call.arguments);
      }
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(task, null));
    final store = CellPiStore();
    addTearDown(store.dispose);
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    }
    store.apply(SessionsMessage([
      SessionSummary(
        id: 's', pid: 1, cwd: '/work/build', project: 'Build', tmux: null,
        model: null, status: SessionStatus.working, lastLine: '', updatedAt: 0,
      ),
    ]));
    store.apply(HistoryMessage('s', [], [], [
      for (var i = 0; i < 24; i++)
        SlashCommand(
          name: 'build-$i',
          description: 'Build target $i with the configuration from the current workspace and report the output.',
          source: SlashCommandSource.extension,
        ),
    ]));
    await tester.pumpWidget(MaterialApp(home: ChatScreen(sessionId: 's', store: store)));
    final field = find.byType(TextField);
    final send = find.byTooltip('Send prompt');
    final stop = find.byTooltip('Stop run');
    final suggestions = find.descendant(of: find.byType(Composer), matching: find.byType(ListView));
    final busy = find.text('Pi is busy. Wait before sending a command.');

    await tester.enterText(field, '/build-');
    tester.view.viewInsets = const FakeViewPadding(bottom: 118);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(suggestions, findsOneWidget);
    expect(field.hitTestable(), findsOneWidget);
    expect(stop.hitTestable(), findsOneWidget);
    final last = find.text('/build-23');
    await tester.scrollUntilVisible(last, 72, scrollable: find.descendant(
      of: suggestions,
      matching: find.byType(Scrollable),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(last);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, '/build-23 ');
    expect(busy.hitTestable(), findsOneWidget);
    expect(tester.widget<IconButton>(find.ancestor(of: send, matching: find.byType(IconButton))).onPressed, isNull);
    expect(sent, isEmpty);

    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    expect(busy.hitTestable(), findsOneWidget);
    await tester.enterText(field, '/build-');
    await tester.pumpAndSettle();
    expect(suggestions.hitTestable(), findsNothing);

    await tester.tap(find.byTooltip('Delivery: Follow-up'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Steer'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delivery: Steer'), findsOneWidget);

    const multiline = 'Keep checking the build.\nReport compiler warnings.\nCompare with yesterday.\nSummarize the output.\nWait for my reply.';
    await tester.enterText(field, multiline);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final control in [field, send, stop]) {
      expect(control.hitTestable(), findsOneWidget);
      expect(tester.getCenter(control).dy, lessThan(204));
    }
    await tester.tap(send);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(sent, [
      {
        't': 'prompt',
        'sessionId': 's',
        'text': multiline,
        'deliverAs': 'steer',
        'requestId': isA<String>(),
      },
      {'t': 'abort', 'sessionId': 's'},
    ]);
    store.resetPairing();
  });
}
