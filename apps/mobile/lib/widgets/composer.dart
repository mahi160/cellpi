import 'package:material_ui/material_ui.dart';

import '../protocol/input_limits.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';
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

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  static final _commandName = RegExp(r'^/([^\s]+)');
  static final _commandPrefix = RegExp(r'^/[^\s]*$');
  TextEditingController get _text => widget.controller;
  DeliverAs _mode = DeliverAs.followUp;

  @override
  void didUpdateWidget(Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.working) _mode = DeliverAs.followUp;
  }

  bool get _blockedCommand {
    if (!widget.working && !widget.waiting) return false;
    final text = _text.text.trim();
    final match = _commandName.firstMatch(text);
    if (match == null) return false;
    return widget.commands.any((command) => command.name == match[1]);
  }

  bool get _canSend =>
      widget.connected &&
      !widget.sending &&
      _text.text.trim().isNotEmpty &&
      textLimitError(_text.text.trim()) == null &&
      !_blockedCommand;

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

  void _send() {
    if (!_canSend) return;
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
            final compact = constraints.maxHeight < 200;
            final labelSize = MediaQuery.textScalerOf(context).scale(14);
            final inlineMode = compact || constraints.maxWidth < labelSize * 13 + 48;
            final gutter = compact ? 4.0 : 10.0;
            final padding = EdgeInsets.fromLTRB(16, gutter, 12, gutter);
            return Padding(
              padding: padding,
              child: ListenableBuilder(
                listenable: _text,
                builder: (context, _) {
                  final matches = _matches;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (widget.header case final header?)
                        Flexible(child: SingleChildScrollView(child: header)),
                      if (matches.isNotEmpty)
                        Flexible(child: _commandSuggestions(matches)),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.deflate(padding).maxHeight,
                        ),
                        child: _controls(context, inlineMode),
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

  Widget _controls(BuildContext context, bool inlineMode) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (widget.connected && _blockedCommand)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Pi is busy. Wait before sending a command.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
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
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  style: TextStyle(
                    color: readableOn(
                      colors.onSurface,
                      colors.surfaceContainer,
                    ),
                  ),
                  enabled: widget.connected,
                  minLines: 1,
                  maxLines: 5,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: widget.connected ? 'Message pi' : 'Disconnected',
                    helperText: widget.sending ? 'Sending…' : null,
                    errorText:
                        textLimitError(_text.text.trim()) ??
                        (_text.text.trim().isEmpty ? null : widget.error),
                    errorMaxLines: 3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (widget.working && inlineMode)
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
                    PopupMenuItem(
                      value: DeliverAs.followUp,
                      child: Text('Follow-up'),
                    ),
                  ],
                ),
              IconButton.filled(
                tooltip: 'Send prompt',
                icon: const Icon(Icons.send),
                onPressed: _canSend ? _send : null,
              ),
              if (widget.working)
                IconButton(
                  tooltip: 'Stop run',
                  color: colors.error,
                  icon: const Icon(Icons.stop_circle_outlined),
                  onPressed: widget.connected ? widget.stop : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
