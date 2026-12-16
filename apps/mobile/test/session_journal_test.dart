import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/ui/session_journal.dart';
import 'package:flutter_test/flutter_test.dart';

SessionSummary session(
  String id,
  int updatedAt, {
  String? label,
  SessionStatus status = SessionStatus.idle,
}) => SessionSummary(
  id: id,
  pid: updatedAt,
  cwd: '/work/$id',
  project: id,
  tmux: label == null ? null : TmuxInfo(pane: '%$updatedAt', label: label),
  model: null,
  status: status,
  lastLine: '',
  updatedAt: updatedAt,
);

void main() {
  final sessions = [
    session('not-tmux', 8),
    session('ruby-root', 6, label: 'ruby:2 dev'),
    session('fluorine', 7, label: 'fluorine:2 dev'),
    session(
      'ruby-edit',
      3,
      label: 'ruby:5 wm-ruby-edit',
      status: SessionStatus.waiting,
    ),
    session(
      'ruby-server',
      5,
      label: 'ruby:7 wm-ruby-server',
      status: SessionStatus.working,
    ),
  ];

  test('tmux siblings share a heading and everything is newest first', () {
    final journal = sessionJournal(sessions);
    expect(journal.map((entry) => entry.workspace), [null, null, 'ruby']);
    expect(
      journal.map(
        (entry) => entry.sessions.map((session) => session.id).toList(),
      ),
      [
        ['not-tmux'],
        ['fluorine'],
        ['ruby-root', 'ruby-server', 'ruby-edit'],
      ],
    );
  });
}
