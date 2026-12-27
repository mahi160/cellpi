import 'json.dart';
import 'models.dart';

enum NotifyKind { done, error, aborted, waiting }

enum DeliverAs { steer, followUp }

sealed class BrokerMessage {
  const BrokerMessage();

  static BrokerMessage? fromJson(JsonMap json) {
    try {
      return switch (json['t']) {
        'challenge' => ChallengeMessage.fromJson(json),
        'enrolled' => const EnrolledMessage(),
        'sessions' => SessionsMessage(
          json.readList(
            'sessions',
            (value) => SessionSummary.fromJson(jsonObject(value)),
          ),
          visibleChat: json.readOptional<bool>('visibleChat') == true,
          canStart: json.readOptional<bool>('canStart') == true,
        ),
        'folders_result' => FoldersResultMessage(
          json.read<String>('requestId'),
          json.readList('folders', jsonString),
        ),
        'start_result' => StartResultMessage(
          json.read<String>('requestId'),
          sessionId: json.readOptional<String>('sessionId'),
          error: json.readOptional<String>('error'),
          needsTrust: json.readOptional<bool>('needsTrust') ?? false,
        ),
        'history' => HistoryMessage(
          json.read<String>('sessionId'),
          json.readList(
            'items',
            (value) => ChatItem.fromJson(jsonObject(value)),
          ),
          json.readList(
            'questions',
            (value) => Question.fromJson(jsonObject(value)),
          ),
          json.readList(
            'commands',
            (value) => SlashCommand.fromJson(jsonObject(value)),
          ),
          requestId: json.readOptional<String>('requestId'),
          models: json.containsKey('models')
              ? json.readList(
                  'models',
                  (value) => ModelOption.fromJson(jsonObject(value)),
                )
              : const [],
          earlier: json.readOptional<bool>('earlier') == true,
        ),
        'history_error' => HistoryErrorMessage(
          json.read<String>('sessionId'),
          json.read<String>('requestId'),
        ),
        'prompt_result' => PromptResultMessage(
          json.read<String>('sessionId'),
          json.read<String>('requestId'),
          json.readEnum('outcome', PromptOutcome.values),
          error: json.readOptional<String>('error'),
        ),
        'item' => ItemMessage(
          json.read<String>('sessionId'),
          ChatItem.fromJson(json.read<JsonMap>('item')),
        ),
        'question' => QuestionMessage(
          json.read<String>('sessionId'),
          Question.fromJson(json.read<JsonMap>('question')),
        ),
        'question_closed' => QuestionClosedMessage(
          json.read<String>('sessionId'),
          json.read<String>('questionId'),
        ),
        'synced' => const SyncedMessage(),
        'notify' => NotifyMessage.fromJson(json),
        'error' => ErrorMessage(json.read<String>('message')),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}

final class ChallengeMessage extends BrokerMessage {
  const ChallengeMessage(this.challenge, this.brokerKey);
  final String challenge;

  /// The broker's X25519 public key for this connection.
  final String brokerKey;

  factory ChallengeMessage.fromJson(JsonMap json) {
    final value = json.read<String>('c');
    final brokerKey = json.read<String>('e');
    if (json.read<int>('v') != 2 ||
        decodeBase64(value).length != 16 ||
        decodeBase64(brokerKey).length != 32) {
      throw const FormatException('Invalid challenge');
    }
    return ChallengeMessage(value, brokerKey);
  }
}

final class EnrolledMessage extends BrokerMessage {
  const EnrolledMessage();
}

final class SessionsMessage extends BrokerMessage {
  SessionsMessage(
    List<SessionSummary> sessions, {
    this.visibleChat = false,
    this.canStart = false,
  }) : sessions = List.unmodifiable(sessions);
  final List<SessionSummary> sessions;
  final bool visibleChat;
  final bool canStart;
}

final class FoldersResultMessage extends BrokerMessage {
  const FoldersResultMessage(this.requestId, this.folders);
  final String requestId;
  final List<String> folders;
}

final class StartResultMessage extends BrokerMessage {
  const StartResultMessage(
    this.requestId, {
    this.sessionId,
    this.error,
    this.needsTrust = false,
  });
  final String requestId;
  final String? sessionId;
  final String? error;
  final bool needsTrust;
}

enum PromptOutcome { accepted, rejected, unknown }

final class PromptResultMessage extends BrokerMessage {
  const PromptResultMessage(
    this.sessionId,
    this.requestId,
    this.outcome, {
    this.error,
  });
  final String sessionId;
  final String requestId;
  final PromptOutcome outcome;
  final String? error;
}

final class HistoryMessage extends BrokerMessage {
  HistoryMessage(
    this.sessionId,
    List<ChatItem> items,
    List<Question> questions,
    List<SlashCommand> commands, {
    this.requestId,
    this.models = const [],
    this.earlier = false,
  }) : items = List.unmodifiable(items),
       questions = List.unmodifiable(questions),
       commands = List.unmodifiable(commands);
  final String sessionId;
  final List<ChatItem> items;
  final List<Question> questions;
  final List<SlashCommand> commands;
  final String? requestId;
  final List<ModelOption> models;

  /// The conversation starts before [items].
  final bool earlier;
}

final class HistoryErrorMessage extends BrokerMessage {
  const HistoryErrorMessage(this.sessionId, this.requestId);
  final String sessionId;
  final String requestId;
}

final class ItemMessage extends BrokerMessage {
  const ItemMessage(this.sessionId, this.item);
  final String sessionId;
  final ChatItem item;
}

final class QuestionMessage extends BrokerMessage {
  const QuestionMessage(this.sessionId, this.question);
  final String sessionId;
  final Question question;
}

final class QuestionClosedMessage extends BrokerMessage {
  const QuestionClosedMessage(this.sessionId, this.questionId);
  final String sessionId;
  final String questionId;
}

/// Every pending question has been replayed on this connection.
final class SyncedMessage extends BrokerMessage {
  const SyncedMessage();
}

final class NotifyMessage extends BrokerMessage {
  const NotifyMessage({
    required this.sessionId,
    required this.kind,
    required this.title,
    required this.body,
    this.question,
  });
  final String sessionId;
  final NotifyKind kind;
  final String title;
  final String body;
  final Question? question;

  factory NotifyMessage.fromJson(JsonMap json) {
    final question = json.readOptional<JsonMap>('question');
    return NotifyMessage(
      sessionId: json.read<String>('sessionId'),
      kind: json.readEnum('kind', NotifyKind.values),
      title: json.read<String>('title'),
      body: json.read<String>('body'),
      question: question == null ? null : Question.fromJson(question),
    );
  }
}

final class ErrorMessage extends BrokerMessage {
  const ErrorMessage(this.message);
  final String message;
}

sealed class AppMessage {
  const AppMessage();

  static AppMessage? fromJson(JsonMap json) {
    try {
      return switch (json['t']) {
        'hello' => HelloMessage(
          json.read<String>('c'),
          json.read<String>('e'),
          json.read<String>('client'),
          visibleChat: json.readOptional<bool>('visibleChat') == true,
        ),
        'enrol' => EnrolMessage(
          json.read<String>('key'),
          json.read<String>('name'),
        ),
        'open' => OpenMessage(
          json.read<String>('sessionId'),
          json.readOptional<String>('requestId'),
        ),
        'close' => const CloseMessage(),
        'prompt' => PromptMessage(
          json.read<String>('sessionId'),
          json.read<String>('text'),
          deliverAs: json.containsKey('deliverAs')
              ? json.readEnum('deliverAs', DeliverAs.values)
              : null,
          requestId: json.readOptional<String>('requestId'),
          images: json.containsKey('images')
              ? json.readList('images', (image) => jsonObject(image).read<String>('data'))
              : const [],
        ),
        'abort' => AbortMessage(json.read<String>('sessionId')),
        'new_session' => NewSessionMessage(json.read<String>('sessionId')),
        'end_session' => EndSessionMessage(json.read<String>('sessionId')),
        'configure' => ConfigureMessage(
          json.read<String>('sessionId'),
          model: json.readOptional<String>('model'),
          thinking: json.readOptional<String>('thinking'),
        ),
        'folders' => FoldersMessage(
          json.read<String>('requestId'),
          json.read<String>('query'),
        ),
        'start' => StartMessage(
          json.read<String>('requestId'),
          json.read<String>('path'),
          trust: json.readOptional<bool>('trust') ?? false,
        ),
        'answer' => AnswerMessage(
          json.read<String>('sessionId'),
          json.read<String>('questionId'),
          AnswerValue.fromJson(json.read<Object?>('value')),
        ),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  JsonMap toJson();
}

final class HelloMessage extends AppMessage {
  const HelloMessage(
    this.challenge,
    this.ephemeral,
    this.client, {
    this.visibleChat = false,
  });
  final String challenge;
  final String ephemeral;
  final String client;
  final bool visibleChat;

  @override
  JsonMap toJson() => {
    't': 'hello',
    'c': challenge,
    'e': ephemeral,
    'client': client,
    if (visibleChat) 'visibleChat': true,
  };
}

final class EnrolMessage extends AppMessage {
  const EnrolMessage(this.key, this.name);
  final String key;
  final String name;

  @override
  JsonMap toJson() => {'t': 'enrol', 'key': key, 'name': name};
}

final class OpenMessage extends AppMessage {
  const OpenMessage(this.sessionId, this.requestId);
  final String sessionId;
  final String? requestId;

  @override
  JsonMap toJson() => {
    't': 'open',
    'sessionId': sessionId,
    'requestId': ?requestId,
  };
}

final class CloseMessage extends AppMessage {
  const CloseMessage();

  @override
  JsonMap toJson() => {'t': 'close'};
}

final class PromptMessage extends AppMessage {
  const PromptMessage(
    this.sessionId,
    this.text, {
    this.deliverAs,
    this.requestId,
    this.images = const [],
  });
  final String sessionId;
  final String text;
  final DeliverAs? deliverAs;
  final String? requestId;

  /// Base64 JPEGs.
  final List<String> images;

  @override
  JsonMap toJson() => {
    't': 'prompt',
    'sessionId': sessionId,
    'text': text,
    if (deliverAs case final mode?) 'deliverAs': mode.name,
    'requestId': ?requestId,
    if (images.isNotEmpty)
      'images': [
        for (final data in images) {'mimeType': 'image/jpeg', 'data': data},
      ],
  };
}

final class AbortMessage extends AppMessage {
  const AbortMessage(this.sessionId);
  final String sessionId;

  @override
  JsonMap toJson() => {'t': 'abort', 'sessionId': sessionId};
}

final class NewSessionMessage extends AppMessage {
  const NewSessionMessage(this.sessionId);
  final String sessionId;

  @override
  JsonMap toJson() => {'t': 'new_session', 'sessionId': sessionId};
}

final class EndSessionMessage extends AppMessage {
  const EndSessionMessage(this.sessionId);
  final String sessionId;

  @override
  JsonMap toJson() => {'t': 'end_session', 'sessionId': sessionId};
}

final class ConfigureMessage extends AppMessage {
  const ConfigureMessage(this.sessionId, {this.model, this.thinking});
  final String sessionId;
  final String? model;
  final String? thinking;

  @override
  JsonMap toJson() => {
    't': 'configure',
    'sessionId': sessionId,
    'model': ?model,
    'thinking': ?thinking,
  };
}

final class FoldersMessage extends AppMessage {
  const FoldersMessage(this.requestId, this.query);
  final String requestId;
  final String query;

  @override
  JsonMap toJson() => {'t': 'folders', 'requestId': requestId, 'query': query};
}

final class StartMessage extends AppMessage {
  const StartMessage(this.requestId, this.path, {this.trust = false});
  final String requestId;
  final String path;
  final bool trust;

  @override
  JsonMap toJson() => {
    't': 'start',
    'requestId': requestId,
    'path': path,
    if (trust) 'trust': true,
  };
}

final class AnswerMessage extends AppMessage {
  const AnswerMessage(this.sessionId, this.questionId, this.value);
  final String sessionId;
  final String questionId;
  final AnswerValue value;

  @override
  JsonMap toJson() => {
    't': 'answer',
    'sessionId': sessionId,
    'questionId': questionId,
    'value': value.toJson(),
  };
}
