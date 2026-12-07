import 'dart:convert';

import 'package:drift/drift.dart';

import '../../data/db/database.dart';

/// Cadangan & pulihkan (UC13, K10): semua tabel drift dalam satu file JSON.
///
/// Isi file: penanda aplikasi, versi format, versi skema database, tanggal ekspor,
/// baris mentah tiap tabel, dan pengaturan non-rahasia.
/// API key TIDAK PERNAH ikut: key ada di secure storage, bukan di database atau pengaturan.
///
/// TODO(P3): unggah/unduh file yang sama ke Google Drive `appDataFolder` lewat Google Sign-In
/// (login hanya saat tombolnya ditekan).
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;

  static const appTag = 'smartpantry';
  static const formatVersion = 1;

  /// Tabel yang tidak dicadangkan: hanya cache 24 jam hasil scan, bisa dibuat ulang.
  static const skippedTables = {'scan_cache'};

  Iterable<TableInfo<Table, Object?>> get _tables =>
      _db.allTables.where((t) => !skippedTables.contains(t.actualTableName));

  /// Bangun isi cadangan. [settings] = `AppSettings.toJson()` (opsional).
  Future<Map<String, Object?>> export(
      {Map<String, Object?>? settings, DateTime? now}) async {
    final tables = <String, Object?>{};
    for (final t in _tables) {
      final rows =
          await _db.customSelect('SELECT * FROM "${t.actualTableName}"').get();
      tables[t.actualTableName] = [
        for (final r in rows)
          {for (final e in r.data.entries) e.key: _encode(e.value)},
      ];
    }
    return {
      'app': appTag,
      'format': formatVersion,
      'schemaVersion': _db.schemaVersion,
      'exportedAt': (now ?? DateTime.now()).toIso8601String(),
      if (settings != null) 'settings': settings,
      'tables': tables,
    };
  }

  Future<String> exportString(
          {Map<String, Object?>? settings, DateTime? now}) async =>
      const JsonEncoder.withIndent(' ')
          .convert(await export(settings: settings, now: now));

  /// Baca dan periksa file cadangan TANPA mengubah database (untuk dialog konfirmasi).
  BackupContents parse(String raw) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      throw const BackupException(
          'File ini bukan file cadangan SmartPantry (JSON rusak).');
    }
    if (json is! Map<String, dynamic> || json['app'] != appTag) {
      throw const BackupException('File ini bukan file cadangan SmartPantry.');
    }
    final format = json['format'];
    if (format is! int || format > formatVersion) {
      throw const BackupException(
          'Format cadangan lebih baru dari aplikasi ini. Perbarui aplikasi dulu.');
    }
    final schema = json['schemaVersion'];
    if (schema is! int || schema < 1) {
      throw const BackupException(
          'Versi database di file cadangan tidak valid.');
    }
    if (schema > _db.schemaVersion) {
      throw const BackupException(
          'Cadangan dibuat oleh versi aplikasi yang lebih baru. Perbarui aplikasi dulu.');
    }
    final tables = json['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const BackupException('Isi tabel tidak ditemukan.');
    }

    final known = {for (final t in _tables) t.actualTableName: t};
    final parsed = <String, List<Map<String, Object?>>>{};
    for (final e in tables.entries) {
      if (!known.containsKey(e.key)) {
        continue; // tabel lama/tak dikenal diabaikan
      }
      final rows = e.value;
      if (rows is! List || rows.any((r) => r is! Map<String, dynamic>)) {
        throw BackupException('Isi tabel ${e.key} rusak.');
      }
      parsed[e.key] = [
        for (final r in rows)
          Map<String, Object?>.from(r as Map<String, dynamic>)
      ];
    }
    final settings = json['settings'];
    return BackupContents(
      schemaVersion: schema,
      exportedAt: DateTime.tryParse('${json['exportedAt'] ?? ''}'),
      tables: parsed,
      settings: settings is Map<String, dynamic> ? settings : null,
    );
  }

  /// Timpa SEMUA data dengan isi cadangan, dalam satu transaksi (gagal = data lama utuh).
  Future<void> restore(BackupContents contents) async {
    final tables = _tables.toList();
    await _db.transaction(() async {
      for (final t in tables) {
        await _db.customStatement('DELETE FROM "${t.actualTableName}"');
      }
      for (final t in tables) {
        final rows = contents.tables[t.actualTableName];
        if (rows == null || rows.isEmpty) continue;
        final columns = {for (final c in t.$columns) c.name};
        for (final row in rows) {
          final names = row.keys.where(columns.contains).toList();
          if (names.isEmpty) continue;
          final sql = 'INSERT INTO "${t.actualTableName}" '
              '(${names.map((n) => '"$n"').join(', ')}) '
              'VALUES (${List.filled(names.length, '?').join(', ')})';
          await _db
              .customStatement(sql, [for (final n in names) _decode(row[n])]);
        }
      }
    });
    // customStatement tidak memberi tahu stream drift; beri tahu manual agar UI memuat ulang.
    _db.notifyUpdates({for (final t in tables) TableUpdate.onTable(t)});
  }

  static Object? _encode(Object? v) =>
      v is List<int> ? {r'$b64': base64Encode(v)} : v;

  static Object? _decode(Object? v) {
    if (v is Map && v[r'$b64'] is String) {
      return base64Decode(v[r'$b64'] as String);
    }
    if (v is bool) return v ? 1 : 0;
    if (v is int || v is double || v is String || v == null) return v;
    throw const BackupException('Nilai di file cadangan tidak dikenal.');
  }

  /// Nama file ekspor, mis. `smartpantry-cadangan-20261207-0930.json`.
  static String fileName(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'smartpantry-cadangan-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.json';
  }
}

class BackupContents {
  const BackupContents(
      {required this.schemaVersion,
      required this.exportedAt,
      required this.tables,
      this.settings});

  final int schemaVersion;
  final DateTime? exportedAt;
  final Map<String, List<Map<String, Object?>>> tables;
  final Map<String, dynamic>? settings;

  int count(String table) => tables[table]?.length ?? 0;
}

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Jadwalkan ulang pengingat H-2 untuk semua bahan aktif (setelah pulihkan / ganti jam pengingat).
/// [schedule] biasanya `NotificationService.instance.scheduleExpiry`; dipisah agar bisa dites.
/// ID notifikasi = id baris bahan (sama dengan alur tambah bahan).
Future<int> rescheduleReminders(
  AppDatabase db, {
  required int hour,
  required Future<bool> Function(
          {required int id,
          required String itemName,
          required DateTime expiry,
          int hour})
      schedule,
  required Future<void> Function(int id) cancel,
  Iterable<int> cancelFirst = const [],
}) async {
  for (final id in cancelFirst) {
    await cancel(id);
  }
  final items = await (db.select(db.pantryItems)
        ..where((t) => t.status.equals('active')))
      .get();
  var scheduled = 0;
  for (final item in items) {
    if (item.notifId != null) await cancel(item.notifId!);
    final ok = await schedule(
        id: item.id, itemName: item.name, expiry: item.expiryDate, hour: hour);
    await (db.update(db.pantryItems)..where((t) => t.id.equals(item.id)))
        .write(PantryItemsCompanion(notifId: Value(ok ? item.id : null)));
    if (ok) scheduled++;
  }
  return scheduled;
}
