import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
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
  bool _visibleChatSupported = false;
  Object? _visibleChatOwner;
  String? _visibleChat;
  int _nextHistoryId = 0;
  final _pendingHistory = <String, ({String id, Timer timer})>{};
  final _historyResults = <String, ChatHistoryState>{};
  List<SessionSummary> _sessions = const [];
  Map<String, SessionSummary> _sessionsById = const {};
  final _items = <String, Map<String, ChatItem>>{};
  final _questions = <String, Map<String, Question>>{};
  final _commands = <String, List<SlashCommand>>{};
  final _models = <String, List<ModelOption>>{};
  final _questionnaireDrafts = <(String, String), QuestionnaireDraft>{};
  final _prompts = <String, PromptDraft>{};
  var _nextPromptId = 0;

  BrokerStatus get connection => _connection.value;
  ValueListenable<BrokerStatus> get connectionChanges => _connection;
  Listenable get directoryChanges => _directory;
  bool get isPaired => _isPaired;
  Map<String, HostConnection> get hosts => _hostChanges.value;
  ValueListenable<Map<String, HostConnection>> get hostChanges => _hostChanges;

  String? hostNameFor(String sessionId) =>
      hosts[splitSessionId(sessionId)?.hostId]?.name;

  int? hostColorFor(String sessionId) =>
      hosts[splitSessionId(sessionId)?.hostId]?.color;

  BrokerStatus connectionFor(String sessionId) {
    final scope = splitSessionId(sessionId);
    if (scope == null) return connection;
    return hosts[scope.hostId]?.status ??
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
  }

  ChatHistoryState historyState(String sessionId) {
    final scope = splitSessionId(sessionId);
    if (scope != null && !hosts.containsKey(scope.hostId)) {
      return ChatHistoryState.ended;
    }
    if (connectionFor(sessionId).state != BrokerState.connected) {
      return ChatHistoryState.reconnecting;
    }
    if (scope == null
        ? !_hasDirectory
        : !_authoritativeHosts.contains(scope.hostId)) {
      return ChatHistoryState.waiting;
    }
    if (!_sessionsById.containsKey(sessionId)) return ChatHistoryState.ended;
    return _historyResults[sessionId] ?? ChatHistoryState.loading;
  }

  List<SessionSummary> get sessions => _sessions;
  SessionSummary? sessionFor(String sessionId) => _sessionsById[sessionId];

  List<ChatItem> itemsFor(String sessionId) {
    final items = _items[sessionId];
    return items == null ? const [] : List.unmodifiable(items.values);
  }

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
    final draft = _questionnaireDrafts[key];
    if (draft != null && draft.matches(items)) return draft;
    draft?.dispose();
    return _questionnaireDrafts[key] = QuestionnaireDraft(items);
  }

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
          question.kind != QuestionKind.questionnaire ||
          !draft.matches(question.items ?? const []);
    });
  }

  void _receive(Object data) {
    if (data is! JsonMap) return;
    try {
      switch (data['type']) {
        case 'host':
          _applyHost(data);
        case 'hostRemoved':
          removeHost(
            data.read<String>('hostId'),
            data.read<String>('revision'),
          );
        case 'connection':
          final status = (
            state: data.readEnum('state', BrokerState.values),
            host: data.read<String?>('host'),
          );
          if (status == connection) return;
          if (status.state != BrokerState.connected) {
            _abandonPrompts((id) => splitSessionId(id) == null);
          }
          if (hosts.isNotEmpty) {
            _connection.value = status;
            return;
          }
          _clearHistoryRequests();
          if (status.state == BrokerState.connected) {
            // The broker replays every pending question after connecting.
            _questions.clear();
          }
          _connection.value = status;
        case 'broker':
          final raw = data.read<JsonMap>('message');
          final hostId = data.readOptional<String>('hostId');
          if (hostId != null && hosts[hostId]?.revision != data['revision']) {
            return;
          }
          final message = BrokerMessage.fromJson(
            hostId == null ? raw : _scopeMessage(hostId, raw),
          );
          if (message == null) return;
          if (hostId != null && _applyHostMessage(hostId, message)) return;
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
          apply(message);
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
    _pendingHistory.removeWhere((id, request) {
      if (splitSessionId(id)?.hostId != hostId) return false;
      request.timer.cancel();
      return true;
    });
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
      case QuestionMessage(:final sessionId, :final question):
        _questionReplay[hostId]?.add((sessionId, question.id));
      case QuestionClosedMessage(:final sessionId, :final questionId):
        _questionReplay[hostId]?.remove((sessionId, questionId));
      case SyncedMessage():
        if (_questionReplay.remove(hostId) case final seen?) {
          for (final id in _questions.keys.toList()) {
            if (splitSessionId(id)?.hostId != hostId) continue;
            for (final question in questionsFor(id)) {
              if (!seen.contains((id, question.id))) {
                apply(QuestionClosedMessage(id, question.id));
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
  void apply(BrokerMessage message) {
    switch (message) {
      case SessionsMessage(:final sessions, :final visibleChat):
        _visibleChatSupported = visibleChat;
        _applyDirectory(sessions);
      case HistoryMessage(
        :final sessionId,
        :final items,
        :final questions,
        :final commands,
        :final models,
      ):
        _pendingHistory.remove(sessionId)?.timer.cancel();
        _historyResults[sessionId] = ChatHistoryState.loaded;
        _commands[sessionId] = commands;
        _models[sessionId] = models;
        final retained = <String, ChatItem>{};
        for (final item in items) {
          _retainItem(retained, item);
        }
        _items[sessionId] = retained;
        final hadQuestions = _questions[sessionId]?.isNotEmpty ?? false;
        _questions[sessionId] = {
          for (final question in questions) question.id: question,
        };
        _reconcileDrafts(sessionId);
        _notifyChat(sessionId);
        if (hadQuestions || questions.isNotEmpty) _directory.publish();
      case HistoryErrorMessage(:final sessionId):
        _historyResults[sessionId] = ChatHistoryState.failed;
        _notifyChat(sessionId);
      case ItemMessage(:final sessionId, :final item):
        _retainItem(_items[sessionId] ??= {}, item);
        _notifyChat(sessionId);
      case QuestionMessage(:final sessionId, :final question):
        (_questions[sessionId] ??= {})[question.id] = question;
        _reconcileDrafts(sessionId, questionId: question.id);
        _notifyChat(sessionId);
        _directory.publish();
      case QuestionClosedMessage(:final sessionId, :final questionId):
        final closed = _questions[sessionId]?.remove(questionId);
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
      case ChallengeMessage() ||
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
    _pendingHistory.removeWhere((id, request) {
      if (live.containsKey(id)) return false;
      request.timer.cancel();
      return true;
    });
    _items.removeWhere((id, _) => !live.containsKey(id));
    _questions.removeWhere((id, _) => !live.containsKey(id));
    _commands.removeWhere((id, _) => !live.containsKey(id));
    _models.removeWhere((id, _) => !live.containsKey(id));
    _discardDraftsWhere((key, _) => !live.containsKey(key.$1));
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
        );

  void _retainItem(Map<String, ChatItem> items, ChatItem item) {
    items[item.id] = item;
    if (items.length > _chatItemLimit) items.remove(items.keys.first);
  }

  void markPaired() => _isPaired = true;

  void resetPairing() {
    _isPaired = false;
    _sessions = const [];
    _sessionsById = const {};
    _clearHistoryRequests();
    _items.clear();
    _questions.clear();
    _commands.clear();
    _models.clear();
    _discardDraftsWhere((_, _) => true);
    _discardPromptsWhere((_) => true);
    if (connection == _searching) {
      for (final id in _chatChanges.keys.toList()) {
        _notifyChat(id);
      }
    } else {
      _connection.value = _searching;
    }
    _directory.publish();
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
    _pendingHistory.remove(sessionId)?.timer.cancel();
    final host = sessionId == null ? null : splitSessionId(sessionId)?.hostId;
    if (host == null
        ? _visibleChatSupported
        : _hostSupportsClose[host] == true) {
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
        apply(HistoryErrorMessage(sessionId, id));
      }
    });
    _historyResults.remove(sessionId);
    _pendingHistory[sessionId] = (id: id, timer: timer);
    _send(OpenMessage(sessionId, id));
    if (retry) _notifyChat(sessionId);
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
    _visibleChatSupported = false;
    for (final request in _pendingHistory.values) {
      request.timer.cancel();
    }
    _pendingHistory.clear();
    _historyResults.clear();
  }

  PromptDraft promptDraftFor(String sessionId) =>
      _prompts[sessionId] ??= PromptDraft();

  /// Sends one prompt per session at a time; the draft keeps the text until
  /// the host answers.
  void prompt(String sessionId, String text, {DeliverAs? deliverAs}) {
    final draft = promptDraftFor(sessionId);
    if (draft.sending) return;
    final id = '${DateTime.now().microsecondsSinceEpoch}-${++_nextPromptId}';
    final images = _sessionsById[sessionId]?.images == true
        ? draft.images.value
        : const <Uint8List>[];
    final sent = _send(
      PromptMessage(
        sessionId,
        text,
        deliverAs: deliverAs,
        requestId: id,
        images: [for (final image in images) base64Encode(image)],
      ),
    );
    draft.error = sent ? null : 'Not connected. Not sent.';
    if (sent) {
      draft.pending = (
        id: id,
        text: text,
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
        if (draft.text.text.trim() == pending.text) draft.text.clear();
        draft.images.value = [
          for (final image in draft.images.value)
            if (!pending.images.contains(image)) image,
        ];
      case PromptOutcome.rejected:
        draft.error = error ?? 'Pi rejected this prompt.';
      case PromptOutcome.unknown:
        draft.error = _unconfirmed;
    }
    _notifyChat(sessionId);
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
      draft.pending?.timeout.cancel();
      return true;
    });
  }

  void abort(String sessionId) => _send(AbortMessage(sessionId));

  /// Both are false when the host is not connected, so nothing was sent.
  bool newSession(String sessionId) => _send(NewSessionMessage(sessionId));
  bool endSession(String sessionId) => _send(EndSessionMessage(sessionId));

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

  void configure(String sessionId, {String? model, String? thinking}) => _send(
    ConfigureMessage(sessionId, model: model, thinking: thinking),
  );

  /// False when the host is not connected, so nothing was sent.
  bool answer(String sessionId, String questionId, AnswerValue value) =>
      _send(AnswerMessage(sessionId, questionId, value));

  bool _send(AppMessage message, {String? sessionId}) {
    final data = message.toJson();
    final localId = sessionId ?? data['sessionId'];
    final scope = localId is String ? splitSessionId(localId) : null;
    if (scope == null) {
      FlutterForegroundTask.sendDataToTask(data);
      return true;
    }
    final host = hosts[scope.hostId];
    if (host == null || host.status.state != BrokerState.connected) {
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
    _connection.dispose();
    _hostChanges.dispose();
    _directory.dispose();
    for (final changes in _chatChanges.values) {
      changes.dispose();
    }
    _chatChanges.clear();
    _discardDraftsWhere((_, _) => true);
  }
}
