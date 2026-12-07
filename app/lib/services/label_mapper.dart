import 'dart:math' as math;

/// Pemetaan label hasil LLM ke katalog (Bagian 6.3 planning).
/// Lapis 1-3 berjalan di HP tanpa API. Lapis 4 (embedding) dipanggil terpisah oleh AiClient.
class MapResult {
  const MapResult(this.catalogId, this.score, this.layer);

  final String? catalogId;
  final double score;

  /// 1 = id dari model, 2 = nama/sinonim persis, 3 = fuzzy, 0 = tidak cocok.
  final int layer;

  bool get matched => catalogId != null;

  static const none = MapResult(null, 0, 0);
}

class CatalogEntry {
  const CatalogEntry(this.id, this.names);

  final String id;

  /// Nama + sinonim.
  final List<String> names;
}

class LabelMapper {
  LabelMapper(Iterable<CatalogEntry> entries, {this.fuzzyThreshold = 0.90})
      : _ids = {for (final e in entries) e.id},
        _byName = {
          for (final e in entries)
            for (final n in e.names) normalize(n): e.id,
        };

  final Set<String> _ids;
  final Map<String, String> _byName;
  final double fuzzyThreshold;

  static const _noise = {
    'segar',
    'mentah',
    'tua',
    'muda',
    'besar',
    'kecil',
    'potong',
    'buah',
    'biji'
  };

  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !_noise.contains(w))
      .join(' ');

  MapResult map({String? catalogId, required String label}) {
    if (catalogId != null && _ids.contains(catalogId)) {
      return MapResult(catalogId, 1, 1);
    }
    final n = normalize(label);
    if (n.isEmpty) return MapResult.none;
    final exact = _byName[n];
    if (exact != null) return MapResult(exact, 1, 2);

    var bestId = '';
    var best = 0.0;
    _byName.forEach((name, id) {
      final s = jaroWinkler(n, name);
      if (s > best) {
        best = s;
        bestId = id;
      }
    });
    if (best >= fuzzyThreshold) return MapResult(bestId, best, 3);
    return MapResult.none;
  }
}

double jaroWinkler(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;
  final range = math.max(0, math.max(a.length, b.length) ~/ 2 - 1);
  final aM = List<bool>.filled(a.length, false);
  final bM = List<bool>.filled(b.length, false);
  var matches = 0;
  for (var i = 0; i < a.length; i++) {
    final lo = math.max(0, i - range);
    final hi = math.min(i + range + 1, b.length);
    for (var j = lo; j < hi; j++) {
      if (bM[j] || a[i] != b[j]) continue;
      aM[i] = bM[j] = true;
      matches++;
      break;
    }
  }
  if (matches == 0) return 0;
  var t = 0;
  var k = 0;
  for (var i = 0; i < a.length; i++) {
    if (!aM[i]) continue;
    while (!bM[k]) {
      k++;
    }
    if (a[i] != b[k]) t++;
    k++;
  }
  final m = matches.toDouble();
  final jaro = (m / a.length + m / b.length + (m - t / 2) / m) / 3;
  var prefix = 0;
  for (var i = 0; i < math.min(4, math.min(a.length, b.length)); i++) {
    if (a[i] != b[i]) break;
    prefix++;
  }
  return jaro + prefix * 0.1 * (1 - jaro);
}
