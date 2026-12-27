import 'package:shared_preferences/shared_preferences.dart';

const _disconnectedKey = 'cellpi.disconnected';

// One key per revision, so the service never rewrites the saved hosts.
String _pairedKey(String revision) => 'cellpi.paired.$revision';

Future<bool> _read(String key) async {
  try {
    return await SharedPreferencesAsync().getBool(key) ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> _write(String key, bool value) async {
  try {
    await SharedPreferencesAsync().setBool(key, value);
    return true;
  } catch (_) {
    return false;
  }
}

/// The user chose Disconnect and has not connected since.
Future<bool> isDisconnected() => _read(_disconnectedKey);

/// False when it could not be saved.
Future<bool> setDisconnected(bool value) => _write(_disconnectedKey, value);

/// Whether this pairing's host has ever listed its sessions.
Future<bool> isPairingConfirmed(String revision) => _read(_pairedKey(revision));

Future<void> confirmPairing(String revision) =>
    _write(_pairedKey(revision), true);
