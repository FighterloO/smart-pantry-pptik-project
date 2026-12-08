import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/database.dart';
import '../features/backup/backup_service.dart' show rescheduleReminders;
import '../services/notification_service.dart';
import '../services/settings_store.dart';
import 'router.dart';
import 'splash.dart';
import 'theme.dart';

class SmartPantryApp extends ConsumerStatefulWidget {
  const SmartPantryApp({super.key});

  @override
  ConsumerState<SmartPantryApp> createState() => _SmartPantryAppState();
}

class _SmartPantryAppState extends ConsumerState<SmartPantryApp> {
  @override
  void initState() {
    super.initState();
    // Jam pengingat yang dipakai saat menambah bahan / selesai belanja mengikuti pengaturan.
    ref.listenManual<AsyncValue<AppSettings>>(settingsProvider, (_, next) {
      final hour = next.valueOrNull?.reminderHour;
      if (hour != null) NotificationService.instance.reminderHour = hour;
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rescheduleReminders();
      // Dibuka dari pengingat saat aplikasi tertutup → langsung ke tab Resep.
      if (NotificationService.instance.launchPayload == 'resep') {
        NotificationService.instance.launchPayload = null;
        appRouter.go('/resep');
      }
    });
  }

  /// Jadwalkan ulang pengingat H-2 semua bahan aktif setiap aplikasi dibuka,
  /// supaya pengingat tetap ada setelah HP dinyalakan ulang atau data dipulihkan.
  Future<void> _rescheduleReminders() async {
    try {
      final settings = await ref.read(settingsProvider.future);
      await rescheduleReminders(
        ref.read(databaseProvider),
        hour: settings.reminderHour,
        schedule: NotificationService.instance.scheduleExpiry,
        cancel: NotificationService.instance.cancel,
      );
    } catch (e) {
      // Gagal menjadwalkan (mis. izin ditolak) tidak boleh menghentikan aplikasi.
      debugPrint('Jadwal ulang pengingat gagal: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SmartPantry',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      routerConfig: appRouter,
      builder: (context, child) =>
          SplashOverlay(child: child ?? const SizedBox.shrink()),
    );
  }
}
