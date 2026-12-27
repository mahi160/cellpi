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
  // The choice is one pairing: a replacement needs a fresh tap.
  late String? _host = widget.hostId ?? store.startHosts.firstOrNull;
  late String? _revision = store.hosts[_host]?.revision;
  late bool _wasAvailable = _available;
  late final _hosts = Listenable.merge([
    store.hostChanges,
    store.directoryChanges,
  ]);
  Timer? _debounce;
  int _search = 0;
  List<String>? _folders;
  String? _searchError;
  String? _startError;
  bool _starting = false;

  bool get _available =>
      store.startHosts.contains(_host) &&
      store.hosts[_host]?.revision == _revision;

  @override
  void initState() {
    super.initState();
    _hosts.addListener(_hostsChanged);
    _wasAvailable = _available;
    unawaited(_load());
  }

  @override
  void dispose() {
    _hosts.removeListener(_hostsChanged);
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _hostsChanged() {
    final available = _available;
    final changed = available != _wasAvailable;
    _wasAvailable = available;
    setState(() {
      if (!changed) return;
      _debounce?.cancel();
      _search++;
      _folders = null;
      _searchError = null;
    });
    if (changed) unawaited(_load());
  }

  Future<void> _load() async {
    final search = ++_search;
    final host = _host;
    if (host == null || !_available) return;
    // The broker drops longer requests with an error the store can't match.
    if (_query.text.length > 512) {
      setState(() {
        _folders = const [];
        _searchError = _query.text.trim().length > 4096
            ? 'Too long: a path can be at most 4,096 characters.'
            : 'Search is limited to 512 characters. A full path starting '
                  'with / or ~ can still be started with Go.';
      });
      return;
    }
    final folders = await store.folders(host, _query.text);
    if (!mounted || search != _search) return;
    setState(() {
      _folders = folders ?? const [];
      _searchError = folders == null
          ? "Couldn't list folders on this host."
          : null;
    });
  }

  void _type(String _) {
    _debounce?.cancel();
    // The list on screen belongs to the old text, so Enter must not pick from it.
    setState(() {
      _search++;
      _folders = null;
      _searchError = null;
      _startError = null;
    });
    if (_query.text.length > 512) {
      unawaited(_load());
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 200), () => unawaited(_load()));
  }

  Future<void> _start(String path) async {
    final host = _host;
    if (_starting || host == null || !_available) return;
    if (path.isEmpty || path.length > 4096) return;
    _debounce?.cancel();
    _search++;
    setState(() {
      _starting = true;
      _startError = null;
    });
    var result = await store.startPi(host, path);
    if (!mounted) return;
    if (result.needsTrust) {
      final trusted = await _confirmTrust(host, path);
      if (!mounted) return;
      if (!trusted) {
        _stopped(null);
        return;
      }
      if (!_available) {
        _stopped('The computer changed while confirming. Nothing was started.');
        return;
      }
      result = await store.startPi(host, path, trust: true);
      if (!mounted) return;
    }
    if (result.sessionId case final id?) {
      // The store already scoped it to this host.
      // A notification may have put a chat above this sheet: leave it there.
      final route = ModalRoute.of(context)!;
      if (route.isCurrent) {
        Navigator.pop(context, id);
      } else {
        Navigator.of(context).removeRoute(route);
      }
      return;
    }
    _stopped(result.error ?? 'Could not start pi.');
  }

  void _stopped(String? error) {
    setState(() {
      _starting = false;
      _startError = error;
    });
    // Submitting dropped the search that was still out.
    if (_folders == null) unawaited(_load());
  }

  Future<bool> _confirmTrust(String host, String path) async {
    final name = store.hosts[host]?.name ?? 'the computer';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Trust this folder?'),
        content: Text(
          '$path\n\npi will load this project\'s own settings and '
          'extensions, which can run any code on $name. Continue only if '
          'you know what is in it.',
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
    final available = _available;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        // One scroll view: large text and the keyboard leave no room to pin.
        child: ListView(
          children: [
            // Shown for a single choice too, to name where pi will start.
            if (choices.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final id in choices)
                      ChoiceChip(
                        label: Text(store.hosts[id]!.name),
                        selected: id == _host && available,
                        onSelected: _starting
                            ? null
                            : (_) {
                                _host = id;
                                _revision = store.hosts[id]!.revision;
                                _wasAvailable = true;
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
            if (_starting || (available && folders == null))
              const LinearProgressIndicator(),
            if (!available && !_starting)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    choices.isEmpty
                        ? 'No computer can start pi right now.'
                        : 'Choose a computer to start pi on.',
                  ),
                ),
              ),
            for (final error in [_startError, _searchError].nonNulls)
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
            if (folders != null &&
                folders.isEmpty &&
                _startError == null &&
                _searchError == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No matching folders')),
              ),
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
    );
  }
}
