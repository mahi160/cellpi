import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../state/questionnaire_draft.dart';
import '../ui/theme.dart';
import 'question_panel.dart';

typedef PendingQuestion = ({SessionSummary session, Question question});

class AnswerSheetArea extends StatelessWidget {
  const AnswerSheetArea({super.key, required this.content, this.sheet});

  final Widget content;
  final Widget? sheet;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      return Column(
        children: [
          Expanded(child: content),
          if (sheet case final sheet?)
            ConstrainedBox(
              constraints: BoxConstraints(
                // Give the sheet priority when the keyboard leaves little room.
                maxHeight: max(height * 2 / 3, min(240.0, height)),
              ),
              child: sheet,
            ),
        ],
      );
    },
  );
}

class AnswerSheet extends StatelessWidget {
  const AnswerSheet({
    super.key,
    required this.child,
    this.header,
    this.collapsed = false,
  });
  final Widget child;
  final Widget? header;
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      elevation: 8,
      shadowColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (header case final header?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: header,
              ),
            Flexible(
              child: Offstage(
                offstage: collapsed,
                child: ExcludeFocus(
                  excluding: collapsed,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (header == null)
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
            ),
          ],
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
    this.enabledFor,
  });
  final List<PendingQuestion> pending;
  final bool enabled;
  final bool Function(String sessionId)? enabledFor;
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
  bool _collapsed = false;

  @override
  void didUpdateWidget(QuestionDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pending.isEmpty || oldWidget.pending.isEmpty) {
      _index = 0;
      _collapsed = false;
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
    final mutedInk = readableOn(
      colors.onSurfaceVariant,
      colors.surfaceContainer,
    );
    final muted = theme.textTheme.bodySmall?.copyWith(color: mutedInk);
    return AnswerSheet(
      collapsed: _collapsed,
      header: Row(
        children: [
          Expanded(
            child: _collapsed
                ? Text(count == 1 ? '1 pending question' : '$count pending questions')
                : Wrap(
                    spacing: 6,
                    children: [
                      Text(
                        count == 1 ? '1 needs you' : '$count need you',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: readableOn(widget.highlight, colors.surfaceContainer),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (count > 1) Text('${index + 1} of $count', style: muted),
                    ],
                  ),
          ),
          if (!_collapsed && count > 1) ...[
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
          IconButton(
            tooltip: _collapsed ? 'Expand questions' : 'Collapse questions',
            icon: Icon(_collapsed ? Icons.expand_less : Icons.expand_more),
            onPressed: () {
              if (!_collapsed) FocusScope.of(context).unfocus();
              setState(() => _collapsed = !_collapsed);
            },
          ),
        ],
      ),
      child: QuestionPanel(
        key: ValueKey((session.id, question.id)),
        question: question,
        enabled: widget.enabledFor?.call(session.id) ?? widget.enabled,
        answer: (value) => widget.answer(session.id, question.id, value),
        questionnaireDraft: (question) =>
            widget.questionnaireDraft(session.id, question),
        source: Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: mutedInk,
              textStyle: muted?.copyWith(fontFamily: 'monospace'),
            ),
            onPressed: () => widget.open(session.id),
            child: Text(session.tmux?.label ?? session.project),
          ),
        ),
      ),
    );
  }
}
