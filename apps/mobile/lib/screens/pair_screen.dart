import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../connection/pairing_store.dart';
import '../connection/service.dart';
import '../notifications/alerts.dart';
import '../protocol/models.dart';
import '../ui/theme.dart';
import 'sessions_screen.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.onPaired});
  static const route = '/pair';
  /// Runs once the new key is saved, before connecting with it.
  final VoidCallback onPaired;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _saving = false;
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
      if (foundCode) _notice('Not a fluorine code');
      return;
    }

    await _pair(payload);
  }

  Future<void> _pair(PairingPayload payload) async {
    if (_saving || !mounted) return;
    setState(() => _saving = true);
    try {
      await savePairing(payload);
      // A running service still holds the previous key.
      if (await stopService() is ServiceRequestSuccess) {
        await cancelAllAlerts();
        widget.onPaired();
        await requestConnectionPermissions();
        final started = await startService();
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
      }
      if (mounted) _notice('Could not start the connection.', retry: payload);
    } catch (_) {
      if (mounted) _notice('Could not complete pairing.', retry: payload);
    }
    if (mounted) setState(() => _saving = false);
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
        title: const Text('Pair with your Mac'),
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
                  const Text('Run this command in pi on your Mac:'),
                  const SizedBox(height: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: SelectableText(
                        '/fluorine pair',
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
