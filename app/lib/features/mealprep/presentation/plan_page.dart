import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/mascots.dart';
import '../../../app/motion.dart';
import '../../../core/food_visuals.dart';
import '../../../core/money.dart';
import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../recipes/data/cooking_repository.dart';
import '../../recipes/domain/recipe_stock.dart';
import '../../recipes/presentation/cook_flow.dart';
import '../../shopping/data/shopping_repository.dart';
import '../../shopping/domain/shopping_calc.dart';
import '../data/meal_prep_store.dart';
import '../domain/meal_prep.dart';

/// /masak/rencana — satu daftar langkah: belanja kekurangan → buat bumbu
/// bersama (meal prep otomatis) → masak tiap menu.
class PlanPage extends ConsumerWidget {
  const PlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final planAsync = ref.watch(cookPlanProvider);
    final plan = planAsync.valueOrNull;
    final recipes =
        data == null || plan == null ? const <Recipe>[] : planRecipes(plan, data.recipes);

    return Scaffold(
      appBar: AppBar(
        title: Text(
            recipes.isEmpty ? 'Rencana' : 'Rencana · ${recipes.length} menu'),
        actions: [
          if (recipes.isNotEmpty)
            IconButton(
              tooltip: 'Hapus rencana',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _clear(context, ref),
            ),
        ],
      ),
      body: data == null || planAsync.isLoading
          ? const Center(child: CircularProgressIndicator())
          : recipes.isEmpty
              ? const _EmptyPlan()
              : _PlanBody(plan: plan!, recipes: recipes, data: data),
    );
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: const Text('Hapus rencana?'),
        content: const Text('Dapur dan daftar belanja tidak berubah.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok ?? false) await ref.read(cookPlanProvider.notifier).clear();
  }
}

class _EmptyPlan extends StatelessWidget {
  const _EmptyPlan();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const MascotParade(
              kinds: [Mascot.cabai, Mascot.toples, Mascot.tomat], size: 56),
          const SizedBox(height: 16),
          Text('Belum ada menu',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Ketuk '),
            Icon(Icons.add_rounded, size: 18),
            Text(' di resep'),
          ]),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: () => context.go('/masak'),
            icon: const Icon(Icons.restaurant_menu),
            label: const Text('Pilih menu'),
          ),
        ]),
      ),
    );
  }
}

class _PlanBody extends ConsumerStatefulWidget {
  const _PlanBody(
      {required this.plan, required this.recipes, required this.data});

  final CookPlan plan;
  final List<Recipe> recipes;
  final ReferenceData data;

  @override
  ConsumerState<_PlanBody> createState() => _PlanBodyState();
}

class _PlanBodyState extends ConsumerState<_PlanBody> {
  bool _busy = false;
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final data = widget.data;
    final recipes = widget.recipes;
    final groups = sharedBumbu(recipes, data.bumbu);
    final (done, total) = planProgress(plan, recipes, groups);
    final shares = {
      for (final g in groups) ...bumbuShares(g.bumbu, g.recipes, data.catalog),
    };
    final groupOf = {
      for (final g in groups)
        for (final r in g.recipes) r.id: g,
    };
    final shortage = _shortage(recipes);
    final notifier = ref.read(cookPlanProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    var i = 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        _ProgressHeader(done: done, total: total),
        const SizedBox(height: 12),

        // Meal prep otomatis: bumbu yang sama cukup dibuat sekali.
        for (final g in groups)
          FadeSlideIn(
            index: i++,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _SharedBumbuCard(group: g),
            ),
          ),

        // 1. Belanja kekurangan
        FadeSlideIn(
          index: i++,
          child: _StepCard(
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(Icons.shopping_cart_rounded,
                  color: scheme.onPrimaryContainer),
            ),
            title: 'Belanja kekurangan',
            subtitle: shortage == null
                ? null
                : shortage.items == 0
                    ? '✓ Semua bahan ada'
                    : '${shortage.items} bahan'
                        '${shortage.total > 0 ? ' · ≈ ${formatRupiah(shortage.total)}' : ''}',
            trailing: shortage != null && shortage.items > 0
                ? FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _addShortage(recipes),
                    icon: const Icon(Icons.add_shopping_cart, size: 18),
                    label: const Text('Belanja'),
                  )
                : Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.check_circle_rounded,
                        color: scheme.primary),
                  ),
          ),
        ),

        // 2. Buat bumbu bersama
        for (final g in groups)
          FadeSlideIn(
            index: i++,
            child: _StepCard(
              color: Color(g.bumbu.color),
              leading: CircleAvatar(
                backgroundColor: Color(g.bumbu.color).withValues(alpha: 0.18),
                child: Icon(Icons.blender_rounded, color: Color(g.bumbu.color)),
              ),
              title: 'Buat ${g.bumbu.name}',
              subtitle: 'untuk ${g.recipes.length} menu',
              done: plan.done.contains(g.doneKey),
              onToggle: () => notifier.toggleDone(g.doneKey),
              onTap: () => setState(() => _open.contains(g.doneKey)
                  ? _open.remove(g.doneKey)
                  : _open.add(g.doneKey)),
              expanded: _open.contains(g.doneKey)
                  ? _BumbuDetail(group: g, data: data)
                  : null,
            ),
          ),

        // 3. Masak tiap menu
        for (final r in recipes)
          FadeSlideIn(
            index: i++,
            child: _StepCard(
              leading: RecipeArt(
                  recipe: r,
                  catalog: data.catalog,
                  width: 48,
                  height: 48,
                  radius: 12),
              title: r.title,
              subtitleWidget: Row(children: [
                if (groupOf[r.id] case final g?) ...[
                  Icon(Icons.blender_outlined,
                      size: 14, color: Color(g.bumbu.color)),
                  Text(' ${((shares[r.id] ?? 0) * 100).round()}%   '),
                ],
                const Icon(Icons.schedule, size: 14),
                Text(' ${r.minutes} mnt'),
              ]),
              done: plan.done.contains(r.id),
              onToggle: () => _toggleRecipe(r, plan.done.contains(r.id)),
              onTap: () => context.go('/masak/${r.id}'),
              extra: IconButton(
                tooltip: 'Mulai masak',
                onPressed: () => context.push('/masak/${r.id}/mode'),
                icon: const Icon(Icons.play_circle_rounded),
                color: scheme.primary,
                iconSize: 30,
              ),
            ),
          ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => context.go('/masak'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Tambah menu'),
        ),
      ],
    );
  }

  RecipeCost? _shortage(List<Recipe> recipes) {
    final data = widget.data;
    final stock = ref.watch(stockRowsProvider).valueOrNull;
    final myPrices = ref.watch(myPricesProvider).valueOrNull;
    if (stock == null || myPrices == null) return null;
    return costOf(_lines(recipes, stock, myPrices, data));
  }

  static List<ShoppingLine> _lines(List<Recipe> recipes, List<StockRow> stock,
      Map<String, MyPrice> myPrices, ReferenceData data) {
    final combined = combinedRecipe(recipes);
    return shortageLines(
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
  }

  Future<void> _toggleRecipe(Recipe r, bool done) async {
    final notifier = ref.read(cookPlanProvider.notifier);
    if (done) return notifier.toggleDone(r.id);
    // Centang = sudah dimasak: stok dikurangi lalu langkah dicentang.
    await confirmAndCook(context, ref, r);
  }

  Future<void> _addShortage(List<Recipe> recipes) async {
    final data = widget.data;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    try {
      final stock = ref.read(stockRowsProvider).valueOrNull ?? const [];
      final myPrices = await ref.read(myPricesProvider.future);
      final lines = _lines(recipes, stock, myPrices, data);
      if (lines.isEmpty) {
        messenger
            .showSnackBar(const SnackBar(content: Text('✓ Semua bahan ada')));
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
        content: Text('🛒 +${lines.length} bahan'),
        action: SnackBarAction(
            label: 'Lihat', onPressed: () => router.go('/belanja')),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _ProgressHeader extends StatelessWidget {
  const _ProgressHeader({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final all = total > 0 && done == total;
    return Row(children: [
      Icon(all ? Icons.celebration_rounded : Icons.checklist_rounded,
          color: scheme.primary),
      const SizedBox(width: 10),
      Expanded(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: total == 0 ? 0 : done / total),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: v, minHeight: 10),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Text('$done/$total', style: const TextStyle(fontWeight: FontWeight.w900)),
    ]);
  }
}

/// Kotak berwarna "3 menu pakai Bumbu Merah · buat sekali" + ikon isi bumbu.
class _SharedBumbuCard extends StatelessWidget {
  const _SharedBumbuCard({required this.group});

  final BumbuGroup group;

  @override
  Widget build(BuildContext context) {
    final color = Color(group.bumbu.color);
    final ink = Color.lerp(color, Colors.black, 0.35)!;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.bolt_rounded, color: ink),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                  '${group.recipes.length} menu pakai ${group.bumbu.name}',
                  style: TextStyle(
                      color: ink, fontSize: 16, fontWeight: FontWeight.w900)),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(left: 30, top: 2, bottom: 8),
            child: Text('Buat sekali, pakai bersama',
                style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
          ),
          PasteIcons(bumbu: group.bumbu, size: 30),
        ],
      ),
    );
  }
}

/// Total bahan bumbu + cara membuat (dibuka dari langkah "Buat bumbu").
class _BumbuDetail extends StatelessWidget {
  const _BumbuDetail({required this.group, required this.data});

  final BumbuGroup group;
  final ReferenceData data;

  @override
  Widget build(BuildContext context) {
    final bumbu = group.bumbu;
    final color = Color(bumbu.color);
    final totals = bumbuTotals(bumbu, group.recipes, data.catalog);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in totals)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                IngredientAvatar(
                    catalogId: l.catalogId,
                    category: data.catalog[l.catalogId]?.category,
                    size: 28),
                const SizedBox(width: 10),
                Expanded(child: Text(l.name)),
                Text(formatQty(l.qty, l.unit),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
          const Divider(height: 20),
          for (var i = 0; i < bumbu.steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text('${i + 1}. ${bumbu.steps[i]}'),
            ),
          if (bumbu.storage.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(children: [
              Icon(Icons.ac_unit, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(bumbu.storage,
                      style: Theme.of(context).textTheme.bodySmall)),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Satu baris langkah rencana: ikon, judul, keterangan, centang.
class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.leading,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.done,
    this.onToggle,
    this.onTap,
    this.trailing,
    this.extra,
    this.expanded,
    this.color,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final bool? done;
  final VoidCallback? onToggle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? extra;
  final Widget? expanded;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDone = done ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: isDone ? 0.55 : 1,
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              child: Column(children: [
                Row(children: [
                  leading,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                decoration: isDone
                                    ? TextDecoration.lineThrough
                                    : null)),
                        if (subtitleWidget != null)
                          DefaultTextStyle.merge(
                              style: theme.textTheme.bodySmall,
                              child: subtitleWidget!)
                        else if (subtitle != null)
                          Text(subtitle!, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  if (extra != null) extra!,
                  if (trailing != null)
                    Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: trailing!),
                  if (done != null)
                    Checkbox(
                      value: isDone,
                      activeColor: color,
                      shape: const CircleBorder(),
                      onChanged: (_) => onToggle?.call(),
                    ),
                ]),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: expanded ?? const SizedBox(width: double.infinity),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bahan bumbu sebagai deretan ikon kecil (pengganti teks ringkasan).
class PasteIcons extends ConsumerWidget {
  const PasteIcons({super.key, required this.bumbu, this.size = 26});

  final Bumbu bumbu;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog =
        ref.watch(referenceDataProvider).valueOrNull?.catalog ?? const {};
    return Wrap(spacing: 4, runSpacing: 4, children: [
      for (final id in bumbu.paste)
        Tooltip(
          message: catalog[id]?.name ?? id,
          child: IngredientAvatar(
              catalogId: id, category: catalog[id]?.category, size: size),
        ),
    ]);
  }
}
