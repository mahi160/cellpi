import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../ui/theme.dart';

class MessageBubble extends StatefulWidget {
  const MessageBubble({super.key, required this.item});
  final ChatItem item;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  // Redrawing a growing reply would drop the selection, so it holds still meanwhile.
  late ChatItem _shown = widget.item;
  bool _selected = false;

  void _selection(bool selected) {
    if (selected != _selected) setState(() => _selected = selected);
  }

  Future<void> _showLink(BuildContext context, String href) async {
    final uri = Uri.tryParse(href);
    final canCopy = uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
    final copy = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(canCopy ? 'Link destination' : 'Unsupported link'),
        content: Text(href, textDirection: TextDirection.ltr),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close'),
          ),
          if (canCopy)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Copy link'),
            ),
        ],
      ),
    );
    if (copy == true) await Clipboard.setData(ClipboardData(text: href));
  }

  @override
  Widget build(BuildContext context) {
    if (!_selected) _shown = widget.item;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) _selection(false);
      },
      child: _bubble(context, _shown),
    );
  }

  // Every part is set: the renderer's defaults come from another library's light theme.
  MarkdownStyleSheet _markdownStyle(ThemeData theme, Color fill) {
    final colors = theme.colorScheme;
    final body = theme.textTheme.bodyLarge!.copyWith(color: colors.onSurface, height: 1.5);
    final small = theme.textTheme.bodyMedium!.copyWith(
      color: colors.onSurface,
      fontSize: 14,
    );
    TextStyle heading(TextStyle? style) => style!.copyWith(color: colors.onSurface);
    final block = BoxDecoration(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: colors.outlineVariant),
    );
    final line = BorderSide(color: colors.outlineVariant);
    return MarkdownStyleSheet(
      p: body,
      blockSpacing: 14,
      h1: heading(theme.textTheme.headlineSmall),
      h2: heading(theme.textTheme.titleLarge),
      h3: heading(theme.textTheme.titleMedium),
      h4: heading(theme.textTheme.titleSmall),
      h5: heading(theme.textTheme.titleSmall),
      h6: heading(theme.textTheme.titleSmall),
      img: body,
      listBullet: body,
      checkbox: body.copyWith(color: readableOn(colors.primary, fill)),
      blockquote: body,
      blockquoteDecoration: block,
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      a: TextStyle(color: readableOn(colors.primary, fill)),
      code: TextStyle(
        fontFamily: monoFamily,
        fontSize: 13,
        color: readableOn(colors.onSurface, colors.surfaceContainer),
        backgroundColor: colors.surfaceContainer,
      ),
      codeblockPadding: const EdgeInsets.all(10),
      codeblockDecoration: block,
      tableHead: small.copyWith(fontWeight: FontWeight.w600),
      tableBody: small,
      tableBorder: TableBorder.all(color: colors.outlineVariant),
      // Wide tables scroll sideways rather than squashing their columns.
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      tableScrollbarThumbVisibility: true,
      horizontalRuleDecoration: BoxDecoration(border: Border(top: line)),
    );
  }

  Widget _bubble(BuildContext context, ChatItem item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (item.role == ChatRole.notice) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          item.text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }
    if (item.role == ChatRole.user) {
      final fill = colors.surfaceContainer;
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            border: Border(
              left: BorderSide(color: workingInk(colors), width: 3),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: SizedBox(
              width: double.infinity,
              child: SelectableText(
                item.text,
                onSelectionChanged: (selection, _) =>
                    _selection(!selection.isCollapsed),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: readableOn(colors.onSurface, fill),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: MarkdownBody(
        data: item.text,
        selectable: true,
        onSelectionChanged: (_, selection, _) =>
            _selection(!selection.isCollapsed),
        contextMenuBuilder: (_, state) =>
            AdaptiveTextSelectionToolbar.editableText(editableTextState: state),
        onTapLink: (_, href, _) {
          if (href != null) _showLink(context, href);
        },
        styleSheet: _markdownStyle(theme, colors.surface),
        imageBuilder: (_, title, alt) => Text(alt ?? title ?? 'Image'),
      ),
    );
  }
}
