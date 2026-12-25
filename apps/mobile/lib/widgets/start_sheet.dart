import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../state/store.dart';

/// Picks a folder on a host and starts pi there; returns the new chat's ID.
Future<String?> showStartSheet(
  BuildContext context,
  CellPiStore store, {
  String? hostId,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _StartSheet(store: store, hostId: hostId),
);

class _StartSheet extends StatefulWidget {
  const _StartSheet({required this.store, this.hostId});
  final CellPiStore store;
  final String? hostId;

  @override
  State<_StartSheet> createState() => _StartSheetState();
}

class _StartSheetState extends State<_StartSheet> {
  CellPiStore get store => widget.store;
  final _query = TextEditingController();
  late String _host = store.startHosts.contains(widget.hostId)
      ? widget.hostId!
      : store.startHosts.first;
  Timer? _debounce;
  int _search = 0;
  List<String>? _folders;
  String? _error;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final search = ++_search;
    final folders = await store.folders(_host, _query.text);
    if (!mounted || search != _search) return;
    setState(() {
      _folders = folders ?? const [];
      _error = folders == null ? "Couldn't list folders on this host." : null;
    });
  }

  void _type(String _) {
    _debounce?.cancel();
    // The list on screen belongs to the old text, so Enter must not pick from it.
    setState(() {
      _search++;
      _folders = null;
    });
    _debounce = Timer(const Duration(milliseconds: 200), () => unawaited(_load()));
  }

  Future<void> _start(String path) async {
    if (_starting || path.isEmpty) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    final host = _host;
    var result = await store.startPi(host, path);
    if (!mounted) return;
    if (result.needsTrust) {
      final trusted = await _confirmTrust(host, path);
      if (!mounted) return;
      if (!trusted) {
        setState(() => _starting = false);
        return;
      }
      result = await store.startPi(host, path, trust: true);
      if (!mounted) return;
    }
    if (result.sessionId case final id?) {
      // The store already scoped it to this host.
      Navigator.pop(context, id);
      return;
    }
    setState(() {
      _starting = false;
      _error = result.error ?? 'Could not start pi.';
    });
  }

  Future<bool> _confirmTrust(String host, String path) async {
    final name = store.hosts[host]?.name ?? 'the computer';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Trust this folder?'),
        content: SingleChildScrollView(
          child: Text(
            '$path\n\npi will load this project\'s own settings and '
            'extensions, which can run any code on $name. Continue only if '
            'you know what is in it.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Trust and start'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _submit(String text) {
    final typed = text.trim();
    // A typed path means itself, not the closest match.
    final path = typed.startsWith('/') || typed.startsWith('~')
        ? typed
        : _folders?.firstOrNull ?? '';
    unawaited(_start(path));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folders = _folders;
    final choices = store.startHosts;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (choices.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final id in choices)
                      ChoiceChip(
                        label: Text(store.hosts[id]!.name),
                        selected: id == _host,
                        onSelected: _starting
                            ? null
                            : (_) {
                                _host = id;
                                _type('');
                              },
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _query,
                autofocus: true,
                enabled: !_starting,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.go,
                decoration: const InputDecoration(
                  labelText: 'Start pi in folder',
                  hintText: 'Search, or type a path',
                ),
                onChanged: _type,
                onSubmitted: _submit,
              ),
            ),
            if (_starting || folders == null) const LinearProgressIndicator(),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            Expanded(
              child: folders != null && folders.isEmpty && _error == null
                  ? const Center(child: Text('No matching folders'))
                  : ListView(
                      children: [
                        for (final folder in folders ?? const <String>[])
                          ListTile(
                            enabled: !_starting,
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(folder),
                            onTap: () => unawaited(_start(folder)),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
