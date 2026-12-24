import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

(String, Color) statusLabel(SessionStatus status, ColorScheme colors) => switch (status) {
  SessionStatus.idle => ('Idle', colors.onSurfaceVariant),
  SessionStatus.working => ('Working', workingInk(colors)),
  SessionStatus.waiting => ('Needs you', warningInk(colors)),
  SessionStatus.error => ('Error', colors.error),
};

/// The model's id and thinking level, e.g. `claude-sonnet-5-6 · high`.
String? modelLabel(SessionSummary session) {
  final model = session.model;
  if (model == null) return null;
  final id = model.substring(model.lastIndexOf('/') + 1);
  return switch (session.thinking) {
    null => id,
    'off' => '$id · thinking off',
    final level => '$id · $level',
  };
}

class SessionCard extends StatelessWidget {
  const SessionCard({
    super.key,
    required this.session,
    required this.onTap,
    required this.ageClock,
    this.hostName,
    this.hostColor,
    this.online = true,
  });
  final SessionSummary session;
  final VoidCallback onTap;
  final ValueListenable<DateTime> ageClock;
  final String? hostName;
  final int? hostColor;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final meta = muted?.copyWith(fontFamily: monoFamily, fontSize: 12.5);
    final (label, color) = online
        ? statusLabel(session.status, colors)
        : ('Offline', colors.onSurfaceVariant);
    final model = modelLabel(session);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: color, width: 4),
              bottom: BorderSide(color: colors.outlineVariant),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 16, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        session.project,
                        style: theme.textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder(
                      valueListenable: ageClock,
                      builder: (_, now, _) =>
                          Text(_age(session.updatedAt, now), style: meta),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      label,
                      style: muted?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (session.lastLine.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          session.lastLine,
                          style: theme.textTheme.bodyMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                _meta(colors, meta, model),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Host and tmux take only what they need, so the model gets the rest.
  Widget _meta(ColorScheme colors, TextStyle? style, String? model) {
    Widget part(String text, [TextStyle? textStyle]) => Text(
      text,
      style: textStyle ?? style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final dot = ExcludeSemantics(child: Text(' · ', style: style));
    final tmux = part(session.tmux?.label ?? 'No tmux');
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Row(
          children: [
            if (hostName case final host?) ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * .25),
                child: part(
                  host,
                  style?.copyWith(
                    color: deviceInk(hostColor ?? 0, colors),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              dot,
            ],
            if (model == null)
              Expanded(child: tmux)
            else ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * .35),
                child: tmux,
              ),
              dot,
              Expanded(child: part(model)),
            ],
          ],
        );
      },
    );
  }
}

class SessionStatusChip extends StatelessWidget {
  const SessionStatusChip({super.key, required this.status});
  final SessionStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = statusLabel(status, Theme.of(context).colorScheme);
    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: color,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

String _age(int updatedAt, DateTime now) {
  final elapsed = now.difference(
    DateTime.fromMillisecondsSinceEpoch(updatedAt),
  );
  if (elapsed.inDays >= 1) return '${elapsed.inDays}d ago';
  if (elapsed.inHours >= 1) return '${elapsed.inHours}h ago';
  if (elapsed.inMinutes >= 1) return '${elapsed.inMinutes}m ago';
  return 'now';
}
