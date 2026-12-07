import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../services/ai_client.dart';
import '../../../services/key_store.dart';
import '../../../services/settings_store.dart';

/// Halaman pembuatan key gratis tiap penyedia.
String keyPageUrl(AiProvider p) => switch (p) {
      AiProvider.openRouter => 'https://openrouter.ai/keys',
      AiProvider.gemini => 'https://aistudio.google.com/apikey',
    };

List<String> _guideSteps(AiProvider p) => switch (p) {
      AiProvider.openRouter => const [
          'Buka openrouter.ai lalu masuk (bisa dengan akun Google).',
          'Buka menu Keys, tekan "Create Key", beri nama mis. "SmartPantry".',
          'Salin key yang diawali "sk-or-v1-". Key hanya ditampilkan sekali.',
          'Kembali ke sini, tempel key, lalu tekan "Simpan key".',
          'Model gratis (akhiran ":free") cukup untuk scan, tanpa saldo. Batas ±50 permintaan/hari.',
        ],
      AiProvider.gemini => const [
          'Buka aistudio.google.com lalu masuk dengan akun Google.',
          'Tekan "Get API key" lalu "Create API key".',
          'Salin key yang diawali "AIza".',
          'Kembali ke sini, pilih Gemini, tempel key, lalu tekan "Simpan key".',
          'Tingkat gratis Gemini cukup untuk pemakaian rumah tangga.',
        ],
    };

Future<void> openKeyPage(BuildContext context, AiProvider p) async {
  final ok = await launchUrl(Uri.parse(keyPageUrl(p)),
      mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Buka ${keyPageUrl(p)} di browser.')));
  }
}

/// Panduan singkat membuat API key gratis.
Future<void> showKeyGuide(BuildContext context, AiProvider p) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Cara membuat API key ${p.label} (gratis)',
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final (i, s) in _guideSteps(p).indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                          radius: 11,
                          child: Text('${i + 1}',
                              style: const TextStyle(fontSize: 12))),
                      const SizedBox(width: 10),
                      Expanded(child: Text(s)),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => openKeyPage(ctx, p),
                icon: const Icon(Icons.open_in_new),
                label: Text('Buka halaman key ${p.label}'),
              ),
            ],
          ),
        ),
      ),
    );

/// Bagian "Kunci API · penyedia AI": pilih penyedia, tempel key, verifikasi, ganti, hapus.
class KeySection extends ConsumerStatefulWidget {
  const KeySection({super.key});

  @override
  ConsumerState<KeySection> createState() => _KeySectionState();
}

class _KeySectionState extends ConsumerState<KeySection> {
  final _keyCtrl = TextEditingController();
  bool _editing = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _setProvider(AiProvider p) async {
    setState(() {
      _editing = false;
      _error = null;
      _keyCtrl.clear();
    });
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(provider: p));
  }

  Future<void> _save(AiProvider p) async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref.read(keyValidatorProvider).check(p, key);
    if (!result.canSave) {
      if (mounted) setState(() => _error = result.message(p));
    } else {
      await ref.read(keyStoreProvider).save(p, key, status: result.status);
      ref.invalidate(keyInfoProvider(p));
      _keyCtrl.clear();
      if (mounted) setState(() => _editing = false);
      _snack(result == KeyCheck.valid
          ? 'Key ${p.label} terverifikasi dan disimpan.'
          : result.message(p));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reverify(AiProvider p) async {
    final store = ref.read(keyStoreProvider);
    final key = await store.read(p);
    if (key == null) return;
    setState(() => _busy = true);
    final result = await ref.read(keyValidatorProvider).check(p, key);
    await store.setStatus(p, result.status);
    ref.invalidate(keyInfoProvider(p));
    if (mounted) setState(() => _busy = false);
    _snack(result.message(p));
  }

  Future<void> _delete(AiProvider p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus key ${p.label}?'),
        content: const Text(
            'Key dihapus dari HP ini. Scan dengan AI tidak bisa dipakai sampai key baru disimpan.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(keyStoreProvider).delete(p);
    ref.invalidate(keyInfoProvider(p));
    _snack('Key ${p.label} dihapus.');
  }

  @override
  Widget build(BuildContext context) {
    final provider = ref.watch(settingsProvider).valueOrNull?.provider ??
        AiProvider.openRouter;
    final info = ref.watch(keyInfoProvider(provider));
    final saved = info.valueOrNull;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<AiProvider>(
          segments: [
            for (final p in AiProvider.values)
              ButtonSegment(value: p, label: Text(p.label))
          ],
          selected: {provider},
          onSelectionChanged: _busy ? null : (s) => _setProvider(s.first),
        ),
        const SizedBox(height: 12),
        if (info.isLoading)
          const LinearProgressIndicator()
        else if (saved != null && !_editing)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(saved.masked,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 15)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        saved.status == KeyStatus.verified
                            ? Icons.verified_outlined
                            : Icons.help_outline,
                        size: 16,
                        color: saved.status == KeyStatus.verified
                            ? scheme.primary
                            : scheme.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          saved.status == KeyStatus.verified
                              ? 'Terverifikasi · terenkripsi di HP ini'
                              : 'Belum diverifikasi · terenkripsi di HP ini',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      if (saved.status != KeyStatus.verified)
                        TextButton(
                          onPressed: _busy ? null : () => _reverify(provider),
                          child: const Text('Verifikasi'),
                        ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _editing = true),
                        child: const Text('Ganti'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => _delete(provider),
                        child: const Text('Hapus'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          )
        else ...[
          TextField(
            controller: _keyCtrl,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enabled: !_busy,
            onSubmitted: (_) => _save(provider),
            decoration: InputDecoration(
              labelText: saved == null
                  ? 'Tempel API key ${provider.label}'
                  : 'API key baru',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (saved != null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _editing = false;
                            _error = null;
                            _keyCtrl.clear();
                          }),
                  child: const Text('Batal'),
                ),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : () => _save(provider),
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Simpan key'),
              ),
            ],
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showKeyGuide(context, provider),
            icon: const Icon(Icons.help_outline, size: 18),
            label: Text('Cara membuat key ${provider.label} gratis'),
          ),
        ),
      ],
    );
  }
}
