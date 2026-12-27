import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../connection/connector.dart';
import '../notifications/alerts.dart';
import '../protocol/models.dart';
import '../state/store.dart';
import '../ui/theme.dart';
import '../widgets/answer_sheet.dart';
import '../widgets/composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/model_sheet.dart';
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
  final CellPiStore store;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  List<ChatItem> _items = const [];
  bool _omitted = false;
  bool _following = true;
  bool _unseen = false;
  bool _followScheduled = false;
  bool _jumping = false;
  String? _deferredQuestionId;
  String? _selectedQuestionId;
  int _questionIndex = 0;
  late String? _targetQuestionId = widget.questionId;
  bool _targetClosed = false;
  /// Set while waiting for the pi process to show its new session.
  ({int pid, Timer timeout})? _replacing;
  late VoidCallback _stopChatUpdates;
  late final AppLifecycleListener _lifecycle;
  bool _top = false;
  late bool _foreground;
  bool _visibilityScheduled = false;

  @override
  void initState() {
    super.initState();
    _foreground = _onScreen(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = _onScreen(state);
        _updateVisibility();
      },
    );
    widget.alerts?.addListener(_alerted);
    _scroll.addListener(_trackScroll);
    _watchChat();
    _scrollAfterLayout();
  }

  void _watchChat() {
    final store = widget.store;
    _items = store.itemsFor(widget.sessionId);
    _omitted = store.earlierOmitted(widget.sessionId);
    _stopChatUpdates = store.listenToChat(widget.sessionId, _updated);
    store.connectionChanges.addListener(_updated);
    store.hostChanges.addListener(_updated);
    store.directoryChanges.addListener(_followReplacement);
    _syncQuestions();
  }

  void _unwatchChat(CellPiStore store) {
    store.hideChat(this);
    _stopChatUpdates();
    store.connectionChanges.removeListener(_updated);
    store.hostChanges.removeListener(_updated);
    store.directoryChanges.removeListener(_followReplacement);
    _replacing?.timeout.cancel();
    _replacing = null;
  }

  void _followReplacement() {
    final replacing = _replacing;
    if (replacing == null || ModalRoute.of(context)?.isCurrent != true) return;
    final next = widget.store.successorOf(widget.sessionId, replacing.pid);
    if (next == null) return;
    replacing.timeout.cancel();
    _replacing = null;
    Navigator.of(context).pushReplacementNamed(ChatScreen.route, arguments: next);
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );

  /// The session as it is now, or null with the reason why it can't be replaced.
  SessionSummary? _replaceable() {
    final store = widget.store;
    final id = widget.sessionId;
    final session = store.sessionFor(id);
    final String problem;
    if (store.connectionFor(id).state != BrokerState.connected ||
        !store.isCurrent(id) ||
        session == null ||
        !session.control) {
      problem = 'Not connected. Not sent.';
    } else if (session.status == SessionStatus.waiting ||
        store.questionsFor(id).isNotEmpty) {
      problem = 'Answer the question first.';
    } else {
      return session;
    }
    _say(problem);
    return null;
  }

  Future<void> _newSession() async {
    final store = widget.store;
    final id = widget.sessionId;
    var session = _replaceable();
    if (session == null) return;
    if (session.status == SessionStatus.working) {
      if (!await _confirm(
            'Start a new session?',
            'The current run stops. The conversation stays saved on the computer.',
            'New session',
          ) ||
          !mounted ||
          widget.sessionId != id) {
        return;
      }
      session = _replaceable();
      if (session == null) return;
    }
    if (!store.newSession(id)) return _say('Not connected. Not sent.');
    final pid = session.pid;
    _replacing?.timeout.cancel();
    setState(() {
      _replacing = (
        pid: pid,
        timeout: Timer(const Duration(seconds: 10), () {
          // Registered behind another route: follow it once back on top.
          if (store.successorOf(id, pid) != null) return;
          setState(() => _replacing = null);
          _say("Couldn't start a new session.");
        }),
      );
    });
  }

  Future<void> _endSession() async {
    final store = widget.store;
    final id = widget.sessionId;
    final navigator = Navigator.of(context);
    if (!await _confirm(
          'Close this session?',
          'pi quits on the computer. The conversation stays saved there.',
          'Close session',
        ) ||
        !mounted ||
        widget.sessionId != id) {
      return;
    }
    if (!store.endSession(id)) return _say('Not connected. Not sent.');
    await navigator.maybePop();
  }

  bool _onScreen(AppLifecycleState? state) => switch (state) {
    null || AppLifecycleState.inactive || AppLifecycleState.resumed => true,
    _ => false,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _top = ModalRoute.isCurrentOf(context) ?? true;
    _updateVisibility();
    if (_top && _replacing != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _followReplacement();
      });
    }
  }

  void _updateVisibility() {
    if (!_top || !_foreground) {
      widget.store.hideChat(this);
      return;
    }
    if (_visibilityScheduled || widget.store.isVisibleChat(this)) return;
    _visibilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityScheduled = false;
      if (mounted && _top && _foreground) {
        widget.store.showChat(this, widget.sessionId);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.alerts != widget.alerts) {
      oldWidget.alerts?.removeListener(_alerted);
      widget.alerts?.addListener(_alerted);
    }
    final changedSession = oldWidget.sessionId != widget.sessionId;
    if (!changedSession && oldWidget.store == widget.store) return;
    _unwatchChat(oldWidget.store);
    if (changedSession) {
      _deferredQuestionId = null;
      _selectedQuestionId = null;
      _questionIndex = 0;
      _targetQuestionId = widget.questionId;
      _targetClosed = false;
    }
    _following = true;
    _unseen = false;
    _watchChat();
    _updateVisibility();
    _scrollAfterLayout();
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
    _syncQuestions();
    final next = widget.store.itemsFor(widget.sessionId);
    final items = _retain(next);
    // With evicted items still on screen, the top has not moved.
    if (items.length == next.length) {
      _omitted = widget.store.earlierOmitted(widget.sessionId);
    }
    final changed = _items.length != items.length ||
        Iterable<int>.generate(items.length).any(
          (index) => _visibleItem(_items[index]) != _visibleItem(items[index]),
        );
    setState(() {
      _items = items;
      if (changed && !_following) _unseen = true;
    });
    if (_following) _scrollAfterLayout();
  }

  // Up to 50 evicted items stay while reading, so the reader's place holds.
  List<ChatItem> _retain(List<ChatItem> next) {
    if (_following || next.isEmpty) return next;
    final head = _items.indexWhere((item) => item.id == next.first.id);
    if (head <= 0) return next;
    if (head > 50) _omitted = true;
    return [..._items.sublist(max(0, head - 50), head), ...next];
  }

  void _syncQuestions() {
    final questions = widget.store.questionsFor(widget.sessionId);
    if (_targetQuestionId case final target?) {
      // Cached questions may be stale until this opening's history arrives.
      final settled =
          widget.store.isVisibleChat(this) &&
          widget.store.historyState(widget.sessionId) == ChatHistoryState.loaded;
      if (questions.any((q) => q.id == target)) {
        _selectedQuestionId = target;
        if (settled) _targetQuestionId = null;
      } else if (settled || _selectedQuestionId == target) {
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
      _targetQuestionId = null;
      _questionIndex = index;
      _selectedQuestionId = questions[index].id;
      _deferredQuestionId = null;
    });
  }

  Object _visibleItem(ChatItem item) =>
      (
        item.id,
        item.role,
        item.text,
        item.clipped,
        item.tool?.name,
        item.tool?.status,
      );

  void _trackScroll() {
    if (_jumping || !_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final atBottom = _scroll.position.extentAfter <= 32;
    if (_following == atBottom && (!atBottom || !_unseen)) return;
    setState(() {
      _following = atBottom;
      if (atBottom) _unseen = false;
    });
  }

  void _jumpToLatest() {
    if (_scroll.hasClients) _scroll.jumpTo(_scroll.offset); // stops a fling
    if (_selectingText) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _items = widget.store.itemsFor(widget.sessionId);
      _omitted = widget.store.earlierOmitted(widget.sessionId);
      _following = true;
      _unseen = false;
    });
    _scrollAfterLayout();
  }

  // Read-only excludes the composer.
  bool get _selectingText {
    final text = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    return text != null &&
        text.widget.readOnly &&
        !text.textEditingValue.selection.isCollapsed;
  }

  void _scrollAfterLayout() {
    if (_followScheduled) return;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (!position.hasContentDimensions) return;
      if (!_following) {
        _trackScroll();
      } else if (position.extentAfter > 0 &&
          // Jumping would cancel the finger's drag or fling, or move a selection.
          !position.isScrollingNotifier.value &&
          !_selectingText) {
        _jumping = true;
        try {
          position.jumpTo(position.maxScrollExtent);
        } finally {
          _jumping = false;
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Thinking level and context used of the window, whichever are known.
  String _usage(SessionSummary session) {
    String short(int tokens) => tokens >= 1000000
        ? '${(tokens / 1000000).toStringAsFixed(tokens % 1000000 == 0 ? 0 : 1)}M'
        : tokens >= 1000
        ? '${(tokens / 1000).round()}k'
        : '$tokens';
    final context = switch (session.contextUsage) {
      null => null,
      (tokens: null, :final window) => '? / ${short(window)}',
      (:final tokens?, :final window) =>
        '${short(tokens)} / ${short(window)}'
            '${window > 0 ? ' (${(tokens * 100 / window).round()}%)' : ''}',
    };
    return [
      if (session.thinking case final level?)
        level == 'off' ? 'thinking off' : level,
      ?context,
    ].join(' · ');
  }

  /// The project, its model, then thinking and context; tapping opens the picker.
  Widget _title(
    BuildContext context,
    SessionSummary? session,
    bool connected, {
    required bool short,
  }) {
    final project = Text(
      session?.project ?? 'Session',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final ref = session?.model;
    if (session == null) return project;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final canSwitch =
        connected && widget.store.modelsFor(widget.sessionId).isNotEmpty;
    if (ref == null && !canSwitch) return project;
    Widget line(String text) => Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(color: muted),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final title = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          project,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: line(ref?.replaceFirst('/', ' · ') ?? 'Choose model'),
              ),
              if (canSwitch) Icon(Icons.expand_more, size: 16, color: muted),
            ],
          ),
          if (_usage(session) case final usage
              when !short && ref != null && usage.isNotEmpty)
            line(usage),
        ],
      ),
    );
    if (!canSwitch) return title;
    return Tooltip(
      message: 'Change model or thinking',
      child: InkWell(
        onTap: () => showModelSheet(context, widget.store, widget.sessionId),
        child: title,
      ),
    );
  }

  /// The host and tmux window, both kept so that like sessions can be told apart.
  PreferredSizeWidget _identity(
    BuildContext context,
    SessionSummary? session,
    bool connected,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final host = widget.store.hostNameFor(widget.sessionId);
    final tmux = session?.tmux?.label;
    final both = host != null && tmux != null;
    final width = MediaQuery.sizeOf(context).width;
    final twoLines = both && width < 500;
    Widget line(String text, {required bool device}) => Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        fontFamily: monoFamily,
        color: device
            ? deviceInk(widget.store.hostColorFor(widget.sessionId) ?? 0, colors)
            : colors.onSurfaceVariant,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final first = line(
      host ?? tmux ?? 'No tmux',
      device: host != null,
    );
    final scaler = MediaQuery.textScalerOf(context);
    return PreferredSize(
      preferredSize: Size.fromHeight(
        scaler.scale(18) + (twoLines ? scaler.scale(20) : 0) + 16,
      ),
      child: Tooltip(
        message: [?host, tmux ?? 'No tmux'].join(' · '),
        excludeFromSemantics: true,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: both && !twoLines
                        ? Row(
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: width * .4,
                                ),
                                child: first,
                              ),
                              line(' · ', device: false),
                              Flexible(child: line(tmux, device: false)),
                            ],
                          )
                        : first,
                  ),
                  if (session != null) ...[
                    const SizedBox(width: 8),
                    if (connected) SessionStatusChip(status: session.status)
                    else Text('Offline', style: theme.textTheme.labelMedium),
                  ],
                ],
              ),
              if (twoLines) line(tmux, device: false),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final id = widget.sessionId;
    final session = store.sessionFor(id);
    final questions = store.questionsFor(id);
    final connected = store.connectionFor(widget.sessionId).state == BrokerState.connected;
    final current = connected && session != null && store.isCurrent(id);
    final history = store.historyState(id);
    final historyNotice = _replacing != null ? 'Starting a new session…' : switch (history) {
      ChatHistoryState.reconnecting => 'Reconnect to load this conversation.',
      ChatHistoryState.waiting => 'Waiting for the session list…',
      ChatHistoryState.loading => 'Loading conversation…',
      ChatHistoryState.failed => 'Could not load this conversation.',
      ChatHistoryState.ended => 'This session has ended.',
      ChatHistoryState.loaded when _items.isEmpty && questions.isEmpty =>
        _omitted ? "Earlier items aren't shown." : 'Send a message to pi to start.',
      ChatHistoryState.loaded => null,
    };
    final host = store.hostNameFor(id);
    // Above a keyboard in landscape, the header gives up room to the composer.
    final short =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        400;
    final question =
        questions.isEmpty ||
            (_targetQuestionId != null &&
                _targetQuestionId != _selectedQuestionId)
        ? null
        : questions[_questionIndex];
    final asking = question != null && question.id != _deferredQuestionId;
    final closedNotice = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Semantics(
        liveRegion: true,
        child: const Text(
          'The question from that notification has closed.',
          textAlign: TextAlign.center,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        // Room for the title's three lines at its largest clamped text scale.
        toolbarHeight: short || session?.model == null ? 64 : 92,
        scrolledUnderElevation: 0,
        title: _title(context, session, current, short: short),
        actions: [
          if (current && session.control)
            PopupMenuButton<VoidCallback>(
              tooltip: 'Session options',
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  // pi cannot replace a session while a dialog is open.
                  enabled: session.status != SessionStatus.waiting,
                  value: () => unawaited(_newSession()),
                  child: const Text('New session'),
                ),
                PopupMenuItem(
                  value: () => unawaited(_endSession()),
                  child: const Text('Close session'),
                ),
              ],
            ),
        ],
        bottom: host == null && session == null
            ? null
            : _identity(context, session, connected),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(
              child: AnswerSheetArea(
                content: historyNotice != null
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
                    : _historyList(),
                sheet: asking
                    ? AnswerSheet(
                      onDismiss: () =>
                          setState(() => _deferredQuestionId = question.id),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_targetClosed) closedNotice,
                          QuestionPanel(
                            key: ValueKey((id, question.id)),
                            question: question,
                            enabled:
                                connected && store.canAnswer(id, question.id),
                            answer: (value) {
                              final messenger = ScaffoldMessenger.of(context);
                              void failed(String message) => messenger
                                  .showSnackBar(SnackBar(content: Text(message)));
                              if (!store.answer(
                                id,
                                question.id,
                                value,
                                onFailure: failed,
                              )) {
                                failed('Not connected. Not sent.');
                              }
                            },
                            questionnaireDraft: (question) =>
                                store.questionnaireDraftFor(id, question),
                            source: _sheetHeader(questions, question),
                          ),
                        ],
                      ),
                    )
                    : null,
              ),
            ),
            if (!asking)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: constraints.maxHeight),
                child: Composer(
                  controller: store.promptDraftFor(id).text,
                  sending: store.promptDraftFor(id).sending,
                  images: store.promptDraftFor(id).images,
                  canAttach: session?.images == true,
                  error: store.promptDraftFor(id).error,
                  connected: current,
                  working: session?.status == SessionStatus.working,
                  waiting: session?.status == SessionStatus.waiting,
                  commands: store.commandsFor(id),
                  send: (text, mode) => store.prompt(id, text, deliverAs: mode),
                  stop: () => store.abort(id),
                  header: !_targetClosed && question == null
                      ? null
                      : Center(
                          heightFactor: 1,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_targetClosed) closedNotice,
                              if (question != null)
                                FilledButton.tonalIcon(
                                  onPressed: () => setState(() => _deferredQuestionId = null),
                                  icon: const Icon(Icons.keyboard_arrow_up),
                                  label: const Text('Back to the question'),
                                ),
                            ],
                          ),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sheetHeader(List<Question> questions, Question question) {
    final theme = Theme.of(context);
    final ink = readableOn(
      warningInk(theme.colorScheme),
      theme.colorScheme.surfaceContainer,
    );
    final count = questions.length;
    void step(int by) =>
        _selectQuestion(questions, (_questionIndex + by + count) % count);
    return Row(
      children: [
        Icon(Icons.circle, size: 8, color: ink),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            count == 1
                ? 'pi is asking'
                : 'pi is asking, ${_questionIndex + 1} of $count',
            style: theme.textTheme.bodySmall?.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (count > 1) ...[
          IconButton(
            tooltip: 'Previous question',
            onPressed: () => step(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next question',
            onPressed: () => step(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
        IconButton(
          tooltip: 'Write to pi instead',
          onPressed: () => setState(() => _deferredQuestionId = question.id),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
      ],
    );
  }

  Widget _cutNote(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _historyList() => Stack(
    fit: StackFit.expand,
    children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) _scrollAfterLayout();
          return false;
        },
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          itemCount: _items.length,
          itemBuilder: (context, index) {
            final item = _items[index];
            // A run of tool calls reads as one block.
            final run = item.role == ChatRole.tool &&
                index + 1 < _items.length &&
                _items[index + 1].role == ChatRole.tool;
            return Padding(
              key: ValueKey(item.id),
              padding: EdgeInsets.only(bottom: run ? 4 : 20),
              // A fixed number of slots, so a note never resets a selection.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  index == 0 && _omitted
                      ? _cutNote("Earlier items aren't shown.")
                      : const SizedBox.shrink(),
                  item.role == ChatRole.tool
                      ? ToolChip(item: item)
                      : MessageBubble(item: item),
                  item.clipped
                      ? _cutNote('Cut off here. The rest is on the computer.')
                      : const SizedBox.shrink(),
                ],
              ),
            );
          },
        ),
      ),
      if (!_following)
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: 8,
          child: Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: FilledButton.tonalIcon(
              onPressed: _jumpToLatest,
              icon: const Icon(Icons.arrow_downward),
              label: Text(
                _unseen ? 'New activity · Jump to latest' : 'Jump to latest',
              ),
            ),
          ),
        ),
    ],
  );

  @override
  void dispose() {
    _lifecycle.dispose();
    _unwatchChat(widget.store);
    widget.alerts?.removeListener(_alerted);
    _scroll.dispose();
    super.dispose();
  }
}
