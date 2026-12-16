import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../connection/connector.dart';
import '../connection/task.dart';
import '../protocol/json.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';

class FluorineStore extends ChangeNotifier {
  FluorineStore() {
    FlutterForegroundTask.addTaskDataCallback(_receive);
    FlutterForegroundTask.sendDataToTask(requestSnapshot);
  }

  BrokerStatus _connection = (state: BrokerState.notPaired, host: null);
  int _connectionEpoch = 0;
  List<SessionSummary> _sessions = const [];
  final _items = <String, Map<String, ChatItem>>{};
  final _questions = <String, Map<String, Question>>{};
  final _commands = <String, List<SlashCommand>>{};
  final themeChanges = ValueNotifier<FluorineTheme?>(null);

  BrokerStatus get connection => _connection;
  int get connectionEpoch => _connectionEpoch;
  List<SessionSummary> get sessions => _sessions;
  FluorineTheme? get theme => themeChanges.value;

  Map<String, List<ChatItem>> get itemsBySession => Map.unmodifiable({
    for (final entry in _items.entries)
      entry.key: List<ChatItem>.unmodifiable(entry.value.values),
  });

  Map<String, List<Question>> get questionsBySession => Map.unmodifiable({
    for (final entry in _questions.entries)
      entry.key: List<Question>.unmodifiable(entry.value.values),
  });

  List<SlashCommand> commandsFor(String sessionId) =>
      _commands[sessionId] ?? const [];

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
          if (status.state == BrokerState.connected) {
            _connectionEpoch++;
            // The broker replays every pending question after connecting.
            _questions.clear();
          }
          notifyListeners();
        case 'broker':
          final message = BrokerMessage.fromJson(data.read<JsonMap>('message'));
          if (message != null) apply(message);
      }
    } on FormatException {
      return;
    }
  }

  void apply(BrokerMessage message) {
    switch (message) {
      case SessionsMessage(:final sessions):
        _sessions = sessions;
        final live = {for (final session in sessions) session.id};
        _items.removeWhere((sessionId, _) => !live.contains(sessionId));
        _questions.removeWhere((sessionId, _) => !live.contains(sessionId));
        _commands.removeWhere((sessionId, _) => !live.contains(sessionId));
      case HistoryMessage(
        :final sessionId,
        :final items,
        :final questions,
        :final commands,
      ):
        _commands[sessionId] = commands;
        _items[sessionId] = {for (final item in items) item.id: item};
        _questions[sessionId] = {
          for (final question in questions) question.id: question,
        };
      case ItemMessage(:final sessionId, :final item):
        (_items[sessionId] ??= {})[item.id] = item;
      case QuestionMessage(:final sessionId, :final question):
        (_questions[sessionId] ??= {})[question.id] = question;
      case QuestionClosedMessage(:final sessionId, :final questionId):
        _questions[sessionId]?.remove(questionId);
      case ThemeMessage(:final theme):
        themeChanges.value = theme;
      case ChallengeMessage() || ErrorMessage() || NotifyMessage():
        return;
    }
    notifyListeners();
  }

  void resetPairing() {
    _connection = (state: BrokerState.notPaired, host: null);
    _sessions = const [];
    _items.clear();
    _questions.clear();
    _commands.clear();
    notifyListeners();
  }

  void open(String sessionId) => _send(OpenMessage(sessionId));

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
    themeChanges.dispose();
    super.dispose();
  }
}
