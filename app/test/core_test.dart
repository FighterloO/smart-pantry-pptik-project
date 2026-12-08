import 'package:flutter_test/flutter_test.dart';
import 'package:smartpantry/core/expiry.dart';
import 'package:smartpantry/core/money.dart';
import 'package:smartpantry/services/notification_service.dart';

void main() {
  group('kedaluwarsa', () {
    final now = DateTime(2026, 11, 18, 21, 30);

    test('selisih hari memakai tanggal kalender, bukan jam', () {
      expect(daysLeft(DateTime(2026, 11, 19, 1), now), 1);
      expect(daysLeft(DateTime(2026, 11, 18), now), 0);
      expect(daysLeft(DateTime(2026, 11, 17), now), -1);
      expect(daysLeft(DateTime(2026, 12, 1), now), 13);
    });

    test('status & label', () {
      expect(statusFor(-1), ExpiryStatus.lewat);
      expect(statusFor(1), ExpiryStatus.kritis);
      expect(statusFor(2), ExpiryStatus.segera);
      expect(statusFor(4), ExpiryStatus.aman);
      expect(labelFor(0), 'Hari ini');
      expect(labelFor(1), 'Besok');
      expect(labelFor(5), '5 hari');
    });

    test('urgensi u(d)', () {
      expect(urgencyFor(-1), 0);
      expect(urgencyFor(1), 1.0);
      expect(urgencyFor(3), 0.7);
      expect(urgencyFor(6), 0.3);
      expect(urgencyFor(10), 0.1);
    });

    test('pengingat H-2 jam 07.00', () {
      expect(
          reminderTime(DateTime(2026, 11, 25), now), DateTime(2026, 11, 23, 7));
      expect(reminderTime(DateTime(2026, 11, 19), now), isNull);
    });
  });

  group('hitung belanja (contoh Bagian 6.5)', () {
    test('kentang 300 g -> beli 0,5 kg -> Rp9.000', () {
      final l =
          computeBuy(need: 0.3, stock: 0, minBuy: 0.25, pricePerUnit: 18000);
      expect(l.buyQty, closeTo(0.5, 1e-9));
      expect(l.subtotal, 9000);
    });

    test('wortel 200 g -> beli 0,25 kg -> Rp3.500', () {
      final l =
          computeBuy(need: 0.2, stock: 0, minBuy: 0.25, pricePerUnit: 14000);
      expect(l.buyQty, closeTo(0.25, 1e-9));
      expect(l.subtotal, 3500);
    });

    test('pas satu kelipatan tidak dibulatkan naik', () {
      final l =
          computeBuy(need: 0.25, stock: 0, minBuy: 0.25, pricePerUnit: 14000);
      expect(l.buyQty, closeTo(0.25, 1e-9));
    });

    test('stok cukup -> tidak perlu beli', () {
      expect(
          computeBuy(need: 1, stock: 2, minBuy: 1, pricePerUnit: 2000).subtotal,
          0);
    });

    test('total contoh = Rp14.500', () {
      final lines = [
        computeBuy(need: 0.3, stock: 0, minBuy: 0.25, pricePerUnit: 18000),
        computeBuy(need: 0.2, stock: 0, minBuy: 0.25, pricePerUnit: 14000),
        computeBuy(need: 1, stock: 0, minBuy: 1, pricePerUnit: 2000),
      ];
      expect(totalOf(lines), 14500);
    });

    test('pembulatan ke Rp100 terdekat', () {
      expect(roundTo100(3449), 3400);
      expect(roundTo100(3450), 3500);
    });
  });

  test('zona waktu Indonesia dari selisih jam HP', () {
    expect(indonesiaZoneFor(const Duration(hours: 7)), 'Asia/Jakarta');
    expect(indonesiaZoneFor(const Duration(hours: 8)), 'Asia/Makassar');
    expect(indonesiaZoneFor(const Duration(hours: 9)), 'Asia/Jayapura');
    expect(indonesiaZoneFor(Duration.zero), 'Asia/Jakarta');
  });
}
