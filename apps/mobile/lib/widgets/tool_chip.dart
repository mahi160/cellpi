import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

class ToolChip extends StatelessWidget {
  const ToolChip({super.key, required this.item});
  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fill = colors.surfaceContainer;
    final ink = readableOn(colors.onSurfaceVariant, fill);
    final icon = switch (item.tool?.status) {
      ToolStatus.running => const SizedBox.square(
        dimension: 12,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      ToolStatus.ok => Icon(Icons.check, size: 16, color: ink),
      ToolStatus.error => Icon(
        Icons.close,
        size: 16,
        color: readableOn(colors.error, fill),
      ),
      null => Icon(Icons.build_outlined, size: 16, color: ink),
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Chip(
        backgroundColor: fill,
        avatar: icon,
        label: Text(
          item.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            color: ink,
          ),
        ),
      ),
    );
  }
}
