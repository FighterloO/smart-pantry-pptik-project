# Kontribusi

## Branch & PR

1. Buat branch dari `v1-stable`: `feat/<alur>-<ringkas>`.
2. Commit kecil dan jelas. Jangan commit rahasia, dataset, atau `*.g.dart`.
3. Buka Pull Request ke `v1-stable`. CI (validasi data + `flutter analyze` + `flutter test`) harus hijau.
4. Minimal 1 review dari anggota lain sebelum merge.

## Alur kerja paralel (siapa memegang file apa)

Agar tidak bentrok, setiap alur hanya mengubah folder miliknya. File bersama diubah **seminimal mungkin dan hanya menambah** (jangan mengubah urutan/menghapus milik alur lain).

| Alur | Folder milik alur | PIC |
| --- | --- | --- |
| A. Data referensi (katalog, resep, harga) | `tools/catalog/data/`, `app/assets/data/`, `data/` | ZS, MB |
| B. Scan (YOLO + set-of-mark + konfirmasi) | `app/lib/features/scan/`, `app/lib/services/{object_detector,set_of_mark,label_mapper,ai_client,quota_counter,scan_*}.dart` | MB |
| C. Resep & belanja | `app/lib/features/recipes/`, `app/lib/features/shopping/`, `app/lib/core/money.dart`, `app/lib/core/units.dart` | MKM, ZS |
| D. Tooling YOLO & evaluasi | `tools/yolo/`, `tools/catalog/eval_scan.py` | IAY, MB |
| E. Pengaturan & cadangan | `app/lib/features/settings/`, `app/lib/features/backup/`, `app/lib/services/key_store.dart` | ZS, MKM |

File bersama: `app/pubspec.yaml`, `app/lib/app/router.dart`, `app/lib/data/db/database.dart`, `app/test/`.
Tambahkan tabel/rute/dependensi baru di akhir bagian yang relevan; test baru di file test milik alur sendiri.
