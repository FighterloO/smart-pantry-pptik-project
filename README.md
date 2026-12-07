# SmartPantry (Dapur Hemat)

Kenali bahanmu, masak tanpa sisa, belanja sesuai anggaran.

Aplikasi Android (Flutter) untuk mencatat bahan makanan lewat foto, mengingatkan bahan yang hampir kedaluwarsa,
menyarankan resep yang menghabiskan bahan tersebut, dan memperkirakan biaya belanja di pasar tradisional (harga acuan DKI Jakarta).

Proyek Kelompok 11 · IF701 · Informatika PJJ S1 · PPPTIK Semester Ganjil 2026/2027.

## Prinsip

- **Semua data di HP** (SQLite). Tidak ada server aplikasi, tidak wajib login.
- **Scan hibrida:** YOLO di HP menemukan dan menghitung bahan (kotak bernomor), LLM vision menamai isi tiap kotak.
- **BYOK:** setiap pengguna memakai API key gratis miliknya sendiri (OpenRouter atau Gemini). Repo ini tidak menyimpan rahasia apa pun.
- **Vector search** untuk peringkat resep dan fitur *Resep serupa*, dihitung di HP dari embedding yang dibundel di APK.

Rincian lengkap: [`docs/SmartPantry-Planning.html`](docs/SmartPantry-Planning.html) (PRD, use case, planning),
[`docs/PRD-SmartPantry-v1.2.pdf`](docs/PRD-SmartPantry-v1.2.pdf), [`docs/SmartPantry-Dokumen-Lengkap.pdf`](docs/SmartPantry-Dokumen-Lengkap.pdf).

## Struktur repo

```
app/            Aplikasi Flutter (lib/, test/, assets/)
data/           prices.json & models.json yang diunduh aplikasi lewat tombol "Perbarui"
tools/catalog/  build_index.py (validasi + aset JSON), filter_recipes.py (saring resep Kaggle), data sumber
tools/yolo/     export_yolo.py (uji coba & ekspor YOLO ke TFLite di Colab)
docs/           PRD, use case, planning (HTML & PDF)
.github/        CI: validasi data + flutter analyze/test
```

## Menjalankan

Butuh **Flutter stable terbaru** (diuji dengan Flutter 3.50 / Dart 3.14), Android SDK, dan JDK 17.

```bash
cd app
flutter pub get
dart run build_runner build      # membuat file drift *.g.dart (tidak di-commit)
flutter analyze --no-fatal-infos
flutter test
flutter run                      # atau: flutter build apk --debug
```

Folder `android/` sudah disiapkan: `minSdk = 26`, desugaring untuk `flutter_local_notifications`,
izin internet dan notifikasi. APK debug dari setiap push bisa diunduh di tab **Actions** → run terbaru →
artefak `smartpantry-debug-apk`.

Membangun ulang data referensi (Python 3.10+, hanya pustaka standar):

```bash
python tools/catalog/build_index.py            # validasi + tulis app/assets/data/*.json
python tools/catalog/build_index.py --embed    # + embedding (butuh EMBED_API_KEY & EMBED_MODEL di .env)
```

## Alur kerja tim

- Branch utama: `v1-stable` (dilindungi). Kerja di `feat/<fitur>`, gabung lewat Pull Request + 1 review, CI harus hijau.
- Jangan commit `.env`, keystore, dataset foto, atau file `*.g.dart`.
- Lihat [`CONTRIBUTING.md`](CONTRIBUTING.md) untuk pembagian alur kerja dan file yang dipegang tiap alur.

## Lisensi

Direncanakan **AGPL-3.0** (mengikuti Ultralytics YOLO). File `LICENSE` ditambahkan lewat GitHub
(Add file → Create new file → `LICENSE` → Choose a license template → GNU AGPLv3).
