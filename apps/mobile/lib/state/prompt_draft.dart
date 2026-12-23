import 'dart:async';

import 'package:flutter/widgets.dart';

/// What one session's composer holds: the typed text and its delivery state.
class PromptDraft {
  final text = TextEditingController();
  ({String id, String text, Timer timeout})? pending;
  String? error;

  bool get sending => pending != null;
}
