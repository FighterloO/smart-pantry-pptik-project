import 'dart:math' as math;

/// Skor rekomendasi resep (Bagian 6.4 planning), berjalan di HP tanpa API.
///   skor = 0,5·cakupan + 0,3·urgensi + 0,2·kemiripan
class ScoredRecipe {
  const ScoredRecipe({
    required this.recipeId,
    required this.score,
    required this.coverage,
    required this.available,
    required this.required,
    required this.missing,
  });

  final String recipeId;
  final double score;
  final double coverage;
  final int available;
  final int required;
  final List<String> missing;
}

class ScoreInput {
  const ScoreInput(
      {required this.recipeId,
      required this.requiredIds,
      required this.recipeEmb});

  final String recipeId;

  /// Bahan wajib (tanpa bumbu dasar/staple dan tanpa bahan opsional).
  final List<String> requiredIds;
  final List<double> recipeEmb;
}

double cosine(List<double> a, List<double> b) {
  if (a.isEmpty || b.isEmpty || a.length != b.length) return 0;
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

/// Rata-rata embedding bahan di dapur, diberi bobot urgensi.
List<double> pantryVector(
    Map<String, double> urgencyById, Map<String, List<double>> embById) {
  List<double>? acc;
  var total = 0.0;
  urgencyById.forEach((id, u) {
    final e = embById[id];
    if (e == null || e.isEmpty || u <= 0) return;
    acc ??= List<double>.filled(e.length, 0);
    for (var i = 0; i < e.length; i++) {
      acc![i] += u * e[i];
    }
    total += u;
  });
  if (acc == null || total == 0) return const [];
  return acc!.map((v) => v / total).toList();
}

class Neighbor {
  const Neighbor(this.id, this.similarity);

  final String id;
  final double similarity;
}

/// "Resep serupa": k tetangga terdekat dari vektor resep [id] (exact k-NN, cosine similarity).
/// Semua vektor sudah dibundel di APK, jadi tidak ada panggilan API.
List<Neighbor> similarRecipes(String id, Map<String, List<double>> embById,
    {int k = 3}) {
  final target = embById[id];
  if (target == null || target.isEmpty) return const [];
  final all = <Neighbor>[
    for (final e in embById.entries)
      if (e.key != id && e.value.length == target.length)
        Neighbor(e.key, cosine(target, e.value)),
  ]..sort((a, b) => b.similarity.compareTo(a.similarity));
  return all.take(k).toList();
}

/// [urgencyById]: u(d) untuk setiap bahan aktif di dapur (bahan lewat tanggal = 0 / tidak dimasukkan).
ScoredRecipe scoreRecipe(
    ScoreInput r, Map<String, double> urgencyById, List<double> pantryVec) {
  final req = r.requiredIds;
  if (req.isEmpty) {
    return ScoredRecipe(
        recipeId: r.recipeId,
        score: 0,
        coverage: 0,
        available: 0,
        required: 0,
        missing: const []);
  }
  final have = req.where((id) => (urgencyById[id] ?? 0) > 0).toList();
  final missing = req.where((id) => !have.contains(id)).toList();
  final coverage = have.length / req.length;
  final urgency =
      have.fold<double>(0, (s, id) => s + urgencyById[id]!) / req.length;
  final similarity = math.max(0.0, cosine(pantryVec, r.recipeEmb));
  final score = 0.5 * coverage + 0.3 * urgency + 0.2 * similarity;
  return ScoredRecipe(
    recipeId: r.recipeId,
    score: score,
    coverage: coverage,
    available: have.length,
    required: req.length,
    missing: missing,
  );
}
