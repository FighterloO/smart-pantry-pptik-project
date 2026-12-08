import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menandai apakah onboarding (alur A: pertama kali membuka aplikasi) sudah selesai.
/// Dibaca sekali di `main()` sebelum router dibuat, lalu dipakai router sebagai
/// `refreshListenable` supaya pengalihan langsung berubah saat onboarding selesai.
class OnboardingGate extends ValueNotifier<bool> {
  OnboardingGate._(this._prefs, bool done) : super(done);

  static const prefsKey = 'onboarding.done';

  final SharedPreferences? _prefs;

  /// Bawaan "sudah selesai" agar test/widget yang tidak memanggil [load] tidak dialihkan.
  static OnboardingGate instance = OnboardingGate._(null, true);

  /// Panggil di `main()` sebelum `runApp`.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    instance = OnboardingGate._(prefs, prefs.getBool(prefsKey) ?? false);
  }

  /// Untuk test.
  @visibleForTesting
  static OnboardingGate forTest(SharedPreferences prefs) =>
      OnboardingGate._(prefs, prefs.getBool(prefsKey) ?? false);

  Future<void> complete() async {
    await _prefs?.setBool(prefsKey, true);
    value = true;
  }
}

/// Aturan pengalihan router: belum onboarding → `/onboarding`;
/// sudah onboarding tetapi membuka `/onboarding` → `/dapur`; selain itu tidak dialihkan.
String? onboardingRedirect({required bool done, required String location}) {
  final atOnboarding = location == '/onboarding';
  if (!done && !atOnboarding) return '/onboarding';
  if (done && atOnboarding) return '/beranda';
  return null;
}
