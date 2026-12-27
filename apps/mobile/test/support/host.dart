/// Plays the connection service for one host, over the callbacks it really uses.
library;

import 'package:cellpi/connection/host_session.dart';
import 'package:cellpi/protocol/json.dart';
import 'package:cellpi/protocol/messages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';

const hostId = 'mac';
const _revision = '1';
const _taskChannel = MethodChannel('flutter_foreground_task/methods');
final _opens = <String, String>{};

/// The id the app uses for the host's [sessionId].
String sid(String sessionId) => localSessionId(hostId, sessionId);

void _deliver(JsonMap data) {
  for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
    callback(data);
  }
}

void hostState(String state) => _deliver({
  'type': 'host',
  'hostId': hostId,
  'revision': _revision,
  'name': hostId,
  'state': state,
  'host': hostId,
});

void removeHost() {
  _deliver({'type': 'hostRemoved', 'hostId': hostId, 'revision': _revision});
  _deliver({'type': 'connection', 'state': 'notPaired', 'host': null});
}

void broker(JsonMap message) => _deliver({
  'type': 'broker',
  'hostId': hostId,
  'revision': _revision,
  'message': message,
});

/// History answers the latest `open` for its session, as the host would.
void fromBroker(BrokerMessage message) => broker(_wire(message));

/// Every message the app sends to the host, without the routing envelope.
List<Map<Object?, Object?>> mockTask(TestDefaultBinaryMessenger messenger) {
  final sent = <Map<Object?, Object?>>[];
  _opens.clear();
  messenger.setMockMethodCallHandler(_taskChannel, (call) async {
    if (call.arguments case {
      'hostId': hostId,
      'revision': _revision,
      'message': final Map<Object?, Object?> message,
    } when call.method == 'sendData') {
      sent.add(message);
      if (message case {
        't': 'open',
        'sessionId': final String session,
        'requestId': final String id,
      }) {
        _opens[session] = id;
      }
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(_taskChannel, null));
  return sent;
}

JsonMap _wire(BrokerMessage message) => switch (message) {
  SessionsMessage(:final sessions, :final visibleChat, :final canStart) => {
    't': 'sessions',
    'sessions': [
      for (final session in sessions)
        {
          ...session.toJson(),
          if (session.contextUsage case final usage?)
            'context': {'tokens': usage.tokens, 'window': usage.window},
        },
    ],
    if (visibleChat) 'visibleChat': true,
    if (canStart) 'canStart': true,
  },
  HistoryMessage() => {
    't': 'history',
    if (message.earlier) 'earlier': true,
    'sessionId': message.sessionId,
    'requestId': ?(message.requestId ?? _opens[message.sessionId]),
    'items': [for (final item in message.items) item.toJson()],
    'questions': [for (final question in message.questions) question.toJson()],
    'commands': [
      for (final command in message.commands)
        {
          'name': command.name,
          'description': ?command.description,
          'source': command.source.name,
        },
    ],
    'models': [
      for (final model in message.models)
        {'ref': model.ref, 'name': model.name, 'levels': model.levels},
    ],
  },
  ItemMessage(:final sessionId, :final item) => {
    't': 'item',
    'sessionId': sessionId,
    'item': item.toJson(),
  },
  QuestionMessage(:final sessionId, :final question) => {
    't': 'question',
    'sessionId': sessionId,
    'question': question.toJson(),
  },
  QuestionClosedMessage(:final sessionId, :final questionId) => {
    't': 'question_closed',
    'sessionId': sessionId,
    'questionId': questionId,
  },
  PromptResultMessage(:final sessionId, :final requestId, :final outcome) => {
    't': 'prompt_result',
    'sessionId': sessionId,
    'requestId': requestId,
    'outcome': outcome.name,
    'error': ?message.error,
  },
  _ => throw UnsupportedError('${message.runtimeType}'),
};
