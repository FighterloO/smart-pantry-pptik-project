import 'package:flutter/material.dart';

import '../core/expiry.dart';

/// Palet SmartPantry (lihat Bagian 4 dokumen planning).
class AppColors {
  static const daun = Color(0xFF1E6B47); // primer, status Aman
  static const kunyit = Color(0xFFB57F0A); // Segera (2-3 hari)
  static const cabai = Color(0xFFC2392A); // Kritis / lewat
  static const santan = Color(0xFFF7F8F4); // latar terang
  static const arang = Color(0xFF18221C); // teks utama

  static Color forStatus(ExpiryStatus s) => switch (s) {
        ExpiryStatus.aman => daun,
        ExpiryStatus.segera => kunyit,
        ExpiryStatus.kritis => cabai,
        ExpiryStatus.lewat => cabai,
      };
}

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.daun,
    brightness: brightness,
  );
  final isLight = brightness == Brightness.light;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: isLight ? AppColors.santan : scheme.surface,
    // TODO(ADY): bundel font Plus Jakarta Sans di assets/fonts (jangan unduh saat runtime).
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
  );
}
