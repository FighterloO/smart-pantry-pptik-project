import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/db/database.dart';
import '../../services/notification_service.dart';
import '../../services/settings_store.dart';
import 'backup_service.dart';

final backupServiceProvider = Provider<BackupService>(
    (ref) => BackupService(ref.watch(databaseProvider)));

void _snack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

/// Ekspor ke file JSON lalu buka lembar "Bagikan" Android (simpan ke Files, kirim ke WA/Drive, dst.).
Future<void> exportBackup(BuildContext context, WidgetRef ref) async {
  try {
    final settings = await ref.read(settingsProvider.future);
    final now = DateTime.now();
    final raw = await ref
        .read(backupServiceProvider)
        .exportString(settings: settings.toJson(), now: now);
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, BackupService.fileName(now)));
    await file.writeAsString(raw, flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      subject: 'Cadangan SmartPantry',
      text:
          'Cadangan data SmartPantry. Simpan file ini; API key tidak ikut tersimpan.',
    ));
  } catch (e) {
    if (context.mounted) _snack(context, 'Gagal membuat cadangan: $e');
  }
}

/// Pilih file cadangan, tampilkan ringkasan + konfirmasi "timpa data", pulihkan,
/// lalu jadwalkan ulang pengingat.
Future<void> importBackup(BuildContext context, WidgetRef ref) async {
  final service = ref.read(backupServiceProvider);
  final BackupContents contents;
  try {
    final picked =
        await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.single;
    final bytes =
        f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
    if (bytes == null) throw const BackupException('File tidak bisa dibaca.');
    contents = service.parse(utf8.decode(bytes, allowMalformed: true));
  } on BackupException catch (e) {
    if (context.mounted) _snack(context, e.message);
    return;
  } catch (e) {
    if (context.mounted) _snack(context, 'File tidak bisa dibaca: $e');
    return;
  }
  if (!context.mounted) return;

  final when = contents.exportedAt == null
      ? 'tanggal tidak diketahui'
      : DateFormat('d MMM yyyy HH.mm', 'id_ID')
          .format(contents.exportedAt!.toLocal());
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Timpa data?'),
      content: Text(
        'Cadangan $when berisi ${contents.count('pantry_items')} bahan, '
        '${contents.count('shopping_items')} item belanja, dan ${contents.count('cook_logs')} riwayat masak.\n\n'
        'Semua data di HP ini akan DIGANTI dengan isi cadangan. API key tidak berubah.',
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Timpa data')),
      ],
    ),
  );
  if (ok != true) return;

  try {
    final db = ref.read(databaseProvider);
    // Batalkan pengingat milik data lama sebelum ditimpa.
    final oldIds = (await db.select(db.pantryItems).get())
        .map((e) => e.notifId)
        .whereType<int>()
        .toList();
    await service.restore(contents);

    var settings = await ref.read(settingsProvider.future);
    if (contents.settings != null) {
      settings = await ref
          .read(settingsProvider.notifier)
          .change((_) => AppSettings.fromJson(contents.settings!));
    }
    var n = 0;
    try {
      n = await rescheduleReminders(
        db,
        hour: settings.reminderHour,
        schedule: NotificationService.instance.scheduleExpiry,
        cancel: NotificationService.instance.cancel,
        cancelFirst: oldIds,
      );
    } catch (_) {
      // Pengingat gagal dijadwalkan (mis. izin notifikasi ditolak); data tetap sudah pulih.
    }
    if (context.mounted) {
      _snack(context, 'Data dipulihkan. $n pengingat dijadwalkan ulang.');
    }
  } on BackupException catch (e) {
    if (context.mounted) _snack(context, e.message);
  } catch (e) {
    if (context.mounted) {
      _snack(context, 'Gagal memulihkan, data lama tetap utuh: $e');
    }
  }
}
