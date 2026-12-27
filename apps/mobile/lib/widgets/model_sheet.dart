import 'package:material_ui/material_ui.dart';

import '../protocol/models.dart';
import '../state/store.dart';

/// Picks a session's model or thinking level; the header shows what Pi did with it.
Future<void> showModelSheet(
  BuildContext context,
  CellPiStore store,
  String sessionId,
) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String message) {
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  final choice = await showModalBottomSheet<({String? model, String? thinking})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _sheet(context, store, sessionId),
  );
  if (choice == null) return;
  // The sheet paused the chat's subscription: send once it has resubscribed, so a
  // refusal notice reaches it.
  await WidgetsBinding.instance.endOfFrame;
  if (store.sessionFor(sessionId) == null) {
    return say('This session has ended. Not sent.');
  }
  final sent = store.configure(
    sessionId,
    model: choice.model,
    thinking: choice.thinking,
    // A refusal notice is lost if the chat is closed or its history failed.
    onUnconfirmed: (current) => say(
      "Couldn't confirm the switch to ${choice.model}; "
      'this session is on ${current ?? 'no model'}.',
    ),
  );
  if (!sent) say('Not connected. Not sent.');
}

Widget _sheet(BuildContext context, CellPiStore store, String sessionId) {
  final session = store.sessionFor(sessionId);
  final models = store.modelsFor(sessionId);
  final levels =
      models.where((model) => model.ref == session?.model).firstOrNull?.levels ??
      const <String>[];
  final titles = Theme.of(context).textTheme.titleSmall;

  void pick({String? model, String? thinking}) =>
      Navigator.pop(context, (model: model, thinking: thinking));

  return ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.only(bottom: 16),
    children: [
      if (levels.length > 1) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('Thinking', style: titles),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Wrap(
            spacing: 8,
            children: [
              for (final level in levels)
                ChoiceChip(
                  label: Text(level),
                  selected: level == session?.thinking,
                  onSelected: (_) => pick(thinking: level),
                ),
            ],
          ),
        ),
      ],
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text('Model', style: titles),
      ),
      for (final ModelOption(:ref, :name) in models)
        ListTile(
          title: Text(name),
          subtitle: Text(ref),
          selected: ref == session?.model,
          trailing: ref == session?.model ? const Icon(Icons.check) : null,
          onTap: () => pick(model: ref),
        ),
    ],
  );
}
