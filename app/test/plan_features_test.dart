import 'package:flutter_test/flutter_test.dart';
import 'package:smartpantry/data/db/database.dart';
import 'package:smartpantry/data/reference_data.dart';
import 'package:smartpantry/features/recipes/domain/expiry_suggestion.dart';
import 'package:smartpantry/features/recipes/domain/recipe_stock.dart';
import 'package:smartpantry/features/recipes/presentation/cook_mode_page.dart';
import 'package:smartpantry/features/shopping/domain/share_text.dart';

ShoppingItem _shop(int id, String name,
        {int? price, int subtotal = 0, String? recipeId, bool checked = false}) =>
    ShoppingItem(
      id: id,
      catalogId: name.toLowerCase(),
      name: name,
      needQty: 1,
      buyQty: 1,
      marketUnit: 'kg',
      unitPrice: price,
      subtotal: subtotal,
      recipeId: recipeId,
      checked: checked,
      priceSource: 'acuan',
    );

Recipe _recipe(String id, List<String> ings, {List<String> optional = const []}) =>
    Recipe(
      id: id,
      title: id,
      portions: 2,
      minutes: 20,
      ingredients: [
        for (final i in ings)
          RecipeIngredient(catalogId: i, qty: 1, unit: 'buah', optional: false),
        for (final i in optional)
          RecipeIngredient(catalogId: i, qty: 1, unit: 'buah', optional: true),
      ],
      steps: const ['masak'],
      source: 'uji',
      emb: const [],
    );

StockRow _stock(int id, String catalogId, DateTime expiry) => StockRow(
      id: id,
      catalogId: catalogId,
      name: catalogId,
      qty: 1,
      unit: 'buah',
      expiryDate: expiry,
    );

void main() {
  test('shoppingShareText: rencana dulu, centang, total + tanpa harga', () {
    final text = shoppingShareText([
      _shop(1, 'Susu', price: 18000, subtotal: 18000),
      _shop(2, 'Cabai', price: 50000, subtotal: 12500, recipeId: 'rencana'),
      _shop(3, 'Tongkol', recipeId: 'rencana', checked: true),
    ]);
    final lines = text.split('\n');
    expect(lines.first, '🛒 Belanja SmartPantry');
    final plan = lines.indexOf('📋 Rencana');
    final other = lines.indexOf('Lainnya');
    expect(plan, greaterThan(0));
    expect(other, greaterThan(plan));
    expect(lines[plan + 1], startsWith('☐ Cabai'));
    expect(lines[plan + 1], contains('12.500'));
    expect(lines[plan + 2], startsWith('☑ Tongkol'));
    expect(lines[other + 1], startsWith('☐ Susu'));
    expect(lines.last, contains('30.500'));
    expect(lines.last, contains('+1 belum ada harga'));
  });

  test('shoppingShareText tanpa rencana: tanpa judul grup', () {
    final text = shoppingShareText([_shop(1, 'Susu')]);
    expect(text, isNot(contains('Rencana')));
    expect(text, isNot(contains('Lainnya')));
  });

  test('stepMinutes membaca "N menit" dan rentang', () {
    expect(stepMinutes('Tumis bumbu 5 menit hingga harum'), 5);
    expect(stepMinutes('Rebus 10-15 menit'), 15);
    expect(stepMinutes('Masak 10 – 12 Menit'), 12);
    expect(stepMinutes('Sajikan hangat'), isNull);
    expect(stepMinutes('Diamkan 0 menit'), isNull);
  });

  group('expirySuggestion', () {
    final now = DateTime(2026, 12, 9, 10);
    final soto = _recipe('soto', ['ayam']);
    final balado = _recipe('balado', ['tomat', 'cabai']);
    final salad = _recipe('salad', ['wortel'], optional: ['tomat']);

    test('bahan paling cepat basi + resep teratas yang memakainya', () {
      final s = expirySuggestion([
        _stock(1, 'ayam', DateTime(2026, 12, 12)),
        _stock(2, 'tomat', DateTime(2026, 12, 10)),
      ], [salad, soto, balado], now)!;
      expect(s.item.catalogId, 'tomat');
      expect(s.days, 1);
      expect(s.recipe.id, 'balado'); // salad memakai tomat hanya opsional
    });

    test('lewat batas hari, sudah basi, atau tanpa resep → null', () {
      expect(
          expirySuggestion(
              [_stock(1, 'tomat', DateTime(2026, 12, 20))], [balado], now),
          isNull);
      expect(
          expirySuggestion(
              [_stock(1, 'tomat', DateTime(2026, 12, 1))], [balado], now),
          isNull);
      expect(
          expirySuggestion(
              [_stock(1, 'susu', DateTime(2026, 12, 10))], [balado], now),
          isNull);
    });

    test('daysText', () {
      expect(daysText(0), 'habis hari ini');
      expect(daysText(1), 'habis besok');
      expect(daysText(3), '3 hari lagi');
    });
  });
}
