import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:smartpantry/services/object_detector.dart';
import 'package:smartpantry/services/yolo_detector.dart';

/// Backend palsu: tanpa plugin, tanpa model.
class FakeBackend implements YoloBackend {
  FakeBackend({
    this.names = const [],
    this.result = const {},
    this.loadError,
    this.predictError,
    this.ignoresExifOrientation = false,
  });

  final List<String> names;
  final Map<String, dynamic> result;
  final Object? loadError;
  final Object? predictError;
  @override
  final bool ignoresExifOrientation;

  int loads = 0;
  int predicts = 0;
  double? lastThreshold;
  bool disposed = false;

  @override
  Future<List<String>> load() async {
    loads++;
    if (loadError != null) throw loadError!;
    return names;
  }

  @override
  Future<Map<String, dynamic>> predict(Uint8List jpeg,
      {required double confidenceThreshold}) async {
    predicts++;
    lastThreshold = confidenceThreshold;
    if (predictError != null) throw predictError!;
    return result;
  }

  @override
  Future<void> dispose() async => disposed = true;
}

/// Satu kotak seperti keluaran Android `predictSingleImage`.
Map<String, dynamic> box(String cls, double conf,
        {required List<double> px, List<double>? norm}) =>
    {
      'x1': px[0],
      'y1': px[1],
      'x2': px[2],
      'y2': px[3],
      if (norm != null) ...{
        'x1_norm': norm[0],
        'y1_norm': norm[1],
        'x2_norm': norm[2],
        'y2_norm': norm[3],
      },
      'class': cls,
      'className': cls,
      'confidence': conf,
    };

Uint8List jpeg(int w, int h, {int? orientation}) {
  final image = img.Image(width: w, height: h);
  if (orientation != null) image.exif.imageIfd.orientation = orientation;
  return Uint8List.fromList(img.encodeJpg(image));
}

void main() {
  final photo = Uint8List.fromList([1, 2, 3]);

  group('konversi koordinat', () {
    test('ternormalisasi -> [ymin, xmin, ymax, xmax] 0-1000', () {
      expect(box1000FromNormalized(0.1, 0.2, 0.5, 0.8), [200, 100, 800, 500]);
    });

    test('piksel -> 0-1000 memakai lebar & tinggi foto', () {
      expect(box1000FromPixels(64, 120, 320, 360, width: 640, height: 480),
          [250, 100, 750, 500]);
    });

    test('dijepit ke 0-1000', () {
      expect(box1000FromNormalized(-0.2, -0.1, 1.3, 1.05), [0, 0, 1000, 1000]);
      final b = box1000FromPixels(-10, 50, 700, 600, width: 640, height: 480)!;
      expect(b[0], closeTo(104.17, 0.01));
      expect(b.sublist(1), [0, 1000, 1000]);
    });

    test('sudut terbalik diurutkan', () {
      expect(box1000FromNormalized(0.5, 0.8, 0.1, 0.2), [200, 100, 800, 500]);
    });

    test('kotak tanpa luas / tidak valid dibuang', () {
      expect(box1000FromNormalized(0.3, 0.3, 0.3, 0.6), isNull);
      expect(box1000FromNormalized(1.2, 0.1, 1.5, 0.4), isNull); // di luar foto
      expect(box1000FromNormalized(double.nan, 0, 0.5, 0.5), isNull);
      expect(box1000FromPixels(0, 0, 10, 10, width: 0, height: 10), isNull);
    });

    test('orientasi EXIF memindahkan kotak ke bingkai foto yang diputar', () {
      const b = [100.0, 200.0, 300.0, 600.0]; // ymin, xmin, ymax, xmax
      expect(orientBox1000(b, 1), b);
      expect(orientBox1000(b, 0), b);
      expect(orientBox1000(b, 2), [100, 400, 300, 800]);
      expect(orientBox1000(b, 3), [700, 400, 900, 800]);
      expect(orientBox1000(b, 4), [700, 200, 900, 600]);
      expect(orientBox1000(b, 5), [200, 100, 600, 300]);
      expect(orientBox1000(b, 6), [200, 700, 600, 900]);
      expect(orientBox1000(b, 7), [400, 700, 800, 900]);
      expect(orientBox1000(b, 8), [400, 100, 800, 300]);
    });

    test('tag orientasi & ukuran dibaca dari header JPEG', () {
      expect(exifOrientationOf(jpeg(40, 20, orientation: 6)), 6);
      expect(exifOrientationOf(jpeg(40, 20)), 1);
      expect(exifOrientationOf(photo), 1);
      expect(jpegSizeOf(jpeg(40, 20)), (40, 20));
      expect(jpegSizeOf(photo), isNull);
    });
  });

  group('indeks & label kelas', () {
    const names = ['tomato', 'red chili', 'carrot'];

    test('nama dicari di metadata model', () {
      expect(yoloClassIndex('red chili', names), 1);
      expect(yoloClassIndex('carrot', names), 2);
    });

    test('nama bawaan plugin "class N" bila model tanpa metadata nama', () {
      expect(yoloClassIndex('class 7', const []), 7);
    });

    test('tidak dikenal -> -1', () {
      expect(yoloClassIndex('durian', names), -1);
      expect(yoloClassIndex('', const []), -1);
    });

    test('hasil plugin -> Detection (koordinat ternormalisasi didahulukan)',
        () {
      final dets = detectionsFromYoloResult({
        'boxes': [
          box('carrot', 0.91,
              px: [64, 120, 320, 360], norm: [0.1, 0.25, 0.5, 0.75]),
          box('class 0', 0.4, px: [0, 0, 320, 240]),
          'bukan map',
          {'class': 'tomato'}, // tanpa skor
        ],
        'imageSize': {'width': 640, 'height': 480},
      }, classNames: names);
      expect(dets, hasLength(2));
      expect(dets[0].classIndex, 2);
      expect(dets[0].label, 'carrot');
      expect(dets[0].score, closeTo(0.91, 1e-9));
      expect(dets[0].box, [250, 100, 750, 500]);
      expect(dets[1].classIndex, 0);
      expect(dets[1].label, 'class 0');
      expect(dets[1].box, [0, 0, 500, 500]);
    });

    test('tanpa imageSize: ukuran dibaca dari header foto, sekali saja', () {
      var calls = 0;
      final dets = detectionsFromYoloResult({
        'boxes': [
          box('tomato', 0.8, px: [0, 0, 100, 50]),
          box('tomato', 0.7, px: [100, 50, 200, 100]),
        ],
      }, classNames: names, imageSize: () {
        calls++;
        return (200, 100);
      });
      expect(calls, 1);
      expect(dets.map((d) => d.box), [
        [0, 0, 500, 500],
        [500, 500, 1000, 1000],
      ]);
      expect(dets.every((d) => d.classIndex == 0), isTrue);
    });

    test('tanpa ukuran foto kotak piksel dilewati', () {
      final dets = detectionsFromYoloResult({
        'boxes': [
          box('tomato', 0.8, px: [0, 0, 100, 50])
        ],
      }, imageSize: () => null);
      expect(dets, isEmpty);
      expect(detectionsFromYoloResult(const {}), isEmpty);
    });
  });

  group('YoloDetector', () {
    test('model dimuat malas sekali, hasil dikonversi', () async {
      final be = FakeBackend(names: const [
        'tomato'
      ], result: {
        'boxes': [
          box('tomato', 0.9, px: [0, 0, 1, 1], norm: [0.1, 0.1, 0.3, 0.4])
        ],
      });
      final d = YoloDetector(be);
      expect(d.available, isTrue);
      expect(be.loads, 0);

      final r1 = await d.detect(photo);
      await d.detect(photo);
      expect(be.loads, 1);
      expect(be.predicts, 2);
      expect(be.lastThreshold, 0.25);
      expect(r1.single.classIndex, 0);
      expect(r1.single.box, [100, 100, 400, 300]);

      await d.dispose();
      expect(be.disposed, isTrue);
    });

    test('model hilang / gagal dimuat -> tidak tersedia, tidak melempar',
        () async {
      final be = FakeBackend(
          loadError: StateError('Flutter asset not found: $yoloModelAsset'));
      final d = YoloDetector(be);
      expect(await d.detect(photo), isEmpty);
      expect(d.available, isFalse);
      expect(await d.detect(photo), isEmpty);
      expect(be.loads, 1);
      expect(be.predicts, 0);
    });

    test('satu foto gagal diproses -> daftar kosong, detektor tetap tersedia',
        () async {
      final d = YoloDetector(FakeBackend(predictError: Exception('decode')));
      expect(await d.detect(photo), isEmpty);
      expect(d.available, isTrue);
    });

    test('orientasi EXIF dipakai hanya bila backend mengabaikannya', () async {
      final result = {
        'boxes': [
          box('tomato', 0.9, px: [0, 0, 1, 1], norm: [0.2, 0.1, 0.6, 0.3])
        ],
      };
      final rotated = jpeg(40, 20, orientation: 6);
      final android = YoloDetector(
          FakeBackend(result: result, ignoresExifOrientation: true));
      final other = YoloDetector(FakeBackend(result: result));
      expect((await android.detect(rotated)).single.box, [200, 700, 600, 900]);
      expect((await other.detect(rotated)).single.box, [100, 200, 300, 600]);
    });

    test('prepareDetections tetap menyaring skor rendah & mengurutkan',
        () async {
      final d = YoloDetector(FakeBackend(names: const [
        'tomato',
        'carrot'
      ], result: {
        'boxes': [
          box('carrot', 0.9, px: [0, 0, 1, 1], norm: [0.6, 0.1, 0.8, 0.2]),
          box('tomato', 0.1, px: [0, 0, 1, 1], norm: [0.0, 0.0, 0.1, 0.1]),
          box('tomato', 0.6, px: [0, 0, 1, 1], norm: [0.1, 0.1, 0.3, 0.2]),
        ],
      }));
      final kept = prepareDetections(await d.detect(photo));
      expect(kept.map((e) => e.label), ['tomato', 'carrot']);
      expect(kept.every((e) => e.score >= 0.25), isTrue);
    });
  });

  group('createObjectDetector / objectDetectorProvider', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('model tidak ada di aset -> UnavailableDetector', () async {
      final d = await createObjectDetector(
          platform: TargetPlatform.android, exists: (_) async => false);
      expect(d, isA<UnavailableDetector>());
      expect(d.available, isFalse);
    });

    test('model ada (Android) -> YoloDetector', () async {
      final asked = <String>[];
      final be = FakeBackend();
      final d = await createObjectDetector(
        platform: TargetPlatform.android,
        exists: (a) async {
          asked.add(a);
          return true;
        },
        backend: (_) => be,
      );
      expect(asked, [yoloModelAsset]);
      expect(d, isA<YoloDetector>());
      expect(d.available, isTrue);
      expect(be.loads, 0, reason: 'model dimuat saat scan pertama');
    });

    test('bukan Android -> UnavailableDetector', () async {
      final d = await createObjectDetector(
          platform: TargetPlatform.iOS, exists: (_) async => true);
      expect(d, isA<UnavailableDetector>());
    });

    test('provider: YoloDetector hanya bila model ada di aset', () async {
      // Model di-gitignore: di CI tidak ada, di laptop tim bisa ada.
      final hasModel = await assetExists(yoloModelAsset);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final d = await c.read(objectDetectorProvider.future);
      expect(d, hasModel ? isA<YoloDetector>() : isA<UnavailableDetector>());
    });

    test('assetExists membaca AssetManifest', () async {
      expect(await assetExists('assets/data/catalog.json'), isTrue);
      expect(await assetExists('assets/models/tidak_ada.tflite'), isFalse);
    });
  });
}
