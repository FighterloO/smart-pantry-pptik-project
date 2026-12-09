import '../../../core/money.dart';
import '../../../core/units.dart';
import '../../../data/db/database.dart';
import '../../mealprep/domain/meal_prep.dart';
import 'shopping_calc.dart';

/// Baris belanja yang berasal dari Rencana (dikelompokkan di atas).
bool isPlanItem(ShoppingItem it) => it.recipeId == planRecipeId;

/// Teks daftar belanja untuk dikirim lewat WhatsApp dsb.
///
/// ```
/// 🛒 Belanja SmartPantry
///
/// 📋 Rencana
/// ☐ Cabai merah 0,25 kg – Rp12.500
/// ☑ Tongkol 2 ekor
///
/// ≈ Rp12.500 (+1 belum ada harga)
/// ```
String shoppingShareText(List<ShoppingItem> items) {
  String line(ShoppingItem it) {
    final price = it.unitPrice == null ? '' : ' – ${formatRupiah(it.subtotal)}';
    return '${it.checked ? '☑' : '☐'} ${it.name} '
        '${formatQty(it.buyQty, it.marketUnit)}$price';
  }

  final plan = items.where(isPlanItem).toList();
  final other = items.where((it) => !isPlanItem(it)).toList();
  final out = <String>['🛒 Belanja SmartPantry', ''];
  if (plan.isNotEmpty) {
    out.add('📋 Rencana');
    out.addAll(plan.map(line));
    if (other.isNotEmpty) out.addAll(['', 'Lainnya']);
  }
  out.addAll(other.map(line));

  final est = estimateTotal(
      items.map((it) => (unitPrice: it.unitPrice, subtotal: it.subtotal)));
  if (est.total > 0 || est.missing > 0) {
    out.add('');
    out.add('≈ ${formatRupiah(est.total)}'
        '${est.missing > 0 ? ' (+${est.missing} belum ada harga)' : ''}');
  }
  return out.join('\n');
}
