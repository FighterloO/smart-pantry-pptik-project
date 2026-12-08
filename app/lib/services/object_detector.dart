import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'yolo_detector.dart';

/// Hasil deteksi objek YOLO untuk satu buah bahan.
class Detection {
  const Detection(
      {required this.classIndex,
      required this.label,
      required this.score,
      required this.box});

  final int classIndex;

  /// Label kasar dari model (mis. "tomato").
  final String label;
  final double score;

  /// [ymin, xmin, ymax, xmax] skala 0-1000 (sama dengan format box dari LLM).
  final List<double> box;
}

/// Deteksi objek di perangkat (Keputusan K11: YOLO menentukan "di mana").
abstract class ObjectDetector {
  /// False bila model belum tersedia / gagal dimuat; alur scan lalu memakai LLM saja.
  bool get available;

  Future<List<Detection>> detect(Uint8List jpeg);
}

/// Dipakai bila model YOLO belum ada di aset (atau bukan Android). Lihat `YoloDetector`.
class UnavailableDetector implements ObjectDetector {
  const UnavailableDetector();

  @override
  bool get available => false;

  @override
  Future<List<Detection>> detect(Uint8List jpeg) async => const [];
}

/// Buang deteksi dengan skor rendah lalu urutkan dari kiri-atas agar nomor kotak mudah dibaca.
List<Detection> prepareDetections(List<Detection> raw,
    {double minScore = 0.25, int maxBoxes = 12}) {
  final kept = raw.where((d) => d.score >= minScore).toList()
    ..sort((a, b) {
      final row = (a.box[0] ~/ 250).compareTo(b.box[0] ~/ 250);
      return row != 0 ? row : a.box[1].compareTo(b.box[1]);
    });
  return kept.take(maxBoxes).toList();
}

/// Jumlah per bahan = banyaknya kotak dengan label yang sama (1 kotak = 1 buah).
Map<String, int> countByCatalog(Iterable<String?> catalogIdPerBox) {
  final out = <String, int>{};
  for (final id in catalogIdPerBox) {
    if (id == null) continue;
    out[id] = (out[id] ?? 0) + 1;
  }
  return out;
}

/// `YoloDetector` bila `assets/models/bahan_yolo.tflite` ada di APK (Android), selain itu
/// [UnavailableDetector]. Model baru dimuat saat scan pertama.
final objectDetectorProvider = FutureProvider<ObjectDetector>((ref) async {
  final d = await createObjectDetector();
  if (d is YoloDetector) ref.onDispose(d.dispose);
  return d;
});
