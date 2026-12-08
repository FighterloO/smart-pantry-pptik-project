import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../core/expiry.dart';
import '../../../core/food_visuals.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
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
      appBar: AppBar(
        // Dapurku dibuka dari Beranda; tombol kembali selalu ke Beranda.
        leading: BackButton(onPressed: () => context.go('/beranda')),
        title: const Text('Dapurku'),
        actions: [
          IconButton(
            tooltip: 'Tambah bahan',
            icon: const Icon(Icons.add),
            onPressed: () => context.go('/dapur/tambah'),
          ),
        ],
      ),
      body: pantry.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal membuka data: $e')),
        data: (items) {
          final filtered = items.where((it) {
            final d = daysLeft(it.expiryDate, now);
            if (_onlySoon && d > 3) return false;
            return _query.isEmpty || it.name.toLowerCase().contains(_query);
          }).toList();
          final soon = items.where((it) {
            final d = daysLeft(it.expiryDate, now);
            return d >= 0 && d <= 1;
          }).length;

          return Column(
            children: [
              if (soon > 0)
                FadeSlideIn(
                  child: _SoonBanner(
                    count: soon,
                    onTap: () => setState(() => _onlySoon = true),
                  ),
                ),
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
                        itemBuilder: (_, i) => FadeSlideIn(
                          key: ValueKey('fade-${filtered[i].id}'),
                          index: i,
                          child: _PantryTile(item: filtered[i], now: now),
                        ),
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
    final category = item.catalogId == null
        ? null
        : ref
            .watch(referenceDataProvider)
            .valueOrNull
            ?.catalog[item.catalogId]
            ?.category;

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
      onDismissed: (_) =>
          applyPantryAction(context, ref, item, PantryAction.used),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => _showActions(context, ref),
          leading:
              IngredientAvatar(catalogId: item.catalogId, category: category),
          title: Text(item.name,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('$qty ${item.unit} · ${item.storage}'),
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
              ),
              // Status selalu ditulis sebagai teks, tidak hanya warna.
              child: Text(labelFor(d),
                  style: TextStyle(color: color, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: 'Pilihan untuk ${item.name}',
              icon: const Icon(Icons.more_vert),
              onPressed: () => _showActions(context, ref),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
    final action = await showModalBottomSheet<PantryAction>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(item.name,
                style: Theme.of(ctx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
          for (final a in PantryAction.values)
            ListTile(
              leading: Icon(a.icon, color: a.danger ? AppColors.cabai : null),
              title: Text(a.label,
                  style: a.danger
                      ? const TextStyle(
                          color: AppColors.cabai, fontWeight: FontWeight.w700)
                      : null),
              subtitle: Text(a.hint),
              onTap: () => Navigator.pop(ctx, a),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (action != null && context.mounted) {
      await applyPantryAction(context, ref, item, action);
    }
  }
}

enum PantryAction {
  used('Sudah dipakai / dimasak', 'Keluar dari daftar, tercatat dipakai',
      Icons.check_circle_outline),
  discarded('Dibuang (busuk/rusak)', 'Keluar dari daftar, tercatat terbuang',
      Icons.delete_sweep_outlined),
  delete('Hapus', 'Salah input: hapus permanen', Icons.delete_outline,
      danger: true);

  const PantryAction(this.label, this.hint, this.icon, {this.danger = false});

  final String label;
  final String hint;
  final IconData icon;
  final bool danger;
}

/// Jalankan aksi pada bahan + SnackBar "Urungkan" (semua aksi bisa dibatalkan).
Future<void> applyPantryAction(BuildContext context, WidgetRef ref,
    PantryItem item, PantryAction action) async {
  final db = ref.read(databaseProvider);
  final messenger = ScaffoldMessenger.of(context);
  switch (action) {
    case PantryAction.used:
      await db.setPantryStatus(item.id, 'used');
    case PantryAction.discarded:
      await db.setPantryStatus(item.id, 'discarded');
    case PantryAction.delete:
      await db.deletePantryItem(item.id);
  }
  if (item.notifId != null) {
    await NotificationService.instance.cancel(item.notifId!);
  }
  final done = switch (action) {
    PantryAction.used => 'ditandai dipakai',
    PantryAction.discarded => 'ditandai dibuang',
    PantryAction.delete => 'dihapus',
  };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('${item.name} $done'),
      action: SnackBarAction(
        label: 'Urungkan',
        // Pulihkan baris apa adanya (status aktif). Pengingat dijadwalkan ulang
        // saat aplikasi dibuka berikutnya.
        onPressed: () => db.restorePantryItem(item),
      ),
    ));
}

/// Banner merah lembut: bahan yang kedaluwarsa hari ini/besok. Ketuk = filter "Segera".
class _SoonBanner extends StatelessWidget {
  const _SoonBanner({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: AppColors.cabai.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              const Text('⏰', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$count bahan perlu dimasak hari ini atau besok',
                  style: const TextStyle(
                      color: AppColors.cabai, fontWeight: FontWeight.w700),
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.cabai),
            ]),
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
          const AppIllustration(size: 128),
          const SizedBox(height: 20),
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
