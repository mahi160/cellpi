import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../ui/theme.dart';

class AnswerSheetArea extends StatelessWidget {
  const AnswerSheetArea({super.key, required this.content, this.sheet});

  final Widget content;
  final Widget? sheet;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      return Column(
        children: [
          Expanded(child: content),
          if (sheet case final sheet?)
            ConstrainedBox(
              constraints: BoxConstraints(
                // Give the sheet priority when the keyboard leaves little room.
                maxHeight: max(height * 2 / 3, min(240.0, height)),
              ),
              child: sheet,
            ),
        ],
      );
    },
  );
}

class AnswerSheet extends StatelessWidget {
  const AnswerSheet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: warningInk(colors)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: child,
        ),
      ),
    );
  }
}
