import 'package:material_ui/material_ui.dart';

import '../ui/theme.dart';

typedef Device = ({String id, String name, int color, int needing});

/// Filters the inbox by host; counts keep the hidden ones from going unnoticed.
class DeviceSegment extends StatelessWidget {
  const DeviceSegment({
    super.key,
    required this.devices,
    required this.needing,
    required this.selected,
    required this.onSelected,
  });
  final List<Device> devices;
  final int needing;

  /// A device's id; null for All.
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(3),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth - 6),
              child: IntrinsicWidth(
                child: Row(
                  children: [
                    Expanded(child: _button(context, null, 'All', needing)),
                    for (final device in devices)
                      Expanded(
                        child: _button(
                          context,
                          device.id,
                          device.name,
                          device.needing,
                          color: device.color,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context,
    String? id,
    String name,
    int count, {
    int? color,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = id == selected;
    final fill = active
        ? colors.surfaceContainerHighest
        : colors.surfaceContainer;
    return Semantics(
      selected: active,
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: readableOn(
            active ? colors.onSurface : colors.onSurfaceVariant,
            fill,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
          ),
        ),
        onPressed: () => onSelected(id),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (color != null) ...[
              Container(
                width: 8,
                height: 8,
                color: readableOn(deviceInk(color, colors), fill),
              ),
              const SizedBox(width: 6),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Text(
                '$count',
                semanticsLabel: count == 1 ? '1 needs you' : '$count need you',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: readableOn(warningInk(colors), fill),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
