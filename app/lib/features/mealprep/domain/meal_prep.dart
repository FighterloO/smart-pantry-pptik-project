import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../recipes/domain/recipe_stock.dart';

/// Rencana meal prep: satu bumbu dasar dibuat sekali untuk beberapa masakan.
/// Disimpan di HP (SharedPreferences) sebagai JSON.
class MealPrepPlan {
  const MealPrepPlan({
    required this.bumbuId,
    required this.recipeIds,
    required this.createdAt,
    this.done = const {},
  });

  final String bumbuId;
  final List<String> recipeIds;
  final DateTime createdAt;

  /// Langkah yang sudah dicentang: 'bumbu' dan/atau id resep.
  final Set<String> done;

  MealPrepPlan copyWith({List<String>? recipeIds, Set<String>? done}) =>
      MealPrepPlan(
        bumbuId: bumbuId,
        recipeIds: recipeIds ?? this.recipeIds,
        createdAt: createdAt,
        done: done ?? this.done,
      );

  Map<String, dynamic> toJson() => {
        'bumbuId': bumbuId,
        'recipeIds': recipeIds,
        'createdAt': createdAt.toIso8601String(),
        'done': done.toList(),
      };

  static MealPrepPlan? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final bumbuId = j['bumbuId'];
    final ids = j['recipeIds'];
    if (bumbuId is! String || ids is! List) return null;
    return MealPrepPlan(
      bumbuId: bumbuId,
      recipeIds: ids.whereType<String>().toList(),
      createdAt:
          DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
      done: (j['done'] as List? ?? const []).whereType<String>().toSet(),
    );
  }
}

/// Satu baris jumlah bahan (mis. "cabai merah 300 gram").
class QtyLine {
  const QtyLine(
      {required this.catalogId,
      required this.name,
      required this.qty,
      required this.unit});

  final String catalogId;
  final String name;
  final double qty;
  final String unit;
}

/// Jumlahkan bahan [paste] bumbu dari semua resep. Satuan berbeda untuk bahan yang
/// sama dikonversi ke satuan pertama bila bisa (mis. gram ↔ kg), kalau tidak dibuat
/// baris terpisah. Urutan mengikuti urutan [Bumbu.paste].
List<QtyLine> bumbuTotals(
    Bumbu bumbu, List<Recipe> recipes, Map<String, CatalogItem> catalog) {
  final lines = <QtyLine>[];
  for (final id in bumbu.paste) {
    final item = catalog[id];
    final perUnit = <String, double>{};
    for (final r in recipes) {
      for (final ing in r.ingredients.where((i) => i.catalogId == id)) {
        var merged = false;
        for (final u in perUnit.keys.toList()) {
          final c = convertQty(ing.qty, ing.unit, u, profileOf(item, u));
          if (c != null) {
            perUnit[u] = perUnit[u]! + c;
            merged = true;
            break;
          }
        }
        if (!merged) perUnit[ing.unit] = ing.qty;
      }
    }
    perUnit.forEach((u, q) => lines.add(QtyLine(
        catalogId: id, name: item?.name ?? id, qty: _round(q), unit: u)));
  }
  return lines;
}

/// Perkiraan bagian bumbu untuk tiap resep (0..1), dari berat bahan bumbunya.
/// Bahan yang tidak bisa diubah ke gram dihitung 10 g per satuan.
Map<String, double> bumbuShares(
    Bumbu bumbu, List<Recipe> recipes, Map<String, CatalogItem> catalog) {
  final grams = <String, double>{};
  for (final r in recipes) {
    var g = 0.0;
    for (final ing
        in r.ingredients.where((i) => bumbu.paste.contains(i.catalogId))) {
      final item = catalog[ing.catalogId];
      g += convertQty(ing.qty, ing.unit, 'gram', profileOf(item, ing.unit)) ??
          ing.qty * 10;
    }
    grams[r.id] = g;
  }
  final total = grams.values.fold(0.0, (s, g) => s + g);
  return {
    for (final e in grams.entries)
      e.key: total <= 0 ? 1 / recipes.length : e.value / total,
  };
}

/// Semua resep rencana digabung menjadi satu "resep" (porsi asli masing-masing),
/// supaya [planRecipe] menghitung stok sekali untuk semua masakan.
Recipe combinedRecipe(List<Recipe> recipes) => Recipe(
      id: 'mealprep',
      title: 'Meal prep',
      portions: 1,
      minutes: recipes.fold(0, (s, r) => s + r.minutes),
      ingredients: [for (final r in recipes) ...r.ingredients],
      steps: const [],
      source: '',
      emb: const [],
    );

/// Resep yang memakai bumbu [bumbuId], sesuai urutan data.
List<Recipe> recipesForBumbu(String bumbuId, List<Recipe> all) =>
    all.where((r) => r.bumbu == bumbuId).toList();

double _round(double v) => (v * 100).round() / 100;
