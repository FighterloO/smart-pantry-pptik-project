import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'ai_client.dart';

/// Set-of-mark prompting (Bagian 6.2): kotak hasil YOLO digambar bernomor di foto,
/// lalu LLM cukup menyebutkan isi tiap nomor.

/// Gambar kotak bernomor 1..n. [boxes] berformat [ymin, xmin, ymax, xmax] skala 0-1000.
Uint8List drawMarks(Uint8List jpeg, List<List<double>> boxes,
    {int quality = 80}) {
  final image = img.decodeImage(jpeg);
  if (image == null) throw ArgumentError('Foto tidak bisa dibaca');
  final w = image.width, h = image.height;
  final white = img.ColorRgb8(255, 255, 255);
  final black = img.ColorRgb8(0, 0, 0);

  for (var i = 0; i < boxes.length; i++) {
    final b = boxes[i];
    final y1 = (b[0] / 1000 * h).round(), x1 = (b[1] / 1000 * w).round();
    final y2 = (b[2] / 1000 * h).round(), x2 = (b[3] / 1000 * w).round();
    img.drawRect(image,
        x1: x1, y1: y1, x2: x2, y2: y2, color: white, thickness: 4);
    final tag = '${i + 1}';
    img.fillRect(image,
        x1: x1,
        y1: y1,
        x2: x1 + 14 + 14 * tag.length,
        y2: y1 + 30,
        color: white);
    img.drawString(image, tag,
        font: img.arial24, x: x1 + 6, y: y1 + 3, color: black);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: quality));
}

String setOfMarkPrompt(Iterable<String> catalogIds) => '''
Kamu pengenal bahan makanan mentah.
Foto berisi kotak bernomor 1..n hasil deteksi.
Untuk SETIAP nomor kotak, sebutkan bahannya.
Pilih catalog_id HANYA dari daftar: ${catalogIds.join(', ')}.
Jika bukan bahan di daftar, isi catalog_id null dan tulis namanya di label.
Bahan yang TIDAK berkotak masukkan ke "extra" dengan box [ymin,xmin,ymax,xmax] skala 0-1000.
Jawab HANYA JSON:
{"marks":[{"id":1,"catalog_id":"tomat","label":"tomat","confidence":0.9}],"extra":[]}
''';

/// Mode tanpa YOLO (model deteksi belum ada / tidak menemukan kotak): LLM mencari sendiri bahan + kotaknya.
String identifyPrompt(Iterable<String> catalogIds) => '''
Kamu pengenal bahan makanan mentah.
Sebutkan SETIAP bahan makanan yang terlihat di foto beserta jumlahnya.
Pilih catalog_id HANYA dari daftar: ${catalogIds.join(', ')}.
Jika bukan bahan di daftar, isi catalog_id null dan tulis namanya di label.
Beri box [ymin,xmin,ymax,xmax] skala 0-1000 untuk tiap bahan (satu kotak meliputi semua buah bahan itu).
Jawab HANYA JSON:
{"items":[{"catalog_id":"tomat","label":"tomat","count":4,"unit":"buah","confidence":0.9,"box":[140,80,700,420]}]}
''';

class MarkLabel {
  const MarkLabel(
      {required this.id,
      required this.catalogId,
      required this.label,
      required this.confidence});

  /// Nomor kotak (1..n).
  final int id;
  final String? catalogId;
  final String label;
  final double confidence;
}

class MarkResult {
  const MarkResult({required this.marks, required this.extra});

  final Map<int, MarkLabel> marks;

  /// Bahan yang tidak berkotak dari YOLO (box dari LLM, bisa null).
  final List<DetectedItem> extra;
}

/// Ambil JSON jawaban set-of-mark. Nomor di luar 1..[boxCount] diabaikan.
MarkResult parseMarks(String content, {required int boxCount}) {
  final start = content.indexOf('{');
  final end = content.lastIndexOf('}');
  if (start < 0 || end <= start) {
    throw AiException('Format jawaban model tidak dikenali.', retryable: true);
  }
  final decoded = jsonDecode(content.substring(start, end + 1));
  if (decoded is! Map<String, dynamic>) {
    return const MarkResult(marks: {}, extra: []);
  }

  final marks = <int, MarkLabel>{};
  for (final m in (decoded['marks'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()) {
    final id = (m['id'] as num?)?.toInt();
    if (id == null || id < 1 || id > boxCount) continue;
    marks[id] = MarkLabel(
      id: id,
      catalogId: m['catalog_id'] as String?,
      label: (m['label'] as String?)?.trim() ?? '',
      confidence:
          ((m['confidence'] as num?)?.toDouble() ?? 0.5).clamp(0, 1).toDouble(),
    );
  }
  final extra = (decoded['extra'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .map(DetectedItem.fromJson)
      .where((d) => d.label.isNotEmpty || d.catalogId != null)
      .toList();
  return MarkResult(marks: marks, extra: extra);
}
