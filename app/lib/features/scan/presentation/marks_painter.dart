import 'package:flutter/material.dart';

import '../../../services/scan_pipeline.dart';

/// Kotak bernomor di atas foto (mockup layar 3).
/// Kotak bahan dikenal bergaris penuh, kotak "Tidak dikenal" putus-putus dengan tanda "?".
class MarksPainter extends CustomPainter {
  MarksPainter({
    required this.boxes,
    required this.known,
    required this.highlight,
    required this.highlightColor,
  });

  final List<ScanBox> boxes;

  /// Nomor kotak yang barisnya sudah dikenali katalog.
  final Set<int> known;
  final int? highlight;
  final Color highlightColor;

  static Rect rectOf(ScanBox b, Size size) => Rect.fromLTRB(
        b.box[1] / 1000 * size.width,
        b.box[0] / 1000 * size.height,
        b.box[3] / 1000 * size.width,
        b.box[2] / 1000 * size.height,
      );

  /// Kotak terkecil yang memuat titik [p] (untuk ketuk kotak -> sorot baris).
  static int? boxAt(List<ScanBox> boxes, Size size, Offset p) {
    ScanBox? best;
    var bestArea = double.infinity;
    for (final b in boxes) {
      final r = rectOf(b, size);
      final area = r.width * r.height;
      if (r.contains(p) && area < bestArea) {
        best = b;
        bestArea = area;
      }
    }
    return best?.number;
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in boxes) {
      final r = rectOf(b, size);
      final isKnown = known.contains(b.number);
      final isHi = b.number == highlight;
      final color = isHi ? highlightColor : Colors.white;

      // Bayangan tipis agar kotak putih tetap terlihat di latar terang.
      final shadow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (isHi ? 4 : 2.5) + 2
        ..color = Colors.black26;
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHi ? 4 : 2.5
        ..color = color;
      if (isKnown) {
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
        canvas.drawRRect(rr, shadow);
        canvas.drawRRect(rr, stroke);
      } else {
        _dashed(canvas, r, shadow);
        _dashed(canvas, r, stroke);
      }

      final tp = TextPainter(
        text: TextSpan(
          text: isKnown ? '${b.number}' : '?',
          style: TextStyle(
            color: isHi ? Colors.white : Colors.black,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tag = Rect.fromLTWH(r.left, r.top, tp.width + 12, tp.height + 4);
      canvas.drawRRect(
        RRect.fromRectAndCorners(tag,
            topLeft: const Radius.circular(6),
            bottomRight: const Radius.circular(6)),
        Paint()..color = color,
      );
      tp.paint(canvas, Offset(tag.left + 6, tag.top + 2));
    }
  }

  void _dashed(Canvas canvas, Rect r, Paint p) {
    const dash = 8.0, gap = 5.0;
    void line(Offset a, Offset b) {
      final len = (b - a).distance;
      if (len == 0) return;
      final dir = (b - a) / len;
      for (var d = 0.0; d < len; d += dash + gap) {
        final end = d + dash > len ? len : d + dash;
        canvas.drawLine(a + dir * d, a + dir * end, p);
      }
    }

    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(MarksPainter old) =>
      old.boxes != boxes ||
      old.highlight != highlight ||
      old.highlightColor != highlightColor ||
      old.known.length != known.length ||
      !old.known.containsAll(known);
}
