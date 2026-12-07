import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

/// Bottom sheet tombol "+": Foto · Galeri · Manual (mockup layar 2).
Future<void> showAddSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Tambah bahan', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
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
        ]),
      ),
    ),
  );
}

Future<void> _pick(BuildContext context, ImageSource source) async {
  // image_picker sudah mengecilkan & mengompres foto (Keputusan K5).
  final file = await ImagePicker().pickImage(source: source, maxWidth: 1024, maxHeight: 1024, imageQuality: 70);
  if (file == null || !context.mounted) return;
  final bytes = await file.length();
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  Navigator.pop(context);
  // TODO(MB, Fase 2): kirim ke ScanController -> AiClient.identify -> LabelMapper -> layar konfirmasi.
  messenger.showSnackBar(
    SnackBar(content: Text('Foto siap (${(bytes / 1024).round()} KB). Identifikasi AI dibuat di Fase 2.')),
  );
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: Icon(icon, color: fg),
          title: Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle, style: TextStyle(color: fg.withValues(alpha: 0.8))),
          onTap: onTap,
        ),
      ),
    );
  }
}
