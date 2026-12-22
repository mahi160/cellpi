import 'package:material_ui/material_ui.dart';

import '../protocol/input_limits.dart';
import '../protocol/models.dart';
import '../state/questionnaire_draft.dart';
import '../ui/theme.dart';

const _tall = Size.fromHeight(54);

class QuestionPanel extends StatelessWidget {
  const QuestionPanel({
    super.key,
    required this.question,
    required this.enabled,
    required this.highlight,
    required this.answer,
    required this.questionnaireDraft,
    this.source,
  });
  final Question question;
  final bool enabled;
  final Color highlight;
  final ValueChanged<AnswerValue> answer;
  final QuestionnaireDraft Function(Question) questionnaireDraft;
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
                      onPressed: enabled && textLimitError(option) == null
                          ? () => answer(AnswerText(option))
                          : null,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(option),
                          if (textLimitError(option) case final error?)
                            Text(error),
                        ],
                      ),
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
              draft: questionnaireDraft(question),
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

  void _send() {
    if (widget.enabled && textLimitError(_text.text) == null) {
      widget.onAnswer(_text.text);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _text,
    builder: (context, _) => Row(
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            enabled: widget.enabled,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              hintText: widget.placeholder ?? 'Your answer',
              fillColor: Theme.of(context).colorScheme.surface,
              errorText: textLimitError(_text.text),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: 'Send answer',
          onPressed: widget.enabled && textLimitError(_text.text) == null
              ? _send
              : null,
          icon: const Icon(Icons.arrow_upward),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}

class _Questionnaire extends StatelessWidget {
  const _Questionnaire({
    required this.draft,
    required this.enabled,
    required this.onAnswer,
  });
  final QuestionnaireDraft draft;
  final bool enabled;
  final ValueChanged<AnswerValue> onAnswer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final item = draft.item;
      if (item == null) return const Text('Answer in the terminal');
      final last = draft.step + 1 == draft.items.length;
      void advance() {
        if (!enabled || !draft.canAdvance) return;
        final answer = draft.advance();
        if (answer != null) onAnswer(answer);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${draft.step + 1} of ${draft.items.length}: ${item.label}',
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
                  selected: option.value == draft.selection?.value,
                  onSelected: enabled
                      ? (selected) => draft.select(selected ? option : null)
                      : null,
                ),
            ],
          ),
          if (item.allowOther) ...[
            const SizedBox(height: 8),
            TextField(
              controller: draft.other,
              enabled: enabled,
              onSubmitted: (_) => advance(),
              decoration: InputDecoration(
                hintText: 'Other…',
                fillColor: Theme.of(context).colorScheme.surface,
              ),
            ),
          ],
          if (draft.limitError case final error?)
            Text(
              error,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (draft.step > 0) ...[
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(minimumSize: _tall),
                    onPressed: enabled ? draft.back : null,
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: _tall),
                  onPressed: enabled && draft.canAdvance ? advance : null,
                  child: Text(last ? 'Submit' : 'Next'),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
