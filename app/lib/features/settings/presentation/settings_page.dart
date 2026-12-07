import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../data/db/database.dart';
import '../../../data/reference_data.dart';
import '../../../services/ai_client.dart';
import '../../../services/notification_service.dart';
import '../../../services/remote_data.dart';
import '../../../services/settings_store.dart';
import '../../backup/backup_actions.dart';
import '../../backup/backup_service.dart';
import 'key_section.dart';

String _fmtDate(DateTime? d) => d == null
    ? 'tanggal belum ada'
    : DateFormat('d MMM yyyy', 'id_ID').format(d);

/// Tab Atur (mockup layar 6): penyedia + key, model, pengingat, preferensi makanan,
/// harga & cadangan, bantuan, catatan privasi.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: const [
          _Header('Kunci API · penyedia AI'),
          KeySection(),
          _Header('Model AI'),
          _ModelSection(),
          _Header('Pengingat'),
          _ReminderSection(),
          _Header('Preferensi makanan'),
          _FoodPrefSection(),
          _Header('Harga & cadangan'),
          _DataSection(),
          _Header('Bantuan & privasi'),
          _HelpSection(),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      );
}

void _snack(BuildContext context, String msg) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

// ---------------------------------------------------------------- Model AI

class _ModelSection extends ConsumerWidget {
  const _ModelSection();

  Future<void> _pick(BuildContext context, WidgetRef ref, AiProvider p,
      ProviderModels defaults,
      {required bool primary, String? current}) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ModelPicker(
        title: primary ? 'Model utama ${p.label}' : 'Model cadangan ${p.label}',
        options: defaults.options,
        current: current,
        defaultId: primary
            ? defaults.primary
            : (defaults.fallback.isEmpty ? null : defaults.fallback.first),
      ),
    );
    if (chosen == null) return; // dibatalkan
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.withModel(p, primary: primary, modelId: chosen));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).valueOrNull;
    final catalog = ref.watch(modelCatalogProvider).valueOrNull;
    if (settings == null || catalog == null) {
      return const LinearProgressIndicator();
    }

    final p = settings.provider;
    final defaults = catalog.of(p);
    final resolved = resolveModels(settings, catalog);
    final fallback = resolved.fallback.isEmpty ? null : resolved.fallback.first;

    String sub(String? id, bool custom) => id == null
        ? 'Belum diatur · ketuk untuk memilih atau mengetik ID model'
        : (custom ? '$id · pilihan saya' : id);

    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.auto_awesome_outlined),
          title: const Text('Utama'),
          subtitle:
              Text(sub(resolved.primary, settings.primaryModel.containsKey(p))),
          trailing: const Icon(Icons.arrow_drop_down),
          onTap: () => _pick(context, ref, p, defaults,
              primary: true, current: settings.primaryModel[p]),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.swap_horiz),
          title: const Text('Cadangan'),
          subtitle: Text(sub(fallback, settings.fallbackModel.containsKey(p))),
          trailing: const Icon(Icons.arrow_drop_down),
          onTap: () => _pick(context, ref, p, defaults,
              primary: false, current: settings.fallbackModel[p]),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Daftar model ${catalog.downloaded ? 'unduhan' : 'bawaan'} per ${_fmtDate(catalog.updated)}'
            '${defaults.dailyLimit != null ? ' · batas gratis ±${defaults.dailyLimit}/hari' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Pilih model dari daftar, kembali ke bawaan (''), atau ketik ID model sendiri.
class _ModelPicker extends StatefulWidget {
  const _ModelPicker(
      {required this.title,
      required this.options,
      required this.current,
      required this.defaultId});

  final String title;
  final List<String> options;
  final String? current;
  final String? defaultId;

  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  late final _custom = TextEditingController(
    text: widget.current != null && !widget.options.contains(widget.current)
        ? widget.current
        : '',
  );

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                    widget.current == null ? Icons.check : Icons.restart_alt),
                title: const Text('Pakai bawaan'),
                subtitle: Text(widget.defaultId ?? 'Belum ada di daftar model'),
                onTap: () => Navigator.pop(context, ''),
              ),
              for (final id in widget.options)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(id == widget.current
                      ? Icons.check
                      : Icons.memory_outlined),
                  title: Text(id),
                  onTap: () => Navigator.pop(context, id),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _custom,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'ID model kustom',
                  hintText: 'mis. google/gemini-2.0-flash-exp:free',
                ),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
                },
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  final v = _custom.text.trim();
                  if (v.isNotEmpty) Navigator.pop(context, v);
                },
                child: const Text('Pakai ID ini'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Pengingat

class _ReminderSection extends ConsumerWidget {
  const _ReminderSection();

  Future<void> _pickHour(
      BuildContext context, WidgetRef ref, int current) async {
    final hour = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Jam pengingat H-2'),
        children: [
          SizedBox(
            height: 320,
            width: 240,
            child: ListView(
              children: [
                for (var h = 5; h <= 21; h++)
                  ListTile(
                    leading: Icon(h == current ? Icons.check : null),
                    title: Text('${h.toString().padLeft(2, '0')}.00'),
                    onTap: () => Navigator.pop(ctx, h),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (hour == null || hour == current) return;
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(reminderHour: hour));
    try {
      final n = await rescheduleReminders(
        ref.read(databaseProvider),
        hour: hour,
        schedule: NotificationService.instance.scheduleExpiry,
        cancel: NotificationService.instance.cancel,
      );
      if (context.mounted) {
        _snack(context,
            'Pengingat diubah ke ${hour.toString().padLeft(2, '0')}.00 ($n bahan).');
      }
    } catch (_) {
      if (context.mounted) {
        _snack(context,
            'Jam disimpan. Pengingat lama belum bisa dijadwalkan ulang.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider).valueOrNull ?? const AppSettings();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.notifications_outlined),
      title: Text('Ingatkan H-2 · ${s.reminderLabel}'),
      subtitle: const Text('Notifikasi 2 hari sebelum bahan kedaluwarsa'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _pickHour(context, ref, s.reminderHour),
    );
  }
}

// ---------------------------------------------------------------- Preferensi makanan

class _FoodPrefSection extends ConsumerWidget {
  const _FoodPrefSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider).valueOrNull ?? const AppSettings();
    final ref0 = ref.watch(referenceDataProvider).valueOrNull;
    final names = [
      for (final id in s.hiddenIngredients) ref0?.catalog[id]?.name ?? id,
    ]..sort();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.no_food_outlined),
      title: const Text('Bahan yang tidak dipakai di resep'),
      subtitle: Text(names.isEmpty
          ? 'Tidak ada (alergi, pantangan, tidak suka)'
          : names.join(', ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: ref0 == null
          ? null
          : () async {
              final next = await showModalBottomSheet<Set<String>>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _HiddenPicker(
                    catalog: ref0.catalog.values.toList(),
                    selected: s.hiddenIngredients),
              );
              if (next == null) return;
              await ref
                  .read(settingsProvider.notifier)
                  .change((x) => x.copyWith(hiddenIngredients: next));
            },
    );
  }
}

class _HiddenPicker extends StatefulWidget {
  const _HiddenPicker({required this.catalog, required this.selected});

  final List<CatalogItem> catalog;
  final Set<String> selected;

  @override
  State<_HiddenPicker> createState() => _HiddenPickerState();
}

class _HiddenPickerState extends State<_HiddenPicker> {
  late final Set<String> _sel = {...widget.selected};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final items = widget.catalog
        .where((c) =>
            q.isEmpty ||
            c.name.toLowerCase().contains(q) ||
            c.synonyms.any((s) => s.toLowerCase().contains(q)))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: 'Cari bahan'),
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
            Expanded(
              child: widget.catalog.isEmpty
                  ? const Center(child: Text('Katalog bahan belum tersedia.'))
                  : ListView(
                      children: [
                        for (final c in items)
                          CheckboxListTile(
                            value: _sel.contains(c.id),
                            title: Text(c.name),
                            subtitle: Text(c.category),
                            onChanged: (v) => setState(() =>
                                v == true ? _sel.add(c.id) : _sel.remove(c.id)),
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Text('${_sel.length} disembunyikan'),
                  const Spacer(),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, _sel),
                      child: const Text('Simpan')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Harga & cadangan

class _DataSection extends ConsumerStatefulWidget {
  const _DataSection();

  @override
  ConsumerState<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends ConsumerState<_DataSection> {
  final _busy = <RemoteFile>{};

  Future<void> _update(RemoteFile f) async {
    setState(() => _busy.add(f));
    try {
      await ref.read(remoteDataServiceProvider).update(f);
      ref.invalidate(referenceSourceProvider(f));
      final src = await ref.read(referenceSourceProvider(f).future);
      if (!mounted) return;
      _snack(
        context,
        src.downloaded
            ? 'Data diperbarui (per ${_fmtDate(src.date)}).'
            : 'Data bawaan aplikasi sudah yang terbaru (per ${_fmtDate(src.date)}).',
      );
    } on RemoteDataException catch (e) {
      if (mounted) _snack(context, e.message);
    } catch (e) {
      if (mounted) _snack(context, 'Gagal memperbarui: $e');
    } finally {
      if (mounted) setState(() => _busy.remove(f));
    }
  }

  Widget _updateButton(RemoteFile f) => _busy.contains(f)
      ? const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2)),
        )
      : TextButton(onPressed: () => _update(f), child: const Text('Perbarui'));

  @override
  Widget build(BuildContext context) {
    final prices =
        ref.watch(referenceSourceProvider(RemoteFile.prices)).valueOrNull;
    final models =
        ref.watch(referenceSourceProvider(RemoteFile.models)).valueOrNull;
    final region = prices?.json['region'] as String? ?? 'DKI Jakarta';
    final priceCount =
        (prices?.json['items'] as Map<String, dynamic>?)?.length ?? 0;
    String origin(ReferenceSource? s) =>
        s == null ? '' : (s.downloaded ? 'unduhan' : 'bawaan');

    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.sell_outlined),
          title: Text('Harga acuan $region'),
          subtitle: Text(
              '$priceCount bahan · ${origin(prices)} per ${_fmtDate(prices?.date)}'),
          trailing: _updateButton(RemoteFile.prices),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.list_alt_outlined),
          title: const Text('Daftar model AI'),
          subtitle: Text('${origin(models)} per ${_fmtDate(models?.date)}'),
          trailing: _updateButton(RemoteFile.models),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('Ekspor cadangan'),
          subtitle: const Text(
              'Satu file JSON berisi semua data dapur (tanpa API key)'),
          onTap: () => exportBackup(context, ref),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.settings_backup_restore),
          title: const Text('Pulihkan dari file'),
          subtitle:
              const Text('Menimpa data di HP ini dengan isi file cadangan'),
          onTap: () => importBackup(context, ref),
        ),
        // TODO(P3): cadangan ke Google Drive appDataFolder (Google Sign-In hanya saat tombol ditekan).
        const ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: false,
          leading: Icon(Icons.add_to_drive_outlined),
          title: Text('Google Drive'),
          subtitle: Text('Segera hadir'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Bantuan & privasi

class _HelpSection extends ConsumerWidget {
  const _HelpSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.watch(settingsProvider).valueOrNull?.provider ??
        AiProvider.openRouter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in AiProvider.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(p == provider ? Icons.key : Icons.key_outlined),
            title: Text('Panduan membuat API key ${p.label}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showKeyGuide(context, p),
          ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.privacy_tip_outlined, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Privasi: semua data dapur, belanja, dan riwayat masak tersimpan di HP ini saja; '
                    'tidak ada server SmartPantry. API key disimpan terenkripsi dan hanya dikirim langsung '
                    'ke penyedia AI saat scan. Foto tidak disimpan. File cadangan tidak berisi API key. '
                    'Internet hanya dipakai untuk AI dan untuk mengunduh harga & daftar model dari GitHub.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
