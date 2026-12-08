import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartpantry/features/onboarding/onboarding_gate.dart';
import 'package:smartpantry/features/onboarding/onboarding_page.dart';

void main() {
  group('onboardingRedirect', () {
    test('belum onboarding: semua halaman dialihkan ke /onboarding', () {
      expect(
          onboardingRedirect(done: false, location: '/dapur'), '/onboarding');
      expect(onboardingRedirect(done: false, location: '/resep/sayur_sop'),
          '/onboarding');
      expect(onboardingRedirect(done: false, location: '/onboarding'), isNull);
    });

    test('sudah onboarding: /onboarding dialihkan ke /beranda, lainnya tetap',
        () {
      expect(
          onboardingRedirect(done: true, location: '/onboarding'), '/beranda');
      expect(onboardingRedirect(done: true, location: '/belanja'), isNull);
    });
  });

  group('OnboardingPage', () {
    late SharedPreferences prefs;
    late OnboardingGate gate;
    late int permissionAsked;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      gate = OnboardingGate.forTest(prefs);
      permissionAsked = 0;
    });

    Future<void> pump(WidgetTester tester, {bool grant = true}) async {
      final router = GoRouter(
        initialLocation: '/onboarding',
        routes: [
          GoRoute(
            path: '/onboarding',
            builder: (_, __) => OnboardingPage(
              gate: gate,
              requestPermission: () async {
                permissionAsked++;
                return grant;
              },
            ),
          ),
          GoRoute(path: '/beranda', builder: (_, __) => const Text('DAPUR')),
          GoRoute(path: '/atur', builder: (_, __) => const Text('ATUR')),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'alur lengkap: izinkan notifikasi lalu Mulai → selesai & ke Dapur',
        (tester) async {
      expect(gate.value, isFalse);
      await pump(tester);
      expect(find.text('Catat bahan dengan foto'), findsOneWidget);

      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Izinkan notifikasi'));
      await tester.pumpAndSettle();
      expect(permissionAsked, 1);
      expect(find.textContaining('Pengingat H-2 aktif'), findsOneWidget);

      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mulai'));
      await tester.pumpAndSettle();

      expect(find.text('DAPUR'), findsOneWidget);
      expect(gate.value, isTrue);
      expect(prefs.getBool(OnboardingGate.prefsKey), isTrue);
    });

    testWidgets(
        'izin ditolak: tampil penjelasan, onboarding tetap bisa diselesaikan',
        (tester) async {
      await pump(tester, grant: false);
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Izinkan notifikasi'));
      await tester.pumpAndSettle();
      expect(find.textContaining('belum diizinkan'), findsOneWidget);
    });

    testWidgets('Lewati langsung menyelesaikan; tombol API key membuka Atur',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pasang API key untuk scan foto'));
      await tester.pumpAndSettle();
      expect(find.text('ATUR'), findsOneWidget);
      expect(gate.value, isTrue);
    });

    testWidgets('Lewati di halaman pertama', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Lewati'));
      await tester.pumpAndSettle();
      expect(find.text('DAPUR'), findsOneWidget);
      expect(prefs.getBool(OnboardingGate.prefsKey), isTrue);
    });
  });
}
