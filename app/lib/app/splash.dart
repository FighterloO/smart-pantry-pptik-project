import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/reference_data.dart';
import 'mascots.dart';
import 'theme.dart';

/// Layar pembuka beranimasi di atas aplikasi. Melanjutkan splash bawaan Android
/// (latar hijau + ikon), lalu: ikon memantul naik, tulisan SmartPantry muncul,
/// maskot melompat masuk, titik-titik memuat. Hilang (memudar) setelah data
/// referensi siap dan animasi minimal selesai.
class SplashOverlay extends ConsumerStatefulWidget {
  const SplashOverlay({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends ConsumerState<SplashOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController _dots = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  bool _started = false;
  bool _visible = true;
  bool _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      _intro.value = 1;
    } else {
      _intro.forward();
      _dots.repeat();
    }
    _hideWhenReady(Duration(milliseconds: reduced ? 300 : 1900));
  }

  Future<void> _hideWhenReady(Duration minimum) async {
    final wait = Future<void>.delayed(minimum);
    try {
      await ref
          .read(referenceDataProvider.future)
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // data gagal/lama dimuat: halaman di bawah menampilkan keadaannya sendiri
    }
    await wait;
    if (mounted) setState(() => _visible = false);
  }

  @override
  void dispose() {
    _intro.dispose();
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      // Positioned.fill: tanpa ini Stack memberi batas longgar, sehingga
      // latar hijau hanya selebar isi kolom (layar tampak terpotong).
      if (!_gone)
        Positioned.fill(
            child: IgnorePointer(
          ignoring: !_visible,
          child: AnimatedOpacity(
            opacity: _visible ? 1 : 0,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOut,
            onEnd: () {
              _dots.stop();
              setState(() => _gone = true);
            },
            child: AnimatedScale(
              scale: _visible ? 1 : 1.12,
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOut,
              child: _SplashView(intro: _intro, dots: _dots),
            ),
          ),
        )),
    ]);
  }
}

class _SplashView extends StatelessWidget {
  const _SplashView({required this.intro, required this.dots});

  final AnimationController intro;
  final AnimationController dots;

  static Animation<double> _seg(AnimationController c, double a, double b,
          [Curve curve = Curves.easeOutCubic]) =>
      CurvedAnimation(parent: c, curve: Interval(a, b, curve: curve));

  @override
  Widget build(BuildContext context) {
    // ikon: membal (1 → 0,88 → 1,08 → 1) lalu naik sedikit
    final iconScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1, end: 0.88), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 0.88, end: 1.08), weight: 1.2),
      TweenSequenceItem(tween: Tween(begin: 1.08, end: 1), weight: 1),
    ]).animate(_seg(intro, 0, 0.4, Curves.easeInOut));
    final iconLift = _seg(intro, 0.15, 0.5);
    final word = _seg(intro, 0.35, 0.65);
    final mascots = _seg(intro, 0.5, 0.8, Curves.easeOutBack);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: AppColors.daun,
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              radius: 1.1,
              colors: [Color(0xFF2A8A5E), AppColors.daun],
            ),
          ),
          child: AnimatedBuilder(
            animation: intro,
            builder: (context, _) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.translate(
                  offset: Offset(0, 40 * (1 - iconLift.value)),
                  child: Transform.scale(
                    scale: iconScale.value,
                    child: Image.asset('assets/icon/icon_foreground.png',
                        width: 150, height: 150),
                  ),
                ),
                Opacity(
                  opacity: word.value,
                  child: Transform.translate(
                    offset: Offset(0, 16 * (1 - word.value)),
                    child: const Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: 'Smart',
                            style: TextStyle(fontWeight: FontWeight.w400)),
                        TextSpan(
                            text: 'Pantry',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                      ]),
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          letterSpacing: -0.5),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  height: 70,
                  child: mascots.value <= 0
                      ? null
                      : Opacity(
                          opacity: mascots.value.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, 24 * (1 - mascots.value)),
                            child: const MascotParade(kinds: [
                              Mascot.tomat,
                              Mascot.wortel,
                              Mascot.telur,
                              Mascot.cabai,
                            ], size: 48),
                          ),
                        ),
                ),
                const SizedBox(height: 24),
                _LoadingDots(dots: dots, opacity: word.value),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiga titik putih yang melompat bergantian.
class _LoadingDots extends StatelessWidget {
  const _LoadingDots({required this.dots, required this.opacity});

  final AnimationController dots;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: AnimatedBuilder(
        animation: dots,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(
                    0,
                    -6 *
                        math
                            .max(0.0,
                                math.sin((dots.value - i * 0.18) * 2 * math.pi))
                            .toDouble()),
                child: Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: const BoxDecoration(
                      color: Colors.white70, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
