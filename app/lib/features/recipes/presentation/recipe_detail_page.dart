import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/motion.dart';
import '../../../core/food_visuals.dart';
import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../../services/notification_service.dart';
import '../../../services/recipe_scorer.dart';
import '../../shopping/data/shopping_repository.dart';
import '../../shopping/domain/shopping_calc.dart';
import '../data/cooking_repository.dart';
import '../domain/recipe_stock.dart';

/// Detail resep: foto + kredit, bahan ada/kurang, langkah, "Masak sekarang" /
/// "Tambah kekurangan ke belanja", dan "Resep serupa" (vector search).
class RecipeDetailPage extends ConsumerStatefulWidget {
  const RecipeDetailPage({super.key, required this.recipeId});

  final String recipeId;

  @override
  ConsumerState<RecipeDetailPage> createState() => _RecipeDetailPageState();
}

class _RecipeDetailPageState extends ConsumerState<RecipeDetailPage> {
  int? _portions;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final stock = ref.watch(stockRowsProvider).valueOrNull;
    if (data == null || stock == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final byId = {for (final r in data.recipes) r.id: r};
    final recipe = byId[widget.recipeId];
    if (recipe == null) {
      return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('Resep tidak ditemukan.')));
    }
    final portions = _portions ?? recipe.portions;
    final plan = planRecipe(
      recipe: recipe,
      portions: portions,
      catalog: data.catalog,
      stock: stock,
      now: DateTime.now(),
    );
    final similar = similarRecipes(
        widget.recipeId, {for (final r in data.recipes) r.id: r.emb});
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(recipe.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (recipe.image != null)
            _RecipePhoto(image: recipe.image!)
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: LayoutBuilder(
                builder: (_, c) => RecipeArt(
                  recipe: recipe,
                  catalog: data.catalog,
                  width: c.maxWidth,
                  height: 170,
                  radius: 24,
                ),
              ),
            ),
          Text(kindOf(recipe).label,
              style: theme.textTheme.labelLarge?.copyWith(
                  color: kindOf(recipe).gradient.last,
                  fontWeight: FontWeight.w800)),
          Text('${recipe.minutes} menit · resep asli ${recipe.portions} porsi'),
          const SizedBox(height: 8),
          Row(children: [
            const Text('Porsi'),
            IconButton(
              tooltip: 'Kurangi porsi',
              onPressed: portions > 1
                  ? () => setState(() => _portions = portions - 1)
                  : null,
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text('$portions', style: theme.textTheme.titleMedium),
            IconButton(
              tooltip: 'Tambah porsi',
              onPressed: portions < 20
                  ? () => setState(() => _portions = portions + 1)
                  : null,
              icon: const Icon(Icons.add_circle_outline),
            ),
          ]),
          const SizedBox(height: 8),
          Text('Bahan', style: theme.textTheme.titleMedium),
          for (var i = 0; i < plan.needs.length; i++)
            FadeSlideIn(
              index: i,
              child: _IngredientTile(
                need: plan.needs[i],
                category: data.catalog[plan.needs[i].catalogId]?.category,
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: plan.canCook
                ? FilledButton.icon(
                    onPressed: _busy ? null : () => _cook(recipe, plan),
                    icon: const Icon(Icons.soup_kitchen),
                    label: const Text('Masak sekarang'),
                  )
                : FilledButton.tonalIcon(
                    onPressed:
                        _busy ? null : () => _addShortage(recipe, plan, data),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Tambah kekurangan ke belanja'),
                  ),
          ),
          const SizedBox(height: 16),
          Text('Langkah', style: theme.textTheme.titleMedium),
          for (var i = 0; i < recipe.steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text('${i + 1}',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onPrimaryContainer)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(recipe.steps[i])),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text('Sumber: ${recipe.source}', style: theme.textTheme.bodySmall),
          if (similar.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Resep serupa', style: theme.textTheme.titleMedium),
            for (final n in similar)
              if (byId[n.id] != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: RecipeArt(
                    recipe: byId[n.id]!,
                    catalog: data.catalog,
                    width: 48,
                    height: 48,
                    radius: 12,
                  ),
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

  Future<void> _cook(Recipe recipe, RecipeStockPlan plan) async {
    final unchecked = plan.needs.where((n) => n.uncomparable).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Masak ${plan.portions} porsi?'),
        content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Stok yang akan dikurangi:'),
                const SizedBox(height: 8),
                if (plan.deductions.isEmpty)
                  const Text('— tidak ada stok yang tercatat untuk resep ini'),
                for (final d in plan.deductions)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text('• ${d.name}: −${formatQty(d.take, d.unit)} '
                        '${d.usedUp ? '(habis)' : '(sisa ${formatQty(d.remaining, d.unit)})'}'),
                  ),
                if (unchecked.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Tidak dikurangi otomatis karena satuan stok berbeda: '
                      '${unchecked.map((n) => n.name).join(', ')}. Ubah manual di tab Dapur bila perlu.'),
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
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(cookingRepositoryProvider).cook(
            recipeId: recipe.id,
            plan: plan,
            cancelReminder: NotificationService.instance.cancel,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Selamat memasak! Stok dikurangi dan ${recipe.title} masuk riwayat masak.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addShortage(
      Recipe recipe, RecipeStockPlan plan, ReferenceData data) async {
    setState(() => _busy = true);
    try {
      final myPrices = await ref.read(myPricesProvider.future);
      final lines = shortageLines(
        recipe: recipe,
        plan: plan,
        catalog: data.catalog,
        myPrices: myPrices,
        prices: data.prices,
      );
      await ref.read(shoppingRepositoryProvider).addLines(
            lines,
            catalog: data.catalog,
            myPrices: myPrices,
            prices: data.prices,
          );
      if (!mounted) return;
      final noPrice = lines.where((l) => !l.hasPrice).length;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${lines.length} bahan masuk daftar belanja'
            '${noPrice > 0 ? ' · $noPrice belum ada harga' : ''}'),
        action: SnackBarAction(
            label: 'Lihat', onPressed: () => context.go('/belanja')),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _IngredientTile extends StatelessWidget {
  const _IngredientTile({required this.need, this.category});

  final IngredientNeed need;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final short = need.isShort;
    final tags = [
      if (need.optional) 'opsional',
      if (need.staple) 'bumbu dasar',
    ];
    String? subtitle;
    if (need.uncomparable) {
      subtitle = 'ada di dapur (satuan berbeda, cek manual)';
    } else if (short) {
      subtitle = need.have > 0
          ? 'ada ${formatQty(need.have, need.unit)}, kurang ${formatQty(need.shortage, need.unit)}'
          : 'tidak ada di dapur';
    }
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Stack(clipBehavior: Clip.none, children: [
        IngredientAvatar(
            catalogId: need.catalogId, category: category, size: 40),
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(
              short ? Icons.remove_circle : Icons.check_circle,
              size: 18,
              color: short
                  ? (need.isRequired ? error : Theme.of(context).hintColor)
                  : Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ]),
      title: Text(need.name + (tags.isEmpty ? '' : ' (${tags.join(', ')})')),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: Text(formatQty(need.need, need.unit)),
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
        Text('Foto: ${image.credit} · ${image.license}',
            style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
