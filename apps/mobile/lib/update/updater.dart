import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../protocol/json.dart';

const _latestRelease =
    'https://api.github.com/repos/mahi160/cellpi/releases/latest';
const _channel = MethodChannel('dev.cellpi/update');

typedef Release = ({String version, Uri apk});

final _canonicalVersion = RegExp(
  r'^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)$',
);

int? _versionCode(String value) {
  final match = _canonicalVersion.firstMatch(value);
  if (match == null || match.end != value.length) return null;
  final code = int.parse(match[1]!) * 10000 +
      int.parse(match[2]!) * 100 + int.parse(match[3]!);
  return code >= 1 && code <= 2100000000 ? code : null;
}

/// Returns the release when it is newer than [installed] and has `cellpi.apk`.
Release? newerRelease(JsonMap json, String installed) {
  try {
    return _newer(json, installed);
  } on FormatException {
    return null;
  }
}

/// Null means nothing newer; unusable data throws, so it never reads as that.
Release? _newer(JsonMap json, String installed) {
  final tag = json['tag_name'];
  final assets = json['assets'];
  if (tag is! String || !tag.startsWith('v') || assets is! List) {
    throw const FormatException('Release has no tag or assets');
  }
  final version = tag.substring(1);
  final next = _versionCode(version);
  final current = _versionCode(installed);
  if (next == null || current == null) {
    throw const FormatException('Version is not X.Y.Z');
  }
  if (next <= current) return null;
  for (final asset in assets) {
    if (asset case {
      'name': 'cellpi.apk',
      'browser_download_url': final String url,
    }) {
      return (version: version, apk: Uri.parse(url));
    }
  }
  throw const FormatException('Release has no cellpi.apk');
}

Future<Release?> checkForUpdate({
  Uri? from,
  Duration patience = const Duration(seconds: 30),
}) async {
  final installed = await _channel.invokeMethod<String>('version');
  final client = HttpClient()..connectionTimeout = patience;
  try {
    final request = await client
        .getUrl(from ?? Uri.parse(_latestRelease))
        .timeout(patience);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    final response = await request.close().timeout(patience);
    final body = await response
        .timeout(patience)
        .transform(utf8.decoder)
        .join();
    // GitHub answers 404 until the first release exists.
    if (response.statusCode == HttpStatus.notFound) return null;
    if (response.statusCode != HttpStatus.ok || installed == null) {
      throw HttpException('Release check failed: ${response.statusCode}');
    }
    return _newer(jsonObject(jsonDecode(body)), installed);
  } finally {
    client.close(force: true);
  }
}

Future<bool>? _installing;

/// Downloads the APK and opens the installer. Returns false, without
/// downloading, when Android first needs the user to allow installs from CellPi.
Future<bool> installUpdate(
  Release release,
  void Function(double? progress) onProgress, {
  Duration patience = const Duration(seconds: 30),
}) => _installing ??= _install(release, onProgress, patience).whenComplete(() {
  _installing = null;
});

Future<bool> _install(
  Release release,
  void Function(double? progress) onProgress,
  Duration patience,
) async {
  if (await _channel.invokeMethod<bool>('canInstall') != true) return false;
  final cache = await _channel.invokeMethod<String>('cacheDir');
  if (cache == null) throw StateError('No cache directory');
  final file = File('$cache/updates/cellpi.apk');
  final partial = File('${file.path}.part');
  await file.parent.create(recursive: true);
  final client = HttpClient()..connectionTimeout = patience;
  try {
    final request = await client.getUrl(release.apk).timeout(patience);
    final response = await request.close().timeout(patience);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Download failed: ${response.statusCode}');
    }
    final total = response.contentLength;
    var received = 0;
    final sink = partial.openWrite();
    // addStream pauses the download while storage catches up; add would buffer it.
    await sink.addStream(
      response.timeout(patience).map((chunk) {
        received += chunk.length;
        onProgress(total > 0 ? received / total : null);
        return chunk;
      }),
    );
    // Only on success: a failed addStream has closed the file, and close would hide why.
    await sink.close();
    if (total >= 0 && received != total) {
      throw const HttpException('Download ended early');
    }
    await partial.rename(file.path);
  } finally {
    client.close(force: true);
    if (await partial.exists()) await partial.delete();
  }
  await _channel.invokeMethod<void>('install');
  return true;
}
