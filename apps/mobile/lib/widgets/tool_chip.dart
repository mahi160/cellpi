import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

class ToolChip extends StatelessWidget {
  const ToolChip({super.key, required this.item});
  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = colors.onSurfaceVariant;
    final icon = switch (item.tool?.status) {
      ToolStatus.running => SizedBox.square(
        dimension: 12,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: workingInk(colors),
          semanticsLabel: 'Running',
        ),
      ),
      ToolStatus.ok => Icon(
        Icons.check,
        size: 14,
        color: successInk(colors),
        semanticLabel: 'Done',
      ),
      ToolStatus.error => Icon(
        Icons.close,
        size: 14,
        color: colors.error,
        semanticLabel: 'Failed',
      ),
      null => Icon(Icons.build_outlined, size: 14, color: ink),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 16, child: Center(child: icon)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              item.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: monoFamily,
                fontSize: 12.5,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
