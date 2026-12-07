import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/expiry.dart';

/// Pengingat H-2 dengan notifikasi lokal terjadwal (tanpa server, tanpa internet).
class NotificationService {
  NotificationService._();

  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const _channel = AndroidNotificationDetails(
    'expiry_h2',
    'Pengingat kedaluwarsa',
    channelDescription: 'Bahan yang akan kedaluwarsa dalam 2 hari',
    importance: Importance.high,
    priority: Priority.high,
  );

  Future<void> init() async {
    try {
      tzdata.initializeTimeZones();
      final name = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    }
    try {
      await _plugin.initialize(
        const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Notifikasi tidak aktif: $e');
    }
  }

  /// Android 13+: minta izin POST_NOTIFICATIONS (dipanggil saat onboarding).
  Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Jadwalkan pengingat H-2. Mengembalikan false bila waktunya sudah lewat.
  Future<bool> scheduleExpiry({
    required int id,
    required String itemName,
    required DateTime expiry,
    int hour = 7,
  }) async {
    if (!_ready) return false;
    final when = reminderTime(expiry, DateTime.now(), hour: hour);
    if (when == null) return false;
    await _plugin.zonedSchedule(
      id,
      '$itemName kedaluwarsa 2 hari lagi',
      'Lihat resep yang bisa memakainya sebelum terbuang.',
      tz.TZDateTime.from(when, tz.local),
      const NotificationDetails(android: _channel),
      // inexact: tidak butuh izin SCHEDULE_EXACT_ALARM
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'resep',
    );
    return true;
  }

  Future<void> cancel(int id) async {
    if (_ready) await _plugin.cancel(id);
  }
}
