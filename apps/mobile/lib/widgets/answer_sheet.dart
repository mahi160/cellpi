import 'dart:math';

import 'package:material_ui/material_ui.dart';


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

class AnswerSheet extends StatefulWidget {
  const AnswerSheet({super.key, required this.child, required this.onDismiss});
  final Widget child;
  final VoidCallback onDismiss;

  @override
  State<AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<AnswerSheet> {
  double _pulled = 0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      elevation: 8,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The header's button does the same for assistive technology.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onVerticalDragStart: (_) => _pulled = 0,
              onVerticalDragUpdate: (details) => _pulled += details.delta.dy,
              onVerticalDragEnd: (_) {
                if (_pulled > 8) widget.onDismiss();
              },
              child: SizedBox(
                height: 28,
                child: Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.outline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
