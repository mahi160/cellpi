import '../connection/host_session.dart';
import '../protocol/models.dart';

/// [needing] covers every host; the three sections only what [shown] allows.
typedef Inbox = ({
  List<SessionSummary> needing,
  List<SessionSummary> needRows,
  List<SessionSummary> working,
  List<SessionSummary> earlier,
});

/// A session with a question card is needing, but gets no row.
Inbox groupInbox(
  List<SessionSummary> sessions, {
  required Set<String> carded,
  required bool Function(SessionSummary) connected,
  required bool Function(SessionSummary) shown,
}) {
  final Inbox inbox = (needing: [], needRows: [], working: [], earlier: []);
  for (final session in sessions) {
    final waiting =
        connected(session) && session.status == SessionStatus.waiting;
    final card = carded.contains(session.id);
    if (card || waiting) inbox.needing.add(session);
    if (card || !shown(session)) continue;
    if (waiting) {
      inbox.needRows.add(session);
    } else if (connected(session) && session.status == SessionStatus.working) {
      inbox.working.add(session);
    } else {
      inbox.earlier.add(session);
    }
  }
  return inbox;
}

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
