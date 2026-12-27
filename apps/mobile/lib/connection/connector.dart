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
  outdated,
  needsPairing,
}

typedef BrokerStatus = ({BrokerState state, String? host});

enum _HostResult { connected, unreachable, handshakeFailed, outdated }

class _OutdatedBroker implements Exception {
  const _OutdatedBroker();
}

const _version = String.fromEnvironment('CELLPI_VERSION', defaultValue: 'dev');

class BrokerConnector {
  BrokerConnector({
    required List<String> hosts,
    required this.port,
    required Uint8List deviceKey,
    required Uint8List pairingCode,
    required String name,
    required this.onStatus,
    required this.onMessage,
    this.discover,
  }) : hosts = List.unmodifiable(hosts),
       _deviceKey = Uint8List.fromList(deviceKey),
       _pairingCode = Uint8List.fromList(pairingCode),
       _enrolment = EnrolMessage(base64Encode(deviceKey), name);

  final List<String> hosts;
  final int port;
  final Uint8List _deviceKey;
  final Uint8List _pairingCode;
  final EnrolMessage _enrolment;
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
      final (live, failure) = await _race();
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
      onStatus((state: failure, host: null));
      if (_stopped) return;
      final delay = _retryWait = Completer<void>();
      _retryTimer = Timer(Duration(seconds: delays[_step]), delay.complete);
      if (_step < delays.length - 1) _step++;
      await delay.future;
      _retryWait = null;
      _retryTimer = null;
    }
  }

  /// The winner, or the state that says why there is none.
  Future<(_Host?, BrokerState)> _race() async {
    final attempts = _attempts = <_Host>[];
    final result = _raceResult = Completer<_Host?>();
    final tried = <String>{};
    var pending = 0;
    var discovering = false;
    var handshakeFailed = false;
    var outdated = false;
    void settle() {
      if (!result.isCompleted && pending == 0 && !discovering) {
        result.complete(null);
      }
    }

    void tryHost(String host) {
      if (result.isCompleted || !tried.add(host)) return;
      pending++;
      unawaited(
        _authenticate(host, attempts, result).then((ended) {
          final (attempt, outcome) = ended;
          pending--;
          if (result.isCompleted) return;
          if (outcome == _HostResult.connected) {
            result.complete(attempt);
          } else {
            handshakeFailed |= outcome == _HostResult.handshakeFailed;
            outdated |= outcome == _HostResult.outdated;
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
    return (
      winner,
      // A winner makes what the other endpoints said irrelevant.
      winner != null
          ? BrokerState.retrying
          : outdated
          ? BrokerState.outdated
          : handshakeFailed
          ? BrokerState.retryingHandshake
          : BrokerState.retrying,
    );
  }

  /// The device key first; the pairing code if the broker does not know it yet.
  Future<(_Host, _HostResult)> _authenticate(
    String host,
    List<_Host> attempts,
    Completer<_Host?> result,
  ) async {
    var attempt = _Host(host, port, _deviceKey);
    attempts.add(attempt);
    var outcome = await attempt.authenticate();
    if (outcome == _HostResult.handshakeFailed && !result.isCompleted) {
      attempt = _Host(host, port, _pairingCode, enrolment: _enrolment);
      attempts.add(attempt);
      outcome = await attempt.authenticate();
    }
    return (attempt, outcome);
  }

  void retryNow() {
    _step = 0;
    _endWait();
  }

  void _endWait() {
    _retryTimer?.cancel();
    if (_retryWait case final wait? when !wait.isCompleted) wait.complete();
  }

  bool get open => _live?._socket?.readyState == WebSocket.open;

  void send(AppMessage message) {
    if (message is! HelloMessage && message is! EnrolMessage) {
      _live?.send(message);
    }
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
  _Host(this.host, this.port, this.key, {this.enrolment});
  final String host;
  final int port;
  final Uint8List key;
  final EnrolMessage? enrolment;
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
          : error is _OutdatedBroker
          ? _HostResult.outdated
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
    final json = jsonObject(jsonDecode(raw));
    if (json['t'] == 'challenge' && json['v'] == 1) {
      throw const _OutdatedBroker();
    }
    final challenge = BrokerMessage.fromJson(json);
    if (challenge is! ChallengeMessage) {
      throw const FormatException('Invalid broker challenge');
    }
    final helloKey = wire.deriveHelloKey(
      key,
      challenge.challenge,
      challenge.brokerKey,
    );
    final ephemeral = wire.Ephemeral();
    final hello = HelloMessage(
      challenge.challenge,
      ephemeral.publicKey,
      'cellpi-android/$_version',
      visibleChat: true,
    );
    final frame = wire.seal(helloKey, _outgoing, hello.toJson());
    socket.add(frame);
    _keys = wire.deriveTrafficKeys(
      helloKey,
      frame,
      ephemeral.shared(challenge.brokerKey),
    );
    if (enrolment case final enrolment?) {
      send(enrolment);
      final reply = await _read(frames);
      if (reply == null || BrokerMessage.fromJson(reply) is! EnrolledMessage) {
        throw const FormatException('Not enrolled');
      }
    }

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
