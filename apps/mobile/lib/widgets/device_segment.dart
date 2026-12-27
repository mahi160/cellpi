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
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: devices.length <= 3
              ? _row(context, fit: true)
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _row(context, fit: false),
                ),
        ),
      ),
    );
  }

  /// [fit] shares the width between the devices instead of sizing to names.
  Widget _row(BuildContext context, {required bool fit}) => Row(
    children: [
      _button(context, null, 'All', needing),
      for (final device in devices)
        if (fit)
          Expanded(child: _device(context, device))
        else
          _device(context, device),
    ],
  );

  Widget _device(BuildContext context, Device device) => _button(
    context,
    device.id,
    device.name,
    device.needing,
    color: device.color,
  );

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
    // Merged, or the button's own node never says it is selected.
    return MergeSemantics(
      child: Semantics(
        selected: active,
        child: TextButton(
          style:
              TextButton.styleFrom(
                backgroundColor: fill,
                foregroundColor: readableOn(
                  active ? colors.onSurface : colors.onSurfaceVariant,
                  fill,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ).copyWith(
                side: WidgetStateProperty.resolveWith(
                  (states) => cueSide(colors, states, selected: active),
                ),
              ),
          onPressed: () => onSelected(id),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // In a narrow segment the count goes under the name.
              final stacked =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(72);
              return Flex(
                direction: stacked ? Axis.vertical : Axis.horizontal,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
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
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (count > 0)
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: stacked ? 0 : 6,
                      ),
                      child: Text(
                        '$count',
                        semanticsLabel: count == 1
                            ? '1 needs you'
                            : '$count need you',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: readableOn(warningInk(colors), fill),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
