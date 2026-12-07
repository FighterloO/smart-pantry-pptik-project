import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/notification_service.dart';

/// Form tambah bahan manual (jalur tanpa internet / tanpa API key).
class AddItemPage extends ConsumerStatefulWidget {
  const AddItemPage({super.key});

  @override
  ConsumerState<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends ConsumerState<AddItemPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _unit = TextEditingController(text: 'buah');
  CatalogItem? _picked;
  String _storage = 'ruang';
  DateTime _expiry = DateTime.now().add(const Duration(days: 3));
  bool _saving = false;

  void _applyCatalog(CatalogItem c) {
    setState(() {
      _picked = c;
      _unit.text = c.defaultUnit;
      _applyShelfLife();
    });
  }

  void _applyShelfLife() {
    final c = _picked;
    if (c == null) return;
    final days = _storage == 'ruang' ? c.shelfDaysRoom : c.shelfDaysFridge;
    _expiry = DateTime.now().add(Duration(days: days));
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    final name = _name.text.trim();
    final id = await db.addPantryItem(PantryItemsCompanion.insert(
      catalogId: Value(_picked?.id),
      name: name,
      qty: double.parse(_qty.text.replaceAll(',', '.')),
      unit: _unit.text.trim(),
      storage: Value(_storage),
      expiryDate: _expiry,
    ));
    final scheduled = await NotificationService.instance
        .scheduleExpiry(id: id, itemName: name, expiry: _expiry);
    if (scheduled) {
      await (db.update(db.pantryItems)..where((t) => t.id.equals(id)))
          .write(PantryItemsCompanion(notifId: Value(id)));
    }
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _unit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref0 = ref.watch(referenceDataProvider);
    final catalog =
        ref0.valueOrNull?.catalog.values.toList() ?? const <CatalogItem>[];
    final fmt = DateFormat('EEEE, d MMM yyyy', 'id_ID');

    return Scaffold(
      appBar: AppBar(title: const Text('Tambah bahan')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Autocomplete<CatalogItem>(
              displayStringForOption: (c) => c.name,
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                if (q.isEmpty) return const Iterable<CatalogItem>.empty();
                return catalog.where((c) =>
                    c.name.toLowerCase().contains(q) ||
                    c.synonyms.any((s) => s.toLowerCase().contains(q)));
              },
              onSelected: (c) {
                _name.text = c.name;
                _applyCatalog(c);
              },
              fieldViewBuilder: (context, controller, focus, onSubmit) {
                return TextFormField(
                  controller: controller,
                  focusNode: focus,
                  decoration: const InputDecoration(labelText: 'Nama bahan'),
                  onChanged: (v) => _name.text = v,
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Isi nama bahan' : null,
                );
              },
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _qty,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Jumlah'),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
                    return (n == null || n <= 0) ? 'Angka > 0' : null;
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _unit,
                  decoration: const InputDecoration(labelText: 'Satuan'),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'ruang', label: Text('Suhu ruang')),
                ButtonSegment(value: 'kulkas', label: Text('Kulkas')),
                ButtonSegment(value: 'beku', label: Text('Beku')),
              ],
              selected: {_storage},
              onSelectionChanged: (s) => setState(() {
                _storage = s.first;
                _applyShelfLife();
              }),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: const Text('Kedaluwarsa'),
              subtitle: Text(fmt.format(_expiry) +
                  (_picked != null ? ' · saran dari katalog' : '')),
              trailing: const Icon(Icons.edit_calendar),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _expiry,
                  firstDate: DateTime.now().subtract(const Duration(days: 30)),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _expiry = d);
              },
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Menyimpan…' : 'Simpan ke Dapur'),
            ),
          ],
        ),
      ),
    );
  }
}
