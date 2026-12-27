import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/input_limits.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';
import '../state/prompt_images.dart';
import '../state/speech.dart';
import '../ui/theme.dart';

class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.connected,
    required this.working,
    required this.waiting,
    required this.commands,
    required this.send,
    required this.stop,
    this.header,
    this.sending = false,
    this.error,
    this.images,
    this.canAttach = true,
  });
  final TextEditingController controller;
  final bool connected;
  final bool working;
  final bool waiting;
  final List<SlashCommand> commands;
  final void Function(String, DeliverAs?) send;
  final VoidCallback stop;
  final Widget? header;
  final bool sending;
  final String? error;

  /// The draft's images.
  final ValueNotifier<List<Uint8List>>? images;

  /// False when the session can't take images; any attached ones block sending.
  final bool canAttach;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  static final _commandName = RegExp(r'^/([^\s]+)');
  static final _commandPrefix = RegExp(r'^/[^\s]*$');
  TextEditingController get _text => widget.controller;
  DeliverAs _mode = DeliverAs.followUp;
  String? _attachError;
  // The field keeps focus when the buttons move between beside and below it.
  final _fieldKey = GlobalKey();
  List<Uint8List> get _images => widget.images?.value ?? const [];

  @override
  void didUpdateWidget(Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.working) _mode = DeliverAs.followUp;
  }

  bool get _command {
    final text = _text.text.trim();
    final match = _commandName.firstMatch(text);
    if (match == null) return false;
    return widget.commands.any((command) => command.name == match[1]);
  }

  /// Why this draft can't be sent as it is.
  String? get _blocked {
    if (_images.isNotEmpty) {
      if (!widget.canAttach) {
        return "This computer can't take images. Remove them to send.";
      }
      if (_command) return "A command can't take images. Remove them to send.";
    }
    if ((widget.working || widget.waiting) && _command) {
      return 'Pi is busy. Wait before sending a command.';
    }
    return null;
  }

  String? get _error =>
      textLimitError(_text.text.trim()) ??
      _attachError ??
      (_text.text.trim().isEmpty && _images.isEmpty ? null : widget.error);

  bool get _canSend =>
      widget.connected &&
      !widget.sending &&
      (_text.text.trim().isNotEmpty || _images.isNotEmpty) &&
      textLimitError(_text.text.trim()) == null &&
      _blocked == null;

  void _select(SlashCommand command) {
    final text = '/${command.name} ';
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  List<SlashCommand> get _matches {
    final text = _text.text.trimLeft();
    if (!widget.connected || !_commandPrefix.hasMatch(text)) return const [];
    return widget.commands
        .where((command) => command.name.startsWith(text.substring(1)))
        .toList();
  }

  Widget _commandSuggestions(List<SlashCommand> matches) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxHeight < kMinInteractiveDimension) {
        return const SizedBox.shrink();
      }
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 144),
        child: ListView.builder(
          primary: false,
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          itemCount: matches.length,
          itemBuilder: (_, index) {
            final command = matches[index];
            final description = command.description;
            return ListTile(
              title: Text(
                '/${command.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: description == null
                  ? null
                  : Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => _select(command),
            );
          },
        ),
      );
    },
  );

  Future<void> _attach(
    Future<List<Uint8List>> Function() load, {
    String? empty,
  }) async {
    final images = widget.images;
    if (images == null) return;
    var added = const <Uint8List>[];
    String? error;
    try {
      added = await load();
      if (added.isEmpty) error = empty;
    } on PlatformException catch (failure) {
      // MainActivity sends the images that made it along with what it left out.
      if (failure.details case final List<Object?> kept) {
        added = kept.cast<Uint8List>();
      }
      error = failure.message ?? "Couldn't read that image.";
    }
    final all = [...images.value, ...added];
    images.value = all.take(maxPromptImages).toList();
    const limit = 'Up to $maxPromptImages images per prompt.';
    if (all.length > maxPromptImages && !(error?.contains(limit) ?? false)) {
      error = [?error, limit].join(' ');
    }
    if (mounted) setState(() => _attachError = error);
  }

  Future<void> _dictate() async {
    // Another session's draft may be on screen by the time the dialog closes.
    final draft = _text;
    String? error;
    try {
      final heard = (await dictate())?.trim() ?? '';
      if (!mounted || heard.isEmpty) return;
      _insert(draft, heard);
    } on PlatformException {
      error = 'No speech recognition on this phone.';
    }
    if (mounted) setState(() => _attachError = error);
  }

  static void _insert(TextEditingController draft, String words) {
    final text = draft.text;
    final selection = draft.selection.isValid
        ? draft.selection
        : TextSelection.collapsed(offset: text.length);
    final before = selection.textBefore(text);
    final after = selection.textAfter(text);
    final gap = RegExp(r'\s');
    final lead = before.isEmpty || gap.hasMatch(before[before.length - 1])
        ? ''
        : ' ';
    final tail = after.isEmpty || gap.hasMatch(after[0]) ? '' : ' ';
    draft.value = TextEditingValue(
      text: '$before$lead$words$tail$after',
      selection: TextSelection.collapsed(
        offset: before.length + lead.length + words.length,
      ),
    );
  }

  Widget _thumbnails() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final (index, image) in _images.indexed)
          Stack(
            alignment: AlignmentDirectional.topEnd,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12, bottom: 4),
                child: Image.memory(
                  image,
                  width: 72,
                  height: 72,
                  cacheWidth: 216,
                  fit: BoxFit.cover,
                  semanticLabel: 'Attached image ${index + 1}',
                  errorBuilder: (_, _, _) => const SizedBox.square(
                    dimension: 72,
                    child: Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Remove image ${index + 1}',
                iconSize: 16,
                icon: const Icon(Icons.close),
                onPressed: () => widget.images!.value = [..._images]..removeAt(index),
              ),
            ],
          ),
      ],
    ),
  );

  void _send() {
    if (!_canSend) return;
    setState(() => _attachError = null);
    widget.send(_text.text.trim(), widget.working ? _mode : null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.onSurface.withAlpha(30))),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelSize = MediaQuery.textScalerOf(context).scale(14);
            // Short of room for larger text sooner.
            final compact = constraints.maxHeight < labelSize / 14 * 200;
            final inlineMode = compact || constraints.maxWidth < labelSize * 13 + 48;
            final gutter = compact ? 4.0 : 14.0;
            final padding = EdgeInsets.fromLTRB(16, gutter, 12, gutter);
            return Padding(
              padding: padding,
              child: ListenableBuilder(
                listenable: Listenable.merge([_text, widget.images]),
                builder: (context, _) {
                  final matches = _matches;
                  final header = widget.header;
                  final suggestions = matches.isEmpty
                      ? null
                      : _commandSuggestions(matches);
                  final error = compact ? _error : null;
                  final attached = _images.isEmpty && error == null
                      ? null
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (error != null)
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  error,
                                  style: TextStyle(color: colors.error),
                                ),
                              ),
                            if (_images.isNotEmpty) _thumbnails(),
                          ],
                        );
                  final room = constraints.deflate(padding).maxHeight;
                  if (compact) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            // Starts at the field and its buttons.
                            reverse: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                ?header,
                                ?suggestions,
                                ?attached,
                                _controls(context, inlineMode, compact, room),
                              ],
                            ),
                          ),
                        ),
                        if (widget.working) _stopButton(colors),
                      ],
                    );
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (header != null)
                        Flexible(child: SingleChildScrollView(child: header)),
                      if (suggestions != null) Flexible(child: suggestions),
                      if (attached != null)
                        Flexible(child: SingleChildScrollView(child: attached)),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: room),
                        child: _controls(context, inlineMode, compact, room),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _stopButton(ColorScheme colors) => IconButton(
    tooltip: 'Stop run',
    color: colors.error,
    icon: const Icon(Icons.stop_circle_outlined),
    onPressed: widget.connected ? widget.stop : null,
  );

  Widget _controls(
    BuildContext context,
    bool inlineMode,
    bool compact,
    double room,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_blocked case final reason? when widget.connected)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(reason, style: Theme.of(context).textTheme.bodySmall),
          ),
        if (widget.working && !inlineMode)
          SegmentedButton<DeliverAs>(
            segments: const [
              ButtonSegment(value: DeliverAs.steer, label: Text('Steer')),
              ButtonSegment(value: DeliverAs.followUp, label: Text('Follow-up')),
            ],
            showSelectedIcon: false,
            selected: {_mode},
            onSelectionChanged: widget.connected
                ? (value) => setState(() => _mode = value.single)
                : null,
          ),
        Flexible(
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _inputRow(
              context,
              constraints.maxWidth,
              inlineMode: inlineMode,
              compact: compact,
              room: room,
            ),
          ),
        ),
      ],
    );
  }

  Widget _inputRow(
    BuildContext context,
    double width, {
    required bool inlineMode,
    required bool compact,
    required double room,
  }) {
    final colors = Theme.of(context).colorScheme;
    final attach = widget.images != null && widget.canAttach;
    final delivery = widget.working && inlineMode;
    // A short composer keeps Stop outside, where it cannot scroll away.
    final stop = widget.working && !compact;
    final buttons =
        1 + (attach ? 1 : 0) + (delivery ? 1 : 0) + (stop ? 1 : 0);
    // Too little room beside the buttons to read what is typed.
    final stacked =
        width - buttons * kMinInteractiveDimension - 8 <
        MediaQuery.textScalerOf(context).scale(14) * 11;
    final attachButton = !attach
        ? null
        : PopupMenuButton<void>(
            tooltip: 'Attach image',
            icon: const Icon(Icons.add_photo_alternate_outlined),
            enabled: widget.connected,
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: () =>
                    _attach(pasteImages, empty: 'No image on the clipboard.'),
                child: const Text('Paste image'),
              ),
              PopupMenuItem(
                onTap: () => _attach(pickImages),
                child: const Text('Choose image'),
              ),
            ],
          );
    final field = TextField(
      key: _fieldKey,
      controller: _text,
      contentInsertionConfiguration: widget.images == null || !widget.canAttach
          ? null
          : ContentInsertionConfiguration(
              allowedMimeTypes: const [
                'image/png',
                'image/jpeg',
                'image/gif',
                'image/webp',
              ],
              onContentInserted: (content) {
                if (content.data case final data?) {
                  _attach(() => encodeImage(data));
                } else {
                  setState(() => _attachError = "Couldn't read that image.");
                }
              },
            ),
      style: TextStyle(
        color: readableOn(colors.onSurface, colors.surfaceContainer),
      ),
      enabled: widget.connected,
      minLines: 1,
      maxLines: 5,
      onSubmitted: (_) => _send(),
      decoration: InputDecoration(
        hintText: widget.connected ? 'Message pi' : 'Disconnected',
        suffixIcon: IconButton(
          tooltip: 'Dictate',
          icon: const Icon(Icons.mic_none),
          onPressed: widget.connected ? _dictate : null,
        ),
        helperText: widget.sending ? 'Sending…' : null,
        // In the field it would push the caret out of a short composer.
        errorText: compact ? null : _error,
        errorMaxLines: 3,
      ),
    );
    // Never taller than a short composer's view, so the caret stays inside it.
    final input = compact
        ? ConstrainedBox(
            constraints: BoxConstraints(maxHeight: room),
            child: field,
          )
        : field;
    final actions = <Widget>[
      if (delivery)
        PopupMenuButton<DeliverAs>(
          tooltip: _mode == DeliverAs.steer
              ? 'Delivery: Steer'
              : 'Delivery: Follow-up',
          icon: const Icon(Icons.tune),
          enabled: widget.connected,
          initialValue: _mode,
          onSelected: (mode) => setState(() => _mode = mode),
          itemBuilder: (_) => const [
            PopupMenuItem(value: DeliverAs.steer, child: Text('Steer')),
            PopupMenuItem(value: DeliverAs.followUp, child: Text('Follow-up')),
          ],
        ),
      IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
        ),
        tooltip: 'Send prompt',
        icon: const Icon(Icons.send),
        onPressed: _canSend ? _send : null,
      ),
      if (stop) _stopButton(colors),
    ];
    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: input),
          Row(children: [?attachButton, const Spacer(), ...actions]),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ?attachButton,
        Expanded(child: input),
        const SizedBox(width: 8),
        ...actions,
      ],
    );
  }
}
