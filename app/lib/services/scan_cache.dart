import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../data/db/database.dart';

/// Cache hasil scan per foto (tabel `scan_cache`): foto yang sama tidak dikirim ulang ke AI selama 24 jam.
class ScanCacheStore {
  ScanCacheStore(this._db,
      {this.ttl = const Duration(hours: 24), DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final Duration ttl;
  final DateTime Function() _clock;

  /// SHA-1 heksadesimal dari foto terkompres.
  static String hashOf(List<int> bytes) => sha1.convert(bytes).toString();

  bool _expired(DateTime createdAt) => _clock().difference(createdAt) > ttl;

  /// Entri yang masih berlaku, atau null. Entri kedaluwarsa langsung dihapus.
  Future<ScanCacheEntry?> get(String hash) async {
    final row = await (_db.select(_db.scanCache)
          ..where((t) => t.imageHash.equals(hash)))
        .getSingleOrNull();
    if (row == null) return null;
    if (_expired(row.createdAt)) {
      await (_db.delete(_db.scanCache)..where((t) => t.imageHash.equals(hash)))
          .go();
      return null;
    }
    return row;
  }

  Future<void> put(String hash, String resultJson, String model) =>
      _db.into(_db.scanCache).insertOnConflictUpdate(ScanCacheCompanion.insert(
            imageHash: hash,
            resultJson: resultJson,
            model: model,
            createdAt: Value(_clock()),
          ));

  /// Hapus semua entri yang lebih tua dari [ttl]. Mengembalikan jumlah baris terhapus.
  Future<int> purgeExpired() => (_db.delete(_db.scanCache)
        ..where((t) => t.createdAt.isSmallerThanValue(_clock().subtract(ttl))))
      .go();
}
