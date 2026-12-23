import '../connection/host_session.dart';
import '../protocol/models.dart';

typedef JournalEntry = ({String? workspace, List<SessionSummary> sessions});

final _tmuxLabel = RegExp(r'^([^:]+):\d+ ');

List<JournalEntry> sessionJournal(List<SessionSummary> sessions) {
  final workspaceById = <String, (String?, String)>{};
  final workspaceCounts = <(String?, String), int>{};
  for (final session in sessions) {
    final label = session.tmux?.label;
    final workspace = label == null ? null : _tmuxLabel.firstMatch(label)?[1];
    if (workspace != null) {
      final group = (splitSessionId(session.id)?.hostId, workspace);
      workspaceById[session.id] = group;
      workspaceCounts.update(group, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  final entries = <JournalEntry>[];
  final groups = <(String?, String), List<SessionSummary>>{};
  for (final session in _newestFirst(sessions)) {
    final workspace = workspaceById[session.id];
    if (workspace == null || workspaceCounts[workspace] == 1) {
      entries.add((workspace: null, sessions: [session]));
      continue;
    }
    groups
        .putIfAbsent(workspace, () {
          final members = <SessionSummary>[];
          entries.add((workspace: workspace.$2, sessions: members));
          return members;
        })
        .add(session);
  }
  return entries;
}

Iterable<SessionSummary> _newestFirst(List<SessionSummary> sessions) {
  for (var i = 1; i < sessions.length; i++) {
    if (sessions[i - 1].updatedAt < sessions[i].updatedAt) {
      final ranked = sessions.indexed.toList()
        ..sort((a, b) {
          final newest = b.$2.updatedAt.compareTo(a.$2.updatedAt);
          return newest == 0 ? a.$1.compareTo(b.$1) : newest;
        });
      return ranked.map((entry) => entry.$2);
    }
  }
  return sessions;
}
