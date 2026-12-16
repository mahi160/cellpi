import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

(String, Color) statusLabel(
  SessionStatus status,
  FluorineTheme palette,
  ColorScheme colors,
) => switch (status) {
  SessionStatus.idle => ('Idle', colors.onSurface),
  SessionStatus.working => ('Working', colors.primary),
  SessionStatus.waiting => (
    'Needs you',
    themeColor(palette.warning, fallbackTheme.warning),
  ),
  SessionStatus.error => ('Error', colors.error),
};

class SessionCard extends StatelessWidget {
  const SessionCard({
    super.key,
    required this.session,
    required this.palette,
    required this.onTap,
  });
  final SessionSummary session;
  final FluorineTheme palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final (label, color) = statusLabel(session.status, palette, colors);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    session.project,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    session.tmux?.label ?? 'No tmux',
                    style: muted?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(_age(session.updatedAt), style: muted),
              ],
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: label,
                    style: TextStyle(
                      color: color,
                      fontWeight: session.status == SessionStatus.idle
                          ? FontWeight.w400
                          : FontWeight.w600,
                    ),
                  ),
                  if (session.lastLine.isNotEmpty)
                    TextSpan(text: '  ${session.lastLine}'),
                ],
              ),
              style: muted,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class SessionStatusChip extends StatelessWidget {
  const SessionStatusChip({
    super.key,
    required this.status,
    required this.palette,
  });
  final SessionStatus status;
  final FluorineTheme palette;

  @override
  Widget build(BuildContext context) {
    final (label, color) = statusLabel(
      status,
      palette,
      Theme.of(context).colorScheme,
    );
    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: color,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

String _age(int updatedAt) {
  final elapsed = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(updatedAt),
  );
  if (elapsed.inDays >= 1) return '${elapsed.inDays}d ago';
  if (elapsed.inHours >= 1) return '${elapsed.inHours}h ago';
  if (elapsed.inMinutes >= 1) return '${elapsed.inMinutes}m ago';
  return 'now';
}
