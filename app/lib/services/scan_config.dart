import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_client.dart';
import 'key_store.dart';
import 'quota_counter.dart';

/// Kunci shared_preferences yang dibaca alur scan. Halaman Atur (alur E) menulis nilai ini.
class ScanPrefs {
  ScanPrefs._();

  /// Penyedia AI pilihan pengguna: `AiProvider.name` ("openRouter" | "gemini").
  static const provider = 'ai_provider';

  /// ID model vision yang diketik pengguna di Atur; mengalahkan `visionPrimary` dari models.json.
  static String model(AiProvider p) => 'ai_model_${p.name}';
}

/// Urutan model yang dicoba: utama lalu cadangan.
class ModelChoice {
  const ModelChoice(this.primary, [this.fallback = const []]);

  final String primary;
  final List<String> fallback;

  bool get isEmpty => primary.isEmpty;

  /// Tanpa duplikat dan tanpa id kosong.
  List<String> get chain =>
      {primary, ...fallback}.where((m) => m.trim().isNotEmpty).toList();
}

class ProviderModels {
  const ProviderModels(
      {this.visionPrimary = '',
      this.visionFallback = const [],
      this.dailyLimit});

  final String visionPrimary;
  final List<String> visionFallback;
  final int? dailyLimit;

  factory ProviderModels.fromJson(Map<String, dynamic> j) => ProviderModels(
        visionPrimary: (j['visionPrimary'] as String? ?? '').trim(),
        visionFallback: (j['visionFallback'] as List? ?? const [])
            .whereType<String>()
            .toList(),
        dailyLimit: (j['dailyLimit'] as num?)?.toInt(),
      );
}

/// Isi `assets/data/models.json` (ID model gratis bisa berubah, diperbarui dari repo).
class ModelsConfig {
  const ModelsConfig(this.providers);

  final Map<AiProvider, ProviderModels> providers;

  static const defaultDailyLimit = 50;

  factory ModelsConfig.fromJson(Map<String, dynamic> j) {
    final raw = j['providers'];
    final out = <AiProvider, ProviderModels>{};
    if (raw is Map<String, dynamic>) {
      for (final p in AiProvider.values) {
        final v = raw[p.name];
        if (v is Map<String, dynamic>) out[p] = ProviderModels.fromJson(v);
      }
    }
    return ModelsConfig(out);
  }

  /// [override] = ID model dari Atur (kosong/null = pakai models.json).
  ModelChoice choiceFor(AiProvider p, {String? override}) {
    final m = providers[p] ?? const ProviderModels();
    final o = override?.trim() ?? '';
    return ModelChoice(o.isNotEmpty ? o : m.visionPrimary, m.visionFallback);
  }

  int dailyLimitFor(AiProvider p) =>
      providers[p]?.dailyLimit ?? defaultDailyLimit;
}

class AiCredentials {
  const AiCredentials(this.provider, this.apiKey);

  final AiProvider provider;
  final String apiKey;
}

AiProvider preferredProvider(SharedPreferences prefs) {
  final name = prefs.getString(ScanPrefs.provider);
  return AiProvider.values
      .firstWhere((p) => p.name == name, orElse: () => AiProvider.openRouter);
}

/// Penyedia pilihan bila key-nya ada; kalau tidak, penyedia lain yang punya key.
Future<AiCredentials?> loadCredentials(
    KeyStore keys, SharedPreferences prefs) async {
  final first = preferredProvider(prefs);
  for (final p in [first, ...AiProvider.values.where((p) => p != first)]) {
    try {
      final k = await keys.read(p);
      if (k != null && k.trim().isNotEmpty) return AiCredentials(p, k.trim());
    } catch (_) {
      // Secure storage bisa gagal dibaca (mis. setelah pulih cadangan): anggap belum ada key.
    }
  }
  return null;
}

final scanPrefsProvider =
    FutureProvider<SharedPreferences>((ref) => SharedPreferences.getInstance());

final modelsConfigProvider = FutureProvider<ModelsConfig>((ref) async {
  try {
    final raw = await rootBundle.loadString('assets/data/models.json');
    return ModelsConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return const ModelsConfig({});
  }
});

/// `assets/models/labels.json` hasil ekspor YOLO: indeks kelas -> catalogId. Kosong bila belum ada.
final yoloLabelsProvider = FutureProvider<Map<int, String>>((ref) async {
  try {
    final raw =
        jsonDecode(await rootBundle.loadString('assets/models/labels.json'));
    if (raw is! Map<String, dynamic>) return const {};
    return {
      for (final e in raw.entries)
        if (int.tryParse(e.key) != null && e.value is String)
          int.parse(e.key): e.value as String,
    };
  } catch (_) {
    return const {};
  }
});

/// Dibaca ulang setiap scan agar key yang baru dipasang langsung terpakai.
final aiCredentialsLoaderProvider =
    Provider<Future<AiCredentials?> Function()>((ref) {
  return () async => loadCredentials(
      ref.read(keyStoreProvider), await ref.read(scanPrefsProvider.future));
});

typedef AiClientFactory = AiClient Function(AiProvider provider, String apiKey);

final aiClientFactoryProvider = Provider<AiClientFactory>(
  (ref) => (provider, apiKey) => AiClient(provider: provider, apiKey: apiKey),
);

/// Penghitung kuota untuk tampilan (bottom sheet "Tambah bahan").
final quotaCounterProvider =
    FutureProvider.autoDispose<QuotaCounter>((ref) async {
  final prefs = await ref.watch(scanPrefsProvider.future);
  final cfg = await ref.watch(modelsConfigProvider.future);
  return QuotaCounter(prefs,
      limit: cfg.dailyLimitFor(preferredProvider(prefs)));
});
