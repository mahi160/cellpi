import 'json.dart';

enum SessionStatus { idle, working, waiting, error }

enum ChatRole { user, assistant, tool, notice }

enum ToolStatus { running, ok, error }

enum QuestionKind { select, confirm, input, questionnaire, view }

enum SlashCommandSource { extension, prompt, skill }

final class SlashCommand {
  const SlashCommand({
    required this.name,
    this.description,
    required this.source,
  });
  final String name;
  final String? description;
  final SlashCommandSource source;

  factory SlashCommand.fromJson(JsonMap json) => SlashCommand(
    name: json.read<String>('name'),
    description: json.readOptional<String>('description'),
    source: json.readEnum('source', SlashCommandSource.values),
  );
}

final class ModelOption {
  const ModelOption({required this.ref, required this.name, required this.levels});

  /// `provider/id`.
  final String ref;
  final String name;

  /// The thinking levels this model supports.
  final List<String> levels;

  factory ModelOption.fromJson(JsonMap json) => ModelOption(
    ref: json.read<String>('ref'),
    name: json.read<String>('name'),
    levels: json.readList('levels', jsonString),
  );
}

final class TmuxInfo {
  const TmuxInfo({required this.pane, required this.label});
  final String pane;
  final String label;

  factory TmuxInfo.fromJson(JsonMap json) => TmuxInfo(
    pane: json.read<String>('pane'),
    label: json.read<String>('label'),
  );

  JsonMap toJson() => {'pane': pane, 'label': label};
}

final class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.pid,
    required this.cwd,
    required this.project,
    required this.tmux,
    required this.model,
    required this.status,
    required this.lastLine,
    required this.updatedAt,
    this.images = false,
    this.control = false,
    this.thinking,
    this.contextUsage,
  });

  final String id;
  final int pid;
  final String cwd;
  final String project;
  final TmuxInfo? tmux;
  final String? model;
  final SessionStatus status;
  final String lastLine;
  final int updatedAt;

  /// Whether this session's extension accepts prompt images.
  final bool images;

  /// Whether this session can be replaced or closed from the phone.
  final bool control;
  final String? thinking;

  /// Tokens in context, unknown just after compaction, of the model's window.
  final ({int? tokens, int window})? contextUsage;

  factory SessionSummary.fromJson(JsonMap json) {
    final tmux = json.read<JsonMap?>('tmux');
    final usage = json.readOptional<JsonMap>('context');
    return SessionSummary(
      id: json.read<String>('id'),
      pid: json.read<int>('pid'),
      cwd: json.read<String>('cwd'),
      project: json.read<String>('project'),
      tmux: tmux == null ? null : TmuxInfo.fromJson(tmux),
      model: json.read<String?>('model'),
      status: json.readEnum('status', SessionStatus.values),
      lastLine: json.read<String>('lastLine'),
      updatedAt: json.read<int>('updatedAt'),
      images: json.readOptional<bool>('images') == true,
      control: json.readOptional<bool>('control') == true,
      thinking: json.readOptional<String>('thinking'),
      contextUsage: usage == null
          ? null
          : (
              tokens: usage.read<int?>('tokens'),
              window: usage.read<int>('window'),
            ),
    );
  }

  JsonMap toJson() => {
    'id': id,
    'pid': pid,
    'cwd': cwd,
    'project': project,
    'tmux': tmux?.toJson(),
    'model': model,
    if (images) 'images': true,
    if (control) 'control': true,
    'thinking': ?thinking,
    'status': status.name,
    'lastLine': lastLine,
    'updatedAt': updatedAt,
  };
}

final class ToolInfo {
  const ToolInfo({required this.name, required this.status});
  final String name;
  final ToolStatus status;

  factory ToolInfo.fromJson(JsonMap json) => ToolInfo(
    name: json.read<String>('name'),
    status: json.readEnum('status', ToolStatus.values),
  );

  JsonMap toJson() => {'name': name, 'status': status.name};
}

final class ChatItem {
  const ChatItem({
    required this.id,
    required this.role,
    required this.text,
    required this.ts,
    this.tool,
    this.clipped = false,
  });
  final String id;
  final ChatRole role;
  final String text;
  final int ts;
  final ToolInfo? tool;

  /// The computer cut [text] short.
  final bool clipped;

  factory ChatItem.fromJson(JsonMap json) {
    final tool = json.readOptional<JsonMap>('tool');
    return ChatItem(
      id: json.read<String>('id'),
      role: json.readEnum('role', ChatRole.values),
      text: json.read<String>('text'),
      ts: json.read<int>('ts'),
      tool: tool == null ? null : ToolInfo.fromJson(tool),
      clipped: json.readOptional<bool>('clipped') == true,
    );
  }

  JsonMap toJson() => {
    'id': id,
    'role': role.name,
    'text': text,
    'ts': ts,
    if (tool case final info?) 'tool': info.toJson(),
    if (clipped) 'clipped': true,
  };
}

final class QuestionOption {
  const QuestionOption({
    required this.value,
    required this.label,
    this.description,
  });
  final String value;
  final String label;
  final String? description;

  factory QuestionOption.fromJson(JsonMap json) => QuestionOption(
    value: json.read<String>('value'),
    label: json.read<String>('label'),
    description: json.readOptional<String>('description'),
  );

  JsonMap toJson() => {
    'value': value,
    'label': label,
    if (description != null) 'description': description,
  };
}

final class QuestionnaireItem {
  QuestionnaireItem({
    required this.id,
    required this.label,
    required this.prompt,
    required List<QuestionOption> options,
    required this.allowOther,
  }) : options = List.unmodifiable(options);
  final String id;
  final String label;
  final String prompt;
  final List<QuestionOption> options;
  final bool allowOther;

  factory QuestionnaireItem.fromJson(JsonMap json) => QuestionnaireItem(
    id: json.read<String>('id'),
    label: json.read<String>('label'),
    prompt: json.read<String>('prompt'),
    options: json.readList(
      'options',
      (value) => QuestionOption.fromJson(jsonObject(value)),
    ),
    allowOther: json.read<bool>('allowOther'),
  );

  JsonMap toJson() => {
    'id': id,
    'label': label,
    'prompt': prompt,
    'options': options.map((option) => option.toJson()).toList(),
    'allowOther': allowOther,
  };
}

final class Question {
  Question({
    required this.id,
    required this.kind,
    required this.title,
    this.message,
    List<String>? options,
    this.placeholder,
    List<QuestionnaireItem>? items,
    required this.answerable,
  }) : options = options == null ? null : List.unmodifiable(options),
       items = items == null ? null : List.unmodifiable(items);

  final String id;
  final QuestionKind kind;
  final String title;
  final String? message;
  final List<String>? options;
  final String? placeholder;
  final List<QuestionnaireItem>? items;
  final bool answerable;

  factory Question.fromJson(JsonMap json) => Question(
    id: json.read<String>('id'),
    kind: json.readEnum('kind', QuestionKind.values),
    title: json.read<String>('title'),
    message: json.readOptional<String>('message'),
    options: json.containsKey('options')
        ? json.readList('options', jsonString)
        : null,
    placeholder: json.readOptional<String>('placeholder'),
    items: json.containsKey('items')
        ? json.readList(
            'items',
            (value) => QuestionnaireItem.fromJson(jsonObject(value)),
          )
        : null,
    answerable: json.read<bool>('answerable'),
  );

  JsonMap toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    if (message != null) 'message': message,
    if (options != null) 'options': options,
    if (placeholder != null) 'placeholder': placeholder,
    if (items case final questions?)
      'items': questions.map((item) => item.toJson()).toList(),
    'answerable': answerable,
  };
}

final class PairingPayload {
  PairingPayload._(
    this.key,
    this.port,
    List<String> hosts,
    this.hostId,
    this.name,
  ) : hosts = List.unmodifiable(hosts);
  final String key;
  final int port;
  final List<String> hosts;
  final String hostId;
  final String name;

  static final _hostIdPattern = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
  );
  static final _namePattern = RegExp(r'^[a-zA-Z0-9_.-]{1,64}$');

  factory PairingPayload.fromJson(JsonMap json) {
    final port = json.read<int>('p');
    if (json.read<int>('v') != 2 || port < 1024 || port > 65535) {
      throw const FormatException('Unsupported pairing version or port');
    }
    final key = json.read<String>('k');
    if (decodeBase64(key).length != 32) {
      throw const FormatException('Invalid pairing key');
    }
    final hostId = json.read<String>('id');
    final name = json.read<String>('name');
    if (!_hostIdPattern.hasMatch(hostId)) {
      throw const FormatException('Invalid pairing host ID');
    }
    if (!_namePattern.hasMatch(name)) {
      throw const FormatException('Invalid pairing host name');
    }
    return PairingPayload._(
      key,
      port,
      json.readList('h', jsonString),
      hostId,
      name,
    );
  }

  JsonMap toJson() => {
    'v': 2,
    'k': key,
    'p': port,
    'h': hosts,
    'id': hostId,
    'name': name,
  };
}

final class AnswerSelection {
  const AnswerSelection({
    required this.id,
    required this.value,
    required this.label,
  });
  final String id;
  final String value;
  final String label;

  factory AnswerSelection.fromJson(JsonMap json) => AnswerSelection(
    id: json.read<String>('id'),
    value: json.read<String>('value'),
    label: json.read<String>('label'),
  );

  JsonMap toJson() => {'id': id, 'value': value, 'label': label};
}

sealed class AnswerValue {
  const AnswerValue();

  static AnswerValue fromJson(Object? json) => switch (json) {
    String value => AnswerText(value),
    bool value => AnswerBool(value),
    List<Object?> values => AnswerItems(
      values
          .map((value) => AnswerSelection.fromJson(jsonObject(value)))
          .toList(),
    ),
    null => const AnswerCancel(),
    _ => throw const FormatException('Invalid answer'),
  };

  Object? toJson();
}

final class AnswerText extends AnswerValue {
  const AnswerText(this.value);
  final String value;

  @override
  String toJson() => value;
}

final class AnswerBool extends AnswerValue {
  const AnswerBool(this.value);
  final bool value;

  @override
  bool toJson() => value;
}

final class AnswerItems extends AnswerValue {
  AnswerItems(List<AnswerSelection> items) : items = List.unmodifiable(items);
  final List<AnswerSelection> items;

  @override
  List<JsonMap> toJson() => items.map((item) => item.toJson()).toList();
}

final class AnswerCancel extends AnswerValue {
  const AnswerCancel();

  @override
  Object? toJson() => null;
}
