import 'package:fluorine/protocol/models.dart';
import 'package:fluorine/widgets/message_bubble.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('assistant text selects and code copies as plain multiline text', (tester) async {
    final clipboard = <String>[];
    final bus = tester.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        clipboard.add(value);
      }
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(SystemChannels.platform, null));
    Future<void> show(String text) => tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: Scaffold(body: MessageBubble(item: ChatItem(
        id: 'message', role: ChatRole.assistant, text: text, ts: 0,
      ))),
    ));
    const code = 'if (ready) {\n  print("done");\n}';
    await show('Check this first.\n\n```dart\n$code\n```');
    await tester.longPressAt(tester.getTopLeft(find.text('Check this first.')) + const Offset(12, 12));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(clipboard.single, 'Check');

    await tester.longPressAt(tester.getTopLeft(find.text(code)) + const Offset(8, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(clipboard, ['Check', code]);

    await show('The assistant added a final line.');
    expect(find.text('The assistant added a final line.'), findsOneWidget);
    expect(find.text(code), findsNothing);
  });

  testWidgets('labelled links disclose their destination without opening it', (tester) async {
    final copied = <String>[];
    final bus = tester.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        copied.add(value);
      }
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(SystemChannels.platform, null));
    const url = 'https://example.test/releases?ref=docs';
    const unsupported = 'file:///tmp/report.txt';
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MessageBubble(
      item: ChatItem(
        id: 'links', role: ChatRole.assistant, ts: 0,
        text: '[Release notes]($url)\n\n[Local report]($unsupported)',
      ),
    ))));
    Future<void> tapLink(String label) async {
      await tester.tapAt(tester.getTopLeft(find.text(label)) + const Offset(12, 12));
      await tester.pumpAndSettle();
    }

    await tapLink('Release notes');
    expect(find.text(url), findsOneWidget);
    expect(copied, isEmpty);
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, [url]);

    await tapLink('Local report');
    expect(find.text('Unsupported link'), findsOneWidget);
    expect(find.text(unsupported), findsOneWidget);
    expect(find.text('Copy link'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(copied, [url]);
  });
}
