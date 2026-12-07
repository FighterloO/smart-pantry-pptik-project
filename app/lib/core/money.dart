import 'package:intl/intl.dart';

/// Aturan hitung belanja (Bagian 6.5 planning). Uang selalu int Rupiah.
class BuyLine {
  const BuyLine({required this.buyQty, required this.subtotal});

  /// Jumlah yang dibeli dalam satuan pasar (mis. kg, ikat).
  final double buyQty;

  /// Rupiah, sudah dibulatkan ke Rp100 terdekat.
  final int subtotal;

  static const zero = BuyLine(buyQty: 0, subtotal: 0);
}

/// [need], [stock], [minBuy] dalam satuan pasar yang sama.
/// [pricePerUnit] = harga per 1 satuan pasar.
BuyLine computeBuy({
  required double need,
  required double stock,
  required double minBuy,
  required int pricePerUnit,
}) {
  assert(minBuy > 0);
  final shortage = need - stock;
  if (shortage <= 0) return BuyLine.zero;
  // epsilon mencegah 0.25/0.25 = 1.0000000001 menjadi 2 langkah
  final steps = (shortage / minBuy - 1e-9).ceil();
  final buyQty = steps * minBuy;
  return BuyLine(buyQty: buyQty, subtotal: roundTo100(buyQty * pricePerUnit));
}

int roundTo100(double rupiah) => (rupiah / 100).round() * 100;

int totalOf(Iterable<BuyLine> lines) =>
    lines.fold(0, (sum, l) => sum + l.subtotal);

final _rupiah =
    NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0);

String formatRupiah(int value) => _rupiah.format(value);
