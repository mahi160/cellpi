import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../connection/connector.dart';
import '../connection/host_session.dart';
import '../connection/task.dart';
import '../protocol/json.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';
import 'prompt_draft.dart';
import 'questionnaire_draft.dart';

const _unconfirmed =
    "Couldn't confirm that Pi got this. Check the chat before sending again.";

enum ChatHistoryState { reconnecting, waiting, loading, loaded, failed, ended }

typedef HostConnection = ({
  String name,
  String revision,
  int color,
  BrokerStatus status,
  bool paired,
});

class _Changes extends ChangeNotifier {
  bool get watched => hasListeners;
  void publish() => notifyListeners();
}

class CellPiStore {
  static const _chatItemLimit = 50;
  static const _searching = (state: BrokerState.connecting, host: null);

  CellPiStore() {
    FlutterForegroundTask.addTaskDataCallback(_receive);
    FlutterForegroundTask.sendDataToTask(attachUi);
  }

  final _connection = ValueNotifier<BrokerStatus>(_searching);
  final _directory = _Changes();
  final _storageFailed = ValueNotifier(false);
  final _hostChanges = ValueNotifier<Map<String, HostConnection>>(const {});
  final _hostSessions = <String, List<SessionSummary>>{};
  final _authoritativeHosts = <String>{};
  final _hostSupportsClose = <String, bool>{};
  final _startHosts = <String>{};
  final _requests =
      <String, ({String hostId, Completer<BrokerMessage?> done})>{};
  var _nextRequestId = 0;
  final _questionReplay = <String, Set<(String, String)>>{};
  final _chatChanges = <String, _Changes>{};
  bool _isPaired = false;
  bool _hasDirectory = false;
  Object? _visibleChatOwner;
  String? _visibleChat;
  int _nextHistoryId = 0;
  final _pendingHistory = <String, ({String id, Timer timer})>{};
  final _historyResults = <String, ChatHistoryState>{};
  List<SessionSummary> _sessions = const [];
  Map<String, SessionSummary> _sessionsById = const {};
  final _items = <String, Map<String, ChatItem>>{};
  final _earlier = <String>{};
  final _questions = <String, Map<String, Question>>{};
  final _commands = <String, List<SlashCommand>>{};
  final _models = <String, List<ModelOption>>{};
  final _questionnaireDrafts = <(String, String), QuestionnaireDraft>{};
  final _prompts = <String, PromptDraft>{};
  var _nextPromptId = 0;
  /// Answers the service has not reported on, by session and question.
  final _answers =
      <(String, String), ({Timer timeout, void Function(String) failed})>{};
  /// Pending questions in the order they were first received.
  final _asked = <(String, String)>{};
  Iterable<(String, String)> get askedQuestions => _asked;
  final _modelPicks = <String, ({String model, Timer timeout})>{};

  BrokerStatus get connection => _connection.value;
  ValueListenable<BrokerStatus> get connectionChanges => _connection;
  Listenable get directoryChanges => _directory;
  /// The service could not read saved hosts, so it may be using old ones.
  ValueListenable<bool> get storageFailed => _storageFailed;
  void retryStorage() => FlutterForegroundTask.sendDataToTask(reloadHosts);
  bool get isPaired => _isPaired;
  Map<String, HostConnection> get hosts => _hostChanges.value;
  ValueListenable<Map<String, HostConnection>> get hostChanges => _hostChanges;

  String? hostNameFor(String sessionId) =>
      hosts[splitSessionId(sessionId)?.hostId]?.name;

  int? hostColorFor(String sessionId) =>
      hosts[splitSessionId(sessionId)?.hostId]?.color;

  BrokerStatus connectionFor(String sessionId) {
    return hosts[splitSessionId(sessionId)?.hostId]?.status ??
        (state: BrokerState.disconnected, host: null);
  }

  /// Connected hosts that can start pi.
  List<String> get startHosts => [
    for (final MapEntry(:key, :value) in hosts.entries)
      if (value.status.state == BrokerState.connected &&
          _startHosts.contains(key))
        key,
  ];

  /// Null when the host did not answer.
  Future<List<String>?> folders(String hostId, String query) async {
    final reply = await _request(
      hostId,
      const Duration(seconds: 10),
      (id) => FoldersMessage(id, query),
    );
    return reply is FoldersResultMessage ? reply.folders : null;
  }

  Future<({String? sessionId, String? error, bool needsTrust})> startPi(
    String hostId,
    String path, {
    bool trust = false,
  }) async {
    final reply = await _request(
      hostId,
      const Duration(seconds: 30),
      (id) => StartMessage(id, path, trust: trust),
    );
    if (reply is! StartResultMessage) {
      return (
        sessionId: null,
        error: "Couldn't confirm that pi started. Check the session list.",
        needsTrust: false,
      );
    }
    return (
      sessionId: reply.sessionId,
      error: reply.error,
      needsTrust: reply.needsTrust,
    );
  }

  Future<BrokerMessage?> _request(
    String hostId,
    Duration timeout,
    AppMessage Function(String id) message,
  ) async {
    final host = hosts[hostId];
    if (host == null || host.status.state != BrokerState.connected) return null;
    final id = '${++_nextRequestId}';
    final done = Completer<BrokerMessage?>();
    _requests[id] = (hostId: hostId, done: done);
    FlutterForegroundTask.sendDataToTask({
      'hostId': hostId,
      'revision': host.revision,
      'message': message(id).toJson(),
    });
    final timer = Timer(timeout, () => _finishRequest(id, null));
    try {
      return await done.future;
    } finally {
      timer.cancel();
    }
  }

  void _finishRequest(String id, BrokerMessage? reply) =>
      _requests.remove(id)?.done.complete(reply);

  VoidCallback listenToChat(String sessionId, VoidCallback listener) {
    final changes = _chatChanges.putIfAbsent(sessionId, _Changes.new);
    changes.addListener(listener);
    return () {
      changes.removeListener(listener);
      _releaseChatChanges(sessionId, changes);
    };
  }

  @visibleForTesting
  int get watchedChatCount => _chatChanges.length;

  void _notifyChat(String sessionId) {
    final changes = _chatChanges[sessionId];
    if (changes == null) return;
    changes.publish();
    _releaseChatChanges(sessionId, changes);
  }

  void _releaseChatChanges(String sessionId, _Changes changes) {
    if (changes.watched || _chatChanges[sessionId] != changes) return;
    _chatChanges.remove(sessionId);
    changes.dispose();
    _releaseDraft(sessionId);
  }

  ChatHistoryState historyState(String sessionId) {
    final scope = splitSessionId(sessionId);
    if (scope == null || !hosts.containsKey(scope.hostId)) {
      return ChatHistoryState.ended;
    }
    if (connectionFor(sessionId).state != BrokerState.connected) {
      return ChatHistoryState.reconnecting;
    }
    if (!_authoritativeHosts.contains(scope.hostId)) {
      return ChatHistoryState.waiting;
    }
    if (!_sessionsById.containsKey(sessionId)) return ChatHistoryState.ended;
    return _historyResults[sessionId] ?? ChatHistoryState.loading;
  }

  /// False from a reconnect until the host has listed this session again.
  bool isCurrent(String sessionId) {
    final scope = splitSessionId(sessionId);
    return connectionFor(sessionId).state == BrokerState.connected &&
        _authoritativeHosts.contains(scope?.hostId) &&
        _sessionsById.containsKey(sessionId);
  }

  /// A cached question is not answerable until the host has sent it again.
  bool canAnswer(String sessionId, String questionId) {
    return isCurrent(sessionId) &&
        _questions[sessionId]?.containsKey(questionId) == true &&
        _questionReplay[splitSessionId(sessionId)?.hostId]?.contains((
              sessionId,
              questionId,
            )) !=
            false;
  }

  List<SessionSummary> get sessions => _sessions;
  SessionSummary? sessionFor(String sessionId) => _sessionsById[sessionId];

  List<ChatItem> itemsFor(String sessionId) {
    final items = _items[sessionId];
    return items == null ? const [] : List.unmodifiable(items.values);
  }

  /// Whether the conversation starts before [itemsFor].
  bool earlierOmitted(String sessionId) => _earlier.contains(sessionId);

  List<Question> questionsFor(String sessionId) {
    final questions = _questions[sessionId];
    return questions == null ? const [] : List.unmodifiable(questions.values);
  }

  List<SlashCommand> commandsFor(String sessionId) =>
      _commands[sessionId] ?? const [];

  /// Empty when the session's model can't be changed from the phone.
  List<ModelOption> modelsFor(String sessionId) =>
      _models[sessionId] ?? const [];

  QuestionnaireDraft questionnaireDraftFor(String sessionId, Question question) {
    final key = (sessionId, question.id);
    final items = question.items ?? const <QuestionnaireItem>[];
    final prompt = _inputPrompt(question);
    final draft = _questionnaireDrafts[key];
    if (draft != null && draft.matches(items, prompt)) return draft;
    draft?.dispose();
    return _questionnaireDrafts[key] = QuestionnaireDraft(items, prompt);
  }

  // A plain input has no items, so its wording identifies what was typed for.
  static String _inputPrompt(Question question) =>
      question.kind == QuestionKind.input
      ? jsonEncode([question.title, question.message, question.placeholder])
      : '';

  void _discardDraftsWhere(
    bool Function((String, String), QuestionnaireDraft) test,
  ) {
    _questionnaireDrafts.removeWhere((key, draft) {
      if (!test(key, draft)) return false;
      draft.dispose();
      return true;
    });
  }

  void _reconcileDrafts(String sessionId, {String? questionId}) {
    _discardDraftsWhere((key, draft) {
      if (key.$1 != sessionId ||
          (questionId != null && key.$2 != questionId)) {
        return false;
      }
      final question = _questions[sessionId]?[key.$2];
      return question == null ||
          (question.kind != QuestionKind.questionnaire &&
              question.kind != QuestionKind.input) ||
          !draft.matches(question.items ?? const [], _inputPrompt(question));
    });
  }

  void _receive(Object data) {
    if (data is! JsonMap) return;
    try {
      switch (data['type']) {
        case 'host':
          _applyHost(data);
        case 'storage':
          _storageFailed.value = data.read<bool>('failed');
        case 'dispatched':
          final hostId = data.read<String>('hostId');
          if (hosts[hostId]?.revision != data['revision']) return;
          final key = (
            localSessionId(hostId, data.read<String>('sessionId')),
            data.read<String>('questionId'),
          );
          final answer = _answers.remove(key);
          if (answer == null) return;
          answer.timeout.cancel();
          if (!data.read<bool>('sent')) {
            _answerFailed(key, answer.failed, 'Not connected. Not sent.');
          }
        case 'hostRemoved':
          removeHost(
            data.read<String>('hostId'),
            data.read<String>('revision'),
          );
        case 'connection':
          // Without a host: not paired, or the service stopped.
          final status = (
            state: data.readEnum('state', BrokerState.values),
            host: data.read<String?>('host'),
          );
          if (status == connection) return;
          if (hosts.isEmpty) _clearHistoryRequests();
          _connection.value = status;
        case 'broker':
          final raw = data.read<JsonMap>('message');
          final hostId = data.read<String>('hostId');
          if (hosts[hostId]?.revision != data['revision']) return;
          final message = BrokerMessage.fromJson(_scopeMessage(hostId, raw));
          if (message == null || _applyHostMessage(hostId, message)) return;
          switch (message) {
            case HistoryMessage(:final sessionId, :final requestId):
              if (!_takeHistoryRequest(sessionId, requestId)) return;
            case HistoryErrorMessage(:final sessionId, :final requestId):
              if (!_takeHistoryRequest(sessionId, requestId)) return;
            case ItemMessage(:final sessionId):
              if (sessionId != _visibleChat ||
                  historyState(sessionId) != ChatHistoryState.loaded) {
                return;
              }
            default:
              break;
          }
          _apply(message);
      }
    } on FormatException {
      return;
    }
  }

  void _applyHost(JsonMap data) {
    final hostId = data.read<String>('hostId');
    final revision = data.read<String>('revision');
    final status = (
      state: data.readEnum('state', BrokerState.values),
      host: data.read<String?>('host'),
    );
    final next = (
      name: data.read<String>('name'),
      revision: revision,
      color: data.readOptional<int>('color') ?? 0,
      status: status,
      paired:
          data.readOptional<bool>('paired') != false ||
          status.state == BrokerState.connected,
    );
    final previous = hosts[hostId];
    if (previous == next) return;
    if (previous != null && previous.revision != revision) {
      removeHost(hostId, previous.revision);
    }
    _hostChanges.value = Map.unmodifiable({...hosts, hostId: next});
    if (previous?.status.state != status.state) {
      _resetHostConnection(hostId);
      if (status.state == BrokerState.connected) _questionReplay[hostId] = {};
      _notifyHostChats(hostId);
    }
    _updateConnection();
  }

  void removeHost(String hostId, String revision) {
    if (hosts[hostId]?.revision != revision) return;
    _hostChanges.value = Map.unmodifiable({...hosts}..remove(hostId));
    _resetHostConnection(hostId);
    _discardPromptsWhere((id) => splitSessionId(id)?.hostId == hostId);
    _hostSessions.remove(hostId);
    _applyMergedDirectory();
    _notifyHostChats(hostId);
    _updateConnection();
  }

  void _resetHostConnection(String hostId) {
    _abandonPrompts((id) => splitSessionId(id)?.hostId == hostId);
    _authoritativeHosts.remove(hostId);
    _hostSupportsClose.remove(hostId);
    _startHosts.remove(hostId);
    for (final MapEntry(:key, :value) in _requests.entries.toList()) {
      if (value.hostId == hostId) _finishRequest(key, null);
    }
    _questionReplay.remove(hostId);
    _cancelHistoryWhere((id) => splitSessionId(id)?.hostId == hostId);
    _historyResults.removeWhere(
      (id, _) => splitSessionId(id)?.hostId == hostId,
    );
  }

  void _notifyHostChats(String hostId) {
    for (final id in _chatChanges.keys.toList()) {
      if (splitSessionId(id)?.hostId == hostId) _notifyChat(id);
    }
  }

  void _updateConnection() {
    final values = hosts.values.map((host) => host.status);
    final next =
        values.where((s) => s.state == BrokerState.connected).firstOrNull ??
        values
            .where((s) => s.state == BrokerState.retryingHandshake)
            .firstOrNull ??
        values.where((s) => s.state == BrokerState.outdated).firstOrNull ??
        // A host still being reached says more than one waiting to be paired.
        values.where((s) => s.state != BrokerState.needsPairing).firstOrNull ??
        values.firstOrNull ??
        (state: BrokerState.notPaired, host: null);
    _connection.value = next;
  }

  JsonMap _scopeMessage(String hostId, JsonMap message) => {
    ...message,
    if (message['sessionId'] case final String id)
      'sessionId': localSessionId(hostId, id),
    if (message['sessions'] case final List<Object?> sessions)
      'sessions': [
        for (final session in sessions)
          {
            ...jsonObject(session),
            'id': localSessionId(
              hostId,
              jsonObject(session).read<String>('id'),
            ),
          },
      ],
  };

  bool _applyHostMessage(String hostId, BrokerMessage message) {
    switch (message) {
      case SessionsMessage(
          :final sessions,
          :final visibleChat,
          :final canStart,
        ):
        if (canStart) {
          _startHosts.add(hostId);
        } else {
          _startHosts.remove(hostId);
        }
        final first = _authoritativeHosts.add(hostId);
        _hostSupportsClose[hostId] = visibleChat;
        _hostSessions[hostId] = sessions;
        _applyMergedDirectory();
        if (first) _notifyHostChats(hostId);
        return true;
      case FoldersResultMessage(:final requestId) ||
          StartResultMessage(:final requestId):
        if (_requests[requestId]?.hostId == hostId) {
          _finishRequest(requestId, message);
        }
        return true;
      case SyncedMessage():
        if (_questionReplay.remove(hostId) case final seen?) {
          for (final id in _questions.keys.toList()) {
            if (splitSessionId(id)?.hostId != hostId) continue;
            for (final question in questionsFor(id)) {
              if (!seen.contains((id, question.id))) {
                _apply(QuestionClosedMessage(id, question.id));
              }
            }
          }
        }
      default:
        break;
    }
    return false;
  }

  void _applyMergedDirectory() {
    final ordered = _hostSessions.values
        .expand((directory) => directory)
        .indexed
        .toList();
    ordered.sort((a, b) {
      final time = b.$2.updatedAt.compareTo(a.$2.updatedAt);
      return time == 0 ? a.$1.compareTo(b.$1) : time;
    });
    _applyDirectory([for (final (_, session) in ordered) session]);
  }

  // Apply an authoritative event after any wire-level correlation checks.
  void _apply(BrokerMessage message) {
    switch (message) {
      case HistoryMessage(
        :final sessionId,
        :final items,
        :final questions,
        :final commands,
        :final models,
        :final earlier,
      ):
        _pendingHistory.remove(sessionId)?.timer.cancel();
        _historyResults[sessionId] = ChatHistoryState.loaded;
        _commands[sessionId] = commands;
        _models[sessionId] = models;
        final retained = <String, ChatItem>{};
        var omitted = earlier;
        for (final item in items) {
          if (_retainItem(retained, item)) omitted = true;
        }
        omitted ? _earlier.add(sessionId) : _earlier.remove(sessionId);
        _items[sessionId] = retained;
        final hadQuestions = _questions[sessionId]?.isNotEmpty ?? false;
        _questions[sessionId] = {
          for (final question in questions) question.id: question,
        };
        _reconcileDrafts(sessionId);
        _questionReplay[splitSessionId(sessionId)?.hostId]?.addAll([
          for (final question in questions) (sessionId, question.id),
        ]);
        _asked.removeWhere(
          (key) =>
              key.$1 == sessionId && !_questions[sessionId]!.containsKey(key.$2),
        );
        _asked.addAll([
          for (final question in questions) (sessionId, question.id),
        ]);
        _notifyChat(sessionId);
        if (hadQuestions || questions.isNotEmpty) _directory.publish();
      case HistoryErrorMessage(:final sessionId):
        _historyResults[sessionId] = ChatHistoryState.failed;
        _notifyChat(sessionId);
      case ItemMessage(:final sessionId, :final item):
        if (_retainItem(_items[sessionId] ??= {}, item)) {
          _earlier.add(sessionId);
        }
        _notifyChat(sessionId);
      case QuestionMessage(:final sessionId, :final question):
        (_questions[sessionId] ??= {})[question.id] = question;
        _asked.add((sessionId, question.id));
        _questionReplay[splitSessionId(sessionId)?.hostId]?.add(
          (sessionId, question.id),
        );
        _reconcileDrafts(sessionId, questionId: question.id);
        _notifyChat(sessionId);
        _directory.publish();
      case QuestionClosedMessage(:final sessionId, :final questionId):
        final closed = _questions[sessionId]?.remove(questionId);
        _asked.remove((sessionId, questionId));
        _questionReplay[splitSessionId(sessionId)?.hostId]?.remove(
          (sessionId, questionId),
        );
        _answers.remove((sessionId, questionId))?.timeout.cancel();
        _discardDraftsWhere((key, _) => key == (sessionId, questionId));
        _notifyChat(sessionId);
        if (closed != null) _directory.publish();
      case PromptResultMessage(
        :final sessionId,
        :final requestId,
        :final outcome,
        :final error,
      ):
        _settlePrompt(sessionId, requestId, outcome, error);
      // A directory is applied with its host, before this.
      case SessionsMessage() ||
          ChallengeMessage() ||
          EnrolledMessage() ||
          FoldersResultMessage() ||
          StartResultMessage() ||
          ErrorMessage() ||
          NotifyMessage() ||
          SyncedMessage():
        return;
    }
  }

  void _applyDirectory(List<SessionSummary> sessions) {
    final previous = _sessionsById;
    final first = !_hasDirectory;
    _sessions = sessions;
    final live = _sessionsById = {
      for (final session in sessions) session.id: session,
    };
    _hasDirectory = true;
    _historyResults.removeWhere((id, _) => !live.containsKey(id));
    _cancelHistoryWhere((id) => !live.containsKey(id));
    _items.removeWhere((id, _) => !live.containsKey(id));
    _earlier.removeWhere((id) => !live.containsKey(id));
    _questions.removeWhere((id, _) => !live.containsKey(id));
    _commands.removeWhere((id, _) => !live.containsKey(id));
    _models.removeWhere((id, _) => !live.containsKey(id));
    _discardDraftsWhere((key, _) => !live.containsKey(key.$1));
    _asked.removeWhere((key) => !live.containsKey(key.$1));
    _modelPicks.removeWhere((id, pick) {
      if (live[id] != null && live[id]!.model != pick.model) return false;
      pick.timeout.cancel();
      return true;
    });
    _prompts.keys.toList().forEach(_releaseDraft);
    if (_visibleChat case final id?) open(id);
    for (final id in _chatChanges.keys.toList()) {
      if (first || _chatHeader(previous[id]) != _chatHeader(live[id])) {
        _notifyChat(id);
      }
    }
    _directory.publish();
  }

  Object? _chatHeader(SessionSummary? session) => session == null
      ? null
      : (
          session.project,
          session.tmux?.label,
          session.status,
          session.model,
          session.thinking,
          session.contextUsage,
          session.control,
          session.images,
        );

  /// True when an older item was dropped to make room.
  bool _retainItem(Map<String, ChatItem> items, ChatItem item) {
    items[item.id] = item;
    if (items.length <= _chatItemLimit) return false;
    items.remove(items.keys.first);
    return true;
  }

  void markPaired() => _isPaired = true;

  /// No service runs to say so after a launch that stayed disconnected.
  void showDisconnected() {
    if (hosts.isEmpty) {
      _connection.value = (state: BrokerState.disconnected, host: null);
    }
  }

  bool isVisibleChat(Object owner) => identical(_visibleChatOwner, owner);

  void showChat(Object owner, String sessionId) {
    if (isVisibleChat(owner) && _visibleChat == sessionId) return;
    if (_visibleChatOwner case final previous?) hideChat(previous);
    _visibleChatOwner = owner;
    _visibleChat = sessionId;
    if (splitSessionId(sessionId) case final scope?) {
      if (hosts[scope.hostId] case final host?) {
        FlutterForegroundTask.sendDataToTask({
          'type': 'markRead',
          'hostId': scope.hostId,
          'revision': host.revision,
          'sessionId': scope.sessionId,
        });
      }
    }
    _historyResults.remove(sessionId);
    open(sessionId);
    _notifyChat(sessionId);
  }

  void hideChat(Object owner) {
    if (!isVisibleChat(owner)) return;
    final sessionId = _visibleChat;
    _visibleChatOwner = null;
    _visibleChat = null;
    _cancelHistoryWhere((id) => id == sessionId);
    if (sessionId != null &&
        _hostSupportsClose[splitSessionId(sessionId)?.hostId] == true) {
      _send(const CloseMessage(), sessionId: sessionId);
    }
  }

  void open(String sessionId, {bool retry = false}) {
    if (_visibleChat != sessionId) return;
    final state = historyState(sessionId);
    final canOpen =
        state == ChatHistoryState.loading ||
        (retry && state == ChatHistoryState.failed);
    if (!canOpen || _pendingHistory.containsKey(sessionId)) {
      return;
    }
    final id = '${++_nextHistoryId}';
    final timer = Timer(const Duration(seconds: 10), () {
      if (_takeHistoryRequest(sessionId, id)) {
        _apply(HistoryErrorMessage(sessionId, id));
      }
    });
    _historyResults.remove(sessionId);
    _pendingHistory[sessionId] = (id: id, timer: timer);
    _send(OpenMessage(sessionId, id));
    if (retry) _notifyChat(sessionId);
  }

  /// A cancelled request no longer matches its id, so a late reply does nothing.
  void _cancelHistoryWhere(bool Function(String sessionId) test) {
    _pendingHistory.removeWhere((id, request) {
      if (!test(id)) return false;
      request.timer.cancel();
      return true;
    });
  }

  bool _takeHistoryRequest(String sessionId, String? id) {
    final request = _pendingHistory[sessionId];
    if (request == null || request.id != id) return false;
    _pendingHistory.remove(sessionId);
    request.timer.cancel();
    return true;
  }

  void _clearHistoryRequests() {
    _hasDirectory = false;
    _cancelHistoryWhere((_) => true);
    _historyResults.clear();
  }

  PromptDraft promptDraftFor(String sessionId) =>
      _prompts[sessionId] ??= _newPromptDraft(sessionId);

  PromptDraft _newPromptDraft(String sessionId) {
    final draft = PromptDraft();
    draft.text.addListener(() {
      final refused = draft.refused;
      if (refused == null || draft.text.text.trim() == refused) return;
      draft.refused = draft.error = null;
      _notifyChat(sessionId);
    });
    return draft;
  }

  /// Sends one prompt per session at a time; the draft keeps the text until
  /// the host answers.
  void prompt(String sessionId, String text, {DeliverAs? deliverAs}) {
    final draft = promptDraftFor(sessionId);
    if (draft.sending) return;
    final id = '${DateTime.now().microsecondsSinceEpoch}-${++_nextPromptId}';
    final images = draft.images.value;
    // Never send the text without its images; the composer says why.
    if (images.isNotEmpty && _sessionsById[sessionId]?.images != true) return;
    final typed = draft.text.text;
    final sent =
        isCurrent(sessionId) &&
        _send(
          PromptMessage(
            sessionId,
            text,
            deliverAs: deliverAs,
            requestId: id,
            images: [for (final image in images) base64Encode(image)],
          ),
        );
    draft.error = sent ? null : 'Not connected. Not sent.';
    draft.refused = sent ? null : typed.trim();
    if (sent) {
      draft.pending = (
        id: id,
        typed: typed,
        images: images,
        timeout: Timer(
          Duration(seconds: images.isEmpty ? 10 : 30),
          () => _settlePrompt(sessionId, id, PromptOutcome.unknown),
        ),
      );
    }
    _notifyChat(sessionId);
  }

  void _settlePrompt(
    String sessionId,
    String requestId,
    PromptOutcome outcome, [
    String? error,
  ]) {
    final draft = _prompts[sessionId];
    final pending = draft?.pending;
    if (draft == null || pending == null || pending.id != requestId) return;
    pending.timeout.cancel();
    draft.pending = null;
    switch (outcome) {
      case PromptOutcome.accepted:
        if (draft.text.text == pending.typed) draft.text.clear();
        draft.images.value = [
          for (final image in draft.images.value)
            if (!pending.images.contains(image)) image,
        ];
      case PromptOutcome.rejected:
        final refused = pending.typed.trim();
        if (draft.text.text.trim() == refused) {
          draft.error = error ?? 'Pi rejected this prompt.';
          draft.refused = refused;
        }
      case PromptOutcome.unknown:
        draft.error = _unconfirmed;
        draft.refused = null;
    }
    _notifyChat(sessionId);
    _releaseDraft(sessionId);
  }

  void _abandonPrompts(bool Function(String sessionId) test) {
    for (final MapEntry(:key, :value) in _prompts.entries.toList()) {
      if (value.pending case final pending? when test(key)) {
        _settlePrompt(key, pending.id, PromptOutcome.unknown);
      }
    }
  }

  void _discardPromptsWhere(bool Function(String sessionId) test) {
    _prompts.removeWhere((sessionId, draft) {
      if (!test(sessionId)) return false;
      _disposeDraft(sessionId, draft);
      return true;
    });
  }

  /// Drops an ended session's draft once it is empty, settled and off screen.
  void _releaseDraft(String sessionId) {
    final draft = _prompts[sessionId];
    if (draft == null ||
        _sessionsById.containsKey(sessionId) ||
        _chatChanges.containsKey(sessionId) ||
        draft.sending ||
        draft.text.text.isNotEmpty ||
        draft.images.value.isNotEmpty) {
      return;
    }
    _prompts.remove(sessionId);
    _disposeDraft(sessionId, draft);
  }

  void _disposeDraft(String sessionId, PromptDraft draft) {
    draft.pending?.timeout.cancel();
    if (!_chatChanges.containsKey(sessionId)) return draft.dispose();
    // A mounted composer lets go of the controller in the next frame.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => draft.dispose())
      ..ensureVisualUpdate();
  }

  void abort(String sessionId) {
    if (isCurrent(sessionId)) _send(AbortMessage(sessionId));
  }

  /// Both are false when the host has not listed the session, so nothing was
  /// sent.
  bool newSession(String sessionId) =>
      isCurrent(sessionId) && _send(NewSessionMessage(sessionId));
  bool endSession(String sessionId) =>
      isCurrent(sessionId) && _send(EndSessionMessage(sessionId));

  /// The session that replaced [sessionId] in the pi process [pid].
  String? successorOf(String sessionId, int pid) {
    final hostId = splitSessionId(sessionId)?.hostId;
    for (final session in _sessions) {
      if (session.pid == pid &&
          session.id != sessionId &&
          splitSessionId(session.id)?.hostId == hostId) {
        return session.id;
      }
    }
    return null;
  }

  /// False when nothing was sent. [onUnconfirmed] gets the session's model if it
  /// is not [model] 10 s later.
  bool configure(
    String sessionId, {
    String? model,
    String? thinking,
    void Function(String? current)? onUnconfirmed,
  }) {
    if (!isCurrent(sessionId) ||
        !_send(
          ConfigureMessage(sessionId, model: model, thinking: thinking),
        )) {
      return false;
    }
    if (model == null) return true;
    _modelPicks.remove(sessionId)?.timeout.cancel();
    if (onUnconfirmed != null && _sessionsById[sessionId]?.model != model) {
      _modelPicks[sessionId] = (
        model: model,
        timeout: Timer(const Duration(seconds: 10), () {
          _modelPicks.remove(sessionId);
          final session = _sessionsById[sessionId];
          if (session != null) onUnconfirmed(session.model);
        }),
      );
    }
    return true;
  }

  /// False when the host is not connected, so nothing was sent. [onFailure]
  /// reports what the service could not do with it later.
  bool answer(
    String sessionId,
    String questionId,
    AnswerValue value, {
    void Function(String message)? onFailure,
  }) {
    final sent =
        canAnswer(sessionId, questionId) &&
        _send(AnswerMessage(sessionId, questionId, value));
    if (sent && onFailure != null) {
      final key = (sessionId, questionId);
      _answers.remove(key)?.timeout.cancel();
      _answers[key] = (
        failed: onFailure,
        timeout: Timer(const Duration(seconds: 5), () {
          _answers.remove(key);
          _answerFailed(
            key,
            onFailure,
            "Couldn't confirm that your answer was sent.",
          );
        }),
      );
    }
    return sent;
  }

  void _answerFailed(
    (String, String) question,
    void Function(String) failed,
    String message,
  ) {
    if (_questions[question.$1]?.containsKey(question.$2) == true) {
      failed(message);
    }
  }

  void _forgetModelPicks() {
    for (final pick in _modelPicks.values) {
      pick.timeout.cancel();
    }
    _modelPicks.clear();
  }

  void _forgetAnswers() {
    for (final answer in _answers.values) {
      answer.timeout.cancel();
    }
    _answers.clear();
  }

  bool _send(AppMessage message, {String? sessionId}) {
    final data = message.toJson();
    final localId = sessionId ?? data['sessionId'];
    final scope = localId is String ? splitSessionId(localId) : null;
    final host = hosts[scope?.hostId];
    if (scope == null ||
        host == null ||
        host.status.state != BrokerState.connected) {
      return false;
    }
    FlutterForegroundTask.sendDataToTask({
      'hostId': scope.hostId,
      'revision': host.revision,
      'message': {
        ...data,
        if (data.containsKey('sessionId')) 'sessionId': scope.sessionId,
      },
    });
    return true;
  }

  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_receive);
    for (final id in _requests.keys.toList()) {
      _finishRequest(id, null);
    }
    _clearHistoryRequests();
    _discardPromptsWhere((_) => true);
    _forgetAnswers();
    _forgetModelPicks();
    _connection.dispose();
    _hostChanges.dispose();
    _directory.dispose();
    _storageFailed.dispose();
    for (final changes in _chatChanges.values) {
      changes.dispose();
    }
    _chatChanges.clear();
    _discardDraftsWhere((_, _) => true);
  }
}
