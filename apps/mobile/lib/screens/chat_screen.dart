import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../connection/connector.dart';
import '../notifications/alerts.dart';
import '../protocol/models.dart';
import '../state/store.dart';
import '../ui/theme.dart';
import '../widgets/composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/question_dock.dart';
import '../widgets/question_panel.dart';
import '../widgets/session_card.dart';
import '../widgets/tool_chip.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.sessionId,
    required this.store,
    this.questionId,
    this.alerts,
  });
  static const route = '/chat';
  final String sessionId;
  /// The question a notification named, selected once it is known.
  final String? questionId;
  /// Notification taps that reuse an open chat.
  final ValueListenable<AlertTarget?>? alerts;
  final FluorineStore store;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  final _draft = TextEditingController();
  String? _deferredQuestionId;
  String? _selectedQuestionId;
  int _questionIndex = 0;
  late String? _targetQuestionId = widget.questionId;
  bool _targetClosed = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_updated);
    widget.alerts?.addListener(_alerted);
    widget.store.open(widget.sessionId, refresh: true);
    // After open: a cached history must not count as proof the target closed.
    _syncQuestions();
    _scrollAfterLayout();
    unawaited(cancelAlert(widget.sessionId));
  }

  void _alerted() {
    final target = widget.alerts?.value;
    // A buried chat for the same session must not take the tap.
    if (target?.sessionId != widget.sessionId ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (target?.questionId case final questionId?) {
      _targetQuestionId = questionId;
      _targetClosed = false;
      _deferredQuestionId = null;
      _updated();
    }
  }

  void _updated() {
    widget.store.open(widget.sessionId);
    _syncQuestions();
    final atBottom = !_scroll.hasClients || _scroll.position.extentAfter <= 32;
    setState(() {});
    if (atBottom) _scrollAfterLayout();
  }

  void _syncQuestions() {
    final questions =
        widget.store.questionsBySession[widget.sessionId] ?? const <Question>[];
    if (_targetQuestionId case final target?) {
      if (questions.any((q) => q.id == target)) {
        _selectedQuestionId = target;
        _targetQuestionId = null;
      } else if (widget.store.historyState(widget.sessionId) ==
          ChatHistoryState.loaded) {
        _targetClosed = true;
        _targetQuestionId = null;
      }
    }
    final index = questions.indexWhere((q) => q.id == _selectedQuestionId);
    _questionIndex = questions.isEmpty
        ? 0
        : index >= 0
        ? index
        : _questionIndex.clamp(0, questions.length - 1);
    _selectedQuestionId = questions.isEmpty
        ? null
        : questions[_questionIndex].id;
    if (_selectedQuestionId != _deferredQuestionId) _deferredQuestionId = null;
  }

  void _selectQuestion(List<Question> questions, int index) {
    setState(() {
      _questionIndex = index;
      _selectedQuestionId = questions[index].id;
      _deferredQuestionId = null;
    });
  }

  void _scrollAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final id = widget.sessionId;
    final session = store.sessions
        .where((session) => session.id == id)
        .firstOrNull;
    final items = store.itemsBySession[id] ?? const <ChatItem>[];
    final questions = store.questionsBySession[id] ?? const <Question>[];
    final connected = store.connection.state == BrokerState.connected;
    final history = store.historyState(id);
    final historyNotice = switch (history) {
      ChatHistoryState.reconnecting => 'Reconnect to load this conversation.',
      ChatHistoryState.waiting => 'Waiting for the session list…',
      ChatHistoryState.loading => 'Loading conversation…',
      ChatHistoryState.failed => 'Could not load this conversation.',
      ChatHistoryState.ended => 'This session has ended.',
      ChatHistoryState.loaded when items.isEmpty && questions.isEmpty =>
        'Send a message to pi to start.',
      ChatHistoryState.loaded => null,
    };
    final palette = store.theme ?? fallbackTheme;
    final question = questions.isEmpty || _targetQuestionId != null
        ? null
        : questions[_questionIndex];
    final asking = question != null && question.id != _deferredQuestionId;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              session?.project ?? 'Session',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (session != null)
              Text(
                session.tmux?.label ?? 'No tmux',
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          if (session != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SessionStatusChip(
                status: session.status,
                palette: palette,
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: historyNotice != null
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              historyNotice,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          if (history == ChatHistoryState.failed)
                            TextButton(
                              onPressed: () => store.open(id, retry: true),
                              child: const Text('Retry'),
                            ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Padding(
                        key: ValueKey(item.id),
                        padding: const EdgeInsets.only(bottom: 14),
                        child: item.role == ChatRole.tool
                            ? ToolChip(item: item)
                            : MessageBubble(item: item),
                      );
                    },
                  ),
          ),
          if (_targetClosed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Semantics(
                liveRegion: true,
                child: const Text(
                  'The question from that notification has closed.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          if (asking)
            AnswerSheet(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (questions.length > 1)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Previous question',
                          onPressed: () => _selectQuestion(
                            questions,
                            (_questionIndex - 1 + questions.length) %
                                questions.length,
                          ),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Next question',
                          onPressed: () => _selectQuestion(
                            questions,
                            (_questionIndex + 1) % questions.length,
                          ),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  QuestionPanel(
                    key: ValueKey((id, question.id)),
                    question: question,
                    enabled: connected,
                    highlight: themeColor(
                      palette.warning,
                      fallbackTheme.warning,
                    ),
                    answer: (value) => store.answer(id, question.id, value),
                    questionnaireDraft: (question) =>
                        store.questionnaireDraftFor(id, question),
                    source: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        questions.length == 1
                            ? 'pi is asking'
                            : 'pi is asking, ${_questionIndex + 1} of ${questions.length}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _deferredQuestionId = question.id),
                    child: const Text('Write to pi instead'),
                  ),
                ],
              ),
            )
          else ...[
            if (question != null)
              TextButton(
                onPressed: () => setState(() => _deferredQuestionId = null),
                child: const Text('Back to the question'),
              ),
            Composer(
              controller: _draft,
              connected: connected && session != null,
              working: session?.status == SessionStatus.working,
              waiting: session?.status == SessionStatus.waiting,
              commands: store.commandsFor(id),
              send: (text, mode) => store.prompt(id, text, deliverAs: mode),
              stop: () => store.abort(id),
            ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    widget.store.removeListener(_updated);
    widget.alerts?.removeListener(_alerted);
    _scroll.dispose();
    _draft.dispose();
    super.dispose();
  }
}
