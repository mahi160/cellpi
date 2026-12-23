import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import '../connection/connector.dart';
import '../connection/host_session.dart';
import '../connection/pairing_store.dart';
import '../connection/service.dart';
import '../protocol/models.dart';
import '../state/store.dart';
import '../ui/appearance.dart';
import '../ui/session_journal.dart';
import '../ui/theme.dart';
import '../update/updater.dart';
import '../widgets/question_dock.dart';
import '../widgets/session_card.dart';
import '../widgets/signal_mark.dart';
import 'chat_screen.dart';
import 'hosts_screen.dart';
import 'pair_screen.dart';

enum _Menu { appearance, update, pair, disconnect }

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({
    super.key,
    required this.store,
    this.now = DateTime.now,
    this.appearance,
    this.checkRelease = checkForUpdate,
  });
  static const route = '/sessions';
  final CellPiStore store;
  final DateTime Function() now;
  final Appearance? appearance;
  final Future<Release?> Function() checkRelease;

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  CellPiStore get store => widget.store;
  Release? _update;
  bool _downloading = false;
  final _progress = ValueNotifier<double?>(null);
  List<SessionSummary>? _journalSource;
  List<JournalEntry> _journal = const [];
  late final ValueNotifier<DateTime> _ageClock;
  late final AppLifecycleListener _ageLifecycle;
  Timer? _ageTimer;
  bool _current = false;

  @override
  void initState() {
    super.initState();
    _ageClock = ValueNotifier(widget.now());
    _ageLifecycle = AppLifecycleListener(onStateChange: _syncAgeClock);
    unawaited(_checkUpdate(manual: false));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _syncAgeClock(WidgetsBinding.instance.lifecycleState);
  }

  void _syncAgeClock(AppLifecycleState? state) {
    if (!_current ||
        (state != null &&
            state != AppLifecycleState.resumed &&
            state != AppLifecycleState.inactive)) {
      _ageTimer?.cancel();
      _ageTimer = null;
      return;
    }
    _ageClock.value = widget.now();
    _ageTimer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      _ageClock.value = widget.now();
    });
  }

  @override
  void dispose() {
    _ageLifecycle.dispose();
    _ageTimer?.cancel();
    _ageClock.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _say(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _checkUpdate({required bool manual}) async {
    try {
      final release = await widget.checkRelease();
      if (!mounted) return;
      setState(() => _update = release);
      if (manual && release == null) _say('CellPi is up to date.');
    } catch (_) {
      if (manual) _say('Could not check for updates.');
    }
  }

  Future<void> _install(Release release) async {
    _progress.value = null;
    setState(() => _downloading = true);
    try {
      final opened = await installUpdate(release, (progress) {
        if (mounted) _progress.value = progress;
      });
      if (!opened) _say('Allow installs from CellPi, then tap Update again.');
    } catch (_) {
      _say('Could not download the update.');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _select(BuildContext context, _Menu action) async {
    if (action == _Menu.appearance) return _chooseAppearance(context);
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

  Future<void> _chooseAppearance(BuildContext context) async {
    final appearance = widget.appearance;
    if (appearance == null) return;
    final mode = await showDialog<ThemeMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Appearance'),
        children: [
          for (final mode in ThemeMode.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, mode),
              child: Semantics(selected: appearance.value == mode, child: Text(appearanceLabel(mode))),
            ),
        ],
      ),
    );
    if (mode == null) return;
    try {
      await appearance.select(mode);
    } catch (_) {
      if (mounted) _say('Could not save appearance.');
    }
  }

  // Nothing changes here: the Pair screen replaces the pairing once it has one.
  Future<void> _repair(BuildContext context) async {
    try {
      if ((await savedHosts.load()).length > 1) {
        if (context.mounted) _openHosts(context);
        return;
      }
    } catch (_) {
      if (context.mounted) _say('Could not load saved hosts.');
      return;
    }
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pair again?'),
        content: const Text(
          'Running /cellpi pair on the host makes a new key, and the current '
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
      store.hostChanges,
    ]),
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final status = store.connection;
      final warning = warningInk(colors);
      final (label, color, guidance) = switch (status.state) {
        BrokerState.connected => (
          'Connected',
          successInk(colors),
          null,
        ),
        BrokerState.connecting => ('Searching for hosts…', warning, null),
        BrokerState.retrying => (
          'Retrying connection…',
          warning,
          'Check that your phone can reach the host and the broker is running.',
        ),
        BrokerState.retryingHandshake => (
          'Retrying connection…',
          warning,
          'A host responded, but pairing could not be confirmed. Check the '
              'broker on the host. If you made a new pairing code, scan it again.',
        ),
        BrokerState.disconnected => ('Connection stopped', colors.error, null),
        BrokerState.notPaired => ('Not connected', colors.error, null),
      };
      final online = status.state == BrokerState.connected;
      final hostCount = store.hosts.length;
      final connectedCount = store.hosts.values.where((host) => host.status.state == BrokerState.connected).length;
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
      final header = Column(
        children: [
          if (_update case final release?)
            Card(
              margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'CellPi ${release.version} is available',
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
                      ValueListenableBuilder(
                        valueListenable: _progress,
                        builder: (_, value, _) =>
                            LinearProgressIndicator(value: value),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(
              children: [
                Icon(Icons.circle, size: 8, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hostCount > 1 && !stopped
                        ? '$connectedCount of $hostCount hosts connected'
                        : online && status.host != null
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
              padding: const EdgeInsets.fromLTRB(24, 0, 8, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  guidance,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
        ],
      );
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: 64,
          scrolledUnderElevation: 0,
          title: const Row(
            children: [SignalMark(), SizedBox(width: 8), Text('CellPi')],
          ),
          actions: [
            IconButton(
              tooltip: 'Manage hosts',
              onPressed: () => _openHosts(context),
              icon: const Icon(Icons.dns_outlined),
            ),
            PopupMenuButton<_Menu>(
              onSelected: (action) => unawaited(_select(context, action)),
              itemBuilder: (_) => [
                if (widget.appearance != null)
                  const PopupMenuItem(value: _Menu.appearance, child: Text('Appearance')),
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
          child: AnswerSheetArea(
            content: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
              itemCount: visible.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) return header;
                if (sessions.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            online
                                ? 'No active sessions'
                                : 'Waiting for hosts',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            online
                                ? 'Start Pi on a connected host.'
                                : stopped
                                ? 'Tap Connect to resume.'
                                : 'Sessions appear when the connection is restored.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                if (index == 1) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Text(
                      sessions.length == 1
                          ? '1 session'
                          : '${sessions.length} sessions',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  );
                }
                final entry = visible[index - 2];
                final workspace = entry.workspace;
                if (workspace == null) {
                  return _sessionRow(context, entry.sessions.single);
                }
                final waiting = entry.sessions
                    .where(
                      (session) =>
                          session.status == SessionStatus.waiting,
                    )
                    .length;
                final count = entry.sessions.length;
                final host = store.hostNameFor(entry.sessions.first.id);
                return ExpansionTile(
                  key: PageStorageKey((
                    splitSessionId(entry.sessions.first.id)?.hostId,
                    workspace,
                  )),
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
                    '${host == null ? '' : '$host · '}'
                    '${count == 1 ? '1 session' : '$count sessions'}'
                    '${waiting > 0 ? ' · $waiting need${waiting == 1 ? 's' : ''} you' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  children: [
                    for (final session in entry.sessions)
                      _sessionRow(context, session),
                  ],
                );
              },
            ),
            sheet: pending.isEmpty
                ? null
                : QuestionDock(
                    pending: pending,
                    enabled: online,
                    enabledFor: (id) =>
                        store.connectionFor(id).state == BrokerState.connected,
                    highlight: warning,
                    answer: store.answer,
                    questionnaireDraft: store.questionnaireDraftFor,
                    open: (id) => _openChat(context, id),
                  ),
          ),
        ),
      );
    },
  );

  void _openHosts(BuildContext context) => unawaited(
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => HostsScreen(store: store))),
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
  ) => SessionCard(
    key: ValueKey(session.id),
    session: session,
    hostName: store.hostNameFor(session.id),
    online: store.connectionFor(session.id).state == BrokerState.connected,
    ageClock: _ageClock,
    onTap: () => _openChat(context, session.id),
  );
}
