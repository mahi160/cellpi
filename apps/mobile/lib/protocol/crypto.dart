import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pinenacl/x25519.dart' as nacl;

import 'json.dart';

const _nonceLength = nacl.EncryptedMessage.nonceLength;
const _minimumFrame = _nonceLength + nacl.SecretBox.macBytes;
const _maxSequence = 9007199254740991;

/// [key] is a device key or a pairing code; the others are as sent in the challenge.
Uint8List deriveHelloKey(Uint8List key, String challenge, String brokerKey) =>
    _hmac(key, utf8.encode('cellpi-v2/hello\x00$challenge$brokerKey'));

/// A key pair for one connection, so that a key leaked later opens no recorded traffic.
class Ephemeral {
  Ephemeral([Uint8List? secretKey])
    : _key = secretKey == null
          ? nacl.PrivateKey.generate()
          : nacl.PrivateKey(secretKey);

  final nacl.PrivateKey _key;

  String get publicKey => base64Encode(_key.publicKey.asTypedList);

  Uint8List shared(String theirs) => Uint8List.fromList(
    nacl.Box(
      myPrivateKey: _key,
      theirPublicKey: nacl.PublicKey(decodeBase64(theirs)),
    ).sharedKey.asTypedList,
  );
}

({Uint8List appToBroker, Uint8List brokerToApp}) deriveTrafficKeys(
  Uint8List helloKey,
  String helloFrame,
  Uint8List shared,
) {
  final bytes = decodeBase64(helloFrame);
  if (bytes.length < _minimumFrame) {
    throw const FormatException('Invalid hello frame');
  }
  final nonce = Uint8List.sublistView(bytes, 0, _nonceLength);
  Uint8List derive(String label) => _hmac(helloKey, [
    ...utf8.encode('cellpi-v2/$label\x00'),
    ...nonce,
    ...shared,
  ]);
  return (
    appToBroker: derive('app-to-broker'),
    brokerToApp: derive('broker-to-app'),
  );
}

Uint8List _hmac(Uint8List key, List<int> data) =>
    Uint8List.fromList(Hmac(sha256, key).convert(data).bytes);

String seal(Uint8List key, int seq, JsonMap msg) {
  if (key.length != nacl.SecretBox.keyLength) {
    throw ArgumentError('Invalid secretbox key length');
  }
  final json = jsonEncode({'seq': seq, 'msg': msg});
  final box = nacl.SecretBox(key).encrypt(utf8.encode(json));
  return base64Encode(box.asTypedList);
}

({int seq, JsonMap msg})? open(Uint8List key, String frame) {
  if (key.length != nacl.SecretBox.keyLength) return null;
  try {
    final bytes = decodeBase64(frame);
    if (bytes.length < _minimumFrame) return null;
    final box = nacl.EncryptedMessage.fromList(bytes);
    final plaintext = nacl.SecretBox(key).decrypt(box);
    final json = jsonObject(jsonDecode(utf8.decode(plaintext)));
    final seq = json.read<int>('seq');
    if (seq < -_maxSequence || seq > _maxSequence) return null;
    return (seq: seq, msg: json.read<JsonMap>('msg'));
  } catch (_) {
    return null;
  }
}
