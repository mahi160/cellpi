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

class FluorineStore extends ChangeNotifier {
  static const _chatItemLimit = 50;

  FluorineStore() {
    FlutterForegroundTask.addTaskDataCallback(_receive);
    FlutterForegroundTask.sendDataToTask(requestSnapshot);
  }

  BrokerStatus _connection = (state: BrokerState.connecting, host: null);
  bool _isPaired = false;
  bool _hasDirectory = false;
  int _nextHistoryId = 0;
  final _pendingHistory = <String, ({String id, Timer timer})>{};
  final _historyResults = <String, ChatHistoryState>{};
  List<SessionSummary> _sessions = const [];
  final _items = <String, Map<String, ChatItem>>{};
  final _questions = <String, Map<String, Question>>{};
  final _commands = <String, List<SlashCommand>>{};
  final _questionnaireDrafts = <(String, String), QuestionnaireDraft>{};
  final themeChanges = ValueNotifier<FluorineTheme?>(null);

  BrokerStatus get connection => _connection;
  bool get isPaired => _isPaired;
  ChatHistoryState historyState(String sessionId) {
    if (_connection.state != BrokerState.connected) {
      return ChatHistoryState.reconnecting;
    }
    if (!_hasDirectory) return ChatHistoryState.waiting;
    if (!_sessions.any((session) => session.id == sessionId)) {
      return ChatHistoryState.ended;
    }
    return _historyResults[sessionId] ?? ChatHistoryState.loading;
  }

  List<SessionSummary> get sessions => _sessions;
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
          if (status == _connection) return;
          _connection = status;
          _clearHistoryRequests();
          if (status.state == BrokerState.connected) {
            // The broker replays every pending question after connecting.
            _questions.clear();
          }
          notifyListeners();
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
        _sessions = sessions;
        _hasDirectory = true;
        final live = {for (final session in sessions) session.id};
        _historyResults.removeWhere((id, _) => !live.contains(id));
        _pendingHistory.removeWhere((id, request) {
          if (live.contains(id)) return false;
          request.timer.cancel();
          return true;
        });
        _items.removeWhere((sessionId, _) => !live.contains(sessionId));
        _questions.removeWhere((sessionId, _) => !live.contains(sessionId));
        _commands.removeWhere((sessionId, _) => !live.contains(sessionId));
        _discardDraftsWhere((key, _) => !live.contains(key.$1));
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
        _questions[sessionId] = {
          for (final question in questions) question.id: question,
        };
        _reconcileDrafts(sessionId);
      case HistoryErrorMessage(:final sessionId):
        _historyResults[sessionId] = ChatHistoryState.failed;
      case ItemMessage(:final sessionId, :final item):
        _retainItem(_items[sessionId] ??= {}, item);
      case QuestionMessage(:final sessionId, :final question):
        (_questions[sessionId] ??= {})[question.id] = question;
        _reconcileDrafts(sessionId, questionId: question.id);
      case QuestionClosedMessage(:final sessionId, :final questionId):
        _questions[sessionId]?.remove(questionId);
        _discardDraftsWhere((key, _) => key == (sessionId, questionId));
      case ThemeMessage(:final theme):
        themeChanges.value = theme;
      case ChallengeMessage() ||
          ErrorMessage() ||
          NotifyMessage() ||
          SyncedMessage():
        return;
    }
    notifyListeners();
  }

  void _retainItem(Map<String, ChatItem> items, ChatItem item) {
    items[item.id] = item;
    if (items.length > _chatItemLimit) items.remove(items.keys.first);
  }

  void markPaired() => _isPaired = true;

  void resetPairing() {
    _isPaired = false;
    _connection = (state: BrokerState.connecting, host: null);
    _sessions = const [];
    _clearHistoryRequests();
    _items.clear();
    _questions.clear();
    _commands.clear();
    _discardDraftsWhere((_, _) => true);
    notifyListeners();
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
    if (retry) notifyListeners();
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

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_receive);
    _clearHistoryRequests();
    themeChanges.dispose();
    _discardDraftsWhere((_, _) => true);
    super.dispose();
  }
}
