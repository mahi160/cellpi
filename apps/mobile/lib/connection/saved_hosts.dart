import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../protocol/json.dart';
import '../protocol/models.dart';

PairingPayload? parsePairingCode(String code) {
  try {
    final payload = PairingPayload.fromJson(jsonObject(jsonDecode(code)));
    return payload.hosts.isEmpty ? null : payload;
  } on FormatException {
    return null;
  }
}

/// The name this phone gives the broker when it enrols.
Future<String> phoneModel() async {
  try {
    final model = await const MethodChannel('dev.cellpi/update')
        .invokeMethod<String>('model');
    if (model != null && model.trim().isNotEmpty) {
      return model.length > 64 ? model.substring(0, 64) : model;
    }
  } catch (_) {
    // Pairing does not depend on the name.
  }
  return 'Android phone';
}

typedef Pairing = ({PairingPayload payload, String deviceKey, String model});

class SavedHost {
  const SavedHost._({
    required this.id,
    required this.pairingRevision,
    required this._payload,
    this.pairing,
    this.customName,
    this.color = 0,
  });

  final String id;
  final String pairingRevision;

  /// As stored, so an entry from an older version survives rewrites.
  final JsonMap _payload;

  /// Null when the entry predates device keys and must be paired again.
  final Pairing? pairing;
  final String? customName;

  /// The device colour slot, below [deviceColors].
  final int color;

  static const deviceColors = 4;

  bool get needsPairing => pairing == null;
  String? get hostId => _payload.readOptional<String>('id');
  String get name =>
      customName ??
      _payload.readOptional<String>('name') ??
      _payload.readList('h', jsonString).first;

  /// Entries saved without a colour read as -1 until [_colored] fills them.
  factory SavedHost._fromJson(JsonMap json) {
    final id = json.read<String>('id');
    final revision = json.read<String>('revision');
    final payload = jsonObject(json['payload']);
    payload.readOptional<String>('id');
    payload.readOptional<String>('name');
    if (id.isEmpty ||
        revision.isEmpty ||
        payload.readList('h', jsonString).isEmpty) {
      throw const FormatException('Invalid saved host');
    }
    final deviceKey = json.readOptional<String>('device');
    return SavedHost._(
      id: id,
      pairingRevision: revision,
      payload: payload,
      pairing: deviceKey != null && payload['v'] == 2
          ? (
              payload: PairingPayload.fromJson(payload),
              deviceKey: deviceKey,
              model: json.read<String>('model'),
            )
          : null,
      customName: json.readOptional<String>('name'),
      color: switch (json.readOptional<int>('color')) {
        final color? when color >= 0 && color < deviceColors => color,
        _ => -1,
      },
    );
  }

  SavedHost _with({String? customName, int? color}) => SavedHost._(
    id: id,
    pairingRevision: pairingRevision,
    payload: _payload,
    pairing: pairing,
    customName: customName ?? this.customName,
    color: color ?? this.color,
  );

  JsonMap _toJson() => {
    'id': id,
    'revision': pairingRevision,
    'payload': _payload,
    if (pairing case (:final deviceKey, :final model, payload: _)) ...{
      'device': deviceKey,
      'model': model,
    },
    if (customName != null) 'name': customName,
    'color': color,
  };
}

/// An entry that cannot be parsed, with whatever still identifies it.
typedef DamagedHost = ({String? id, String? revision});

typedef SavedHosts = ({List<SavedHost> hosts, List<DamagedHost> damaged});

typedef _Stored = ({List<SavedHost> hosts, List<Object?> unreadable});

enum SavedHostIssue implements Exception {
  duplicate,
  notFound,
  invalidName,
  invalidPairing,
  wrongHost,
}

class SavedHostStore {
  SavedHostStore([this._storage = const FlutterSecureStorage()]);

  static const _key = 'savedHosts';
  final FlutterSecureStorage _storage;
  final _random = Random.secure();
  Future<void>? _pending;

  Future<List<SavedHost>> load() async => (await read()).hosts;

  /// Throws when nothing can be read at all.
  Future<SavedHosts> read() async {
    final (:hosts, :unreadable) = await _read();
    return (
      hosts: List<SavedHost>.unmodifiable(hosts),
      damaged: [
        for (final entry in unreadable)
          (
            id: switch (entry) {
              {'id': final String id} => id,
              _ => null,
            },
            revision: switch (entry) {
              {'revision': final String revision} => revision,
              _ => null,
            },
          ),
      ],
    );
  }

  Future<_Stored> _read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return (hosts: <SavedHost>[], unreadable: <Object?>[]);
    final json = jsonObject(jsonDecode(raw));
    if (json.read<int>('version') != 1) {
      throw const FormatException('Unsupported saved-host version');
    }
    final hosts = <SavedHost>[];
    final unreadable = <Object?>[];
    for (final entry in json.read<List<Object?>>('hosts')) {
      try {
        hosts.add(SavedHost._fromJson(jsonObject(entry)));
      } on FormatException {
        unreadable.add(entry);
      }
    }
    return (hosts: _colored(hosts), unreadable: unreadable);
  }

  Future<SavedHost> add(PairingPayload payload) async {
    final model = await phoneModel();
    return _change((hosts) {
      _checkPairing(hosts, payload);
      final host = SavedHost._(
        id: _newId(),
        pairingRevision: _newId(),
        payload: payload.toJson(),
        pairing: _pair(payload, model),
        color: _freeColor(hosts),
      );
      hosts.add(host);
      return host;
    });
  }

  Future<SavedHost> rename(String id, String name) => _change((hosts) {
    final index = _index(hosts, id);
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 64) {
      throw SavedHostIssue.invalidName;
    }
    return hosts[index] = hosts[index]._with(customName: trimmed);
  });

  Future<SavedHost> repair(String id, PairingPayload payload) async {
    final model = await phoneModel();
    return _change((hosts) {
      final index = _index(hosts, id);
      _checkPairing(hosts, payload, except: id);
      final current = hosts[index];
      final knownId = current.hostId;
      if (knownId != null && knownId != payload.hostId) {
        throw SavedHostIssue.wrongHost;
      }
      // A rotated key would be refused if the code is already used up.
      if (current.pairing?.payload.key == payload.key) return current;
      return hosts[index] = SavedHost._(
        id: current.id,
        pairingRevision: _newId(),
        payload: payload.toJson(),
        pairing: _pair(payload, model),
        customName: current.customName,
        color: current.color,
      );
    });
  }

  Future<void> remove(String id) => _change((hosts) {
    hosts.removeAt(_index(hosts, id));
  });

  Future<T> _change<T>(T Function(List<SavedHost>) update) =>
      _serialize(() async {
        final (:hosts, :unreadable) = await _read();
        final result = update(hosts);
        await _write(hosts, unreadable);
        return result;
      });

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final next = _pending?.then((_) => operation()) ?? operation();
    late final Future<void> tail;
    void release() {
      if (identical(_pending, tail)) _pending = null;
    }

    tail = next.then<void>(
      (_) => release(),
      onError: (Object _, StackTrace _) => release(),
    );
    _pending = tail;
    return next;
  }

  static List<SavedHost> _colored(List<SavedHost> hosts) {
    final result = [...hosts];
    for (var i = 0; i < result.length; i++) {
      if (result[i].color < 0) {
        result[i] = result[i]._with(color: _freeColor(result));
      }
    }
    return result;
  }

  /// The least used slot, lowest first.
  static int _freeColor(List<SavedHost> hosts) {
    final used = List.filled(SavedHost.deviceColors, 0);
    for (final host in hosts) {
      if (host.color >= 0) used[host.color]++;
    }
    return used.indexOf(used.reduce(min));
  }

  Future<void> _write(List<SavedHost> hosts, List<Object?> unreadable) =>
      _storage.write(
        key: _key,
        value: jsonEncode({
          'version': 1,
          'hosts': [...hosts.map((host) => host._toJson()), ...unreadable],
        }),
      );

  static int _index(List<SavedHost> hosts, String id) {
    final index = hosts.indexWhere((host) => host.id == id);
    if (index == -1) throw SavedHostIssue.notFound;
    return index;
  }

  static void _checkPairing(
    List<SavedHost> hosts,
    PairingPayload payload, {
    String? except,
  }) {
    if (payload.hosts.isEmpty) throw SavedHostIssue.invalidPairing;
    if (hosts.any(
      (host) =>
          host.id != except &&
          (host._payload['k'] == payload.key || host.hostId == payload.hostId),
    )) {
      throw SavedHostIssue.duplicate;
    }
  }

  Pairing _pair(PairingPayload payload, String model) => (
    payload: payload,
    deviceKey: base64Encode(List.generate(32, (_) => _random.nextInt(256))),
    model: model,
  );

  String _newId() =>
      base64UrlEncode(List.generate(16, (_) => _random.nextInt(256)));
}
