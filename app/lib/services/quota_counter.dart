import 'package:shared_preferences/shared_preferences.dart';

/// Penghitung permintaan AI per hari di HP (Bagian 6.5 "Cache & kuota").
/// Disimpan di shared_preferences, otomatis kembali ke 0 setelah pukul 00.00.
class QuotaCounter {
  QuotaCounter(this._prefs,
      {this.limit = 50, int? warnAt, DateTime Function()? clock})
      : warnAt = warnAt ?? (limit * 0.9).floor(),
        _clock = clock ?? DateTime.now;

  static const dayKey = 'scan_quota_day';
  static const countKey = 'scan_quota_count';

  final SharedPreferences _prefs;
  final DateTime Function() _clock;

  /// Batas harian (OpenRouter gratis ±50 permintaan/hari).
  final int limit;

  /// Mulai memberi peringatan (45 dari 50).
  final int warnAt;

  String _today() {
    final d = _clock();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// Jumlah permintaan hari ini. Data hari lain dianggap 0 (reset tengah malam).
  int get used =>
      _prefs.getString(dayKey) == _today() ? (_prefs.getInt(countKey) ?? 0) : 0;

  int get remaining => used >= limit ? 0 : limit - used;

  bool get shouldWarn => used >= warnAt;

  bool get exhausted => used >= limit;

  /// Catat satu permintaan ke penyedia AI. Mengembalikan jumlah terbaru.
  Future<int> increment() async {
    final next = used + 1;
    await _prefs.setString(dayKey, _today());
    await _prefs.setInt(countKey, next);
    return next;
  }

  /// Pesan untuk pengguna, null bila belum perlu diperingatkan.
  String? get warning {
    if (exhausted) {
      return 'Kuota scan AI hari ini habis ($used/$limit). Bahan tetap bisa ditambah manual; kuota kembali besok pukul 00.00.';
    }
    if (shouldWarn) return 'Sisa $remaining scan AI hari ini ($used/$limit).';
    return null;
  }
}
