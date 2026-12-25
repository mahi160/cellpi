import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/crypto.dart' as wire;
import '../protocol/json.dart';
import '../protocol/messages.dart';

enum BrokerState {
  notPaired,
  connecting,
  retrying,
  retryingHandshake,
  connected,
  disconnected,
}

typedef BrokerStatus = ({BrokerState state, String? host});

enum _HostResult { connected, unreachable, handshakeFailed }

const _version = String.fromEnvironment('CELLPI_VERSION', defaultValue: 'dev');

class BrokerConnector {
  BrokerConnector({
    required List<String> hosts,
    required this.port,
    required Uint8List pairingKey,
    required this.onStatus,
    required this.onMessage,
    this.discover,
  }) : hosts = List.unmodifiable(hosts),
       _pairingKey = Uint8List.fromList(pairingKey);

  final List<String> hosts;
  final int port;
  final Uint8List _pairingKey;
  final void Function(BrokerStatus) onStatus;
  final void Function(JsonMap) onMessage;
  final Stream<String> Function()? discover;
  bool _stopped = false;
  List<_Host> _attempts = [];
  Completer<_Host?>? _raceResult;
  Timer? _retryTimer;
  Completer<void>? _retryWait;
  int _step = 0;
  _Host? _live;

  Future<void> run() async {
    const delays = [1, 2, 5, 10, 30, 60, 120, 300];
    if (!_stopped) onStatus((state: BrokerState.connecting, host: null));
    while (!_stopped) {
      final (live, handshakeFailed) = await _race();
      if (_stopped) {
        live?.close();
        return;
      }
      if (live != null) {
        _live = live;
        _step = 0;
        onStatus((state: BrokerState.connected, host: live.host));
        onMessage(live.initialSessions);
        while (!_stopped) {
          final message = await live.next();
          if (message == null || _stopped) break;
          onMessage(message);
        }
        _live = null;
        live.close();
      }
      if (_stopped) return;
      onStatus((
        state: handshakeFailed
            ? BrokerState.retryingHandshake
            : BrokerState.retrying,
        host: null,
      ));
      if (_stopped) return;
      final delay = _retryWait = Completer<void>();
      _retryTimer = Timer(Duration(seconds: delays[_step]), delay.complete);
      if (_step < delays.length - 1) _step++;
      await delay.future;
      _retryWait = null;
      _retryTimer = null;
    }
  }

  Future<(_Host?, bool)> _race() async {
    final attempts = _attempts = <_Host>[];
    final result = _raceResult = Completer<_Host?>();
    final tried = <String>{};
    var pending = 0;
    var discovering = false;
    var handshakeFailed = false;
    void settle() {
      if (!result.isCompleted && pending == 0 && !discovering) {
        result.complete(null);
      }
    }

    void tryHost(String host) {
      if (result.isCompleted || !tried.add(host)) return;
      final attempt = _Host(host, port, _pairingKey);
      attempts.add(attempt);
      pending++;
      unawaited(
        attempt.authenticate().then((outcome) {
          pending--;
          if (result.isCompleted) return;
          if (outcome == _HostResult.connected) {
            result.complete(attempt);
          } else {
            handshakeFailed |= outcome == _HostResult.handshakeFailed;
            settle();
          }
        }),
      );
    }

    hosts.forEach(tryHost);
    StreamSubscription<String>? discovery;
    if (discover case final discover?) {
      discovering = true;
      discovery = discover().listen(
        tryHost,
        onError: (Object _) {},
        onDone: () {
          discovering = false;
          settle();
        },
      );
    }
    settle();
    final winner = await result.future;
    _raceResult = null;
    unawaited(discovery?.cancel());
    for (final attempt in attempts) {
      if (attempt != winner) attempt.close();
    }
    _attempts = [];
    return (winner, winner == null && handshakeFailed);
  }

  void retryNow() {
    _step = 0;
    _endWait();
  }

  void _endWait() {
    _retryTimer?.cancel();
    if (_retryWait case final wait? when !wait.isCompleted) wait.complete();
  }

  void send(AppMessage message) {
    if (message is! HelloMessage) _live?.send(message);
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    if (_raceResult case final race? when !race.isCompleted) {
      race.complete(null);
    }
    _endWait();
    for (final attempt in _attempts) {
      attempt.close();
    }
    _live?.close();
  }
}

class _Host {
  _Host(this.host, this.port, this.pairingKey);
  final String host;
  final int port;
  final Uint8List pairingKey;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  WebSocket? _socket;
  StreamIterator<Object?>? _frames;
  bool _closed = false;
  late final ({Uint8List appToBroker, Uint8List brokerToApp}) _keys;
  late final JsonMap initialSessions;
  int _outgoing = 1;
  int _incoming = 0;

  Future<_HostResult> authenticate() async {
    try {
      final url = Uri(scheme: 'ws', host: host, port: port, path: '/');
      final socket =
          await WebSocket.connect(url.toString(), customClient: _client)
              .then((socket) {
                if (_closed) {
                  unawaited(socket.close());
                } else {
                  _socket = socket;
                }
                return socket;
              })
              .timeout(const Duration(seconds: 3));
      if (_closed) return _HostResult.unreachable;
      final frames = StreamIterator<Object?>(socket);
      _frames = frames;
      await _handshake(socket, frames).timeout(const Duration(seconds: 10));
      if (_closed) return _HostResult.unreachable;
      socket.pingInterval = const Duration(seconds: 25);
      return _HostResult.connected;
    } catch (error) {
      // A silent endpoint is offline, not a broker that refused the pairing.
      final outcome = _socket == null || error is TimeoutException
          ? _HostResult.unreachable
          : _HostResult.handshakeFailed;
      close(4001);
      return outcome;
    }
  }

  Future<void> _handshake(
    WebSocket socket,
    StreamIterator<Object?> frames,
  ) async {
    final raw = await frames.moveNext() ? frames.current : null;
    if (raw is! String) throw const FormatException('Missing broker challenge');
    final challenge = BrokerMessage.fromJson(jsonObject(jsonDecode(raw)));
    if (challenge is! ChallengeMessage) {
      throw const FormatException('Invalid broker challenge');
    }
    final key = wire.deriveHelloKey(pairingKey, challenge.challenge);
    final hello = HelloMessage(
      challenge.challenge,
      'cellpi-android/$_version',
      visibleChat: true,
    );
    final frame = wire.seal(key, _outgoing, hello.toJson());
    socket.add(frame);
    _keys = wire.deriveTrafficKeys(key, frame);

    final initial = await _read(frames);
    if (initial == null || BrokerMessage.fromJson(initial) is! SessionsMessage) {
      throw const FormatException('Missing authenticated session directory');
    }
    initialSessions = initial;
  }

  Future<JsonMap?> _read(StreamIterator<Object?> frames) async {
    while (!_closed && await frames.moveNext()) {
      final frame = frames.current;
      final envelope = frame is String
          ? wire.open(_keys.brokerToApp, frame)
          : null;
      if (envelope == null || envelope.seq != _incoming + 1) {
        throw const FormatException('Invalid broker frame');
      }
      _incoming = envelope.seq;
      final message = BrokerMessage.fromJson(envelope.msg);
      if (message != null && message is! ChallengeMessage) return envelope.msg;
    }
    return null;
  }

  Future<JsonMap?> next() async {
    final frames = _frames;
    if (frames == null) return null;
    try {
      return await _read(frames);
    } catch (_) {
      close(4001);
      return null;
    }
  }

  void send(AppMessage message) {
    final socket = _socket;
    if (_closed || socket == null || socket.readyState != WebSocket.open) {
      return;
    }
    socket.add(wire.seal(_keys.appToBroker, ++_outgoing, message.toJson()));
  }

  void close([int? code]) {
    if (_closed) return;
    _closed = true;
    unawaited(_socket?.close(code));
    unawaited(_frames?.cancel());
    _client.close(force: true);
  }
}
