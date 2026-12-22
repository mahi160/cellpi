import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../state/questionnaire_draft.dart';
import 'question_panel.dart';

typedef PendingQuestion = ({SessionSummary session, Question question});

class AnswerSheet extends StatelessWidget {
  const AnswerSheet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      elevation: 8,
      shadowColor: Colors.black,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .6,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: colors.onSurface.withAlpha(64),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class QuestionDock extends StatefulWidget {
  const QuestionDock({
    super.key,
    required this.pending,
    required this.enabled,
    required this.highlight,
    required this.answer,
    required this.open,
    required this.questionnaireDraft,
  });
  final List<PendingQuestion> pending;
  final bool enabled;
  final Color highlight;
  final void Function(String sessionId, String questionId, AnswerValue value)
  answer;
  final ValueChanged<String> open;
  final QuestionnaireDraft Function(String sessionId, Question question)
  questionnaireDraft;

  @override
  State<QuestionDock> createState() => _QuestionDockState();
}

class _QuestionDockState extends State<QuestionDock> {
  int _index = 0;

  @override
  void didUpdateWidget(QuestionDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pending.isEmpty || oldWidget.pending.isEmpty) {
      _index = 0;
      return;
    }
    final selected = oldWidget.pending[_index];
    final index = widget.pending.indexWhere(
      (entry) =>
          entry.session.id == selected.session.id &&
          entry.question.id == selected.question.id,
    );
    _index = index >= 0 ? index : _index.clamp(0, widget.pending.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pending.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = widget.pending.length;
    final index = _index;
    final (:session, :question) = widget.pending[index];
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return AnswerSheet(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                count == 1 ? '1 needs you' : '$count need you',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: widget.highlight,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (count > 1) ...[
                const SizedBox(width: 6),
                Text('${index + 1} of $count', style: muted),
                const Spacer(),
                IconButton.filledTonal(
                  tooltip: 'Previous question',
                  onPressed: () =>
                      setState(() => _index = (index - 1 + count) % count),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton.filledTonal(
                  tooltip: 'Next question',
                  onPressed: () =>
                      setState(() => _index = (index + 1) % count),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ],
          ),
          QuestionPanel(
            key: ValueKey((session.id, question.id)),
            question: question,
            enabled: widget.enabled,
            highlight: widget.highlight,
            answer: (value) => widget.answer(session.id, question.id, value),
            questionnaireDraft: (question) =>
                widget.questionnaireDraft(session.id, question),
            source: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: colors.onSurfaceVariant,
                  textStyle: muted?.copyWith(fontFamily: 'monospace'),
                ),
                onPressed: () => widget.open(session.id),
                child: Text(session.tmux?.label ?? session.project),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
