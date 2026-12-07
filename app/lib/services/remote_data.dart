import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'ai_client.dart';
import 'settings_store.dart';

/// Data referensi yang bisa diperbarui tanpa memperbarui aplikasi (UC12, K7).
/// Sumbernya file JSON statis di repo GitHub (folder `data/`), bukan server tim.
enum RemoteFile {
  prices('prices.json', 'built'),
  models('models.json', 'updated');

  const RemoteFile(this.fileName, this.dateField);

  final String fileName;

  /// Field tanggal di JSON yang menandai versi data.
  final String dateField;

  String get assetKey => 'assets/data/$fileName';
  String get url => '${RemoteDataService.baseUrl}$fileName';

  /// Validasi bentuk JSON. Mengembalikan pesan galat, atau null bila valid.
  String? validate(Object? json) => switch (this) {
        RemoteFile.prices => validatePricesJson(json),
        RemoteFile.models => validateModelsJson(json),
      };
}

/// `prices.json`: `{"region": str?, "built": str, "items": {id: {"unit": str, "price": num, ...}}}`.
String? validatePricesJson(Object? json) {
  if (json is! Map<String, dynamic>) return 'Bukan objek JSON.';
  if (json['built'] is! String) return 'Tanggal data ("built") tidak ada.';
  if (json['region'] != null && json['region'] is! String) {
    return 'Wilayah ("region") tidak valid.';
  }
  final items = json['items'];
  if (items is! Map<String, dynamic>) {
    return 'Daftar harga ("items") tidak ada.';
  }
  for (final e in items.entries) {
    final v = e.value;
    if (v is! Map<String, dynamic>) return 'Harga "${e.key}" tidak valid.';
    if (v['unit'] is! String || (v['unit'] as String).isEmpty) {
      return 'Satuan harga "${e.key}" tidak ada.';
    }
    final price = v['price'];
    if (price is! num || price < 0) return 'Harga "${e.key}" bukan angka.';
    if (v['source'] != null && v['source'] is! String) {
      return 'Sumber harga "${e.key}" tidak valid.';
    }
    if (v['date'] != null && v['date'] is! String) {
      return 'Tanggal harga "${e.key}" tidak valid.';
    }
  }
  return null;
}

/// `models.json`: `{"updated": str, "providers": {"openRouter"|"gemini": {"visionPrimary": str,
/// "visionFallback": [str], "embedModel": str?, "dailyLimit": int?}}}`.
String? validateModelsJson(Object? json) {
  if (json is! Map<String, dynamic>) return 'Bukan objek JSON.';
  if (json['updated'] is! String) return 'Tanggal data ("updated") tidak ada.';
  final providers = json['providers'];
  if (providers is! Map<String, dynamic>) {
    return 'Daftar penyedia ("providers") tidak ada.';
  }
  if (!AiProvider.values.any((p) => providers.containsKey(p.name))) {
    return 'Tidak ada penyedia yang dikenal.';
  }
  for (final p in AiProvider.values) {
    final v = providers[p.name];
    if (v == null) continue;
    if (v is! Map<String, dynamic>) return 'Data model ${p.label} tidak valid.';
    if (v['visionPrimary'] != null && v['visionPrimary'] is! String) {
      return 'Model utama ${p.label} tidak valid.';
    }
    final fb = v['visionFallback'];
    if (fb != null && (fb is! List || fb.any((e) => e is! String))) {
      return 'Model cadangan ${p.label} tidak valid.';
    }
    if (v['embedModel'] != null && v['embedModel'] is! String) {
      return 'Model embedding ${p.label} tidak valid.';
    }
    if (v['dailyLimit'] != null && v['dailyLimit'] is! num) {
      return 'Batas harian ${p.label} tidak valid.';
    }
  }
  return null;
}

/// Tanggal versi data, atau null bila kosong/tidak terbaca.
DateTime? dataDate(RemoteFile f, Map<String, dynamic> json) =>
    DateTime.tryParse('${json[f.dateField] ?? ''}');

/// Satu file referensi yang terpilih untuk dipakai.
class ReferenceSource {
  const ReferenceSource(
      {required this.file,
      required this.json,
      required this.downloaded,
      required this.date});

  final RemoteFile file;
  final Map<String, dynamic> json;

  /// true = versi unduhan, false = aset bawaan aplikasi.
  final bool downloaded;
  final DateTime? date;

  String get rawJson => jsonEncode(json);
}

/// Pilih antara aset bawaan dan versi unduhan.
/// Versi unduhan dipakai bila ada, bentuknya valid, dan tanggalnya tidak lebih lama dari aset.
/// (Aplikasi versi baru dengan aset yang lebih baru tetap menang atas unduhan lama.)
ReferenceSource chooseSource(RemoteFile f,
    {required String bundled, String? downloaded}) {
  final asset = jsonDecode(bundled) as Map<String, dynamic>;
  final assetDate = dataDate(f, asset);
  final assetSource =
      ReferenceSource(file: f, json: asset, downloaded: false, date: assetDate);
  if (downloaded == null) return assetSource;

  Object? dl;
  try {
    dl = jsonDecode(downloaded);
  } on FormatException {
    return assetSource;
  }
  if (f.validate(dl) != null) return assetSource;
  final dlJson = dl as Map<String, dynamic>;
  final dlDate = dataDate(f, dlJson);
  if (assetDate != null && (dlDate == null || dlDate.isBefore(assetDate))) {
    return assetSource;
  }
  return ReferenceSource(file: f, json: dlJson, downloaded: true, date: dlDate);
}

class RemoteDataException implements Exception {
  RemoteDataException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Mengunduh `prices.json` / `models.json` dari repo dan menyimpannya di folder dokumen aplikasi.
class RemoteDataService {
  RemoteDataService({Dio? dio, Future<Directory> Function()? baseDir})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 20),
            )),
        _baseDir = baseDir ?? getApplicationDocumentsDirectory;

  static const baseUrl =
      'https://raw.githubusercontent.com/FighterloO/smart-pantry-pptik-project/v1-stable/data/';

  final Dio _dio;
  final Future<Directory> Function() _baseDir;

  Future<File> _file(RemoteFile f) async =>
      File(p.join((await _baseDir()).path, 'reference', f.fileName));

  /// Isi versi unduhan, atau null bila belum pernah diunduh.
  Future<String?> readDownloaded(RemoteFile f) async {
    try {
      final file = await _file(f);
      return await file.exists() ? await file.readAsString() : null;
    } on FileSystemException {
      return null;
    }
  }

  /// Hapus versi unduhan (kembali ke aset bawaan).
  Future<void> clearDownloaded(RemoteFile f) async {
    final file = await _file(f);
    if (await file.exists()) await file.delete();
  }

  /// Unduh, validasi, lalu simpan. File lama tidak disentuh bila unduhan gagal/tidak valid.
  /// Mengembalikan tanggal data yang baru diunduh.
  Future<DateTime?> update(RemoteFile f) async {
    final String body;
    try {
      final res = await _dio.get<String>(
        f.url,
        options: Options(
            responseType: ResponseType.plain, validateStatus: (_) => true),
      );
      if (res.statusCode != 200 || res.data == null) {
        throw RemoteDataException(
            'Gagal mengunduh ${f.fileName} (kode ${res.statusCode ?? '-'}).');
      }
      body = res.data!;
    } on DioException {
      throw RemoteDataException(
          'Tidak ada koneksi internet. Data lama tetap dipakai.');
    }

    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      throw RemoteDataException(
          'File ${f.fileName} rusak. Data lama tetap dipakai.');
    }
    final error = f.validate(json);
    if (error != null) {
      throw RemoteDataException('File ${f.fileName} tidak valid: $error');
    }

    final file = await _file(f);
    await file.parent.create(recursive: true);
    // Tulis ke file sementara lalu ganti nama, agar file tidak pernah setengah jadi.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(file.path);
    return dataDate(f, json as Map<String, dynamic>);
  }
}

/// AssetBundle yang mengganti beberapa aset dengan isi lain (versi unduhan).
/// Dipakai oleh `referenceDataProvider`, sehingga `ReferenceData.load` tidak perlu tahu asal datanya.
class OverlayAssetBundle extends AssetBundle {
  OverlayAssetBundle(this._base, this._overrides);

  final AssetBundle _base;
  final Map<String, String> _overrides;

  @override
  Future<ByteData> load(String key) async {
    final o = _overrides[key];
    if (o == null) return _base.load(key);
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(o)));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      _overrides[key] ?? await _base.loadString(key, cache: cache);

  @override
  void evict(String key) => _base.evict(key);

  @override
  void clear() => _base.clear();
}

// ---- Model AI (K7) ----

/// Daftar model bawaan satu penyedia dari models.json.
class ProviderModels {
  const ProviderModels(
      {this.primary,
      this.fallback = const [],
      this.embedModel,
      this.dailyLimit});

  final String? primary;
  final List<String> fallback;
  final String? embedModel;
  final int? dailyLimit;

  /// Semua model vision yang disarankan, utama dulu, tanpa duplikat.
  List<String> get options =>
      {if (primary != null) primary!, ...fallback}.toList();

  factory ProviderModels.fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return const ProviderModels();
    String? s(Object? v) =>
        v is String && v.trim().isNotEmpty ? v.trim() : null;
    final fb = j['visionFallback'];
    return ProviderModels(
      primary: s(j['visionPrimary']),
      fallback: fb is List ? fb.map(s).whereType<String>().toList() : const [],
      embedModel: s(j['embedModel']),
      dailyLimit: (j['dailyLimit'] as num?)?.toInt(),
    );
  }
}

class ModelCatalog {
  const ModelCatalog(
      {required this.providers,
      required this.updated,
      required this.downloaded});

  final Map<AiProvider, ProviderModels> providers;
  final DateTime? updated;
  final bool downloaded;

  ProviderModels of(AiProvider p) => providers[p] ?? const ProviderModels();

  factory ModelCatalog.fromSource(ReferenceSource src) {
    final raw = src.json['providers'];
    return ModelCatalog(
      providers: {
        for (final p in AiProvider.values)
          p: ProviderModels.fromJson(
              raw is Map<String, dynamic> ? raw[p.name] : null),
      },
      updated: src.date,
      downloaded: src.downloaded,
    );
  }
}

/// Model yang benar-benar dipakai untuk scan: pilihan pengguna, kalau tidak ada pakai bawaan models.json.
/// `primary` null = belum ada model (pengguna perlu memilih/mengetik ID model di Atur).
({String? primary, List<String> fallback}) resolveModels(
    AppSettings s, ModelCatalog c,
    {AiProvider? provider}) {
  final p = provider ?? s.provider;
  final defaults = c.of(p);
  final primary = s.primaryModel[p] ?? defaults.primary;
  final userFallback = s.fallbackModel[p];
  final fallback = [
    if (userFallback != null) userFallback else ...defaults.fallback
  ].where((m) => m != primary).toList();
  return (primary: primary, fallback: fallback);
}

// ---- Provider Riverpod ----

final remoteDataServiceProvider =
    Provider<RemoteDataService>((ref) => RemoteDataService());

/// Sumber terpilih untuk satu file. Invalidate setelah "Perbarui ..." berhasil.
final referenceSourceProvider =
    FutureProvider.family<ReferenceSource, RemoteFile>((ref, f) async {
  final bundled = await rootBundle.loadString(f.assetKey, cache: false);
  final downloaded =
      await ref.watch(remoteDataServiceProvider).readDownloaded(f);
  return chooseSource(f, bundled: bundled, downloaded: downloaded);
});

/// Bundle untuk `ReferenceData.load`: aset bawaan + versi unduhan yang lebih baru.
final referenceBundleProvider = FutureProvider<AssetBundle>((ref) async {
  final overrides = <String, String>{};
  for (final f in RemoteFile.values) {
    final src = await ref.watch(referenceSourceProvider(f).future);
    if (src.downloaded) overrides[f.assetKey] = src.rawJson;
  }
  return overrides.isEmpty
      ? rootBundle
      : OverlayAssetBundle(rootBundle, overrides);
});

final modelCatalogProvider = FutureProvider<ModelCatalog>(
  (ref) async => ModelCatalog.fromSource(
      await ref.watch(referenceSourceProvider(RemoteFile.models).future)),
);
