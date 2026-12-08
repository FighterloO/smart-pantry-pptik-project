import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Ikon vektor kartun untuk bahan yang tidak punya emoji (rempah, bumbu botol,
/// tahu/tempe, dll). Digambar dengan kode, gayanya sama dengan maskot.
enum _Shape {
  root,
  nut,
  seeds,
  leaf,
  leaves,
  stalk,
  bottle,
  heap,
  block,
  tempe,
  pod,
  pear,
  disc
}

const _art = <String, (_Shape, Color)>{
  // rimpang
  'kunyit': (_Shape.root, Color(0xFFE8891A)),
  'jahe': (_Shape.root, Color(0xFFD9B27C)),
  'lengkuas': (_Shape.root, Color(0xFFF0D2B8)),
  // biji & kacang
  'kemiri': (_Shape.nut, Color(0xFFF1E3C4)),
  'ketumbar': (_Shape.seeds, Color(0xFFC79A5B)),
  'merica': (_Shape.seeds, Color(0xFF4A3A2E)),
  // daun
  'daun_salam': (_Shape.leaf, Color(0xFF4F7A3A)),
  'kemangi': (_Shape.leaves, Color(0xFF59B044)),
  'daun_jeruk': (_Shape.leaves, Color(0xFF2F7D3B)),
  'seledri': (_Shape.leaves, Color(0xFF6BBF59)),
  // batang
  'serai': (_Shape.stalk, Color(0xFFB9D58A)),
  'daun_bawang': (_Shape.stalk, Color(0xFF4CAF50)),
  // botol
  'kecap_manis': (_Shape.bottle, Color(0xFF3B2418)),
  'kecap_asin': (_Shape.bottle, Color(0xFF5A3A22)),
  'saus_tiram': (_Shape.bottle, Color(0xFF6E4630)),
  'saus_sambal': (_Shape.bottle, Color(0xFFD23A2A)),
  'minyak_goreng': (_Shape.bottle, Color(0xFFF2C230)),
  // bubuk / taburan
  'gula_pasir': (_Shape.heap, Color(0xFFFAFAF7)),
  'kaldu_bubuk': (_Shape.heap, Color(0xFFF0B43C)),
  'tepung_terigu': (_Shape.heap, Color(0xFFF6F1E6)),
  'tepung_beras': (_Shape.heap, Color(0xFFFFFFFF)),
  'bawang_goreng': (_Shape.heap, Color(0xFFB66A2C)),
  'asam_jawa': (_Shape.heap, Color(0xFF6B3A22)),
  // balok
  'tahu': (_Shape.block, Color(0xFFF6E7B8)),
  'terasi': (_Shape.block, Color(0xFF5E3B2A)),
  'tempe': (_Shape.tempe, Color(0xFFF3EAD2)),
  'gula_merah': (_Shape.disc, Color(0xFF8B4A22)),
  // sayur
  'buncis': (_Shape.pod, Color(0xFF5DAE3E)),
  'kacang_panjang': (_Shape.pod, Color(0xFF3E9A3A)),
  'labu_siam': (_Shape.pear, Color(0xFFA9D46E)),
};

bool hasIngredientArt(String? catalogId) =>
    catalogId != null && _art.containsKey(catalogId);

/// Gambar bahan [catalogId] sebesar [size] (persegi). Kosong bila tidak ada.
class IngredientArt extends StatelessWidget {
  const IngredientArt(this.catalogId, {super.key, this.size = 24});

  final String catalogId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final a = _art[catalogId];
    if (a == null) return SizedBox.square(dimension: size);
    return CustomPaint(
      size: Size.square(size),
      painter: _ArtPainter(a.$1, a.$2, longPod: catalogId == 'kacang_panjang'),
    );
  }
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.shape, this.color, {this.longPod = false});

  final _Shape shape;
  final Color color;
  final bool longPod;

  static const _ink = Color(0xFF3A2620);

  Color _dark(double t) => Color.lerp(color, Colors.black, t)!;
  Color _light(double t) => Color.lerp(color, Colors.white, t)!;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.save();
    canvas.scale(s / 100);
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeJoin = StrokeJoin.round
      ..color = _ink.withValues(alpha: 0.8);
    final fill = Paint()..color = color;
    final shine = Paint()..color = Colors.white.withValues(alpha: 0.55);

    switch (shape) {
      case _Shape.root:
        // rimpang: badan miring + dua tunas + garis ruas
        final body = Path()
          ..addRRect(RRect.fromRectAndRadius(
              const Rect.fromLTWH(14, 42, 64, 30), const Radius.circular(15)));
        final knob1 = Path()
          ..addRRect(RRect.fromRectAndRadius(
              const Rect.fromLTWH(52, 22, 20, 34), const Radius.circular(10)));
        final knob2 = Path()
          ..addRRect(RRect.fromRectAndRadius(
              const Rect.fromLTWH(24, 28, 18, 26), const Radius.circular(9)));
        final knob3 = Path()..addOval(const Rect.fromLTWH(66, 52, 22, 20));
        final all = Path.combine(
            PathOperation.union,
            Path.combine(PathOperation.union, body, knob1),
            Path.combine(PathOperation.union, knob2, knob3));
        canvas.save();
        canvas.translate(50, 50);
        canvas.rotate(-0.18);
        canvas.translate(-50, -50);
        canvas.drawPath(all, fill);
        canvas.drawPath(all, outline);
        final ring = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..color = _dark(0.3);
        for (final x in [30.0, 46.0, 62.0]) {
          canvas.drawArc(
              Rect.fromLTWH(x - 4, 46, 8, 22), -1.2, 2.4, false, ring);
        }
        canvas.drawOval(const Rect.fromLTWH(22, 46, 20, 6), shine);
        canvas.restore();
      case _Shape.nut:
        final r = const Rect.fromLTWH(20, 22, 60, 56);
        canvas.drawOval(r, fill);
        canvas.drawOval(r, outline);
        canvas.drawArc(const Rect.fromLTWH(32, 30, 36, 40), -0.6, 1.6, false,
            outline..strokeWidth = 3);
        canvas.drawOval(const Rect.fromLTWH(30, 30, 14, 9), shine);
      case _Shape.seeds:
        const pts = [
          Offset(36, 40),
          Offset(58, 36),
          Offset(48, 58),
          Offset(70, 58),
          Offset(28, 62),
          Offset(56, 76),
          Offset(36, 82),
        ];
        for (final p in pts) {
          canvas.drawCircle(p, 11, fill);
          canvas.drawCircle(p, 11, outline..strokeWidth = 3);
          canvas.drawCircle(
              p + const Offset(-3.5, -3.5), 3, Paint()..color = _light(0.5));
        }
      case _Shape.leaf:
      case _Shape.leaves:
        void leaf(double angle, double scale, Color c) {
          canvas.save();
          canvas.translate(50, 86);
          canvas.rotate(angle);
          canvas.scale(scale);
          final p = Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(-26, -30, 0, -70)
            ..quadraticBezierTo(26, -30, 0, 0)
            ..close();
          canvas.drawPath(p, Paint()..color = c);
          canvas.drawPath(p, outline..strokeWidth = 3.5);
          canvas.drawLine(
              const Offset(0, -4),
              const Offset(0, -62),
              Paint()
                ..strokeWidth = 2.5
                ..color = _light(0.45));
          canvas.restore();
        }
        if (shape == _Shape.leaf) {
          leaf(0.35, 1.05, color);
        } else {
          leaf(-0.55, 0.85, _dark(0.12));
          leaf(0.55, 0.85, _dark(0.06));
          leaf(0, 1, color);
        }
      case _Shape.stalk:
        for (final (x, top) in [(34.0, 22.0), (50.0, 12.0), (66.0, 26.0)]) {
          final r = RRect.fromRectAndRadius(
              Rect.fromLTWH(x - 7, top, 14, 88 - top),
              const Radius.circular(7));
          canvas.drawRRect(r, Paint()..color = color);
          // pangkal putih
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromLTWH(x - 7, 64, 14, 24), const Radius.circular(7)),
              Paint()..color = const Color(0xFFF4F7EC));
          canvas.drawRRect(r, outline..strokeWidth = 3);
        }
      case _Shape.bottle:
        final body = RRect.fromRectAndRadius(
            const Rect.fromLTWH(28, 36, 44, 56), const Radius.circular(12));
        final neck = RRect.fromRectAndRadius(
            const Rect.fromLTWH(40, 18, 20, 24), const Radius.circular(5));
        canvas.drawRRect(neck, Paint()..color = color);
        canvas.drawRRect(neck, outline);
        canvas.drawRRect(body, Paint()..color = color);
        // label
        canvas.drawRect(const Rect.fromLTWH(28, 54, 44, 20),
            Paint()..color = const Color(0xFFFFF6E0));
        canvas.drawCircle(const Offset(50, 64), 5, Paint()..color = _dark(0.1));
        canvas.drawRRect(body, outline);
        // tutup
        final cap = RRect.fromRectAndRadius(
            const Rect.fromLTWH(37, 10, 26, 10), const Radius.circular(3));
        canvas.drawRRect(cap, Paint()..color = const Color(0xFFD23A2A));
        canvas.drawRRect(cap, outline..strokeWidth = 3);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(33, 40, 6, 12), const Radius.circular(3)),
            shine);
      case _Shape.heap:
        // mangkuk + gundukan
        final mound = Path()
          ..moveTo(18, 58)
          ..quadraticBezierTo(50, 8, 82, 58)
          ..close();
        canvas.drawPath(mound, Paint()..color = color);
        canvas.drawPath(mound, outline..strokeWidth = 3);
        final dot = Paint()..color = _dark(0.25);
        final rnd = math.Random(3);
        for (var i = 0; i < 7; i++) {
          canvas.drawCircle(
              Offset(32 + rnd.nextDouble() * 36, 36 + rnd.nextDouble() * 18),
              1.8,
              dot);
        }
        final bowl = Path()
          ..moveTo(10, 56)
          ..lineTo(90, 56)
          ..quadraticBezierTo(86, 90, 50, 90)
          ..quadraticBezierTo(14, 90, 10, 56)
          ..close();
        canvas.drawPath(bowl, Paint()..color = const Color(0xFF8FB8D9));
        canvas.drawPath(bowl, outline..strokeWidth = 4);
        canvas.drawLine(
            const Offset(22, 66),
            const Offset(34, 66),
            Paint()
              ..strokeWidth = 4
              ..strokeCap = StrokeCap.round
              ..color = Colors.white.withValues(alpha: 0.6));
      case _Shape.block:
      case _Shape.tempe:
        // balok isometrik: muka atas lebih terang
        final top = Path()
          ..moveTo(18, 38)
          ..lineTo(50, 24)
          ..lineTo(84, 36)
          ..lineTo(52, 50)
          ..close();
        final front = Path()
          ..moveTo(18, 38)
          ..lineTo(52, 50)
          ..lineTo(52, 84)
          ..lineTo(18, 70)
          ..close();
        final side = Path()
          ..moveTo(52, 50)
          ..lineTo(84, 36)
          ..lineTo(84, 70)
          ..lineTo(52, 84)
          ..close();
        canvas.drawPath(front, Paint()..color = _dark(0.08));
        canvas.drawPath(side, Paint()..color = _dark(0.18));
        canvas.drawPath(top, Paint()..color = _light(0.25));
        if (shape == _Shape.tempe) {
          final kedelai = Paint()..color = const Color(0xFFC9A46A);
          final rnd = math.Random(7);
          for (var i = 0; i < 14; i++) {
            final u = rnd.nextDouble(), v = rnd.nextDouble();
            // titik kedelai di muka depan dan samping
            final p = i.isEven
                ? Offset(22 + u * 26, 44 + v * 30 + u * 8)
                : Offset(56 + u * 24, 50 + v * 26 - u * 10);
            canvas.drawCircle(p, 3.2, kedelai);
          }
        }
        for (final p in [top, front, side]) {
          canvas.drawPath(p, outline..strokeWidth = 3);
        }
      case _Shape.disc:
        // gula merah: silinder pendek
        canvas.drawRect(
            const Rect.fromLTWH(18, 46, 64, 22), Paint()..color = _dark(0.12));
        canvas.drawOval(
            const Rect.fromLTWH(18, 56, 64, 24), Paint()..color = _dark(0.12));
        canvas.drawOval(const Rect.fromLTWH(18, 34, 64, 24), fill);
        canvas.drawOval(const Rect.fromLTWH(18, 56, 64, 24), outline);
        canvas.drawLine(const Offset(18, 46), const Offset(18, 68), outline);
        canvas.drawLine(const Offset(82, 46), const Offset(82, 68), outline);
        canvas.drawOval(const Rect.fromLTWH(18, 34, 64, 24), outline);
        canvas.drawOval(const Rect.fromLTWH(30, 40, 16, 6), shine);
      case _Shape.pod:
        canvas.save();
        canvas.translate(50, 50);
        canvas.rotate(-0.7);
        final len = longPod ? 92.0 : 74.0;
        final pod = Path()
          ..moveTo(-len / 2, 0)
          ..quadraticBezierTo(0, -22, len / 2, -4)
          ..quadraticBezierTo(0, 12, -len / 2, 0)
          ..close();
        canvas.drawPath(pod, fill);
        canvas.drawPath(pod, outline..strokeWidth = 3.5);
        final bump = Paint()..color = _light(0.3);
        final n = longPod ? 5 : 4;
        for (var i = 0; i < n; i++) {
          final x = -len / 2 + len * (i + 1) / (n + 1);
          canvas.drawCircle(Offset(x, -4), 3.2, bump);
        }
        canvas.restore();
      case _Shape.pear:
        final p = Path()
          ..moveTo(50, 14)
          ..cubicTo(34, 16, 34, 40, 26, 54)
          ..cubicTo(14, 76, 30, 90, 50, 90)
          ..cubicTo(70, 90, 86, 76, 74, 54)
          ..cubicTo(66, 40, 66, 16, 50, 14)
          ..close();
        canvas.drawPath(p, fill);
        final ridge = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = _dark(0.2);
        canvas.drawLine(const Offset(50, 22), const Offset(50, 84), ridge);
        canvas.drawArc(
            const Rect.fromLTWH(34, 30, 20, 56), 1.8, 1.4, false, ridge);
        canvas.drawArc(
            const Rect.fromLTWH(46, 30, 20, 56), -0.2, 1.4, false, ridge);
        canvas.drawPath(p, outline);
        canvas.drawOval(const Rect.fromLTWH(32, 56, 9, 16), shine);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.shape != shape || old.color != color || old.longPod != longPod;
}
