import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../app/mascots.dart';
import '../../../core/food_visuals.dart';
import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import 'cook_flow.dart';

/// Menit pertama yang disebut di teks langkah ("tumis 5 menit", "10-15 menit"
/// → angka terbesar rentang). null bila tidak ada.
int? stepMinutes(String step) {
  final m = RegExp(r'(\d+)(?:\s*[-–]\s*(\d+))?\s*menit', caseSensitive: false)
      .firstMatch(step);
  if (m == null) return null;
  final v = int.tryParse(m.group(2) ?? m.group(1)!);
  return v == null || v <= 0 || v > 600 ? null : v;
}

/// /masak/:id/mode — layar penuh: siapkan bahan → satu langkah besar per
/// halaman (timer bila ada "N menit") → selesai (kurangi stok). Layar tetap menyala.
class CookModePage extends ConsumerStatefulWidget {
  const CookModePage({super.key, required this.recipeId, this.portions});

  final String recipeId;
  final int? portions;

  /// Dimatikan di widget test (tidak ada plugin wakelock).
  static bool keepScreenOn = true;

  @override
  ConsumerState<CookModePage> createState() => _CookModePageState();
}

class _CookModePageState extends ConsumerState<CookModePage> {
  final _pages = PageController();
  int _page = 0;

  /// Timer per langkah: indeks langkah → waktu selesai.
  final _endAt = <int, DateTime>{};
  final _rang = <int>{};
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (CookModePage.keepScreenOn) {
      WakelockPlus.enable().catchError((_) {});
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _pages.dispose();
    if (CookModePage.keepScreenOn) {
      WakelockPlus.disable().catchError((_) {});
    }
    super.dispose();
  }

  void _startTimer(int step, int minutes) {
    HapticFeedback.selectionClick();
    setState(() {
      _endAt[step] = DateTime.now().add(Duration(minutes: minutes));
      _rang.remove(step);
    });
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _stopTimer(int step) {
    setState(() {
      _endAt.remove(step);
      _rang.remove(step);
    });
    if (_endAt.isEmpty) {
      _tick?.cancel();
      _tick = null;
    }
  }

  void _onTick() {
    if (!mounted) return;
    final now = DateTime.now();
    for (final e in _endAt.entries) {
      if (!_rang.contains(e.key) && !now.isBefore(e.value)) {
        _rang.add(e.key);
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
      }
    }
    setState(() {});
  }

  void _go(int page) => _pages.animateToPage(page,
      duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(referenceDataProvider).valueOrNull;
    final recipe =
        data?.recipes.where((r) => r.id == widget.recipeId).firstOrNull;
    if (data == null || recipe == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
            child: data == null
                ? const CircularProgressIndicator()
                : const Text('Resep tidak ditemukan.')),
      );
    }
    final portions = widget.portions ?? recipe.portions;
    final scale = portions / recipe.portions;
    final steps = recipe.steps;
    final total = steps.length + 2; // bahan + langkah + selesai
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(children: [
          // atas: tutup · judul · 3/8
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
            child: Row(children: [
              IconButton(
                tooltip: 'Tutup',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Text(recipe.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              Text('${_page + 1}/$total',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: (_page + 1) / total),
              duration: const Duration(milliseconds: 300),
              builder: (_, v, __) => ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: v, minHeight: 8),
              ),
            ),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (p) => setState(() => _page = p),
              children: [
                _IngredientsPage(
                    recipe: recipe,
                    catalog: data.catalog,
                    scale: scale,
                    portions: portions),
                for (var i = 0; i < steps.length; i++)
                  _StepPage(
                    number: i + 1,
                    text: steps[i],
                    minutes: stepMinutes(steps[i]),
                    endAt: _endAt[i],
                    rang: _rang.contains(i),
                    onStart: (m) => _startTimer(i, m),
                    onStop: () => _stopTimer(i),
                  ),
                _DonePage(
                  onCook: () async {
                    final cooked = await confirmAndCook(context, ref, recipe,
                        portions: portions);
                    if (cooked && context.mounted) {
                      Navigator.of(context).maybePop();
                    }
                  },
                  onClose: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          // bawah: ← →
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(children: [
              IconButton.filledTonal(
                tooltip: 'Sebelumnya',
                iconSize: 30,
                onPressed: _page == 0 ? null : () => _go(_page - 1),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      textStyle: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800)),
                  onPressed:
                      _page >= total - 1 ? null : () => _go(_page + 1),
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(_page == 0 ? 'Mulai' : 'Lanjut'),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _IngredientsPage extends StatelessWidget {
  const _IngredientsPage({
    required this.recipe,
    required this.catalog,
    required this.scale,
    required this.portions,
  });

  final Recipe recipe;
  final Map<String, CatalogItem> catalog;
  final double scale;
  final int portions;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      children: [
        Row(children: [
          const Icon(Icons.inventory_2_rounded, size: 28),
          const SizedBox(width: 10),
          Text('Siapkan bahan',
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w900)),
          const Spacer(),
          const Icon(Icons.people_alt_rounded, size: 20),
          Text(' $portions', style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 12),
        for (final ing in recipe.ingredients)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              IngredientAvatar(
                  catalogId: ing.catalogId,
                  category: catalog[ing.catalogId]?.category,
                  size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(catalog[ing.catalogId]?.name ?? ing.catalogId,
                    style: TextStyle(
                        fontSize: 17,
                        color: ing.optional
                            ? Theme.of(context).hintColor
                            : null)),
              ),
              Text(formatQty(ing.qty * scale, ing.unit),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
            ]),
          ),
      ],
    );
  }
}

class _StepPage extends StatelessWidget {
  const _StepPage({
    required this.number,
    required this.text,
    required this.minutes,
    required this.endAt,
    required this.rang,
    required this.onStart,
    required this.onStop,
  });

  final int number;
  final String text;
  final int? minutes;
  final DateTime? endAt;
  final bool rang;
  final ValueChanged<int> onStart;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: scheme.primary,
            child: Text('$number',
                style: TextStyle(
                    color: scheme.onPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w900)),
          ),
          const SizedBox(height: 20),
          Text(text,
              style: const TextStyle(
                  fontSize: 26, height: 1.35, fontWeight: FontWeight.w600)),
          if (minutes != null) ...[
            const SizedBox(height: 28),
            _TimerChip(
              minutes: minutes!,
              endAt: endAt,
              rang: rang,
              onStart: () => onStart(minutes!),
              onStop: onStop,
            ),
          ],
        ],
      ),
    );
  }
}

class _TimerChip extends StatelessWidget {
  const _TimerChip({
    required this.minutes,
    required this.endAt,
    required this.rang,
    required this.onStart,
    required this.onStop,
  });

  final int minutes;
  final DateTime? endAt;
  final bool rang;
  final VoidCallback onStart;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (endAt == null) {
      return FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 56),
            textStyle:
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        onPressed: onStart,
        icon: const Icon(Icons.timer_outlined),
        label: Text('$minutes menit'),
      );
    }
    final left = endAt!.difference(DateTime.now());
    final secs = left.isNegative ? 0 : (left.inMilliseconds / 1000).ceil();
    final text = rang
        ? 'Waktunya!'
        : '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 56),
        backgroundColor: rang ? scheme.error : scheme.primary,
        foregroundColor: rang ? scheme.onError : scheme.onPrimary,
        textStyle: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            fontFeatures: [FontFeature.tabularFigures()]),
      ),
      onPressed: onStop,
      icon: Icon(rang ? Icons.alarm_on_rounded : Icons.stop_rounded),
      label: Text(text),
    );
  }
}

class _DonePage extends StatelessWidget {
  const _DonePage({required this.onCook, required this.onClose});

  final VoidCallback onCook;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const MascotParade(
              kinds: [Mascot.tomat, Mascot.telur, Mascot.wortel], size: 64),
          const SizedBox(height: 16),
          Text('Selesai!',
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                minimumSize: const Size(240, 56),
                textStyle:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            onPressed: onCook,
            icon: const Icon(Icons.kitchen_rounded),
            label: const Text('Kurangi stok Dapur'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onClose, child: const Text('Tutup saja')),
        ]),
      ),
    );
  }
}
