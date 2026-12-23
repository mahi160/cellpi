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
      final fill = colors.primaryContainer;
      return Align(
        alignment: Alignment.centerRight,
        child: FractionallySizedBox(
          widthFactor: .86,
          alignment: Alignment.centerRight,
          child: Align(
            alignment: Alignment.centerRight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(14),
                  topRight: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                  bottomRight: Radius.circular(4),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: SelectableText(
                  item.text,
                  onSelectionChanged: (selection, _) =>
                      _selection(!selection.isCollapsed),
                  style: TextStyle(color: readableOn(colors.onPrimaryContainer, fill)),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final fill = colors.surfaceContainerLow;
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(14),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
            styleSheet: MarkdownStyleSheet(
              p: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurface,
                height: 1.5,
              ),
              h1: theme.textTheme.headlineSmall?.copyWith(color: colors.onSurface),
              h2: theme.textTheme.titleLarge?.copyWith(color: colors.onSurface),
              h3: theme.textTheme.titleMedium?.copyWith(color: colors.onSurface),
              listBullet: TextStyle(color: colors.onSurface),
              blockquote: TextStyle(color: colors.onSurface),
              a: TextStyle(color: readableOn(colors.primary, fill)),
              code: TextStyle(
                fontFamily: 'monospace',
                color: readableOn(colors.onSurface, colors.surfaceContainer),
              ),
              codeblockDecoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            imageBuilder: (_, title, alt) => Text(alt ?? title ?? 'Image'),
          ),
        ),
      ),
    );
  }
}
