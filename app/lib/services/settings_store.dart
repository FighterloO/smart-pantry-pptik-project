import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_client.dart';

/// Preferensi pengguna yang TIDAK rahasia (shared_preferences).
/// API key tidak pernah disimpan di sini: lihat key_store.dart.
class AppSettings {
  const AppSettings({
    this.provider = AiProvider.openRouter,
    this.primaryModel = const {},
    this.fallbackModel = const {},
    this.reminderHour = defaultReminderHour,
    this.hiddenIngredients = const {},
  });

  static const defaultReminderHour = 7;

  /// Penyedia AI yang aktif dipakai saat scan.
  final AiProvider provider;

  /// ID model utama per penyedia. Tidak ada = pakai bawaan dari models.json.
  final Map<AiProvider, String> primaryModel;

  /// ID model cadangan per penyedia. Tidak ada = pakai bawaan dari models.json.
  final Map<AiProvider, String> fallbackModel;

  /// Jam pengingat H-2 (0-23). Bawaan 07.00.
  final int reminderHour;

  /// catalogId bahan yang tidak ingin dipakai di resep (alergi/pantangan/tidak suka).
  final Set<String> hiddenIngredients;

  String get reminderLabel => '${reminderHour.toString().padLeft(2, '0')}.00';

  AppSettings copyWith({
    AiProvider? provider,
    Map<AiProvider, String>? primaryModel,
    Map<AiProvider, String>? fallbackModel,
    int? reminderHour,
    Set<String>? hiddenIngredients,
  }) =>
      AppSettings(
        provider: provider ?? this.provider,
        primaryModel: primaryModel ?? this.primaryModel,
        fallbackModel: fallbackModel ?? this.fallbackModel,
        reminderHour: reminderHour ?? this.reminderHour,
        hiddenIngredients: hiddenIngredients ?? this.hiddenIngredients,
      );

  /// Ganti model utama/cadangan satu penyedia. `null` atau kosong = kembali ke bawaan.
  AppSettings withModel(AiProvider p,
      {required bool primary, String? modelId}) {
    final next =
        Map<AiProvider, String>.of(primary ? primaryModel : fallbackModel);
    final id = modelId?.trim() ?? '';
    if (id.isEmpty) {
      next.remove(p);
    } else {
      next[p] = id;
    }
    return primary
        ? copyWith(primaryModel: next)
        : copyWith(fallbackModel: next);
  }

  /// Bentuk JSON (dipakai juga oleh file cadangan; tidak berisi rahasia).
  Map<String, Object?> toJson() => {
        'provider': provider.name,
        'primaryModel': {
          for (final e in primaryModel.entries) e.key.name: e.value
        },
        'fallbackModel': {
          for (final e in fallbackModel.entries) e.key.name: e.value
        },
        'reminderHour': reminderHour,
        'hiddenIngredients': hiddenIngredients.toList()..sort(),
      };

  /// Baca dari JSON secara toleran: nilai yang rusak/tidak dikenal diganti bawaan.
  factory AppSettings.fromJson(Map<String, Object?> j) {
    Map<AiProvider, String> models(Object? raw) {
      final out = <AiProvider, String>{};
      if (raw is Map) {
        raw.forEach((k, v) {
          final p = providerByName(k?.toString());
          if (p != null && v is String && v.trim().isNotEmpty) {
            out[p] = v.trim();
          }
        });
      }
      return out;
    }

    final hour = j['reminderHour'];
    final hidden = j['hiddenIngredients'];
    return AppSettings(
      provider:
          providerByName(j['provider']?.toString()) ?? AiProvider.openRouter,
      primaryModel: models(j['primaryModel']),
      fallbackModel: models(j['fallbackModel']),
      reminderHour:
          hour is int && hour >= 0 && hour <= 23 ? hour : defaultReminderHour,
      hiddenIngredients:
          hidden is List ? hidden.whereType<String>().toSet() : const {},
    );
  }

  static AiProvider? providerByName(String? name) {
    for (final p in AiProvider.values) {
      if (p.name == name) return p;
    }
    return null;
  }
}

/// Penyimpanan [AppSettings] di shared_preferences.
class SettingsStore {
  SettingsStore(this._prefs);

  static Future<SettingsStore> open() async =>
      SettingsStore(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  static const _kProvider = 'settings.provider';
  static const _kPrimary = 'settings.primaryModel.';
  static const _kFallback = 'settings.fallbackModel.';
  static const _kReminderHour = 'settings.reminderHour';
  static const _kHidden = 'settings.hiddenIngredients';

  AppSettings read() {
    Map<AiProvider, String> models(String prefix) => {
          for (final p in AiProvider.values)
            if ((_prefs.getString('$prefix${p.name}') ?? '').isNotEmpty)
              p: _prefs.getString('$prefix${p.name}')!,
        };
    final hour = _prefs.getInt(_kReminderHour);
    return AppSettings(
      provider: AppSettings.providerByName(_prefs.getString(_kProvider)) ??
          AiProvider.openRouter,
      primaryModel: models(_kPrimary),
      fallbackModel: models(_kFallback),
      reminderHour: hour != null && hour >= 0 && hour <= 23
          ? hour
          : AppSettings.defaultReminderHour,
      hiddenIngredients: (_prefs.getStringList(_kHidden) ?? const []).toSet(),
    );
  }

  Future<void> write(AppSettings s) async {
    await _prefs.setString(_kProvider, s.provider.name);
    for (final p in AiProvider.values) {
      await _put('$_kPrimary${p.name}', s.primaryModel[p]);
      await _put('$_kFallback${p.name}', s.fallbackModel[p]);
    }
    await _prefs.setInt(_kReminderHour, s.reminderHour);
    await _prefs.setStringList(_kHidden, s.hiddenIngredients.toList()..sort());
  }

  Future<void> _put(String key, String? value) => value == null || value.isEmpty
      ? _prefs.remove(key)
      : _prefs.setString(key, value);
}

/// Pengaturan aktif. Fitur lain cukup `ref.watch(settingsProvider)`;
/// ubah lewat `ref.read(settingsProvider.notifier).change((s) => s.copyWith(...))`.
class SettingsNotifier extends AsyncNotifier<AppSettings> {
  late SettingsStore _store;

  @override
  Future<AppSettings> build() async {
    _store = await SettingsStore.open();
    return _store.read();
  }

  Future<AppSettings> change(
      AppSettings Function(AppSettings current) update) async {
    final current = state.valueOrNull ?? await future;
    final next = update(current);
    await _store.write(next);
    state = AsyncData(next);
    return next;
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
