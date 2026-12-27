import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';

import 'connection/host_session.dart';
import 'connection/local_flags.dart';
import 'connection/pairing_store.dart';
import 'connection/saved_hosts.dart';
import 'connection/service.dart';
import 'connection/task.dart';
import 'notifications/alerts.dart';
import 'notifications/scoped_alerts.dart';
import 'screens/chat_screen.dart';
import 'screens/pair_screen.dart';
import 'screens/sessions_screen.dart';
import 'state/store.dart';
import 'ui/appearance.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initializeConnectionService();
  runApp(const MainApp());
}

class _UnreadableHosts implements Exception {
  const _UnreadableHosts();
}

class MainApp extends StatefulWidget {
  const MainApp({super.key, this.startAlerts = initializeAlerts});

  final Future<NotificationResponse?> Function({
    required void Function(NotificationResponse) onResponse,
  }) startAlerts;

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  late final _store = CellPiStore();
  late Future<bool> _startup = _bootstrap();
  final _navigator = GlobalKey<NavigatorState>();
  final _alerts = ValueNotifier<AlertTarget?>(null);
  final _appearance = Appearance();
  final _light = buildTheme(Brightness.light);
  final _dark = buildTheme(Brightness.dark);
  late final AppLifecycleListener _lifecycle;
  /// Tapped while startup was failing; opened once a retry succeeds.
  ScopedAlertTarget? _pendingAlert;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => FlutterForegroundTask.sendDataToTask(retryHosts),
    );
    unawaited(_listenForAlerts());
  }

  Future<void> _listenForAlerts() async {
    final response = await widget.startAlerts(onResponse: _handleAlert);
    if (mounted && response != null) _handleAlert(response);
  }

  void _handleAlert(NotificationResponse response) {
    if (response.notificationResponseType ==
        NotificationResponseType.selectedNotificationAction) {
      handleQuickAnswer(response);
    } else if (ScopedAlertTarget.decode(response.payload) case final target?) {
      unawaited(_openAlertChat(target));
    }
  }

  Future<void> _openAlertChat(ScopedAlertTarget scoped) async {
    try {
      await _startup;
    } catch (_) {
      _pendingAlert = scoped;
      return;
    }
    try {
      if (!(await savedHosts.load()).any(
        (host) =>
            host.id == scoped.hostId &&
            host.pairingRevision == scoped.pairingRevision,
      )) {
        return;
      }
    } catch (_) {
      return;
    }
    // Launched disconnected there is no chat to show; Sessions offers Connect.
    if (!_store.hosts.containsKey(scoped.hostId) && await isDisconnected()) {
      return;
    }
    if (!mounted || !_store.isPaired) return;
    final target = AlertTarget(
      localSessionId(scoped.hostId, scoped.sessionId),
      scoped.questionId,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _navigator.currentState;
      if (!mounted || !_store.isPaired || navigator == null) return;
      if (_store.hosts[scoped.hostId] case final host?
          when host.revision != scoped.pairingRevision) {
        return;
      }
      if (_visibleChat(navigator) == target.sessionId) {
        _alerts.value = target;
      } else {
        unawaited(
          navigator.pushNamed<void>(ChatScreen.route, arguments: target),
        );
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  String? _visibleChat(NavigatorState navigator) {
    RouteSettings? top;
    // A predicate that is true at once reads the top route without popping it.
    navigator.popUntil((route) {
      top = route.settings;
      return true;
    });
    return switch (top) {
      RouteSettings(
        name: ChatScreen.route,
        arguments: AlertTarget(:final sessionId),
      ) =>
        sessionId,
      RouteSettings(
        name: ChatScreen.route,
        arguments: final String sessionId,
      ) =>
        sessionId,
      _ => null,
    };
  }

  Widget _pairScreen() => PairScreen(onPaired: _store.markPaired);

  Widget _sessionsScreen() => SessionsScreen(store: _store, appearance: _appearance);

  Future<bool> _bootstrap() async {
    await _appearance.load();
    final SavedHosts saved;
    try {
      saved = await savedHosts.read();
    } catch (_) {
      throw const _UnreadableHosts();
    }
    if (saved.hosts.isEmpty) {
      if (saved.damaged.isNotEmpty) throw const _UnreadableHosts();
      _pendingAlert = null;
      return false;
    }
    if (await isDisconnected()) {
      await stopService();
      if (mounted) _store.showDisconnected();
    } else if (await startService() is! ServiceRequestSuccess) {
      throw StateError('Could not start the connection service');
    }
    if (mounted) _store.markPaired();
    if (_pendingAlert case final target?) {
      _pendingAlert = null;
      unawaited(_openAlertChat(target));
    }
    return true;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _appearance.dispose();
    _store.dispose();
    _alerts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _appearance,
      builder: (context, _) => MaterialApp(
        title: 'CellPi',
        navigatorKey: _navigator,
        theme: _light,
        darkTheme: _dark,
        themeMode: _appearance.value,
        home: FutureBuilder<bool>(
          future: _startup,
          builder: (context, snapshot) {
            // A retry keeps the old error until the new attempt finishes.
            if (snapshot.connectionState != ConnectionState.done) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        snapshot.error is _UnreadableHosts
                            ? 'Could not read saved hosts. Nothing was changed.'
                            : 'Could not start CellPi.',
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          // The builder shows the error; don't report it twice.
                          _startup = _bootstrap()..ignore();
                        }),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return snapshot.data == true ? _sessionsScreen() : _pairScreen();
          },
        ),
        routes: {
          PairScreen.route: (_) => _pairScreen(),
          SessionsScreen.route: (_) => _sessionsScreen(),
          ChatScreen.route: (context) =>
              switch (ModalRoute.of(context)?.settings.arguments) {
                AlertTarget(:final sessionId, :final questionId) => ChatScreen(
                  sessionId: sessionId,
                  questionId: questionId,
                  store: _store,
                  alerts: _alerts,
                ),
                final String sessionId => ChatScreen(
                  sessionId: sessionId,
                  store: _store,
                  alerts: _alerts,
                ),
                _ => _sessionsScreen(),
              },
        },
      ),
    );
  }
}
