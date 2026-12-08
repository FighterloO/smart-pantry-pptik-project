import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartpantry/data/reference_data.dart';
import 'package:smartpantry/features/mealprep/domain/meal_prep.dart';
import 'package:smartpantry/features/recipes/domain/recipe_stock.dart';

CatalogItem _item(String id,
        {String unit = 'buah', double grams = 0, bool staple = false}) =>
    CatalogItem(
      id: id,
      name: id,
      synonyms: const [],
      category: 'bumbu',
      detectable: false,
      shelfDaysRoom: 3,
      shelfDaysFridge: 7,
      defaultUnit: unit,
      marketUnit: 'kg',
      minBuy: 0.25,
      gramsPerUnit: grams,
      staple: staple,
      emb: const [],
    );

RecipeIngredient _ing(String id, double qty, String unit) =>
    RecipeIngredient(catalogId: id, qty: qty, unit: unit, optional: false);

Recipe _recipe(String id, List<RecipeIngredient> ings, {String? bumbu}) =>
    Recipe(
      id: id,
      title: id,
      portions: 2,
      minutes: 20,
      ingredients: ings,
      steps: const ['masak'],
      source: 'uji',
      emb: const [],
      bumbu: bumbu,
    );

void main() {
  final catalog = {
    'cabai_merah': _item('cabai_merah', unit: 'gram', grams: 1),
    'bawang_merah': _item('bawang_merah', unit: 'siung', grams: 5),
    'terong': _item('terong', grams: 200),
    'telur_ayam': _item('telur_ayam', unit: 'butir', grams: 60),
  };
  final merah = Bumbu(
    id: 'merah',
    name: 'Bumbu Merah',
    color: 0xFFC8402F,
    summary: '',
    paste: {'cabai_merah', 'bawang_merah'},
    steps: const ['haluskan'],
    storage: '',
  );
  final terong = _recipe(
      'terong_balado',
      [
        _ing('terong', 2, 'buah'),
        _ing('cabai_merah', 100, 'gram'),
        _ing('bawang_merah', 6, 'siung'),
      ],
      bumbu: 'merah');
  final telur = _recipe(
      'telur_balado',
      [
        _ing('telur_ayam', 4, 'butir'),
        _ing('cabai_merah', 0.2, 'kg'),
        _ing('bawang_merah', 4, 'siung'),
      ],
      bumbu: 'merah');

  test('bumbuTotals menjumlah bahan bumbu lintas resep dan satuan', () {
    final lines = bumbuTotals(merah, [terong, telur], catalog);
    final byId = {for (final l in lines) l.catalogId: l};
    expect(byId.keys, ['cabai_merah', 'bawang_merah']);
    expect(byId['cabai_merah']!.qty, 300); // 100 g + 0,2 kg
    expect(byId['cabai_merah']!.unit, 'gram');
    expect(byId['bawang_merah']!.qty, 10);
    expect(byId.containsKey('terong'), isFalse); // bukan bahan bumbu
  });

  test('bumbuShares sebanding berat bumbu tiap resep, total 1', () {
    final s = bumbuShares(merah, [terong, telur], catalog);
    // terong: 100 g + 30 g = 130; telur: 200 g + 20 g = 220
    expect(s['terong_balado']!, closeTo(130 / 350, 1e-9));
    expect(s['telur_balado']!, closeTo(220 / 350, 1e-9));
    expect(s.values.fold(0.0, (a, b) => a + b), closeTo(1, 1e-9));
  });

  test('combinedRecipe: stok dipakai sekali untuk semua masakan', () {
    final stock = [
      StockRow(
        id: 1,
        catalogId: 'cabai_merah',
        name: 'Cabai merah',
        qty: 250,
        unit: 'gram',
        expiryDate: DateTime(2030),
        notifId: null,
      ),
    ];
    final plan = planRecipe(
      recipe: combinedRecipe([terong, telur]),
      portions: 1,
      catalog: catalog,
      stock: stock,
      now: DateTime(2026, 12, 8),
    );
    final cabai =
        plan.needs.where((n) => n.catalogId == 'cabai_merah').toList();
    // 100 g dari stok untuk resep 1, sisa 150 g untuk 200 g resep 2 → kurang 50 g
    // satuan tiap baris = satuan resepnya: 0,05 kg = 50 g
    expect(cabai.map((n) => n.shortage).toList(), [0, 0.05]);
    expect(cabai.map((n) => n.unit).toList(), ['gram', 'kg']);
  });

  test('MealPrepPlan JSON bolak-balik; JSON rusak → null', () {
    final p = MealPrepPlan(
      bumbuId: 'merah',
      recipeIds: const ['terong_balado', 'telur_balado'],
      createdAt: DateTime(2026, 12, 8, 9),
      done: const {'bumbu'},
    );
    final back = MealPrepPlan.fromJson(jsonDecode(jsonEncode(p.toJson())))!;
    expect(back.bumbuId, 'merah');
    expect(back.recipeIds, p.recipeIds);
    expect(back.done, {'bumbu'});
    expect(back.createdAt, p.createdAt);
    expect(MealPrepPlan.fromJson({'bumbuId': 1}), isNull);
    expect(MealPrepPlan.fromJson('x'), isNull);
  });

  test(
      'data bawaan: setiap bumbu resep ada di bumbu.json, tiap bumbu punya resep',
      () {
    final b = jsonDecode(File('assets/data/bumbu.json').readAsStringSync())
        as Map<String, dynamic>;
    final r = jsonDecode(File('assets/data/recipes.json').readAsStringSync())
        as Map<String, dynamic>;
    final bumbuIds = {
      for (final e in b['items'] as List) (e as Map<String, dynamic>)['id']
    };
    final used = <String>{};
    for (final e in r['items'] as List) {
      final id = (e as Map<String, dynamic>)['bumbu'] as String?;
      if (id != null) {
        expect(bumbuIds, contains(id));
        used.add(id);
      }
    }
    expect(used, bumbuIds);
  });
}
