import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../state/questionnaire_draft.dart';
import '../ui/theme.dart';
import 'question_panel.dart';

typedef PendingQuestion = ({SessionSummary session, Question question});

/// One pending question in the inbox, answerable in place.
class QuestionCard extends StatelessWidget {
  const QuestionCard({
    super.key,
    required this.pending,
    required this.enabled,
    required this.answer,
    required this.open,
    required this.questionnaireDraft,
    this.hostName,
    this.hostColor,
  });
  final PendingQuestion pending;
  final bool enabled;
  final ValueChanged<AnswerValue> answer;
  final VoidCallback open;
  final QuestionnaireDraft Function(Question question) questionnaireDraft;
  final String? hostName;
  final int? hostColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final paper = colors.surfaceContainer;
    final (:session, :question) = pending;
    final warning = readableOn(warningInk(colors), paper);
    final meta = theme.textTheme.bodySmall?.copyWith(
      fontFamily: monoFamily,
      fontSize: 12.5,
      color: readableOn(colors.onSurfaceVariant, paper),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      // Material, not a decorated box, so the rows inside keep their fill and ink.
      child: Material(
        color: paper,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(padding: const EdgeInsets.all(20), child: QuestionPanel(
        question: question,
        enabled: enabled,
        answer: answer,
        questionnaireDraft: questionnaireDraft,
        source: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              alignment: AlignmentDirectional.centerStart,
            ),
            onPressed: open,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.project,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: warning,
                        ),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (hostName case final host?) ...[
                              TextSpan(
                                text: host,
                                style: TextStyle(
                                  color: readableOn(
                                    deviceInk(hostColor ?? 0, colors),
                                    paper,
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const TextSpan(text: ' · '),
                            ],
                            TextSpan(text: session.tmux?.label ?? 'No tmux'),
                            if (!enabled) const TextSpan(text: ' · Offline'),
                          ],
                        ),
                        style: meta,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 20, color: warning),
              ],
            ),
          ),
        ),
      )),
      ),
    );
  }
}
