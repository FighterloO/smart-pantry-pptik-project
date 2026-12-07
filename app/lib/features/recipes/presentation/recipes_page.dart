import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/expiry.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/recipe_scorer.dart';

/// Daftar resep terurut dengan skor Bagian 6.4.
final rankedRecipesProvider = Provider<AsyncValue<List<(Recipe, ScoredRecipe)>>>((ref) {
  final refData = ref.watch(referenceDataProvider);
  final pantry = ref.watch(activePantryProvider);
  if (refData.isLoading || pantry.isLoading) return const AsyncLoading();
  if (refData.hasError) return AsyncError(refData.error!, refData.stackTrace ?? StackTrace.current);
  if (pantry.hasError) return AsyncError(pantry.error!, pantry.stackTrace ?? StackTrace.current);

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
        .where((i) => !i.optional && !(data.catalog[i.catalogId]?.staple ?? false))
        .map((i) => i.catalogId)
        .toList();
    return (r, scoreRecipe(ScoreInput(recipeId: r.id, requiredIds: req, recipeEmb: r.emb), urgency, pv));
  }).toList()
    ..sort((a, b) => b.$2.score.compareTo(a.$2.score));
  return AsyncData(ranked);
});

class RecipesPage extends ConsumerWidget {
  const RecipesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranked = ref.watch(rankedRecipesProvider);
    final catalog = ref.watch(referenceDataProvider).valueOrNull?.catalog ?? const {};

    return Scaffold(
      appBar: AppBar(title: const Text('Masak apa hari ini?')),
      body: ranked.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat resep: $e')),
        data: (list) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final (recipe, s) = list[i];
            final missing = s.missing.map((id) => catalog[id]?.name ?? id).join(', ');
            return Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                title: Text(recipe.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${recipe.minutes} mnt · ${missing.isEmpty ? 'bahan lengkap' : 'kurang $missing'}'),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: s.score.clamp(0, 1).toDouble()),
                ]),
                trailing: Text('${s.available}/${s.required}'),
                onTap: () => context.go('/resep/${recipe.id}'),
              ),
            );
          },
        ),
      ),
    );
  }
}
