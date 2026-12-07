import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_client.dart';

/// API key pengguna (BYOK). Disimpan terenkripsi oleh Android Keystore.
/// Tidak pernah ditulis ke SQLite, log, atau file cadangan.
class KeyStore {
  KeyStore([FlutterSecureStorage? storage])
      : _s = storage ??
            const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  final FlutterSecureStorage _s;

  String _k(AiProvider p) => 'api_key_${p.name}';

  Future<String?> read(AiProvider p) => _s.read(key: _k(p));
  Future<void> save(AiProvider p, String key) => _s.write(key: _k(p), value: key.trim());
  Future<void> delete(AiProvider p) => _s.delete(key: _k(p));

  /// Tampilan tersamar, mis. "sk-or-v1-••••8f2a".
  static String mask(String key) {
    if (key.length <= 12) return '••••';
    return '${key.substring(0, 8)}••••${key.substring(key.length - 4)}';
  }
}

final keyStoreProvider = Provider<KeyStore>((ref) => KeyStore());
