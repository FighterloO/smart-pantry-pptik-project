import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Maskot makanan kartun (vektor, digambar dengan kode — tanpa file aset).
/// Terus "hidup": bergoyang pelan, bernapas, dan berkedip; saat muncul dan saat
/// diketuk melompat beberapa kali. Menghormati "hapus animasi" dan diam di widget test.
enum Mascot { tomat, telur, wortel, toples, cabai }

class FoodMascot extends StatefulWidget {
  const FoodMascot(
    this.kind, {
    super.key,
    this.size = 64,
    this.phase = 0,
    this.cycles = 3,
  });

  final Mascot kind;
  final double size;

  /// Geser fase (0..1) supaya beberapa maskot tidak serempak.
  final double phase;

  /// Berapa kali melompat saat muncul / diketuk.
  final int cycles;

  /// Animasi idle berulang. Mati di `flutter test` (pumpAndSettle tidak selesai
  /// bila ada animasi tanpa akhir).
  static bool loop =
      kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<FoodMascot> createState() => _FoodMascotState();
}

class _FoodMascotState extends State<FoodMascot> with TickerProviderStateMixin {
  static const _hopMs = 900; // ms per lompatan

  /// Lompatan besar (muncul / ketuk), berhingga.
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _hopMs * widget.cycles),
  );

  /// Gerak idle tanpa henti: napas + goyang + kedip. Panjang siklus sedikit
  /// berbeda per maskot supaya tidak serempak.
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 2600 + (widget.phase * 900).round()),
  );

  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduced) {
      _hop.stop();
      _idle.stop();
      return;
    }
    if (!_hop.isAnimating && _hop.value == 0) _hop.forward();
    if (FoodMascot.loop && !_idle.isAnimating) {
      _idle.value = widget.phase % 1.0;
      _idle.repeat();
    }
  }

  @override
  void dispose() {
    _hop.dispose();
    _idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return GestureDetector(
      onTap: _reduced ? null : () => _hop.forward(from: 0),
      child: RepaintBoundary(
        child: SizedBox(
          width: s,
          height: s,
          child: AnimatedBuilder(
            animation: Listenable.merge([_hop, _idle]),
            builder: (_, __) {
              // lompatan besar: amplitudo memudar di akhir
              final v = _hop.value;
              final hopping = _hop.isAnimating;
              final t = (v * widget.cycles + widget.phase) % 1.0;
              final env = !hopping ? 0.0 : (v < 0.85 ? 1.0 : (1 - v) / 0.15);
              final bigHop = math.sin(t * math.pi).abs() * env;
              final bigSquash = math.cos(t * 2 * math.pi) * 0.05 * env;

              // idle: napas (squash kecil), lompat kecil, goyang kiri-kanan
              final idleOn = _idle.isAnimating;
              final i = _idle.value * 2 * math.pi;
              final breathe = idleOn ? math.sin(i * 2) * 0.025 : 0.0;
              final bob = idleOn ? math.max(0.0, math.sin(i * 2)) * 0.04 : 0.0;
              final sway = idleOn ? math.sin(i) * 0.06 : 0.0; // radian (±3,4°)
              // kedip sekali per siklus idle, dan sesekali saat melompat
              final blink =
                  (idleOn && _idle.value > 0.62 && _idle.value < 0.67) ||
                      (hopping && t > 0.55 && t < 0.68);

              final squash = bigSquash + breathe;
              return Transform.translate(
                offset: Offset(0, -(bigHop * 0.12 + bob) * s),
                child: Transform.rotate(
                  angle: sway * (1 - env),
                  alignment: Alignment.bottomCenter,
                  child: Transform(
                    alignment: Alignment.bottomCenter,
                    transform:
                        Matrix4.diagonal3Values(1 + squash, 1 - squash, 1),
                    child: CustomPaint(
                      painter: _MascotPainter(widget.kind, blink: blink),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Barisan maskot yang memantul bergantian (header, halaman kosong).
class MascotParade extends StatelessWidget {
  const MascotParade({
    super.key,
    this.kinds = const [Mascot.wortel, Mascot.tomat, Mascot.telur],
    this.size = 56,
  });

  final List<Mascot> kinds;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < kinds.length; i++)
          FoodMascot(kinds[i],
              size: i == kinds.length ~/ 2 ? size * 1.25 : size,
              phase: i * 0.33,
              cycles: 4),
      ],
    );
  }
}

class _MascotPainter extends CustomPainter {
  _MascotPainter(this.kind, {required this.blink});

  final Mascot kind;
  final bool blink;

  static const _ink = Color(0xFF3A2620);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    // bayangan di tanah
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(s * 0.5, s * 0.95), width: s * 0.5, height: s * 0.07),
      Paint()..color = Colors.black.withValues(alpha: 0.10),
    );
    switch (kind) {
      case Mascot.tomat:
        _tomat(canvas, s);
      case Mascot.telur:
        _telur(canvas, s);
      case Mascot.wortel:
        _wortel(canvas, s);
      case Mascot.toples:
        _toples(canvas, s);
      case Mascot.cabai:
        _cabai(canvas, s);
    }
  }

  // ---- bagian wajah

  void _face(Canvas c, double s, Offset center, double scale,
      {Color cheek = const Color(0xFFFF8A8A)}) {
    final eyeDx = s * 0.1 * scale;
    final eyeR = s * 0.038 * scale;
    final ink = Paint()..color = _ink;
    for (final dx in [-eyeDx, eyeDx]) {
      final e = center.translate(dx, 0);
      if (blink) {
        c.drawLine(
            e.translate(-eyeR, 0),
            e.translate(eyeR, 0),
            Paint()
              ..color = _ink
              ..strokeWidth = s * 0.022 * scale
              ..strokeCap = StrokeCap.round);
      } else {
        c.drawCircle(e, eyeR, ink);
        c.drawCircle(e.translate(-eyeR * 0.35, -eyeR * 0.35), eyeR * 0.35,
            Paint()..color = Colors.white);
      }
    }
    final cheekPaint = Paint()..color = cheek.withValues(alpha: 0.55);
    for (final dx in [-eyeDx * 1.75, eyeDx * 1.75]) {
      c.drawOval(
          Rect.fromCenter(
              center: center.translate(dx, s * 0.06 * scale),
              width: s * 0.09 * scale,
              height: s * 0.055 * scale),
          cheekPaint);
    }
    final mouth = Rect.fromCenter(
        center: center.translate(0, s * 0.045 * scale),
        width: s * 0.11 * scale,
        height: s * 0.08 * scale);
    c.drawArc(
        mouth,
        0.15 * math.pi,
        0.7 * math.pi,
        false,
        Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.022 * scale
          ..strokeCap = StrokeCap.round);
  }

  void _shine(Canvas c, Rect r) =>
      c.drawOval(r, Paint()..color = Colors.white.withValues(alpha: 0.38));

  // ---- karakter

  void _tomat(Canvas c, double s) {
    final center = Offset(s * 0.5, s * 0.58);
    c.drawCircle(center, s * 0.34, Paint()..color = const Color(0xFFE8453C));
    c.drawCircle(center.translate(s * 0.05, s * 0.06), s * 0.28,
        Paint()..color = const Color(0xFFD13A31).withValues(alpha: 0.35));
    _shine(
        c,
        Rect.fromCenter(
            center: Offset(s * 0.34, s * 0.44),
            width: s * 0.12,
            height: s * 0.07));
    final leaf = Paint()..color = const Color(0xFF3FA34D);
    for (var i = 0; i < 5; i++) {
      final a = -math.pi / 2 + (i - 2) * 0.55;
      c.save();
      c.translate(s * 0.5, s * 0.27);
      c.rotate(a + math.pi / 2);
      c.drawOval(
          Rect.fromCenter(
              center: Offset(0, -s * 0.06), width: s * 0.07, height: s * 0.14),
          leaf);
      c.restore();
    }
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(s * 0.5, s * 0.2),
                width: s * 0.04,
                height: s * 0.1),
            Radius.circular(s * 0.02)),
        leaf);
    _face(c, s, Offset(s * 0.5, s * 0.6), 1.0);
  }

  void _telur(Canvas c, double s) {
    final path = Path()
      ..moveTo(s * 0.5, s * 0.16)
      ..cubicTo(s * 0.78, s * 0.16, s * 0.84, s * 0.62, s * 0.8, s * 0.72)
      ..cubicTo(s * 0.74, s * 0.92, s * 0.26, s * 0.92, s * 0.2, s * 0.72)
      ..cubicTo(s * 0.16, s * 0.62, s * 0.22, s * 0.16, s * 0.5, s * 0.16)
      ..close();
    c.drawPath(path, Paint()..color = const Color(0xFFFFF3D9));
    c.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFE6CC9A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.02);
    _shine(
        c,
        Rect.fromCenter(
            center: Offset(s * 0.36, s * 0.36),
            width: s * 0.09,
            height: s * 0.14));
    _face(c, s, Offset(s * 0.5, s * 0.6), 0.95);
  }

  void _wortel(Canvas c, double s) {
    final leaf = Paint()..color = const Color(0xFF3FA34D);
    for (final a in [-0.45, 0.0, 0.45]) {
      c.save();
      c.translate(s * 0.5, s * 0.24);
      c.rotate(a);
      c.drawOval(
          Rect.fromCenter(
              center: Offset(0, -s * 0.08), width: s * 0.08, height: s * 0.18),
          leaf);
      c.restore();
    }
    final body = Path()
      ..moveTo(s * 0.3, s * 0.3)
      ..quadraticBezierTo(s * 0.5, s * 0.18, s * 0.7, s * 0.3)
      ..quadraticBezierTo(s * 0.66, s * 0.62, s * 0.52, s * 0.9)
      ..quadraticBezierTo(s * 0.5, s * 0.93, s * 0.48, s * 0.9)
      ..quadraticBezierTo(s * 0.34, s * 0.62, s * 0.3, s * 0.3)
      ..close();
    c.drawPath(body, Paint()..color = const Color(0xFFF2892B));
    final line = Paint()
      ..color = const Color(0xFFC96612)
      ..strokeWidth = s * 0.018
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(s * 0.36, s * 0.62), Offset(s * 0.44, s * 0.6), line);
    c.drawLine(Offset(s * 0.56, s * 0.72), Offset(s * 0.62, s * 0.7), line);
    _shine(
        c,
        Rect.fromCenter(
            center: Offset(s * 0.4, s * 0.34),
            width: s * 0.08,
            height: s * 0.05));
    _face(c, s, Offset(s * 0.5, s * 0.42), 0.85);
  }

  void _toples(Canvas c, double s) {
    final glass = RRect.fromRectAndRadius(
        Rect.fromLTRB(s * 0.2, s * 0.3, s * 0.8, s * 0.9),
        Radius.circular(s * 0.14));
    c.drawRRect(glass, Paint()..color = const Color(0xFFDDF1F5));
    // isi toples: bawang & cabai
    c.save();
    c.clipRRect(glass);
    c.drawRect(Rect.fromLTRB(s * 0.2, s * 0.66, s * 0.8, s * 0.9),
        Paint()..color = const Color(0xFFF6C34C));
    for (final p in [
      (0.32, 0.7, const Color(0xFFE8453C)),
      (0.5, 0.74, const Color(0xFF3FA34D)),
      (0.67, 0.7, const Color(0xFFB0567E)),
    ]) {
      c.drawCircle(
          Offset(s * p.$1, s * p.$2), s * 0.075, Paint()..color = p.$3);
    }
    c.restore();
    c.drawRRect(
        glass,
        Paint()
          ..color = const Color(0xFF9CCAD4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.025);
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(s * 0.24, s * 0.18, s * 0.76, s * 0.32),
            Radius.circular(s * 0.05)),
        Paint()..color = const Color(0xFF1E6B47));
    _shine(c, Rect.fromLTWH(s * 0.27, s * 0.36, s * 0.07, s * 0.2));
    _face(c, s, Offset(s * 0.5, s * 0.47), 0.9);
  }

  void _cabai(Canvas c, double s) {
    final body = Path()
      ..moveTo(s * 0.36, s * 0.3)
      ..quadraticBezierTo(s * 0.62, s * 0.24, s * 0.68, s * 0.42)
      ..quadraticBezierTo(s * 0.74, s * 0.72, s * 0.5, s * 0.92)
      ..quadraticBezierTo(s * 0.56, s * 0.66, s * 0.36, s * 0.52)
      ..quadraticBezierTo(s * 0.26, s * 0.4, s * 0.36, s * 0.3)
      ..close();
    c.drawPath(body, Paint()..color = const Color(0xFFD7262E));
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(s * 0.42, s * 0.16, s * 0.06, s * 0.16),
            Radius.circular(s * 0.03)),
        Paint()..color = const Color(0xFF3FA34D));
    _shine(
        c,
        Rect.fromCenter(
            center: Offset(s * 0.44, s * 0.36),
            width: s * 0.1,
            height: s * 0.05));
    _face(c, s, Offset(s * 0.52, s * 0.44), 0.8);
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.kind != kind || old.blink != blink;
}

/// Logo kecil di pojok kiri atas: ikon aplikasi + nama.
class AppLogoTitle extends StatelessWidget {
  const AppLogoTitle({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(11),
        ),
        padding: const EdgeInsets.all(2),
        child: Image.asset('assets/icon/icon_foreground.png'),
      ),
      const SizedBox(width: 10),
      Text.rich(
        TextSpan(children: [
          const TextSpan(
              text: 'Smart', style: TextStyle(fontWeight: FontWeight.w500)),
          TextSpan(
              text: 'Pantry',
              style: TextStyle(
                  fontWeight: FontWeight.w900, color: scheme.primary)),
        ]),
        style: const TextStyle(fontSize: 22, letterSpacing: -0.3),
      ),
    ]);
  }
}
