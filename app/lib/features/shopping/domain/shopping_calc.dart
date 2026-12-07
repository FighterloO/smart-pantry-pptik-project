import '../../../core/money.dart';
import '../../../core/units.dart';
import '../../../data/reference_data.dart';
import '../../recipes/domain/recipe_stock.dart';

// Hitung daftar belanja (Bagian 6.5 planning), murni tanpa UI/DB.

/// "Harga saya" dari tabel `price_overrides`.
class MyPrice {
  const MyPrice({required this.unitPrice, required this.updatedAt});

  final int unitPrice;
  final DateTime updatedAt;
}

/// Harga per 1 satuan pasar beserta asal-usulnya.
class PriceQuote {
  const PriceQuote(
      {required this.unitPrice,
      required this.source,
      this.reference,
      this.updatedAt});

  final int unitPrice;

  /// `saya` (price_overrides) atau `acuan` (prices.json).
  final String source;

  /// Entri prices.json, bila harga berasal dari acuan.
  final PriceEntry? reference;

  /// Tanggal harga saya diubah.
  final DateTime? updatedAt;

  bool get isMine => source == 'saya';
}

/// Urutan: harga saya → prices.json. `null` bila harga tidak ada (jangan dihitung nol).
/// Harga acuan dengan satuan lain dikonversi ke satuan pasar bila bisa.
PriceQuote? quotePrice(CatalogItem item, Map<String, MyPrice> mine,
    Map<String, PriceEntry> prices) {
  final m = mine[item.id];
  if (m != null && m.unitPrice > 0) {
    return PriceQuote(
        unitPrice: m.unitPrice, source: 'saya', updatedAt: m.updatedAt);
  }
  final p = prices[item.id];
  if (p == null || p.price <= 0) return null;
  // berapa satuan harga acuan di dalam 1 satuan pasar
  final factor =
      convertQty(1, item.marketUnit, p.unit, profileOf(item, item.defaultUnit));
  if (factor == null) return null;
  return PriceQuote(
      unitPrice: (p.price * factor).round(), source: 'acuan', reference: p);
}

/// Satu baris daftar belanja (sebelum disimpan ke `shopping_items`).
class ShoppingLine {
  const ShoppingLine({
    required this.catalogId,
    required this.name,
    required this.needQty,
    required this.buyQty,
    required this.marketUnit,
    required this.minBuy,
    required this.exact,
    this.unitPrice,
    this.subtotal,
    this.priceSource = 'acuan',
    this.recipeId,
    this.note,
  });

  final String catalogId;
  final String name;

  /// Kekurangan dalam satuan pasar (belum dibulatkan).
  final double needQty;

  /// Jumlah beli, kelipatan [minBuy].
  final double buyQty;
  final String marketUnit;
  final double minBuy;

  /// false = satuan resep tidak bisa dikonversi; [needQty] perkiraan.
  final bool exact;

  /// null = harga belum ada → tampilkan "isi harga saya".
  final int? unitPrice;

  /// null bila [unitPrice] null. Rupiah, dibulatkan ke Rp100.
  final int? subtotal;
  final String priceSource;
  final String? recipeId;
  final String? note;

  bool get hasPrice => unitPrice != null;
}

/// Hitung jumlah beli & subtotal dari kekurangan dalam satuan pasar.
ShoppingLine lineFor({
  required CatalogItem item,
  required double needMarket,
  required PriceQuote? price,
  bool exact = true,
  String? recipeId,
  String? note,
}) {
  final buy = computeBuy(
      need: needMarket,
      stock: 0,
      minBuy: item.minBuy,
      pricePerUnit: price?.unitPrice ?? 0);
  return ShoppingLine(
    catalogId: item.id,
    name: item.name,
    needQty: _round(needMarket),
    buyQty: _round(buy.buyQty),
    marketUnit: item.marketUnit,
    minBuy: item.minBuy,
    exact: exact,
    unitPrice: price?.unitPrice,
    subtotal: price == null ? null : buy.subtotal,
    priceSource: price?.source ?? 'acuan',
    recipeId: recipeId,
    note: note,
  );
}

/// Kekurangan bahan wajib sebuah resep → baris belanja (UC09).
/// Bumbu dasar dan bahan opsional tidak dimasukkan.
List<ShoppingLine> shortageLines({
  required Recipe recipe,
  required RecipeStockPlan plan,
  required Map<String, CatalogItem> catalog,
  required Map<String, MyPrice> myPrices,
  required Map<String, PriceEntry> prices,
}) {
  final lines = <ShoppingLine>[];
  for (final n in plan.missingRequired) {
    final item = catalog[n.catalogId];
    if (item == null) continue;
    final market = toMarketNeed(
      qty: n.shortage,
      unit: n.unit,
      marketUnit: item.marketUnit,
      minBuy: item.minBuy,
      profile: profileOf(item, n.unit),
    );
    lines.add(lineFor(
      item: item,
      needMarket: market.qty,
      price: quotePrice(item, myPrices, prices),
      exact: market.exact,
      recipeId: recipe.id,
      note: market.note,
    ));
  }
  return mergeLines(lines, catalog, myPrices, prices);
}

/// Gabungkan baris dengan bahan yang sama: kebutuhan dijumlah lalu dibulatkan ulang
/// (bukan menjumlah jumlah beli yang sudah dibulatkan).
List<ShoppingLine> mergeLines(
  List<ShoppingLine> lines,
  Map<String, CatalogItem> catalog,
  Map<String, MyPrice> myPrices,
  Map<String, PriceEntry> prices,
) {
  final order = <String>[];
  final byId = <String, List<ShoppingLine>>{};
  for (final l in lines) {
    byId.putIfAbsent(l.catalogId, () {
      order.add(l.catalogId);
      return [];
    }).add(l);
  }
  return [
    for (final id in order)
      if (byId[id]!.length == 1 || catalog[id] == null)
        byId[id]!.first
      else
        lineFor(
          item: catalog[id]!,
          needMarket: byId[id]!.fold(0.0, (s, l) => s + l.needQty),
          price: quotePrice(catalog[id]!, myPrices, prices),
          exact: byId[id]!.every((l) => l.exact),
          recipeId: byId[id]!.first.recipeId,
          note: byId[id]!.map((l) => l.note).whereType<String>().firstOrNull,
        ),
  ];
}

/// Total estimasi: hanya baris yang punya harga. [missing] = banyak baris tanpa harga.
({int total, int missing}) estimateTotal(
    Iterable<({int? unitPrice, int subtotal})> rows) {
  var total = 0, missing = 0;
  for (final r in rows) {
    if (r.unitPrice == null) {
      missing++;
    } else {
      total += r.subtotal;
    }
  }
  return (total: total, missing: missing);
}

/// Estimasi biaya kekurangan untuk filter "Paling hemat".
class RecipeCost {
  const RecipeCost(
      {required this.total, required this.missingPrices, required this.items});

  final int total;
  final int missingPrices;
  final int items;

  static const free = RecipeCost(total: 0, missingPrices: 0, items: 0);
}

RecipeCost costOf(List<ShoppingLine> lines) => RecipeCost(
      total: lines.fold(0, (s, l) => s + (l.subtotal ?? 0)),
      missingPrices: lines.where((l) => !l.hasPrice).length,
      items: lines.length,
    );

/// Urutan "Paling hemat": biaya termurah dulu. Resep yang biayanya belum pasti
/// (ada bahan tanpa harga) ditaruh setelah semua resep yang harganya lengkap.
int compareCost(RecipeCost a, RecipeCost b) {
  final ua = a.missingPrices > 0 ? 1 : 0;
  final ub = b.missingPrices > 0 ? 1 : 0;
  if (ua != ub) return ua.compareTo(ub);
  final c = a.total.compareTo(b.total);
  if (c != 0) return c;
  return a.missingPrices.compareTo(b.missingPrices);
}

double _round(double v) => (v * 10000).round() / 10000;
