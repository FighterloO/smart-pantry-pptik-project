import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import 'ingredient_art.dart';

/// Tampilan bahan & resep: simbol makanan (emoji) + warna kategori.
/// Hanya emoji Unicode ≤ 13 agar tampil di Android 8+; bahan tanpa emoji (tahu, tempe,
/// rempah, bumbu botol) memakai gambar vektor [IngredientArt], lalu ikon kategori.
class FoodLook {
  const FoodLook({this.emoji, required this.icon, required this.color});

  final String? emoji;
  final IconData icon;
  final Color color;
}

const _emoji = <String, String>{
  'tomat': '🍅',
  'cabai_merah': '🌶️',
  'cabai_rawit': '🌶️',
  'cabai_hijau': '🫑',
  'bawang_merah': '🧅',
  'bawang_bombay': '🧅',
  'bawang_putih': '🧄',
  'kentang': '🥔',
  'wortel': '🥕',
  'kubis': '🥬',
  'sawi_hijau': '🥬',
  'sawi_putih': '🥬',
  'pakcoy': '🥬',
  'kangkung': '🥬',
  'bayam': '🥬',
  'terong': '🍆',
  'mentimun': '🥒',
  'jagung': '🌽',
  'tauge': '🌱',
  'brokoli': '🥦',
  'jamur_tiram': '🍄',
  'telur_ayam': '🥚',
  'daging_ayam': '🍗',
  'daging_sapi': '🥩',
  'ikan_kembung': '🐟',
  'ikan_lele': '🐟',
  'ikan_bandeng': '🐟',
  'ikan_teri': '🐟',
  'udang': '🦐',
  'jeruk_nipis': '🍋',
  'kelapa': '🥥',
  'santan': '🥥',
  'beras': '🍚',
  'mi_telur': '🍜',
  'mi_instan': '🍜',
  'bihun': '🍜',
  'kacang_tanah': '🥜',
  'garam': '🧂',
};

Color categoryColor(String category) => switch (category) {
      'sayur' => const Color(0xFF2E8B57),
      'protein' => const Color(0xFFD9643A),
      'karbohidrat' => const Color(0xFF9C6B3A),
      'bumbu' => const Color(0xFFC98A0E),
      _ => const Color(0xFF5E6B63),
    };

IconData categoryIcon(String category) => switch (category) {
      'sayur' => Icons.eco,
      'protein' => Icons.egg,
      'karbohidrat' => Icons.rice_bowl,
      'bumbu' => Icons.spa,
      _ => Icons.kitchen,
    };

FoodLook lookFor({String? catalogId, String? category}) {
  final cat = category ?? 'lain';
  return FoodLook(
    emoji: catalogId == null ? null : _emoji[catalogId],
    icon: categoryIcon(cat),
    color: categoryColor(cat),
  );
}

/// Ikon bulat-persegi untuk satu bahan (daftar Dapur, belanja, konfirmasi scan).
class IngredientAvatar extends StatelessWidget {
  const IngredientAvatar({
    super.key,
    required this.catalogId,
    required this.category,
    this.size = 44,
  });

  final String? catalogId;
  final String? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = lookFor(catalogId: catalogId, category: category);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: look.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: look.emoji != null
          ? Text(look.emoji!,
              style: TextStyle(fontSize: size * 0.52, height: 1.1))
          : hasIngredientArt(catalogId)
              ? IngredientArt(catalogId!, size: size * 0.7)
              : Icon(look.icon, size: size * 0.52, color: look.color),
    );
  }
}

/// Jenis resep untuk warna kartunya.
enum RecipeKind {
  sayur('Sayur', [Color(0xFF3FA56B), Color(0xFF1E6B47)]),
  tahuTempe('Tahu & tempe', [Color(0xFFE3B04B), Color(0xFFB57F0A)]),
  telur('Telur', [Color(0xFFF2C14E), Color(0xFFD98E1F)]),
  ayam('Ayam & daging', [Color(0xFFEF8A52), Color(0xFFC2532A)]),
  ikan('Ikan & udang', [Color(0xFF4FA3C7), Color(0xFF1F6E8C)]);

  const RecipeKind(this.label, this.gradient);

  final String label;
  final List<Color> gradient;
}

RecipeKind kindOf(Recipe r) {
  final ids = r.ingredients.map((i) => i.catalogId).toSet();
  if (ids.any((i) => i.startsWith('ikan_') || i == 'udang')) {
    return RecipeKind.ikan;
  }
  if (ids.contains('daging_ayam') || ids.contains('daging_sapi')) {
    return RecipeKind.ayam;
  }
  if (ids.contains('tahu') || ids.contains('tempe')) {
    return RecipeKind.tahuTempe;
  }
  if (ids.contains('telur_ayam')) return RecipeKind.telur;
  return RecipeKind.sayur;
}

/// Emoji bahan utama resep (bukan bumbu dasar), maksimal [max], tanpa duplikat.
List<String> recipeEmojis(Recipe r, Map<String, CatalogItem> catalog,
    {int max = 3}) {
  final out = <String>[];
  for (final ing in r.ingredients) {
    if (catalog[ing.catalogId]?.staple ?? false) continue;
    final e = _emoji[ing.catalogId];
    if (e != null && !out.contains(e)) out.add(e);
    if (out.length == max) break;
  }
  return out;
}

/// Gambar kartu resep: gradasi sesuai jenis + bahan utama. Dipakai di daftar (kecil)
/// dan sebagai header detail (lebar); Hero membuatnya "terbang" di antara keduanya.
class RecipeArt extends StatelessWidget {
  const RecipeArt({
    super.key,
    required this.recipe,
    required this.catalog,
    this.width = 72,
    this.height = 72,
    this.radius = 18,
  });

  final Recipe recipe;
  final Map<String, CatalogItem> catalog;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = recipe.image;
    if (image != null) {
      // Foto masakan: didekode seukuran tampilan (bukan 480 px penuh) supaya ringan
      // di daftar; RepaintBoundary agar tidak ikut digambar ulang saat menggulir.
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return Hero(
        tag: 'recipe-art-${recipe.id}',
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Image.asset(
              image.assetPath,
              width: width,
              height: height,
              fit: BoxFit.cover,
              cacheWidth: (width * dpr).round(),
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _gradientArt(),
            ),
          ),
        ),
      );
    }
    return Hero(tag: 'recipe-art-${recipe.id}', child: _gradientArt());
  }

  Widget _gradientArt() {
    final kind = kindOf(recipe);
    final big = height > 120;
    final emojis = recipeEmojis(recipe, catalog, max: big ? 3 : 2);
    final shown = emojis.isEmpty ? const ['🍲'] : emojis;
    final base = big ? height * 0.36 : height * 0.42;

    return RepaintBoundary(
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: kind.gradient,
          ),
        ),
        child: Stack(
          children: [
            // lingkaran dekoratif
            Positioned(
              right: -height * 0.25,
              top: -height * 0.25,
              child: _Blob(size: height * 0.8),
            ),
            Positioned(
              left: -height * 0.2,
              bottom: -height * 0.3,
              child: _Blob(size: height * 0.6),
            ),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < shown.length; i++)
                    Transform.translate(
                      offset: Offset(0, i.isOdd ? base * 0.12 : -base * 0.06),
                      child: Transform.rotate(
                        angle: (i - (shown.length - 1) / 2) * 0.18,
                        child: Text(
                          shown[i],
                          style: TextStyle(
                            fontSize: i == 0 ? base : base * 0.82,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.13),
        ),
      );
}
