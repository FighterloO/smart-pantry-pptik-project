import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/meal_prep.dart';

const planKey = 'plan.v2';
const _legacyKey = 'mealprep.plan.v1';

/// Rencana masak aktif (null = belum ada resep dipilih). Satu rencana sekaligus.
class CookPlanNotifier extends AsyncNotifier<CookPlan?> {
  @override
  Future<CookPlan?> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(planKey);
    if (raw != null) {
      try {
        return CookPlan.fromJson(jsonDecode(raw));
      } catch (_) {
        return null;
      }
    }
    // Pindahkan rencana meal prep lama (satu bumbu) ke format baru, sekali.
    final legacy = prefs.getString(_legacyKey);
    if (legacy == null) return null;
    CookPlan? plan;
    try {
      plan = CookPlan.fromV1Json(jsonDecode(legacy));
    } catch (_) {}
    await prefs.remove(_legacyKey);
    if (plan != null && plan.recipeIds.isNotEmpty) {
      await prefs.setString(planKey, jsonEncode(plan.toJson()));
      return plan;
    }
    return null;
  }

  Future<void> _save(CookPlan? plan) async {
    final prefs = await SharedPreferences.getInstance();
    if (plan == null || plan.recipeIds.isEmpty) {
      state = const AsyncData(null);
      await prefs.remove(planKey);
      return;
    }
    state = AsyncData(plan);
    await prefs.setString(planKey, jsonEncode(plan.toJson()));
  }

  Future<CookPlan?> _current() async => state.valueOrNull ?? await future;

  /// Tambah resep ke rencana bila belum ada, hapus bila sudah ada.
  /// Mengembalikan true bila resep sekarang ada di rencana.
  Future<bool> toggleRecipe(String recipeId) async {
    final plan = await _current();
    if (plan == null) {
      await _save(CookPlan(recipeIds: [recipeId], createdAt: DateTime.now()));
      return true;
    }
    if (plan.contains(recipeId)) {
      await _save(plan.copyWith(
        recipeIds: [...plan.recipeIds]..remove(recipeId),
        done: {...plan.done}..remove(recipeId),
      ));
      return false;
    }
    await _save(plan.copyWith(recipeIds: [...plan.recipeIds, recipeId]));
    return true;
  }

  Future<void> toggleDone(String key) async {
    final plan = await _current();
    if (plan == null) return;
    final done = {...plan.done};
    done.contains(key) ? done.remove(key) : done.add(key);
    await _save(plan.copyWith(done: done));
  }

  Future<void> markDone(String key) async {
    final plan = await _current();
    if (plan == null || plan.done.contains(key)) return;
    await _save(plan.copyWith(done: {...plan.done, key}));
  }

  Future<void> clear() => _save(null);
}

final cookPlanProvider =
    AsyncNotifierProvider<CookPlanNotifier, CookPlan?>(CookPlanNotifier.new);
