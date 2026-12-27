import 'package:cellpi/connection/host_session.dart';
import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/host.dart';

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

/// Entries have no equality, and arrive as decoded copies of what was sent.
List<Object?> wire(Iterable<dynamic> entries) => [
  for (final entry in entries) entry.toJson(),
];

Question question(String id, String title) => Question(
  id: id,
  kind: QuestionKind.confirm,
  title: title,
  answerable: true,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late CellPiStore store;

  setUp(() {
    mockTask(binding.defaultBinaryMessenger);
    store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
  });

  void load(HistoryMessage history) {
    store.hideChat(store);
    store.showChat(store, sid(history.sessionId));
    fromBroker(history);
  }

  test('a replaced connection and another host cannot touch a session', () {
    void from(String id, String revision, Map<String, Object?> data) {
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback({'hostId': id, 'revision': revision, ...data});
      }
    }

    void ask(String id, String revision, String title) => from(id, revision, {
      'type': 'broker',
      'message': {
        't': 'question',
        'sessionId': 'one',
        'question': question('q', title).toJson(),
      },
    });

    from('linux', '1', {
      'type': 'host',
      'name': 'linux',
      'state': 'connected',
      'host': 'linux',
    });
    ask(hostId, '1', 'On mac?');
    ask('linux', '1', 'On linux?');
    ask(hostId, '0', 'From the replaced pairing');
    ask('windows', '1', 'From an unknown host');

    expect(store.questionsFor(sid('one')).single.title, 'On mac?');
    expect(
      store.questionsFor(localSessionId('linux', 'one')).single.title,
      'On linux?',
    );
    expect(store.questionsFor('one'), isEmpty);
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
    fromBroker(SessionsMessage([one, two]));
    load(HistoryMessage(two.id, [other], [otherQuestion], []));
    load(
      HistoryMessage(one.id, [first, next], [firstQuestion, nextQuestion], []),
    );

    expect(store.itemsFor('missing'), isEmpty);
    expect(store.questionsFor('missing'), isEmpty);
    final items = store.itemsFor(sid(one.id));
    final questions = store.questionsFor(sid(one.id));
    expect(() => items.clear(), throwsUnsupportedError);
    expect(() => questions.clear(), throwsUnsupportedError);

    final revised = item('shared', 'Revised');
    final revisedQuestion = question('shared', 'Revised?');
    fromBroker(ItemMessage(one.id, revised));
    fromBroker(QuestionMessage(one.id, revisedQuestion));
    expect(wire(store.itemsFor(sid(one.id))), wire([revised, next]));
    expect(wire(store.questionsFor(sid(one.id))), wire([revisedQuestion, nextQuestion]));
    expect(wire(items), wire([first, next]));
    expect(wire(questions), wire([firstQuestion, nextQuestion]));

    fromBroker(SessionsMessage([two]));
    expect(store.itemsFor(sid(one.id)), isEmpty);
    expect(store.questionsFor(sid(one.id)), isEmpty);
    expect(wire(store.itemsFor(sid(two.id))), wire([other]));
    expect(wire(store.questionsFor(sid(two.id))), wire([otherQuestion]));
  });

  test('live items retain the most recent 50 distinct items per session', () {
    final one = session('one');
    final two = session('two');
    final history = List.generate(50, (i) => item('$i', 'History'));
    final pending = question('q', 'Pending?');
    final other = item('0', 'In two');
    fromBroker(SessionsMessage([one, two]));
    load(HistoryMessage(two.id, [other], [], []));
    load(HistoryMessage(one.id, history, [pending], []));
    expect(wire(store.itemsFor(sid(one.id))), wire(history));

    for (var i = 0; i < 10; i++) {
      fromBroker(ItemMessage(one.id, item('0', 'Revision $i')));
    }
    final revised = store.itemsFor(sid(one.id));
    expect(revised.first.id, '0');
    expect(revised.first.text, 'Revision 9');
    expect(wire(revised.skip(1)), wire(history.skip(1)));

    final live = List.generate(80, (i) => item('${50 + i}', 'Live'));
    fromBroker(ItemMessage(one.id, live.first));
    expect(wire(store.itemsFor(sid(one.id))), wire([...history.skip(1), live.first]));
    for (final entry in live.skip(1)) {
      fromBroker(ItemMessage(one.id, entry));
    }
    expect(wire(store.itemsFor(sid(one.id))), wire(live.skip(30)));
    expect(wire(store.questionsFor(sid(one.id))), wire([pending]));
    expect(wire(store.itemsFor(sid(two.id))), wire([other]));

    final reopened = [item('reopened', 'From the new snapshot'), live.last];
    load(HistoryMessage(one.id, reopened, [pending], []));
    final afterOpen = item('after-open', 'New live item');
    fromBroker(ItemMessage(one.id, afterOpen));
    expect(wire(store.itemsFor(sid(one.id))), wire([...reopened, afterOpen]));
    expect(wire(store.questionsFor(sid(one.id))), wire([pending]));

    fromBroker(SessionsMessage([two]));
    expect(store.itemsFor(sid(one.id)), isEmpty);
    expect(store.questionsFor(sid(one.id)), isEmpty);
    expect(wire(store.itemsFor(sid(two.id))), wire([other]));
  });

  test('says when the conversation starts before the items held', () {
    final one = session('one');
    final id = sid(one.id);
    final full = List.generate(50, (i) => item('$i', 'History'));
    fromBroker(SessionsMessage([one]));

    load(HistoryMessage(one.id, full, [], []));
    expect(store.earlierOmitted(id), isFalse);
    fromBroker(ItemMessage(one.id, item('0', 'Revised')));
    expect(store.earlierOmitted(id), isFalse);
    fromBroker(ItemMessage(one.id, item('50', 'Live')));
    expect(store.earlierOmitted(id), isTrue);

    load(HistoryMessage(one.id, full, [], []));
    expect(store.earlierOmitted(id), isFalse);
    load(HistoryMessage(one.id, full, [], [], earlier: true));
    expect(store.earlierOmitted(id), isTrue);
  });
}
