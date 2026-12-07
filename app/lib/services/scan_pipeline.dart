import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import '../data/reference_data.dart';
import 'ai_client.dart';
import 'label_mapper.dart';
import 'object_detector.dart';
import 'quota_counter.dart';
import 'scan_cache.dart';
import 'scan_config.dart';
import 'set_of_mark.dart';

/// Alur scan hibrida (Keputusan K11, Bagian 3B & 6):
/// foto -> YOLO (kotak) -> set-of-mark -> LLM menamai tiap nomor -> LabelMapper -> baris konfirmasi.
/// Tanpa kotak YOLO, LLM mencari sendiri bahannya (`identifyPrompt`).
/// Tanpa key / offline / kuota habis: label kasar YOLO atau daftar kosong dengan pesan jelas.

typedef MarkDrawer = Future<Uint8List> Function(
    Uint8List jpeg, List<List<double>> boxes);

/// Menggambar kotak bernomor di isolate lain agar UI tidak tersendat.
Future<Uint8List> drawMarksInBackground(
        Uint8List jpeg, List<List<double>> boxes) =>
    Isolate.run(() => drawMarks(jpeg, boxes));

/// Asal nama bahan di hasil scan.
enum ScanSource {
  /// Dijawab penyedia AI barusan.
  ai,

  /// Jawaban AI untuk foto yang sama (< 24 jam), tanpa memakai kuota.
  cache,

  /// Label kasar YOLO saja.
  yolo,

  /// Tidak ada yang dikenali.
  none,
}

/// Tanggal kedaluwarsa saran = hari ini + umur simpan katalog (suhu ruang).
DateTime suggestedExpiry(CatalogItem c, DateTime now) =>
    DateTime(now.year, now.month, now.day + c.shelfDaysRoom);

/// Satu kotak di foto. [box] = [ymin, xmin, ymax, xmax] skala 0-1000.
class ScanBox {
  const ScanBox({required this.number, required this.box});

  final int number;
  final List<double> box;
}

/// Satu baris di layar konfirmasi (satu bahan, jumlah = banyaknya kotak).
class ScanLine {
  const ScanLine({
    required this.key,
    required this.catalogId,
    required this.name,
    required this.qty,
    required this.unit,
    required this.confidence,
    this.marks = const [],
    this.expiry,
    this.shelfDays,
    this.rawLabel = '',
  });

  factory ScanLine.fromCatalog(
    CatalogItem c, {
    required double qty,
    required double confidence,
    required DateTime now,
    List<int> marks = const [],
    String rawLabel = '',
  }) =>
      ScanLine(
        key: 'c:${c.id}',
        catalogId: c.id,
        name: c.name,
        qty: qty,
        unit: c.defaultUnit,
        confidence: confidence,
        marks: marks,
        expiry: suggestedExpiry(c, now),
        shelfDays: c.shelfDaysRoom,
        rawLabel: rawLabel,
      );

  /// Unik per layar: `c:<catalogId>` untuk bahan dikenal, `u:<label>` untuk yang tidak dikenal.
  final String key;
  final String? catalogId;
  final String name;
  final double qty;
  final String unit;

  /// Skor keyakinan 0-1 (keyakinan model × skor pemetaan).
  final double confidence;

  /// Nomor kotak di foto milik baris ini.
  final List<int> marks;
  final DateTime? expiry;

  /// Umur simpan saran dari katalog (untuk teks "saran N hari").
  final int? shelfDays;

  /// Label mentah dari model, mis. "daun salam".
  final String rawLabel;

  bool get known => catalogId != null;

  ScanLine copyWith({double? qty, DateTime? expiry, List<int>? marks}) =>
      ScanLine(
        key: key,
        catalogId: catalogId,
        name: name,
        qty: qty ?? this.qty,
        unit: unit,
        confidence: confidence,
        marks: marks ?? this.marks,
        expiry: expiry ?? this.expiry,
        shelfDays: shelfDays,
        rawLabel: rawLabel,
      );
}

class ScanResult {
  const ScanResult({
    required this.lines,
    required this.boxes,
    required this.source,
    required this.elapsed,
    required this.photoBytes,
    this.notice,
    this.quotaWarning,
    this.model,
    this.needsSettings = false,
  });

  /// Bahan dikenal lebih dulu, lalu "Tidak dikenal".
  final List<ScanLine> lines;
  final List<ScanBox> boxes;
  final ScanSource source;
  final Duration elapsed;
  final int photoBytes;

  /// Pesan untuk pengguna bila AI tidak dipakai (tanpa key, offline, kuota habis, error model).
  final String? notice;
  final String? quotaWarning;
  final String? model;

  /// True bila pengguna perlu membuka Atur (key atau model belum diisi).
  final bool needsSettings;

  Iterable<ScanLine> get knownLines => lines.where((l) => l.known);
  Iterable<ScanLine> get unknownLines => lines.where((l) => !l.known);
}

/// Jawaban AI yang sudah di-parse: [marks] untuk mode set-of-mark, [items] untuk mode tanpa YOLO.
class _Answer {
  const _Answer({this.marks, this.items});

  final MarkResult? marks;
  final List<DetectedItem>? items;
}

class _Acc {
  _Acc(this.catalogId, this.label);

  final String? catalogId;
  final String label;
  double qty = 0;
  double confSum = 0;
  int confN = 0;
  final marks = <int>[];
}

class ScanPipeline {
  ScanPipeline({
    required this.detector,
    required this.catalog,
    required this.aiFactory,
    required this.quota,
    this.credentials,
    this.models = const ModelChoice(''),
    this.yoloLabels = const {},
    this.cache,
    MarkDrawer? markDrawer,
    DateTime Function()? clock,
  })  : _drawMarks = markDrawer ?? drawMarksInBackground,
        _clock = clock ?? DateTime.now,
        _mapper = LabelMapper([
          for (final c in catalog.values)
            CatalogEntry(c.id, [c.name, ...c.synonyms]),
        ]);

  final ObjectDetector detector;
  final Map<String, CatalogItem> catalog;
  final AiClientFactory aiFactory;
  final QuotaCounter quota;

  /// Null = belum ada API key.
  final AiCredentials? credentials;
  final ModelChoice models;

  /// Indeks kelas YOLO -> catalogId (labels.json).
  final Map<int, String> yoloLabels;
  final ScanCacheStore? cache;

  final MarkDrawer _drawMarks;
  final DateTime Function() _clock;
  final LabelMapper _mapper;

  /// Skor YOLO minimum agar label kasar dipercaya (Bagian 6.3, baris "Offline").
  static const coarseMinScore = 0.5;

  Future<ScanResult> run(Uint8List jpeg) async {
    final sw = Stopwatch()..start();
    final dets = await _detect(jpeg);
    final mode = dets.isEmpty ? 'items' : 'marks';
    final hash = ScanCacheStore.hashOf(jpeg);

    _Answer? answer;
    var source = ScanSource.none;
    String? model;
    String? notice;
    var needsSettings = false;

    // 1. Cache: foto yang sama dalam 24 jam tidak dikirim ulang.
    try {
      final hit = await cache?.get(hash);
      if (hit != null) {
        answer = _fromCache(hit.resultJson, mode: mode, boxCount: dets.length);
        if (answer != null) {
          source = ScanSource.cache;
          model = hit.model;
        }
      }
    } catch (_) {
      // Cache hanya penghemat kuota; kegagalan baca diabaikan.
    }

    // 2. Penyedia AI.
    if (answer == null) {
      final blocker = _blocker();
      if (blocker != null) {
        notice = blocker;
        needsSettings = credentials == null || models.isEmpty;
      } else {
        try {
          final (content, parsed, usedModel) =
              await _askWithFallback(jpeg, dets);
          answer = parsed;
          source = ScanSource.ai;
          model = usedModel;
          try {
            await cache?.put(
              hash,
              jsonEncode({
                'v': 1,
                'mode': mode,
                'boxes': dets.length,
                'content': content
              }),
              usedModel,
            );
          } catch (_) {
            // Gagal menyimpan cache tidak menggagalkan scan.
          }
        } on AiException catch (e) {
          notice = e.message;
        }
      }
    }
    if (answer == null && notice != null) {
      notice = dets.isNotEmpty
          ? '$notice Memakai label kasar dari deteksi di HP.'
          : '$notice Tambah bahan secara manual.';
    }

    // 3. Gabungkan kotak YOLO + jawaban AI menjadi baris per bahan.
    final now = _clock();
    final accs = <String, _Acc>{};
    final boxes = <ScanBox>[];

    void add(String? catalogId, String label, double qty, double confidence,
        int? mark) {
      final key = catalogId != null
          ? 'c:$catalogId'
          : 'u:${label.trim().toLowerCase()}';
      final a = accs.putIfAbsent(key, () => _Acc(catalogId, label.trim()));
      a.qty += qty;
      a.confSum += confidence;
      a.confN++;
      if (mark != null) a.marks.add(mark);
    }

    final marks = answer?.marks;
    for (var i = 0; i < dets.length; i++) {
      final n = i + 1;
      final d = dets[i];
      boxes.add(ScanBox(number: n, box: d.box));
      final m = marks?.marks[n];
      if (m != null) {
        final r = _mapper.map(catalogId: m.catalogId, label: m.label);
        add(r.catalogId, m.label.isEmpty ? d.label : m.label, 1,
            m.confidence * (r.matched ? r.score : 1), n);
      } else {
        // Nomor yang tidak disebut LLM (atau tanpa AI) memakai label kasar YOLO.
        add(_coarse(d), d.label, 1, d.score, n);
      }
    }

    var next = dets.length;
    for (final e in marks?.extra ?? answer?.items ?? const <DetectedItem>[]) {
      int? n;
      final b = e.box;
      if (b != null) {
        n = ++next;
        boxes.add(ScanBox(number: n, box: [for (final v in b) v.toDouble()]));
      }
      final r = _mapper.map(catalogId: e.catalogId, label: e.label);
      add(r.catalogId, e.label, e.count > 0 ? e.count : 1,
          e.confidence * (r.matched ? r.score : 1), n);
    }

    final lines = <ScanLine>[];
    for (final e in accs.entries) {
      final a = e.value;
      final conf =
          a.confN == 0 ? 0.0 : (a.confSum / a.confN).clamp(0.0, 1.0).toDouble();
      final c = a.catalogId == null ? null : catalog[a.catalogId];
      if (c != null) {
        lines.add(ScanLine.fromCatalog(c,
            qty: a.qty,
            confidence: conf,
            now: now,
            marks: a.marks,
            rawLabel: a.label));
      } else {
        lines.add(ScanLine(
          key: e.key,
          catalogId: null,
          name: a.label.isEmpty ? 'Objek tanpa nama' : a.label,
          qty: a.qty,
          unit: 'buah',
          confidence: conf,
          marks: a.marks,
          rawLabel: a.label,
        ));
      }
    }
    final ordered = [
      ...lines.where((l) => l.known),
      ...lines.where((l) => !l.known)
    ];

    if (source == ScanSource.none && dets.isNotEmpty) source = ScanSource.yolo;
    if (ordered.isEmpty && notice == null) {
      notice =
          'Tidak ada bahan yang dikenali. Coba foto ulang dengan cahaya terang, atau tambah manual.';
    }

    return ScanResult(
      lines: ordered,
      boxes: boxes,
      source: source,
      elapsed: sw.elapsed,
      photoBytes: jpeg.length,
      notice: notice,
      quotaWarning: source == ScanSource.ai ? quota.warning : null,
      model: model,
      needsSettings: needsSettings,
    );
  }

  Future<List<Detection>> _detect(Uint8List jpeg) async {
    if (!detector.available) return const [];
    try {
      return prepareDetections(await detector.detect(jpeg));
    } catch (_) {
      return const [];
    }
  }

  String? _blocker() {
    final c = credentials;
    if (c == null) {
      return 'Belum ada API key, jadi bahan tidak dinamai otomatis. Pasang key di Atur.';
    }
    if (models.isEmpty) {
      return 'Model AI ${c.provider.label} belum diatur. Isi ID model di Atur.';
    }
    if (quota.exhausted) {
      return 'Kuota scan AI hari ini habis (${quota.used}/${quota.limit}).';
    }
    return null;
  }

  String? _coarse(Detection d) {
    if (d.score < coarseMinScore) return null;
    final id = yoloLabels[d.classIndex];
    if (id != null && catalog.containsKey(id)) return id;
    return _mapper.map(label: d.label).catalogId;
  }

  Iterable<String> get _promptIds {
    final detectable =
        catalog.values.where((c) => c.detectable).map((c) => c.id).toList();
    return detectable.isNotEmpty ? detectable : catalog.keys;
  }

  /// Coba model utama lalu cadangan. Error yang tidak bisa diulang (key salah, offline) langsung berhenti.
  Future<(String, _Answer, String)> _askWithFallback(
      Uint8List jpeg, List<Detection> dets) async {
    final creds = credentials!;
    final ai = aiFactory(creds.provider, creds.apiKey);
    final chain = models.chain;
    final image = dets.isEmpty
        ? jpeg
        : await _drawMarks(jpeg, [for (final d in dets) d.box]);
    final system =
        dets.isEmpty ? identifyPrompt(_promptIds) : setOfMarkPrompt(_promptIds);
    final user = dets.isEmpty
        ? 'Kenali semua bahan di foto.'
        : 'Sebutkan isi kotak 1 sampai ${dets.length}.';

    AiException? last;
    for (var i = 0; i < chain.length; i++) {
      if (quota.exhausted) break;
      await quota.increment();
      try {
        final content = await ai.ask(
          jpeg: image,
          systemPrompt: system,
          userText: user,
          model: chain[i],
          fallbackModels: chain.sublist(i + 1),
        );
        return (content, _parse(content, dets.length), chain[i]);
      } on AiException catch (e) {
        last = e;
        if (!e.retryable) rethrow;
      }
    }
    throw last ??
        AiException(
            'Kuota scan AI hari ini habis (${quota.used}/${quota.limit}).');
  }

  static _Answer _parse(String content, int boxCount) {
    try {
      return boxCount > 0
          ? _Answer(marks: parseMarks(content, boxCount: boxCount))
          : _Answer(items: AiClient.parseItems(content));
    } on AiException {
      rethrow;
    } catch (_) {
      throw AiException('Format jawaban model tidak dikenali.',
          retryable: true);
    }
  }

  static _Answer? _fromCache(String json,
      {required String mode, required int boxCount}) {
    try {
      final j = jsonDecode(json);
      if (j is! Map<String, dynamic>) return null;
      if (j['mode'] != mode || j['boxes'] != boxCount) return null;
      final content = j['content'];
      return content is String ? _parse(content, boxCount) : null;
    } catch (_) {
      return null;
    }
  }
}
