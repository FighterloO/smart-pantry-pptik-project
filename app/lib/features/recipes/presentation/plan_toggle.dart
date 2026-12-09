import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../mealprep/data/meal_prep_store.dart';

/// Tombol ＋ / ✓ untuk memasukkan resep ke Rencana (atau mengeluarkannya).
class PlanToggleButton extends ConsumerWidget {
  const PlanToggleButton({
    super.key,
    required this.recipeId,
    this.size = 44,
    this.showSnack = true,
  });

  final String recipeId;
  final double size;
  final bool showSnack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(cookPlanProvider).valueOrNull;
    final inPlan = plan?.contains(recipeId) ?? false;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: IconButton.filledTonal(
        tooltip: inPlan ? 'Keluarkan dari rencana' : 'Tambah ke rencana',
        style: IconButton.styleFrom(
          backgroundColor:
              inPlan ? scheme.primary : scheme.surfaceContainerHighest,
          foregroundColor: inPlan ? scheme.onPrimary : scheme.primary,
        ),
        onPressed: () async {
          HapticFeedback.selectionClick();
          final messenger = ScaffoldMessenger.of(context);
          final router = GoRouter.of(context);
          final added =
              await ref.read(cookPlanProvider.notifier).toggleRecipe(recipeId);
          if (!showSnack) return;
          final n = ref.read(cookPlanProvider).valueOrNull?.recipeIds.length ?? 0;
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(added ? '＋ Rencana ($n)' : '− Rencana ($n)'),
              action: n == 0
                  ? null
                  : SnackBarAction(
                      label: 'Lihat',
                      onPressed: () => router.go('/masak/rencana')),
            ));
        },
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: Icon(
            inPlan ? Icons.check_rounded : Icons.add_rounded,
            key: ValueKey(inPlan),
            size: size * 0.55,
          ),
        ),
      ),
    );
  }
}
