import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../protocol/json.dart';
import '../protocol/models.dart';

const _storage = FlutterSecureStorage();
const _pairingKey = 'pairing';

Future<PairingPayload?> loadPairing() async {
  final saved = await _storage.read(key: _pairingKey);
  return saved == null ? null : parsePairingCode(saved);
}

PairingPayload? parsePairingCode(String code) {
  try {
    final payload = PairingPayload.fromJson(jsonObject(jsonDecode(code)));
    return payload.hosts.isEmpty ? null : payload;
  } on FormatException {
    return null;
  }
}

Future<void> savePairing(PairingPayload payload) =>
    _storage.write(key: _pairingKey, value: jsonEncode(payload.toJson()));
