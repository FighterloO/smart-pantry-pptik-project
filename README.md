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
izin internet dan notifikasi.

GitHub hanya menyimpan kode. CI memeriksa data, `flutter analyze`, dan `flutter test`; APK/AAB
selalu dibangun di laptop.

## Rilis Play Store (AAB)

Play Store memakai Android App Bundle (`.aab`) yang ditandatangani dengan **upload key** milik tim.
Keystore dan passwordnya **tidak pernah** masuk repo (`*.jks`, `*.keystore`, `key.properties` ada di `.gitignore`).

1. Sekali saja, buat upload key (simpan file & password di tempat aman, mis. password manager tim):
   ```powershell
   keytool -genkey -v -keystore D:\kunci\smartpantry-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Buat `app/android/key.properties` (jangan di-commit):
   ```properties
   storePassword=<password keystore>
   keyPassword=<password key>
   keyAlias=upload
   storeFile=D:/kunci/smartpantry-upload.jks
   ```
3. Naikkan `version` di `app/pubspec.yaml` (mis. `1.0.0+2`) setiap unggahan baru.
4. Build:
   ```powershell
   cd app
   flutter build appbundle --release
   ```
   Hasil: `app/build/app/outputs/bundle/release/app-release.aab` → unggah di Google Play Console.

Tanpa `key.properties`, build rilis otomatis memakai debug key (cukup untuk dicoba, tidak bisa diunggah ke Play Store).
Untuk dibagikan langsung ke HP: `flutter build apk --release`.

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

**GNU AGPL-3.0**, lihat [`LICENSE`](LICENSE). Dipilih karena aplikasi memakai Ultralytics YOLO
(plugin `ultralytics_yolo`) yang juga berlisensi AGPL-3.0. Siapa pun boleh memakai, mengubah, dan
membagikan kode ini, asalkan versi turunannya (termasuk yang dijalankan sebagai layanan) juga
dibuka dengan lisensi yang sama.

Ilustrasi resep di `app/assets/recipes/` adalah aset proyek (lihat README di folder itu); data harga
bersumber dari Info Pangan Jakarta.
