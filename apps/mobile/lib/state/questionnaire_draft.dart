import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../protocol/input_limits.dart';
import '../protocol/models.dart';

typedef _StepDraft = ({QuestionOption? selection, TextEditingValue other});

class QuestionnaireDraft extends ChangeNotifier {
  QuestionnaireDraft(List<QuestionnaireItem> items, [String prompt = ''])
    : items = List.unmodifiable(items),
      _schema = _schemaFor(items, prompt),
      _steps = List.filled(
        items.length,
        const (selection: null, other: TextEditingValue()),
      ) {
    other.addListener(_otherChanged);
  }

  final List<QuestionnaireItem> items;
  final String _schema;
  final other = TextEditingController();
  final List<_StepDraft> _steps;
  int _step = 0;
  QuestionOption? _selection;

  int get step => _step;
  QuestionOption? get selection => _selection;
  QuestionnaireItem? get item => step < items.length ? items[step] : null;
  String? get limitError {
    final selection = _selection;
    return textLimitError(selection?.value ?? other.text.trim()) ??
        (selection == null ? null : textLimitError(selection.label));
  }

  bool get canAdvance =>
      item != null &&
      limitError == null &&
      (_selection != null ||
          (item?.allowOther == true && other.text.trim().isNotEmpty));

  static String _schemaFor(List<QuestionnaireItem> items, String prompt) =>
      jsonEncode([prompt, ...items.map((item) => item.toJson())]);

  bool matches(List<QuestionnaireItem> items, [String prompt = '']) =>
      _schema == _schemaFor(items, prompt);

  void _otherChanged() {
    // Cursor-only updates must not clear a selected option.
    if (other.text.isNotEmpty) _selection = null;
    notifyListeners();
  }

  void select(QuestionOption? option) {
    other.clear();
    _selection = option;
    notifyListeners();
  }

  void _saveStep() {
    _steps[step] = (selection: _selection, other: other.value);
  }

  void _moveTo(int index) {
    _saveStep();
    _step = index;
    final saved = _steps[step];
    _selection = saved.selection;
    other.removeListener(_otherChanged);
    other.value = saved.other;
    other.addListener(_otherChanged);
    notifyListeners();
  }

  void back() {
    if (step > 0) _moveTo(step - 1);
  }

  AnswerItems? advance() {
    if (!canAdvance) return null;
    if (step < items.length - 1) {
      _moveTo(step + 1);
      return null;
    }
    _saveStep();
    return AnswerItems([
      for (var i = 0; i < items.length; i++)
        AnswerSelection(
          id: items[i].id,
          value: _steps[i].selection?.value ?? _steps[i].other.text.trim(),
          label: _steps[i].selection?.label ?? _steps[i].other.text.trim(),
        ),
    ]);
  }

  @override
  void dispose() {
    other.dispose();
    super.dispose();
  }
}
