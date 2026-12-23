import 'package:fluorine/update/updater.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> release(String tag, {String asset = 'fluorine.apk'}) => {
  'tag_name': tag,
  'assets': [
    {'name': 'notes.txt', 'browser_download_url': 'https://example.test/notes'},
    {'name': asset, 'browser_download_url': 'https://example.test/$tag.apk'},
  ],
};

void main() {
  test('uses Android version-code order and rejects noncanonical versions', () {
    expect(newerRelease(release('v1.1.0'), '1.0.99')?.version, '1.1.0');
    expect(newerRelease(release('v1.0.99'), '1.1.0'), isNull);
    expect(
      newerRelease(release('v210000.0.0'), '209999.99.99')?.version,
      '210000.0.0',
    );
    for (final invalid in [
      '1.0.100', '1.100.0', '01.0.0', '1.00.0', '1.0.00',
      '0.0.0', '210000.0.1', '99999999999999999999.0.0', '1.0.1\n',
    ]) {
      expect(newerRelease(release('v$invalid'), '0.0.1'), isNull, reason: invalid);
      expect(newerRelease(release('v210000.0.0'), invalid), isNull, reason: invalid);
    }
  });

  test('offers only a newer release that has the APK', () {
    final update = newerRelease(release('v0.10.0'), '0.9.3');
    expect(update?.version, '0.10.0');
    expect(update?.apk, Uri.parse('https://example.test/v0.10.0.apk'));

    for (final (json, installed) in [
      (release('v0.9.3'), '0.9.3'),
      (release('v0.9.2'), '0.9.3'),
      (release('v1.0.0', asset: 'app.apk'), '0.9.3'),
      (release('1.0.0'), '0.9.3'),
      (release('v1.0'), '0.9.3'),
      (release('v1.0.0'), '0.9'),
      (<String, Object?>{'tag_name': 'v1.0.0'}, '0.9.3'),
    ]) {
      expect(
        newerRelease(json, installed),
        isNull,
        reason: '$json vs $installed',
      );
    }
  });
}
