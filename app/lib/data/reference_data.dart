import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/remote_data.dart';

/// Data referensi baca-saja yang dibundel di assets/data/ (dibangun oleh tools/catalog/build_index.py).

List<double> _vec(Object? v) => v == null
    ? const []
    : (v as List).map((e) => (e as num).toDouble()).toList();

class CatalogItem {
  CatalogItem({
    required this.id,
    required this.name,
    required this.synonyms,
    required this.category,
    required this.detectable,
    required this.shelfDaysRoom,
    required this.shelfDaysFridge,
    required this.defaultUnit,
    required this.marketUnit,
    required this.minBuy,
    required this.gramsPerUnit,
    required this.staple,
    required this.emb,
  });

  final String id;
  final String name;
  final List<String> synonyms;
  final String category;
  final bool detectable;
  final int shelfDaysRoom;
  final int shelfDaysFridge;
  final String defaultUnit;
  final String marketUnit;
  final double minBuy;
  final double gramsPerUnit;
  final bool staple;
  final List<double> emb;

  factory CatalogItem.fromJson(Map<String, dynamic> j) => CatalogItem(
        id: j['id'] as String,
        name: j['name'] as String,
        synonyms: (j['synonyms'] as List? ?? const []).cast<String>(),
        category: j['category'] as String? ?? 'lain',
        detectable: j['detectable'] as bool? ?? false,
        shelfDaysRoom: (j['shelfDays']?['ruang'] as num?)?.toInt() ?? 3,
        shelfDaysFridge: (j['shelfDays']?['kulkas'] as num?)?.toInt() ?? 7,
        defaultUnit: j['defaultUnit'] as String? ?? 'buah',
        marketUnit: j['marketUnit'] as String? ?? 'kg',
        minBuy: (j['minBuy'] as num?)?.toDouble() ?? 1,
        gramsPerUnit: (j['gramsPerUnit'] as num?)?.toDouble() ?? 0,
        staple: j['staple'] as bool? ?? false,
        emb: _vec(j['emb']),
      );
}

class RecipeIngredient {
  RecipeIngredient(
      {required this.catalogId,
      required this.qty,
      required this.unit,
      required this.optional});

  final String catalogId;
  final double qty;
  final String unit;
  final bool optional;

  factory RecipeIngredient.fromJson(Map<String, dynamic> j) => RecipeIngredient(
        catalogId: j['catalogId'] as String,
        qty: (j['qty'] as num).toDouble(),
        unit: j['unit'] as String,
        optional: j['optional'] as bool? ?? false,
      );
}

/// Foto masakan jadi (Bagian 6.8): file di assets/recipes/ + kredit wajib.
class RecipeImage {
  RecipeImage(
      {required this.file,
      required this.credit,
      required this.license,
      required this.url});

  final String file;
  final String credit;
  final String license;
  final String url;

  String get assetPath => 'assets/recipes/$file';

  static RecipeImage? fromJson(Object? j) {
    if (j is! Map<String, dynamic> || j['file'] == null) return null;
    return RecipeImage(
      file: j['file'] as String,
      credit: j['credit'] as String? ?? '',
      license: j['license'] as String? ?? '',
      url: j['url'] as String? ?? '',
    );
  }
}

class Recipe {
  Recipe({
    required this.id,
    required this.title,
    required this.portions,
    required this.minutes,
    required this.ingredients,
    required this.steps,
    required this.source,
    required this.emb,
    this.image,
    this.bumbu,
  });

  final RecipeImage? image;

  /// Id bumbu dasar (bumbu.json), mis. 'merah'. Null = tanpa bumbu dasar.
  final String? bumbu;

  final String id;
  final String title;
  final int portions;
  final int minutes;
  final List<RecipeIngredient> ingredients;
  final List<String> steps;
  final String source;
  final List<double> emb;

  factory Recipe.fromJson(Map<String, dynamic> j) => Recipe(
        id: j['id'] as String,
        title: j['title'] as String,
        portions: (j['portions'] as num?)?.toInt() ?? 2,
        minutes: (j['minutes'] as num?)?.toInt() ?? 30,
        ingredients: (j['ingredients'] as List)
            .map((e) => RecipeIngredient.fromJson(e as Map<String, dynamic>))
            .toList(),
        steps: (j['steps'] as List? ?? const []).cast<String>(),
        source: j['source'] as String? ?? '',
        emb: _vec(j['emb']),
        image: RecipeImage.fromJson(j['image']),
        bumbu: j['bumbu'] as String?,
      );
}

/// Bumbu dasar untuk meal prep: dibuat sekali, dipakai banyak masakan.
class Bumbu {
  Bumbu({
    required this.id,
    required this.name,
    required this.color,
    required this.summary,
    required this.paste,
    required this.steps,
    required this.storage,
  });

  final String id;
  final String name;
  final int color; // ARGB
  final String summary;

  /// catalogId bahan yang masuk ke bumbu halus/tumis.
  final Set<String> paste;
  final List<String> steps;
  final String storage;

  factory Bumbu.fromJson(Map<String, dynamic> j) {
    final hex = (j['color'] as String? ?? '#5E6B63').replaceFirst('#', '');
    return Bumbu(
      id: j['id'] as String,
      name: j['name'] as String,
      color: int.parse('FF$hex', radix: 16),
      summary: j['summary'] as String? ?? '',
      paste: (j['paste'] as List).cast<String>().toSet(),
      steps: (j['steps'] as List? ?? const []).cast<String>(),
      storage: j['storage'] as String? ?? '',
    );
  }
}

class PriceEntry {
  PriceEntry(
      {required this.unit,
      required this.price,
      required this.source,
      required this.date});

  final String unit;
  final int price;
  final String source;
  final String date;
}

class ReferenceData {
  ReferenceData(
      {required this.catalog,
      required this.recipes,
      required this.prices,
      required this.priceRegion,
      this.bumbu = const {}});

  final Map<String, CatalogItem> catalog;
  final List<Recipe> recipes;
  final Map<String, PriceEntry> prices;
  final String priceRegion;

  /// Bumbu dasar per id, urutan sesuai bumbu.json.
  final Map<String, Bumbu> bumbu;

  Iterable<CatalogItem> get detectable =>
      catalog.values.where((c) => c.detectable);

  static Future<ReferenceData> load(AssetBundle bundle) async {
    Future<Map<String, dynamic>> read(String name) async =>
        jsonDecode(await bundle.loadString('assets/data/$name'))
            as Map<String, dynamic>;

    final cat = await read('catalog.json');
    final rec = await read('recipes.json');
    final pri = await read('prices.json');
    // bumbu.json opsional (aset lama / bundle uji tanpa file ini).
    Map<String, dynamic>? bum;
    try {
      bum = await read('bumbu.json');
    } catch (_) {
      bum = null;
    }

    final items = (cat['items'] as List)
        .map((e) => CatalogItem.fromJson(e as Map<String, dynamic>));
    final prices = <String, PriceEntry>{};
    (pri['items'] as Map<String, dynamic>).forEach((id, v) {
      final m = v as Map<String, dynamic>;
      prices[id] = PriceEntry(
        unit: m['unit'] as String,
        price: (m['price'] as num).toInt(),
        source: m['source'] as String? ?? '',
        date: m['date'] as String? ?? '',
      );
    });

    return ReferenceData(
      catalog: {for (final c in items) c.id: c},
      recipes: (rec['items'] as List)
          .map((e) => Recipe.fromJson(e as Map<String, dynamic>))
          .toList(),
      prices: prices,
      priceRegion: pri['region'] as String? ?? 'DKI Jakarta',
      bumbu: {
        for (final e in (bum?['items'] as List? ?? const []))
          (e as Map<String, dynamic>)['id'] as String: Bumbu.fromJson(e),
      },
    );
  }
}

// Versi unduhan (Atur > Perbarui harga) dipakai bila lebih baru dari aset bawaan.
final referenceDataProvider = FutureProvider<ReferenceData>(
  (ref) async =>
      ReferenceData.load(await ref.watch(referenceBundleProvider.future)),
);
