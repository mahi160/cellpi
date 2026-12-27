import 'dart:convert';

import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/widgets/composer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('the working composer prioritizes input and actions above the keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(660, 424);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final messages = mockTask(tester.binding.defaultBinaryMessenger);
    List<Object?> sent() => [
      for (final message in messages)
        if (message case {'t': 'prompt' || 'abort'}) message,
    ];
    final store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    fromBroker(SessionsMessage([
      SessionSummary(
        id: 's', pid: 1, cwd: '/work/build', project: 'Build', tmux: null,
        model: null, status: SessionStatus.working, lastLine: '', updatedAt: 0,
      ),
    ]));
    await tester.pumpWidget(MaterialApp(home: ChatScreen(sessionId: sid('s'), store: store)));
    await tester.pump();
    fromBroker(HistoryMessage('s', [], [], [
      for (var i = 0; i < 24; i++)
        SlashCommand(
          name: 'build-$i',
          description: 'Build target $i with the configuration from the current workspace and report the output.',
          source: SlashCommandSource.extension,
        ),
    ]));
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
    expect(sent(), isEmpty);

    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    // Too short for everything at once: the reason is a scroll away.
    await tester.ensureVisible(busy);
    await tester.pumpAndSettle();
    expect(busy.hitTestable(), findsOneWidget);
    expect(stop.hitTestable(), findsOneWidget);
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
    expect(sent(), [
      {
        't': 'prompt',
        'sessionId': 's',
        'text': multiline,
        'deliverAs': 'steer',
        'requestId': isA<String>(),
      },
      {'t': 'abort', 'sessionId': 's'},
    ]);
    removeHost();
  });

  for (final (name, size, keyboard, scale) in [
    ('short landscape', const Size(568, 320), 160.0, 1.0),
    ('a narrow phone with large text', const Size(320, 568), 260.0, 2.0),
  ]) {
    testWidgets('everything in the composer is reachable on $name', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final messages = mockTask(tester.binding.defaultBinaryMessenger);
      final store = CellPiStore();
      addTearDown(store.dispose);
      hostState('connected');
      fromBroker(SessionsMessage([
        SessionSummary(
          id: 's', pid: 1, cwd: '/work', project: 'Build', tmux: null,
          model: null, status: SessionStatus.working, lastLine: '',
          updatedAt: 0, images: true,
        ),
      ]));
      await tester.pumpWidget(
        MaterialApp(home: ChatScreen(sessionId: sid('s'), store: store)),
      );
      await tester.pump();
      fromBroker(HistoryMessage('s', [], [
        Question(
          id: 'q', kind: QuestionKind.confirm, title: 'Continue?',
          answerable: true,
        ),
      ], []));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Write to pi instead'));
      await tester.pumpAndSettle();

      final field = find.byType(TextField);
      final stop = find.byTooltip('Stop run');
      final send = find.byTooltip('Send prompt');
      final draft = store.promptDraftFor(sid('s'));
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      draft.images.value = List.filled(4, png);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      await tester.showKeyboard(field);
      await tester.enterText(field, 'one\ntwo\nthree\nfour\nfive');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      void expectCaretInView() {
        final editable = tester
            .state<EditableTextState>(find.byType(EditableText))
            .renderEditable;
        final caret = editable.getLocalRectForCaret(
          const TextPosition(offset: 23),
        );
        final view = tester.getRect(
          find.ancestor(of: field, matching: find.byType(SingleChildScrollView)),
        );
        final at = editable.localToGlobal(caret.center);
        expect(view.contains(at), isTrue, reason: '$at outside $view');
      }

      expectCaretInView();
      await tester.ensureVisible(send);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pump();
      final requestId = messages.lastWhere(
        (message) => message['t'] == 'prompt',
      )['requestId']! as String;
      fromBroker(PromptResultMessage(
        's', requestId, PromptOutcome.rejected, error: 'Refused.',
      ));
      await tester.pumpAndSettle();
      for (final control in [
        find.byTooltip('Remove image 1'),
        find.text('Back to the question'),
        find.text('Refused.'),
        send,
        field,
      ]) {
        await tester.ensureVisible(control);
        await tester.pumpAndSettle();
        expect(control.hitTestable(), findsOneWidget, reason: '$control');
        expect(stop.hitTestable(), findsOneWidget);
      }
      for (final control in [stop, send, find.byTooltip('Remove image 1')]) {
        final button = find.ancestor(
          of: control,
          matching: find.byType(IconButton),
          matchRoot: true,
        );
        expect(
          tester.getSize(button.first).shortestSide,
          greaterThanOrEqualTo(48),
        );
      }
      removeHost();
    });
  }
}
