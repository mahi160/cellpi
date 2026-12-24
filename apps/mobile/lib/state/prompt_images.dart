import 'package:flutter/services.dart';

/// The most images one prompt carries.
const maxPromptImages = 4;

const _channel = MethodChannel('dev.cellpi/images');

/// Each returns JPEGs already scaled to the protocol's limits (see MainActivity).
Future<List<Uint8List>> pickImages() => _images('pick');
Future<List<Uint8List>> pasteImages() => _images('paste');
Future<List<Uint8List>> encodeImage(Uint8List bytes) => _images('encode', bytes);

Future<List<Uint8List>> _images(String method, [Object? argument]) async =>
    await _channel.invokeListMethod<Uint8List>(method, argument) ?? const [];
