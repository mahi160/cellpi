import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cellpi/connection/saved_hosts.dart';
import 'package:cellpi/protocol/models.dart';

const _mac = 'b6f535e4-ce71-40b3-ae66-06b102aeeb28';
const _linux = '34061388-de7b-46f3-b1ae-5015088a2852';

PairingPayload _payload(int seed, {String? id, String? name}) =>
    PairingPayload.fromJson({
      'v': 1,
      'k': base64Encode(List.filled(32, seed)),
      'p': 47821,
      'h': ['broker-$seed.local'],
      'id': ?id,
      'name': ?name,
    });

class _FailingStorage extends TestFlutterSecureStoragePlatform {
  _FailingStorage(super.data);

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => throw PlatformException(code: 'full');
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'imports an old pairing once without changing its local identity',
    () async {
      final old = _payload(1);
      FlutterSecureStorage.setMockInitialValues({
        'pairing': jsonEncode(old.toJson()),
      });
      final store = SavedHostStore();
      final imported = (await store.migrate()).single;
      final reloaded = (await SavedHostStore().migrate()).single;
      expect(reloaded.id, imported.id);
      expect(reloaded.pairingRevision, imported.pairingRevision);
      expect(reloaded.payload.key, old.key);
      expect(reloaded.name, old.hosts.first);

      await store.remove(imported.id);
      expect(await SavedHostStore().migrate(), isEmpty);
    },
  );

  test('a host keeps its colour, and older entries get one', () async {
    final store = SavedHostStore();
    final mac = await store.add(_payload(1, id: _mac));
    final linux = await store.add(_payload(2, id: _linux));
    expect([mac.color, linux.color], [0, 1]);
    await store.remove(mac.id);
    expect((await store.load()).single.color, 1);
    await store.rename(linux.id, 'Build');
    await store.repair(linux.id, _payload(3, id: _linux));
    expect((await SavedHostStore().load()).single.color, 1);
    expect((await store.add(_payload(4, id: _mac))).color, 0);

    FlutterSecureStorage.setMockInitialValues({
      'savedHosts': jsonEncode({
        'version': 1,
        'hosts': [
          for (final (i, color) in [null, 0, null, 99].indexed)
            {
              'id': '$i',
              'revision': '$i',
              'payload': _payload(i + 1).toJson(),
              'color': ?color,
            },
        ],
      }),
    });
    expect((await SavedHostStore().load()).map((host) => host.color), [1, 0, 2, 3]);
  });

  test('a failed migration leaves the original pairing readable', () async {
    final raw = jsonEncode(_payload(1).toJson());
    FlutterSecureStoragePlatform.instance = _FailingStorage({'pairing': raw});
    final store = SavedHostStore();
    await expectLater(store.migrate(), throwsA(isA<PlatformException>()));
    expect(await const FlutterSecureStorage().read(key: 'pairing'), raw);
    expect(await const FlutterSecureStorage().read(key: 'savedHosts'), isNull);
    expect(await store.load(), hasLength(1));
  });

  test(
    'concurrent add operations preserve both hosts and reject duplicates',
    () async {
      final store = SavedHostStore();
      final [mac, linux] = await Future.wait([
        store.add(_payload(1, id: _mac)),
        store.add(_payload(2, id: _linux)),
      ]);
      expect(mac.id, isNot(linux.id));
      await expectLater(
        store.add(_payload(3, id: _linux)),
        throwsA(SavedHostIssue.duplicate),
      );
      await expectLater(
        store.add(_payload(2)),
        throwsA(SavedHostIssue.duplicate),
      );
      expect((await store.load()).map((host) => host.id), [mac.id, linux.id]);
    },
  );

  test(
    're-pair preserves name and local ID and affects only the chosen host',
    () async {
      final store = SavedHostStore();
      final mac = await store.add(_payload(1, id: _mac, name: 'Mac'));
      final linux = await store.add(_payload(2, id: _linux, name: 'Ubuntu'));
      await store.rename(mac.id, '  Studio  ');
      await expectLater(
        store.repair(mac.id, _payload(3, id: _linux)),
        throwsA(SavedHostIssue.duplicate),
      );
      await expectLater(
        store.repair(mac.id, _payload(3)),
        throwsA(SavedHostIssue.wrongHost),
      );
      expect((await store.load()).first.pairingRevision, mac.pairingRevision);
      final replacement = await store.repair(
        mac.id,
        _payload(3, id: _mac, name: 'NewMac'),
      );
      expect(replacement.id, mac.id);
      expect(replacement.name, 'Studio');
      expect(replacement.pairingRevision, isNot(mac.pairingRevision));
      final unaffected = (await store.load()).last;
      expect(unaffected.id, linux.id);
      expect(unaffected.pairingRevision, linux.pairingRevision);
      await store.remove(mac.id);
      expect((await store.load()).single.id, linux.id);
    },
  );

  test(
    'adopting a known identity for a legacy host requires confirmation',
    () async {
      final store = SavedHostStore();
      final host = await store.add(_payload(1));
      final upgraded = _payload(2, id: _linux, name: 'Ubuntu');
      await expectLater(
        store.repair(host.id, upgraded),
        throwsA(SavedHostIssue.confirmLegacyIdentity),
      );
      expect((await store.load()).single.payload.hostId, isNull);
      final saved = await store.repair(
        host.id,
        upgraded,
        confirmLegacyIdentity: true,
      );
      expect(saved.id, host.id);
      expect(saved.payload.hostId, _linux);
      expect(saved.name, 'Ubuntu');
    },
  );
}
