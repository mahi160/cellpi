import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../notifications/alerts.dart';
import '../notifications/scoped_alerts.dart';
import '../protocol/json.dart';
import '../protocol/messages.dart';
import 'connector.dart';
import 'discovery.dart';
import 'local_flags.dart';
import 'pairing_store.dart';
import 'saved_hosts.dart';

const disconnectButton = 'cellpi.disconnect';
const requestSnapshot = 'cellpi.snapshot';
const attachUi = 'cellpi.attach';
const reloadHosts = 'cellpi.reloadHosts';
const retryHosts = 'cellpi.retry';

/// Null for a host that must be paired again.
typedef HostConnector = BrokerConnector? Function(
  SavedHost host,
  void Function(BrokerStatus) status,
  void Function(JsonMap) message,
);

BrokerConnector? _connect(
  SavedHost host,
  void Function(BrokerStatus) status,
  void Function(JsonMap) message,
) => switch (host.pairing) {
  (:final payload, :final deviceKey, :final model) => BrokerConnector(
    hosts: payload.hosts,
    port: payload.port,
    deviceKey: decodeBase64(deviceKey),
    pairingCode: decodeBase64(payload.key),
    name: model,
    onStatus: status,
    onMessage: message,
    discover: discoverBrokers,
  ),
  null => null,
};

class _Peer {
  _Peer(this.host);

  SavedHost host;
  late final BrokerConnector? connector;
  BrokerStatus status = (state: BrokerState.connecting, host: null);
  JsonMap? sessions;
  bool synced = false;
  /// The host has listed sessions for this pairing at least once.
  bool confirmed = false;
  final questions = <(String, String), JsonMap>{};

  String get id => host.id;
  String get revision => host.pairingRevision;
  bool get connected => status.state == BrokerState.connected;

  ScopedAlertTarget target(String sessionId, [String? questionId]) =>
      ScopedAlertTarget(id, revision, sessionId, questionId);
}

@pragma('vm:entry-point')
void startCellPiTask() {
  FlutterForegroundTask.setTaskHandler(CellPiTask());
}

class CellPiTask extends TaskHandler {
  CellPiTask({HostConnector connect = _connect, SavedHostStore? hostStore})
    : _connectHost = connect,
      _hostStore = hostStore ?? savedHosts;

  final HostConnector _connectHost;
  final SavedHostStore _hostStore;
  final _peers = <String, _Peer>{};
  ReceivePort? _port;
  bool _destroyed = false;
  int _reload = 0;
  bool _storageFailed = false;
  ({_Peer peer, String sessionId})? _visible;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Boot, update or an OS restart must not undo Disconnect.
    if (starter == TaskStarter.system && await isDisconnected()) {
      unawaited(FlutterForegroundTask.stopService());
      return;
    }
    final port = _port = ReceivePort();
    IsolateNameServer.removePortNameMapping(taskPortName);
    IsolateNameServer.registerPortWithName(port.sendPort, taskPortName);
    port.listen((data) {
      if (data is Object) onReceiveData(data);
    });
    await initializeAlerts();
    if (canShowAlerts) await scopedAlerts.initialize();
    await _refreshHosts();
  }

  Future<void> _refreshHosts() async {
    final request = ++_reload;
    try {
      final (:hosts, :damaged) = await _hostStore.read();
      final confirmed = {
        for (final host in hosts)
          if (await isPairingConfirmed(host.pairingRevision))
            host.pairingRevision,
      };
      if (_destroyed || request != _reload) return;
      if (_storageFailed || damaged.isNotEmpty) {
        _storageFailed = damaged.isNotEmpty;
        _sendStorage();
      }
      final current = {for (final host in hosts) host.id: host};
      final unreadable = {for (final entry in damaged) entry.id};
      for (final peer in _peers.values.toList()) {
        // Unreadable is not removed.
        if (!current.containsKey(peer.id) && unreadable.contains(peer.id)) {
          continue;
        }
        if (current[peer.id]?.pairingRevision != peer.revision) {
          _peers.remove(peer.id);
          if (_visible?.peer == peer) _visible = null;
          peer.connector?.stop();
          FlutterForegroundTask.sendDataToMain({
            'type': 'hostRemoved',
            'hostId': peer.id,
            'revision': peer.revision,
          });
        }
      }
      final cleanup = canShowAlerts
          ? scopedAlerts.retainHosts({
              for (final host in hosts) (host.id, host.pairingRevision),
              for (final (:id, :revision) in damaged)
                if (id != null && revision != null) (id, revision),
            })
          : null;
      for (final host in hosts) {
        if (_peers[host.id] case final peer?) {
          peer.host = host;
          _sendStatus(peer);
          continue;
        }
        final peer = _peers[host.id] = _Peer(host)
          ..confirmed = confirmed.contains(host.pairingRevision);
        final connector = peer.connector = _connectHost(
          host,
          (status) {
            if (_peers[host.id] == peer && !_destroyed) {
              peer.status = status;
              if (!peer.connected) {
                peer.sessions = null;
                peer.synced = false;
                peer.questions.clear();
                if (_visible?.peer == peer) _visible = null;
              }
              _sendStatus(peer);
              _serviceStatus();
            }
          },
          (message) {
            if (_peers[host.id] == peer && !_destroyed) _forward(peer, message);
          },
        );
        if (connector == null) {
          peer.status = (state: BrokerState.needsPairing, host: null);
        }
        _sendStatus(peer);
        if (connector != null) unawaited(connector.run());
      }
      if (_peers.isEmpty && damaged.isNotEmpty) {
        // Kept running so that Retry has something to ask.
        _showUnreadable();
        return;
      }
      if (_peers.isEmpty) {
        _emitEmpty(BrokerState.notPaired);
        // Stopping would cut the cleanup off; a stuck plugin must not block it.
        await cleanup?.timeout(const Duration(seconds: 5), onTimeout: () {});
        if (_destroyed || request != _reload) return;
        // A deliberate stop, so the next boot leaves it stopped.
        unawaited(FlutterForegroundTask.stopService());
        return;
      }
      _serviceStatus();
    } on PlatformException {
      _loadFailed(request);
    } on MissingPluginException {
      _loadFailed(request);
    } on FormatException {
      _loadFailed(request);
    }
  }

  /// Peers already connected keep running: unreadable is not removed.
  void _loadFailed(int request) {
    if (_destroyed || request != _reload) return;
    _storageFailed = true;
    _sendStorage();
    if (_peers.isEmpty) _showUnreadable();
  }

  void _showUnreadable() => unawaited(
    FlutterForegroundTask.updateService(
      notificationText: 'Could not read saved hosts',
    ),
  );

  void _sendStorage() => FlutterForegroundTask.sendDataToMain({
    'type': 'storage',
    'failed': _storageFailed,
  });

  void _serviceStatus() {
    final online = _peers.values.where((peer) => peer.connected).length;
    final text = switch ((online, _peers.length)) {
      (_, 0) => 'Not connected',
      _
          when _peers.values.every(
            (peer) => peer.status.state == BrokerState.needsPairing,
          ) =>
        'Open CellPi to pair again',
      (0, _) => 'Searching for hosts…',
      (1, 1) => 'Connected · ${_peers.values.single.host.name}',
      _ => '$online of ${_peers.length} hosts connected',
    };
    unawaited(FlutterForegroundTask.updateService(notificationText: text));
  }

  void _emitEmpty(BrokerState state) => FlutterForegroundTask.sendDataToMain({
    'type': 'connection',
    'state': state.name,
    'host': null,
  });

  void _sendStatus(_Peer peer, {BrokerStatus? status}) {
    final value = status ?? peer.status;
    FlutterForegroundTask.sendDataToMain({
      'type': 'host',
      'hostId': peer.id,
      'revision': peer.revision,
      'name': peer.host.name,
      'color': peer.host.color,
      'state': value.state.name,
      'host': value.host,
      'paired': peer.confirmed || value.state == BrokerState.connected,
    });
  }

  void _forward(_Peer peer, JsonMap message) {
    switch (message['t']) {
      case 'sessions':
        final previous = peer.sessions?['sessions'];
        peer.sessions = message;
        if (!peer.confirmed) {
          peer.confirmed = true;
          unawaited(confirmPairing(peer.revision));
        }
        if (message['sessions'] case final List<Object?> sessions) {
          final live = {
            for (final session in sessions)
              if (session case {'id': final String id}) id,
          };
          // The first snapshot and removals only, not every preview.
          if (canShowAlerts &&
              (previous is! List<Object?> ||
                  previous.any(
                    (session) =>
                        session is Map && !live.contains(session['id']),
                  ))) {
            unawaited(
              scopedAlerts.retainSessions(peer.id, peer.revision, {
                ...live.whereType<String>(),
              }),
            );
          }
          peer.questions.removeWhere((key, _) {
            if (live.contains(key.$1)) return false;
            if (canShowAlerts) {
              unawaited(
                scopedAlerts.cancelQuestion(peer.target(key.$1, key.$2)),
              );
            }
            return true;
          });
        }
      case 'question':
        if (message case {
          'sessionId': final String session,
          'question': {'id': final String id},
        }) {
          peer.questions[(session, id)] = message;
        }
      case 'synced':
        peer.synced = true;
        if (canShowAlerts) {
          unawaited(
            scopedAlerts.reconcileQuestions(
              peer.id,
              peer.revision,
              peer.questions.keys.toSet(),
            ),
          );
        }
      case 'notify':
        if (BrokerMessage.fromJson(message) case final NotifyMessage alert
            when canShowAlerts) {
          unawaited(
            scopedAlerts.show(
              alert,
              peer.target(alert.sessionId, alert.question?.id),
              hostName: peer.host.name,
            ),
          );
        }
      case 'question_closed':
        if (message case {
          'sessionId': final String session,
          'questionId': final String id,
        }) {
          peer.questions.remove((session, id));
          if (canShowAlerts) {
            unawaited(scopedAlerts.cancelQuestion(peer.target(session, id)));
          }
        }
      case 'history' || 'history_error' || 'item':
        if (_visible?.peer != peer ||
            message['sessionId'] != _visible?.sessionId) {
          return;
        }
    }
    _sendMessage(peer, message);
  }

  void _sendMessage(_Peer peer, JsonMap message) {
    FlutterForegroundTask.sendDataToMain({
      'type': 'broker',
      'hostId': peer.id,
      'revision': peer.revision,
      'message': message,
    });
  }

  @override
  void onReceiveData(Object data) {
    if (data == reloadHosts) {
      unawaited(_refreshHosts());
      return;
    }
    if (data == retryHosts || data == attachUi) {
      for (final peer in _peers.values) {
        peer.connector?.retryNow();
      }
      if (_storageFailed) unawaited(_refreshHosts());
      if (data == retryHosts) return;
    }
    if (data == requestSnapshot || data == attachUi) {
      if (data == attachUi) _closeVisible();
      if (_storageFailed) {
        _sendStorage();
      } else if (_peers.isEmpty) {
        _emitEmpty(BrokerState.notPaired);
      }
      for (final peer in _peers.values) {
        _sendStatus(peer);
        if (peer.sessions case final sessions?) _sendMessage(peer, sessions);
        for (final question in peer.questions.values) {
          _sendMessage(peer, question);
        }
        if (peer.synced) _sendMessage(peer, {'t': 'synced'});
      }
      return;
    }
    if (data is! JsonMap) return;
    try {
      if (data['type'] == 'quickAnswer') {
        unawaited(_quickAnswer(data));
        return;
      }
      final peer = _peers[data.read<String>('hostId')];
      if (peer == null || peer.revision != data['revision']) {
        _dispatched(data, false);
        return;
      }
      if (data['type'] == 'markRead') {
        if (canShowAlerts) {
          unawaited(
            scopedAlerts.cancel(peer.target(data.read<String>('sessionId'))),
          );
        }
        return;
      }
      if (!peer.connected) {
        _dispatched(data, false);
        return;
      }
      switch (AppMessage.fromJson(data.read<JsonMap>('message'))) {
        case final OpenMessage message:
          if (_visible?.peer != peer) _closeVisible();
          _visible = (peer: peer, sessionId: message.sessionId);
          peer.connector?.send(message);
        case CloseMessage():
          if (_visible?.peer == peer) _closeVisible();
        case final AppMessage message
            && (PromptMessage() ||
                AbortMessage() ||
                NewSessionMessage() ||
                EndSessionMessage() ||
                ConfigureMessage() ||
                FoldersMessage() ||
                StartMessage()):
          peer.connector?.send(message);
        case final AnswerMessage message:
          peer.connector?.send(message);
          _dispatched(data, peer.connector?.open == true);
        default:
          break;
      }
    } on FormatException {
      return;
    }
  }

  /// Tells the UI whether the socket took an answer; not that Pi did.
  void _dispatched(JsonMap data, bool sent) {
    if (data['message'] case {
      't': 'answer',
      'sessionId': final String session,
      'questionId': final String question,
    }) {
      FlutterForegroundTask.sendDataToMain({
        'type': 'dispatched',
        'hostId': data['hostId'],
        'revision': data['revision'],
        'sessionId': session,
        'questionId': question,
        'sent': sent,
      });
    }
  }

  Future<void> _quickAnswer(JsonMap data) async {
    try {
      final target = ScopedAlertTarget.decode(data.read<String>('target'));
      if (target == null || target.questionId == null) return;
      final current = await _hostStore.load();
      if (!current.any(
        (host) =>
            host.id == target.hostId &&
            host.pairingRevision == target.pairingRevision,
      )) {
        return;
      }
      final peer = _peers[target.hostId];
      if (peer == null ||
          !peer.connected ||
          peer.revision != target.pairingRevision ||
          !peer.questions.containsKey((target.sessionId, target.questionId!))) {
        return;
      }
      if (AppMessage.fromJson(data.read<JsonMap>('message'))
          case final AnswerMessage answer
          when answer.sessionId == target.sessionId &&
              answer.questionId == target.questionId) {
        peer.connector?.send(answer);
      }
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    } on FormatException {
      return;
    }
  }

  void _closeVisible() {
    final peer = _visible?.peer;
    _visible = null;
    if (peer?.sessions?['visibleChat'] == true) {
      peer?.connector?.send(const CloseMessage());
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == disconnectButton) unawaited(_disconnect());
  }

  Future<void> _disconnect() async {
    await setDisconnected(true);
    await FlutterForegroundTask.stopService();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _destroyed = true;
    // Retrying needs a running service.
    if (_storageFailed) {
      _storageFailed = false;
      _sendStorage();
    }
    for (final peer in _peers.values) {
      peer.connector?.stop();
      _sendStatus(
        peer,
        // Stopping the service does not change that a host needs pairing.
        status: peer.connector == null
            ? null
            : (state: BrokerState.disconnected, host: null),
      );
    }
    _peers.clear();
    final port = _port;
    if (port != null) {
      if (IsolateNameServer.lookupPortByName(taskPortName) == port.sendPort) {
        IsolateNameServer.removePortNameMapping(taskPortName);
      }
      port.close();
    }
    _emitEmpty(BrokerState.disconnected);
  }
}
