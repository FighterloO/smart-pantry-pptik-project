import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'motion.dart';
import '../features/home/home_page.dart';
import '../features/mealprep/presentation/meal_prep_page.dart';
import '../features/onboarding/onboarding_gate.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/pantry/presentation/add_item_page.dart';
import '../features/pantry/presentation/pantry_page.dart';
import '../features/recipes/presentation/recipe_detail_page.dart';
import '../features/recipes/presentation/recipes_page.dart';
import '../features/scan/presentation/add_sheet.dart';
import '../features/scan/presentation/scan_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/shopping/presentation/shopping_page.dart';

/// Dibuat saat pertama dipakai (setelah `OnboardingGate.load()` di `main`),
/// sehingga `refreshListenable` memakai gerbang yang sudah dimuat.
final appRouter = GoRouter(
  initialLocation: '/beranda',
  refreshListenable: OnboardingGate.instance,
  redirect: (_, state) => onboardingRedirect(
    done: OnboardingGate.instance.value,
    location: state.matchedLocation,
  ),
  routes: [
    GoRoute(
      path: '/onboarding',
      pageBuilder: (_, state) => fadeThroughPage(state, const OnboardingPage()),
    ),
    // Atur dibuka dari ikon ⚙ di Beranda (di atas bilah navigasi, bisa kembali).
    GoRoute(
      path: '/atur',
      pageBuilder: (_, state) => fadeThroughPage(state, const SettingsPage()),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(path: '/beranda', builder: (_, __) => const HomePage()),
          GoRoute(
            path: '/dapur',
            builder: (_, __) => const PantryPage(),
            routes: [
              GoRoute(
                path: 'tambah',
                pageBuilder: (_, state) =>
                    fadeThroughPage(state, const AddItemPage()),
              ),
              GoRoute(
                path: 'scan',
                pageBuilder: (_, state) =>
                    fadeThroughPage(state, ScanConfirmPage(photo: state.extra)),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/resep',
            builder: (_, __) => const RecipesPage(),
            routes: [
              GoRoute(
                path: ':id',
                pageBuilder: (_, state) => fadeThroughPage(
                  state,
                  RecipeDetailPage(recipeId: state.pathParameters['id']!),
                ),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/prep',
            builder: (_, __) => const MealPrepPage(),
            routes: [
              GoRoute(
                path: 'bumbu/:id',
                pageBuilder: (_, state) => fadeThroughPage(
                  state,
                  BumbuRecipesPage(bumbuId: state.pathParameters['id']!),
                ),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: '/belanja', builder: (_, __) => const ShoppingPage()),
        ]),
      ],
    ),
  ],
);

/// Bilah navigasi: Beranda · Resep · [+] · Meal Prep · Belanja.
/// Daftar bahan (/dapur) ada di cabang Beranda.
/// Tombol tengah tidak berpindah tab, tetapi membuka sheet "Tambah bahan".
class _HomeShell extends StatelessWidget {
  const _HomeShell({required this.shell});

  final StatefulNavigationShell shell;

  static const _addSlot = 2;

  int get _selected => shell.currentIndex >= _addSlot
      ? shell.currentIndex + 1
      : shell.currentIndex;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected,
        onDestinationSelected: (i) {
          if (i == _addSlot) {
            showAddSheet(context);
            return;
          }
          final branch = i > _addSlot ? i - 1 : i;
          shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
        },
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Beranda'),
          NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book),
              label: 'Resep'),
          NavigationDestination(
              icon: Icon(Icons.add_circle, size: 36), label: 'Tambah'),
          NavigationDestination(
              icon: Icon(Icons.blender_outlined),
              selectedIcon: Icon(Icons.blender),
              label: 'Meal Prep'),
          NavigationDestination(
              icon: Icon(Icons.shopping_cart_outlined),
              selectedIcon: Icon(Icons.shopping_cart),
              label: 'Belanja'),
        ],
      ),
    );
  }
}
