import 'dart:async';
import 'dart:io';

import 'package:nsd/nsd.dart';

/// Emits IPv4 and non-link-local IPv6 addresses of brokers advertising over Bonjour, then closes.
Stream<String> discoverBrokers({Duration window = const Duration(seconds: 5)}) {
  Discovery? discovery;
  Timer? timer;
  var done = false;
  final controller = StreamController<String>();

  Future<void> finish() async {
    if (done) return;
    done = true;
    timer?.cancel();
    final running = discovery;
    discovery = null;
    // A stalled native stop must not hold up reconnecting.
    if (running != null) unawaited(stopDiscovery(running).catchError((_) {}));
    await controller.close();
  }

  controller
    ..onListen = () async {
      timer = Timer(window, () => unawaited(finish()));
      try {
        final started = await startDiscovery('_cellpi._tcp');
        if (done) {
          await stopDiscovery(started);
          return;
        }
        discovery = started;
        started.addServiceListener((service, status) {
          if (status != ServiceStatus.found || done) return;
          for (final address
              in service.addresses ?? const <InternetAddress>[]) {
            if (address.type == InternetAddressType.IPv4 ||
                (address.type == InternetAddressType.IPv6 &&
                    !address.isLinkLocal)) {
              controller.add(address.address);
            }
          }
        });
      } catch (_) {
        await finish();
      }
    }
    ..onCancel = finish;
  return controller.stream;
}
