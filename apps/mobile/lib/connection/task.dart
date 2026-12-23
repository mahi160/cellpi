import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../notifications/alerts.dart';
import '../protocol/json.dart';
import '../protocol/messages.dart';
import 'connector.dart';
import 'discovery.dart';
import 'pairing_store.dart';

const disconnectButton = 'fluorine.disconnect';
const requestSnapshot = 'fluorine.snapshot';

@pragma('vm:entry-point')
void startFluorineTask() {
  FlutterForegroundTask.setTaskHandler(FluorineTask());
}

class FluorineTask extends TaskHandler {
  BrokerConnector? _connector;
  ReceivePort? _port;
  bool _destroyed = false;
  BrokerStatus _status = (state: BrokerState.connecting, host: null);
  JsonMap? _theme;
  JsonMap? _sessions;
  final _questions = <String, JsonMap>{};

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final port = _port = ReceivePort();
    IsolateNameServer.removePortNameMapping(taskPortName);
    IsolateNameServer.registerPortWithName(port.sendPort, taskPortName);
    port.listen((data) {
      if (data is Object) onReceiveData(data);
    });

    try {
      await initializeAlerts();
      final payload = await loadPairing();
      if (_destroyed) return;
      if (payload == null) {
        publishStatus((state: BrokerState.notPaired, host: null));
        return;
      }
      final connector = _connector = BrokerConnector(
        hosts: payload.hosts,
        port: payload.port,
        pairingKey: decodeBase64(payload.key),
        onStatus: publishStatus,
        onMessage: forward,
        discover: discoverBrokers,
      );
      unawaited(connector.run());
    } catch (error) {
      if (error is! PlatformException && error is! MissingPluginException) {
        rethrow;
      }
      if (!_destroyed) {
        publishStatus((state: BrokerState.notPaired, host: null));
      }
    }
  }

  @visibleForTesting
  void publishStatus(BrokerStatus status) {
    _status = status;
    if (status.state != BrokerState.connected) {
      _theme = null;
      _sessions = null;
      _questions.clear();
    }
    _sendStatus();
    final notification = switch (status.state) {
      BrokerState.connected => 'Connected · ${status.host}',
      BrokerState.connecting => 'Searching for the Mac…',
      BrokerState.retrying || BrokerState.retryingHandshake =>
        'Retrying connection…',
      BrokerState.notPaired => 'Not connected',
      BrokerState.disconnected => 'Connection stopped',
    };
    unawaited(
      FlutterForegroundTask.updateService(notificationText: notification),
    );
  }

  void _sendStatus() {
    FlutterForegroundTask.sendDataToMain({
      'type': 'connection',
      'state': _status.state.name,
      'host': _status.host,
    });
  }

  @visibleForTesting
  void forward(JsonMap message) {
    switch (message['t']) {
      case 'theme':
        _theme = message;
      case 'sessions':
        _sessions = message;
        if (message['sessions'] case final List<Object?> sessions) {
          final live = {
            for (final session in sessions)
              if (session case {'id': final String id}) id,
          };
          _questions.removeWhere((id, question) {
            if (live.contains(question['sessionId'])) return false;
            unawaited(cancelAlert(id, question: true));
            return true;
          });
        }
      case 'question':
        if (message['question'] case {'id': final String id}) {
          _questions[id] = message;
        }
      case 'synced':
        unawaited(cancelStaleAlerts(_questions.keys.toSet()));
      case 'notify':
        if (BrokerMessage.fromJson(message) case final NotifyMessage alert) {
          unawaited(showAlert(alert));
        }
      case 'question_closed':
        if (message['questionId'] case final String id) {
          _questions.remove(id);
          unawaited(cancelAlert(id, question: true));
        }
    }
    _sendMessage(message);
  }

  void _sendMessage(JsonMap message) {
    FlutterForegroundTask.sendDataToMain({
      'type': 'broker',
      'message': message,
    });
  }

  @override
  void onReceiveData(Object data) {
    if (data == requestSnapshot) {
      _sendStatus();
      if (_theme case final theme?) _sendMessage(theme);
      if (_sessions case final sessions?) _sendMessage(sessions);
      _questions.values.forEach(_sendMessage);
      return;
    }
    if (data is! JsonMap) return;
    final message = AppMessage.fromJson(data);
    if (message != null) _connector?.send(message);
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == disconnectButton) unawaited(FlutterForegroundTask.stopService());
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _destroyed = true;
    _connector?.stop();
    final port = _port;
    if (port != null) {
      if (IsolateNameServer.lookupPortByName(taskPortName) == port.sendPort) {
        IsolateNameServer.removePortNameMapping(taskPortName);
      }
      port.close();
    }
    _status = (state: BrokerState.disconnected, host: null);
    _sendStatus();
  }
}
