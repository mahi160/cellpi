import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cellpi/connection/connector.dart';
import 'package:cellpi/protocol/crypto.dart' as wire;
import 'package:cellpi/protocol/json.dart';
import 'package:flutter_test/flutter_test.dart';

const challenge = 'AAECAwQFBgcICQoLDA0ODw==';
const sessions = {'t': 'sessions', 'sessions': <Object>[]};
final deviceKey = Uint8List(32)..[0] = 1;
final pairingCode = Uint8List(32)..[0] = 2;

BrokerConnector connector(
  int port, {
  List<String> hosts = const ['127.0.0.1'],
  void Function(BrokerStatus)? onStatus,
  void Function(JsonMap)? onMessage,
  Stream<String> Function()? discover,
}) => BrokerConnector(
  hosts: hosts,
  port: port,
  deviceKey: deviceKey,
  pairingCode: pairingCode,
  name: 'Pixel 8',
  onStatus: onStatus ?? (_) {},
  onMessage: onMessage ?? (_) {},
  discover: discover,
);

typedef Greeting = ({
  JsonMap hello,
  Uint8List key,
  Uint8List appToBroker,
  Uint8List brokerToApp,
});

/// The broker's half of the handshake; null, closing with 4001, for unknown keys.
Future<Greeting?> greet(
  WebSocket socket,
  StreamIterator<Object?> frames,
  List<Uint8List> keys,
) async {
  final ephemeral = wire.Ephemeral();
  socket.add(
    jsonEncode({
      't': 'challenge',
      'v': 2,
      'c': challenge,
      'e': ephemeral.publicKey,
    }),
  );
  if (!await frames.moveNext()) return null;
  final frame = frames.current;
  if (frame is! String) return null;
  for (final key in keys) {
    final helloKey = wire.deriveHelloKey(key, challenge, ephemeral.publicKey);
    final hello = wire.open(helloKey, frame);
    if (hello == null || hello.seq != 1) continue;
    final traffic = wire.deriveTrafficKeys(
      helloKey,
      frame,
      ephemeral.shared(hello.msg.read<String>('e')),
    );
    return (
      hello: hello.msg,
      key: key,
      appToBroker: traffic.appToBroker,
      brokerToApp: traffic.brokerToApp,
    );
  }
  await socket.close(4001);
  return null;
}

/// Serves every connection to [handle] on a real local socket.
Future<HttpServer> serve(
  Future<void> Function(HttpRequest, WebSocket, StreamIterator<Object?>) handle, {
  InternetAddress? address,
}) async {
  final server = await HttpServer.bind(
    address ?? InternetAddress.loopbackIPv4,
    0,
  );
  server.listen((request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    final frames = StreamIterator<Object?>(socket);
    try {
      await handle(request, socket, frames);
    } finally {
      await frames.cancel();
      await socket.close();
    }
  });
  addTearDown(() => server.close(force: true));
  return server;
}

/// Runs [client] until the test ends.
void run(BrokerConnector client) {
  final done = client.run();
  addTearDown(() async {
    client.stop();
    await done;
  });
}

/// A broker that knows [devices] and, until it is used, the pairing code.
class FakeBroker {
  final devices = <Uint8List>[];
  Uint8List? code = pairingCode;
  bool loseReply = false;
  final attempts = <String>[];
  JsonMap? enrolment;

  Future<HttpServer> start() => serve((_, socket, frames) async {
    final known = await greet(socket, frames, [...devices, ?code]);
    if (known == null) {
      attempts.add('refused');
      return;
    }
    var sent = 0;
    void send(JsonMap message) =>
        socket.add(wire.seal(known.brokerToApp, ++sent, message));
    if (known.key == code) {
      attempts.add('code');
      if (!await frames.moveNext()) return;
      final envelope = wire.open(known.appToBroker, frames.current! as String)!;
      expect(envelope.seq, 2);
      enrolment = envelope.msg;
      devices.add(base64Decode(envelope.msg.read<String>('key')));
      code = null;
      if (loseReply) return;
      send({'t': 'enrolled'});
    } else {
      attempts.add('device');
    }
    send(sessions);
    await frames.moveNext();
  });
}

Future<BrokerStatus> firstOutcome(
  int port, {
  List<String> hosts = const ['127.0.0.1'],
  Duration patience = const Duration(seconds: 4),
}) {
  final outcome = Completer<BrokerStatus>();
  run(
    connector(
      port,
      hosts: hosts,
      onStatus: (status) {
        if (status.state != BrokerState.connecting && !outcome.isCompleted) {
          outcome.complete(status);
        }
      },
      onMessage: (_) {},
    ),
  );
  return outcome.future.timeout(patience);
}

void main() {
  test('connects with the device key', () async {
    final broker = FakeBroker()..devices.add(deviceKey);
    final server = await broker.start();
    final received = Completer<JsonMap>();
    run(connector(server.port, onMessage: received.complete));
    expect(await received.future.timeout(const Duration(seconds: 4)), sessions);
    expect(broker.attempts, ['device']);
  });

  test('enrols with the pairing code when the device key is unknown', () async {
    final broker = FakeBroker();
    final server = await broker.start();
    final statuses = <BrokerStatus>[];
    final received = Completer<JsonMap>();
    run(
      connector(
        server.port,
        onStatus: statuses.add,
        onMessage: received.complete,
      ),
    );
    expect(await received.future.timeout(const Duration(seconds: 4)), sessions);
    expect(broker.attempts, ['refused', 'code']);
    expect(broker.enrolment, {
      't': 'enrol',
      'key': base64Encode(deviceKey),
      'name': 'Pixel 8',
    });
    expect(statuses.last, (state: BrokerState.connected, host: '127.0.0.1'));
  });

  test('reports a pairing problem when both are refused', () async {
    final broker = FakeBroker()..code = null;
    final server = await broker.start();
    expect(await firstOutcome(server.port), (
      state: BrokerState.retryingHandshake,
      host: null,
    ));
    expect(broker.attempts, ['refused', 'refused']);
  });

  test('a lost enrolment reply is recovered with the device key', () async {
    final broker = FakeBroker()..loseReply = true;
    final server = await broker.start();
    final statuses = <BrokerStatus>[];
    final received = Completer<JsonMap>();
    run(
      connector(
        server.port,
        onStatus: statuses.add,
        onMessage: received.complete,
      ),
    );
    expect(await received.future.timeout(const Duration(seconds: 6)), sessions);
    expect(broker.attempts, ['refused', 'code', 'device']);
    expect(statuses.map((status) => status.state), [
      BrokerState.connecting,
      BrokerState.retryingHandshake,
      BrokerState.connected,
    ]);
  });

  test('a version 1 challenge means the computer needs updating', () async {
    var connections = 0;
    final server = await serve((_, socket, frames) async {
      connections++;
      socket.add(jsonEncode({'t': 'challenge', 'v': 1, 'c': challenge}));
      await frames.moveNext();
    });
    expect(await firstOutcome(server.port), (
      state: BrokerState.outdated,
      host: null,
    ));
    expect(connections, 1);
  });

  test('a failed paired host does not taint a discovered winner', () async {
    final rejected = Completer<void>();
    var refusals = 0;
    late final HttpServer server;
    server = await serve((request, socket, frames) async {
      if (request.headers.value(HttpHeaders.hostHeader) ==
          '127.0.0.1:${server.port}') {
        await socket.close(4001);
        if (++refusals == 2) rejected.complete();
        return;
      }
      final known = await greet(socket, frames, [deviceKey]);
      if (known == null) return;
      socket.add(wire.seal(known.brokerToApp, 1, {'t': 'unknown'}));
      socket.add(wire.seal(known.brokerToApp, 2, sessions));
      await frames.moveNext();
    });
    final statuses = <BrokerStatus>[];
    final received = Completer<JsonMap>();
    run(
      connector(
        server.port,
        onStatus: statuses.add,
        onMessage: received.complete,
        discover: () async* {
          await rejected.future;
          yield 'localhost';
        },
      ),
    );
    expect(await received.future.timeout(const Duration(seconds: 4)), sessions);
    expect(statuses, [
      (state: BrokerState.connecting, host: null),
      (state: BrokerState.connected, host: 'localhost'),
    ]);
  });

  test('uses generic retry feedback when no broker can be reached', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    expect(await firstOutcome(server.port), (
      state: BrokerState.retrying,
      host: null,
    ));
  });

  test('sends a fresh key and closes on a skipped broker sequence', () async {
    final closed = Completer<int?>();
    final hello = Completer<JsonMap>();
    final server = await serve((_, socket, frames) async {
      final known = await greet(socket, frames, [deviceKey]);
      if (known == null) return;
      hello.complete(known.hello);
      socket.add(wire.seal(known.brokerToApp, 1, sessions));
      socket.add(wire.seal(known.brokerToApp, 3, sessions));
      await frames.moveNext();
      if (!closed.isCompleted) closed.complete(socket.closeCode);
    });
    final received = <JsonMap>[];
    run(connector(server.port, onMessage: received.add));
    expect(await closed.future.timeout(const Duration(seconds: 4)), 4001);
    expect(received, [sessions]);
    final sent = await hello.future;
    expect(sent, containsPair('c', challenge));
    expect(sent, containsPair('t', 'hello'));
    expect(sent, containsPair('client', 'cellpi-android/dev'));
    expect(base64Decode(sent.read<String>('e')), hasLength(32));
  });

  test('a host that never sends a challenge is offline', () async {
    final server = await serve((_, _, frames) async {
      await frames.moveNext();
    });
    expect(
      await firstOutcome(server.port, patience: const Duration(seconds: 15)),
      (state: BrokerState.retrying, host: null),
    );
  });

  test('connects to an IPv6 address', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv6, 0);
    addTearDown(() => server.close(force: true));
    final requested = Completer<String?>();
    server.listen((request) async {
      requested.complete(request.headers.value(HttpHeaders.hostHeader));
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    run(connector(server.port, hosts: ['::1']));
    expect(
      await requested.future.timeout(const Duration(seconds: 4)),
      '[::1]:${server.port}',
    );
  });
}
