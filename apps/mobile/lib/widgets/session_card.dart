import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

(String, Color) statusLabel(SessionStatus status, ColorScheme colors) => switch (status) {
  SessionStatus.idle => ('Idle', colors.onSurface),
  SessionStatus.working => ('Working', colors.primary),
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
    this.online = true,
  });
  final SessionSummary session;
  final VoidCallback onTap;
  final ValueListenable<DateTime> ageClock;
  final String? hostName;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final (label, color) = online
        ? statusLabel(session.status, colors)
        : ('Offline', colors.onSurfaceVariant);
    final identity = hostName ?? session.project;
    final initial = identity.trim().characters.firstOrNull?.toUpperCase() ?? 'π';
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (MediaQuery.textScalerOf(context).scale(15) < 25) Padding(
                padding: const EdgeInsets.only(top: 14, right: 12),
                child: ExcludeSemantics(
                  child: CircleAvatar(
                    radius: 19,
                    backgroundColor: colors.surfaceContainerHighest,
                    foregroundColor: colors.onSurface,
                    child: Text(initial, maxLines: 1, overflow: TextOverflow.clip),
                  ),
                ),
              ),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.outlineVariant.withAlpha(90)))),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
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
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder(
                    valueListenable: ageClock,
                    builder: (_, now, _) =>
                        Text(_age(session.updatedAt, now), style: muted),
                  ),
                ],
              ),
              Row(
                children: [
                  if (hostName case final host?) ...[
                    Flexible(child: Text(host, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ExcludeSemantics(child: Text(' · ', style: muted)),
                  ],
                  Expanded(
                    child: Text(
                      session.tmux?.label ?? 'No tmux',
                      style: muted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (modelLabel(session) case final model?)
                Text(model, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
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
                        style: muted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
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
