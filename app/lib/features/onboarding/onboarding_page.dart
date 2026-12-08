import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion.dart';
import '../../services/notification_service.dart';
import 'onboarding_gate.dart';

/// Onboarding 3 layar (planning Bagian 3 alur A + use case UC03):
/// catat bahan → pengingat (minta izin notifikasi) → resep & belanja (ajakan pasang API key).
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, this.requestPermission, this.gate});

  /// Bawaan: `NotificationService.instance.requestPermission`. Bisa diganti di test.
  final Future<bool> Function()? requestPermission;

  /// Bawaan: `OnboardingGate.instance`. Bisa diganti di test.
  final OnboardingGate? gate;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pages = PageController();
  int _index = 0;

  /// null = belum ditanya, true/false = hasil permintaan izin.
  bool? _notifGranted;

  OnboardingGate get _gate => widget.gate ?? OnboardingGate.instance;

  static const _slides = [
    _Slide(
      icon: Icons.photo_camera_outlined,
      title: 'Catat bahan dengan foto',
      body:
          'Foto belanjaanmu, satu atau beberapa bahan sekaligus. SmartPantry menandai tiap bahan '
          'dan menghitung jumlahnya. Bisa juga diketik manual tanpa internet.',
    ),
    _Slide(
      icon: Icons.notifications_active_outlined,
      title: 'Diingatkan sebelum basi',
      body:
          'Bahan diurutkan dari yang paling dekat kedaluwarsa. Dua hari sebelumnya kamu '
          'mendapat pengingat beserta resep yang bisa memakainya.',
    ),
    _Slide(
      icon: Icons.menu_book_outlined,
      title: 'Masak dulu, baru belanja',
      body:
          'Resep disarankan dari bahan yang ada. Bahan yang kurang masuk daftar belanja '
          'lengkap dengan perkiraan harga pasar Jakarta.',
    ),
  ];

  bool get _isLast => _index == _slides.length - 1;

  Future<void> _askNotifications() async {
    final ask = widget.requestPermission ??
        NotificationService.instance.requestPermission;
    bool granted;
    try {
      granted = await ask();
    } catch (_) {
      granted = false;
    }
    if (mounted) setState(() => _notifGranted = granted);
  }

  Future<void> _finish({bool toSettings = false}) async {
    await _gate.complete();
    if (!mounted) return;
    context.go(toSettings ? '/atur' : '/beranda');
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _finish(),
                child: const Text('Lewati'),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => _SlideView(
                  slide: _slides[i],
                  footer: i == 1 ? _notifFooter(context) : null,
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _slides.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _index ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color:
                          i == _index ? scheme.primary : scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: _isLast
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                          onPressed: () => _finish(),
                          child: const Text('Mulai'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => _finish(toSettings: true),
                          child: const Text('Pasang API key untuk scan foto'),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Semua data tersimpan di HP ini. API key bisa dipasang nanti di tab Atur.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    )
                  : FilledButton(
                      onPressed: () => _pages.nextPage(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                      ),
                      child: const Text('Lanjut'),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notifFooter(BuildContext context) {
    final granted = _notifGranted;
    if (granted == true) {
      return const _Status(
        icon: Icons.check_circle,
        text: 'Notifikasi diizinkan. Pengingat H-2 aktif.',
      );
    }
    return Column(
      children: [
        OutlinedButton.icon(
          onPressed: _askNotifications,
          icon: const Icon(Icons.notifications_outlined),
          label: const Text('Izinkan notifikasi'),
        ),
        if (granted == false)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: _Status(
              icon: Icons.info_outline,
              text:
                  'Notifikasi belum diizinkan. Kamu tetap bisa melihat bahan yang hampir '
                  'basi di tab Dapur, atau mengizinkannya nanti di pengaturan Android.',
            ),
          ),
      ],
    );
  }
}

class _Slide {
  const _Slide({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide, this.footer});

  final _Slide slide;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget art = switch (slide.icon) {
      Icons.photo_camera_outlined => const AppIllustration(size: 150),
      Icons.notifications_active_outlined => const EmojiIllustration(
          main: '🔔',
          around: ['🥬', '⏰', '🍅', '🥚'],
          color: Color(0xFFE3A21A),
        ),
      _ => const EmojiIllustration(
          main: '🍳',
          around: ['📖', '🛒', '🥕', '🧄'],
          color: Color(0xFF2E8B57),
        ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            art,
            const SizedBox(height: 28),
            Text(
              slide.title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Text(
              slide.body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            if (footer != null) ...[
              const SizedBox(height: 24),
              footer!,
            ],
          ],
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 6),
        Flexible(child: Text(text, textAlign: TextAlign.center)),
      ],
    );
  }
}
