import 'dart:convert';
import 'dart:math';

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

class SavedHost {
  const SavedHost({
    required this.id,
    required this.pairingRevision,
    required this.payload,
    this.customName,
    this.color = 0,
  });

  final String id;
  final String pairingRevision;
  final PairingPayload payload;
  final String? customName;

  /// The device colour slot, below [deviceColors].
  final int color;

  static const deviceColors = 4;

  String get name => customName ?? payload.name ?? payload.hosts.first;

  /// Entries saved without a colour read as -1 until [_colored] fills them.
  factory SavedHost._fromJson(JsonMap json) {
    final id = json.read<String>('id');
    final revision = json.read<String>('revision');
    final payload = PairingPayload.fromJson(jsonObject(json['payload']));
    if (id.isEmpty || revision.isEmpty || payload.hosts.isEmpty) {
      throw const FormatException('Invalid saved host');
    }
    return SavedHost(
      id: id,
      pairingRevision: revision,
      payload: payload,
      customName: json.readOptional<String>('name'),
      color: switch (json.readOptional<int>('color')) {
        final color? when color >= 0 && color < deviceColors => color,
        _ => -1,
      },
    );
  }

  SavedHost _withColor(int color) => SavedHost(
    id: id,
    pairingRevision: pairingRevision,
    payload: payload,
    customName: customName,
    color: color,
  );

  JsonMap _toJson() => {
    'id': id,
    'revision': pairingRevision,
    'payload': payload.toJson(),
    if (customName != null) 'name': customName,
    'color': color,
  };
}

enum SavedHostIssue implements Exception {
  duplicate,
  notFound,
  invalidName,
  invalidPairing,
  wrongHost,
  confirmLegacyIdentity,
}

class SavedHostStore {
  SavedHostStore([this._storage = const FlutterSecureStorage()]);

  static const _key = 'savedHosts';
  static const _legacyKey = 'pairing';
  final FlutterSecureStorage _storage;
  final _random = Random.secure();
  Future<void>? _pending;

  Future<List<SavedHost>> load() async => (await _read()).hosts;

  Future<List<SavedHost>> migrate() => _serialize(() async {
    final current = await _read();
    if (current.legacy) await _write(current.hosts);
    if ((current.legacy || await _storage.read(key: _key) != null) &&
        await _storage.read(key: _legacyKey) != null) {
      await _storage.delete(key: _legacyKey);
    }
    return current.hosts;
  });

  Future<SavedHost> add(PairingPayload payload) => _change((hosts) {
    _checkPairing(hosts, payload);
    final host = _newHost(payload, _freeColor(hosts));
    hosts.add(host);
    return host;
  });

  Future<SavedHost> rename(String id, String name) => _change((hosts) {
    final index = _index(hosts, id);
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 64) {
      throw SavedHostIssue.invalidName;
    }
    final current = hosts[index];
    return hosts[index] = SavedHost(
      id: current.id,
      pairingRevision: current.pairingRevision,
      payload: current.payload,
      customName: trimmed,
      color: current.color,
    );
  });

  Future<SavedHost> repair(
    String id,
    PairingPayload payload, {
    bool confirmLegacyIdentity = false,
  }) => _change((hosts) {
    final index = _index(hosts, id);
    _checkPairing(hosts, payload, except: id);
    return hosts[index] = _replacement(
      hosts[index],
      payload,
      confirmLegacyIdentity,
    );
  });

  Future<void> remove(String id) => _change((hosts) {
    hosts.removeAt(_index(hosts, id));
  });

  Future<T> _change<T>(T Function(List<SavedHost>) update) =>
      _serialize(() async {
        final hosts = [...await load()];
        final result = update(hosts);
        await _write(hosts);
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

  Future<({List<SavedHost> hosts, bool legacy})> _read() async {
    final raw = await _storage.read(key: _key);
    if (raw != null) {
      final json = jsonObject(jsonDecode(raw));
      if (json.read<int>('version') != 1) {
        throw const FormatException('Unsupported saved-host version');
      }
      final hosts = json.readList(
        'hosts',
        (entry) => SavedHost._fromJson(jsonObject(entry)),
      );
      return (hosts: List<SavedHost>.unmodifiable(_colored(hosts)), legacy: false);
    }
    final legacy = await _storage.read(key: _legacyKey);
    final payload = legacy == null ? null : parsePairingCode(legacy);
    if (payload == null) return (hosts: const <SavedHost>[], legacy: false);
    return (
      hosts: [
        SavedHost(id: 'legacy', pairingRevision: 'legacy', payload: payload),
      ],
      legacy: true,
    );
  }

  static List<SavedHost> _colored(List<SavedHost> hosts) {
    final result = [...hosts];
    for (var i = 0; i < result.length; i++) {
      if (result[i].color < 0) {
        result[i] = result[i]._withColor(_freeColor(result));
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

  Future<void> _write(List<SavedHost> hosts) => _storage.write(
    key: _key,
    value: jsonEncode({
      'version': 1,
      'hosts': hosts.map((host) => host._toJson()).toList(),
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
    final hostId = payload.hostId;
    if (hosts.any(
      (host) =>
          host.id != except &&
          (host.payload.key == payload.key ||
              (hostId != null && host.payload.hostId == hostId)),
    )) {
      throw SavedHostIssue.duplicate;
    }
  }

  SavedHost _newHost(PairingPayload payload, int color) => SavedHost(
    id: _newId(),
    pairingRevision: _newId(),
    payload: payload,
    color: color,
  );

  SavedHost _replacement(
    SavedHost current,
    PairingPayload payload,
    bool confirmed,
  ) {
    final knownId = current.payload.hostId;
    if (knownId != null && knownId != payload.hostId) {
      throw SavedHostIssue.wrongHost;
    }
    if (knownId == null && payload.hostId != null && !confirmed) {
      throw SavedHostIssue.confirmLegacyIdentity;
    }
    return SavedHost(
      id: current.id,
      pairingRevision: _newId(),
      payload: payload,
      customName: current.customName,
      color: current.color,
    );
  }

  String _newId() =>
      base64UrlEncode(List.generate(16, (_) => _random.nextInt(256)));
}
