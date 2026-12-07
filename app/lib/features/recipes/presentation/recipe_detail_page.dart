import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/reference_data.dart';
import '../../../services/recipe_scorer.dart';
import 'recipes_page.dart';

/// Detail resep: foto + kredit, bahan ada/kurang, langkah, dan "Resep serupa" (vector search).
class RecipeDetailPage extends ConsumerWidget {
  const RecipeDetailPage({super.key, required this.recipeId});

  final String recipeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final ranked = ref.watch(rankedRecipesProvider).valueOrNull ?? const [];
    if (data == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final byId = {for (final r in data.recipes) r.id: r};
    final recipe = byId[recipeId];
    if (recipe == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Resep tidak ditemukan.')));
    }
    final missing = {
      for (final (r, s) in ranked)
        if (r.id == recipeId) ...s.missing,
    };
    final similar = similarRecipes(recipeId, {for (final r in data.recipes) r.id: r.emb});

    return Scaffold(
      appBar: AppBar(title: Text(recipe.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (recipe.image != null) _RecipePhoto(image: recipe.image!),
          Text('${recipe.minutes} menit · ${recipe.portions} porsi'),
          const SizedBox(height: 16),
          Text('Bahan', style: Theme.of(context).textTheme.titleMedium),
          for (final ing in recipe.ingredients)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                missing.contains(ing.catalogId) ? Icons.remove_circle_outline : Icons.check_circle,
                color: missing.contains(ing.catalogId) ? Theme.of(context).colorScheme.error : null,
              ),
              title: Text(data.catalog[ing.catalogId]?.name ?? ing.catalogId),
              trailing: Text('${ing.qty} ${ing.unit}${ing.optional ? ' (opsional)' : ''}'),
            ),
          const SizedBox(height: 16),
          Text('Langkah', style: Theme.of(context).textTheme.titleMedium),
          for (var i = 0; i < recipe.steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${i + 1}. ${recipe.steps[i]}'),
            ),
          const SizedBox(height: 8),
          Text('Sumber: ${recipe.source}', style: Theme.of(context).textTheme.bodySmall),
          // TODO(MKM): tombol "Masak sekarang" (kurangi stok + cook_logs) dan "Tambah kekurangan ke belanja".
          if (similar.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Resep serupa', style: Theme.of(context).textTheme.titleMedium),
            for (final n in similar)
              if (byId[n.id] != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(byId[n.id]!.title),
                  subtitle: Text('kemiripan ${(n.similarity * 100).round()}%'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/resep/${n.id}'),
                ),
          ],
        ],
      ),
    );
  }
}

class _RecipePhoto extends StatelessWidget {
  const _RecipePhoto({required this.image});

  final RecipeImage image;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.asset(
              image.assetPath,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: Colors.black12,
                child: Center(child: Icon(Icons.restaurant, size: 48)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text('Foto: ${image.credit} · ${image.license}', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
