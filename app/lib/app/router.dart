import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/pantry/presentation/add_item_page.dart';
import '../features/pantry/presentation/pantry_page.dart';
import '../features/recipes/presentation/recipe_detail_page.dart';
import '../features/recipes/presentation/recipes_page.dart';
import '../features/scan/presentation/add_sheet.dart';
import '../features/scan/presentation/scan_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/shopping/presentation/shopping_page.dart';

final appRouter = GoRouter(
  initialLocation: '/dapur',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/dapur',
            builder: (_, __) => const PantryPage(),
            routes: [
              GoRoute(
                path: 'tambah',
                builder: (_, __) => const AddItemPage(),
              ),
              GoRoute(
                path: 'scan',
                builder: (_, state) => ScanConfirmPage(photo: state.extra),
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
                builder: (_, state) =>
                    RecipeDetailPage(recipeId: state.pathParameters['id']!),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: '/belanja', builder: (_, __) => const ShoppingPage()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: '/atur', builder: (_, __) => const SettingsPage()),
        ]),
      ],
    ),
  ],
);

/// Bilah navigasi: Dapur · Resep · [+] · Belanja · Atur.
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
              icon: Icon(Icons.kitchen_outlined),
              selectedIcon: Icon(Icons.kitchen),
              label: 'Dapur'),
          NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book),
              label: 'Resep'),
          NavigationDestination(
              icon: Icon(Icons.add_circle, size: 36), label: 'Tambah'),
          NavigationDestination(
              icon: Icon(Icons.shopping_cart_outlined),
              selectedIcon: Icon(Icons.shopping_cart),
              label: 'Belanja'),
          NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune),
              label: 'Atur'),
        ],
      ),
    );
  }
}
