import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('the chat says where it was cut off', (tester) async {
    mockTask(tester.binding.defaultBinaryMessenger);
    final store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    fromBroker(
      SessionsMessage([
        const SessionSummary(
          id: 'one',
          pid: 1,
          cwd: '/work',
          project: 'work',
          tmux: null,
          model: null,
          status: SessionStatus.idle,
          lastLine: '',
          updatedAt: 0,
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ChatScreen(sessionId: sid('one'), store: store),
      ),
    );
    await tester.pumpAndSettle();
    final earlier = find.text("Earlier items aren't shown.");
    final cut = find.text('Cut off here. The rest is on the computer.');
    ChatItem item(String id, {bool clipped = false}) => ChatItem(
      id: id,
      role: ChatRole.assistant,
      text: 'Answer $id',
      ts: 1,
      clipped: clipped,
    );
    fromBroker(HistoryMessage('one', [item('0')], [], []));
    await tester.pumpAndSettle();
    expect(earlier, findsNothing);
    expect(cut, findsNothing);

    fromBroker(ItemMessage('one', item('0', clipped: true)));
    await tester.pumpAndSettle();
    expect(cut, findsOneWidget);
    expect(earlier, findsNothing);

    // Item 0 is evicted, and the note sits above the new first item.
    for (var i = 1; i <= 50; i++) {
      fromBroker(ItemMessage('one', item('$i')));
    }
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      earlier,
      -500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(earlier, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
