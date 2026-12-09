import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../recipes/domain/recipe_stock.dart';

/// Rencana masak: beberapa resep pilihan pengguna. Resep yang memakai bumbu dasar
/// yang sama digabung menjadi satu langkah "buat bumbu sekali" (meal prep otomatis).
/// Disimpan di HP (SharedPreferences) sebagai JSON.
class CookPlan {
  const CookPlan({
    required this.recipeIds,
    required this.createdAt,
    this.done = const {},
  });

  final List<String> recipeIds;
  final DateTime createdAt;

  /// Langkah yang sudah dicentang: `bumbu:<id>` dan/atau id resep.
  final Set<String> done;

  bool contains(String recipeId) => recipeIds.contains(recipeId);

  CookPlan copyWith({List<String>? recipeIds, Set<String>? done}) => CookPlan(
        recipeIds: recipeIds ?? this.recipeIds,
        createdAt: createdAt,
        done: done ?? this.done,
      );

  Map<String, dynamic> toJson() => {
        'recipeIds': recipeIds,
        'createdAt': createdAt.toIso8601String(),
        'done': done.toList(),
      };

  static CookPlan? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final ids = j['recipeIds'];
    if (ids is! List) return null;
    return CookPlan(
      recipeIds: ids.whereType<String>().toList(),
      createdAt:
          DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
      done: (j['done'] as List? ?? const []).whereType<String>().toSet(),
    );
  }

  /// Rencana lama (v1, satu bumbu): `done: ['bumbu']` → `bumbu:<bumbuId>`.
  static CookPlan? fromV1Json(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final bumbuId = j['bumbuId'];
    final plan = fromJson(j);
    if (bumbuId is! String || plan == null) return null;
    return plan.copyWith(done: {
      for (final d in plan.done) d == 'bumbu' ? bumbuDoneKey(bumbuId) : d,
    });
  }
}

/// Kunci centang langkah "buat bumbu" di [CookPlan.done].
String bumbuDoneKey(String bumbuId) => 'bumbu:$bumbuId';

/// Satu bumbu dasar yang dipakai ≥2 resep rencana: cukup dibuat sekali.
class BumbuGroup {
  const BumbuGroup(this.bumbu, this.recipes);

  final Bumbu bumbu;
  final List<Recipe> recipes;

  String get doneKey => bumbuDoneKey(bumbu.id);
}

/// Kelompokkan resep rencana menurut [Recipe.bumbu]. Hanya bumbu yang dipakai
/// minimal [minRecipes] resep yang dikembalikan, urut kemunculan pertama.
List<BumbuGroup> sharedBumbu(List<Recipe> recipes, Map<String, Bumbu> bumbu,
    {int minRecipes = 2}) {
  final byBumbu = <String, List<Recipe>>{};
  for (final r in recipes) {
    final id = r.bumbu;
    if (id == null || bumbu[id] == null) continue;
    (byBumbu[id] ??= []).add(r);
  }
  return [
    for (final e in byBumbu.entries)
      if (e.value.length >= minRecipes) BumbuGroup(bumbu[e.key]!, e.value),
  ];
}

/// Resep rencana yang masih ada di data, sesuai urutan rencana.
List<Recipe> planRecipes(CookPlan plan, List<Recipe> all) {
  final byId = {for (final r in all) r.id: r};
  return [
    for (final id in plan.recipeIds)
      if (byId[id] != null) byId[id]!
  ];
}

/// Kemajuan rencana: (selesai, total langkah). Langkah = bumbu bersama + resep.
(int, int) planProgress(
    CookPlan plan, List<Recipe> recipes, List<BumbuGroup> groups) {
  final keys = [
    for (final g in groups) g.doneKey,
    for (final r in recipes) r.id,
  ];
  return (keys.where(plan.done.contains).length, keys.length);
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

/// `recipeId` baris belanja yang berasal dari rencana (dikelompokkan di Belanja).
const planRecipeId = 'rencana';

/// Semua resep rencana digabung menjadi satu "resep" (porsi asli masing-masing),
/// supaya [planRecipe] menghitung stok sekali untuk semua masakan.
Recipe combinedRecipe(List<Recipe> recipes) => Recipe(
      id: planRecipeId,
      title: 'Rencana',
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
