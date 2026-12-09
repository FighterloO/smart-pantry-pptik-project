import '../../../core/expiry.dart';
import '../../../data/reference_data.dart';
import 'recipe_stock.dart';

/// Saran Beranda: bahan yang paling cepat basi (0..[maxDays] hari lagi) dan resep
/// teratas yang memakainya.
class ExpirySuggestion {
  const ExpirySuggestion(
      {required this.item, required this.days, required this.recipe});

  final StockRow item;
  final int days;
  final Recipe recipe;
}

/// [ranked] sudah terurut (skor resep, bahan hampir basi lebih tinggi). Bahan
/// diperiksa dari yang paling cepat basi; bahan tanpa resep dilewati.
ExpirySuggestion? expirySuggestion(
  List<StockRow> stock,
  List<Recipe> ranked,
  DateTime now, {
  int maxDays = 3,
}) {
  final soon = [
    for (final s in stock)
      if (s.catalogId != null &&
          daysLeft(s.expiryDate, now) >= 0 &&
          daysLeft(s.expiryDate, now) <= maxDays)
        s
  ]..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
  for (final s in soon) {
    for (final r in ranked) {
      if (r.ingredients.any((i) => i.catalogId == s.catalogId && !i.optional)) {
        return ExpirySuggestion(
            item: s, days: daysLeft(s.expiryDate, now), recipe: r);
      }
    }
  }
  return null;
}

/// "hari ini" · "besok" · "2 hari lagi".
String daysText(int days) => switch (days) {
      0 => 'habis hari ini',
      1 => 'habis besok',
      _ => '$days hari lagi',
    };
