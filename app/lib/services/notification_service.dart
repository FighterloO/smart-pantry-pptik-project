import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/expiry.dart';

/// Zona waktu IANA dari selisih jam HP terhadap UTC: WIB (+7), WITA (+8), WIT (+9).
/// Menggantikan plugin flutter_timezone (versi lamanya gagal dibangun di Gradle terbaru).
/// Selisih lain (HP di luar Indonesia) memakai Asia/Jakarta.
String indonesiaZoneFor(Duration offset) => switch (offset.inMinutes) {
      480 => 'Asia/Makassar',
      540 => 'Asia/Jayapura',
      _ => 'Asia/Jakarta',
    };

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

  /// [onTap] dipanggil saat pengguna mengetuk pengingat (aplikasi sedang berjalan
  /// atau dibuka dari pengingat). Payload pengingat H-2 = `resep`.
  Future<void> init({void Function(String? payload)? onTap}) async {
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(
          tz.getLocation(indonesiaZoneFor(DateTime.now().timeZoneOffset)));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    }
    try {
      await _plugin.initialize(
        const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        onDidReceiveNotificationResponse: (r) => onTap?.call(r.payload),
      );
      _ready = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        launchPayload = launch!.notificationResponse?.payload;
      }
    } catch (e) {
      debugPrint('Notifikasi tidak aktif: $e');
    }
  }

  /// Payload pengingat yang membuka aplikasi dari keadaan tertutup (null bila bukan).
  String? launchPayload;

  /// Android 13+: minta izin POST_NOTIFICATIONS (dipanggil saat onboarding).
  Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Jam pengingat pilihan pengguna (Atur → Pengingat). Diperbarui oleh SmartPantryApp
  /// setiap pengaturan berubah, sehingga pemanggil tidak perlu meneruskan jam sendiri.
  int reminderHour = 7;

  /// Jadwalkan pengingat H-2. Mengembalikan false bila waktunya sudah lewat.
  /// [hour] null = memakai [reminderHour].
  Future<bool> scheduleExpiry({
    required int id,
    required String itemName,
    required DateTime expiry,
    int? hour,
  }) async {
    if (!_ready) return false;
    final when =
        reminderTime(expiry, DateTime.now(), hour: hour ?? reminderHour);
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
