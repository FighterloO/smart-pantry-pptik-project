import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'motion.dart';
import '../features/home/home_page.dart';
import '../features/mealprep/presentation/plan_page.dart';
import '../features/onboarding/onboarding_gate.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/pantry/presentation/add_item_page.dart';
import '../features/pantry/presentation/pantry_page.dart';
import '../features/recipes/presentation/cook_mode_page.dart';
import '../features/recipes/presentation/recipe_detail_page.dart';
import '../features/recipes/presentation/recipes_page.dart';
import '../features/scan/presentation/add_sheet.dart';
import '../features/scan/presentation/scan_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/shopping/presentation/shopping_page.dart';

final _rootKey = GlobalKey<NavigatorState>();

/// Dibuat saat pertama dipakai (setelah `OnboardingGate.load()` di `main`),
/// sehingga `refreshListenable` memakai gerbang yang sudah dimuat.
final appRouter = GoRouter(
  navigatorKey: _rootKey,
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
    // Alamat lama (sebelum Resep + Meal Prep digabung jadi tab Masak).
    GoRoute(path: '/resep', redirect: (_, __) => '/masak'),
    GoRoute(
        path: '/resep/:id',
        redirect: (_, s) => '/masak/${s.pathParameters['id']}'),
    GoRoute(path: '/prep', redirect: (_, __) => '/masak/rencana'),
    GoRoute(path: '/prep/bumbu/:id', redirect: (_, __) => '/masak/rencana'),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(path: '/beranda', builder: (_, __) => const HomePage()),
        ]),
        StatefulShellBranch(routes: [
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
            path: '/masak',
            builder: (_, __) => const RecipesPage(),
            routes: [
              GoRoute(
                path: 'rencana',
                pageBuilder: (_, state) =>
                    fadeThroughPage(state, const PlanPage()),
              ),
              GoRoute(
                path: ':id',
                pageBuilder: (_, state) => fadeThroughPage(
                  state,
                  RecipeDetailPage(recipeId: state.pathParameters['id']!),
                ),
                routes: [
                  // Mode masak layar penuh: di atas bilah navigasi.
                  GoRoute(
                    path: 'mode',
                    parentNavigatorKey: _rootKey,
                    pageBuilder: (_, state) => fadeThroughPage(
                      state,
                      CookModePage(
                        recipeId: state.pathParameters['id']!,
                        portions: state.extra is int ? state.extra as int : null,
                      ),
                    ),
                  ),
                ],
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

/// Bilah navigasi: Beranda · Dapur · [+] · Masak · Belanja.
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
              icon: Icon(Icons.kitchen_outlined),
              selectedIcon: Icon(Icons.kitchen),
              label: 'Dapur'),
          NavigationDestination(
              icon: Icon(Icons.add_circle, size: 36), label: 'Tambah'),
          NavigationDestination(
              icon: Icon(Icons.soup_kitchen_outlined),
              selectedIcon: Icon(Icons.soup_kitchen),
              label: 'Masak'),
          NavigationDestination(
              icon: Icon(Icons.shopping_cart_outlined),
              selectedIcon: Icon(Icons.shopping_cart),
              label: 'Belanja'),
        ],
      ),
    );
  }
}
