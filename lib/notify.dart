import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'log.dart';

final _plugin = FlutterLocalNotificationsPlugin();

/// Works in the app and in the background handler.
Future<void> initNotifications() => _plugin.initialize(
  settings: const InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    ),
  ),
);

Future<bool> askNotificationPermission() async {
  final android = _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  final ios = _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
  return await android?.requestNotificationsPermission() ??
      await ios?.requestPermissions(alert: true, sound: true) ??
      false;
}

Future<bool> hasNotificationPermission() async {
  final android = _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  final ios = _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
  return await android?.areNotificationsEnabled() ??
      (await ios?.checkPermissions())?.isEnabled ??
      false;
}

Future<void> notify(String title, String body) async {
  try {
    await _plugin.show(
      id: DateTime.now().millisecondsSinceEpoch % 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'events',
          'Route and geofence events',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  } catch (error) {
    FileLog.error('notification', error);
  }
}
