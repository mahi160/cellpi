import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../connection/connector.dart';
import '../connection/task.dart';
import '../protocol/json.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';
import 'questionnaire_draft.dart';

enum ChatHistoryState { reconnecting, waiting, loading, loaded, failed, ended }

class _Changes extends ChangeNotifier {
  bool get watched => hasListeners;
  void publish() => notifyListeners();
}

class FluorineStore {
  static const _chatItemLimit = 50;
  static const _searching = (state: BrokerState.connecting, host: null);

  FluorineStore() {
    FlutterForegroundTask.addTaskDataCallback(_receive);
    FlutterForegroundTask.sendDataToTask(requestSnapshot);
  }

  final _connection = ValueNotifier<BrokerStatus>(_searching);
  final _directory = _Changes();
  final _chatChanges = <String, _Changes>{};
  bool _isPaired = false;
  bool _hasDirectory = false;
  int _nextHistoryId = 0;
  final _pendingHistory = <String, ({String id, Timer timer})>{};
  final _historyResults = <String, ChatHistoryState>{};
  List<SessionSummary> _sessions = const [];
  Map<String, SessionSummary> _sessionsById = const {};
  final _items = <String, Map<String, ChatItem>>{};
  final _questions = <String, Map<String, Question>>{};
  final _commands = <String, List<SlashCommand>>{};
  final _questionnaireDrafts = <(String, String), QuestionnaireDraft>{};
  final themeChanges = ValueNotifier<FluorineTheme?>(null);

  BrokerStatus get connection => _connection.value;
  ValueListenable<BrokerStatus> get connectionChanges => _connection;
  Listenable get directoryChanges => _directory;
  bool get isPaired => _isPaired;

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
    if (connection.state != BrokerState.connected) {
      return ChatHistoryState.reconnecting;
    }
    if (!_hasDirectory) return ChatHistoryState.waiting;
    if (!_sessionsById.containsKey(sessionId)) return ChatHistoryState.ended;
    return _historyResults[sessionId] ?? ChatHistoryState.loading;
  }

  List<SessionSummary> get sessions => _sessions;
  SessionSummary? sessionFor(String sessionId) => _sessionsById[sessionId];
  FluorineTheme? get theme => themeChanges.value;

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
        case 'connection':
          final status = (
            state: data.readEnum('state', BrokerState.values),
            host: data.read<String?>('host'),
          );
          if (status == connection) return;
          _clearHistoryRequests();
          if (status.state == BrokerState.connected) {
            // The broker replays every pending question after connecting.
            _questions.clear();
          }
          _connection.value = status;
        case 'broker':
          final message = BrokerMessage.fromJson(data.read<JsonMap>('message'));
          if (message == null) return;
          switch (message) {
            case HistoryMessage(:final sessionId, :final requestId):
              if (!_takeHistoryRequest(sessionId, requestId)) return;
            case HistoryErrorMessage(:final sessionId, :final requestId):
              if (!_takeHistoryRequest(sessionId, requestId)) return;
            case ItemMessage(:final sessionId):
              if (historyState(sessionId) != ChatHistoryState.loaded) return;
            default:
              break;
          }
          apply(message);
      }
    } on FormatException {
      return;
    }
  }

  // Apply an authoritative event after any wire-level correlation checks.
  void apply(BrokerMessage message) {
    switch (message) {
      case SessionsMessage(:final sessions):
        _applyDirectory(sessions);
      case HistoryMessage(
        :final sessionId,
        :final items,
        :final questions,
        :final commands,
      ):
        _pendingHistory.remove(sessionId)?.timer.cancel();
        _historyResults[sessionId] = ChatHistoryState.loaded;
        _commands[sessionId] = commands;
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
      case ThemeMessage(:final theme):
        themeChanges.value = theme;
      case ChallengeMessage() ||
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
    _discardDraftsWhere((key, _) => !live.containsKey(key.$1));
    for (final id in _chatChanges.keys.toList()) {
      if (first || _chatHeader(previous[id]) != _chatHeader(live[id])) {
        _notifyChat(id);
      }
    }
    _directory.publish();
  }

  (String, String?, SessionStatus)? _chatHeader(SessionSummary? session) =>
      session == null
      ? null
      : (session.project, session.tmux?.label, session.status);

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
    _discardDraftsWhere((_, _) => true);
    if (connection == _searching) {
      for (final id in _chatChanges.keys.toList()) {
        _notifyChat(id);
      }
    } else {
      _connection.value = _searching;
    }
    _directory.publish();
  }

  void open(String sessionId, {bool retry = false, bool refresh = false}) {
    final state = historyState(sessionId);
    final canOpen =
        state == ChatHistoryState.loading ||
        (refresh && state == ChatHistoryState.loaded) ||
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
    for (final request in _pendingHistory.values) {
      request.timer.cancel();
    }
    _pendingHistory.clear();
    _historyResults.clear();
  }

  void prompt(String sessionId, String text, {DeliverAs? deliverAs}) =>
      _send(PromptMessage(sessionId, text, deliverAs: deliverAs));

  void abort(String sessionId) => _send(AbortMessage(sessionId));

  void answer(String sessionId, String questionId, AnswerValue value) =>
      _send(AnswerMessage(sessionId, questionId, value));

  void _send(AppMessage message) =>
      FlutterForegroundTask.sendDataToTask(message.toJson());

  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_receive);
    _clearHistoryRequests();
    themeChanges.dispose();
    _connection.dispose();
    _directory.dispose();
    for (final changes in _chatChanges.values) {
      changes.dispose();
    }
    _chatChanges.clear();
    _discardDraftsWhere((_, _) => true);
  }
}
