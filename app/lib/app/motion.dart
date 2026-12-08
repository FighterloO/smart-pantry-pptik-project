import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Animasi kecil yang dipakai bersama. Semua menghormati pengaturan aksesibilitas
/// "hapus animasi" (MediaQuery.disableAnimations) dan tidak memakai Timer
/// (aman untuk widget test / pumpAndSettle).

bool _reduced(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Muncul dengan memudar + bergeser naik. [index] memberi jeda berurutan (stagger).
/// Hanya item awal (index < [animatedItems]) yang dianimasikan: item yang baru masuk
/// layar saat digulir langsung tampil, supaya tidak ada ruang kosong saat menggulir.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});

  static const animatedItems = 8;

  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    if (index >= animatedItems) return child;
    return _FadeSlideInAnim(index: index, child: child);
  }
}

class _FadeSlideInAnim extends StatefulWidget {
  const _FadeSlideInAnim({required this.child, required this.index});

  final Widget child;
  final int index;

  @override
  State<_FadeSlideInAnim> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<_FadeSlideInAnim>
    with SingleTickerProviderStateMixin {
  static const _base = 320;
  static const _step = 40;

  late final int _delay = widget.index * _step; // ms sebelum mulai
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _base + _delay),
  )..forward();
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(_delay / (_base + _delay), 1, curve: Curves.easeOutCubic),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduced(context)) return widget.child;
    return FadeTransition(
      opacity: _t,
      child: SlideTransition(
        position:
            Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(_t),
        child: widget.child,
      ),
    );
  }
}

/// Transisi halaman "fade through": memudar + sedikit membesar.
CustomTransitionPage<void> fadeThroughPage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      transitionsBuilder: (context, animation, secondary, child) {
        if (_reduced(context)) return child;
        final curved =
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );

/// Angka Rupiah yang "menghitung" dari nilai lama ke nilai baru.
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    required this.format,
    this.style,
  });

  final int value;
  final String Function(int) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (_reduced(context)) return Text(format(value), style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.toDouble()),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text(format(v.round()), style: style),
    );
  }
}

/// Muncul sekali dengan sedikit "memantul" (dipakai ilustrasi).
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (_reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutBack,
      builder: (_, t, c) => Opacity(
        opacity: t.clamp(0, 1).toDouble(),
        child: Transform.scale(scale: 0.8 + 0.2 * t, child: c),
      ),
      child: child,
    );
  }
}

/// Ilustrasi aplikasi (toples + kotak deteksi) untuk onboarding & halaman kosong.
class AppIllustration extends StatelessWidget {
  const AppIllustration({super.key, this.size = 140});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopIn(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.primary, const Color(0xFF17573A)],
          ),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.25),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(size * 0.06),
          child: Image.asset('assets/icon/icon_foreground.png'),
        ),
      ),
    );
  }
}

/// Ilustrasi dari beberapa emoji di atas lingkaran berwarna.
class EmojiIllustration extends StatelessWidget {
  const EmojiIllustration({
    super.key,
    required this.main,
    this.around = const [],
    required this.color,
    this.size = 140,
  });

  final String main;
  final List<String> around;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    const spots = [
      Alignment(-0.95, -0.55),
      Alignment(0.95, -0.7),
      Alignment(0.9, 0.75),
      Alignment(-0.85, 0.8),
    ];
    return PopIn(
      child: SizedBox(
        width: size * 1.35,
        height: size * 1.2,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.16),
              ),
            ),
            Text(main, style: TextStyle(fontSize: size * 0.5, height: 1.1)),
            for (var i = 0; i < around.length && i < spots.length; i++)
              Align(
                alignment: spots[i],
                child: Text(around[i],
                    style: TextStyle(fontSize: size * 0.22, height: 1.1)),
              ),
          ],
        ),
      ),
    );
  }
}
