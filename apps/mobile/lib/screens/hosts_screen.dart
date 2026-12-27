import 'package:material_ui/material_ui.dart';

import '../connection/connector.dart';
import '../connection/local_flags.dart';
import '../connection/pairing_store.dart';
import '../connection/saved_hosts.dart';
import '../connection/service.dart';
import '../notifications/alerts.dart';
import '../state/store.dart';
import '../ui/theme.dart';
import 'pair_screen.dart';

enum _HostAction { rename, pair, remove }

/// Shown until a saved pairing's host has listed its sessions once.
String unpairedHint(BrokerState state) =>
    'Saved, not yet paired. ${switch (state) {
      BrokerState.retryingHandshake => 'The code may have expired: run /cellpi pair on this computer, then Re-pair.',
      BrokerState.outdated => 'Update pi-cellpi on this computer.',
      BrokerState.disconnected || BrokerState.notPaired => 'Tap Connect on the sessions screen to finish.',
      BrokerState.connecting => 'Connecting…',
      _ => 'Check that this computer is on and reachable, and pi is running.',
    }}';

class StorageNotice extends StatelessWidget {
  const StorageNotice({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Could not read saved hosts. The connection may still be using '
            'old pairings.',
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

class HostsScreen extends StatefulWidget {
  const HostsScreen({super.key, required this.store});

  final CellPiStore store;

  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> {
  late Future<(SavedHosts, Set<String>)> _hosts = _load();

  /// The hosts, and the revisions known to be paired.
  Future<(SavedHosts, Set<String>)> _load() async {
    final saved = await savedHosts.read();
    return (
      saved,
      {
        for (final host in saved.hosts)
          if (await isPairingConfirmed(host.pairingRevision))
            host.pairingRevision,
      },
    );
  }

  void _reload() {
    if (!mounted) return;
    final hosts = _load();
    setState(() {
      _hosts = hosts;
    });
  }

  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _scan([SavedHost? host]) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PairScreen(
        manageHost: true,
        host: host,
        onPaired: widget.store.markPaired,
      )),
    );
    // Even backing out can follow a saved pairing.
    _reload();
  }

  Future<void> _rename(SavedHost host) async {
    var name = host.name;
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename host'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 64,
          decoration: const InputDecoration(labelText: 'Host name'),
          onChanged: (value) => name = value,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, name), child: const Text('Save')),
        ],
      ),
    );
    if (newName == null || !mounted) return;
    try {
      await savedHosts.rename(host.id, newName);
      _reload();
      await refreshSavedHosts();
    } on SavedHostIssue catch (error) {
      _notice(error == SavedHostIssue.invalidName ? 'Enter a name for this host.' : 'Could not rename this host.');
    } catch (_) {
      _notice('Could not rename this host.');
    }
  }

  Future<void> _remove(SavedHost host) async {
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${host.name}?'),
        scrollable: true,
        content: const Text(
          'Forget this pairing on this phone. Other hosts stay connected.\n\n'
          'This does not revoke the phone on the computer. To do that, run '
          '/cellpi devices in pi there, then /cellpi revoke <name> for this '
          "phone's entry. Entries are named after the phone model, with a "
          'number added for repeats, such as Pixel-8-2.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await savedHosts.remove(host.id);
      // A stopped service never reports the removal.
      widget.store.removeHost(host.id, host.pairingRevision);
      _reload();
      if (!await refreshSavedHosts() && canShowAlerts) {
        await scopedAlerts.cancelHost(host.id, host.pairingRevision);
      }
    } catch (_) {
      _notice('Could not remove this host.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Hosts')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: FutureBuilder<(SavedHosts, Set<String>)>(
              future: _hosts,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return ListView(padding: const EdgeInsets.all(16), children: [
                    const Text('Could not load saved hosts.'),
                    Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _reload, child: const Text('Retry'))),
                  ]);
                }
                final loaded = snapshot.data;
                if (loaded == null) return const Center(child: CircularProgressIndicator());
                final ((:hosts, :damaged), confirmed) = loaded;
                return ListenableBuilder(
                  listenable: Listenable.merge([
                    widget.store.hostChanges,
                    widget.store.connectionChanges,
                    widget.store.storageFailed,
                  ]),
                  builder: (context, _) => ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      // A stopped service reports nothing, so read it here too.
                      if (widget.store.storageFailed.value || damaged.isNotEmpty)
                        StorageNotice(
                          onRetry: () {
                            widget.store.retryStorage();
                            _reload();
                          },
                        ),
                      if (hosts.isEmpty && damaged.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text('No hosts saved. Add a Mac or Linux machine to see its Pi sessions here.'),
                        ),
                      for (final host in hosts) ...[
                        _hostTile(host, confirmed),
                        const Divider(height: 1),
                      ],
                      const SizedBox(height: 20),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _scan,
                          icon: const Icon(Icons.add),
                          label: const Text('Add host'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _hostTile(SavedHost host, Set<String> confirmed) {
    final colors = Theme.of(context).colorScheme;
    final connection = widget.store.hosts[host.id];
    final status = connection?.revision == host.pairingRevision
        ? connection?.status
        : null;
    final state = host.needsPairing
        ? BrokerState.needsPairing
        : status?.state ??
              (widget.store.connection.state == BrokerState.disconnected
                  ? BrokerState.disconnected
                  : BrokerState.connecting);
    final paired = connection?.revision == host.pairingRevision
        ? connection!.paired
        : confirmed.contains(host.pairingRevision);
    final (text, color) = switch (state) {
      _
          when !paired &&
              state != BrokerState.connected &&
              state != BrokerState.needsPairing =>
        (unpairedHint(state), warningInk(colors)),
      BrokerState.connected => (
        switch (status?.host) {
          final endpoint? => 'Connected · $endpoint',
          null => 'Connected',
        },
        successInk(colors),
      ),
      BrokerState.connecting => ('Searching…', colors.onSurfaceVariant),
      BrokerState.retrying => ('Retrying connection…', warningInk(colors)),
      BrokerState.retryingHandshake => (
        'Pairing could not be confirmed. Run /cellpi pair again.',
        warningInk(colors),
      ),
      BrokerState.outdated => (
        'Update pi-cellpi on this computer',
        warningInk(colors),
      ),
      BrokerState.needsPairing => ('Pair again to connect', warningInk(colors)),
      BrokerState.notPaired || BrokerState.disconnected => ('Not connected', colors.onSurfaceVariant),
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
      title: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            color: deviceInk(host.color, colors),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(host.name)),
        ],
      ),
      subtitle: Text(text, style: TextStyle(color: color)),
      trailing: PopupMenuButton<_HostAction>(
        tooltip: 'Manage ${host.name}',
        onSelected: (action) async {
          switch (action) {
            case _HostAction.rename: await _rename(host);
            case _HostAction.pair: await _scan(host);
            case _HostAction.remove: await _remove(host);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: _HostAction.rename, child: Text('Rename')),
          const PopupMenuItem(value: _HostAction.pair, child: Text('Re-pair')),
          PopupMenuItem(value: _HostAction.remove, child: Text('Remove', style: TextStyle(color: colors.error))),
        ],
      ),
    );
  }
}
