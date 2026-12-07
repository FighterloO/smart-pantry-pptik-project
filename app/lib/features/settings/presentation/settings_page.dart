import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/ai_client.dart';
import '../../../services/key_store.dart';

/// Tab Atur. Versi kerangka: kelola API key BYOK. Bagian lain menyusul (Fase 4).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  AiProvider _provider = AiProvider.openRouter;
  String? _savedMasked;
  final _keyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final k = await ref.read(keyStoreProvider).read(_provider);
    if (mounted) setState(() => _savedMasked = k == null ? null : KeyStore.mask(k));
  }

  Future<void> _save() async {
    final k = _keyCtrl.text.trim();
    if (k.isEmpty) return;
    // TODO(MB): validasi ke penyedia sebelum menyimpan (OpenRouter GET /key, Gemini GET /models).
    await ref.read(keyStoreProvider).save(_provider, k);
    _keyCtrl.clear();
    await _load();
  }

  Future<void> _delete() async {
    await ref.read(keyStoreProvider).delete(_provider);
    await _load();
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Atur')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Kunci API · penyedia AI', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<AiProvider>(
            segments: [for (final p in AiProvider.values) ButtonSegment(value: p, label: Text(p.label))],
            selected: {_provider},
            onSelectionChanged: (s) {
              setState(() => _provider = s.first);
              _load();
            },
          ),
          const SizedBox(height: 12),
          if (_savedMasked != null) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: Text(_savedMasked!, style: const TextStyle(fontFamily: 'monospace')),
              subtitle: const Text('Tersimpan terenkripsi di HP ini'),
              trailing: TextButton(onPressed: _delete, child: const Text('Hapus')),
            ),
          ],
          TextField(
            controller: _keyCtrl,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: _savedMasked == null ? 'Tempel API key ${_provider.label}' : 'Ganti API key',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _save, child: const Text('Simpan key')),
          const SizedBox(height: 24),
          const Text(
            'Key hanya dikirim langsung dari HP ini ke penyedia AI saat scan. '
            'Semua data dapur tersimpan di HP ini.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
