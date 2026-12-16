import '../protocol/models.dart';

typedef JournalEntry = ({String? workspace, List<SessionSummary> sessions});

final _tmuxLabel = RegExp(r'^([^:]+):\d+ ');

List<JournalEntry> sessionJournal(List<SessionSummary> sessions) {
  final workspaceById = <String, String>{};
  final workspaceCounts = <String, int>{};
  for (final session in sessions) {
    final label = session.tmux?.label;
    final workspace = label == null ? null : _tmuxLabel.firstMatch(label)?[1];
    if (workspace != null) {
      workspaceById[session.id] = workspace;
      workspaceCounts.update(
        workspace,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
  }

  final ordered = [...sessions]
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final entries = <JournalEntry>[];
  final groups = <String, List<SessionSummary>>{};
  for (final session in ordered) {
    final workspace = workspaceById[session.id];
    if (workspace == null || workspaceCounts[workspace] == 1) {
      entries.add((workspace: null, sessions: [session]));
      continue;
    }
    groups
        .putIfAbsent(workspace, () {
          final members = <SessionSummary>[];
          entries.add((workspace: workspace, sessions: members));
          return members;
        })
        .add(session);
  }
  return entries;
}
