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
  late FluorineStore store;

  setUp(() {
    const channel = MethodChannel('flutter_foreground_task/methods');
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    store = FluorineStore();
    addTearDown(store.dispose);
  });

  test('session reads are ordered, read-only and isolated by ID', () {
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

  test('live items retain the most recent 50 distinct items per session', () {
    final one = session('one');
    final two = session('two');
    final history = List.generate(50, (i) => item('$i', 'History'));
    final pending = question('q', 'Pending?');
    final other = item('0', 'In two');
    store.apply(SessionsMessage([one, two]));
    store.apply(HistoryMessage(one.id, history, [pending], []));
    store.apply(HistoryMessage(two.id, [other], [], []));
    expect(store.itemsFor(one.id), history);

    for (var i = 0; i < 10; i++) {
      store.apply(ItemMessage(one.id, item('0', 'Revision $i')));
    }
    final revised = store.itemsFor(one.id);
    expect(revised.first.id, '0');
    expect(revised.first.text, 'Revision 9');
    expect(revised.skip(1), history.skip(1));

    final live = List.generate(80, (i) => item('${50 + i}', 'Live'));
    store.apply(ItemMessage(one.id, live.first));
    expect(store.itemsFor(one.id), [...history.skip(1), live.first]);
    for (final entry in live.skip(1)) {
      store.apply(ItemMessage(one.id, entry));
    }
    expect(store.itemsFor(one.id), live.skip(30));
    expect(store.questionsFor(one.id), [pending]);
    expect(store.itemsFor(two.id), [other]);

    final reopened = [item('reopened', 'From the new snapshot'), live.last];
    store.apply(HistoryMessage(one.id, reopened, [pending], []));
    final afterOpen = item('after-open', 'New live item');
    store.apply(ItemMessage(one.id, afterOpen));
    expect(store.itemsFor(one.id), [...reopened, afterOpen]);
    expect(store.questionsFor(one.id), [pending]);

    store.apply(SessionsMessage([two]));
    expect(store.itemsFor(one.id), isEmpty);
    expect(store.questionsFor(one.id), isEmpty);
    expect(store.itemsFor(two.id), [other]);
  });
}
