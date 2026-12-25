import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'task.dart';

void initializeConnectionService() {
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'cellpi_connection',
      channelName: 'CellPi connection',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWakeLock: true,
      autoRunOnBoot: true,
      autoRunOnMyPackageReplaced: true,
    ),
  );
}

Future<void> requestConnectionPermissions() async {
  final notifications =
      await FlutterForegroundTask.checkNotificationPermission();
  if (notifications != NotificationPermission.granted) {
    await FlutterForegroundTask.requestNotificationPermission();
  }
  if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
    await FlutterForegroundTask.requestIgnoreBatteryOptimization();
  }
}

Future<ServiceRequestResult> startService({bool refreshHosts = false}) async {
  if (await FlutterForegroundTask.isRunningService) {
    FlutterForegroundTask.sendDataToTask(
      refreshHosts ? reloadHosts : requestSnapshot,
    );
    return const ServiceRequestSuccess();
  }
  return FlutterForegroundTask.startService(
    serviceId: 47821,
    notificationTitle: 'CellPi',
    notificationText: 'Searching for hosts…',
    notificationButtons: const [
      NotificationButton(id: disconnectButton, text: 'Disconnect'),
    ],
    callback: startCellPiTask,
  );
}

Future<bool> refreshSavedHosts() async {
  if (!await FlutterForegroundTask.isRunningService) return false;
  FlutterForegroundTask.sendDataToTask(reloadHosts);
  return true;
}

Future<ServiceRequestResult> stopService() async {
  if (!await FlutterForegroundTask.isRunningService) {
    return const ServiceRequestSuccess();
  }
  return FlutterForegroundTask.stopService();
}
