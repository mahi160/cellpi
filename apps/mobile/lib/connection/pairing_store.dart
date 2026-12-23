import '../protocol/models.dart';
import 'saved_hosts.dart';

export 'saved_hosts.dart' show parsePairingCode;

final savedHosts = SavedHostStore();

Future<PairingPayload?> loadPairing() async =>
    (await savedHosts.load()).firstOrNull?.payload;

Future<void> savePairing(
  PairingPayload payload, {
  bool confirmLegacyIdentity = false,
}) async {
  final hosts = await savedHosts.load();
  if (hosts.isEmpty) {
    await savedHosts.add(payload);
  } else if (hosts.length == 1) {
    await savedHosts.repair(
      hosts.single.id,
      payload,
      confirmLegacyIdentity: confirmLegacyIdentity,
    );
  } else {
    throw SavedHostIssue.wrongHost;
  }
}
