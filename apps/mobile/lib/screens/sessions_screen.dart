import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import '../connection/connector.dart';
import '../connection/host_session.dart';
import '../connection/pairing_store.dart';
import '../connection/service.dart';
import '../notifications/alerts.dart';
import '../protocol/models.dart';
import '../state/store.dart';
import '../ui/appearance.dart';
import '../ui/session_journal.dart';
import '../ui/theme.dart';
import '../update/updater.dart';
import '../widgets/device_segment.dart';
import '../widgets/question_card.dart';
import '../widgets/session_card.dart';
import '../widgets/signal_mark.dart';
import '../widgets/start_sheet.dart';
import 'chat_screen.dart';
import 'hosts_screen.dart';
import 'pair_screen.dart';

enum _Menu { appearance, update, pair, disconnect }

enum _State { needsYou, working, earlier }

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
  bool _alertsOff = false;
  bool _downloading = false;
  final _progress = ValueNotifier<double?>(null);
  /// The host the inbox is filtered to; null shows all.
  String? _device;
  /// The one section shown; null for every section.
  _State? _state;

  /// Pending questions in the order they arrived, so a new one never moves a card.
  final _asked = <(String, String)>{};
  late final ValueNotifier<DateTime> _ageClock;
  late final AppLifecycleListener _ageLifecycle;
  Timer? _ageTimer;
  bool _current = false;

  @override
  void initState() {
    super.initState();
    _ageClock = ValueNotifier(widget.now());
    _ageLifecycle = AppLifecycleListener(
      onStateChange: _syncAgeClock,
      onResume: () => unawaited(_checkAlerts()),
    );
    unawaited(_checkAlerts());
    unawaited(_checkUpdate(manual: false));
  }

  Future<void> _checkAlerts() async {
    final off = await alertsDenied();
    if (mounted && off != _alertsOff) setState(() => _alertsOff = off);
  }

  Future<void> _openAlertSettings() async {
    if (!await openAlertSettings()) {
      _say('Could not open notification settings.');
    }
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
          'Run /cellpi pair on the host and scan the new code. This phone '
          'keeps the current pairing until then.',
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
          'A host responded, but pairing could not be confirmed. Run '
              '/cellpi pair again on the host and scan the new code.',
        ),
        BrokerState.outdated => (
          'Update needed',
          warning,
          'Update pi-cellpi on that computer.',
        ),
        BrokerState.needsPairing => (
          'Pair again',
          warning,
          'Run /cellpi pair on the host, then re-pair it here.',
        ),
        BrokerState.disconnected => ('Connection stopped', colors.error, null),
        BrokerState.notPaired => ('Not connected', colors.error, null),
      };
      final online = status.state == BrokerState.connected;
      final hostCount = store.hosts.length;
      // With several hosts, the one header line cannot say which is stuck.
      final stuck = [
        if (hostCount > 1)
          for (final host in store.hosts.values)
            if (switch (host.status.state) {
                  BrokerState.needsPairing => 'pair again to connect',
                  BrokerState.outdated => 'update pi-cellpi on that computer',
                  _ => null,
                }
                case final reason?)
              '${host.name}: $reason',
      ];
      final needsPairing = store.hosts.values.any(
        (host) => host.status.state == BrokerState.needsPairing,
      );
      final connectedCount = store.hosts.values.where((host) => host.status.state == BrokerState.connected).length;
      final stopped =
          status.state == BrokerState.disconnected ||
          status.state == BrokerState.notPaired;
      final sessions = store.sessions;
      final devices = hostCount > 1
          ? (store.hosts.entries.toList()..sort((a, b) {
              final slot = a.value.color.compareTo(b.value.color);
              return slot == 0 ? a.key.compareTo(b.key) : slot;
            }))
          : const <MapEntry<String, HostConnection>>[];
      final device = devices.any((host) => host.key == _device) ? _device : null;
      String? hostOf(SessionSummary session) =>
          splitSessionId(session.id)?.hostId;
      bool onDevice(SessionSummary session) =>
          device == null || hostOf(session) == device;
      bool connected(SessionSummary session) =>
          store.connectionFor(session.id).state == BrokerState.connected;
      final pending = <(String, String), PendingQuestion>{
        for (final session in sessions)
          for (final question in store.questionsFor(session.id))
            (session.id, question.id): (session: session, question: question),
      };
      _asked
        ..removeWhere((key) => !pending.containsKey(key))
        ..addAll(pending.keys);
      final carded = {for (final key in pending.keys) key.$1};
      bool waiting(SessionSummary session) =>
          connected(session) && session.status == SessionStatus.waiting;
      final needing = [
        for (final session in sessions)
          if (carded.contains(session.id) || waiting(session)) session,
      ];
      bool shows(_State state) => _state == null || _state == state;
      final needRows = <SessionSummary>[];
      final working = <SessionSummary>[];
      final earlier = <SessionSummary>[];
      for (final session in sessions) {
        if (carded.contains(session.id) || !onDevice(session)) continue;
        if (waiting(session)) {
          needRows.add(session);
        } else if (connected(session) &&
            session.status == SessionStatus.working) {
          working.add(session);
        } else {
          earlier.add(session);
        }
      }
      final header = Column(
        children: [
          if (_alertsOff)
            Card(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Alerts are off. Allow notifications to hear from pi.',
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () => unawaited(_openAlertSettings()),
                        child: const Text('Open notification settings'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_update case final release?)
            Card(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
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
            padding: const EdgeInsets.fromLTRB(18, 2, 14, 0),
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
                else if (status.state == BrokerState.retryingHandshake ||
                    needsPairing)
                  TextButton(
                    onPressed: () => unawaited(_repair(context)),
                    child: const Text('Re-pair'),
                  ),
              ],
            ),
          ),
          for (final line in [
            if (guidance != null &&
                (hostCount <= 1 ||
                    (status.state != BrokerState.needsPairing &&
                        status.state != BrokerState.outdated)))
              guidance,
            ...stuck,
          ])
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 8, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  line,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
        ],
      );
      // One item, so scrolling and filtering keep what was typed into a card.
      final needsYou = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shows(_State.needsYou) &&
              (needRows.isNotEmpty ||
                  pending.values.any((entry) => onDevice(entry.session))))
            _heading(context, 'Needs you'),
          for (final key in _asked)
            if (pending[key] case final entry?)
              Visibility(
                key: ValueKey(key),
                visible: shows(_State.needsYou) && onDevice(entry.session),
                maintainState: true,
                child: QuestionCard(
                  pending: entry,
                  enabled: connected(entry.session),
                  hostName: store.hostNameFor(entry.session.id),
                  hostColor: store.hostColorFor(entry.session.id),
                  answer: (value) {
                    if (!store.answer(key.$1, key.$2, value)) {
                      _say('Not connected. Not sent.');
                    }
                  },
                  questionnaireDraft: (question) =>
                      store.questionnaireDraftFor(key.$1, question),
                  open: () => _openChat(context, key.$1),
                ),
              ),
        ],
      );
      final rows = <Widget>[
        if (shows(_State.needsYou)) ..._section(context, null, needRows),
        if (shows(_State.working)) ..._section(context, 'Working', working),
        if (shows(_State.earlier)) ..._section(context, 'Earlier', earlier),
      ];
      final needingHere = needing.where(onDevice).length;
      final nothingShown = switch (_state) {
        _ when !sessions.any(onDevice) => null,
        _State.needsYou when needingHere == 0 => 'Nothing needs you',
        _State.working when working.isEmpty => 'Nothing working',
        _State.earlier when earlier.isEmpty => 'Nothing earlier',
        _ => null,
      };
      final items = <Widget>[
        header,
        if (sessions.isEmpty)
          _empty(
            context,
            online ? 'No active sessions' : 'Waiting for hosts',
            online
                ? 'Start Pi on a connected host.'
                : stopped
                ? 'Tap Connect to resume.'
                : status.state == BrokerState.needsPairing
                ? 'Pair again to see sessions.'
                : 'Sessions appear when the connection is restored.',
          )
        else ...[
          needsYou,
          ...rows,
          if (device != null && !sessions.any(onDevice))
            _empty(
              context,
              'No sessions on ${store.hosts[device]?.name}',
              'Choose All to see your other devices.',
            ),
          if (nothingShown != null)
            _empty(context, nothingShown, 'Tap the filter again to see every session.'),
        ],
      ];
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: 64,
          scrolledUnderElevation: 0,
          title: const Row(
            children: [
              SignalMark(),
              SizedBox(width: 8),
              Flexible(child: Text('CellPi', overflow: TextOverflow.ellipsis)),
            ],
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
        floatingActionButton: store.startHosts.isEmpty
            ? null
            : FloatingActionButton(
                tooltip: 'Start pi',
                onPressed: () => unawaited(_startPi(context, device)),
                child: const Icon(Icons.add),
              ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (devices.isNotEmpty)
                DeviceSegment(
                  devices: [
                    for (final MapEntry(:key, :value) in devices)
                      (
                        id: key,
                        name: value.name,
                        color: value.color,
                        needing: needing.where((s) => hostOf(s) == key).length,
                      ),
                  ],
                  needing: needing.length,
                  selected: device,
                  onSelected: (id) => setState(() => _device = id),
                ),
              if (sessions.isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _stateFilter(needingHere),
                ),
              Expanded(
                child: ListView.builder(
                  // Room for the button, so it never covers the last row.
                  padding: EdgeInsets.only(
                    top: 8,
                    bottom: store.startHosts.isEmpty ? 32 : 96,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, index) => items[index],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _stateFilter(int needing) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
    child: Row(
      spacing: 8,
      children: [
        for (final (state, label) in [
          (_State.needsYou, needing == 0 ? 'Needs you' : 'Needs you · $needing'),
          (_State.working, 'Working'),
          (_State.earlier, 'Earlier'),
        ])
          FilterChip(
            label: Text(label),
            selected: _state == state,
            showCheckmark: false,
            side: BorderSide.none,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
            selectedColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            // Tapping the chosen state again shows every section.
            onSelected: (on) => setState(() => _state = on ? state : null),
          ),
      ],
    ),
  );

  Widget _heading(BuildContext context, String title) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 12),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );

  Widget _empty(BuildContext context, String title, String hint) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(hint, textAlign: TextAlign.center),
        ],
      ),
    ),
  );

  /// Rows under [title], with shared tmux sessions grouped. No title when the
  /// heading is already shown.
  List<Widget> _section(
    BuildContext context,
    String? title,
    List<SessionSummary> sessions,
  ) => [
    if (title != null && sessions.isNotEmpty) _heading(context, title),
    for (final entry in sessionJournal(sessions))
      if (entry.workspace case final workspace?)
        _workspace(context, title, workspace, entry.sessions)
      else
        _sessionRow(context, entry.sessions.single),
  ];

  Widget _workspace(
    BuildContext context,
    String? section,
    String workspace,
    List<SessionSummary> sessions,
  ) {
    final theme = Theme.of(context);
    final host = store.hostNameFor(sessions.first.id);
    final count = sessions.length;
    return ExpansionTile(
      key: PageStorageKey((
        section,
        splitSessionId(sessions.first.id)?.hostId,
        workspace,
      )),
      initiallyExpanded: true,
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 18),
      childrenPadding: const EdgeInsets.only(left: 14),
      title: Text(workspace, style: theme.textTheme.titleSmall),
      subtitle: Text(
        '${host == null ? '' : '$host · '}'
        '${count == 1 ? '1 session' : '$count sessions'}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      children: [for (final session in sessions) _sessionRow(context, session)],
    );
  }

  Future<void> _startPi(BuildContext context, String? device) async {
    final id = await showStartSheet(context, store, hostId: device);
    if (id != null && context.mounted) _openChat(context, id);
  }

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
    // With one host its name says nothing.
    hostName: store.hosts.length > 1 ? store.hostNameFor(session.id) : null,
    hostColor: store.hostColorFor(session.id),
    online: store.connectionFor(session.id).state == BrokerState.connected,
    ageClock: _ageClock,
    onTap: () => _openChat(context, session.id),
  );
}
