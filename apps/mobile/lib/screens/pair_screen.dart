import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../connection/local_flags.dart';
import '../connection/pairing_store.dart';
import '../connection/saved_hosts.dart';
import '../connection/service.dart';
import '../connection/task.dart';
import '../notifications/alerts.dart';
import '../protocol/models.dart';
import '../ui/theme.dart';
import 'sessions_screen.dart';

const _repository = 'https://github.com/mahi160/cellpi';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.onPaired, this.manageHost = false, this.host});
  static const route = '/pair';
  /// Runs once the new key is saved, before connecting with it.
  final VoidCallback onPaired;
  final bool manageHost;
  final SavedHost? host;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  /// Null until the user chooses to scan: the camera is not touched before.
  MobileScannerController? _scanner;
  bool _saving = false;
  bool _pasting = false;
  bool _newcomer = false;
  PairingPayload? _savedPayload;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Not onResume: the permission dialog resumes too, and would ask forever.
    _lifecycle = AppLifecycleListener(onShow: _retryScanner);
    unawaited(_checkNewcomer());
  }

  Future<void> _checkNewcomer() async {
    try {
      final none = (await savedHosts.load()).isEmpty;
      if (mounted && none) setState(() => _newcomer = true);
    } catch (_) {
      // Pairing reports storage failures; the setup steps are only a hint.
    }
  }

  void _startScanner() => setState(() {
    _scanner = MobileScannerController(
      formats: const [BarcodeFormat.qrCode],
      detectionSpeed: DetectionSpeed.noDuplicates,
    );
  });

  void _retryScanner() {
    final scanner = _scanner;
    // Starting clears the error, so a second call cannot start a second time.
    if (scanner?.value.error != null) unawaited(scanner!.start());
  }

  Future<void> _detect(BarcodeCapture capture) async {
    // A scan must not pair underneath the paste dialog.
    if (_saving || _pasting || !mounted) return;
    var foundCode = false;
    PairingPayload? payload;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null) continue;
      foundCode = true;
      payload = parsePairingCode(value);
      if (payload != null) break;
    }
    if (payload == null) {
      if (foundCode) _notice('Not a CellPi pairing code');
      return;
    }

    await _pair(payload);
  }

  Future<void> _paste() async {
    var text = '';
    String? error;
    _pasting = true;
    final payload = await showDialog<PairingPayload>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Paste pairing code'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Run /cellpi pair text in pi and copy what it shows. '
                'The code works once, for 10 minutes.',
              ),
              const SizedBox(height: 12),
              // The code holds the pairing key: keep it away from the keyboard.
              TextField(
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autofillHints: null,
                decoration: InputDecoration(
                  labelText: 'Pairing code',
                  errorText: error,
                  errorMaxLines: 4,
                ),
                onChanged: (value) => text = value,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                // Terminal wrapping adds line breaks; no value has spaces.
                final payload = parsePairingCode(
                  text.replaceAll(RegExp(r'\s'), ''),
                );
                if (payload != null) {
                  Navigator.pop(context, payload);
                } else {
                  setDialogState(
                    () => error = 'Not a CellPi pairing code. Copy all of it.',
                  );
                }
              },
              child: const Text('Pair'),
            ),
          ],
        ),
      ),
    );
    _pasting = false;
    if (payload != null) await _pair(payload);
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _notice('Copied');
  }

  Widget _command(String command, {bool copyable = false}) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: SelectableText(
                command,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: contrastInk(accent),
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (copyable)
              IconButton(
                tooltip: 'Copy $command',
                color: contrastInk(accent),
                onPressed: () => unawaited(_copy(command)),
                icon: const Icon(Icons.copy),
              ),
          ],
        ),
      ),
    );
  }

  Widget _intro() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: _newcomer
        ? [
            const Text('First, set up your Mac or Linux computer. In a terminal:'),
            const SizedBox(height: 8),
            _command('pi install npm:pi-cellpi', copyable: true),
            const SizedBox(height: 12),
            const Text('Then, in pi:'),
            const SizedBox(height: 8),
            _command('/cellpi pair', copyable: true),
            const SizedBox(height: 8),
            const SelectableText(_repository),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => unawaited(_copy(_repository)),
                icon: const Icon(Icons.link),
                label: const Text('Copy link'),
              ),
            ),
          ]
        : [
            Text(switch (widget.host) {
              final host? => 'Run this command in Pi on ${host.name}. Scan its new code to replace only this pairing.',
              null => 'Run this command in Pi on the Mac or Linux host you want to add:',
            }),
            const SizedBox(height: 8),
            _command('/cellpi pair'),
            if (widget.host != null) ...[
              const SizedBox(height: 12),
              const Text(
                'Re-pairing may leave the old entry on that computer, and the '
                'new one then gets a number added, such as Pixel-8-2. To remove '
                'the old one, run /cellpi devices there, then '
                '/cellpi revoke <name>. Check the dates: another phone of the '
                'same model has a similar name.',
              ),
            ],
          ],
  );

  Future<void> _pair(PairingPayload payload) async {
    if (_saving || !mounted) return;
    setState(() => _saving = true);
    try {
      if (!identical(payload, _savedPayload)) {
        await _storePairing(payload);
        _savedPayload = payload;
      }
      // Adding or re-pairing a host is a deliberate connect.
      await setDisconnected(false);
      if (!mounted) return;
      widget.onPaired();
      if (widget.manageHost) {
        final running = await refreshSavedHosts();
        // The same code leaves the host as it was, so only retry it now.
        if (running) FlutterForegroundTask.sendDataToTask(retryHosts);
        if (widget.host case final host? when !running && canShowAlerts) {
          final replaced = (await savedHosts.load()).any(
            (saved) =>
                saved.id == host.id &&
                saved.pairingRevision != host.pairingRevision,
          );
          if (replaced) {
            await scopedAlerts.cancelHost(host.id, host.pairingRevision);
          }
        }
        // Disconnect, or removing the last host, stopped the service.
        if (!running) {
          if (widget.host == null && (await savedHosts.load()).length == 1) {
            await requestConnectionPermissions();
          }
          if (await startService() is! ServiceRequestSuccess) {
            // The pairing is saved, so Retry only connects.
            if (mounted) {
              _notice('Could not start the connection.', retry: payload);
            }
            return;
          }
        }
        if (!mounted) return;
        // A notification may have put a chat above this page: leave it there.
        final route = ModalRoute.of(context)!;
        if (route.isCurrent) {
          Navigator.pop(context, true);
        } else {
          Navigator.of(context).removeRoute(route, true);
        }
        return;
      }
      await requestConnectionPermissions();
      final started = await startService(refreshHosts: true);
      if (!mounted) return;
      if (started is ServiceRequestSuccess) {
        FlutterForegroundTask.sendDataToTask(retryHosts);
        unawaited(
          Navigator.pushNamedAndRemoveUntil<void>(
            context,
            SessionsScreen.route,
            (_) => false,
          ),
        );
        return;
      }
      _notice('Could not start the connection.', retry: payload);
    } on SavedHostIssue catch (issue) {
      if (mounted) {
        _notice(switch (issue) {
          SavedHostIssue.duplicate => 'This host is already saved.',
          SavedHostIssue.wrongHost => 'That code is for a different host.',
          _ => 'Could not complete pairing.',
        });
      }
    } catch (_) {
      if (mounted) _notice('Could not complete pairing.', retry: payload);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _storePairing(PairingPayload payload) async {
    if (!widget.manageHost) {
      await savePairing(payload);
    } else if (widget.host case final host?) {
      await savedHosts.repair(host.id, payload);
    } else {
      await savedHosts.add(payload);
    }
  }

  void _notice(String message, {PairingPayload? retry}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: retry == null
              ? null
              : SnackBarAction(
                  label: 'Retry',
                  onPressed: () => unawaited(_pair(retry)),
                ),
        ),
      );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_scanner?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Text(widget.host == null ? 'Add host' : 'Re-pair host'),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _intro(),
                  const SizedBox(height: 20),
                  if (_scanner case final scanner?)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ColoredBox(
                          color: theme.colorScheme.surfaceContainer,
                          child: MobileScanner(
                            controller: scanner,
                            onDetect: _detect,
                            errorBuilder: (context, error) => Center(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      error.errorCode ==
                                              MobileScannerErrorCode
                                                  .permissionDenied
                                          ? 'Allow camera access in Android settings, then come back.'
                                          : 'Camera unavailable.',
                                      textAlign: TextAlign.center,
                                    ),
                                    TextButton(
                                      onPressed: _retryScanner,
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _saving ? null : _startScanner,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan QR code'),
                    ),
                  const SizedBox(height: 12),
                  if (_saving) const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(
                    _saving
                        ? 'Pairing…'
                        : _scanner == null
                        ? 'The code works once, for 10 minutes.'
                        : 'Point the camera at the QR code shown in pi. '
                              'It works once, for 10 minutes.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : () => unawaited(_paste()),
                    icon: const Icon(Icons.content_paste),
                    label: const Text('Paste code'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return PopScope<void>(
      // Leaving halfway would save a key without connecting with it.
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) ScaffoldMessenger.of(context).hideCurrentSnackBar();
      },
      child: page,
    );
  }
}
