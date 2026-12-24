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
    required this.answer,
    required this.questionnaireDraft,
    this.source,
  });
  final Question question;
  final bool enabled;
  final ValueChanged<AnswerValue> answer;
  final QuestionnaireDraft Function(Question) questionnaireDraft;
  final Widget? source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final paper = colors.surfaceContainer;
    final answerable =
        question.answerable && question.kind != QuestionKind.view;
    final quiet = FilledButton.styleFrom(
      minimumSize: _tall,
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      side: BorderSide(color: colors.outlineVariant),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 22),
    );
    final Widget fields = !answerable
        ? Text(
            'Answer in the terminal',
            style: theme.textTheme.bodySmall?.copyWith(
              color: readableOn(colors.onSurface, paper),
            ),
          )
        : switch (question.kind) {
            QuestionKind.confirm => Row(
              children: [
                for (final (label, value) in [('Yes', true), ('No', false)]) ...[
                  if (!value) const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: quiet.copyWith(alignment: Alignment.center),
                      onPressed: enabled ? () => answer(AnswerBool(value)) : null,
                      child: Text(label),
                    ),
                  ),
                ],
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
        if (!answerable ||
            question.kind != QuestionKind.questionnaire ||
            question.items?.isNotEmpty != true)
          Text(
            question.title,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: readableOn(colors.onSurface, paper),
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        if (question.message case final message?) ...[
          const SizedBox(height: 6),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: readableOn(colors.onSurfaceVariant, paper),
            ),
          ),
        ],
        const SizedBox(height: 16),
        fields,
        if (answerable && question.kind != QuestionKind.confirm)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: readableOn(colors.primary, paper),
              ),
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

class _AnswerInputState extends State<_AnswerInput>
    with AutomaticKeepAliveClientMixin {
  final _text = TextEditingController();

  // A typed answer must survive being scrolled out of the inbox.
  @override
  bool get wantKeepAlive => true;

  void _send() {
    if (widget.enabled && textLimitError(_text.text) == null) {
      widget.onAnswer(_text.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _text,
      builder: (context, _) => _row(context),
    );
  }

  Widget _row(BuildContext context) => Row(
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
        style: IconButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
        ),
        tooltip: 'Send answer',
        onPressed: widget.enabled && textLimitError(_text.text) == null
            ? _send
            : null,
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
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final paper = colors.surfaceContainer;
      final ink = TextStyle(color: readableOn(colors.onSurface, paper));
      final item = draft.item;
      if (item == null) return Text('Answer in the terminal', style: ink);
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
            style: theme.textTheme.bodySmall?.merge(ink),
          ),
          const SizedBox(height: 4),
          Text(
            item.prompt,
            style: theme.textTheme.bodyLarge
                ?.copyWith(fontSize: 17, fontWeight: FontWeight.w600)
                .merge(ink),
          ),
          const SizedBox(height: 8),
          _choices(item.options),
          if (item.allowOther) ...[
            const SizedBox(height: 8),
            TextField(
              controller: draft.other,
              enabled: enabled,
              onSubmitted: (_) => advance(),
              decoration: InputDecoration(
                hintText: 'Other…',
                fillColor: colors.surface,
                hintStyle: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          ],
          if (draft.limitError case final error?)
            Text(
              error,
              style: theme.textTheme.bodySmall?.copyWith(
                color: readableOn(colors.error, paper),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (draft.step > 0) ...[
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: _tall,
                      foregroundColor: readableOn(colors.primary, paper),
                    ),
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

  Widget _choices(List<QuestionOption> options) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final labelStyle = theme.textTheme.labelLarge;
      final direction = Directionality.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      final useRows = options.any(
        (option) =>
            option.description?.trim().isNotEmpty == true ||
            TextPainter.computeWidth(
              text: TextSpan(text: option.label, style: labelStyle),
              textDirection: direction,
              textScaler: scaler,
            ) > constraints.maxWidth / 2,
      );
      if (!useRows) {
        return Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final option in options)
              ChoiceChip(
                label: Text(option.label),
                labelStyle: labelStyle,
                selected: option == draft.selection,
                onSelected: enabled
                    ? (selected) => draft.select(selected ? option : null)
                    : null,
              ),
          ],
        );
      }
      return RadioGroup<QuestionOption>(
        groupValue: draft.selection,
        onChanged: (option) {
          if (enabled) draft.select(option);
        },
        child: Column(
          children: [for (final option in options) _choiceRow(colors, option)],
        ),
      );
    },
  );

  Widget _choiceRow(ColorScheme colors, QuestionOption option) {
    final selected = option == draft.selection;
    final fill = selected ? colors.primaryContainer : colors.surface;
    final description = option.description?.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: RadioListTile<QuestionOption>(
        value: option,
        selected: selected,
        toggleable: true,
        enabled: enabled,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        tileColor: colors.surface,
        selectedTileColor: colors.primaryContainer,
        title: Text(
          option.label,
          style: TextStyle(color: readableOn(colors.onSurface, fill)),
        ),
        subtitle: description == null || description.isEmpty
            ? null
            : Text(
                description,
                style: TextStyle(color: readableOn(colors.onSurfaceVariant, fill)),
              ),
      ),
    );
  }
}
