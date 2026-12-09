import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../../services/notification_service.dart';
import '../../mealprep/data/meal_prep_store.dart';
import '../data/cooking_repository.dart';
import '../domain/recipe_stock.dart';

/// Rencana stok untuk [recipe] dengan stok dapur saat ini (null bila data belum siap).
RecipeStockPlan? currentStockPlan(WidgetRef ref, Recipe recipe,
    {int? portions}) {
  final data = ref.read(referenceDataProvider).valueOrNull;
  final stock = ref.read(stockRowsProvider).valueOrNull;
  if (data == null || stock == null) return null;
  return planRecipe(
    recipe: recipe,
    portions: portions ?? recipe.portions,
    catalog: data.catalog,
    stock: stock,
    now: DateTime.now(),
  );
}

/// Konfirmasi lalu masak: stok dapur dikurangi, masuk riwayat masak, dan bila
/// resep ada di rencana langkahnya ikut dicentang. Mengembalikan true bila dimasak.
Future<bool> confirmAndCook(
  BuildContext context,
  WidgetRef ref,
  Recipe recipe, {
  int? portions,
}) async {
  final plan = currentStockPlan(ref, recipe, portions: portions);
  if (plan == null) return false;
  final unchecked = plan.needs.where((n) => n.uncomparable).toList();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.soup_kitchen_rounded),
      title: Text('Masak ${plan.portions} porsi?'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan.deductions.isEmpty)
                const Text('Tidak ada stok dapur yang dikurangi.')
              else ...[
                const Row(children: [
                  Icon(Icons.kitchen_rounded, size: 18),
                  SizedBox(width: 6),
                  Text('Stok berkurang',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 6),
              ],
              for (final d in plan.deductions)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('• ${d.name}: −${formatQty(d.take, d.unit)} '
                      '${d.usedUp ? '(habis)' : '(sisa ${formatQty(d.remaining, d.unit)})'}'),
                ),
              if (unchecked.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Satuan berbeda, ubah manual di Dapur: '
                    '${unchecked.map((n) => n.name).join(', ')}.'),
              ],
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Masak')),
      ],
    ),
  );
  if (ok != true) return false;
  await ref.read(cookingRepositoryProvider).cook(
        recipeId: recipe.id,
        plan: plan,
        cancelReminder: NotificationService.instance.cancel,
      );
  final cookPlan = ref.read(cookPlanProvider).valueOrNull;
  if (cookPlan != null && cookPlan.contains(recipe.id)) {
    await ref.read(cookPlanProvider.notifier).markDone(recipe.id);
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('🍳 ${recipe.title} · stok dikurangi')),
    );
  }
  return true;
}
