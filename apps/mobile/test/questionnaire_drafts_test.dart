import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/screens/chat_screen.dart';
import 'package:fluorine/screens/sessions_screen.dart';
import 'package:fluorine/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Question questionnaire({String secondPrompt = 'Anything else?'}) => Question(
  id: 'form',
  kind: QuestionKind.questionnaire,
  title: 'Plan the work',
  answerable: true,
  items: [
    QuestionnaireItem(
      id: 'direction',
      label: 'Direction',
      prompt: 'Which approach?',
      options: const [QuestionOption(value: 'small', label: 'Small steps')],
      allowOther: false,
    ),
    QuestionnaireItem(
      id: 'details',
      label: 'Details',
      prompt: secondPrompt,
      options: const [QuestionOption(value: 'none', label: 'Nothing else')],
      allowOther: true,
    ),
  ],
);

SessionSummary session(String id) => SessionSummary(
  id: id,
  pid: 1,
  cwd: '/work/$id',
  project: id,
  tmux: null,
  model: null,
  status: SessionStatus.waiting,
  lastLine: '',
  updatedAt: 0,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const taskChannel = MethodChannel('flutter_foreground_task/methods');
  const updateChannel = MethodChannel('dev.fluorine/update');
  late FluorineStore store;
  late List<Object?> sent;

  setUp(() {
    sent = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(taskChannel, (
      call,
    ) async {
      if (call.method == 'sendData') sent.add(call.arguments);
      return null;
    });
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      updateChannel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    store = FluorineStore();
  });
  tearDown(() {
    store.dispose();
    for (final channel in [taskChannel, updateChannel]) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    }
  });

  testWidgets('questionnaire progress is shared by dock and chat until closure', (
    tester,
  ) async {
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    }
    store.apply(SessionsMessage([session('project')]));
    store.apply(QuestionMessage('project', questionnaire()));
    final other = Question(
      id: 'other',
      kind: QuestionKind.confirm,
      title: 'Another question',
      answerable: true,
    );
    store.apply(QuestionMessage('project', other));
    await tester.pumpWidget(
      MaterialApp(
        home: SessionsScreen(store: store),
        routes: {
          ChatScreen.route: (context) {
            final id = ModalRoute.of(context)?.settings.arguments;
            if (id is! String) throw StateError('Missing session ID');
            return ChatScreen(sessionId: id, store: store);
          },
        },
      ),
    );
    await tester.tap(find.text('Small steps'));
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous question'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isTrue);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2: Details'), findsOneWidget);
    await tester.tap(find.text('Nothing else'));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous question'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isTrue);
    await tester.enterText(find.byType(TextField), 'Keep my custom details');
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isFalse);
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous question'));
    await tester.pumpAndSettle();
    expect(find.text('Keep my custom details'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'project'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2: Details'), findsOneWidget);
    expect(find.text('Keep my custom details'), findsOneWidget);
    store.apply(
      HistoryMessage(
        'project',
        [],
        [questionnaire(), other],
        [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Keep my custom details'), findsOneWidget);
    await tester.ensureVisible(find.text('Write to pi instead'));
    await tester.tap(find.text('Write to pi instead'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to the question'));
    await tester.pumpAndSettle();
    expect(find.text('Keep my custom details'), findsOneWidget);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Updated from chat');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('2 of 2: Details'), findsOneWidget);
    expect(find.text('Updated from chat'), findsOneWidget);
    await tester.ensureVisible(find.text('Submit'));
    await tester.tap(find.text('Submit'));
    await tester.pump();
    expect(
      sent.whereType<Map>().where((message) => message['t'] == 'answer'),
      [
        {
          't': 'answer',
          'sessionId': 'project',
          'questionId': 'form',
          'value': [
            {'id': 'direction', 'value': 'small', 'label': 'Small steps'},
            {
              'id': 'details',
              'value': 'Updated from chat',
              'label': 'Updated from chat',
            },
          ],
        },
      ],
    );
    expect(find.text('Updated from chat'), findsOneWidget);
    final source = find.widgetWithText(TextButton, 'project');
    await tester.ensureVisible(source);
    await tester.tap(source);
    await tester.pumpAndSettle();
    store.apply(HistoryMessage('project', [], [questionnaire(), other], []));
    store.apply(const QuestionClosedMessage('project', 'form'));
    await tester.pumpAndSettle();
    expect(find.text('Another question'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Another question'), findsOneWidget);
    store.apply(const QuestionClosedMessage('project', 'other'));
    store.apply(QuestionMessage('project', questionnaire()));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2: Direction'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isFalse);
    expect(find.text('Updated from chat'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Back restores and replaces option and custom answers in order', (
    tester,
  ) async {
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    }
    final question = Question(
      id: 'revision',
      kind: QuestionKind.questionnaire,
      title: 'Review the plan',
      answerable: true,
      items: [
        for (final name in ['First', 'Second', 'Third', 'Fourth'])
          QuestionnaireItem(
            id: name.toLowerCase(),
            label: name,
            prompt: '$name step',
            options: [
              QuestionOption(value: 'original', label: '$name original'),
              QuestionOption(value: 'revised', label: '$name revised'),
            ],
            allowOther: true,
          ),
      ],
    );
    store.apply(QuestionMessage('project', question));
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: 'project', store: store)),
    );
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> type(String text) async {
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    expect(find.text('Back'), findsNothing);
    await tap('First original');
    await tap('Next');
    await type('Original custom');
    await tap('Next');
    await tap('Third original');
    await tap('Next');
    await type('Final unsent');
    await tap('Back');
    expect(find.text('3 of 4: Third'), findsOneWidget);
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Third original')).selected,
      isTrue,
    );
    await tap('Back');
    expect(find.text('Original custom'), findsOneWidget);
    await type('Revised custom');
    await tap('Back');
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'First original')).selected,
      isTrue,
    );
    expect(find.text('Back'), findsNothing);
    await tap('First revised');
    await tap('Next');
    expect(find.text('Revised custom'), findsOneWidget);
    await tap('Next');
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Third original')).selected,
      isTrue,
    );
    await tap('Next');
    expect(find.text('Final unsent'), findsOneWidget);
    expect(
      sent.whereType<Map>().where((message) => message['t'] == 'answer'),
      isEmpty,
    );
    await tap('Submit');
    expect(
      sent.whereType<Map>().where((message) => message['t'] == 'answer'),
      [
        {
          't': 'answer',
          'sessionId': 'project',
          'questionId': 'revision',
          'value': [
            {'id': 'first', 'value': 'revised', 'label': 'First revised'},
            {'id': 'second', 'value': 'Revised custom', 'label': 'Revised custom'},
            {'id': 'third', 'value': 'original', 'label': 'Third original'},
            {'id': 'fourth', 'value': 'Final unsent', 'label': 'Final unsent'},
          ],
        },
      ],
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows current questionnaire context and preserves described choices', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
      callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
    }
    const firstPrompt = 'How should Pi deploy?';
    const rollout = 'Roll out to one region at a time';
    const detail = 'Keep the previous version ready and check error rates before each new region.';
    const longChoice = 'Wait for the morning shift to review all remaining release notes';
    store.apply(QuestionMessage('project', Question(
      id: 'release',
      kind: QuestionKind.questionnaire,
      title: firstPrompt,
      answerable: true,
      items: [
        QuestionnaireItem(
          id: 'strategy', label: 'Strategy', prompt: firstPrompt,
          options: const [
            QuestionOption(value: 'rolling', label: rollout, description: detail),
            QuestionOption(value: 'now', label: 'All at once'),
          ],
          allowOther: false,
        ),
        QuestionnaireItem(
          id: 'timing', label: 'Timing', prompt: 'When should it start?',
          options: const [QuestionOption(value: 'later', label: longChoice)],
          allowOther: true,
        ),
      ],
    )));
    await tester.pumpWidget(MaterialApp(home: ChatScreen(sessionId: 'project', store: store)));

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('1 of 2: Strategy'), findsOneWidget);
    expect(find.text(firstPrompt), findsOneWidget);
    final choice = find.widgetWithText(RadioListTile<QuestionOption>, rollout);
    expect(find.descendant(of: choice, matching: find.text(detail)), findsOneWidget);
    expect(tester.getSize(find.text(detail)).height, greaterThan(tester.getSize(find.text('All at once')).height));
    await tap(choice);
    await tap(find.text('Next'));
    expect(find.text('2 of 2: Timing'), findsOneWidget);
    expect(find.text('When should it start?'), findsOneWidget);
    expect(find.text(firstPrompt), findsNothing);
    expect(find.text(detail), findsNothing);
    await tap(find.widgetWithText(RadioListTile<QuestionOption>, longChoice));
    final other = find.byType(TextField);
    await tester.ensureVisible(other);
    await tester.enterText(other, 'After the maintenance window');
    await tester.pumpAndSettle();
    await tap(find.text('Back'));
    expect(tester.widget<RadioListTile<QuestionOption>>(choice).selected, isTrue);
    await tap(find.text('Next'));
    expect(find.text('After the maintenance window'), findsOneWidget);
    await tap(find.text('Submit'));
    expect(sent.whereType<Map>().where((message) => message['t'] == 'answer'), [
      {
        't': 'answer',
        'sessionId': 'project',
        'questionId': 'release',
        'value': [
          {'id': 'strategy', 'value': 'rolling', 'label': rollout},
          {'id': 'timing', 'value': 'After the maintenance window', 'label': 'After the maintenance window'},
        ],
      },
    ]);
    expect(tester.takeException(), isNull);
  });

  final resets = <String, void Function()>{
    'authoritative closure': () =>
        store.apply(const QuestionClosedMessage('project', 'form')),
    'history omission': () =>
        store.apply(HistoryMessage('project', [], [], [])),
    'session removal': () => store.apply(SessionsMessage([])),
    'pairing reset': () => store.resetPairing(),
    'changed item prompt': () => store.apply(
      QuestionMessage('project', questionnaire(secondPrompt: 'New question?')),
    ),
    'changed item order': () {
      final original = questionnaire();
      store.apply(
        QuestionMessage(
          'project',
          Question(
            id: original.id,
            kind: original.kind,
            title: original.title,
            answerable: true,
            items: original.items?.reversed.toList(),
          ),
        ),
      );
    },
    'changed question kind': () => store.apply(
      QuestionMessage(
        'project',
        Question(
          id: 'form',
          kind: QuestionKind.confirm,
          title: 'Different question',
          answerable: true,
        ),
      ),
    ),
  };
  for (final entry in resets.entries) {
    test('draft restarts after ${entry.key}', () {
      final question = questionnaire();
      store.apply(SessionsMessage([session('project')]));
      store.apply(QuestionMessage('project', question));
      final draft = store.questionnaireDraftFor('project', question);
      draft.select(question.items?.first.options.first);
      draft.advance();
      draft.other.text = 'Unsent details';

      entry.value();
      store.apply(SessionsMessage([session('project')]));
      store.apply(QuestionMessage('project', question));
      final restarted = store.questionnaireDraftFor('project', question);
      expect(restarted.step, 0);
      expect(restarted.selection, isNull);
      expect(restarted.other.text, isEmpty);
      expect(restarted.canAdvance, isFalse);
    });
  }

  test('same-schema replay preserves drafts and isolates session/question pairs', () {
    void connection(String state) {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback({'type': 'connection', 'state': state, 'host': 'mac'});
      }
    }

    connection('connected');
    store.apply(SessionsMessage([session('project'), session('other-project')]));
    final form = questionnaire();
    final another = Question(
      id: 'another-form',
      kind: form.kind,
      title: form.title,
      items: form.items,
      answerable: true,
    );
    final forms = [
      ('project', form, 'First draft'),
      ('project', another, 'Second draft'),
      ('other-project', form, 'Other session draft'),
    ];
    for (final (id, question, text) in forms) {
      store.apply(QuestionMessage(id, question));
      final draft = store.questionnaireDraftFor(id, question);
      draft.select(question.items?.first.options.first);
      draft.advance();
      draft.other.text = text;
    }
    connection('disconnected');
    connection('connected');
    for (final (id, question, _) in forms) {
      store.apply(QuestionMessage(id, Question.fromJson(question.toJson())));
    }
    store.apply(HistoryMessage('project', [], [form, another], []));
    for (final (id, question, text) in forms) {
      final draft = store.questionnaireDraftFor(id, question);
      expect(draft.step, 1);
      expect(draft.other.text, text);
    }
    store.apply(const QuestionClosedMessage('project', 'form'));
    expect(
      store.questionnaireDraftFor('project', another).other.text,
      'Second draft',
    );
    expect(
      store.questionnaireDraftFor('other-project', form).other.text,
      'Other session draft',
    );
  });
}
