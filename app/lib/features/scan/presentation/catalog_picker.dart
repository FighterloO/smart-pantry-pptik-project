import 'package:flutter/material.dart';

import '../../../data/reference_data.dart';

/// Pilih bahan dari katalog (untuk "Bukan ini? Ganti", baris "Tidak dikenal", dan tambah manual).
Future<CatalogItem?> showCatalogPicker(
    BuildContext context, Iterable<CatalogItem> items,
    {String? initialQuery}) {
  final sorted = items.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return showModalBottomSheet<CatalogItem>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        _CatalogPickerSheet(items: sorted, initialQuery: initialQuery ?? ''),
  );
}

class _CatalogPickerSheet extends StatefulWidget {
  const _CatalogPickerSheet({required this.items, required this.initialQuery});

  final List<CatalogItem> items;
  final String initialQuery;

  @override
  State<_CatalogPickerSheet> createState() => _CatalogPickerSheetState();
}

class _CatalogPickerSheetState extends State<_CatalogPickerSheet> {
  late final _query = TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(CatalogItem c, String q) =>
      q.isEmpty ||
      c.name.toLowerCase().contains(q) ||
      c.id.contains(q) ||
      c.synonyms.any((s) => s.toLowerCase().contains(q));

  @override
  Widget build(BuildContext context) {
    final q = _query.text.trim().toLowerCase();
    var shown = widget.items.where((c) => _matches(c, q)).toList();
    // Label asing dari model (mis. "daun salam") sering tidak cocok: tampilkan semua bila kosong.
    if (shown.isEmpty && q == widget.initialQuery.trim().toLowerCase()) {
      shown = widget.items;
    }
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: media.size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _query,
              autofocus: widget.initialQuery.isEmpty,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Cari bahan di katalog',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text('Tidak ada bahan yang cocok.'))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final c = shown[i];
                      return ListTile(
                        title: Text(c.name),
                        subtitle: Text(c.synonyms.isEmpty
                            ? c.category
                            : c.synonyms.join(', ')),
                        onTap: () => Navigator.pop(context, c),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
