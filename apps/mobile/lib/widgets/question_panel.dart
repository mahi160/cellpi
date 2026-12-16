import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

const _tall = Size.fromHeight(54);

class QuestionPanel extends StatelessWidget {
  const QuestionPanel({
    super.key,
    required this.question,
    required this.enabled,
    required this.highlight,
    required this.answer,
    this.source,
  });
  final Question question;
  final bool enabled;
  final Color highlight;
  final ValueChanged<AnswerValue> answer;
  final Widget? source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final answerable =
        question.answerable && question.kind != QuestionKind.view;
    final quiet = FilledButton.styleFrom(
      minimumSize: _tall,
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 22),
    );
    final Widget fields = !answerable
        ? Text('Answer in the terminal', style: theme.textTheme.bodySmall)
        : switch (question.kind) {
            QuestionKind.confirm => Row(
              children: [
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: _tall,
                      backgroundColor: highlight,
                      foregroundColor: contrastInk(highlight),
                    ),
                    onPressed: enabled
                        ? () => answer(const AnswerBool(true))
                        : null,
                    child: const Text('Yes'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: quiet.copyWith(
                      alignment: Alignment.center,
                    ),
                    onPressed: enabled
                        ? () => answer(const AnswerBool(false))
                        : null,
                    child: const Text('No'),
                  ),
                ),
              ],
            ),
            QuestionKind.select => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final option in question.options ?? const <String>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton(
                      style: quiet,
                      onPressed: enabled
                          ? () => answer(AnswerText(option))
                          : null,
                      child: Text(option),
                    ),
                  ),
              ],
            ),
            QuestionKind.input => _AnswerInput(
              placeholder: question.placeholder,
              enabled: enabled,
              onAnswer: (value) => answer(AnswerText(value)),
            ),
            QuestionKind.questionnaire => _Questionnaire(
              items: question.items ?? const [],
              enabled: enabled,
              onAnswer: answer,
            ),
            QuestionKind.view => const SizedBox.shrink(),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ?source,
        Text(
          question.title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w500,
            height: 1.25,
          ),
        ),
        if (question.message case final message?) ...[
          const SizedBox(height: 6),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface.withAlpha(200),
            ),
          ),
        ],
        const SizedBox(height: 16),
        fields,
        if (answerable)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: enabled ? () => answer(const AnswerCancel()) : null,
              child: const Text('Cancel'),
            ),
          ),
      ],
    );
  }
}

class _AnswerInput extends StatefulWidget {
  const _AnswerInput({
    required this.placeholder,
    required this.enabled,
    required this.onAnswer,
  });
  final String? placeholder;
  final bool enabled;
  final ValueChanged<String> onAnswer;

  @override
  State<_AnswerInput> createState() => _AnswerInputState();
}

class _AnswerInputState extends State<_AnswerInput> {
  final _text = TextEditingController();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: _text,
          enabled: widget.enabled,
          onSubmitted: (value) {
            if (widget.enabled) widget.onAnswer(value);
          },
          decoration: InputDecoration(
            hintText: widget.placeholder ?? 'Your answer',
            fillColor: Theme.of(context).colorScheme.surface,
          ),
        ),
      ),
      const SizedBox(width: 8),
      IconButton.filled(
        tooltip: 'Send answer',
        onPressed: widget.enabled ? () => widget.onAnswer(_text.text) : null,
        icon: const Icon(Icons.arrow_upward),
      ),
    ],
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}

class _Questionnaire extends StatefulWidget {
  const _Questionnaire({
    required this.items,
    required this.enabled,
    required this.onAnswer,
  });
  final List<QuestionnaireItem> items;
  final bool enabled;
  final ValueChanged<AnswerValue> onAnswer;

  @override
  State<_Questionnaire> createState() => _QuestionnaireState();
}

class _QuestionnaireState extends State<_Questionnaire> {
  final _other = TextEditingController();
  final _answers = <AnswerSelection>[];
  QuestionOption? _selection;

  @override
  Widget build(BuildContext context) {
    if (_answers.length >= widget.items.length) {
      return const Text('Answer in the terminal');
    }
    final item = widget.items[_answers.length];
    final last = _answers.length + 1 == widget.items.length;
    final custom = _other.text.trim();
    final selected = _selection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${_answers.length + 1} of ${widget.items.length}: ${item.label}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Text(item.prompt),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final option in item.options)
              ChoiceChip(
                label: Text(option.label),
                selected: option == _selection,
                onSelected: widget.enabled
                    ? (selected) => setState(() {
                        _selection = selected ? option : null;
                        _other.clear();
                      })
                    : null,
              ),
          ],
        ),
        if (item.allowOther) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _other,
            enabled: widget.enabled,
            decoration: InputDecoration(
              hintText: 'Other…',
              fillColor: Theme.of(context).colorScheme.surface,
            ),
            onChanged: (_) => setState(() => _selection = null),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: _tall),
          onPressed: widget.enabled && (selected != null || custom.isNotEmpty)
              ? () {
                  final response = AnswerSelection(
                    id: item.id,
                    value: selected?.value ?? custom,
                    label: selected?.label ?? custom,
                  );
                  if (last) {
                    widget.onAnswer(AnswerItems([..._answers, response]));
                  } else {
                    setState(() {
                      _answers.add(response);
                      _selection = null;
                      _other.clear();
                    });
                  }
                }
              : null,
          child: Text(last ? 'Submit' : 'Next'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }
}
