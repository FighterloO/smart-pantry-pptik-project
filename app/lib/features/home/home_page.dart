import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/mascots.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/expiry.dart';
import '../../core/food_visuals.dart';
import '../../data/db/database.dart';
import '../../data/reference_data.dart';
import '../mealprep/data/meal_prep_store.dart';
import '../mealprep/domain/meal_prep.dart';
import '../recipes/data/cooking_repository.dart';
import '../recipes/domain/expiry_suggestion.dart';
import '../recipes/presentation/recipes_page.dart';
import '../scan/presentation/add_sheet.dart';

/// Beranda: ikon & maskot dulu, teks seperlunya.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantry = ref.watch(activePantryProvider).valueOrNull ?? const [];
    final ranked = ref.watch(rankedRecipesProvider).valueOrNull;
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final plan = ref.watch(cookPlanProvider).valueOrNull;
    final stock = ref.watch(stockRowsProvider).valueOrNull ?? const [];
    final now = DateTime.now();

    final soon =
        pantry.where((it) => daysLeft(it.expiryDate, now) <= 3).toList();
    final cookable = ranked?.where((e) => e.$2.missing.isEmpty).length ?? 0;
    final planList = plan == null || data == null
        ? const <Recipe>[]
        : planRecipes(plan, data.recipes);
    final (planDone, planSteps) = plan == null || data == null
        ? (0, 0)
        : planProgress(plan, planList, sharedBumbu(planList, data.bumbu));
    final suggestion = ranked == null
        ? null
        : expirySuggestion(stock, [for (final e in ranked) e.$1], now);

    return Scaffold(
      appBar: AppBar(
        title: const AppLogoTitle(),
        actions: [
          IconButton(
            tooltip: 'Pengaturan',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/atur'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _Header(pantryCount: pantry.length, soonCount: soon.length),
          const SizedBox(height: 14),
          FadeSlideIn(
            index: 0,
            child: _BigTile(
              colors: const [Color(0xFF2E9E66), Color(0xFF1E6B47)],
              onTap: () => showAddSheet(context),
              leading: const Icon(Icons.photo_camera_rounded,
                  color: Colors.white, size: 34),
              title: 'Scan bahan',
              trailing: const FoodMascot(Mascot.toples, size: 64, phase: 0.2),
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(
            index: 1,
            child: _SmallTile(
              colors: const [Color(0xFFF0954F), Color(0xFFC2532A)],
              mascot: Mascot.tomat,
              title: 'Masak',
              badges: [
                if (cookable > 0) (Icons.check_circle_rounded, '$cookable siap'),
                if (planSteps > 0)
                  (Icons.checklist_rounded, 'Rencana $planDone/$planSteps'),
              ],
              onTap: () =>
                  context.go(planSteps > 0 ? '/masak/rencana' : '/masak'),
            ),
          ),
          if (suggestion != null) ...[
            const SizedBox(height: 12),
            FadeSlideIn(
              index: 2,
              child: _SuggestionCard(suggestion: suggestion, data: data),
            ),
          ],
          const SizedBox(height: 22),
          Row(children: [
            Icon(soon.isEmpty ? Icons.kitchen : Icons.alarm,
                color: soon.isEmpty ? null : AppColors.cabai),
            const SizedBox(width: 8),
            Expanded(
              child: Text(soon.isEmpty ? 'Dapurku' : 'Segera dimasak',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            IconButton.filledTonal(
              tooltip: 'Semua bahan',
              onPressed: () => context.go('/dapur'),
              icon: const Icon(Icons.arrow_forward),
            ),
          ]),
          const SizedBox(height: 6),
          if (pantry.isEmpty)
            const _EmptySteps()
          else
            SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: (soon.isEmpty ? pantry : soon).length.clamp(0, 12),
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => _PantryBubble(
                  item: (soon.isEmpty ? pantry : soon)[i],
                  now: now,
                  data: data,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.pantryCount, required this.soonCount});

  final int pantryCount;
  final int soonCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final h = DateTime.now().hour;
    final greet = h < 11
        ? 'Pagi'
        : h < 15
            ? 'Siang'
            : h < 18
                ? 'Sore'
                : 'Malam';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 10),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Selamat $greet!',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                _Stat(icon: Icons.kitchen, value: '$pantryCount'),
                if (soonCount > 0)
                  _Stat(
                      icon: Icons.alarm,
                      value: '$soonCount',
                      color: AppColors.cabai),
              ]),
            ],
          ),
        ),
        const MascotParade(size: 46),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, this.color});

  final IconData icon;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: c),
        const SizedBox(width: 4),
        Text(value, style: TextStyle(color: c, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

class _BigTile extends StatelessWidget {
  const _BigTile({
    required this.colors,
    required this.onTap,
    required this.leading,
    required this.title,
    required this.trailing,
  });

  final List<Color> colors;
  final VoidCallback onTap;
  final Widget leading;
  final String title;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      colors: colors,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
        child: Row(children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: leading,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900)),
          ),
          trailing,
        ]),
      ),
    );
  }
}

class _SmallTile extends StatelessWidget {
  const _SmallTile({
    required this.colors,
    required this.mascot,
    required this.title,
    required this.onTap,
    this.badges = const [],
  });

  final List<Color> colors;
  final Mascot mascot;
  final String title;
  final List<(IconData, String)> badges;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      colors: colors,
      onTap: onTap,
      child: SizedBox(
        height: 120,
        child: Stack(children: [
          Positioned(
            right: 6,
            bottom: 4,
            child: Row(children: [
              FoodMascot(mascot, size: 70, phase: 0.5),
              const FoodMascot(Mascot.cabai, size: 60, phase: 0.1),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final (icon, text) in badges)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, size: 14, color: colors.last),
                        const SizedBox(width: 4),
                        Text(text,
                            style: TextStyle(
                                color: colors.last,
                                fontWeight: FontWeight.w900,
                                fontSize: 12)),
                      ]),
                    ),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.colors, required this.onTap, required this.child});

  final List<Color> colors;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors),
        ),
        child: InkWell(onTap: onTap, child: child),
      ),
    );
  }
}

/// Bahan sebagai "gelembung": ikon + nama pendek + sisa hari.
class _PantryBubble extends StatelessWidget {
  const _PantryBubble({required this.item, required this.now, this.data});

  final PantryItem item;
  final DateTime now;
  final ReferenceData? data;

  @override
  Widget build(BuildContext context) {
    final d = daysLeft(item.expiryDate, now);
    final color = AppColors.forStatus(statusFor(d));
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => context.go('/dapur'),
      child: SizedBox(
        width: 74,
        child: Column(children: [
          Stack(clipBehavior: Clip.none, children: [
            IngredientAvatar(
                catalogId: item.catalogId,
                category: data?.catalog[item.catalogId]?.category,
                size: 60),
            Positioned(
              right: -6,
              top: -6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(d < 0 ? '!' : '${d}h',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w900)),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

/// Dapur kosong: 3 langkah sebagai ikon (scan → masak → belanja).
class _EmptySteps extends StatelessWidget {
  const _EmptySteps();

  @override
  Widget build(BuildContext context) {
    const steps = [
      (Icons.photo_camera_rounded, 'Scan', Color(0xFF2E9E66)),
      (Icons.restaurant_menu, 'Masak', Color(0xFFE07A3A)),
      (Icons.shopping_cart, 'Belanja', Color(0xFF5E43A0)),
    ];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              Column(children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: steps[i].$3.withValues(alpha: 0.15),
                  child: Icon(steps[i].$1, color: steps[i].$3, size: 28),
                ),
                const SizedBox(height: 6),
                Text(steps[i].$2,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
              if (i < steps.length - 1)
                Icon(Icons.arrow_forward_rounded,
                    color: Theme.of(context).colorScheme.outline),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Tomat habis besok → Sambal Goreng": bahan paling cepat basi + resepnya.
class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.suggestion, this.data});

  final ExpirySuggestion suggestion;
  final ReferenceData? data;

  @override
  Widget build(BuildContext context) {
    final item = suggestion.item;
    final recipe = suggestion.recipe;
    final color = AppColors.forStatus(statusFor(suggestion.days));
    final theme = Theme.of(context);
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/masak/${recipe.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Stack(clipBehavior: Clip.none, children: [
              IngredientAvatar(
                  catalogId: item.catalogId,
                  category: data?.catalog[item.catalogId]?.category,
                  size: 48),
              Positioned(
                right: -4,
                top: -4,
                child: Icon(Icons.alarm_rounded, size: 18, color: color),
              ),
            ]),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${item.name} ${daysText(suggestion.days)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: color, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Row(children: [
                    const Icon(Icons.arrow_forward_rounded, size: 16),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(recipe.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w900)),
                    ),
                  ]),
                ],
              ),
            ),
            if (data != null)
              RecipeArt(
                  recipe: recipe,
                  catalog: data!.catalog,
                  width: 52,
                  height: 52,
                  radius: 14),
          ]),
        ),
      ),
    );
  }
}
