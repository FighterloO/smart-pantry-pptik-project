import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/meal_prep.dart';

const _key = 'mealprep.plan.v1';

/// Rencana meal prep aktif (null = belum ada). Satu rencana sekaligus.
class MealPrepNotifier extends AsyncNotifier<MealPrepPlan?> {
  @override
  Future<MealPrepPlan?> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      return MealPrepPlan.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(MealPrepPlan plan) async {
    state = AsyncData(plan);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(plan.toJson()));
  }

  Future<void> toggleDone(String step) async {
    final plan = state.valueOrNull;
    if (plan == null) return;
    final done = {...plan.done};
    done.contains(step) ? done.remove(step) : done.add(step);
    await save(plan.copyWith(done: done));
  }

  Future<void> clear() async {
    state = const AsyncData(null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

final mealPrepProvider = AsyncNotifierProvider<MealPrepNotifier, MealPrepPlan?>(
    MealPrepNotifier.new);
