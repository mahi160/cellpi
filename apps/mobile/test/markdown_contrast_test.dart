import 'package:cellpi/protocol/models.dart';
import 'package:cellpi/ui/theme.dart';
import 'package:cellpi/widgets/message_bubble.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const markdown = '''
# h1 word
#### h4 word
plain **strong** *emphasis* ~~struck~~ `inline` [link](https://example.com)

> quoted

- bullet

1. numbered

- [x] task

| Head | Other |
|------|-------|
| cell | value |

```dart
final code = 1;
```
''';

void main() {
  double ratio(Color a, Color b) {
    final (x, y) = (a.computeLuminance() + .05, b.computeLuminance() + .05);
    return x > y ? x / y : y / x;
  }

  for (final brightness in Brightness.values) {
    testWidgets('all markdown text is readable in ${brightness.name}', (tester) async {
      final theme = buildTheme(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: MessageBubble(
                item: ChatItem(id: 'a', role: ChatRole.assistant, text: markdown, ts: 0),
              ),
            ),
          ),
        ),
      );
      final fills = [theme.colorScheme.surfaceContainerLow, theme.colorScheme.surfaceContainer];
      final unreadable = <String>[];
      var spans = 0;
      void check(InlineSpan span, TextStyle inherited) {
        if (span is! TextSpan) return;
        final style = inherited.merge(span.style);
        if (span.text case final text? when text.trim().isNotEmpty) {
          spans++;
          for (final fill in fills) {
            // The background the span sits on: its own, else the bubble or block.
            final behind = Color.alphaBlend(style.backgroundColor ?? const Color(0x00000000), fill);
            final color = Color.alphaBlend(style.color ?? const Color(0xff000000), behind);
            if (ratio(color, behind) < 4.5) unreadable.add(text.trim());
          }
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          check(child, style);
        }
      }

      for (final text in tester.allRenderObjects.whereType<RenderParagraph>()) {
        check(text.text, const TextStyle());
      }
      for (final text in tester.allRenderObjects.whereType<RenderEditable>()) {
        check(text.text!, const TextStyle());
      }
      expect(spans, greaterThan(12));
      expect(unreadable.toSet(), isEmpty);
    });
  }
}
