import 'package:material_ui/material_ui.dart';

import '../protocol/input_limits.dart';
import '../protocol/messages.dart';
import '../protocol/models.dart';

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
  });
  final TextEditingController controller;
  final bool connected;
  final bool working;
  final bool waiting;
  final List<SlashCommand> commands;
  final void Function(String, DeliverAs?) send;
  final VoidCallback stop;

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

  Widget _commandSuggestions(BuildContext context) {
    final text = _text.text.trimLeft();
    final matches = _commandPrefix.hasMatch(text)
        ? widget.commands
              .where((command) => command.name.startsWith(text.substring(1)))
              .toList()
        : const <SlashCommand>[];
    // Leave room for the app bar and composer when the keyboard reduces the viewport.
    final height =
        (MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom -
                (widget.working ? 260 : 210))
            .clamp(0.0, 144.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (matches.isNotEmpty && height > 0)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: matches.length,
              itemBuilder: (_, index) {
                final command = matches[index];
                final description = command.description;
                return ListTile(
                  title: Text('/${command.name}'),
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
          ),
        if (_blockedCommand)
          Text(
            'Pi is busy. Wait before sending a command.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  void _send() {
    if (!_canSend) return;
    final text = _text.text.trim();
    widget.send(text, widget.working ? _mode : null);
    _text.clear();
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.connected)
                ListenableBuilder(
                  listenable: _text,
                  builder: (context, _) => _commandSuggestions(context),
                ),
              if (widget.working)
                SegmentedButton<DeliverAs>(
                  segments: const [
                    ButtonSegment(value: DeliverAs.steer, label: Text('Steer')),
                    ButtonSegment(
                      value: DeliverAs.followUp,
                      label: Text('Follow-up'),
                    ),
                  ],
                  showSelectedIcon: false,
                  selected: {_mode},
                  onSelectionChanged: widget.connected
                      ? (value) => setState(() => _mode = value.single)
                      : null,
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: ListenableBuilder(
                      listenable: _text,
                      builder: (context, _) => TextField(
                        controller: _text,
                        enabled: widget.connected,
                        minLines: 1,
                        maxLines: 5,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: widget.connected
                              ? 'Message pi'
                              : 'Disconnected',
                          errorText: textLimitError(_text.text.trim()),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ListenableBuilder(
                    listenable: _text,
                    builder: (_, _) => IconButton.filled(
                      tooltip: 'Send prompt',
                      icon: const Icon(Icons.send),
                      onPressed: _canSend ? _send : null,
                    ),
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
            ],
          ),
        ),
      ),
    );
  }
}
