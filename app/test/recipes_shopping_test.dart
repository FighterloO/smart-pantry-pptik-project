import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartpantry/core/units.dart';
import 'package:smartpantry/data/db/database.dart';
import 'package:smartpantry/data/reference_data.dart';
import 'package:smartpantry/features/recipes/data/cooking_repository.dart';
import 'package:smartpantry/features/recipes/domain/recipe_stock.dart';
import 'package:smartpantry/features/shopping/data/shopping_repository.dart';
import 'package:smartpantry/features/shopping/domain/shopping_calc.dart';

CatalogItem cat(
  String id, {
  required String unit,
  required String market,
  required double minBuy,
  required double grams,
  bool staple = false,
  int room = 3,
  int fridge = 7,
}) =>
    CatalogItem(
      id: id,
      name: id[0].toUpperCase() + id.substring(1).replaceAll('_', ' '),
      synonyms: const [],
      category: 'sayur',
      detectable: true,
      shelfDaysRoom: room,
      shelfDaysFridge: fridge,
      defaultUnit: unit,
      marketUnit: market,
      minBuy: minBuy,
      gramsPerUnit: grams,
      staple: staple,
      emb: const [],
    );

// Nilai sama dengan app/assets/data/catalog.json
final catalog = {
  for (final c in [
    cat('kentang',
        unit: 'buah',
        market: 'kg',
        minBuy: 0.25,
        grams: 150,
        room: 21,
        fridge: 30),
    cat('wortel',
        unit: 'buah',
        market: 'kg',
        minBuy: 0.25,
        grams: 100,
        room: 5,
        fridge: 14),
    cat('daun_bawang',
        unit: 'batang',
        market: 'ikat',
        minBuy: 1,
        grams: 20,
        room: 2,
        fridge: 7),
    cat('bawang_merah', unit: 'siung', market: 'kg', minBuy: 0.25, grams: 8),
    cat('tomat', unit: 'buah', market: 'kg', minBuy: 0.25, grams: 100),
    cat('garam',
        unit: 'sdt', market: 'bungkus', minBuy: 1, grams: 5, staple: true),
    cat('minyak_goreng',
        unit: 'sdm', market: 'liter', minBuy: 1, grams: 13, staple: true),
    cat('bayam',
        unit: 'ikat',
        market: 'ikat',
        minBuy: 1,
        grams: 250,
        room: 1,
        fridge: 3),
  ])
    c.id: c,
};

RecipeIngredient ing(String id, double qty, String unit,
        {bool optional = false}) =>
    RecipeIngredient(catalogId: id, qty: qty, unit: unit, optional: optional);

/// Sayur Sop dari mockup layar 5 / Bagian 6.5 (3 porsi).
final sayurSop = Recipe(
  id: 'sayur_sop',
  title: 'Sayur Sop',
  portions: 3,
  minutes: 35,
  ingredients: [
    ing('kentang', 2, 'buah'), // 300 g
    ing('wortel', 2, 'buah'), // 200 g
    ing('daun_bawang', 2, 'batang'),
    ing('tomat', 1, 'buah', optional: true),
    ing('garam', 1, 'sdt'),
  ],
  steps: const [],
  source: 'tes',
  emb: const [],
);

PriceEntry price(int p, String unit) => PriceEntry(
    unit: unit, price: p, source: 'Info Pangan Jakarta', date: '2026-11-18');

final prices = {
  'kentang': price(18000, 'kg'),
  'wortel': price(14000, 'kg'),
  'daun_bawang': price(2000, 'ikat'),
};

final now = DateTime(2026, 12, 7, 10);

StockRow row(int id, String catalogId, double qty, String unit,
        {int days = 5, int? notifId}) =>
    StockRow(
      id: id,
      catalogId: catalogId,
      name: catalog[catalogId]?.name ?? catalogId,
      qty: qty,
      unit: unit,
      expiryDate: now.add(Duration(days: days)),
      notifId: notifId,
    );

UnitProfile prof(String id) => profileOf(catalog[id], catalog[id]!.defaultUnit);

void main() {
  group('konversi satuan', () {
    test('satuan hitung → satuan pasar lewat gramsPerUnit', () {
      expect(convertQty(2, 'buah', 'kg', prof('kentang')), closeTo(0.3, 1e-9));
      expect(convertQty(3, 'siung', 'gram', prof('bawang_merah')),
          closeTo(24, 1e-9));
      expect(convertQty(0.5, 'kg', 'buah', prof('kentang')),
          closeTo(3.3333, 1e-3));
      expect(convertQty(2, 'ikat', 'ikat', prof('bayam')), 2);
    });

    test('berat & volume (sendok takar)', () {
      expect(convertQty(250, 'gr', 'kg', prof('kentang')), closeTo(0.25, 1e-9));
      expect(convertQty(1, 'sdm', 'sdt', prof('garam')), closeTo(3, 1e-9));
      expect(convertQty(2, 'sdm', 'liter', prof('minyak_goreng')),
          closeTo(0.03, 1e-9));
      expect(convertQty(1, 'sdm', 'gram', prof('garam')),
          closeTo(15, 1e-9)); // 3 sdt × 5 g
    });

    test('tidak bisa dikonversi → null, bukan nol', () {
      expect(convertQty(2, 'batang', 'ikat', prof('daun_bawang')), isNull);
      expect(convertQty(1, 'sdt', 'bungkus', prof('garam')), isNull);
      const unknown = UnitProfile(defaultUnit: 'buah', gramsPerUnit: 0);
      expect(convertQty(2, 'buah', 'kg', unknown), isNull);
    });

    test(
        'kebutuhan pasar: perkiraan minBuy + catatan bila tidak bisa dikonversi',
        () {
      final ok = toMarketNeed(
          qty: 2,
          unit: 'buah',
          marketUnit: 'kg',
          minBuy: 0.25,
          profile: prof('kentang'));
      expect(ok.exact, isTrue);
      expect(ok.qty, closeTo(0.3, 1e-9));
      final approx = toMarketNeed(
          qty: 2,
          unit: 'batang',
          marketUnit: 'ikat',
          minBuy: 1,
          profile: prof('daun_bawang'));
      expect(approx.exact, isFalse);
      expect(approx.qty, 1);
      expect(approx.note, contains('2 batang'));
    });

    test('format angka & satuan', () {
      expect(normalizeUnit(' Gr '), 'gram');
      expect(formatQty(0.25, 'kg'), '0,25 kg');
      expect(formatQty(0.3, 'kg', smallInGrams: true), '300 g');
      expect(formatQty(2, 'batang'), '2 batang');
    });
  });

  group('kekurangan resep → daftar belanja (Bagian 6.5)', () {
    test('contoh Sayur Sop: total Rp14.500', () {
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: const [],
          now: now);
      expect(plan.canCook, isFalse);
      final lines = shortageLines(
          recipe: sayurSop,
          plan: plan,
          catalog: catalog,
          myPrices: const {},
          prices: prices);
      // bumbu dasar (garam) dan bahan opsional (tomat) tidak masuk
      expect(
          lines.map((l) => l.catalogId), ['kentang', 'wortel', 'daun_bawang']);
      expect(lines.map((l) => l.buyQty), [0.5, 0.25, 1]);
      expect(lines.map((l) => l.subtotal), [9000, 3500, 2000]);
      expect(lines[2].exact, isFalse);
      final est = estimateTotal(lines
          .map((l) => (unitPrice: l.unitPrice, subtotal: l.subtotal ?? 0)));
      expect(est.total, 14500);
      expect(est.missing, 0);
      expect(costOf(lines).total, 14500);
    });

    test('stok sebagian mengurangi kekurangan', () {
      // ada 1 kentang (150 g) → kurang 150 g → beli 0,25 kg = Rp4.500
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: [row(1, 'kentang', 1, 'buah')],
          now: now);
      final lines = shortageLines(
          recipe: sayurSop,
          plan: plan,
          catalog: catalog,
          myPrices: const {},
          prices: prices);
      final k = lines.firstWhere((l) => l.catalogId == 'kentang');
      expect(k.needQty, closeTo(0.15, 1e-9));
      expect(k.buyQty, 0.25);
      expect(k.subtotal, 4500);
    });

    test('harga tidak ada → isi harga saya, tidak dihitung nol', () {
      final noWortel = {...prices}..remove('wortel');
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: const [],
          now: now);
      final lines = shortageLines(
          recipe: sayurSop,
          plan: plan,
          catalog: catalog,
          myPrices: const {},
          prices: noWortel);
      final w = lines.firstWhere((l) => l.catalogId == 'wortel');
      expect(w.hasPrice, isFalse);
      expect(w.unitPrice, isNull);
      expect(w.subtotal, isNull);
      expect(w.buyQty, 0.25); // jumlah beli tetap dihitung
      final est = estimateTotal(lines
          .map((l) => (unitPrice: l.unitPrice, subtotal: l.subtotal ?? 0)));
      expect(est.total, 11000);
      expect(est.missing, 1);
      // harga 0 di prices.json juga dianggap tidak ada
      expect(
          quotePrice(catalog['wortel']!, const {}, {'wortel': price(0, 'kg')}),
          isNull);
    });

    test(
        'harga saya mengalahkan harga acuan; harga acuan satuan lain dikonversi',
        () {
      final mine = {'kentang': MyPrice(unitPrice: 20000, updatedAt: now)};
      final q = quotePrice(catalog['kentang']!, mine, prices)!;
      expect(q.isMine, isTrue);
      expect(q.unitPrice, 20000);
      final perBuah = quotePrice(
          catalog['kentang']!, const {}, {'kentang': price(3000, 'buah')})!;
      expect(perBuah.unitPrice, 20000); // 1 kg = 6,67 buah × Rp3.000
      expect(
          quotePrice(catalog['daun_bawang']!, const {},
              {'daun_bawang': price(500, 'batang')}),
          isNull);
    });

    test('item yang sama digabung, kebutuhan dijumlah lalu dibulatkan ulang',
        () {
      final a = lineFor(
          item: catalog['kentang']!,
          needMarket: 0.3,
          price: quotePrice(catalog['kentang']!, const {}, prices));
      final b = lineFor(
          item: catalog['kentang']!,
          needMarket: 0.15,
          price: quotePrice(catalog['kentang']!, const {}, prices));
      expect(a.buyQty + b.buyQty, 0.75);
      final merged = mergeLines([a, b], catalog, const {}, prices);
      expect(merged, hasLength(1));
      expect(merged.single.needQty, closeTo(0.45, 1e-9));
      expect(merged.single.buyQty, 0.5);
      expect(merged.single.subtotal, 9000);
    });

    test('bahan yang muncul dua kali di resep menjadi satu baris', () {
      final r = Recipe(
        id: 'dobel',
        title: 'Dobel',
        portions: 1,
        minutes: 10,
        ingredients: [ing('wortel', 1, 'buah'), ing('wortel', 100, 'gram')],
        steps: const [],
        source: '',
        emb: const [],
      );
      final plan = planRecipe(
          recipe: r, portions: 1, catalog: catalog, stock: const [], now: now);
      final lines = shortageLines(
          recipe: r,
          plan: plan,
          catalog: catalog,
          myPrices: const {},
          prices: prices);
      expect(lines, hasLength(1));
      expect(lines.single.needQty, closeTo(0.2, 1e-9));
      expect(lines.single.subtotal, 3500);
    });

    test('Paling hemat: harga lengkap & termurah dulu', () {
      const free = RecipeCost.free;
      const cheap = RecipeCost(total: 3000, missingPrices: 0, items: 1);
      const unknown = RecipeCost(total: 0, missingPrices: 1, items: 1);
      final list = [unknown, cheap, free]..sort(compareCost);
      expect(list, [free, cheap, unknown]);
    });
  });

  group('pengurangan stok (Masak sekarang)', () {
    test('stok yang paling cepat kedaluwarsa dipakai dulu', () {
      final stock = [
        row(1, 'kentang', 0.5, 'kg', days: 10),
        row(2, 'kentang', 1, 'buah', days: 2, notifId: 22),
        row(3, 'wortel', 3, 'buah'),
        row(4, 'daun_bawang', 4, 'batang'),
        row(5, 'garam', 1, 'bungkus'),
      ];
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: stock,
          now: now);
      expect(plan.canCook, isTrue);
      final byId = {for (final d in plan.deductions) d.pantryId: d};
      expect(byId[2]!.usedUp, isTrue); // 1 buah habis dulu
      expect(byId[2]!.notifId, 22);
      expect(byId[1]!.take, closeTo(0.15, 1e-9)); // sisa 150 g dari 0,5 kg
      expect(byId[1]!.remaining, closeTo(0.35, 1e-9));
      expect(byId[3]!.remaining, 1);
      expect(byId[4]!.remaining, 2);
      // garam di stok "bungkus" tidak bisa dibandingkan dengan "sdt" → tidak dikurangi otomatis
      expect(byId.containsKey(5), isFalse);
      expect(plan.needs.firstWhere((n) => n.catalogId == 'garam').uncomparable,
          isTrue);
    });

    test('porsi mengubah kebutuhan; bahan wajib kurang → tidak bisa masak', () {
      final stock = [
        row(1, 'kentang', 2, 'buah'),
        row(3, 'wortel', 2, 'buah'),
        row(4, 'daun_bawang', 2, 'batang')
      ];
      expect(
          planRecipe(
                  recipe: sayurSop,
                  portions: 3,
                  catalog: catalog,
                  stock: stock,
                  now: now)
              .canCook,
          isTrue);
      final six = planRecipe(
          recipe: sayurSop,
          portions: 6,
          catalog: catalog,
          stock: stock,
          now: now);
      expect(six.canCook, isFalse);
      final k = six.needs.firstWhere((n) => n.catalogId == 'kentang');
      expect(k.need, 4);
      expect(k.shortage, 2);
    });

    test('stok lewat tanggal tidak dihitung', () {
      final stock = [
        row(1, 'kentang', 5, 'buah', days: -1),
        row(3, 'wortel', 2, 'buah'),
        row(4, 'daun_bawang', 2, 'batang')
      ];
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: stock,
          now: now);
      expect(plan.missingRequired.map((n) => n.catalogId), ['kentang']);
      expect(plan.deductions.any((d) => d.pantryId == 1), isFalse);
    });
  });

  group('database (drift, memori)', () {
    late AppDatabase db;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<int> addStock(String id, double qty, String unit, {int? notifId}) =>
        db.addPantryItem(
          PantryItemsCompanion.insert(
            catalogId: Value(id),
            name: catalog[id]!.name,
            qty: qty,
            unit: unit,
            expiryDate: now.add(const Duration(days: 3)),
            notifId: Value(notifId),
          ),
        );

    test(
        'masak: stok berkurang, habis → used + pengingat batal, cook_logs tercatat',
        () async {
      final k = await addStock('kentang', 2, 'buah', notifId: 77);
      final w = await addStock('wortel', 0.5, 'kg');
      await addStock('daun_bawang', 2, 'batang');
      final stock = [
        for (final it in await db.select(db.pantryItems).get()) stockRowOf(it)
      ];
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: stock,
          now: now);
      final cancelled = <int>[];
      await CookingRepository(db).cook(
        recipeId: sayurSop.id,
        plan: plan,
        cancelReminder: (id) async => cancelled.add(id),
        now: now,
      );
      final rows = {
        for (final it in await db.select(db.pantryItems).get()) it.id: it
      };
      expect(rows[k]!.status, 'used');
      expect(rows[w]!.status, 'active');
      expect(rows[w]!.qty, closeTo(0.3, 1e-9));
      expect(cancelled, [77]);
      final logs = await db.select(db.cookLogs).get();
      expect(logs, hasLength(1));
      expect(logs.single.portions, 3);
      expect((jsonDecode(logs.single.usedJson) as List), hasLength(3));
    });

    test('belanja: gabung, harga saya, selesai belanja → masuk Dapur',
        () async {
      final repo = ShoppingRepository(db);
      final plan = planRecipe(
          recipe: sayurSop,
          portions: 3,
          catalog: catalog,
          stock: const [],
          now: now);
      final lines = shortageLines(
          recipe: sayurSop,
          plan: plan,
          catalog: catalog,
          myPrices: const {},
          prices: prices);
      await repo.addLines(lines,
          catalog: catalog, myPrices: const {}, prices: prices);
      await repo.addLines(lines,
          catalog: catalog, myPrices: const {}, prices: prices);
      var items = await db.select(db.shoppingItems).get();
      expect(items, hasLength(3));
      final k = items.firstWhere((i) => i.catalogId == 'kentang');
      expect(k.needQty, closeTo(0.6, 1e-9));
      expect(k.buyQty, 0.75);
      expect(k.subtotal, 13500);

      await repo.setMyPrice('kentang', 16000, now: now);
      items = await db.select(db.shoppingItems).get();
      final k2 = items.firstWhere((i) => i.catalogId == 'kentang');
      expect(k2.subtotal, 12000);
      expect(k2.priceSource, 'saya');

      await repo.setChecked(k2.id, true);
      final n =
          await repo.finish(catalog: catalog, paid: {k2.id: 13500}, now: now);
      expect(n, 1);
      final left = await db.select(db.shoppingItems).get();
      expect(left.map((i) => i.catalogId), isNot(contains('kentang')));
      final pantry = await db.select(db.pantryItems).get();
      expect(pantry, hasLength(1));
      expect(pantry.single.source, 'belanja');
      expect(pantry.single.qty, 0.75);
      expect(pantry.single.unit, 'kg');
      expect(pantry.single.storage, 'kulkas');
      expect(pantry.single.expiryDate,
          DateTime(2027, 1, 6)); // 7 Des + 30 hari kulkas
      final mine = await db.select(db.priceOverrides).get();
      expect(mine.single.unitPrice, 18000); // 13.500 / 0,75 kg
      expect(mine.single.origin, 'struk');
    });
  });
}
