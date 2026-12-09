import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartpantry/data/db/database.dart';
import 'package:smartpantry/data/reference_data.dart';
import 'package:smartpantry/features/scan/application/scan_controller.dart';
import 'package:smartpantry/services/ai_client.dart';
import 'package:smartpantry/services/object_detector.dart';
import 'package:smartpantry/services/quota_counter.dart';
import 'package:smartpantry/services/scan_cache.dart';
import 'package:smartpantry/services/scan_config.dart';
import 'package:smartpantry/services/scan_pipeline.dart';

class FakeDetector implements ObjectDetector {
  FakeDetector(this.dets);

  final List<Detection> dets;

  @override
  bool get available => true;

  @override
  Future<List<Detection>> detect(Uint8List jpeg) async => dets;
}

typedef AiCall = ({
  String model,
  String system,
  String user,
  Uint8List jpeg,
  List<String> fallback
});

class FakeAi implements AiClient {
  FakeAi(this.respond);

  final Future<String> Function(String model) respond;
  final calls = <AiCall>[];

  @override
  AiProvider get provider => AiProvider.openRouter;

  @override
  Future<String> ask({
    required Uint8List jpeg,
    required String systemPrompt,
    required String userText,
    required String model,
    List<String> fallbackModels = const [],
  }) {
    calls.add((
      model: model,
      system: systemPrompt,
      user: userText,
      jpeg: jpeg,
      fallback: fallbackModels
    ));
    return respond(model);
  }

  @override
  Future<List<DetectedItem>> identify({
    required Uint8List jpeg,
    required String systemPrompt,
    required String model,
    List<String> fallbackModels = const [],
  }) =>
      throw UnimplementedError();
}

CatalogItem cat(String id, String name,
        {List<String> syn = const [], int room = 5, String unit = 'buah'}) =>
    CatalogItem.fromJson({
      'id': id,
      'name': name,
      'synonyms': syn,
      'category': 'sayur',
      'detectable': true,
      'shelfDays': {'ruang': room, 'kulkas': room * 2},
      'defaultUnit': unit,
    });

final catalog = {
  for (final c in [
    cat('tomat', 'Tomat', syn: ['tomat merah']),
    cat('cabai_rawit', 'Cabai rawit', syn: ['cabe rawit', 'cengek'], room: 3),
    cat('telur_ayam', 'Telur ayam', syn: ['telur'], room: 14, unit: 'butir'),
  ])
    c.id: c,
};

Uint8List photo({int width = 200, int height = 150, int shade = 120}) {
  final im = img.Image(width: width, height: height);
  img.fill(im, color: img.ColorRgb8(shade, shade, shade));
  return Uint8List.fromList(img.encodeJpg(im));
}

/// 3 kotak tomat + 1 kotak daun di satu baris, urut dari kiri.
const dets = [
  Detection(
      classIndex: 5, label: 'leaf', score: 0.6, box: [100, 700, 300, 900]),
  Detection(
      classIndex: 0, label: 'tomato', score: 0.9, box: [100, 50, 300, 200]),
  Detection(
      classIndex: 0, label: 'tomato', score: 0.85, box: [100, 250, 300, 400]),
  Detection(
      classIndex: 0, label: 'tomato', score: 0.8, box: [120, 450, 300, 600]),
  Detection(
      classIndex: 0,
      label: 'tomato',
      score: 0.1,
      box: [600, 450, 700, 600]), // skor rendah, dibuang
];

const marksJson = '{"marks":['
    '{"id":1,"catalog_id":"tomat","label":"tomat","confidence":0.9},'
    '{"id":2,"catalog_id":"tomat","label":"tomat","confidence":0.8},'
    '{"id":3,"catalog_id":null,"label":"Cabe Rawit","confidence":0.7},'
    '{"id":4,"catalog_id":null,"label":"daun salam","confidence":0.6}],'
    '"extra":[{"catalog_id":"telur_ayam","label":"telur","count":2,"confidence":0.9,"box":[500,100,700,300]}]}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late SharedPreferences prefs;
  var now = DateTime(2026, 12, 7, 10);
  DateTime clock() => now;

  setUp(() async {
    now = DateTime(2026, 12, 7, 10);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  FakeAi noAi() =>
      FakeAi((_) async => throw StateError('AI tidak boleh dipanggil'));

  ScanPipeline pipeline({
    ObjectDetector detector = const UnavailableDetector(),
    FakeAi? ai,
    AiCredentials? creds = const AiCredentials(AiProvider.openRouter, 'kunci-uji'),
    ModelChoice models = const ModelChoice('m-utama', ['m-cadangan']),
    Map<int, String> labels = const {},
  }) {
    final client = ai ?? noAi();
    return ScanPipeline(
      detector: detector,
      catalog: catalog,
      aiFactory: (_, __) => client,
      quota: QuotaCounter(prefs, clock: clock),
      credentials: creds,
      models: models,
      yoloLabels: labels,
      cache: ScanCacheStore(db, clock: clock),
      clock: clock,
    );
  }

  group('ScanPipeline (controller scan)', () {
    test(
        'YOLO + set-of-mark: jumlah = banyak kotak, sinonim & extra dipetakan, tidak dikenal di akhir',
        () async {
      final ai = FakeAi((_) async => marksJson);
      final foto = photo();
      final r = await pipeline(detector: FakeDetector(dets), ai: ai).run(foto);

      expect(r.source, ScanSource.ai);
      expect(r.model, 'm-utama');
      expect(r.notice, isNull);
      expect(r.lines.map((l) => l.key),
          ['c:tomat', 'c:cabai_rawit', 'c:telur_ayam', 'u:daun salam']);

      final tomat = r.lines.first;
      expect(tomat.qty, 2);
      expect(tomat.marks, [1, 2]);
      expect(tomat.confidence, closeTo(0.85, 1e-9));
      expect(tomat.unit, 'buah');
      expect(tomat.expiry, DateTime(2026, 12, 12)); // saran 5 hari
      expect(r.lines[1].marks, [3]);
      expect(r.lines[2].qty, 2); // extra: count dari LLM
      expect(r.lines[2].unit, 'butir');
      expect(r.lines[2].marks, [5]);
      expect(r.lines.last.known, isFalse);
      expect(r.boxes.map((b) => b.number), [1, 2, 3, 4, 5]);

      final call = ai.calls.single;
      expect(call.model, 'm-utama');
      expect(call.fallback, ['m-cadangan']);
      expect(call.user, 'Sebutkan isi kotak 1 sampai 4.');
      expect(call.system, contains('tomat, cabai_rawit, telur_ayam'));
      expect(call.jpeg, isNot(equals(foto)),
          reason: 'foto dikirim sudah bergambar kotak bernomor');
      expect(QuotaCounter(prefs, clock: clock).used, 1);
    });

    test(
        'foto sama dalam 24 jam memakai cache, tanpa memanggil AI dan tanpa kuota',
        () async {
      final foto = photo();
      final ai = FakeAi((_) async => marksJson);
      await pipeline(detector: FakeDetector(dets), ai: ai).run(foto);

      // 23 jam kemudian sudah hari berikutnya: kuota harian sudah reset ke 0,
      // jadi yang diuji adalah bahwa scan dari cache tidak menambah kuota.
      now = now.add(const Duration(hours: 23));
      final usedBefore = QuotaCounter(prefs, clock: clock).used;
      final r =
          await pipeline(detector: FakeDetector(dets), ai: noAi()).run(foto);
      expect(r.source, ScanSource.cache);
      expect(r.model, 'm-utama');
      expect(r.lines.first.qty, 2);
      expect(QuotaCounter(prefs, clock: clock).used, usedBefore);

      now = now.add(const Duration(hours: 2)); // > 24 jam: kirim ulang
      final ai2 = FakeAi((_) async => marksJson);
      final r2 =
          await pipeline(detector: FakeDetector(dets), ai: ai2).run(foto);
      expect(r2.source, ScanSource.ai);
      expect(ai2.calls, hasLength(1));
    });

    test('tanpa API key: label kasar YOLO lewat labels.json + pesan jelas',
        () async {
      final r = await pipeline(
          detector: FakeDetector(dets),
          creds: null,
          labels: {0: 'tomat'}).run(photo());
      expect(r.source, ScanSource.yolo);
      expect(r.needsSettings, isTrue);
      expect(r.notice, contains('API key'));
      expect(r.notice, contains('label kasar'));
      expect(r.lines.first.key, 'c:tomat');
      expect(r.lines.first.qty, 3);
      expect(r.lines.last.known, isFalse); // "leaf" tidak ada di katalog
      expect(r.lines.last.name, 'leaf');
    });

    test('mode tanpa YOLO: AI mencari sendiri bahan, jumlah dari count',
        () async {
      final ai = FakeAi((_) async => '```json\n{"items":['
          '{"catalog_id":"tomat","label":"tomat","count":4,"unit":"buah","confidence":0.92,"box":[140,80,700,420]},'
          '{"catalog_id":null,"label":"cengek","count":10,"confidence":0.8}]}\n```');
      final foto = photo();
      final r = await pipeline(ai: ai).run(foto);

      expect(r.source, ScanSource.ai);
      expect(r.lines.map((l) => l.key), ['c:tomat', 'c:cabai_rawit']);
      expect(r.lines.first.qty, 4);
      expect(r.lines.first.marks, [1]);
      expect(r.lines[1].qty, 10);
      expect(r.lines[1].marks, isEmpty);
      expect(r.boxes, hasLength(1));
      expect(ai.calls.single.system, contains('"items"'));
      expect(ai.calls.single.jpeg, equals(foto));
    });

    test('tanpa YOLO dan tanpa key: daftar kosong + ajakan isi manual',
        () async {
      final r = await pipeline(creds: null).run(photo());
      expect(r.lines, isEmpty);
      expect(r.source, ScanSource.none);
      expect(r.notice, contains('API key'));
      expect(r.notice, contains('manual'));
    });

    test('model utama gagal (timeout) -> model cadangan', () async {
      final ai = FakeAi((model) async {
        if (model == 'm-utama') {
          throw AiException('Model terlalu lama merespons.', retryable: true);
        }
        return marksJson;
      });
      final r =
          await pipeline(detector: FakeDetector(dets), ai: ai).run(photo());
      expect(r.model, 'm-cadangan');
      expect(ai.calls.map((c) => c.model), ['m-utama', 'm-cadangan']);
      expect(ai.calls.last.fallback, isEmpty);
      expect(QuotaCounter(prefs, clock: clock).used, 2);
    });

    test('jawaban bukan JSON -> coba model cadangan', () async {
      final ai = FakeAi((model) async =>
          model == 'm-utama' ? 'maaf, saya tidak bisa' : marksJson);
      final r =
          await pipeline(detector: FakeDetector(dets), ai: ai).run(photo());
      expect(r.model, 'm-cadangan');
      expect(r.lines.first.key, 'c:tomat');
    });

    test(
        'offline (tidak bisa diulang): tidak mencoba cadangan, pakai label kasar',
        () async {
      final ai = FakeAi((_) async => throw AiException(
          'Tidak ada koneksi internet. Bahan tetap bisa ditambah manual.'));
      final r = await pipeline(
          detector: FakeDetector(dets),
          ai: ai,
          labels: {0: 'tomat'}).run(photo());
      expect(ai.calls, hasLength(1));
      expect(r.source, ScanSource.yolo);
      expect(r.notice, contains('internet'));
      expect(r.lines.first.qty, 3);
    });

    test('429 di semua model -> label kasar dengan pesan kuota', () async {
      final ai = FakeAi((_) async =>
          throw AiException('Kuota gratis hari ini habis.', retryable: true));
      final r = await pipeline(
          detector: FakeDetector(dets),
          ai: ai,
          labels: {0: 'tomat'}).run(photo());
      expect(ai.calls, hasLength(2));
      expect(r.source, ScanSource.yolo);
      expect(r.notice, contains('Kuota'));
    });

    test('model belum diisi: minta isi di Atur, AI tidak dipanggil', () async {
      final r = await pipeline(
              detector: FakeDetector(dets), models: const ModelChoice(''))
          .run(photo());
      expect(r.notice, contains('Model AI'));
      expect(r.needsSettings, isTrue);
    });

    test('kuota lokal habis: AI tidak dipanggil', () async {
      await prefs.setString(QuotaCounter.dayKey, '2026-12-07');
      await prefs.setInt(QuotaCounter.countKey, 50);
      final r =
          await pipeline(detector: FakeDetector(dets), labels: {0: 'tomat'})
              .run(photo());
      expect(r.notice, contains('Kuota scan AI hari ini habis'));
      expect(r.needsSettings, isFalse);
      expect(r.source, ScanSource.yolo);
    });

    test('peringatan kuota muncul setelah 45 permintaan', () async {
      await prefs.setString(QuotaCounter.dayKey, '2026-12-07');
      await prefs.setInt(QuotaCounter.countKey, 44);
      final r = await pipeline(
          detector: FakeDetector(dets),
          ai: FakeAi((_) async => marksJson)).run(photo());
      expect(r.quotaWarning, contains('Sisa 5'));
    });
  });

  group('ScanController', () {
    test('scan -> koreksi -> simpan ke pantry_items + jadwalkan H-2', () async {
      final scheduled = <String>[];
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        scanPipelineBuilderProvider.overrideWithValue(
          () async => pipeline(
              detector: FakeDetector(dets), ai: FakeAi((_) async => marksJson)),
        ),
        expirySchedulerProvider.overrideWithValue(
          (
              {required int id,
              required String itemName,
              required DateTime expiry}) async {
            scheduled.add(itemName);
            return true;
          },
        ),
      ]);
      addTearDown(container.dispose);
      container.listen(scanControllerProvider, (_, __) {});
      final ctrl = container.read(scanControllerProvider.notifier);

      await ctrl.start(photo());
      var s = container.read(scanControllerProvider);
      expect(s.busy, isFalse);
      expect(s.error, isNull);
      expect(s.saveCount, 3);

      ctrl.changeQty('c:tomat', 1); // 3
      ctrl.changeQty('c:cabai_rawit', -5); // minimal 1
      ctrl.assign('u:daun salam', catalog['tomat']!); // digabung ke tomat
      ctrl.remove('c:telur_ayam');
      ctrl.highlight(4);

      s = container.read(scanControllerProvider);
      expect(s.highlight, 4);
      expect(s.lines.map((l) => l.key), ['c:tomat', 'c:cabai_rawit']);
      expect(s.lines.first.qty, 4);
      expect(s.lines.first.marks, [1, 2, 4]);
      expect(s.lines[1].qty, 1);

      ctrl.addManual(catalog['telur_ayam']!);
      ctrl.addManual(catalog['telur_ayam']!);
      s = container.read(scanControllerProvider);
      expect(s.lines.last.key, 'c:telur_ayam');
      expect(s.lines.last.qty, 2);

      final n = await ctrl.save();
      expect(n, 3);
      final rows = await db.select(db.pantryItems).get();
      expect(
          rows.map((r) => r.catalogId), ['tomat', 'cabai_rawit', 'telur_ayam']);
      expect(rows.first.qty, 4);
      expect(rows.first.source, 'scan');
      expect(rows.first.expiryDate, DateTime(2026, 12, 12));
      expect(rows.every((r) => r.notifId == r.id), isTrue);
      expect(scheduled, ['Tomat', 'Cabai rawit', 'Telur ayam']);
    });

    test('pipeline gagal -> pesan error, bukan crash', () async {
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        scanPipelineBuilderProvider
            .overrideWithValue(() async => throw StateError('rusak')),
      ]);
      addTearDown(container.dispose);
      container.listen(scanControllerProvider, (_, __) {});
      await container.read(scanControllerProvider.notifier).start(photo());
      final s = container.read(scanControllerProvider);
      expect(s.busy, isFalse);
      expect(s.error, contains('gagal diproses'));
      expect(s.saveCount, 0);
    });
  });

  group('QuotaCounter', () {
    test('bertambah dan kembali 0 setelah tengah malam', () async {
      now = DateTime(2026, 12, 7, 23, 59);
      final q = QuotaCounter(prefs, clock: clock);
      await q.increment();
      await q.increment();
      expect(q.used, 2);
      expect(q.remaining, 48);
      now = DateTime(2026, 12, 8, 0, 0);
      expect(q.used, 0);
      expect(await q.increment(), 1);
    });

    test('peringatan di 45/50 dan habis di 50/50', () async {
      final q = QuotaCounter(prefs, clock: clock);
      expect(q.warnAt, 45);
      for (var i = 0; i < 44; i++) {
        await q.increment();
      }
      expect(q.shouldWarn, isFalse);
      expect(q.warning, isNull);
      await q.increment();
      expect(q.shouldWarn, isTrue);
      expect(q.exhausted, isFalse);
      expect(q.warning, contains('Sisa 5'));
      for (var i = 0; i < 5; i++) {
        await q.increment();
      }
      expect(q.exhausted, isTrue);
      expect(q.remaining, 0);
      expect(q.warning, contains('habis'));
    });

    test('batas dari models.json mengubah ambang peringatan', () {
      expect(QuotaCounter(prefs, limit: 20).warnAt, 18);
    });
  });

  group('ScanCacheStore', () {
    test('hash SHA-1', () {
      expect(ScanCacheStore.hashOf('abc'.codeUnits),
          'a9993e364706816aba3e25717850c26c9cd0d89d');
    });

    test('simpan, baca, timpa, dan kedaluwarsa setelah 24 jam', () async {
      final cache = ScanCacheStore(db, clock: clock);
      await cache.put('h1', '{"a":1}', 'm1');
      await cache.put('h1', '{"a":2}', 'm2');
      final hit = await cache.get('h1');
      expect(hit?.resultJson, '{"a":2}');
      expect(hit?.model, 'm2');
      expect(await cache.get('lain'), isNull);

      now = now.add(const Duration(hours: 24, minutes: 1));
      expect(await cache.get('h1'), isNull);
      expect(await db.select(db.scanCache).get(), isEmpty);
    });

    test('purgeExpired hanya menghapus entri lama', () async {
      final cache = ScanCacheStore(db, clock: clock);
      await cache.put('lama', '{}', 'm');
      now = now.add(const Duration(hours: 30));
      await cache.put('baru', '{}', 'm');
      expect(await cache.purgeExpired(), 1);
      expect((await db.select(db.scanCache).get()).map((e) => e.imageHash),
          ['baru']);
    });
  });

  group('ModelsConfig', () {
    test('baca models.json, override dari Atur, dan rantai tanpa duplikat', () {
      final cfg = ModelsConfig.fromJson({
        'providers': {
          'openRouter': {
            'visionPrimary': 'a',
            'visionFallback': ['b', 'a', ''],
            'dailyLimit': 50,
          },
          // data lama dari repo: penyedia yang sudah dihapus diabaikan
          'gemini': {'visionPrimary': 'g', 'visionFallback': <String>[]},
        },
      });
      expect(cfg.providers.keys, [AiProvider.openRouter]);
      expect(cfg.choiceFor(AiProvider.openRouter).chain, ['a', 'b']);
      expect(cfg.choiceFor(AiProvider.openRouter, override: 'x').chain,
          ['x', 'b', 'a']);
      expect(cfg.dailyLimitFor(AiProvider.openRouter), 50);
      expect(const ModelsConfig({}).dailyLimitFor(AiProvider.openRouter),
          ModelsConfig.defaultDailyLimit);
    });
  });
}
