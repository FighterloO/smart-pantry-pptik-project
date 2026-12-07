import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/database.dart';
import '../domain/recipe_stock.dart';

/// Stok aktif dalam bentuk ringkas untuk [planRecipe].
final stockRowsProvider = Provider<AsyncValue<List<StockRow>>>((ref) {
  return ref.watch(activePantryProvider).whenData((items) => [
        for (final it in items) stockRowOf(it),
      ]);
});

StockRow stockRowOf(PantryItem it) => StockRow(
      id: it.id,
      catalogId: it.catalogId,
      name: it.name,
      qty: it.qty,
      unit: it.unit,
      expiryDate: it.expiryDate,
      notifId: it.notifId,
    );

/// "Masak sekarang" (UC08): kurangi stok, bahan habis → `used` + batalkan pengingat, catat `cook_logs`.
class CookingRepository {
  CookingRepository(this.db);

  final AppDatabase db;

  Future<void> cook({
    required String recipeId,
    required RecipeStockPlan plan,
    Future<void> Function(int notifId)? cancelReminder,
    DateTime? now,
  }) async {
    await db.transaction(() async {
      for (final d in plan.deductions) {
        await (db.update(db.pantryItems)..where((t) => t.id.equals(d.pantryId)))
            .write(
          PantryItemsCompanion(
            qty: Value(d.usedUp ? 0 : d.remaining),
            status: d.usedUp ? const Value('used') : const Value.absent(),
          ),
        );
      }
      await db.into(db.cookLogs).insert(CookLogsCompanion.insert(
            recipeId: recipeId,
            portions: Value(plan.portions),
            cookedAt: Value(now ?? DateTime.now()),
            usedJson: jsonEncode([for (final d in plan.deductions) d.toJson()]),
          ));
    });
    if (cancelReminder != null) {
      for (final d in plan.deductions) {
        if (d.usedUp && d.notifId != null) await cancelReminder(d.notifId!);
      }
    }
  }
}

final cookingRepositoryProvider = Provider<CookingRepository>(
  (ref) => CookingRepository(ref.watch(databaseProvider)),
);
