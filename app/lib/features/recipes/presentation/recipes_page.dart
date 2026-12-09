import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/motion.dart';
import '../../../core/expiry.dart';
import '../../../core/food_visuals.dart';
import '../../../core/money.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/recipe_scorer.dart';
import '../../shopping/data/shopping_repository.dart';
import '../../shopping/domain/shopping_calc.dart';
import '../data/cooking_repository.dart';
import '../domain/recipe_stock.dart';
import '../../mealprep/data/meal_prep_store.dart';
import 'plan_toggle.dart';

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

/// Filter bumbu dasar: kosong = semua; berisi = hanya bumbu terpilih. Lihat bumbu.json.
final recipeBumbuProvider = StateProvider<Set<String>>((ref) => const {});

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
    final bumbuFilter = ref.watch(recipeBumbuProvider);
    final bumbus =
        ref.watch(referenceDataProvider).valueOrNull?.bumbu ?? const {};
    final costs = filter == RecipeFilter.cheap
        ? ref.watch(recipeCostsProvider)
        : const <String, RecipeCost>{};

    return Scaffold(
      appBar: AppBar(title: const Text('Masak apa?')),
      bottomNavigationBar: const PlanBar(),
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
        if (bumbus.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(children: [
              Text('Bumbu:',
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              for (final b in bumbus.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    avatar: CircleAvatar(
                        radius: 6, backgroundColor: Color(b.color)),
                    label: Text(
                        b.name.replaceFirst('Bumbu ', '').split(' (').first),
                    selected: bumbuFilter.contains(b.id),
                    selectedColor: Color(b.color).withValues(alpha: 0.25),
                    showCheckmark: false,
                    onSelected: (on) =>
                        ref.read(recipeBumbuProvider.notifier).state = on
                            ? {...bumbuFilter, b.id}
                            : ({...bumbuFilter}..remove(b.id)),
                  ),
                ),
            ]),
          ),
        Expanded(
          child: ranked.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Gagal memuat resep: $e')),
            data: (all) {
              final list = applyRecipeFilter(all, filter, costs)
                  .where((e) =>
                      bumbuFilter.isEmpty || bumbuFilter.contains(e.$1.bumbu))
                  .toList();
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
                  return FadeSlideIn(
                    key: ValueKey(
                        'fade-${filter.name}-${bumbuFilter.join()}-${recipe.id}'),
                    index: i,
                    child: _RecipeCard(
                      recipe: recipe,
                      score: s,
                      catalog: catalog,
                      detail:
                          '${recipe.minutes} mnt · ${missing.isEmpty ? 'bahan lengkap' : 'kurang $missing'}',
                      cost: cost == null ? null : _costLabel(cost),
                      onTap: () => context.go('/masak/${recipe.id}'),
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

class _RecipeCard extends StatelessWidget {
  const _RecipeCard({
    required this.recipe,
    required this.score,
    required this.catalog,
    required this.detail,
    required this.cost,
    required this.onTap,
  });

  final Recipe recipe;
  final ScoredRecipe score;
  final Map<String, CatalogItem> catalog;
  final String detail;
  final String? cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kind = kindOf(recipe);
    final complete = score.available == score.required;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            RecipeArt(recipe: recipe, catalog: catalog, width: 76, height: 76),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(recipe.title,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(kind.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                          color: kind.gradient.last,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall),
                  if (cost != null)
                    Text(cost!, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: score.score.clamp(0, 1).toDouble()),
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) =>
                          LinearProgressIndicator(value: v, minHeight: 6),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (complete
                          ? theme.colorScheme.primary
                          : theme.colorScheme.tertiary)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${score.available}/${score.required}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: complete
                        ? theme.colorScheme.primary
                        : theme.colorScheme.tertiary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              PlanToggleButton(recipeId: recipe.id, size: 40, showSnack: false),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Bilah hijau "Rencana (n) →" di bawah daftar resep; muncul bila rencana berisi.
class PlanBar extends ConsumerWidget {
  const PlanBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(cookPlanProvider).valueOrNull?.recipeIds.length ?? 0;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      transitionBuilder: (c, a) => SizeTransition(
          sizeFactor: a,
          child: FadeTransition(opacity: a, child: c)),
      child: n == 0
          ? const SizedBox(width: double.infinity, key: ValueKey(0))
          : Padding(
              key: const ValueKey(1),
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Material(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => context.go('/masak/rencana'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    child: Row(children: [
                      Icon(Icons.checklist_rounded, color: scheme.onPrimary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Rencana ($n)',
                            style: TextStyle(
                                color: scheme.onPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w800)),
                      ),
                      Icon(Icons.arrow_forward_rounded,
                          color: scheme.onPrimary),
                    ]),
                  ),
                ),
              ),
            ),
    );
  }
}
