import '../../../core/expiry.dart';
import '../../../core/units.dart';
import '../../../data/reference_data.dart';

// Logika murni (tanpa UI/DB) untuk mencocokkan kebutuhan resep dengan stok dapur:
// dipakai oleh "Masak sekarang" (UC08) dan "Tambah kekurangan ke belanja" (UC09).

const double _eps = 1e-6;

UnitProfile profileOf(CatalogItem? item, String fallbackUnit) => UnitProfile(
      defaultUnit: item?.defaultUnit ?? fallbackUnit,
      gramsPerUnit: item?.gramsPerUnit ?? 0,
    );

/// Satu baris stok aktif di dapur (ringkasan dari `pantry_items`).
class StockRow {
  const StockRow({
    required this.id,
    required this.catalogId,
    required this.name,
    required this.qty,
    required this.unit,
    required this.expiryDate,
    this.notifId,
  });

  final int id;
  final String? catalogId;
  final String name;
  final double qty;
  final String unit;
  final DateTime expiryDate;
  final int? notifId;
}

/// Pengurangan satu baris stok saat memasak.
class Deduction {
  const Deduction({
    required this.pantryId,
    required this.catalogId,
    required this.name,
    required this.take,
    required this.unit,
    required this.remaining,
    this.notifId,
  });

  final int pantryId;
  final String catalogId;
  final String name;

  /// Jumlah yang dipakai, dalam satuan baris stok ([unit]).
  final double take;
  final String unit;

  /// Sisa stok setelah dikurangi. 0 = habis → status `used`.
  final double remaining;
  final int? notifId;

  bool get usedUp => remaining <= _eps;

  Map<String, Object?> toJson() => {
        'pantryId': pantryId,
        'catalogId': catalogId,
        'qty': take,
        'unit': unit,
      };
}

/// Kebutuhan satu bahan resep dibandingkan dengan stok.
class IngredientNeed {
  const IngredientNeed({
    required this.catalogId,
    required this.name,
    required this.need,
    required this.unit,
    required this.have,
    required this.shortage,
    required this.optional,
    required this.staple,
    required this.uncomparable,
  });

  final String catalogId;
  final String name;

  /// Kebutuhan untuk porsi yang dipilih, dalam satuan resep [unit].
  final double need;
  final String unit;

  /// Stok yang bisa dibandingkan, dalam satuan resep.
  final double have;

  /// Kekurangan = kebutuhan − stok (≥ 0), dalam satuan resep.
  final double shortage;
  final bool optional;
  final bool staple;

  /// Ada stok dengan satuan yang tidak bisa dibandingkan (mis. "ikat" vs "batang").
  /// Bahan dianggap tersedia, tetapi tidak dikurangi otomatis.
  final bool uncomparable;

  /// Bahan wajib = bukan opsional dan bukan bumbu dasar (sama dengan skor 6.4).
  bool get isRequired => !optional && !staple;
  bool get isShort => shortage > _eps;
}

class RecipeStockPlan {
  const RecipeStockPlan(
      {required this.portions, required this.needs, required this.deductions});

  final int portions;
  final List<IngredientNeed> needs;
  final List<Deduction> deductions;

  /// Bahan wajib yang kurang → tombol "Tambah kekurangan ke belanja".
  List<IngredientNeed> get missingRequired =>
      needs.where((n) => n.isRequired && n.isShort).toList();

  bool get canCook => missingRequired.isEmpty;
}

/// Bandingkan resep (untuk [portions] porsi) dengan stok aktif.
/// Stok yang sudah lewat tanggal tidak dihitung (sama dengan skor resep).
/// Pengurangan memakai stok yang paling cepat kedaluwarsa lebih dulu.
RecipeStockPlan planRecipe({
  required Recipe recipe,
  required int portions,
  required Map<String, CatalogItem> catalog,
  required List<StockRow> stock,
  required DateTime now,
}) {
  final scale = recipe.portions <= 0 ? 1.0 : portions / recipe.portions;
  final needs = <IngredientNeed>[];
  final deductions = <Deduction>[];
  // sisa per baris stok, agar bahan yang muncul dua kali di resep tidak dihitung ganda
  final left = {for (final s in stock) s.id: s.qty};

  for (final ing in recipe.ingredients) {
    final item = catalog[ing.catalogId];
    final profile = profileOf(item, ing.unit);
    final need = ing.qty * scale;
    final rows = stock
        .where((s) =>
            s.catalogId == ing.catalogId && daysLeft(s.expiryDate, now) >= 0)
        .toList()
      ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));

    var remaining = need;
    var have = 0.0;
    var uncomparable = false;
    for (final row in rows) {
      final rowLeft = left[row.id]!;
      if (rowLeft <= _eps) continue;
      final inNeedUnit = convertQty(rowLeft, row.unit, ing.unit, profile);
      if (inNeedUnit == null) {
        uncomparable = true;
        continue;
      }
      have += inNeedUnit;
      if (remaining <= _eps) continue;
      final take = remaining < inNeedUnit ? remaining : inNeedUnit;
      remaining -= take;
      final takeRow = _round(rowLeft * (take / inNeedUnit));
      final after = _round(rowLeft - takeRow);
      left[row.id] = after;
      deductions.add(Deduction(
        pantryId: row.id,
        catalogId: ing.catalogId,
        name: row.name,
        take: takeRow,
        unit: row.unit,
        remaining: after <= _eps ? 0 : after,
        notifId: row.notifId,
      ));
    }
    final shortage =
        uncomparable ? 0.0 : (remaining > _eps ? _round(remaining) : 0.0);
    needs.add(IngredientNeed(
      catalogId: ing.catalogId,
      name: item?.name ?? ing.catalogId,
      need: _round(need),
      unit: ing.unit,
      have: _round(have),
      shortage: shortage,
      optional: ing.optional,
      staple: item?.staple ?? false,
      uncomparable: uncomparable,
    ));
  }
  return RecipeStockPlan(
      portions: portions,
      needs: needs,
      deductions: _mergeDeductions(deductions));
}

/// Satu baris stok yang dipakai dua bahan resep digabung menjadi satu pengurangan.
List<Deduction> _mergeDeductions(List<Deduction> list) {
  final byId = <int, Deduction>{};
  for (final d in list) {
    final prev = byId[d.pantryId];
    byId[d.pantryId] = prev == null
        ? d
        : Deduction(
            pantryId: d.pantryId,
            catalogId: d.catalogId,
            name: d.name,
            take: _round(prev.take + d.take),
            unit: d.unit,
            remaining: d.remaining,
            notifId: d.notifId,
          );
  }
  return byId.values.toList();
}

double _round(double v) => (v * 10000).round() / 10000;
