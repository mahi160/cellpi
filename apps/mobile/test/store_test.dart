import 'package:fluorine/protocol/messages.dart';
import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

SessionSummary session(String id) => SessionSummary(
  id: id,
  pid: 1,
  cwd: '/work/$id',
  project: id,
  tmux: null,
  model: null,
  status: SessionStatus.idle,
  lastLine: '',
  updatedAt: 0,
);

ChatItem item(String id, String text) =>
    ChatItem(id: id, role: ChatRole.assistant, text: text, ts: 1);

Question question(String id, String title) => Question(
  id: id,
  kind: QuestionKind.confirm,
  title: title,
  answerable: true,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('session reads are ordered, read-only and isolated by ID', () {
    const channel = MethodChannel('flutter_foreground_task/methods');
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = FluorineStore();
    addTearDown(store.dispose);

    final one = session('one');
    final two = session('two');
    final first = item('shared', 'Draft');
    final next = item('next', 'Later');
    final other = item('shared', 'In two');
    final firstQuestion = question('shared', 'First?');
    final nextQuestion = question('next', 'Next?');
    final otherQuestion = question('shared', 'In two?');
    store.apply(SessionsMessage([one, two]));
    store.apply(
      HistoryMessage(one.id, [first, next], [firstQuestion, nextQuestion], []),
    );
    store.apply(HistoryMessage(two.id, [other], [otherQuestion], []));

    expect(store.itemsFor('missing'), isEmpty);
    expect(store.questionsFor('missing'), isEmpty);
    final items = store.itemsFor(one.id);
    final questions = store.questionsFor(one.id);
    expect(() => items.clear(), throwsUnsupportedError);
    expect(() => questions.clear(), throwsUnsupportedError);

    final revised = item('shared', 'Revised');
    final revisedQuestion = question('shared', 'Revised?');
    store.apply(ItemMessage(one.id, revised));
    store.apply(QuestionMessage(one.id, revisedQuestion));
    expect(store.itemsFor(one.id), [revised, next]);
    expect(store.questionsFor(one.id), [revisedQuestion, nextQuestion]);
    expect(items, [first, next]);
    expect(questions, [firstQuestion, nextQuestion]);

    store.apply(SessionsMessage([two]));
    expect(store.itemsFor(one.id), isEmpty);
    expect(store.questionsFor(one.id), isEmpty);
    expect(store.itemsFor(two.id), [other]);
    expect(store.questionsFor(two.id), [otherQuestion]);
  });
}
