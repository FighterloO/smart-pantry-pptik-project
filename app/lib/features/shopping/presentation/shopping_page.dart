import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/motion.dart';
import '../../../core/food_visuals.dart';
import '../../../core/money.dart';
import '../../../core/units.dart';
import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/notification_service.dart';
import '../data/shopping_repository.dart';
import '../domain/shopping_calc.dart';

/// Daftar belanja & estimasi (mockup layar 5, UC09–UC11).
class ShoppingPage extends ConsumerWidget {
  const ShoppingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(shoppingProvider);
    final data = ref.watch(referenceDataProvider).valueOrNull;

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
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  EmojiIllustration(
                    main: '🛒',
                    around: ['🥕', '🍅', '🥚', '🧅'],
                    color: Color(0xFF2E8B57),
                    size: 120,
                  ),
                  SizedBox(height: 16),
                  Text('Belum ada belanjaan',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  SizedBox(height: 4),
                  Text('Buka resep dan tekan "Tambah kekurangan ke belanja".',
                      textAlign: TextAlign.center),
                ]),
              ),
            );
          }
          final est = estimateTotal(list
              .map((it) => (unitPrice: it.unitPrice, subtotal: it.subtotal)));
          final checked = list.where((it) => it.checked).length;
          final recipeTitles = {
            for (final it in list)
              if (it.recipeId != null)
                data?.recipes
                        .where((r) => r.id == it.recipeId)
                        .firstOrNull
                        ?.title ??
                    it.recipeId!,
          };
          final onInverse = Theme.of(context).colorScheme.onInverseSurface;

          return Column(children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                children: [
                  if (recipeTitles.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Text('Untuk: ${recipeTitles.join(', ')}',
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                  for (var i = 0; i < list.length; i++)
                    FadeSlideIn(
                      key: ValueKey('fade-shop-${list[i].id}'),
                      index: i,
                      child: _ShoppingTile(item: list[i]),
                    ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: Theme.of(context).colorScheme.inverseSurface,
              child: DefaultTextStyle(
                style: TextStyle(color: onInverse),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Estimasi total (${list.length} item)'),
                      CountUpText(
                          value: est.total,
                          format: formatRupiah,
                          style: const TextStyle(
                              fontSize: 24, fontWeight: FontWeight.w800)),
                      if (est.missing > 0)
                        Text(
                            '${est.missing} item belum ada harga, tidak dihitung · ketuk "isi harga saya"',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      Text(_priceSourceLine(list, data),
                          style: const TextStyle(fontSize: 11)),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: checked == 0 || data == null
                              ? null
                              : () => _finish(
                                  context,
                                  ref,
                                  list.where((it) => it.checked).toList(),
                                  data),
                          icon: const Icon(Icons.kitchen),
                          label: Text(checked == 0
                              ? 'Centang item yang sudah dibeli'
                              : 'Selesai belanja → masuk Dapur ($checked)'),
                        ),
                      ),
                    ]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  /// "Harga acuan pasar DKI Jakarta (Info Pangan Jakarta) · per 18 Nov 2026 · 1 harga saya".
  static String _priceSourceLine(List<ShoppingItem> list, ReferenceData? data) {
    final region = data?.priceRegion ?? 'DKI Jakarta';
    final refs = [
      for (final it in list)
        if (it.unitPrice != null &&
            it.priceSource != 'saya' &&
            data?.prices[it.catalogId] != null)
          data!.prices[it.catalogId]!,
    ];
    final mine = list
        .where((it) => it.unitPrice != null && it.priceSource == 'saya')
        .length;
    final parts = <String>[];
    if (refs.isNotEmpty) {
      final sources = {
        for (final p in refs)
          if (p.source.isNotEmpty) p.source
      };
      final dates = [
        for (final p in refs)
          if (p.date.isNotEmpty) p.date
      ]..sort();
      parts.add('Harga acuan pasar $region'
          '${sources.isEmpty ? '' : ' (${sources.join(', ')})'}'
          '${dates.isEmpty ? '' : ' · per ${_formatDate(dates.last)}'}');
    }
    if (mine > 0) parts.add('$mine harga saya');
    parts.add('ketuk harga untuk memakai harga saya');
    return parts.join(' · ');
  }

  static String _formatDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    try {
      return DateFormat('d MMM yyyy', 'id_ID').format(d);
    } catch (_) {
      return iso;
    }
  }

  Future<void> _finish(BuildContext context, WidgetRef ref,
      List<ShoppingItem> checked, ReferenceData data) async {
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
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$n item masuk Dapur.')));
    }
  }
}

class _ShoppingTile extends ConsumerWidget {
  const _ShoppingTile({required this.item});

  final ShoppingItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final it = item;
    final repo = ref.read(shoppingRepositoryProvider);
    final hasPrice = it.unitPrice != null;
    final need = formatQty(it.needQty, it.marketUnit, smallInGrams: true);
    final buy = formatQty(it.buyQty, it.marketUnit);
    final theme = Theme.of(context);

    return Dismissible(
      key: ValueKey('shop-${it.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: theme.colorScheme.errorContainer,
        child: const Icon(Icons.delete_outline),
      ),
      onDismissed: (_) => repo.remove(it.id),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 4, right: 8),
        leading: Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(
              value: it.checked,
              onChanged: (v) => repo.setChecked(it.id, v ?? false)),
          IngredientAvatar(
            catalogId: it.catalogId,
            category: ref
                .watch(referenceDataProvider)
                .valueOrNull
                ?.catalog[it.catalogId]
                ?.category,
            size: 36,
          ),
        ]),
        title: Text(it.name,
            style: it.checked
                ? const TextStyle(decoration: TextDecoration.lineThrough)
                : null),
        subtitle: Text('butuh $need → beli $buy'
            '${hasPrice ? ' × ${formatRupiah(it.unitPrice!)}' : ''}'
            '${it.priceSource == 'saya' && hasPrice ? ' (harga saya)' : ''}'),
        trailing: TextButton(
          onPressed: () => _editPrice(context, ref),
          child: hasPrice
              ? Text(formatRupiah(it.subtotal),
                  style: const TextStyle(fontWeight: FontWeight.w800))
              : Text('isi harga saya',
                  style: TextStyle(color: theme.colorScheme.error)),
        ),
        onTap: () => repo.setChecked(it.id, !it.checked),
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
      title: Text('Harga saya: ${widget.item.name}'),
      content: TextField(
        controller: _ctl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          prefixText: 'Rp ',
          labelText: 'Harga per 1 ${widget.item.marketUnit}',
          helperText: 'Dipakai untuk estimasi berikutnya',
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
      title: const Text('Selesai belanja'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Item ini masuk Dapur. Isi harga yang dibayar bila ingat (opsional); '
                  'angkanya menjadi harga saya untuk estimasi berikutnya.'),
              const SizedBox(height: 8),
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
                        ? 'dibayar'
                        : 'estimasi ${formatRupiah(it.subtotal)}',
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
          child: const Text('Masuk Dapur'),
        ),
      ],
    );
  }
}
