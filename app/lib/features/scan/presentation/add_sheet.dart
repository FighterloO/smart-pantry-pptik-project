import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../services/scan_config.dart';

/// Bottom sheet tombol "+": Foto · Galeri · Manual (mockup layar 2).
Future<void> showAddSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Tambah bahan',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              _Option(
                icon: Icons.photo_camera,
                title: 'Foto bahan',
                subtitle: 'Bisa beberapa bahan sekaligus',
                primary: true,
                onTap: () => _pick(sheetContext, ImageSource.camera),
              ),
              _Option(
                icon: Icons.photo_library_outlined,
                title: 'Pilih dari galeri',
                subtitle: 'Foto belanjaan yang sudah ada',
                onTap: () => _pick(sheetContext, ImageSource.gallery),
              ),
              _Option(
                icon: Icons.edit_outlined,
                title: 'Ketik manual',
                subtitle: 'Tanpa internet atau API key',
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.go('/dapur/tambah');
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'Tips foto: cahaya terang, latar polos, bahan tidak saling menumpuk, maksimal ±6 jenis per foto.',
                style: TextStyle(fontSize: 12),
              ),
              const _QuotaRow(),
            ]),
      ),
    ),
  );
}

Future<void> _pick(BuildContext context, ImageSource source) async {
  // image_picker sudah mengecilkan & mengompres foto (Keputusan K5).
  final file = await ImagePicker().pickImage(
      source: source, maxWidth: 1024, maxHeight: 1024, imageQuality: 70);
  if (file == null || !context.mounted) return;
  final bytes = await file.readAsBytes();
  if (!context.mounted) return;
  final router = GoRouter.of(context);
  Navigator.pop(context);
  // Foto hanya dibawa di memori ke layar konfirmasi; tidak disimpan.
  router.go('/dapur/scan', extra: bytes);
}

/// "Scan hari ini 13 / 50" (mockup layar 2), peringatan mulai 45/50.
class _QuotaRow extends ConsumerWidget {
  const _QuotaRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(quotaCounterProvider).valueOrNull;
    if (q == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final color = q.exhausted
        ? scheme.error
        : (q.shouldWarn ? scheme.tertiary : scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Icon(Icons.bolt, size: 16, color: color),
        const SizedBox(width: 4),
        Text('Scan hari ini ${q.used} / ${q.limit}',
            style: TextStyle(fontSize: 12, color: color)),
        if (q.shouldWarn) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              q.exhausted
                  ? 'Kuota habis, isi manual dulu'
                  : 'Kuota hampir habis',
              style: TextStyle(
                  fontSize: 12, color: color, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ]),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = primary ? scheme.primary : scheme.surfaceContainerLow;
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: Icon(icon, color: fg),
          title: Text(title,
              style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle,
              style: TextStyle(color: fg.withValues(alpha: 0.8))),
          onTap: onTap,
        ),
      ),
    );
  }
}
