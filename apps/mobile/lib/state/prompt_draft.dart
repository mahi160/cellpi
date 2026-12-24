import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// What one session's composer holds: the typed text and its delivery state.
class PromptDraft {
  final text = TextEditingController();
  final images = ValueNotifier<List<Uint8List>>(const []);
  ({String id, String text, List<Uint8List> images, Timer timeout})? pending;
  String? error;

  bool get sending => pending != null;
}
