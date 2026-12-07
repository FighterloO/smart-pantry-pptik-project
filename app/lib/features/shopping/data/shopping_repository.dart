import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../domain/shopping_calc.dart';

/// "Harga saya" per catalogId, langsung dari tabel `price_overrides`.
final myPricesProvider = StreamProvider<Map<String, MyPrice>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.priceOverrides).watch().map((rows) => {
        for (final r in rows)
          r.catalogId: MyPrice(unitPrice: r.unitPrice, updatedAt: r.updatedAt),
      });
});

/// Penjadwal pengingat H-2 (diganti tiruan di test). Mengembalikan true bila terjadwal.
typedef ScheduleReminder = Future<bool> Function(
    int id, String name, DateTime expiry);

/// Operasi tulis daftar belanja (UC09–UC11).
class ShoppingRepository {
  ShoppingRepository(this.db);

  final AppDatabase db;

  /// Tambahkan baris belanja. Bahan yang sudah ada di daftar (belum dicentang,
  /// satuan pasar sama) digabung: kebutuhan dijumlah lalu jumlah beli dihitung ulang.
  Future<void> addLines(
    List<ShoppingLine> lines, {
    required Map<String, CatalogItem> catalog,
    required Map<String, MyPrice> myPrices,
    required Map<String, PriceEntry> prices,
  }) {
    return db.transaction(() async {
      for (final line in lines) {
        final existing = await (db.select(db.shoppingItems)
              ..where((t) =>
                  t.catalogId.equals(line.catalogId) &
                  t.checked.equals(false) &
                  t.marketUnit.equals(line.marketUnit))
              ..limit(1))
            .getSingleOrNull();
        final item = catalog[line.catalogId];
        if (existing != null && item != null) {
          final merged = lineFor(
            item: item,
            needMarket: existing.needQty + line.needQty,
            price: quotePrice(item, myPrices, prices),
          );
          await (db.update(db.shoppingItems)
                ..where((t) => t.id.equals(existing.id)))
              .write(
            ShoppingItemsCompanion(
              needQty: Value(merged.needQty),
              buyQty: Value(merged.buyQty),
              unitPrice: Value(merged.unitPrice),
              subtotal: Value(merged.subtotal ?? 0),
              priceSource: Value(merged.priceSource),
            ),
          );
        } else {
          await db.into(db.shoppingItems).insert(ShoppingItemsCompanion.insert(
                catalogId: line.catalogId,
                name: line.name,
                needQty: line.needQty,
                buyQty: line.buyQty,
                marketUnit: line.marketUnit,
                unitPrice: Value(line.unitPrice),
                subtotal: Value(line.subtotal ?? 0),
                recipeId: Value(line.recipeId),
                priceSource: Value(line.priceSource),
              ));
        }
      }
    });
  }

  /// Simpan "harga saya" (per 1 satuan pasar) dan hitung ulang subtotal baris bahan itu.
  Future<void> setMyPrice(String catalogId, int unitPrice,
      {String origin = 'edit', DateTime? now}) {
    return db.transaction(() async {
      await db
          .into(db.priceOverrides)
          .insertOnConflictUpdate(PriceOverridesCompanion.insert(
            catalogId: catalogId,
            unitPrice: unitPrice,
            origin: Value(origin),
            updatedAt: Value(now ?? DateTime.now()),
          ));
      final rows = await (db.select(db.shoppingItems)
            ..where((t) => t.catalogId.equals(catalogId)))
          .get();
      for (final r in rows) {
        await (db.update(db.shoppingItems)..where((t) => t.id.equals(r.id)))
            .write(ShoppingItemsCompanion(
          unitPrice: Value(unitPrice),
          subtotal: Value(roundTo100(r.buyQty * unitPrice)),
          priceSource: const Value('saya'),
        ));
      }
    });
  }

  Future<void> setChecked(int id, bool checked) =>
      (db.update(db.shoppingItems)..where((t) => t.id.equals(id)))
          .write(ShoppingItemsCompanion(checked: Value(checked)));

  Future<void> remove(int id) =>
      (db.delete(db.shoppingItems)..where((t) => t.id.equals(id))).go();

  /// "Selesai belanja": item tercentang masuk `pantry_items` (source `belanja`,
  /// tanggal dari umur simpan katalog) lalu keluar dari daftar. [paid] = harga yang
  /// benar-benar dibayar untuk seluruh baris (opsional); disimpan sebagai harga saya per satuan.
  /// Mengembalikan banyak item yang dipindahkan.
  Future<int> finish({
    required Map<String, CatalogItem> catalog,
    Map<int, int> paid = const {},
    DateTime? now,
    ScheduleReminder? schedule,
  }) async {
    final today = now ?? DateTime.now();
    final added = <(int, String, DateTime)>[];
    final count = await db.transaction(() async {
      final rows = await (db.select(db.shoppingItems)
            ..where((t) => t.checked.equals(true)))
          .get();
      for (final r in rows) {
        final item = catalog[r.catalogId];
        final (storage, days) = storageFor(item);
        final expiry = DateTime(today.year, today.month, today.day + days);
        final id =
            await db.into(db.pantryItems).insert(PantryItemsCompanion.insert(
                  catalogId: Value(r.catalogId),
                  name: r.name,
                  qty: r.buyQty,
                  unit: r.marketUnit,
                  storage: Value(storage),
                  expiryDate: expiry,
                  addedAt: Value(today),
                  source: const Value('belanja'),
                ));
        added.add((id, r.name, expiry));
        final p = paid[r.id];
        if (p != null && p > 0 && r.buyQty > 0) {
          await db
              .into(db.priceOverrides)
              .insertOnConflictUpdate(PriceOverridesCompanion.insert(
                catalogId: r.catalogId,
                unitPrice: (p / r.buyQty).round(),
                origin: const Value('struk'),
                updatedAt: Value(today),
              ));
        }
      }
      await (db.delete(db.shoppingItems)..where((t) => t.checked.equals(true)))
          .go();
      return rows.length;
    });
    if (schedule != null) {
      for (final (id, name, expiry) in added) {
        if (await schedule(id, name, expiry)) {
          await (db.update(db.pantryItems)..where((t) => t.id.equals(id)))
              .write(PantryItemsCompanion(notifId: Value(id)));
        }
      }
    }
    return count;
  }
}

/// Tempat simpan bawaan: kulkas bila di sana bahan lebih awet, selain itu suhu ruang.
(String, int) storageFor(CatalogItem? item) {
  if (item == null) return ('ruang', 3);
  return item.shelfDaysFridge > item.shelfDaysRoom
      ? ('kulkas', item.shelfDaysFridge)
      : ('ruang', item.shelfDaysRoom);
}

final shoppingRepositoryProvider = Provider<ShoppingRepository>(
  (ref) => ShoppingRepository(ref.watch(databaseProvider)),
);
