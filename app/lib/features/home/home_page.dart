import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/expiry.dart';
import '../../core/food_visuals.dart';
import '../../data/db/database.dart';
import '../../data/reference_data.dart';
import '../mealprep/data/meal_prep_store.dart';
import '../recipes/presentation/recipes_page.dart';
import '../scan/presentation/add_sheet.dart';

/// Beranda: satu layar yang menjawab "mau ngapain?" dengan 3 aksi utama.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantry = ref.watch(activePantryProvider).valueOrNull ?? const [];
    final ranked = ref.watch(rankedRecipesProvider).valueOrNull;
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final plan = ref.watch(mealPrepProvider).valueOrNull;
    final now = DateTime.now();

    final soon =
        pantry.where((it) => daysLeft(it.expiryDate, now) <= 3).toList();
    final cookable = ranked?.where((e) => e.$2.missing.isEmpty).length ?? 0;
    final bumbu = plan == null ? null : data?.bumbu[plan.bumbuId];
    final planSteps = plan == null ? 0 : 1 + plan.recipeIds.length;
    final planDone = plan == null
        ? 0
        : plan.done
            .where((d) => d == 'bumbu' || plan.recipeIds.contains(d))
            .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('SmartPantry'),
        actions: [
          IconButton(
            tooltip: 'Pengaturan',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/atur'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('${_greeting(now)}! Mau ngapain hari ini?',
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(pantry.isEmpty
              ? 'Dapurmu masih kosong. Mulai dengan memotret bahan belanjaan.'
              : '${pantry.length} bahan di dapur'
                  '${soon.isEmpty ? '' : ' · ${soon.length} perlu segera dimasak'}'),
          const SizedBox(height: 16),
          FadeSlideIn(
            index: 0,
            child: _ActionCard(
              icon: Icons.photo_camera,
              title: 'Foto bahan',
              subtitle: 'Potret belanjaan, bahan dikenali otomatis',
              colors: const [Color(0xFF2E9E66), Color(0xFF1E6B47)],
              onTap: () => showAddSheet(context),
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(
            index: 1,
            child: _ActionCard(
              icon: Icons.restaurant_menu,
              title: 'Masak apa hari ini?',
              subtitle: pantry.isEmpty
                  ? 'Lihat 40 resep rumahan'
                  : cookable > 0
                      ? '$cookable resep bisa langsung dimasak'
                      : 'Resep diurutkan dari bahan yang hampir basi',
              colors: const [Color(0xFFF0954F), Color(0xFFC2532A)],
              onTap: () => context.go('/resep'),
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(
            index: 2,
            child: _ActionCard(
              icon: Icons.blender,
              title: 'Meal prep',
              subtitle: bumbu == null
                  ? 'Bikin bumbu dasar sekali untuk banyak menu'
                  : 'Rencana ${bumbu.name} · $planDone/$planSteps langkah',
              colors: const [Color(0xFF9A7BD0), Color(0xFF5E43A0)],
              onTap: () => context.go('/prep'),
            ),
          ),
          const SizedBox(height: 24),
          Row(children: [
            Expanded(
              child: Text(soon.isEmpty ? 'Dapurku' : 'Segera dimasak',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            TextButton(
              onPressed: () => context.go('/dapur'),
              child: Text(pantry.isEmpty
                  ? 'Buka dapur'
                  : 'Semua bahan (${pantry.length})'),
            ),
          ]),
          if (pantry.isEmpty)
            const _HowTo()
          else
            for (final it in (soon.isEmpty ? pantry : soon).take(4))
              _PantryRow(item: it, now: now, data: data),
        ],
      ),
    );
  }

  static String _greeting(DateTime now) {
    final h = now.hour;
    if (h < 11) return 'Selamat pagi';
    if (h < 15) return 'Selamat siang';
    if (h < 18) return 'Selamat sore';
    return 'Selamat malam';
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: Colors.white, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92))),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward, color: Colors.white),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PantryRow extends StatelessWidget {
  const _PantryRow({required this.item, required this.now, this.data});

  final PantryItem item;
  final DateTime now;
  final ReferenceData? data;

  @override
  Widget build(BuildContext context) {
    final d = daysLeft(item.expiryDate, now);
    final color = AppColors.forStatus(statusFor(d));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          onTap: () => context.go('/dapur'),
          leading: IngredientAvatar(
              catalogId: item.catalogId,
              category: data?.catalog[item.catalogId]?.category,
              size: 40),
          title: Text(item.name,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          trailing: Text(labelFor(d),
              style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}

/// Panduan singkat saat dapur masih kosong.
class _HowTo extends StatelessWidget {
  const _HowTo();

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('Masukkan bahan', 'Foto belanjaan atau ketik manual.'),
      ('Pilih resep', 'Resep diurutkan dari bahan yang paling cepat basi.'),
      (
        'Belanja kekurangan',
        'Bahan yang kurang masuk daftar belanja + estimasi harga.'
      ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: scheme.primary,
                  child: Text('${i + 1}',
                      style: TextStyle(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(steps[i].$1,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(steps[i].$2),
                    ],
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
