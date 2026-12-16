import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluorine/connection/connector.dart';
import 'package:fluorine/protocol/crypto.dart' as wire;
import 'package:fluorine/protocol/json.dart';
import 'package:flutter_test/flutter_test.dart';

const challenge = 'AAECAwQFBgcICQoLDA0ODw==';
const theme = {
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
        socket.add(wire.seal(traffic.brokerToApp, 1, theme));
        successful.complete(hello.msg);
        await frames.moveNext();
      } finally {
        await frames.cancel();
        await socket.close();
      }
    });
    final received = Completer<JsonMap>();
    final client = BrokerConnector(
      hosts: ['127.0.0.1'],
      port: server.port,
      pairingKey: key,
      onStatus: (_) {},
      onMessage: received.complete,
    );
    final run = client.run();
    try {
      expect(await received.future.timeout(const Duration(seconds: 4)), theme);
      expect(await successful.future, containsPair('c', challenge));
      expect(await successful.future, containsPair('t', 'hello'));
      expect(attempts, 2);
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });

  test('connects through a discovered host when paired hosts fail', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final key = Uint8List(32);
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
        socket.add(wire.seal(traffic.brokerToApp, 1, theme));
        await frames.moveNext();
      } finally {
        await frames.cancel();
        await socket.close();
      }
    });
    final statuses = <BrokerStatus>[];
    final received = Completer<JsonMap>();
    final client = BrokerConnector(
      hosts: ['invalid.invalid'],
      port: server.port,
      pairingKey: key,
      onStatus: statuses.add,
      onMessage: received.complete,
      discover: () => Stream.value('127.0.0.1'),
    );
    final run = client.run();
    try {
      expect(await received.future.timeout(const Duration(seconds: 4)), theme);
      expect(statuses.last, (state: BrokerState.connected, host: '127.0.0.1'));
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
        socket.add(wire.seal(traffic.brokerToApp, 1, theme));
        socket.add(
          wire.seal(traffic.brokerToApp, 3, {'t': 'sessions', 'sessions': []}),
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
      expect(received, [theme]);
    } finally {
      client.stop();
      await run;
      await server.close(force: true);
    }
  });
}
