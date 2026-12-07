import 'package:flutter_test/flutter_test.dart';
import 'package:smartpantry/services/ai_client.dart';
import 'package:smartpantry/services/label_mapper.dart';
import 'package:smartpantry/services/object_detector.dart';
import 'package:smartpantry/services/recipe_scorer.dart';
import 'package:smartpantry/services/set_of_mark.dart';

void main() {
  group('LabelMapper', () {
    final mapper = LabelMapper(const [
      CatalogEntry('cabai_rawit', ['Cabai rawit', 'cabe rawit', 'cengek']),
      CatalogEntry('bawang_merah', ['Bawang merah', 'brambang']),
      CatalogEntry('tomat', ['Tomat']),
    ]);

    test('lapis 1: id dari model dipakai langsung', () {
      expect(mapper.map(catalogId: 'tomat', label: 'apa saja').layer, 1);
    });

    test('lapis 2: sinonim persis setelah normalisasi', () {
      final r = mapper.map(label: 'Cabe Rawit segar');
      expect(r.catalogId, 'cabai_rawit');
      expect(r.layer, 2);
    });

    test('lapis 3: salah ketik kecil', () {
      final r = mapper.map(label: 'bawang merrah');
      expect(r.catalogId, 'bawang_merah');
      expect(r.layer, 3);
    });

    test('tidak cocok -> tidak dikenal', () {
      expect(mapper.map(label: 'daun salam').matched, isFalse);
    });

    test('id dari model yang tidak ada di katalog diabaikan', () {
      expect(mapper.map(catalogId: 'durian', label: 'tomat').layer, 2);
    });
  });

  group('AiClient.parseItems (mode tanpa YOLO)', () {
    test('mengambil JSON dari teks + kotak valid', () {
      const raw =
          'Berikut hasilnya:\n```json\n{"items":[{"catalog_id":"tomat","label":"tomat","count":4,'
          '"unit":"buah","confidence":0.92,"box":[140,80,700,420]}]}\n```';
      final items = AiClient.parseItems(raw);
      expect(items.single.catalogId, 'tomat');
      expect(items.single.box, [140, 80, 700, 420]);
    });

    test('kotak tidak masuk akal dibuang, bahan tetap ada', () {
      final items = AiClient.parseItems(
          '{"items":[{"catalog_id":null,"label":"daun salam","box":[500,10,100,20]}]}');
      expect(items.single.label, 'daun salam');
      expect(items.single.box, isNull);
    });

    test('teks tanpa JSON -> AiException', () {
      expect(() => AiClient.parseItems('maaf saya tidak bisa'),
          throwsA(isA<AiException>()));
    });
  });

  group('set-of-mark', () {
    test('label per nomor kotak, nomor di luar jangkauan diabaikan', () {
      const raw =
          '{"marks":[{"id":1,"catalog_id":"tomat","label":"tomat","confidence":0.9},'
          '{"id":2,"catalog_id":"cabai_rawit","label":"cabai rawit"},'
          '{"id":9,"catalog_id":"tahu","label":"tahu"}],'
          '"extra":[{"catalog_id":null,"label":"daun salam","box":[100,760,440,940]}]}';
      final r = parseMarks(raw, boxCount: 3);
      expect(r.marks.keys, [1, 2]);
      expect(r.marks[2]!.catalogId, 'cabai_rawit');
      expect(r.extra.single.label, 'daun salam');
    });

    test('jumlah = banyaknya kotak per bahan', () {
      expect(countByCatalog(['tomat', 'tomat', null, 'telur_ayam', 'tomat']),
          {'tomat': 3, 'telur_ayam': 1});
    });

    test('deteksi skor rendah dibuang dan diurutkan kiri-atas', () {
      final d = prepareDetections(const [
        Detection(
            classIndex: 0, label: 'b', score: 0.9, box: [100, 600, 300, 800]),
        Detection(
            classIndex: 0, label: 'a', score: 0.8, box: [120, 100, 300, 300]),
        Detection(classIndex: 0, label: 'x', score: 0.1, box: [0, 0, 10, 10]),
      ]);
      expect(d.map((e) => e.label), ['a', 'b']);
    });
  });

  group('skor resep & resep serupa', () {
    test('resep yang memakai bahan hampir basi lebih tinggi', () {
      final urgency = {'bayam': 1.0, 'telur_ayam': 0.1, 'tomat': 0.7};
      final a = scoreRecipe(
          const ScoreInput(
              recipeId: 'bayam',
              requiredIds: ['bayam', 'tomat'],
              recipeEmb: []),
          urgency,
          const []);
      final b = scoreRecipe(
          const ScoreInput(
              recipeId: 'telur',
              requiredIds: ['telur_ayam', 'tomat'],
              recipeEmb: []),
          urgency,
          const []);
      expect(a.score, greaterThan(b.score));
      expect(a.coverage, 1);
    });

    test('bahan kurang tercatat', () {
      final s = scoreRecipe(
        const ScoreInput(
            recipeId: 'sop', requiredIds: ['kentang', 'wortel'], recipeEmb: []),
        {'wortel': 0.3},
        const [],
      );
      expect(s.missing, ['kentang']);
      expect(s.coverage, 0.5);
    });

    test('resep serupa = tetangga terdekat, tanpa dirinya sendiri', () {
      final n = similarRecipes(
          'bening_bayam',
          {
            'bening_bayam': [1, 0, 0],
            'bening_kangkung': [0.9, 0.1, 0],
            'ayam_goreng': [0, 0, 1],
            'tanpa_vektor': [],
          },
          k: 2);
      expect(n.map((e) => e.id), ['bening_kangkung', 'ayam_goreng']);
    });

    test('cosine', () {
      expect(cosine([1, 0], [1, 0]), closeTo(1, 1e-9));
      expect(cosine([1, 0], [0, 1]), closeTo(0, 1e-9));
    });
  });
}
