import 'dart:async';
import 'dart:collection';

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
  const ChatScreen({super.key, required this.sessionId, required this.store});
  static const route = '/chat';
  final String sessionId;
  final FluorineStore store;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  int? _openedEpoch;
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_updated);
    _openWhenConnected();
    _scrollAfterLayout();
    unawaited(cancelAlert(widget.sessionId));
  }

  void _openWhenConnected() {
    final epoch = widget.store.connectionEpoch;
    if (widget.store.connection.state != BrokerState.connected ||
        _openedEpoch == epoch) {
      return;
    }
    _openedEpoch = epoch;
    widget.store.open(widget.sessionId);
  }

  void _updated() {
    _openWhenConnected();
    final atBottom = !_scroll.hasClients || _scroll.position.extentAfter <= 32;
    setState(() {});
    if (atBottom) _scrollAfterLayout();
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
    final palette = store.theme ?? fallbackTheme;
    final question = questions.firstOrNull;
    final asking = question != null && !_writing;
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
            child: items.isEmpty && questions.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        !connected
                            ? 'Reconnect to load this conversation.'
                            : session == null
                            ? 'Waiting for the session.'
                            : 'Send a message to pi to start.',
                        textAlign: TextAlign.center,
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
          if (asking)
            AnswerSheet(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  QuestionPanel(
                    key: ValueKey(question.id),
                    question: question,
                    enabled: connected,
                    highlight: themeColor(
                      palette.warning,
                      fallbackTheme.warning,
                    ),
                    answer: (value) => store.answer(id, question.id, value),
                    source: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        questions.length == 1
                            ? 'pi is asking'
                            : 'pi is asking, 1 of ${questions.length}',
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
                    onPressed: () => setState(() => _writing = true),
                    child: const Text('Write to pi instead'),
                  ),
                ],
              ),
            )
          else ...[
            if (question != null)
              TextButton(
                onPressed: () => setState(() => _writing = false),
                child: const Text('Back to the question'),
              ),
            Composer(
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
    _scroll.dispose();
    super.dispose();
  }
}
