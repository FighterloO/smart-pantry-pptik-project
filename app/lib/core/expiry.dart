/// Aturan status kedaluwarsa & bobot urgensi (Bagian 3C dan 6.4 planning).
enum ExpiryStatus { aman, segera, kritis, lewat }

/// Selisih hari kalender antara [now] dan [expiry].
/// Memakai tanggal UTC buatan agar tidak terpengaruh jam/DST.
int daysLeft(DateTime expiry, DateTime now) {
  final a = DateTime.utc(now.year, now.month, now.day);
  final b = DateTime.utc(expiry.year, expiry.month, expiry.day);
  return b.difference(a).inDays;
}

ExpiryStatus statusFor(int days) {
  if (days < 0) return ExpiryStatus.lewat;
  if (days <= 1) return ExpiryStatus.kritis;
  if (days <= 3) return ExpiryStatus.segera;
  return ExpiryStatus.aman;
}

/// u(d) untuk skor resep. Bahan yang sudah lewat tidak ikut dihitung (0).
double urgencyFor(int days) {
  if (days < 0) return 0;
  if (days <= 1) return 1.0;
  if (days <= 3) return 0.7;
  if (days <= 6) return 0.3;
  return 0.1;
}

String labelFor(int days) {
  if (days < 0) return 'Lewat';
  if (days == 0) return 'Hari ini';
  if (days == 1) return 'Besok';
  return '$days hari';
}

/// Waktu notifikasi H-2 pada jam pengingat. Null jika waktunya sudah lewat.
DateTime? reminderTime(DateTime expiry, DateTime now, {int hour = 7}) {
  final day = DateTime(expiry.year, expiry.month, expiry.day - 2, hour);
  return day.isAfter(now) ? day : null;
}
