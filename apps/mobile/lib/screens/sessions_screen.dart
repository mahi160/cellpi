import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import '../connection/connector.dart';
import '../connection/service.dart';
import '../protocol/models.dart';
import '../state/store.dart';
import '../ui/session_journal.dart';
import '../ui/theme.dart';
import '../update/updater.dart';
import '../widgets/question_dock.dart';
import '../widgets/session_card.dart';
import '../widgets/signal_mark.dart';
import 'chat_screen.dart';
import 'pair_screen.dart';

enum _Menu { update, pair, disconnect }

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key, required this.store});
  static const route = '/sessions';
  final FluorineStore store;

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  FluorineStore get store => widget.store;
  Release? _update;
  bool _downloading = false;
  double? _progress;
  List<SessionSummary>? _journalSource;
  List<JournalEntry> _journal = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_checkUpdate(manual: false));
  }

  void _say(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _checkUpdate({required bool manual}) async {
    try {
      final release = await checkForUpdate();
      if (!mounted) return;
      setState(() => _update = release);
      if (manual && release == null) _say('Fluorine is up to date.');
    } catch (_) {
      if (manual) _say('Could not check for updates.');
    }
  }

  Future<void> _install(Release release) async {
    setState(() {
      _downloading = true;
      _progress = null;
    });
    try {
      final opened = await installUpdate(release, (progress) {
        if (mounted) setState(() => _progress = progress);
      });
      if (!opened) _say('Allow installs from Fluorine, then tap Update again.');
    } catch (_) {
      _say('Could not download the update.');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _select(BuildContext context, _Menu action) async {
    if (action == _Menu.update) return _checkUpdate(manual: true);
    if (action == _Menu.pair) return _repair(context);
    try {
      if (await stopService() is! ServiceRequestSuccess) {
        throw StateError('Could not stop the connection');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not change the connection.')),
        );
      }
    }
  }

  // Nothing changes here: the Pair screen replaces the pairing once it has one.
  Future<void> _repair(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pair again?'),
        content: const Text(
          'Running /fluorine pair on your Mac makes a new key, and the current '
          'pairing stops working. This phone keeps it until you scan the new '
          'code.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      unawaited(Navigator.pushNamed<void>(context, PairScreen.route));
    }
  }

  Future<void> _connect(BuildContext context) async {
    if (await startService() is ServiceRequestSuccess || !context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not start the connection.')),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      store.directoryChanges,
      store.connectionChanges,
      store.themeChanges,
    ]),
    builder: (context, _) {
      final palette = store.theme ?? fallbackTheme;
      final colors = Theme.of(context).colorScheme;
      final status = store.connection;
      final warning = themeColor(palette.warning, fallbackTheme.warning);
      final (label, color, guidance) = switch (status.state) {
        BrokerState.connected => (
          'Connected',
          themeColor(palette.success, fallbackTheme.success),
          null,
        ),
        BrokerState.connecting => ('Searching for the Mac…', warning, null),
        BrokerState.retrying => (
          'Retrying connection…',
          warning,
          'Check that your phone can reach your Mac and the Fluorine broker is running.',
        ),
        BrokerState.retryingHandshake => (
          'Retrying connection…',
          warning,
          'A host responded, but pairing could not be confirmed. Check the '
              'broker on your Mac. If you made a new pairing code, scan it again.',
        ),
        BrokerState.disconnected => ('Connection stopped', colors.error, null),
        BrokerState.notPaired => ('Not connected', colors.error, null),
      };
      final online = status.state == BrokerState.connected;
      final stopped =
          status.state == BrokerState.disconnected ||
          status.state == BrokerState.notPaired;
      final sessions = store.sessions;
      if (!identical(sessions, _journalSource)) {
        _journal = sessionJournal(sessions);
        _journalSource = sessions;
      }
      final visible = _journal;
      final pending = <PendingQuestion>[
        for (final entry in visible)
          for (final session in entry.sessions)
            for (final question in store.questionsFor(session.id))
              (session: session, question: question),
      ];
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: 62,
          title: const Row(
            children: [SignalMark(), SizedBox(width: 8), Text('fluorine')],
          ),
          actions: [
            PopupMenuButton<_Menu>(
              onSelected: (action) => unawaited(_select(context, action)),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: _Menu.update,
                  child: Text('Check for updates'),
                ),
                const PopupMenuItem(value: _Menu.pair, child: Text('Re-pair')),
                if (!stopped)
                  const PopupMenuItem(
                    value: _Menu.disconnect,
                    child: Text('Disconnect'),
                  ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (_update case final release?)
                Card(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Fluorine ${release.version} is available',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            FilledButton(
                              onPressed: _downloading
                                  ? null
                                  : () => unawaited(_install(release)),
                              child: const Text('Update'),
                            ),
                          ],
                        ),
                        if (_downloading) ...[
                          const SizedBox(height: 8),
                          LinearProgressIndicator(value: _progress),
                        ],
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        online && status.host != null
                            ? 'Connected to ${status.host}'
                            : label,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (stopped)
                      TextButton(
                        onPressed: () => unawaited(_connect(context)),
                        child: const Text('Connect'),
                      )
                    else if (status.state == BrokerState.retryingHandshake)
                      TextButton(
                        onPressed: () => unawaited(_repair(context)),
                        child: const Text('Re-pair'),
                      ),
                  ],
                ),
              ),
              if (guidance != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 16, 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      guidance,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              Expanded(
                child: sessions.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                online
                                    ? 'No active sessions'
                                    : 'Waiting for the Mac',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                online
                                    ? 'Start pi in tmux on your Mac.'
                                    : stopped
                                    ? 'Tap Connect to resume.'
                                    : 'Sessions appear when the connection is restored.',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                        itemCount: visible.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                              child: Text(
                                sessions.length == 1
                                    ? '1 session'
                                    : '${sessions.length} sessions',
                                style: Theme.of(context).textTheme.headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.w500),
                              ),
                            );
                          }
                          final entry = visible[index - 1];
                          final workspace = entry.workspace;
                          if (workspace == null) {
                            return _sessionRow(
                              context,
                              entry.sessions.single,
                              palette,
                            );
                          }
                          final waiting = entry.sessions
                              .where(
                                (session) =>
                                    session.status == SessionStatus.waiting,
                              )
                              .length;
                          final count = entry.sessions.length;
                          return ExpansionTile(
                            key: PageStorageKey(workspace),
                            initiallyExpanded: true,
                            tilePadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            childrenPadding: const EdgeInsets.only(left: 12),
                            title: Text(
                              workspace,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            subtitle: Text(
                              '${count == 1 ? '1 session' : '$count sessions'}'
                              '${waiting > 0 ? ' · $waiting need${waiting == 1 ? 's' : ''} you' : ''}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            children: [
                              for (final session in entry.sessions)
                                _sessionRow(context, session, palette),
                            ],
                          );
                        },
                      ),
              ),
              if (pending.isNotEmpty)
                QuestionDock(
                  pending: pending,
                  enabled: online,
                  highlight: themeColor(
                    palette.warning,
                    fallbackTheme.warning,
                  ),
                  answer: store.answer,
                  questionnaireDraft: store.questionnaireDraftFor,
                  open: (id) => _openChat(context, id),
                ),
            ],
          ),
        ),
      );
    },
  );

  void _openChat(BuildContext context, String sessionId) =>
      unawaited(
        Navigator.pushNamed<void>(
          context,
          ChatScreen.route,
          arguments: sessionId,
        ),
      );

  Widget _sessionRow(
    BuildContext context,
    SessionSummary session,
    FluorineTheme palette,
  ) => SessionCard(
    key: ValueKey(session.id),
    session: session,
    palette: palette,
    onTap: () => _openChat(context, session.id),
  );
}
