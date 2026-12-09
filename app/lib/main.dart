import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'app/router.dart';
import 'features/onboarding/onboarding_gate.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');
  // Harus sebelum appRouter dipakai: router membaca status onboarding.
  await OnboardingGate.load();
  // Ketuk pengingat H-2 → tab Masak (planning Bagian 8, langkah notifikasi).
  await NotificationService.instance.init(onTap: (payload) {
    if (payload == 'resep') appRouter.go('/masak');
  });
  runApp(const ProviderScope(child: SmartPantryApp()));
}
