import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../core/expiry.dart';
import '../../../data/db/database.dart';
import '../../../services/notification_service.dart';

/// Tab Dapur: inventaris terurut dari yang paling dekat kedaluwarsa.
class PantryPage extends ConsumerStatefulWidget {
  const PantryPage({super.key});

  @override
  ConsumerState<PantryPage> createState() => _PantryPageState();
}

class _PantryPageState extends ConsumerState<PantryPage> {
  String _query = '';
  bool _onlySoon = false;

  @override
  Widget build(BuildContext context) {
    final pantry = ref.watch(activePantryProvider);
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: const Text('Dapurku')),
      body: pantry.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal membuka data: $e')),
        data: (items) {
          final filtered = items.where((it) {
            final d = daysLeft(it.expiryDate, now);
            if (_onlySoon && d > 3) return false;
            return _query.isEmpty || it.name.toLowerCase().contains(_query);
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search), hintText: 'Cari bahan…'),
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  FilterChip(
                    label: Text('Semua ${items.length}'),
                    selected: !_onlySoon,
                    onSelected: (_) => setState(() => _onlySoon = false),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Segera'),
                    selected: _onlySoon,
                    onSelected: (_) => setState(() => _onlySoon = true),
                  ),
                ]),
              ),
              Expanded(
                child: items.isEmpty
                    ? _EmptyState(onAdd: () => context.go('/dapur/tambah'))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) =>
                            _PantryTile(item: filtered[i], now: now),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PantryTile extends ConsumerWidget {
  const _PantryTile({required this.item, required this.now});

  final PantryItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = daysLeft(item.expiryDate, now);
    final color = AppColors.forStatus(statusFor(d));
    final qty = item.qty == item.qty.roundToDouble()
        ? item.qty.toInt().toString()
        : item.qty.toString();

    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: AppColors.daun,
        child:
            const Text('Tandai dipakai', style: TextStyle(color: Colors.white)),
      ),
      onDismissed: (_) async {
        await ref.read(databaseProvider).setPantryStatus(item.id, 'used');
        if (item.notifId != null) {
          await NotificationService.instance.cancel(item.notifId!);
        }
      },
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          title: Text(item.name,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('$qty ${item.unit} · ${item.storage}'),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(99),
            ),
            // Status selalu ditulis sebagai teks, tidak hanya warna.
            child: Text(labelFor(d),
                style: TextStyle(color: color, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.kitchen_outlined, size: 56),
          const SizedBox(height: 12),
          const Text('Dapur masih kosong',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('Foto belanjaanmu atau tambah bahan secara manual.',
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: onAdd, child: const Text('Tambah bahan pertama')),
        ]),
      ),
    );
  }
}
