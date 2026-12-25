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
const legacyTheme = {
  't': 'theme',
  'theme': {
    'name': 'test',
    'bg': '#16161d',
    'surface': '#1f1f28',
    'text': '#dcd7ba',
    'muted': '#727169',
    'accent': '#7e9cd8',
    'success': '#98bb6c',
    'warning': '#e6c384',
    'error': '#e46876',
  },
};

void main() {
  test('authenticates hello and reconnects after a wrong key', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final key = Uint8List(32);
    final successful = Completer<JsonMap>();
    var attempts = 0;
    server.listen((request) async {
      final attempt = ++attempts;
      final socket = await WebSocketTransformer.upgrade(request);
      final frames = StreamIterator<Object?>(socket);
      try {
        socket.add(jsonEncode({'t': 'challenge', 'v': 1, 'c': challenge}));
        if (!await frames.moveNext()) return;
        final frame = frames.current;
        if (frame is! String) return;
        final expectedKey = attempt == 1 ? (Uint8List(32)..[0] = 1) : key;
        final helloKey = wire.deriveHelloKey(expectedKey, challenge);
        final hello = wire.open(helloKey, frame);
        if (hello == null || hello.seq != 1) {
          await socket.close(4001);
          return;
        }
        final traffic = wire.deriveTrafficKeys(helloKey, frame);
        socket.add(wire.seal(traffic.brokerToApp, 1, sessions));
        successful.complete(hello.msg);
        await frames.moveNext();
      } finally {
        await frames.cancel();
        await socket.close();
      }
    });
    final received = Completer<JsonMap>();
    final statuses = <BrokerStatus>[];
    final client = BrokerConnector(
      hosts: ['127.0.0.1'],
      port: server.port,
      pairingKey: key,
      onStatus: statuses.add,
      onMessage: received.complete,
    );
    final run = client.run();
    try {
      expect(await received.future.timeout(const Duration(seconds: 4)), sessions);
      expect(await successful.future, containsPair('c', challenge));
      expect(await successful.future, containsPair('t', 'hello'));
      expect(
        await successful.future,
        containsPair('client', 'cellpi-android/dev'),
      );
      expect(attempts, 2);
      expect(statuses, [
        (state: BrokerState.connecting, host: null),
        (state: BrokerState.retryingHandshake, host: null),
        (state: BrokerState.connected, host: '127.0.0.1'),
      ]);
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });

  test('a failed paired host does not taint a discovered winner', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final key = Uint8List(32);
    final rejected = Completer<void>();
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      final frames = StreamIterator<Object?>(socket);
      try {
        if (request.headers.value(HttpHeaders.hostHeader) ==
            '127.0.0.1:${server.port}') {
          await socket.close(4001);
          rejected.complete();
          return;
        }
        socket.add(jsonEncode({'t': 'challenge', 'v': 1, 'c': challenge}));
        if (!await frames.moveNext()) return;
        final frame = frames.current;
        if (frame is! String) return;
        final helloKey = wire.deriveHelloKey(key, challenge);
        final traffic = wire.deriveTrafficKeys(helloKey, frame);
        socket.add(wire.seal(traffic.brokerToApp, 1, legacyTheme));
        socket.add(wire.seal(traffic.brokerToApp, 2, sessions));
        await frames.moveNext();
      } finally {
        await frames.cancel();
        await socket.close();
      }
    });
    final statuses = <BrokerStatus>[];
    final received = Completer<JsonMap>();
    final client = BrokerConnector(
      hosts: ['127.0.0.1'],
      port: server.port,
      pairingKey: key,
      onStatus: statuses.add,
      onMessage: received.complete,
      discover: () async* {
        await rejected.future;
        yield 'localhost';
      },
    );
    final run = client.run();
    try {
      expect(await received.future.timeout(const Duration(seconds: 4)), sessions);
      expect(statuses, [
        (state: BrokerState.connecting, host: null),
        (state: BrokerState.connected, host: 'localhost'),
      ]);
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });

  test('uses generic retry feedback when no broker can be reached', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    final outcome = Completer<BrokerStatus>();
    final client = BrokerConnector(
      hosts: ['127.0.0.1'],
      port: server.port,
      pairingKey: Uint8List(32),
      onStatus: (status) {
        if (status.state != BrokerState.connecting && !outcome.isCompleted) {
          outcome.complete(status);
        }
      },
      onMessage: (_) => fail('An unreachable broker sent a message'),
    );
    final run = client.run();
    try {
      expect(await outcome.future.timeout(const Duration(seconds: 4)), (
        state: BrokerState.retrying,
        host: null,
      ));
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });

  test('closes the socket when a sealed broker sequence is skipped', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final key = Uint8List(32);
    final closed = Completer<int?>();
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      final frames = StreamIterator<Object?>(socket);
      try {
        socket.add(jsonEncode({'t': 'challenge', 'v': 1, 'c': challenge}));
        if (!await frames.moveNext()) return;
        final frame = frames.current;
        if (frame is! String) return;
        final helloKey = wire.deriveHelloKey(key, challenge);
        final traffic = wire.deriveTrafficKeys(helloKey, frame);
        socket.add(wire.seal(traffic.brokerToApp, 1, sessions));
        socket.add(
          wire.seal(traffic.brokerToApp, 3, sessions),
        );
        await frames.moveNext();
        if (!closed.isCompleted) closed.complete(socket.closeCode);
      } finally {
        await frames.cancel();
        await socket.close();
      }
    });
    final received = <JsonMap>[];
    final client = BrokerConnector(
      hosts: ['127.0.0.1'],
      port: server.port,
      pairingKey: key,
      onStatus: (_) {},
      onMessage: received.add,
    );
    final run = client.run();
    try {
      expect(await closed.future.timeout(const Duration(seconds: 4)), 4001);
      expect(received, [sessions]);
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });

  test('a host that never sends a challenge is offline', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    server.listen((request) async {
      sockets.add(await WebSocketTransformer.upgrade(request));
    });
    final outcome = Completer<BrokerStatus>();
    final client = BrokerConnector(
      hosts: ['127.0.0.1'],
      port: server.port,
      pairingKey: Uint8List(32),
      onStatus: (status) {
        if (status.state != BrokerState.connecting && !outcome.isCompleted) {
          outcome.complete(status);
        }
      },
      onMessage: (_) => fail('A silent broker sent a message'),
    );
    final run = client.run();
    try {
      expect(await outcome.future.timeout(const Duration(seconds: 15)), (
        state: BrokerState.retrying,
        host: null,
      ));
    } finally {
      client.stop();
      await run;
      for (final socket in sockets) {
        unawaited(socket.close());
      }
      await server.close(force: true);
    }
  });

  test('connects to an IPv6 address', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv6, 0);
    final requested = Completer<String?>();
    server.listen((request) async {
      requested.complete(request.headers.value(HttpHeaders.hostHeader));
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    final client = BrokerConnector(
      hosts: ['::1'],
      port: server.port,
      pairingKey: Uint8List(32),
      onStatus: (_) {},
      onMessage: (_) {},
    );
    final run = client.run();
    try {
      expect(
        await requested.future.timeout(const Duration(seconds: 4)),
        '[::1]:${server.port}',
      );
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });
}
