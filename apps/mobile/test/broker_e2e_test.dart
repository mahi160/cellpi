import 'dart:async';
import 'dart:io';

import 'package:cellpi/connection/connector.dart';
import 'package:cellpi/connection/saved_hosts.dart';
import 'package:cellpi/protocol/json.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _connectOnce(Pairing pairing) async {
  final connected = Completer<void>();
  final states = <BrokerState>[];
  final client = BrokerConnector(
    hosts: pairing.payload.hosts,
    port: pairing.payload.port,
    deviceKey: decodeBase64(pairing.deviceKey),
    pairingCode: decodeBase64(pairing.payload.key),
    name: pairing.model,
    onStatus: (status) {
      states.add(status.state);
      if (status.state == BrokerState.connected && !connected.isCompleted) {
        connected.complete();
      }
    },
    onMessage: (_) {},
  );
  final run = client.run();
  try {
    await connected.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () => fail('Not connected: $states'),
    );
  } finally {
    client.stop();
    await run;
  }
}

void main() {
  final code = Platform.environment['CELLPI_E2E_PAYLOAD'];

  test(
    'enrols with a real broker, then reconnects with the device key',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final payload = parsePairingCode(code ?? '');
      expect(payload, isNotNull, reason: 'CELLPI_E2E_PAYLOAD is not a pairing payload');
      await SavedHostStore().add(payload!);
      final pairing = (await SavedHostStore().load()).single.pairing!;
      await _connectOnce(pairing);
      await _connectOnce(pairing);
    },
    skip: code == null ? 'Set CELLPI_E2E_PAYLOAD to run against a broker.' : false,
  );
}
