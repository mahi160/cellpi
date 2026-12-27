import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  for (final (orientation, size, inset) in [
    ('portrait', const Size(390, 740), 310.0),
    ('landscape', const Size(740, 390), 168.0),
  ]) {
    for (final inbox in [true, false]) {
      testWidgets('${inbox ? 'inbox' : 'chat'} sheet with keyboard in $orientation', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final sent = mockTask(tester.binding.defaultBinaryMessenger);
        List<Object?> answers() => [
          for (final message in sent)
            if (message case {'t': 'answer', 'value': final Object? value}) value,
        ];
        final store = CellPiStore();
        addTearDown(store.dispose);
        hostState('connected');
        fromBroker(SessionsMessage([
          SessionSummary(id: 's', pid: 1, cwd: '/build', project: 'Release',
            tmux: null, model: null, status: SessionStatus.waiting, lastLine: '', updatedAt: 0),
        ]));
        final question = Question(
          id: 'q',
          kind: inbox ? QuestionKind.input : QuestionKind.questionnaire,
          title: 'Release preparation',
          message: List.filled(8, 'Check the artifacts before moving to the next stage.').join(' '),
          answerable: true,
          items: inbox ? null : [
            QuestionnaireItem(
              id: 'target', label: 'Target', prompt: 'Where should the artifacts go?',
              options: [for (var i = 1; i <= 8; i++) QuestionOption(value: '$i', label: 'Build environment $i')],
              allowOther: true,
            ),
          ],
        );
        if (inbox) {
          fromBroker(QuestionMessage('s', question));
        }
        await tester.pumpWidget(MaterialApp(
          home: inbox
              ? SessionsScreen(store: store, checkRelease: () async => (
                  version: '1.2.3', apk: Uri.https('example.test', '/cellpi.apk'),
                ))
              : ChatScreen(sessionId: sid('s'), store: store),
        ));
        if (!inbox) {
          await tester.pump();
          fromBroker(HistoryMessage('s', [], [question], []));
        }
        await tester.pumpAndSettle();
        if (inbox) expect(find.text('CellPi 1.2.3 is available'), findsOneWidget);

        final field = find.byType(TextField);
        await tester.ensureVisible(field);
        await tester.enterText(field, 'Preview');
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        expect(tester.getCenter(field).dy, lessThan(size.height - inset));
        expect(field.hitTestable(), findsOneWidget);
        final action = inbox ? find.byTooltip('Send answer') : find.text('Submit');
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(answers(), hasLength(1));
        expect(answers().single, inbox ? 'Preview' : [
          {'id': 'target', 'value': 'Preview', 'label': 'Preview'},
        ]);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
