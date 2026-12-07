import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';

class ShoppingPage extends ConsumerWidget {
  const ShoppingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(shoppingProvider);
    final region = ref.watch(referenceDataProvider).valueOrNull?.priceRegion ?? 'DKI Jakarta';

    return Scaffold(
      appBar: AppBar(title: const Text('Daftar belanja')),
      body: items.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal membuka data: $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Belum ada belanjaan. Buka resep dan tekan "Tambah kekurangan ke belanja".',
                    textAlign: TextAlign.center),
              ),
            );
          }
          final total = list.fold<int>(0, (s, it) => s + it.subtotal);
          return Column(children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final it in list)
                    CheckboxListTile(
                      value: it.checked,
                      onChanged: (v) {
                        final db = ref.read(databaseProvider);
                        (db.update(db.shoppingItems)..where((t) => t.id.equals(it.id)))
                            .write(ShoppingItemsCompanion(checked: Value(v ?? false)));
                      },
                      title: Text(it.name),
                      subtitle: Text('beli ${it.buyQty} ${it.marketUnit}'),
                      secondary: Text(formatRupiah(it.subtotal)),
                    ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: Theme.of(context).colorScheme.inverseSurface,
              child: DefaultTextStyle(
                style: TextStyle(color: Theme.of(context).colorScheme.onInverseSurface),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Estimasi total (${list.length} item)'),
                  Text(formatRupiah(total), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  Text('Harga acuan pasar $region · ketuk harga untuk memakai harga saya',
                      style: const TextStyle(fontSize: 11)),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
