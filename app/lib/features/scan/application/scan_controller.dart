import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/notification_service.dart';
import '../../../services/object_detector.dart';
import '../../../services/quota_counter.dart';
import '../../../services/scan_cache.dart';
import '../../../services/scan_config.dart';
import '../../../services/scan_pipeline.dart';

typedef ExpiryScheduler = Future<bool> Function({
  required int id,
  required String itemName,
  required DateTime expiry,
});

/// Penjadwal pengingat H-2 (diganti fake di test).
final expirySchedulerProvider = Provider<ExpiryScheduler>(
    (ref) => NotificationService.instance.scheduleExpiry);

/// Merakit [ScanPipeline] dengan key, model, dan kuota terbaru setiap kali scan dimulai.
final scanPipelineBuilderProvider =
    Provider<Future<ScanPipeline> Function()>((ref) {
  return () async {
    final refData = await ref.read(referenceDataProvider.future);
    final prefs = await ref.read(scanPrefsProvider.future);
    final cfg = await ref.read(modelsConfigProvider.future);
    final labels = await ref.read(yoloLabelsProvider.future);
    final creds = await ref.read(aiCredentialsLoaderProvider)();
    final detector = await ref.read(objectDetectorProvider.future);
    final provider = creds?.provider ?? preferredProvider(prefs);
    return ScanPipeline(
      detector: detector,
      catalog: refData.catalog,
      yoloLabels: labels,
      credentials: creds,
      models: cfg.choiceFor(provider,
          override: prefs.getString(ScanPrefs.model(provider))),
      aiFactory: ref.read(aiClientFactoryProvider),
      quota: QuotaCounter(prefs, limit: cfg.dailyLimitFor(provider)),
      cache: ScanCacheStore(ref.read(databaseProvider)),
    );
  };
});

class ScanState {
  const ScanState({
    this.photo,
    this.busy = false,
    this.result,
    this.lines = const [],
    this.error,
    this.highlight,
    this.saving = false,
  });

  /// Foto hanya disimpan di memori selama layar konfirmasi terbuka (tidak ditulis ke disk).
  final Uint8List? photo;
  final bool busy;
  final ScanResult? result;

  /// Baris yang sudah dikoreksi pengguna.
  final List<ScanLine> lines;
  final String? error;

  /// Nomor kotak yang disorot.
  final int? highlight;
  final bool saving;

  Iterable<ScanLine> get toSave => lines.where((l) => l.known && l.qty > 0);
  int get saveCount => toSave.length;

  ScanState copyWith({
    bool? busy,
    ScanResult? result,
    List<ScanLine>? lines,
    String? error,
    int? highlight,
    bool clearHighlight = false,
    bool? saving,
  }) =>
      ScanState(
        photo: photo,
        busy: busy ?? this.busy,
        result: result ?? this.result,
        lines: lines ?? this.lines,
        error: error ?? this.error,
        highlight: clearHighlight ? null : (highlight ?? this.highlight),
        saving: saving ?? this.saving,
      );
}

class ScanController extends AutoDisposeNotifier<ScanState> {
  @override
  ScanState build() => const ScanState();

  Future<void> start(Uint8List photo) async {
    state = ScanState(photo: photo, busy: true);
    try {
      final pipeline = await ref.read(scanPipelineBuilderProvider)();
      final r = await pipeline.run(photo);
      state = state.copyWith(busy: false, result: r, lines: r.lines);
    } catch (e) {
      state = state.copyWith(
          busy: false,
          error:
              'Foto gagal diproses ($e). Coba foto ulang atau tambah manual.');
    }
  }

  void _update(String key, ScanLine Function(ScanLine) f) {
    state = state.copyWith(
        lines: [for (final l in state.lines) l.key == key ? f(l) : l]);
  }

  void changeQty(String key, double delta) => _update(key, (l) {
        final q = l.qty + delta;
        return l.copyWith(qty: q < 1 ? 1 : q);
      });

  void setQty(String key, double qty) =>
      _update(key, (l) => l.copyWith(qty: qty));

  void setExpiry(String key, DateTime expiry) =>
      _update(key, (l) => l.copyWith(expiry: expiry));

  /// "Abaikan" / hapus baris.
  void remove(String key) {
    state =
        state.copyWith(lines: state.lines.where((l) => l.key != key).toList());
  }

  /// "Bukan ini? Ganti" atau memilih katalog untuk baris "Tidak dikenal".
  /// Bila bahan itu sudah ada di daftar, jumlah dan kotaknya digabung.
  void assign(String key, CatalogItem c) {
    final idx = state.lines.indexWhere((l) => l.key == key);
    if (idx < 0) return;
    final old = state.lines[idx];
    final repl = ScanLine.fromCatalog(
      c,
      qty: old.qty,
      confidence: 1,
      now: DateTime.now(),
      marks: old.marks,
      rawLabel: old.rawLabel,
    );
    final lines = [...state.lines];
    final existing = lines.indexWhere((l) => l.key == repl.key && l.key != key);
    if (existing >= 0) {
      final e = lines[existing];
      lines[existing] =
          e.copyWith(qty: e.qty + old.qty, marks: [...e.marks, ...old.marks]);
      lines.removeAt(idx);
    } else {
      lines[idx] = repl;
    }
    state = state.copyWith(lines: [
      ...lines.where((l) => l.known),
      ...lines.where((l) => !l.known)
    ]);
  }

  /// "+ Tambah bahan lain secara manual".
  void addManual(CatalogItem c) {
    final key = 'c:${c.id}';
    if (state.lines.any((l) => l.key == key)) {
      changeQty(key, 1);
      return;
    }
    final line =
        ScanLine.fromCatalog(c, qty: 1, confidence: 1, now: DateTime.now());
    state = state.copyWith(lines: [
      ...state.lines.where((l) => l.known),
      line,
      ...state.lines.where((l) => !l.known),
    ]);
  }

  void highlight(int? mark) {
    state = mark == null || mark == state.highlight
        ? state.copyWith(clearHighlight: true)
        : state.copyWith(highlight: mark);
  }

  /// Simpan bahan dikenal ke `pantry_items` + jadwalkan pengingat H-2. Mengembalikan jumlah baris tersimpan.
  Future<int> save() async {
    if (state.saving) return 0;
    state = state.copyWith(saving: true);
    final db = ref.read(databaseProvider);
    final schedule = ref.read(expirySchedulerProvider);
    var n = 0;
    try {
      for (final l in state.toSave.toList()) {
        final expiry = l.expiry ?? DateTime.now().add(const Duration(days: 3));
        final id = await db.addPantryItem(PantryItemsCompanion.insert(
          catalogId: Value(l.catalogId),
          name: l.name,
          qty: l.qty,
          unit: l.unit,
          expiryDate: expiry,
          source: const Value('scan'),
        ));
        n++;
        var scheduled = false;
        try {
          scheduled = await schedule(id: id, itemName: l.name, expiry: expiry);
        } catch (_) {
          // Notifikasi gagal tidak membatalkan penyimpanan.
        }
        if (scheduled) {
          await (db.update(db.pantryItems)..where((t) => t.id.equals(id)))
              .write(PantryItemsCompanion(notifId: Value(id)));
        }
      }
    } finally {
      state = state.copyWith(saving: false);
    }
    return n;
  }
}

final scanControllerProvider =
    NotifierProvider.autoDispose<ScanController, ScanState>(ScanController.new);
