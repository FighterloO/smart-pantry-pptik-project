import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../data/reference_data.dart';
import '../../../services/scan_pipeline.dart';
import '../application/scan_controller.dart';
import 'catalog_picker.dart';
import 'marks_painter.dart';

/// Layar konfirmasi hasil scan (`/dapur/scan`, mockup layar 3).
/// [photo] adalah `Uint8List` foto terkompres yang dikirim lewat `extra` go_router.
class ScanConfirmPage extends ConsumerStatefulWidget {
  const ScanConfirmPage({super.key, this.photo});

  final Object? photo;

  @override
  ConsumerState<ScanConfirmPage> createState() => _ScanConfirmPageState();
}

class _ScanConfirmPageState extends ConsumerState<ScanConfirmPage> {
  double? _aspect;

  Uint8List? get _photo =>
      switch (widget.photo) { final Uint8List b => b, _ => null };

  @override
  void initState() {
    super.initState();
    final p = _photo;
    if (p != null) {
      Future.microtask(
          () => ref.read(scanControllerProvider.notifier).start(p));
      _readAspect(p);
    }
  }

  Future<void> _readAspect(Uint8List bytes) async {
    var r = 4 / 3;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      if (desc.height > 0) r = desc.width / desc.height;
      desc.dispose();
      buffer.dispose();
    } catch (_) {
      // Tetap tampil dengan rasio 4:3.
    }
    if (mounted) setState(() => _aspect = r);
  }

  Future<void> _save(ScanController ctrl) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await ctrl.save();
      if (!mounted) return;
      messenger
          .showSnackBar(SnackBar(content: Text('$n bahan disimpan ke Dapur.')));
      context.go('/dapur');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    if (photo == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Hasil scan')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Foto tidak ditemukan. Ulangi dari tombol + di bawah.',
                textAlign: TextAlign.center),
          ),
        ),
      );
    }

    final s = ref.watch(scanControllerProvider);
    final ctrl = ref.read(scanControllerProvider.notifier);
    final catalog =
        ref.watch(referenceDataProvider).valueOrNull?.catalog.values.toList() ??
            const <CatalogItem>[];
    final r = s.result;
    final known = s.lines.where((l) => l.known).toList();
    final unknown = s.lines.where((l) => !l.known).toList();
    final knownMarks = {for (final l in known) ...l.marks};
    final scheme = Theme.of(context).colorScheme;

    final subtitle = s.busy
        ? 'Mengenali bahan…'
        : r == null
            ? ''
            : '${known.length} bahan dikenali · ${(r.elapsed.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} detik';

    return Scaffold(
      appBar: AppBar(
        title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Hasil scan'),
              if (subtitle.isNotEmpty)
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _PhotoWithMarks(
            photo: photo,
            aspect: _aspect ?? 4 / 3,
            boxes: r?.boxes ?? const [],
            known: knownMarks,
            highlight: s.highlight,
            onTapMark: ctrl.highlight,
          ),
          const SizedBox(height: 6),
          Text(
            'foto ${(photo.length / 1024).round()} KB'
            '${r == null ? '' : ' · ${r.boxes.length} objek'}'
            '${r?.source == ScanSource.cache ? ' · dari cache' : ''}',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          if (s.busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          if (s.error != null)
            _Notice(text: s.error!, color: scheme.errorContainer),
          if (r?.notice != null)
            _Notice(
              text: r!.notice!,
              color: scheme.secondaryContainer,
              action: r.needsSettings ? 'Buka Atur' : null,
              onAction: () => context.go('/atur'),
            ),
          if (r?.quotaWarning != null)
            _Notice(text: r!.quotaWarning!, color: scheme.tertiaryContainer),
          for (final l in known)
            _LineCard(
              line: l,
              highlighted: s.highlight != null && l.marks.contains(s.highlight),
              onTap: () =>
                  ctrl.highlight(l.marks.isEmpty ? null : l.marks.first),
              onMinus: () => ctrl.changeQty(l.key, -1),
              onPlus: () => ctrl.changeQty(l.key, 1),
              onRemove: () => ctrl.remove(l.key),
              onReplace: () async {
                final c = await showCatalogPicker(context, catalog);
                if (c != null) ctrl.assign(l.key, c);
              },
              onDate: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: l.expiry ?? now,
                  firstDate: now.subtract(const Duration(days: 30)),
                  lastDate: now.add(const Duration(days: 365)),
                );
                if (d != null) ctrl.setExpiry(l.key, d);
              },
            ),
          for (final l in unknown)
            _UnknownCard(
              line: l,
              highlighted: s.highlight != null && l.marks.contains(s.highlight),
              onPick: () async {
                final c = await showCatalogPicker(context, catalog,
                    initialQuery: l.rawLabel);
                if (c != null) ctrl.assign(l.key, c);
              },
              onIgnore: () => ctrl.remove(l.key),
            ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: s.busy || catalog.isEmpty
                ? null
                : () async {
                    final c = await showCatalogPicker(context, catalog);
                    if (c != null) ctrl.addManual(c);
                  },
            icon: const Icon(Icons.add),
            label: const Text('Tambah bahan lain secara manual'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: s.busy || s.saving || s.saveCount == 0
                ? null
                : () => _save(ctrl),
            child: Text(s.saving
                ? 'Menyimpan…'
                : 'Simpan ${s.saveCount} bahan ke Dapur'),
          ),
        ),
      ),
    );
  }
}

class _PhotoWithMarks extends StatelessWidget {
  const _PhotoWithMarks({
    required this.photo,
    required this.aspect,
    required this.boxes,
    required this.known,
    required this.highlight,
    required this.onTapMark,
  });

  final Uint8List photo;
  final double aspect;
  final List<ScanBox> boxes;
  final Set<int> known;
  final int? highlight;
  final ValueChanged<int?> onTapMark;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 300),
        child: AspectRatio(
          aspectRatio: aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: LayoutBuilder(
              builder: (context, c) {
                final size = Size(c.maxWidth, c.maxHeight);
                return GestureDetector(
                  onTapUp: (d) => onTapMark(
                      MarksPainter.boxAt(boxes, size, d.localPosition)),
                  child: Stack(fit: StackFit.expand, children: [
                    Image.memory(photo,
                        fit: BoxFit.fill, gaplessPlayback: true),
                    CustomPaint(
                      painter: MarksPainter(
                        boxes: boxes,
                        known: known,
                        highlight: highlight,
                        highlightColor: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ]),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(
      {required this.text, required this.color, this.action, this.onAction});

  final String text;
  final Color color;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(children: [
          const Icon(Icons.info_outline, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      ),
    );
  }
}

String _fmtQty(double q) => q == q.roundToDouble()
    ? q.toInt().toString()
    : q.toStringAsFixed(1).replaceAll('.', ',');

class _MarkBadge extends StatelessWidget {
  const _MarkBadge({required this.marks, required this.unknown});

  final List<int> marks;
  final bool unknown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = unknown ? '?' : (marks.isEmpty ? '+' : marks.first.toString());
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: unknown ? scheme.surfaceContainerHighest : scheme.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: unknown ? scheme.onSurface : scheme.onPrimary,
        ),
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.highlighted,
    required this.onTap,
    required this.onMinus,
    required this.onPlus,
    required this.onRemove,
    required this.onReplace,
    required this.onDate,
  });

  final ScanLine line;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onRemove;
  final VoidCallback onReplace;
  final VoidCallback onDate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fmt = DateFormat('d MMM', 'id_ID');
    final expiry = line.expiry;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: highlighted ? scheme.primaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
          child: Column(children: [
            Row(children: [
              _MarkBadge(marks: line.marks, unknown: false),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(line.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 16)),
                      Text(
                        '${(line.confidence * 100).round()}%'
                        '${line.marks.length > 1 ? ' · kotak ${line.marks.join(', ')}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ]),
              ),
              IconButton(
                tooltip: 'Kurangi',
                onPressed: line.qty > 1 ? onMinus : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('${_fmtQty(line.qty)} ${line.unit}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              IconButton(
                  tooltip: 'Tambah',
                  onPressed: onPlus,
                  icon: const Icon(Icons.add_circle_outline)),
            ]),
            Row(children: [
              Expanded(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.zero),
                  onPressed: onDate,
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(
                    expiry == null
                        ? 'Atur tanggal kedaluwarsa'
                        : '${fmt.format(expiry)}${line.shelfDays != null ? ' · saran ${line.shelfDays} hari' : ''}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              TextButton(
                  onPressed: onReplace, child: const Text('Bukan ini? Ganti')),
              IconButton(
                  tooltip: 'Hapus baris',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 20)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _UnknownCard extends StatelessWidget {
  const _UnknownCard(
      {required this.line,
      required this.highlighted,
      required this.onPick,
      required this.onIgnore});

  final ScanLine line;
  final bool highlighted;
  final VoidCallback onPick;
  final VoidCallback onIgnore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = line.qty > 1 ? ' (${_fmtQty(line.qty)} kotak)' : '';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: highlighted ? scheme.primaryContainer : scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _MarkBadge(marks: line.marks, unknown: true),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Tidak dikenal: "${line.name}"$count. Pilih dari katalog atau abaikan.',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: onIgnore, child: const Text('Abaikan')),
            FilledButton.tonal(
                onPressed: onPick, child: const Text('Pilih dari katalog')),
          ]),
        ]),
      ),
    );
  }
}
