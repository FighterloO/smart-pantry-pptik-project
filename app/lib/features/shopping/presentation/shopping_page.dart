import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/mascots.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../core/food_visuals.dart';
import '../../../core/money.dart';
import '../../../core/units.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/notification_service.dart';
import '../data/shopping_repository.dart';
import '../domain/share_text.dart';
import '../domain/shopping_calc.dart';

/// Daftar belanja & estimasi (UC09–UC11): ketuk baris = masuk keranjang.
class ShoppingPage extends ConsumerWidget {
  const ShoppingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(shoppingProvider);
    final data = ref.watch(referenceDataProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Belanja'),
        actions: [
          if (items.valueOrNull?.isNotEmpty ?? false)
            IconButton(
              tooltip: 'Kirim daftar',
              icon: const Icon(Icons.share_rounded),
              onPressed: () => SharePlus.instance.share(
                  ShareParams(text: shoppingShareText(items.requireValue))),
            ),
        ],
      ),
      body: items.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal membuka data: $e')),
        data: (list) {
          if (list.isEmpty) return const _EmptyShopping();
          final todo = [
            for (final it in list)
              if (!it.checked) it
          ];
          // Rencana dulu, lalu item lain; judul grup hanya bila ada item rencana.
          final planTodo = todo.where(isPlanItem).toList();
          final otherTodo = todo.where((it) => !isPlanItem(it)).toList();
          final done = [
            for (final it in list)
              if (it.checked) it
          ];

          return Column(children: [
            _Progress(done: done.length, total: list.length),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                children: [
                  if (planTodo.isNotEmpty)
                    const _GroupHeader(
                        icon: Icons.checklist_rounded, label: 'Rencana'),
                  for (var i = 0; i < planTodo.length; i++)
                    FadeSlideIn(
                      key: ValueKey('fade-shop-${planTodo[i].id}'),
                      index: i,
                      child: _ShoppingTile(item: planTodo[i]),
                    ),
                  if (planTodo.isNotEmpty && otherTodo.isNotEmpty)
                    const _GroupHeader(
                        icon: Icons.more_horiz_rounded, label: 'Lainnya'),
                  for (var i = 0; i < otherTodo.length; i++)
                    FadeSlideIn(
                      key: ValueKey('fade-shop-${otherTodo[i].id}'),
                      index: planTodo.length + i,
                      child: _ShoppingTile(item: otherTodo[i]),
                    ),
                  if (done.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                      child: Row(children: [
                        const Icon(Icons.shopping_basket_rounded,
                            size: 18, color: AppColors.daun),
                        const SizedBox(width: 6),
                        Text('${done.length}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: AppColors.daun)),
                        const SizedBox(width: 8),
                        const Expanded(child: Divider()),
                      ]),
                    ),
                    for (final it in done)
                      _ShoppingTile(key: ValueKey('done-${it.id}'), item: it),
                  ],
                ],
              ),
            ),
            _Footer(list: list, done: done, data: data),
          ]);
        },
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
      child: Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(fontWeight: FontWeight.w900, color: color)),
      ]),
    );
  }
}

/// Bilah kemajuan: ikon keranjang + "3/13".
class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final all = done == total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Icon(
            all ? Icons.celebration_rounded : Icons.shopping_cart_rounded,
            key: ValueKey(all),
            color: AppColors.daun,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: total == 0 ? 0 : done / total),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 10,
                color: AppColors.daun,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('$done/$total',
            style: const TextStyle(fontWeight: FontWeight.w900)),
      ]),
    );
  }
}

/// Total + tombol masuk Dapur. Sumber harga di balik ikon (i).
class _Footer extends ConsumerWidget {
  const _Footer({required this.list, required this.done, required this.data});

  final List<ShoppingItem> list;
  final List<ShoppingItem> done;
  final ReferenceData? data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final est = estimateTotal(
        list.map((it) => (unitPrice: it.unitPrice, subtotal: it.subtotal)));
    final ready = data;
    return Material(
      color: theme.colorScheme.surfaceContainer,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
          child: Row(children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _showPriceInfo(context, list, data, est.missing),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text('≈ total', style: theme.textTheme.labelMedium),
                      const SizedBox(width: 4),
                      Icon(Icons.info_outline,
                          size: 14, color: theme.colorScheme.outline),
                    ]),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(children: [
                        CountUpText(
                            value: est.total,
                            format: formatRupiah,
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w900)),
                        if (est.missing > 0) ...[
                          const SizedBox(width: 6),
                          Text('+${est.missing}?',
                              style: TextStyle(
                                  color: theme.colorScheme.outline,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ]),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 20)),
              onPressed: done.isEmpty || ready == null
                  ? null
                  : () => _finish(context, ref, done, ready),
              icon: const Icon(Icons.kitchen_rounded),
              label: Text(done.isEmpty ? 'Dapur' : 'Dapur (${done.length})'),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _finish(BuildContext context, WidgetRef ref,
      List<ShoppingItem> checked, ReferenceData data) async {
    final messenger = ScaffoldMessenger.of(context);
    final paid = await showDialog<Map<int, int>>(
      context: context,
      builder: (_) => _FinishDialog(items: checked),
    );
    if (paid == null) return;
    final n = await ref.read(shoppingRepositoryProvider).finish(
          catalog: data.catalog,
          paid: paid,
          schedule: (id, name, expiry) => NotificationService.instance
              .scheduleExpiry(id: id, itemName: name, expiry: expiry),
        );
    messenger.showSnackBar(SnackBar(content: Text('🧺 +$n ke Dapur')));
  }
}

/// Lembar kecil: dari mana harga berasal (dulu teks panjang di bawah total).
void _showPriceInfo(BuildContext context, List<ShoppingItem> list,
    ReferenceData? data, int missing) {
  final region = data?.priceRegion ?? 'DKI Jakarta';
  final refs = [
    for (final it in list)
      if (it.unitPrice != null &&
          it.priceSource != 'saya' &&
          data?.prices[it.catalogId] != null)
        data!.prices[it.catalogId]!,
  ];
  // "Info Pangan Jakarta (https://...), komoditas ..." -> "Info Pangan Jakarta"
  final sources = {
    for (final p in refs)
      if (p.source.isNotEmpty) p.source.split(RegExp(r'\s*[(,]')).first.trim()
  };
  final dates = [
    for (final p in refs)
      if (p.date.isNotEmpty) p.date
  ]..sort();
  final mine = list
      .where((it) => it.unitPrice != null && it.priceSource == 'saya')
      .length;

  Widget row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 22, color: AppColors.daun),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ]),
      );

  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (refs.isNotEmpty)
            row(
                Icons.storefront_rounded,
                'Pasar $region'
                '${sources.isEmpty ? '' : ' · ${sources.join(', ')}'}'),
          if (dates.isNotEmpty)
            row(Icons.event_rounded, _formatDate(dates.last)),
          if (mine > 0) row(Icons.person_rounded, '$mine harga saya'),
          if (missing > 0)
            row(Icons.help_outline_rounded, '$missing belum ada harga'),
          row(Icons.touch_app_rounded, 'Ketuk harga → ubah'),
        ]),
      ),
    ),
  );
}

String _formatDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  try {
    return DateFormat('d MMM yyyy', 'id_ID').format(d);
  } catch (_) {
    return iso;
  }
}

class _EmptyShopping extends StatelessWidget {
  const _EmptyShopping();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const MascotParade(
              kinds: [Mascot.wortel, Mascot.toples, Mascot.tomat], size: 64),
          const SizedBox(height: 16),
          Text('Belanjaan kosong',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: () => context.go('/masak'),
            icon: const Icon(Icons.menu_book_rounded),
            label: const Text('Masak'),
          ),
        ]),
      ),
    );
  }
}

/// Satu baris: [bulatan centang] [ikon] nama + jumlah beli … harga.
/// Ketuk di mana saja = centang; geser kiri = hapus; ketuk harga = ubah harga.
class _ShoppingTile extends ConsumerWidget {
  const _ShoppingTile({super.key, required this.item});

  final ShoppingItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final it = item;
    final repo = ref.read(shoppingRepositoryProvider);
    final hasPrice = it.unitPrice != null;
    final buy = formatQty(it.buyQty, it.marketUnit);
    final theme = Theme.of(context);
    final category = ref
        .watch(referenceDataProvider)
        .valueOrNull
        ?.catalog[it.catalogId]
        ?.category;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Dismissible(
        key: ValueKey('shop-${it.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 24),
          decoration: BoxDecoration(
            color: AppColors.cabai,
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Icon(Icons.delete_rounded, color: Colors.white),
        ),
        onDismissed: (_) => repo.remove(it.id),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: it.checked ? 0.55 : 1,
          child: Material(
            color: it.checked
                ? theme.colorScheme.surfaceContainerHighest
                : theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                HapticFeedback.selectionClick();
                repo.setChecked(it.id, !it.checked);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                child: Row(children: [
                  _CheckDot(checked: it.checked),
                  const SizedBox(width: 12),
                  IngredientAvatar(
                      catalogId: it.catalogId, category: category, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              decoration: it.checked
                                  ? TextDecoration.lineThrough
                                  : null,
                            )),
                        Text(buy,
                            style: TextStyle(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (hasPrice)
                    TextButton(
                      onPressed: () => _editPrice(context, ref),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (it.priceSource == 'saya')
                          const Padding(
                            padding: EdgeInsets.only(right: 4),
                            child: Icon(Icons.person_rounded, size: 14),
                          ),
                        Text(formatRupiah(it.subtotal),
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                    )
                  else
                    IconButton(
                      tooltip: 'Isi harga',
                      onPressed: () => _editPrice(context, ref),
                      icon: Icon(Icons.sell_outlined,
                          color: theme.colorScheme.outline),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editPrice(BuildContext context, WidgetRef ref) async {
    final price = await showDialog<int>(
      context: context,
      builder: (_) => _PriceDialog(item: item),
    );
    if (price == null) return;
    await ref
        .read(shoppingRepositoryProvider)
        .setMyPrice(item.catalogId, price);
  }
}

/// Bulatan centang yang "meletup" saat dicentang.
class _CheckDot extends StatelessWidget {
  const _CheckDot({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? AppColors.daun : Colors.transparent,
        border: Border.all(
            color: checked
                ? AppColors.daun
                : Theme.of(context).colorScheme.outline,
            width: 2.5),
      ),
      child: AnimatedScale(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        scale: checked ? 1 : 0,
        child: const Icon(Icons.check_rounded, size: 18, color: Colors.white),
      ),
    );
  }
}

int? _parseRupiah(String s) {
  final digits = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  return int.tryParse(digits);
}

class _PriceDialog extends StatefulWidget {
  const _PriceDialog({required this.item});

  final ShoppingItem item;

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final _ctl =
      TextEditingController(text: widget.item.unitPrice?.toString() ?? '');

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _save() {
    final v = _parseRupiah(_ctl.text);
    if (v == null || v <= 0) return;
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.sell_outlined),
      title: Text(widget.item.name),
      content: TextField(
        controller: _ctl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          prefixText: 'Rp ',
          labelText: 'Harga per 1 ${widget.item.marketUnit}',
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(onPressed: _save, child: const Text('Simpan')),
      ],
    );
  }
}

/// Konfirmasi "Selesai belanja" + harga yang benar-benar dibayar (opsional) per item.
class _FinishDialog extends StatefulWidget {
  const _FinishDialog({required this.items});

  final List<ShoppingItem> items;

  @override
  State<_FinishDialog> createState() => _FinishDialogState();
}

class _FinishDialogState extends State<_FinishDialog> {
  late final _ctl = {
    for (final it in widget.items) it.id: TextEditingController()
  };

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.kitchen_rounded),
      title: Text('${widget.items.length} → Dapur'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.payments_outlined, size: 18),
                const SizedBox(width: 6),
                Text('Harga dibayar (opsional)',
                    style: Theme.of(context).textTheme.labelLarge),
              ]),
              const SizedBox(height: 4),
              for (final it in widget.items)
                TextField(
                  controller: _ctl[it.id],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    prefixText: 'Rp ',
                    labelText:
                        '${it.name} · ${formatQty(it.buyQty, it.marketUnit)}',
                    hintText: it.unitPrice == null
                        ? null
                        : '≈ ${formatRupiah(it.subtotal)}',
                  ),
                ),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          onPressed: () => Navigator.pop(context, <int, int>{
            for (final e in _ctl.entries)
              if ((_parseRupiah(e.value.text) ?? 0) > 0)
                e.key: _parseRupiah(e.value.text)!,
          }),
          child: const Icon(Icons.check_rounded),
        ),
      ],
    );
  }
}
