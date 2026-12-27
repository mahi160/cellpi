import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// What one session's composer holds: the typed text and its delivery state.
class PromptDraft {
  final text = TextEditingController();
  final ValueNotifier<List<Uint8List>> images = _Images();
  ({String id, String typed, List<Uint8List> images, Timer timeout})? pending;
  String? error;

  /// The text a refusal is about; null when [error] outlives edits.
  String? refused;

  bool get sending => pending != null;

  void dispose() {
    text.dispose();
    images.dispose();
  }
}

class _Images extends ValueNotifier<List<Uint8List>> {
  _Images() : super(const []);
  bool _disposed = false;

  // A slow image pick can finish after an ended session's draft is released.
  @override
  set value(List<Uint8List> next) {
    if (!_disposed) super.value = next;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
