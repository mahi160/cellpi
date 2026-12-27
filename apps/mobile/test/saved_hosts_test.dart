import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cellpi/connection/saved_hosts.dart';
import 'package:cellpi/protocol/models.dart';

const _mac = 'b6f535e4-ce71-40b3-ae66-06b102aeeb28';
const _linux = '34061388-de7b-46f3-b1ae-5015088a2852';

String _id(int seed) => '00000000-0000-4000-8000-${'$seed'.padLeft(12, '0')}';

PairingPayload _payload(int seed, {String? id, String? name}) =>
    PairingPayload.fromJson({
      'v': 2,
      'k': base64Encode(List.filled(32, seed)),
      'p': 47821,
      'h': ['broker-$seed.local'],
      'id': id ?? _id(seed),
      'name': name ?? 'broker-$seed',
    });

/// What an older version stored.
Map<String, Object> _old(int seed, {String? id, String? name}) => {
  'v': 1,
  'k': base64Encode(List.filled(32, seed)),
  'p': 47821,
  'h': ['broker-$seed.local'],
  'id': ?id,
  'name': ?name,
};

void _stored(List<Map<String, Object?>> hosts) =>
    FlutterSecureStorage.setMockInitialValues({
      'savedHosts': jsonEncode({'version': 1, 'hosts': hosts}),
    });

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('adding and re-pairing each make a new stored device key', () async {
    final store = SavedHostStore();
    final added = (await store.add(_payload(1))).pairing!;
    expect(base64Decode(added.deviceKey), hasLength(32));
    expect(added.model, 'Android phone');
    expect((await SavedHostStore().load()).single.pairing?.deviceKey, added.deviceKey);
    final host = (await store.load()).single;
    final repaired = await store.repair(host.id, _payload(2, id: _id(1)));
    expect(repaired.pairing?.deviceKey, isNot(added.deviceKey));
    final other = await store.add(_payload(3));
    expect(other.pairing?.deviceKey, isNot(repaired.pairing?.deviceKey));
  });

  test('the code already saved for a host keeps its device key', () async {
    final store = SavedHostStore();
    final added = await store.add(_payload(1));
    await store.rename(added.id, 'Studio');
    final again = await SavedHostStore().repair(added.id, _payload(1));
    expect(again.pairing?.deviceKey, added.pairing?.deviceKey);
    expect(again.pairingRevision, added.pairingRevision);
    final stored = (await store.load()).single;
    expect(stored.pairing?.deviceKey, added.pairing?.deviceKey);
    expect(stored.pairingRevision, added.pairingRevision);
    expect(stored.name, 'Studio');
    await expectLater(store.add(_payload(1)), throwsA(SavedHostIssue.duplicate));
  });

  test('a damaged entry is kept as stored while the others work', () async {
    final damaged = <Object?>[
      {'id': 'broken', 'revision': 'r2', 'payload': 'garbled'},
      'not an entry',
    ];
    FlutterSecureStorage.setMockInitialValues({
      'savedHosts': jsonEncode({
        'version': 1,
        'hosts': [
          damaged.first,
          {'id': 'good', 'revision': 'r1', 'payload': _payload(1).toJson()},
          damaged.last,
        ],
      }),
    });
    final store = SavedHostStore();
    Future<List<Object?>> raw() async {
      final json = await const FlutterSecureStorage().read(key: 'savedHosts');
      return (jsonDecode(json!) as Map)['hosts'] as List<Object?>;
    }

    Future<void> expectKept() async =>
        expect(await raw(), containsAll(damaged));

    final read = await store.read();
    expect(read.hosts.map((host) => host.id), ['good']);
    expect(read.damaged, [
      (id: 'broken', revision: 'r2'),
      (id: null, revision: null),
    ]);
    final added = await store.add(_payload(2));
    await expectKept();
    await store.rename('good', 'Studio');
    await expectKept();
    await store.repair('good', _payload(3, id: _id(1)));
    await expectKept();
    await expectLater(store.remove('broken'), throwsA(SavedHostIssue.notFound));
    await store.remove(added.id);
    await store.remove('good');
    await expectKept();
    expect(await raw(), hasLength(2));
  });

  test(
    'an entry from before device keys needs pairing and keeps its identity',
    () async {
      _stored([
        {
          'id': 'named',
          'revision': 'r1',
          'payload': _old(1, id: _mac, name: 'Mac'),
          'name': 'Studio',
          'color': 2,
        },
        {'id': 'bare', 'revision': 'r2', 'payload': _old(2), 'color': 3},
        {
          'id': 'keyless',
          'revision': 'r3',
          'payload': _payload(3).toJson(),
          'color': 1,
        },
      ]);
      final store = SavedHostStore();
      final hosts = await store.load();
      expect(hosts.map((host) => host.needsPairing), [true, true, true]);
      expect(hosts.map((host) => host.name), ['Studio', 'broker-2.local', 'broker-3']);
      expect(hosts.map((host) => host.color), [2, 3, 1]);

      // Rewriting the collection keeps the other old entries as they were.
      await expectLater(
        store.add(_payload(4, id: _mac)),
        throwsA(SavedHostIssue.duplicate),
      );
      await expectLater(
        store.repair('named', _payload(4, id: _linux)),
        throwsA(SavedHostIssue.wrongHost),
      );
      final named = await store.repair('named', _payload(4, id: _mac));
      expect(named.needsPairing, isFalse);
      expect((named.name, named.color, named.id), ('Studio', 2, 'named'));
      expect(named.pairingRevision, isNot('r1'));
      // Without a recorded identity, any computer's code will do.
      await store.repair('bare', _payload(5, id: _linux));
      final reloaded = await SavedHostStore().load();
      expect(reloaded.map((host) => host.needsPairing), [false, false, true]);
      expect(reloaded.map((host) => host.color), [2, 3, 1]);
      expect(reloaded[1].hostId, _linux);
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

    _stored([
      for (final (i, color) in [null, 0, null, 99].indexed)
        {
          'id': '$i',
          'revision': '$i',
          'payload': _payload(i + 1).toJson(),
          'color': ?color,
        },
    ]);
    expect((await SavedHostStore().load()).map((host) => host.color), [1, 0, 2, 3]);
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

  test('uses the model Android reports, or a generic name', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dev.cellpi/update');
    final messenger =
        TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async => 'Pixel 8');
    expect(await phoneModel(), 'Pixel 8');
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    expect(await phoneModel(), 'Android phone');
  });
}
