import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final cases = <String, ChatItem>{
    'a reply': const ChatItem(id: 'a', role: ChatRole.assistant, text: 'Copyable reply', ts: 1),
    'a code block': const ChatItem(
      id: 'a',
      role: ChatRole.assistant,
      text: '```\nCopyable code\n```',
      ts: 1,
    ),
    'a prompt': const ChatItem(id: 'a', role: ChatRole.user, text: 'Copyable prompt', ts: 1),
  };

  for (final MapEntry(:key, :value) in cases.entries) {
    testWidgets('long press copies $key', (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          if (call.method == 'Clipboard.hasStrings') return {'value': false};
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final store = CellPiStore();
      addTearDown(store.dispose);
      for (final callback in FlutterForegroundTask.dataCallbacks.toList()) {
        callback({'type': 'connection', 'state': 'connected', 'host': 'mac'});
      }
      store.apply(
        SessionsMessage([
          const SessionSummary(
            id: 'session',
            pid: 1,
            cwd: '/work',
            project: 'project',
            tmux: null,
            model: null,
            status: SessionStatus.idle,
            lastLine: '',
            updatedAt: 0,
          ),
        ]),
      );
      await tester.pumpWidget(
        MaterialApp(home: ChatScreen(sessionId: 'session', store: store)),
      );
      await tester.pump();
      store.apply(HistoryMessage('session', [value], [], []));
      await tester.pumpAndSettle();

      final word = find.textContaining('Copyable', findRichText: true);
      await tester.longPressAt(tester.getTopLeft(word.last) + const Offset(12, 8));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(clipboard, contains('Copyable'));

      // The same while pi keeps working underneath the selection.
      clipboard = null;
      await tester.tapAt(const Offset(5, 300));
      await tester.pumpAndSettle();
      await tester.longPressAt(tester.getTopLeft(word.last) + const Offset(12, 8));
      await tester.pumpAndSettle();
      for (var step = 0; step < 5; step++) {
        store.apply(
          ItemMessage(
            'session',
            // The selected reply itself grows, then newer items arrive.
            step < 3 && value.role == ChatRole.assistant
                ? ChatItem(
                    id: 'a',
                    role: value.role,
                    text: value.text.startsWith('```')
                        ? value.text.replaceFirst('\n```', '${'\nline' * (step + 1) * 10}\n```')
                        : '${value.text}${'\n\nline' * (step + 1) * 10}',
                    ts: 1,
                  )
                : ChatItem(id: 'b', role: ChatRole.assistant, text: 'More ${'\n\nmore' * step * 10}', ts: 2),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget, reason: 'toolbar gone while streaming');
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(clipboard, contains('Copyable'));

      // Once copied, the held reply catches up.
      if (value.role == ChatRole.assistant) {
        tester.widget<ListView>(find.byType(ListView)).controller!.jumpTo(0);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('line', findRichText: true, skipOffstage: false),
          findsWidgets,
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
