import 'dart:convert';
import 'dart:typed_data';

import 'package:cellpi/connection/pairing_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accepts a CellPi QR with a host and rejects unrelated or incomplete codes', () {
    final valid = {
      'v': 2,
      'k': base64Encode(Uint8List(32)),
      'p': 47821,
      'h': ['cellpi.local'],
      'id': 'b6f535e4-ce71-40b3-ae66-06b102aeeb28',
      'name': 'cellpi',
    };
    expect(parsePairingCode(jsonEncode(valid))?.hosts, ['cellpi.local']);
    expect(parsePairingCode('https://example.test'), isNull);
    expect(parsePairingCode(jsonEncode({...valid, 'v': 1})), isNull);
    expect(parsePairingCode(jsonEncode({...valid, 'p': 0})), isNull);
    expect(parsePairingCode(jsonEncode({...valid, 'h': <String>[]})), isNull);
    expect(parsePairingCode(jsonEncode({...valid, 'k': 'AAAA'})), isNull);
  });
}
