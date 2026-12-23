import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../connection/pairing_store.dart';
import '../connection/saved_hosts.dart';
import '../connection/service.dart';
import '../notifications/alerts.dart';
import '../protocol/models.dart';
import '../ui/theme.dart';
import 'sessions_screen.dart';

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
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _saving = false;
  PairingPayload? _savedPayload;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Not onResume: the permission dialog resumes too, and would ask forever.
    _lifecycle = AppLifecycleListener(onShow: _retryScanner);
  }

  void _retryScanner() {
    // Starting clears the error, so a second call cannot start a second time.
    if (_scanner.value.error != null) unawaited(_scanner.start());
  }

  Future<void> _detect(BarcodeCapture capture) async {
    if (_saving || !mounted) return;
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

  Future<void> _pair(PairingPayload payload) async {
    if (_saving || !mounted) return;
    setState(() => _saving = true);
    try {
      if (!identical(payload, _savedPayload)) {
        if (!await _save(payload)) return;
        _savedPayload = payload;
      }
      if (!mounted) return;
      widget.onPaired();
      if (widget.manageHost) {
        final running = await refreshSavedHosts();
        if (widget.host case final host? when !running && canShowAlerts) {
          await scopedAlerts.cancelHost(host.id, host.pairingRevision);
        }
        if (mounted) Navigator.pop(context, true);
        return;
      }
      await requestConnectionPermissions();
      final started = await startService(refreshHosts: true);
      if (!mounted) return;
      if (started is ServiceRequestSuccess) {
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

  Future<bool> _save(PairingPayload payload) async {
    try {
      await _storePairing(payload);
    } on SavedHostIssue catch (issue) {
      if (issue != SavedHostIssue.confirmLegacyIdentity || !mounted) rethrow;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirm this is the same host'),
          content: Text(
            'Use ${payload.name ?? payload.hosts.first} for the existing pairing?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return false;
      await _storePairing(payload, confirmLegacyIdentity: true);
    }
    return true;
  }

  Future<void> _storePairing(PairingPayload payload, {bool confirmLegacyIdentity = false}) async {
    if (!widget.manageHost) {
      await savePairing(payload, confirmLegacyIdentity: confirmLegacyIdentity);
    } else if (widget.host case final host?) {
      await savedHosts.repair(host.id, payload, confirmLegacyIdentity: confirmLegacyIdentity);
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
    unawaited(_scanner.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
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
                  Text(switch (widget.host) {
                    final host? => 'Run this command in Pi on ${host.name}. Scan its new code to replace only this pairing.',
                    null => 'Run this command in Pi on the Mac or Linux host you want to add:',
                  }),
                  const SizedBox(height: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: SelectableText(
                        '/cellpi pair',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: contrastInk(accent),
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: ColoredBox(
                        color: theme.colorScheme.surfaceContainer,
                        child: MobileScanner(
                          controller: _scanner,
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
                  ),
                  const SizedBox(height: 12),
                  if (_saving) const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(
                    _saving
                        ? 'Pairing…'
                        : 'Point the camera at the QR code shown in pi.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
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
