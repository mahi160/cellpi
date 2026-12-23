import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'task.dart';

void initializeConnectionService() {
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'fluorine_connection',
      channelName: 'Fluorine connection',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWakeLock: true,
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

Future<ServiceRequestResult> startService() async {
  if (await FlutterForegroundTask.isRunningService) {
    FlutterForegroundTask.sendDataToTask(requestSnapshot);
    return const ServiceRequestSuccess();
  }
  return FlutterForegroundTask.startService(
    serviceId: 47821,
    notificationTitle: 'Fluorine',
    notificationText: 'Searching for the Mac…',
    notificationButtons: const [
      NotificationButton(id: disconnectButton, text: 'Disconnect'),
    ],
    callback: startFluorineTask,
  );
}

Future<ServiceRequestResult> stopService() async {
  if (!await FlutterForegroundTask.isRunningService) {
    return const ServiceRequestSuccess();
  }
  return FlutterForegroundTask.stopService();
}
