import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.cellpi/speech');

/// What the phone's speech dialog heard; null when the user cancelled (see MainActivity).
Future<String?> dictate() => _channel.invokeMethod<String>('listen');
