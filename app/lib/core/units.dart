/// Konversi satuan resep ⇄ satuan pasar (Bagian 6.5 planning).
///
/// Satuan hitung (buah, siung, butir, ikat, batang, potong, papan) hanya bisa
/// diubah ke berat lewat `gramsPerUnit` katalog, dan hanya untuk `defaultUnit`
/// bahan itu. Bila tidak ada jalur konversi, fungsi mengembalikan `null`
/// (atau [MarketNeed.exact] = false), bukan nol diam-diam.
library;

/// Gram per 1 satuan berat.
const Map<String, double> _gram = {'gram': 1, 'kg': 1000, 'ons': 100};

/// Mililiter per 1 satuan volume (sendok takar standar).
const Map<String, double> _ml = {'ml': 1, 'liter': 1000, 'sdm': 15, 'sdt': 5};

const Map<String, String> _alias = {
  'g': 'gram',
  'gr': 'gram',
  'gram': 'gram',
  'kilogram': 'kg',
  'kilo': 'kg',
  'l': 'liter',
  'ltr': 'liter',
  'sendok makan': 'sdm',
  'sendok teh': 'sdt',
  'btr': 'butir',
  'bh': 'buah',
  'btg': 'batang',
  'pcs': 'buah',
};

/// Huruf kecil, tanpa spasi tepi, alias disatukan ("gr" → "gram").
String normalizeUnit(String unit) {
  final u = unit.trim().toLowerCase();
  return _alias[u] ?? u;
}

bool isMassUnit(String unit) => _gram.containsKey(normalizeUnit(unit));
bool isVolumeUnit(String unit) => _ml.containsKey(normalizeUnit(unit));

/// Profil satuan satu bahan katalog.
class UnitProfile {
  const UnitProfile({required this.defaultUnit, required this.gramsPerUnit});

  /// Satuan resep/inventaris yang biasa dipakai (mis. "siung").
  final String defaultUnit;

  /// Berat 1 [defaultUnit] dalam gram. 0 = tidak diketahui.
  final double gramsPerUnit;
}

/// Ubah [qty] dari satuan [from] ke [to].
/// Mengembalikan `null` bila tidak ada jalur konversi yang sah.
double? convertQty(double qty, String from, String to, UnitProfile profile) {
  final f = normalizeUnit(from);
  final t = normalizeUnit(to);
  if (f == t) return qty;
  if (_gram.containsKey(f) && _gram.containsKey(t)) {
    return qty * _gram[f]! / _gram[t]!;
  }
  if (_ml.containsKey(f) && _ml.containsKey(t)) return qty * _ml[f]! / _ml[t]!;
  final grams = _toGrams(qty, f, profile);
  if (grams == null) return null;
  return _fromGrams(grams, t, profile);
}

double? _toGrams(double qty, String unit, UnitProfile p) {
  if (_gram.containsKey(unit)) return qty * _gram[unit]!;
  final d = normalizeUnit(p.defaultUnit);
  if (p.gramsPerUnit <= 0) return null;
  if (unit == d) return qty * p.gramsPerUnit;
  // sdm ⇄ sdt ⇄ ml lewat volume, lalu ke gram memakai berat 1 defaultUnit (bila defaultUnit volume)
  if (_ml.containsKey(unit) && _ml.containsKey(d)) {
    return qty * _ml[unit]! / _ml[d]! * p.gramsPerUnit;
  }
  return null;
}

double? _fromGrams(double grams, String unit, UnitProfile p) {
  if (_gram.containsKey(unit)) return grams / _gram[unit]!;
  final d = normalizeUnit(p.defaultUnit);
  if (p.gramsPerUnit <= 0) return null;
  if (unit == d) return grams / p.gramsPerUnit;
  if (_ml.containsKey(unit) && _ml.containsKey(d)) {
    return grams / p.gramsPerUnit * _ml[d]! / _ml[unit]!;
  }
  return null;
}

/// Kebutuhan dalam satuan pasar.
class MarketNeed {
  const MarketNeed(
      {required this.qty, required this.unit, required this.exact, this.note});

  /// Jumlah dalam satuan pasar (sebelum dibulatkan ke minBuy).
  final double qty;
  final String unit;

  /// false = satuan tidak bisa dikonversi; [qty] adalah perkiraan minimal (1 × minBuy).
  final bool exact;

  /// Penjelasan untuk pengguna bila [exact] false.
  final String? note;
}

/// Ubah kebutuhan resep ke satuan pasar. Bila tidak bisa dikonversi
/// (mis. "batang" → "ikat" tanpa berat per ikat), hasilnya perkiraan
/// 1 × [minBuy] dan diberi catatan, bukan nol.
MarketNeed toMarketNeed({
  required double qty,
  required String unit,
  required String marketUnit,
  required double minBuy,
  required UnitProfile profile,
}) {
  if (qty <= 0) return MarketNeed(qty: 0, unit: marketUnit, exact: true);
  final v = convertQty(qty, unit, marketUnit, profile);
  if (v != null) return MarketNeed(qty: v, unit: marketUnit, exact: true);
  return MarketNeed(
    qty: minBuy,
    unit: marketUnit,
    exact: false,
    note:
        'perkiraan: ${formatQty(qty, unit)} tidak bisa dihitung ke $marketUnit, '
        'dibeli ${formatQty(minBuy, marketUnit)}',
  );
}

/// Angka gaya Indonesia tanpa nol berlebih: 0.25 → "0,25", 2.0 → "2".
String formatNumber(double v) {
  final r = (v * 1000).round() / 1000;
  if (r == r.roundToDouble()) return r.toInt().toString();
  var s = r.toStringAsFixed(3);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s.replaceAll('.', ',');
}

/// "0,5 kg", "2 batang". Dengan [smallInGrams], 0,3 kg ditulis "300 g".
String formatQty(double qty, String unit, {bool smallInGrams = false}) {
  final u = normalizeUnit(unit);
  if (smallInGrams && u == 'kg' && qty > 0 && qty < 1) {
    return '${formatNumber(qty * 1000)} g';
  }
  if (smallInGrams && u == 'liter' && qty > 0 && qty < 1) {
    return '${formatNumber(qty * 1000)} ml';
  }
  if (u == 'gram') return '${formatNumber(qty)} g';
  return '${formatNumber(qty)} $unit';
}
