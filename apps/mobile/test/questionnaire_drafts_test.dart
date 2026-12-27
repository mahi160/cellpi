import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/screens/sessions_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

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
  const updateChannel = MethodChannel('dev.cellpi/update');
  late CellPiStore store;
  late List<Map<Object?, Object?>> sent;

  setUp(() {
    sent = mockTask(binding.defaultBinaryMessenger);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      updateChannel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    store = CellPiStore();
    hostState('connected');
  });
  tearDown(() {
    store.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(updateChannel, null);
  });

  testWidgets('questionnaire progress is shared by inbox and chat until closure', (
    tester,
  ) async {
    fromBroker(SessionsMessage([session('project')]));
    fromBroker(QuestionMessage('project', questionnaire()));
    final other = Question(
      id: 'other',
      kind: QuestionKind.confirm,
      title: 'Another question',
      answerable: true,
    );
    fromBroker(QuestionMessage('project', other));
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
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isTrue);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2: Details'), findsOneWidget);
    await tester.tap(find.text('Nothing else'));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isTrue);
    await tester.enterText(find.byType(TextField), 'Keep my custom details');
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isFalse);
    expect(find.text('Keep my custom details'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'project').first);
    await tester.pumpAndSettle();
    expect(find.text('2 of 2: Details'), findsOneWidget);
    expect(find.text('Keep my custom details'), findsOneWidget);
    fromBroker(
      HistoryMessage(
        'project',
        [],
        [questionnaire(), other],
        [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Keep my custom details'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Write to pi instead'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Write to pi instead'));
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
    final source = find.widgetWithText(TextButton, 'project').first;
    await tester.ensureVisible(source);
    await tester.pumpAndSettle();
    await tester.tap(source);
    await tester.pumpAndSettle();
    fromBroker(HistoryMessage('project', [], [questionnaire(), other], []));
    fromBroker(const QuestionClosedMessage('project', 'form'));
    await tester.pumpAndSettle();
    expect(find.text('Another question'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Another question'), findsOneWidget);
    fromBroker(const QuestionClosedMessage('project', 'other'));
    fromBroker(QuestionMessage('project', questionnaire()));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2: Direction'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isFalse);
    expect(find.text('Updated from chat'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Back restores and replaces option and custom answers in order', (
    tester,
  ) async {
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
    fromBroker(SessionsMessage([session('project')]));
    fromBroker(QuestionMessage('project', question));
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: sid('project'), store: store)),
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
    // Closed, so the answer's delivery timer reports nothing.
    fromBroker(const QuestionClosedMessage('project', 'revision'));
    await tester.pump(const Duration(seconds: 5));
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
    const firstPrompt = 'How should Pi deploy?';
    const rollout = 'Roll out to one region at a time';
    const detail = 'Keep the previous version ready and check error rates before each new region.';
    const longChoice = 'Wait for the morning shift to review all remaining release notes';
    fromBroker(SessionsMessage([session('project')]));
    fromBroker(QuestionMessage('project', Question(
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
    await tester.pumpWidget(MaterialApp(home: ChatScreen(sessionId: sid('project'), store: store)));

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
    // Closed, so the answer's delivery timer reports nothing.
    fromBroker(const QuestionClosedMessage('project', 'release'));
    await tester.pump(const Duration(seconds: 5));
  });

  final resets = <String, void Function()>{
    'authoritative closure': () =>
        fromBroker(const QuestionClosedMessage('project', 'form')),
    'history omission': () {
      store.showChat(store, sid('project'));
      fromBroker(HistoryMessage('project', [], [], []));
    },
    'session removal': () => fromBroker(SessionsMessage([])),
    'pairing reset': () {
      removeHost();
      hostState('connected');
    },
    'changed item prompt': () => fromBroker(
      QuestionMessage('project', questionnaire(secondPrompt: 'New question?')),
    ),
    'changed item order': () {
      final original = questionnaire();
      fromBroker(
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
    'changed question kind': () => fromBroker(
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
      fromBroker(SessionsMessage([session('project')]));
      fromBroker(QuestionMessage('project', question));
      final draft = store.questionnaireDraftFor(sid('project'), question);
      draft.select(question.items?.first.options.first);
      draft.advance();
      draft.other.text = 'Unsent details';

      entry.value();
      fromBroker(SessionsMessage([session('project')]));
      fromBroker(QuestionMessage('project', question));
      final restarted = store.questionnaireDraftFor(sid('project'), question);
      expect(restarted.step, 0);
      expect(restarted.selection, isNull);
      expect(restarted.other.text, isEmpty);
      expect(restarted.canAdvance, isFalse);
    });
  }

  test('same-schema replay preserves drafts and isolates session/question pairs', () {
    fromBroker(SessionsMessage([session('project'), session('other-project')]));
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
      fromBroker(QuestionMessage(id, question));
      final draft = store.questionnaireDraftFor(sid(id), question);
      draft.select(question.items?.first.options.first);
      draft.advance();
      draft.other.text = text;
    }
    hostState('disconnected');
    hostState('connected');
    for (final (id, question, _) in forms) {
      fromBroker(QuestionMessage(id, Question.fromJson(question.toJson())));
    }
    store.showChat(store, sid('project'));
    fromBroker(HistoryMessage('project', [], [form, another], []));
    for (final (id, question, text) in forms) {
      final draft = store.questionnaireDraftFor(sid(id), question);
      expect(draft.step, 1);
      expect(draft.other.text, text);
    }
    fromBroker(const QuestionClosedMessage('project', 'form'));
    expect(
      store.questionnaireDraftFor(sid('project'), another).other.text,
      'Second draft',
    );
    expect(
      store.questionnaireDraftFor(sid('other-project'), form).other.text,
      'Other session draft',
    );
  });
}
