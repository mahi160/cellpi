import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cellpi/update/updater.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Reply { whole, cut, stall }

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.cellpi/update');
  final apk = utf8.encode('a complete apk');
  late Directory cache;
  late HttpServer server;
  late Release release;
  late bool allowed;
  late _Reply reply;
  late int requests;
  late List<String> installed;

  File cached(String name) => File('${cache.path}/updates/$name');

  setUp(() async {
    HttpOverrides.global = null;
    cache = await Directory.systemTemp.createTemp('cellpi-update');
    allowed = true;
    reply = _Reply.whole;
    requests = 0;
    installed = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      final response = request.response..contentLength = apk.length;
      if (reply == _Reply.whole) {
        response.add(apk);
        await response.close();
        return;
      }
      final socket = await response.detachSocket();
      socket.add(apk.sublist(0, 4));
      await socket.flush();
      if (reply == _Reply.cut) socket.destroy();
      addTearDown(socket.destroy);
    });
    release = (
      version: '9.0.0',
      apk: Uri.parse('http://127.0.0.1:${server.port}/cellpi.apk'),
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'canInstall') return allowed;
      if (call.method == 'cacheDir') return cache.path;
      installed.add(await cached('cellpi.apk').readAsString());
      return null;
    });
  });

  tearDown(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await server.close(force: true);
    await cache.delete(recursive: true);
  });

  Future<bool> install() => installUpdate(
    release,
    (_) {},
    patience: const Duration(milliseconds: 500),
  );

  test('asks for permission before downloading, then downloads once', () async {
    allowed = false;
    expect(await install(), isFalse);
    expect(requests, 0);

    allowed = true;
    final first = install();
    final second = install();
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(requests, 1);
    expect(installed, ['a complete apk']);
  });

  for (final (name, failure, error) in [
    ('an interrupted', _Reply.cut, isA<HttpException>()),
    ('a stalled', _Reply.stall, isA<TimeoutException>()),
  ]) {
    test('$name download leaves nothing behind and can be retried', () async {
      reply = failure;
      await expectLater(install(), throwsA(error));
      expect(installed, isEmpty);
      expect(await cached('cellpi.apk').exists(), isFalse);
      expect(await cached('cellpi.apk.part').exists(), isFalse);

      reply = _Reply.whole;
      expect(await install(), isTrue);
      expect(installed, ['a complete apk']);
    });
  }
}
