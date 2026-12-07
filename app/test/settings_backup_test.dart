import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartpantry/data/db/database.dart';
import 'package:smartpantry/data/reference_data.dart';
import 'package:smartpantry/features/backup/backup_service.dart';
import 'package:smartpantry/services/ai_client.dart';
import 'package:smartpantry/services/key_store.dart';
import 'package:smartpantry/services/remote_data.dart';
import 'package:smartpantry/services/settings_store.dart';

/// Adapter dio palsu: tidak ada jaringan sungguhan di test.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions o) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(ResponseBody Function(RequestOptions o) handler) =>
    Dio()..httpClientAdapter = _FakeAdapter(handler);

ResponseBody _text(String body, int status) =>
    ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });

class _MapBundle extends AssetBundle {
  _MapBundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final s = files[key];
    if (s == null) throw StateError('Aset tidak ada: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(s)));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final s = files[key];
    if (s == null) throw StateError('Aset tidak ada: $key');
    return s;
  }
}

String _prices(String built, {int tomat = 12000}) => jsonEncode({
      'region': 'DKI Jakarta',
      'built': built,
      'items': {
        'tomat': {
          'unit': 'kg',
          'price': tomat,
          'source': 'Info Pangan Jakarta',
          'date': built
        },
      },
    });

String _models(String updated, {String primary = 'model/a:free'}) =>
    jsonEncode({
      'updated': updated,
      'providers': {
        'openRouter': {
          'visionPrimary': primary,
          'visionFallback': ['model/b:free', 'model/c:free'],
          'dailyLimit': 50
        },
        'gemini': {'visionPrimary': 'gemini-x', 'visionFallback': <String>[]},
      },
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('validasi bentuk JSON unduhan', () {
    test('prices.json valid (termasuk daftar kosong)', () {
      expect(validatePricesJson(jsonDecode(_prices('2026-12-01'))), isNull);
      expect(
          validatePricesJson({
            'built': '2026-11-18',
            'region': 'DKI Jakarta',
            'items': <String, dynamic>{}
          }),
          isNull);
    });

    test('prices.json rusak ditolak', () {
      expect(validatePricesJson([1, 2]), isNotNull);
      expect(validatePricesJson({'items': <String, dynamic>{}}),
          isNotNull); // tanpa tanggal
      expect(validatePricesJson({'built': '2026-12-01'}),
          isNotNull); // tanpa items
      expect(
        validatePricesJson({
          'built': '2026-12-01',
          'items': {
            'tomat': {'unit': 'kg', 'price': 'murah'},
          },
        }),
        isNotNull,
      );
      expect(
        validatePricesJson({
          'built': '2026-12-01',
          'items': {
            'tomat': {'price': 1000},
          },
        }),
        isNotNull,
      );
    });

    test('models.json valid & rusak', () {
      expect(validateModelsJson(jsonDecode(_models('2026-12-01'))), isNull);
      expect(
          validateModelsJson(
              jsonDecode(File('assets/data/models.json').readAsStringSync())),
          isNull,
          reason: 'aset bawaan harus lolos validasi');
      expect(
          validatePricesJson(
              jsonDecode(File('assets/data/prices.json').readAsStringSync())),
          isNull,
          reason: 'aset bawaan harus lolos validasi');
      expect(
          validateModelsJson({'updated': '', 'providers': <String, dynamic>{}}),
          isNotNull);
      expect(
        validateModelsJson({
          'updated': '',
          'providers': {
            'openRouter': {'visionPrimary': 3},
          },
        }),
        isNotNull,
      );
      expect(
        validateModelsJson({
          'updated': '',
          'providers': {
            'gemini': {'visionFallback': 'bukan-list'},
          },
        }),
        isNotNull,
      );
    });
  });

  group('pemilihan sumber referensi (unduhan vs aset)', () {
    const f = RemoteFile.prices;

    test('tanpa unduhan -> aset', () {
      final s = chooseSource(f, bundled: _prices('2026-11-18'));
      expect(s.downloaded, isFalse);
      expect(s.date, DateTime(2026, 11, 18));
    });

    test('unduhan lebih baru -> unduhan', () {
      final s = chooseSource(f,
          bundled: _prices('2026-11-18'),
          downloaded: _prices('2026-12-01', tomat: 15000));
      expect(s.downloaded, isTrue);
      expect(s.date, DateTime(2026, 12, 1));
    });

    test('unduhan lebih lama dari aset (aplikasi baru diperbarui) -> aset', () {
      final s = chooseSource(f,
          bundled: _prices('2026-12-05'), downloaded: _prices('2026-12-01'));
      expect(s.downloaded, isFalse);
    });

    test('unduhan rusak / tidak valid -> aset', () {
      expect(
          chooseSource(f, bundled: _prices('2026-11-18'), downloaded: '{rusak')
              .downloaded,
          isFalse);
      expect(
          chooseSource(f,
                  bundled: _prices('2026-11-18'),
                  downloaded: '{"built":"2027-01-01"}')
              .downloaded,
          isFalse);
    });

    test('aset prices.json belum berisi harga ("built": "") -> unduhan dipakai',
        () {
      final s = chooseSource(f,
          bundled: _prices(''), downloaded: _prices('2026-12-01'));
      expect(s.downloaded, isTrue);
      // Unduhan yang juga kosong tetap valid, dan tidak kalah dari aset kosong.
      expect(
          chooseSource(f, bundled: _prices(''), downloaded: _prices(''))
              .downloaded,
          isTrue);
    });

    test('aset tanpa tanggal (models.json kosong) -> unduhan dipakai', () {
      final s = chooseSource(RemoteFile.models,
          bundled: _models(''),
          downloaded: _models('2026-12-01', primary: 'baru'));
      expect(s.downloaded, isTrue);
      expect(
          ModelCatalog.fromSource(s).of(AiProvider.openRouter).primary, 'baru');
    });

    test('ReferenceData.load memakai harga unduhan lewat OverlayAssetBundle',
        () async {
      final base = _MapBundle({
        'assets/data/catalog.json': '{"items":[]}',
        'assets/data/recipes.json': '{"items":[]}',
        'assets/data/prices.json': _prices('2026-11-18'),
      });
      final src = chooseSource(f,
          bundled: _prices('2026-11-18'),
          downloaded: _prices('2026-12-01', tomat: 15000));
      final data = await ReferenceData.load(
          OverlayAssetBundle(base, {f.assetKey: src.rawJson}));
      expect(data.prices['tomat']!.price, 15000);
      final asli = await ReferenceData.load(base);
      expect(asli.prices['tomat']!.price, 12000);
    });
  });

  group('RemoteDataService', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sp_remote_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('unduhan valid disimpan; unduhan tidak valid tidak menimpa', () async {
      var body = _prices('2026-12-01');
      var status = 200;
      final service = RemoteDataService(
          dio: _dio((o) => _text(body, status)), baseDir: () async => dir);

      expect(await service.readDownloaded(RemoteFile.prices), isNull);
      expect(await service.update(RemoteFile.prices), DateTime(2026, 12, 1));
      expect(await service.readDownloaded(RemoteFile.prices),
          _prices('2026-12-01'));

      body = '{"built": 5}';
      await expectLater(service.update(RemoteFile.prices),
          throwsA(isA<RemoteDataException>()));
      body = '<html>404</html>';
      status = 404;
      await expectLater(service.update(RemoteFile.prices),
          throwsA(isA<RemoteDataException>()));
      expect(await service.readDownloaded(RemoteFile.prices),
          _prices('2026-12-01'));
    });

    test('mengunduh dari raw.githubusercontent.com cabang v1-stable', () async {
      final adapter = _FakeAdapter((o) => _text(_models('2026-12-01'), 200));
      final service = RemoteDataService(
          dio: Dio()..httpClientAdapter = adapter, baseDir: () async => dir);
      await service.update(RemoteFile.models);
      expect(
        adapter.requests.single.uri.toString(),
        'https://raw.githubusercontent.com/FighterloO/smart-pantry-pptik-project/v1-stable/data/models.json',
      );
    });
  });

  group('validasi key', () {
    const key = 'sk-or-v1-rahasia-sekali-1234';

    test('OpenRouter GET /key dengan Bearer, 200 -> valid', () async {
      final adapter = _FakeAdapter((o) => _text('{"data":{}}', 200));
      final v = KeyValidator(dio: Dio()..httpClientAdapter = adapter);
      expect(await v.check(AiProvider.openRouter, key), KeyCheck.valid);
      final req = adapter.requests.single;
      expect(req.uri.toString(), 'https://openrouter.ai/api/v1/key');
      expect(req.headers['Authorization'], 'Bearer $key');
    });

    test('Gemini GET /models', () async {
      final adapter = _FakeAdapter((o) => _text('{"data":[]}', 200));
      final v = KeyValidator(dio: Dio()..httpClientAdapter = adapter);
      expect(await v.check(AiProvider.gemini, 'AIza-xyz'), KeyCheck.valid);
      expect(adapter.requests.single.uri.toString(),
          'https://generativelanguage.googleapis.com/v1beta/openai/models');
    });

    test('401/403/400 -> invalid, tidak boleh disimpan', () async {
      for (final code in [400, 401, 403]) {
        final v =
            KeyValidator(dio: _dio((o) => _text('{"error":"bad"}', code)));
        final r = await v.check(AiProvider.openRouter, key);
        expect(r, KeyCheck.invalid, reason: 'kode $code');
        expect(r.canSave, isFalse);
        expect(
            r.message(AiProvider.openRouter), startsWith('Kunci tidak valid'));
      }
    });

    test('offline -> disimpan dengan status belum diverifikasi', () async {
      final v = KeyValidator(
        dio: _dio((o) => throw DioException(
            requestOptions: o, type: DioExceptionType.connectionError)),
      );
      final r = await v.check(AiProvider.openRouter, key);
      expect(r, KeyCheck.offline);
      expect(r.canSave, isTrue);
      expect(r.status, KeyStatus.unverified);
    });

    test('kode lain (5xx/429) -> unknown, pesan tidak memuat key', () async {
      final v = KeyValidator(dio: _dio((o) => _text('oops', 503)));
      final r = await v.check(AiProvider.openRouter, key);
      expect(r, KeyCheck.unknown);
      for (final c in KeyCheck.values) {
        expect(c.message(AiProvider.openRouter), isNot(contains(key)));
      }
    });

    test('mask tidak membocorkan key', () {
      expect(KeyStore.mask(key), 'sk-or-v1••••1234');
      expect(KeyStore.mask('pendek'), '••••');
    });
  });

  group('pengaturan', () {
    test('simpan & baca ulang (shared_preferences)', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SettingsStore.open();
      expect(store.read().reminderHour, 7);
      expect(store.read().provider, AiProvider.openRouter);

      final s = const AppSettings()
          .copyWith(
              provider: AiProvider.gemini,
              reminderHour: 19,
              hiddenIngredients: {'udang', 'kacang_tanah'})
          .withModel(AiProvider.gemini,
              primary: true, modelId: ' gemini-kustom ')
          .withModel(AiProvider.openRouter,
              primary: false, modelId: 'x/y:free');
      await store.write(s);
      final back = (await SettingsStore.open()).read();
      expect(back.toJson(), s.toJson());
      expect(back.primaryModel[AiProvider.gemini], 'gemini-kustom');
      expect(back.reminderLabel, '19.00');

      await store
          .write(back.withModel(AiProvider.gemini, primary: true, modelId: ''));
      expect(store.read().primaryModel.containsKey(AiProvider.gemini), isFalse);
    });

    test('fromJson toleran terhadap nilai rusak', () {
      final s = AppSettings.fromJson(
          {'provider': 'claude', 'reminderHour': 99, 'hiddenIngredients': 'x'});
      expect(s.provider, AiProvider.openRouter);
      expect(s.reminderHour, 7);
      expect(s.hiddenIngredients, isEmpty);
    });

    test(
        'resolveModels: pilihan pengguna menang, kalau tidak bawaan models.json',
        () {
      final catalog = ModelCatalog.fromSource(
          chooseSource(RemoteFile.models, bundled: _models('2026-12-01')));
      var r = resolveModels(const AppSettings(), catalog);
      expect(r.primary, 'model/a:free');
      expect(r.fallback, ['model/b:free', 'model/c:free']);

      final s = const AppSettings().withModel(AiProvider.openRouter,
          primary: true, modelId: 'model/b:free');
      r = resolveModels(s, catalog);
      expect(r.primary, 'model/b:free');
      expect(r.fallback, ['model/c:free']);

      r = resolveModels(
          s.withModel(AiProvider.openRouter, primary: false, modelId: 'kustom'),
          catalog);
      expect(r.fallback, ['kustom']);
    });
  });

  group('cadangan & pulihkan', () {
    late AppDatabase source;
    late AppDatabase target;

    setUp(() {
      source = AppDatabase(NativeDatabase.memory());
      target = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await source.close();
      await target.close();
    });

    Future<void> seed(AppDatabase db) async {
      await db.into(db.pantryItems).insert(PantryItemsCompanion.insert(
            name: 'Tomat',
            qty: 4,
            unit: 'buah',
            expiryDate: DateTime(2026, 12, 10),
            catalogId: const Value('tomat'),
            storage: const Value('kulkas'),
            notifId: const Value(1),
          ));
      await db.into(db.pantryItems).insert(PantryItemsCompanion.insert(
            name: 'Bawang "merah" ✓',
            qty: 0.25,
            unit: 'kg',
            expiryDate: DateTime(2026, 12, 20),
            status: const Value('used'),
          ));
      await db.into(db.shoppingItems).insert(ShoppingItemsCompanion.insert(
            catalogId: 'kentang',
            name: 'Kentang',
            needQty: 300,
            buyQty: 0.5,
            marketUnit: 'kg',
            unitPrice: const Value(18000),
            subtotal: const Value(9000),
            checked: const Value(true),
          ));
      await db.into(db.cookLogs).insert(CookLogsCompanion.insert(
          recipeId: 'sayur_sop', usedJson: '{"kentang":300}'));
      await db.into(db.priceOverrides).insert(PriceOverridesCompanion.insert(
          catalogId: 'kentang', unitPrice: 17000));
    }

    test('ekspor -> impor bolak-balik sama persis', () async {
      await seed(source);
      // Data lama di HP tujuan harus tertimpa.
      await target.into(target.pantryItems).insert(PantryItemsCompanion.insert(
            name: 'Data lama',
            qty: 1,
            unit: 'buah',
            expiryDate: DateTime(2026, 1, 1),
          ));

      final settings = const AppSettings()
          .copyWith(reminderHour: 6, hiddenIngredients: {'udang'});
      final raw = await BackupService(source).exportString(
          settings: settings.toJson(), now: DateTime(2026, 12, 7));
      final json = jsonDecode(raw) as Map<String, dynamic>;
      expect(json['app'], 'smartpantry');
      expect(json['schemaVersion'], source.schemaVersion);
      expect(json['exportedAt'], startsWith('2026-12-07'));
      expect(json.keys.toSet(), {
        'app',
        'format',
        'schemaVersion',
        'exportedAt',
        'settings',
        'tables'
      });
      expect(raw.toLowerCase(), isNot(contains('api_key')));

      final service = BackupService(target);
      final contents = service.parse(raw);
      expect(contents.count('pantry_items'), 2);
      await service.restore(contents);

      expect(await target.select(target.pantryItems).get(),
          await source.select(source.pantryItems).get());
      expect(await target.select(target.shoppingItems).get(),
          await source.select(source.shoppingItems).get());
      expect(await target.select(target.cookLogs).get(),
          await source.select(source.cookLogs).get());
      expect(await target.select(target.priceOverrides).get(),
          await source.select(source.priceOverrides).get());
      expect(
          AppSettings.fromJson(contents.settings!).toJson(), settings.toJson());

      // Autoincrement tetap jalan setelah pulihkan.
      final id = await target.addPantryItem(PantryItemsCompanion.insert(
        name: 'Baru',
        qty: 1,
        unit: 'buah',
        expiryDate: DateTime(2026, 12, 30),
      ));
      expect(id, greaterThan(2));
    });

    test('file bukan cadangan / versi lebih baru ditolak tanpa mengubah data',
        () async {
      await seed(target);
      final service = BackupService(target);
      expect(
          () => service.parse('bukan json'), throwsA(isA<BackupException>()));
      expect(() => service.parse('{"app":"lain"}'),
          throwsA(isA<BackupException>()));
      expect(
        () => service.parse(jsonEncode({
          'app': 'smartpantry',
          'format': 1,
          'schemaVersion': target.schemaVersion + 1,
          'tables': <String, dynamic>{},
        })),
        throwsA(isA<BackupException>()),
      );
      expect(
        () => service.parse(jsonEncode({
          'app': 'smartpantry',
          'format': 1,
          'schemaVersion': 1,
          'tables': {'pantry_items': 'rusak'},
        })),
        throwsA(isA<BackupException>()),
      );
      expect((await target.select(target.pantryItems).get()).length, 2);
    });

    test('pulihkan gagal di tengah -> transaksi dibatalkan, data lama utuh',
        () async {
      await seed(target);
      final service = BackupService(target);
      final contents = service.parse(jsonEncode({
        'app': 'smartpantry',
        'format': 1,
        'schemaVersion': 1,
        'tables': {
          'pantry_items': [
            {
              'id': 1,
              'name': null,
              'qty': 1.0,
              'unit': 'buah',
              'expiry_date': 0
            }, // name NOT NULL
          ],
        },
      }));
      await expectLater(service.restore(contents), throwsA(anything));
      expect((await target.select(target.pantryItems).get()).length, 2);
    });

    test('jadwalkan ulang pengingat untuk bahan aktif', () async {
      await seed(target);
      final scheduled = <int, int>{};
      final cancelled = <int>[];
      final n = await rescheduleReminders(
        target,
        hour: 6,
        cancelFirst: [99],
        cancel: (id) async => cancelled.add(id),
        schedule: (
            {required int id,
            required String itemName,
            required DateTime expiry,
            int hour = 7}) async {
          scheduled[id] = hour;
          return true;
        },
      );
      expect(n, 1); // bahan "used" tidak dijadwalkan
      expect(scheduled, {1: 6});
      expect(cancelled, [99, 1]);
      final items = await target.select(target.pantryItems).get();
      expect(items.firstWhere((e) => e.status == 'active').notifId, 1);
    });
  });
}
