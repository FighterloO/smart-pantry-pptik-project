import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/motion.dart';
import '../../../core/food_visuals.dart';
import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../recipes/data/cooking_repository.dart';
import '../../recipes/domain/recipe_stock.dart';
import '../../shopping/data/shopping_repository.dart';
import '../../shopping/domain/shopping_calc.dart';
import '../data/meal_prep_store.dart';
import '../domain/meal_prep.dart';

/// Tab Meal Prep: pilih bumbu dasar → pilih masakan → kerjakan rencana.
class MealPrepPage extends ConsumerWidget {
  const MealPrepPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final plan = ref.watch(mealPrepProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Meal Prep')),
      body: data == null || plan.isLoading
          ? const Center(child: CircularProgressIndicator())
          : plan.valueOrNull == null ||
                  data.bumbu[plan.valueOrNull!.bumbuId] == null
              ? _BumbuPicker(data: data)
              : _PlanView(plan: plan.requireValue!, data: data),
    );
  }
}

// ---------------------------------------------------------------- pilih bumbu

class _BumbuPicker extends StatelessWidget {
  const _BumbuPicker({required this.data});

  final ReferenceData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = data.bumbu.values.toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Text('Bikin bumbu sekali, masak banyak menu',
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text(
            'Pilih bumbu dasar, lalu pilih masakan untuk beberapa hari ke depan. '
            'SmartPantry menghitung total bumbunya, daftar belanja, dan urutan kerjanya.'),
        const SizedBox(height: 16),
        for (var i = 0; i < list.length; i++)
          FadeSlideIn(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: BumbuCard(
                bumbu: list[i],
                recipeCount: recipesForBumbu(list[i].id, data.recipes).length,
                onTap: () => context.go('/prep/bumbu/${list[i].id}'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Kartu satu bumbu dasar (dipakai juga di Beranda).
class BumbuCard extends StatelessWidget {
  const BumbuCard({
    super.key,
    required this.bumbu,
    required this.recipeCount,
    required this.onTap,
  });

  final Bumbu bumbu;
  final int recipeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(bumbu.color);
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(16)),
              alignment: Alignment.center,
              child: const Icon(Icons.blender, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(bumbu.name,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(bumbu.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 4),
                  Text('$recipeCount masakan',
                      style:
                          TextStyle(color: color, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: color),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------ pilih resep satu bumbu

/// /prep/bumbu/:id — centang masakan untuk rencana.
class BumbuRecipesPage extends ConsumerStatefulWidget {
  const BumbuRecipesPage({super.key, required this.bumbuId});

  final String bumbuId;

  @override
  ConsumerState<BumbuRecipesPage> createState() => _BumbuRecipesPageState();
}

class _BumbuRecipesPageState extends ConsumerState<BumbuRecipesPage> {
  Set<String>? _picked;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final stock = ref.watch(stockRowsProvider).valueOrNull;
    final current = ref.watch(mealPrepProvider).valueOrNull;
    final bumbu = data?.bumbu[widget.bumbuId];
    if (data == null || bumbu == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final recipes = recipesForBumbu(bumbu.id, data.recipes);
    // Awal: lanjutkan pilihan rencana yang sama, kalau tidak pilih 3 pertama.
    _picked ??= current?.bumbuId == bumbu.id
        ? current!.recipeIds.toSet()
        : recipes.take(3).map((r) => r.id).toSet();
    final picked = _picked!;
    final color = Color(bumbu.color);
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: Text(bumbu.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(bumbu.summary),
          const SizedBox(height: 12),
          Text('Pilih masakan (${picked.length} dipilih)',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final r in recipes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: CheckboxListTile(
                  value: picked.contains(r.id),
                  activeColor: color,
                  onChanged: (v) => setState(
                      () => v! ? picked.add(r.id) : picked.remove(r.id)),
                  secondary: RecipeArt(
                      recipe: r, catalog: data.catalog, width: 56, height: 56),
                  title: Text(r.title,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(_stockText(r, data, stock, now)),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: color, minimumSize: const Size.fromHeight(52)),
            onPressed: picked.isEmpty
                ? null
                : () async {
                    final ordered = [
                      for (final r in recipes)
                        if (picked.contains(r.id)) r.id
                    ];
                    await ref.read(mealPrepProvider.notifier).save(
                          current?.bumbuId == bumbu.id
                              ? current!.copyWith(recipeIds: ordered)
                              : MealPrepPlan(
                                  bumbuId: bumbu.id,
                                  recipeIds: ordered,
                                  createdAt: DateTime.now()),
                        );
                    if (context.mounted) context.go('/prep');
                  },
            icon: const Icon(Icons.check),
            label: Text(picked.isEmpty
                ? 'Pilih minimal 1 masakan'
                : 'Buat rencana ${picked.length} masakan'),
          ),
        ),
      ),
    );
  }

  String _stockText(
      Recipe r, ReferenceData data, List<StockRow>? stock, DateTime now) {
    final base = '${r.minutes} mnt';
    if (stock == null) return base;
    final missing = planRecipe(
            recipe: r,
            portions: r.portions,
            catalog: data.catalog,
            stock: stock,
            now: now)
        .missingRequired;
    return missing.isEmpty
        ? '$base · bahan lengkap'
        : '$base · kurang ${missing.map((n) => n.name).join(', ')}';
  }
}

// ------------------------------------------------------------- rencana aktif

class _PlanView extends ConsumerStatefulWidget {
  const _PlanView({required this.plan, required this.data});

  final MealPrepPlan plan;
  final ReferenceData data;

  @override
  ConsumerState<_PlanView> createState() => _PlanViewState();
}

class _PlanViewState extends ConsumerState<_PlanView> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final data = widget.data;
    final bumbu = data.bumbu[plan.bumbuId]!;
    final byId = {for (final r in data.recipes) r.id: r};
    final recipes = [
      for (final id in plan.recipeIds)
        if (byId[id] != null) byId[id]!
    ];
    final color = Color(bumbu.color);
    final totals = bumbuTotals(bumbu, recipes, data.catalog);
    final shares = bumbuShares(bumbu, recipes, data.catalog);
    final steps = 1 + recipes.length;
    final doneCount = (plan.done.contains('bumbu') ? 1 : 0) +
        recipes.where((r) => plan.done.contains(r.id)).length;
    final notifier = ref.read(mealPrepProvider.notifier);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        // Ringkasan + progres
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color, Color.lerp(color, Colors.black, 0.25)!],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Rencana ${bumbu.name}',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                  '${recipes.length} masakan · $doneCount dari $steps langkah selesai',
                  style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: steps == 0 ? 0 : doneCount / steps,
                  minHeight: 8,
                  color: Colors.white,
                  backgroundColor: Colors.white24,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Langkah 1: bumbu
        _StepHeader(
          number: 1,
          title: 'Buat ${bumbu.name.toLowerCase()} sekali',
          done: plan.done.contains('bumbu'),
          color: color,
          onToggle: () => notifier.toggleDone('bumbu'),
        ),
        Card(
          margin: const EdgeInsets.only(top: 8),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Bahan bumbu (total semua masakan)',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                for (final l in totals)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      IngredientAvatar(
                          catalogId: l.catalogId,
                          category: data.catalog[l.catalogId]?.category,
                          size: 30),
                      const SizedBox(width: 10),
                      Expanded(child: Text(l.name)),
                      Text(formatQty(l.qty, l.unit),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                const Divider(height: 22),
                const Text('Cara membuat',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                for (var i = 0; i < bumbu.steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('${i + 1}. ${bumbu.steps[i]}'),
                  ),
                const SizedBox(height: 8),
                Row(children: [
                  Icon(Icons.ac_unit, size: 16, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                      child: Text(bumbu.storage,
                          style: Theme.of(context).textTheme.bodySmall)),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // Langkah 2: masak
        _StepHeader(
          number: 2,
          title: 'Masak tiap menu pakai bumbu itu',
          color: color,
        ),
        const SizedBox(height: 8),
        for (final r in recipes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => context.go('/resep/${r.id}'),
                leading: RecipeArt(
                    recipe: r, catalog: data.catalog, width: 52, height: 52),
                title: Text(r.title,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        decoration: plan.done.contains(r.id)
                            ? TextDecoration.lineThrough
                            : null)),
                subtitle: Text(
                    'Pakai ±${((shares[r.id] ?? 0) * 100).round()}% bumbu · ${r.minutes} mnt'),
                trailing: Checkbox(
                  value: plan.done.contains(r.id),
                  activeColor: color,
                  onChanged: (_) => notifier.toggleDone(r.id),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),

        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _busy ? null : () => _addShortage(recipes),
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('Tambah kekurangan ke belanja'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style:
              OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => context.go('/prep/bumbu/${bumbu.id}'),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Ubah pilihan masakan'),
        ),
        TextButton(
          onPressed: () => _finish(context),
          child: Text(doneCount == steps
              ? 'Selesai, buat rencana baru'
              : 'Hapus rencana ini'),
        ),
      ],
    );
  }

  Future<void> _addShortage(List<Recipe> recipes) async {
    final data = widget.data;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    try {
      final stock = ref.read(stockRowsProvider).valueOrNull ?? const [];
      final myPrices = await ref.read(myPricesProvider.future);
      final combined = combinedRecipe(recipes);
      final lines = shortageLines(
        recipe: combined,
        plan: planRecipe(
            recipe: combined,
            portions: 1,
            catalog: data.catalog,
            stock: stock,
            now: DateTime.now()),
        catalog: data.catalog,
        myPrices: myPrices,
        prices: data.prices,
      );
      if (lines.isEmpty) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Semua bahan sudah ada di dapur. Siap masak!')));
        return;
      }
      await ref.read(shoppingRepositoryProvider).addLines(
            lines,
            catalog: data.catalog,
            myPrices: myPrices,
            prices: data.prices,
          );
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text('${lines.length} bahan masuk daftar belanja'),
        action: SnackBarAction(
            label: 'Lihat', onPressed: () => router.go('/belanja')),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Akhiri rencana?'),
        content: const Text(
            'Rencana meal prep ini dihapus dari HP. Bahan di dapur dan daftar belanja tidak berubah.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Akhiri')),
        ],
      ),
    );
    if (ok ?? false) await ref.read(mealPrepProvider.notifier).clear();
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.number,
    required this.title,
    required this.color,
    this.done,
    this.onToggle,
  });

  final int number;
  final String title;
  final Color color;
  final bool? done;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      CircleAvatar(
        radius: 14,
        backgroundColor: color,
        child: Text('$number',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ),
      if (done != null)
        FilterChip(
          label: Text(done! ? 'Sudah' : 'Tandai selesai'),
          selected: done!,
          onSelected: (_) => onToggle?.call(),
        ),
    ]);
  }
}
