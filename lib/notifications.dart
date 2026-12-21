import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Uygulama açıkken yeni mesajda sistem bildirimi gösterir.
/// Uygulama kapalıyken push yoktur (Firebase kullanılmıyor).
/// Windows'ta destek yoksa sessizce geçilir.
class Notifications {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _nextId = 1;

  static Future<void> init() async {
    if (_ready) return;
    try {
      if (!Platform.isAndroid && !Platform.isIOS) return;
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  static Future<void> show(String title, String body) async {
    if (!_ready) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'tchat_messages',
          'Mesajlar',
          channelDescription: 'Yeni TChat mesajları',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );
      await _plugin.show(_nextId++, title, body, details);
    } catch (_) {}
  }
}
