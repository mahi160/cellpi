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
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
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
                const SizedBox(height: 8),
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
                if (hostName != null || session.tmux != null) ...[
                  const SizedBox(height: 8),
                  _meta(colors, meta),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _meta(ColorScheme colors, TextStyle? style) {
    Widget part(String text, [TextStyle? textStyle]) => Text(
      text,
      style: textStyle ?? style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final tmux = session.tmux?.label;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          if (hostName case final host?) ...[
            ConstrainedBox(
              // A long host name leaves room for the tmux label.
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * (tmux == null ? 1 : .4),
              ),
              child: part(
                host,
                style?.copyWith(
                  color: deviceInk(hostColor ?? 0, colors),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (tmux != null)
              ExcludeSemantics(child: Text(' · ', style: style)),
          ],
          if (tmux != null) Expanded(child: part(tmux)),
        ],
      ),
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
