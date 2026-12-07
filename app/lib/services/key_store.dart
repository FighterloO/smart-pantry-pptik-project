import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_client.dart';

/// Status key yang tersimpan.
enum KeyStatus {
  /// Sudah dicek ke penyedia dan diterima (HTTP 200).
  verified,

  /// Disimpan tanpa bisa dicek (offline atau layanan sedang bermasalah).
  unverified,
}

/// API key pengguna (BYOK). Disimpan terenkripsi oleh Android Keystore.
/// Tidak pernah ditulis ke SQLite, log, atau file cadangan.
class KeyStore {
  KeyStore([FlutterSecureStorage? storage])
      : _s = storage ??
            const FlutterSecureStorage(
                aOptions: AndroidOptions(encryptedSharedPreferences: true));

  final FlutterSecureStorage _s;

  String _k(AiProvider p) => 'api_key_${p.name}';
  String _status(AiProvider p) => 'api_key_status_${p.name}';

  Future<String?> read(AiProvider p) => _s.read(key: _k(p));

  Future<void> save(AiProvider p, String key,
      {KeyStatus status = KeyStatus.unverified}) async {
    await _s.write(key: _k(p), value: key.trim());
    await _s.write(key: _status(p), value: status.name);
  }

  Future<void> setStatus(AiProvider p, KeyStatus status) =>
      _s.write(key: _status(p), value: status.name);

  Future<KeyStatus?> readStatus(AiProvider p) async {
    if (await read(p) == null) return null;
    final raw = await _s.read(key: _status(p));
    return raw == KeyStatus.verified.name
        ? KeyStatus.verified
        : KeyStatus.unverified;
  }

  Future<void> delete(AiProvider p) async {
    await _s.delete(key: _k(p));
    await _s.delete(key: _status(p));
  }

  /// Tampilan tersamar, mis. "sk-or-v1-••••8f2a".
  static String mask(String key) {
    if (key.length <= 12) return '••••';
    return '${key.substring(0, 8)}••••${key.substring(key.length - 4)}';
  }
}

final keyStoreProvider = Provider<KeyStore>((ref) => KeyStore());

/// Hasil pengecekan key ke penyedia.
enum KeyCheck {
  /// 200: key diterima.
  valid,

  /// 400/401/403: key ditolak.
  invalid,

  /// Tidak ada koneksi / waktu habis.
  offline,

  /// Kode lain (429, 5xx, ...): status key tidak bisa dipastikan.
  unknown,
}

extension KeyCheckMessage on KeyCheck {
  /// Pesan untuk pengguna. Tidak pernah memuat key.
  String message(AiProvider p) => switch (this) {
        KeyCheck.valid => 'Terverifikasi',
        KeyCheck.invalid =>
          'Kunci tidak valid, salin ulang dari halaman key ${p.label}.',
        KeyCheck.offline =>
          'Tidak ada koneksi. Key disimpan, belum diverifikasi.',
        KeyCheck.unknown =>
          'Layanan ${p.label} sedang bermasalah. Key disimpan, belum diverifikasi.',
      };

  /// Boleh disimpan? Hanya key yang jelas ditolak yang tidak disimpan.
  bool get canSave => this != KeyCheck.invalid;

  KeyStatus get status =>
      this == KeyCheck.valid ? KeyStatus.verified : KeyStatus.unverified;
}

/// Panggilan ringan untuk memastikan key benar sebelum disimpan (Planning 6.x "Validasi key"):
/// OpenRouter `GET {baseUrl}/key`, Gemini `GET {baseUrl}/models`.
///
/// Sengaja tanpa LogInterceptor dan tanpa meneruskan DioException ke luar,
/// supaya header Authorization (berisi key) tidak pernah tercetak ke log.
class KeyValidator {
  KeyValidator({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
            ));

  final Dio _dio;

  static String checkUrl(AiProvider p) => switch (p) {
        AiProvider.openRouter => '${p.baseUrl}/key',
        AiProvider.gemini => '${p.baseUrl}/models',
      };

  Future<KeyCheck> check(AiProvider p, String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return KeyCheck.invalid;
    try {
      final res = await _dio.get<Object?>(
        checkUrl(p),
        options: Options(
          headers: {'Authorization': 'Bearer $trimmed'},
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
        ),
      );
      return fromStatus(res.statusCode);
    } on DioException catch (e) {
      return switch (e.type) {
        DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout =>
          KeyCheck.offline,
        _ => KeyCheck.unknown,
      };
    } catch (_) {
      return KeyCheck.unknown;
    }
  }

  static KeyCheck fromStatus(int? code) {
    if (code == 200) return KeyCheck.valid;
    // Gemini membalas 400 "API key not valid" untuk key yang salah.
    if (code == 400 || code == 401 || code == 403) return KeyCheck.invalid;
    return KeyCheck.unknown;
  }
}

final keyValidatorProvider = Provider<KeyValidator>((ref) => KeyValidator());

/// Ringkasan key per penyedia untuk UI (key tersamar + status).
class KeyInfo {
  const KeyInfo({required this.masked, required this.status});

  final String masked;
  final KeyStatus status;
}

final keyInfoProvider =
    FutureProvider.family<KeyInfo?, AiProvider>((ref, p) async {
  final store = ref.watch(keyStoreProvider);
  final key = await store.read(p);
  if (key == null || key.isEmpty) return null;
  return KeyInfo(
      masked: KeyStore.mask(key),
      status: await store.readStatus(p) ?? KeyStatus.unverified);
});
