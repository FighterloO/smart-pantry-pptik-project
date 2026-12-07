import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/expiry.dart';
import '../../../core/money.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/recipe_scorer.dart';
import '../../shopping/data/shopping_repository.dart';
import '../../shopping/domain/shopping_calc.dart';
import '../data/cooking_repository.dart';
import '../domain/recipe_stock.dart';

/// Daftar resep terurut dengan skor Bagian 6.4.
final rankedRecipesProvider =
    Provider<AsyncValue<List<(Recipe, ScoredRecipe)>>>((ref) {
  final refData = ref.watch(referenceDataProvider);
  final pantry = ref.watch(activePantryProvider);
  if (refData.isLoading || pantry.isLoading) return const AsyncLoading();
  if (refData.hasError) {
    return AsyncError(refData.error!, refData.stackTrace ?? StackTrace.current);
  }
  if (pantry.hasError) {
    return AsyncError(pantry.error!, pantry.stackTrace ?? StackTrace.current);
  }

  final data = refData.requireValue;
  final now = DateTime.now();

  // u(d) tertinggi per bahan katalog yang ada di dapur
  final urgency = <String, double>{};
  for (final it in pantry.requireValue) {
    final id = it.catalogId;
    if (id == null) continue;
    final u = urgencyFor(daysLeft(it.expiryDate, now));
    if (u > (urgency[id] ?? 0)) urgency[id] = u;
  }
  final embs = {for (final c in data.catalog.values) c.id: c.emb};
  final pv = pantryVector(urgency, embs);

  final ranked = data.recipes.map((r) {
    final req = r.ingredients
        .where(
            (i) => !i.optional && !(data.catalog[i.catalogId]?.staple ?? false))
        .map((i) => i.catalogId)
        .toList();
    return (
      r,
      scoreRecipe(
          ScoreInput(recipeId: r.id, requiredIds: req, recipeEmb: r.emb),
          urgency,
          pv)
    );
  }).toList()
    ..sort((a, b) => b.$2.score.compareTo(a.$2.score));
  return AsyncData(ranked);
});

/// Estimasi biaya kekurangan per resep (porsi asli resep), untuk "Paling hemat".
final recipeCostsProvider = Provider<Map<String, RecipeCost>>((ref) {
  final data = ref.watch(referenceDataProvider).valueOrNull;
  final stock = ref.watch(stockRowsProvider).valueOrNull;
  final myPrices =
      ref.watch(myPricesProvider).valueOrNull ?? const <String, MyPrice>{};
  if (data == null || stock == null) return const {};
  final now = DateTime.now();
  return {
    for (final r in data.recipes)
      r.id: costOf(shortageLines(
        recipe: r,
        plan: planRecipe(
            recipe: r,
            portions: r.portions,
            catalog: data.catalog,
            stock: stock,
            now: now),
        catalog: data.catalog,
        myPrices: myPrices,
        prices: data.prices,
      )),
  };
});

enum RecipeFilter {
  urgent('Hampir basi dulu'),
  complete('Bahan lengkap'),
  cheap('Paling hemat');

  const RecipeFilter(this.label);

  final String label;
}

/// Ambang cakupan untuk filter "Bahan lengkap".
const completeCoverage = 0.6;

final recipeFilterProvider =
    StateProvider<RecipeFilter>((ref) => RecipeFilter.urgent);

/// Terapkan filter tab Resep pada daftar yang sudah diurutkan skor.
List<(Recipe, ScoredRecipe)> applyRecipeFilter(
  List<(Recipe, ScoredRecipe)> ranked,
  RecipeFilter filter,
  Map<String, RecipeCost> costs,
) {
  if (filter == RecipeFilter.urgent) return ranked;
  if (filter == RecipeFilter.complete) {
    return ranked
        .where((e) => e.$2.coverage >= completeCoverage - 1e-9)
        .toList()
      ..sort((a, b) {
        final c = b.$2.coverage.compareTo(a.$2.coverage);
        return c != 0 ? c : b.$2.score.compareTo(a.$2.score);
      });
  }
  // Paling hemat — sort stabil: urutan skor dipertahankan untuk biaya yang sama
  final indexed = [for (var i = 0; i < ranked.length; i++) (i, ranked[i])];
  indexed.sort((a, b) {
    final c = compareCost(costs[a.$2.$1.id] ?? RecipeCost.free,
        costs[b.$2.$1.id] ?? RecipeCost.free);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

class RecipesPage extends ConsumerWidget {
  const RecipesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranked = ref.watch(rankedRecipesProvider);
    final catalog =
        ref.watch(referenceDataProvider).valueOrNull?.catalog ?? const {};
    final filter = ref.watch(recipeFilterProvider);
    final costs = filter == RecipeFilter.cheap
        ? ref.watch(recipeCostsProvider)
        : const <String, RecipeCost>{};

    return Scaffold(
      appBar: AppBar(title: const Text('Masak apa hari ini?')),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(children: [
            for (final f in RecipeFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f.label),
                  selected: f == filter,
                  onSelected: (_) =>
                      ref.read(recipeFilterProvider.notifier).state = f,
                ),
              ),
          ]),
        ),
        Expanded(
          child: ranked.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Gagal memuat resep: $e')),
            data: (all) {
              final list = applyRecipeFilter(all, filter, costs);
              if (list.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                        'Belum ada resep dengan bahan yang cukup lengkap. Coba filter lain.',
                        textAlign: TextAlign.center),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final (recipe, s) = list[i];
                  final missing =
                      s.missing.map((id) => catalog[id]?.name ?? id).join(', ');
                  final cost = costs[recipe.id];
                  return Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      title: Text(recipe.title,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${recipe.minutes} mnt · ${missing.isEmpty ? 'bahan lengkap' : 'kurang $missing'}'),
                            if (cost != null) Text(_costLabel(cost)),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                                value: s.score.clamp(0, 1).toDouble()),
                          ]),
                      trailing: Text('${s.available}/${s.required}'),
                      onTap: () => context.go('/resep/${recipe.id}'),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }

  static String _costLabel(RecipeCost c) {
    if (c.items == 0) return 'tidak perlu belanja';
    final base = 'belanja ≈ ${formatRupiah(c.total)}';
    return c.missingPrices == 0
        ? base
        : '$base + ${c.missingPrices} bahan belum ada harga';
  }
}
