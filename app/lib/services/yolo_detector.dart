import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:ultralytics_yolo/ultralytics_yolo.dart';

import 'object_detector.dart';

/// Model deteksi bahan di aset Flutter (hasil `tools/yolo/export_yolo.py`).
const yoloModelAsset = 'assets/models/bahan_yolo.tflite';

/// Lapisan tipis di atas plugin `ultralytics_yolo` agar logika konversi bisa diuji tanpa plugin.
abstract class YoloBackend {
  /// Memuat model. Mengembalikan nama kelas urut indeks (kosong bila metadata tidak ada).
  /// Melempar bila model tidak ada / gagal dimuat.
  Future<List<String>> load();

  /// Hasil mentah `YOLO.predict`: `{'boxes': [...], 'imageSize': {...}}`.
  Future<Map<String, dynamic>> predict(Uint8List jpeg,
      {required double confidenceThreshold});

  /// True bila koordinat dari plugin mengacu ke piksel mentah JPEG (tanpa memutar sesuai EXIF).
  /// Android memakai `BitmapFactory.decodeByteArray`, yang mengabaikan orientasi EXIF.
  bool get ignoresExifOrientation;

  Future<void> dispose();
}

/// [ObjectDetector] berbasis YOLO di HP. Model dimuat malas saat scan pertama.
/// Bila model gagal dimuat, [available] menjadi false dan alur scan memakai LLM saja.
class YoloDetector implements ObjectDetector {
  YoloDetector(this._backend, {this.confidenceThreshold = 0.25});

  final YoloBackend _backend;
  final double confidenceThreshold;

  Future<List<String>>? _loading;
  bool _failed = false;

  @override
  bool get available => !_failed;

  @override
  Future<List<Detection>> detect(Uint8List jpeg) async {
    if (_failed || jpeg.isEmpty) return const [];
    final List<String> names;
    try {
      names = await (_loading ??= _backend.load());
    } catch (e) {
      _failed = true;
      debugPrint('YOLO tidak tersedia: $e');
      return const [];
    }
    try {
      final raw = await _backend.predict(jpeg,
          confidenceThreshold: confidenceThreshold);
      return detectionsFromYoloResult(
        raw,
        classNames: names,
        orientation:
            _backend.ignoresExifOrientation ? exifOrientationOf(jpeg) : 1,
        imageSize: () => jpegSizeOf(jpeg),
      );
    } catch (e) {
      // Satu foto gagal (mis. tidak bisa didekode) tidak mematikan detektor.
      debugPrint('YOLO gagal memproses foto: $e');
      return const [];
    }
  }

  Future<void> dispose() => _backend.dispose();
}

/// Ubah keluaran `YOLO.predict` menjadi [Detection].
///
/// Tiap elemen `boxes` (Android, mode satu foto) berisi `class` (nama kelas), `confidence`,
/// `x1,y1,x2,y2` (piksel foto) dan `x1_norm..y2_norm` (0-1). Plugin tidak mengirim indeks
/// kelas untuk satu foto, jadi indeks dicari dari [classNames] (metadata model).
/// [imageSize] (lebar, tinggi) hanya dipanggil bila kotak tidak punya koordinat ternormalisasi
/// dan hasil tidak menyertakan `imageSize`.
List<Detection> detectionsFromYoloResult(
  Map<String, dynamic> result, {
  List<String> classNames = const [],
  int orientation = 1,
  (int, int)? Function()? imageSize,
}) {
  final boxes = result['boxes'];
  if (boxes is! List) return const [];

  (int, int)? size;
  final s = result['imageSize'];
  if (s is Map && s['width'] is num && s['height'] is num) {
    size = ((s['width'] as num).toInt(), (s['height'] as num).toInt());
  }
  var sizeLooked = size != null;

  final out = <Detection>[];
  for (final b in boxes) {
    if (b is! Map) continue;
    final score = _num(b['confidence']);
    if (score == null || !score.isFinite) continue;

    List<double>? box;
    final n = [b['x1_norm'], b['y1_norm'], b['x2_norm'], b['y2_norm']]
        .map(_num)
        .toList();
    if (n.every((v) => v != null)) {
      box = box1000FromNormalized(n[0]!, n[1]!, n[2]!, n[3]!);
    } else {
      final p = [b['x1'], b['y1'], b['x2'], b['y2']].map(_num).toList();
      if (p.any((v) => v == null)) continue;
      if (!sizeLooked) {
        size = imageSize?.call();
        sizeLooked = true;
      }
      final wh = size;
      if (wh == null) continue;
      box = box1000FromPixels(p[0]!, p[1]!, p[2]!, p[3]!,
          width: wh.$1, height: wh.$2);
    }
    if (box == null) continue;
    box = orientBox1000(box, orientation);

    final name = (b['class'] ?? b['className'])?.toString() ?? '';
    out.add(Detection(
      classIndex: yoloClassIndex(name, classNames),
      label: name,
      score: score.clamp(0.0, 1.0).toDouble(),
      box: box,
    ));
  }
  return out;
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

/// Kotak ternormalisasi (0-1, kiri/atas/kanan/bawah) -> `[ymin, xmin, ymax, xmax]` skala 0-1000.
/// Nilai dijepit ke 0-1000 dan diurutkan; null bila tidak valid atau luasnya nol.
List<double>? box1000FromNormalized(
    double left, double top, double right, double bottom) {
  final v = [left, top, right, bottom];
  if (v.any((x) => !x.isFinite)) return null;
  double c(double x) => (x * 1000).clamp(0.0, 1000.0).toDouble();
  final x1 = c(left), x2 = c(right), y1 = c(top), y2 = c(bottom);
  final box = [
    y1 < y2 ? y1 : y2,
    x1 < x2 ? x1 : x2,
    y1 < y2 ? y2 : y1,
    x1 < x2 ? x2 : x1,
  ];
  if (box[2] - box[0] <= 0 || box[3] - box[1] <= 0) return null;
  return box;
}

/// Kotak piksel -> `[ymin, xmin, ymax, xmax]` skala 0-1000 (lihat [box1000FromNormalized]).
List<double>? box1000FromPixels(
    double left, double top, double right, double bottom,
    {required int width, required int height}) {
  if (width <= 0 || height <= 0) return null;
  return box1000FromNormalized(
      left / width, top / height, right / width, bottom / height);
}

/// Pindahkan kotak 0-1000 dari bingkai piksel mentah ke bingkai foto yang sudah diputar
/// sesuai tag EXIF Orientation (1-8). Bingkai ini yang dipakai `drawMarks` (paket `image`
/// memutar foto saat decode) dan widget Image di layar konfirmasi.
List<double> orientBox1000(List<double> box, int orientation) {
  if (orientation < 2 || orientation > 8) return box;
  (double, double) t(double x, double y) => switch (orientation) {
        2 => (1000 - x, y), // cermin horizontal
        3 => (1000 - x, 1000 - y), // putar 180
        4 => (x, 1000 - y), // cermin vertikal
        5 => (y, x), // transpose
        6 => (1000 - y, x), // putar 90 searah jarum jam
        7 => (1000 - y, 1000 - x), // transverse
        _ => (y, 1000 - x), // 8: putar 90 berlawanan jarum jam
      };
  final (ax, ay) = t(box[1], box[0]);
  final (bx, by) = t(box[3], box[2]);
  return [
    ay < by ? ay : by,
    ax < bx ? ax : bx,
    ay < by ? by : ay,
    ax < bx ? bx : ax,
  ];
}

/// Indeks kelas dari nama kelas: posisi di metadata model, atau `class N` (nama bawaan plugin
/// bila model tanpa metadata nama). -1 bila tidak diketahui.
int yoloClassIndex(String className, List<String> classNames) {
  final i = classNames.indexOf(className);
  if (i >= 0) return i;
  final m = RegExp(r'^class (\d+)$').firstMatch(className.trim());
  return m == null ? -1 : int.parse(m.group(1)!);
}

/// Tag EXIF Orientation (1 bila tidak ada / bukan JPEG). Hanya membaca header.
int exifOrientationOf(Uint8List jpeg) {
  try {
    final o = img.decodeJpgExif(jpeg)?.imageIfd.orientation;
    return o != null && o >= 1 && o <= 8 ? o : 1;
  } catch (_) {
    return 1;
  }
}

/// Lebar & tinggi piksel mentah dari header foto (tanpa decode penuh).
(int, int)? jpegSizeOf(Uint8List bytes) {
  try {
    final info = img.findDecoderForData(bytes)?.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) return null;
    return (info.width, info.height);
  } catch (_) {
    return null;
  }
}

/// Implementasi nyata di atas plugin `ultralytics_yolo` (Android, `.tflite` dari aset Flutter).
class PluginYoloBackend implements YoloBackend {
  PluginYoloBackend(this.assetPath, {this.useGpu = false, AssetBundle? bundle})
      : _bundle = bundle ?? rootBundle;

  final String assetPath;

  /// CPU lebih stabil di HP kelas bawah; plugin tetap jatuh ke CPU bila GPU gagal.
  final bool useGpu;
  final AssetBundle _bundle;
  YOLO? _yolo;

  @override
  bool get ignoresExifOrientation =>
      defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<List<String>> load() async {
    await _refreshCachedCopy();
    var names = const <String>[];
    YOLOTask? task;
    try {
      final meta = await YOLO.inspectModel(assetPath);
      final labels = meta['labels'];
      if (labels is List) names = [for (final l in labels) l.toString()];
      final t = meta['task'];
      if (t is! String || t.isEmpty) task = YOLOTask.detect;
    } catch (_) {
      // Tanpa metadata: anggap model deteksi, indeks kelas dibaca dari nama "class N".
      task = YOLOTask.detect;
    }
    // Task dibiarkan null bila metadata menyebutnya (mis. model YOLOE `-seg`), agar tidak bentrok.
    final yolo = YOLO(modelPath: assetPath, task: task, useGpu: useGpu);
    if (!await yolo.loadModel()) {
      throw StateError('Model $assetPath gagal dimuat');
    }
    _yolo = yolo;
    return names;
  }

  /// Plugin menyalin aset ke folder dokumen sekali dan tidak pernah memperbaruinya
  /// (`_copyFlutterAssetToDocuments`). Bila model di APK berganti, hapus salinan lama.
  Future<void> _refreshCachedCopy() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final data = await _bundle.load(assetPath); // melempar bila aset tidak ada
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/${assetPath.split('/').last}');
    if (!f.existsSync()) return;
    final asset =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (!listEquals(f.readAsBytesSync(), asset)) f.deleteSync();
  }

  @override
  Future<Map<String, dynamic>> predict(Uint8List jpeg,
      {required double confidenceThreshold}) {
    final yolo = _yolo;
    if (yolo == null) throw StateError('Model belum dimuat');
    return yolo.predict(jpeg, confidenceThreshold: confidenceThreshold);
  }

  @override
  Future<void> dispose() async {
    await _yolo?.dispose();
    _yolo = null;
  }
}

/// Cek aset lewat AssetManifest (tanpa memuat isinya).
Future<bool> assetExists(String path, {AssetBundle? bundle}) async {
  try {
    final m = await AssetManifest.loadFromAssetBundle(bundle ?? rootBundle);
    return m.listAssets().contains(path);
  } catch (_) {
    return false;
  }
}

/// YOLO hanya dipakai di Android dan bila model ada di aset; selain itu [UnavailableDetector].
Future<ObjectDetector> createObjectDetector({
  TargetPlatform? platform,
  Future<bool> Function(String asset)? exists,
  YoloBackend Function(String asset)? backend,
}) async {
  final p = platform ?? defaultTargetPlatform;
  if (kIsWeb || p != TargetPlatform.android) return const UnavailableDetector();
  if (!await (exists ?? assetExists)(yoloModelAsset)) {
    return const UnavailableDetector();
  }
  return YoloDetector((backend ?? PluginYoloBackend.new)(yoloModelAsset));
}
