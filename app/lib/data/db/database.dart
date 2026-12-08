import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'database.g.dart';

// Jalankan: dart run build_runner build --delete-conflicting-outputs

/// Inventaris bahan. Foto TIDAK disimpan.
class PantryItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get catalogId => text().nullable()();
  TextColumn get name => text()();
  RealColumn get qty => real()();
  TextColumn get unit => text()();
  TextColumn get storage =>
      text().withDefault(const Constant('ruang'))(); // ruang|kulkas|beku
  DateTimeColumn get expiryDate => dateTime()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get source =>
      text().withDefault(const Constant('manual'))(); // scan|manual|belanja
  TextColumn get status =>
      text().withDefault(const Constant('active'))(); // active|used|discarded
  IntColumn get notifId => integer().nullable()();
}

class ShoppingItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get catalogId => text()();
  TextColumn get name => text()();
  RealColumn get needQty => real()();
  RealColumn get buyQty => real()();
  TextColumn get marketUnit => text()();
  IntColumn get unitPrice => integer().nullable()();
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
  TextColumn get recipeId => text().nullable()();
  BoolColumn get checked => boolean().withDefault(const Constant(false))();
  IntColumn get paidPrice => integer().nullable()();
  TextColumn get priceSource =>
      text().withDefault(const Constant('acuan'))(); // acuan|saya
}

class CookLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get recipeId => text()();
  DateTimeColumn get cookedAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get portions => integer().withDefault(const Constant(1))();
  TextColumn get usedJson => text()();
}

/// "Harga saya": diketik manual atau dari harga yang dibayar saat belanja.
class PriceOverrides extends Table {
  TextColumn get catalogId => text()();
  IntColumn get unitPrice => integer()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get origin =>
      text().withDefault(const Constant('edit'))(); // edit|struk

  @override
  Set<Column> get primaryKey => {catalogId};
}

@DataClassName('ScanCacheEntry')
class ScanCache extends Table {
  TextColumn get imageHash => text()();
  TextColumn get resultJson => text()();
  TextColumn get model => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {imageHash};
}

@DriftDatabase(
    tables: [PantryItems, ShoppingItems, CookLogs, PriceOverrides, ScanCache])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  // ---- Inventaris ----
  Stream<List<PantryItem>> watchActivePantry() => (select(pantryItems)
        ..where((t) => t.status.equals('active'))
        ..orderBy([(t) => OrderingTerm.asc(t.expiryDate)]))
      .watch();

  Future<int> addPantryItem(PantryItemsCompanion item) =>
      into(pantryItems).insert(item);

  Future<void> setPantryStatus(int id, String status) =>
      (update(pantryItems)..where((t) => t.id.equals(id)))
          .write(PantryItemsCompanion(status: Value(status)));

  /// Hapus permanen (salah input). Untuk "Urungkan", simpan [PantryItem]-nya
  /// lalu panggil [restorePantryItem].
  Future<void> deletePantryItem(int id) =>
      (delete(pantryItems)..where((t) => t.id.equals(id))).go();

  Future<void> restorePantryItem(PantryItem item) =>
      into(pantryItems).insertOnConflictUpdate(item);

  // ---- Belanja ----
  Stream<List<ShoppingItem>> watchShopping() =>
      (select(shoppingItems)..orderBy([(t) => OrderingTerm.asc(t.checked)]))
          .watch();
}

QueryExecutor _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'smartpantry.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final activePantryProvider = StreamProvider<List<PantryItem>>(
  (ref) => ref.watch(databaseProvider).watchActivePantry(),
);

final shoppingProvider = StreamProvider<List<ShoppingItem>>(
  (ref) => ref.watch(databaseProvider).watchShopping(),
);
