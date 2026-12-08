# YOLO untuk SmartPantry

Peran YOLO: menemukan **di mana** bahan berada (kotak + jumlah) langsung di HP.
LLM menamai isi tiap kotak lewat set-of-mark. Lihat Bagian 6.0, 6.2 dan 6.7 planning.

| File | Isi |
| --- | --- |
| [`SmartPantry_YOLO.ipynb`](SmartPantry_YOLO.ipynb) | Notebook Google Colab: tahap A (YOLO-World v2 & YOLOE, ekspor TFLite, `labels.json`, foto set-of-mark) dan tahap B opsional (dataset, latih YOLO11n, ekspor) |
| [`export_yolo.py`](export_yolo.py) | Versi skrip ringkas tahap A (sumber daftar `CLASSES`: teks prompt → `catalogId`) |
| [`contoh_uji/`](contoh_uji/) | Contoh format `labels.csv` + `marks.json` dengan gambar dummy 8×8 piksel (untuk `--dry-run`) |
| [`../catalog/eval_scan.py`](../catalog/eval_scan.py) | Kirim foto uji ke model vision dengan prompt aplikasi, hitung akurasi nama, kotak, jumlah, waktu |
| [`../../docs/uji-yolo.md`](../../docs/uji-yolo.md) | Template laporan uji YOLO + keputusan go/no-go tahap A |
| [`../../docs/uji-scan.md`](../../docs/uji-scan.md) | Template laporan skenario 1, 1b, 1c |

`CLASSES` di notebook harus sama dengan `export_yolo.py`. Dataset, foto uji, dan file `.pt`/`.tflite`
disimpan di Google Drive tim, **bukan** di repo.

## Data uji (sekali, dipakai semua alat)

Folder `MyDrive/SmartPantry/foto_uji/`: 20 foto 1 bahan + 5 foto campuran 3–5 bahan, plus `labels.csv`:

```
file,bahan_benar,kotak
01_tomat.jpg,tomat=3,
c01_campuran.jpg,tomat|wortel,tomat:100 100 300 300|tomat:100 350 300 550|wortel:400 100 600 700
```

`bahan_benar` = `catalogId` dipisah `|` (boleh `=jumlah`); `kotak` = `catalogId:ymin xmin ymax xmax` skala 0–1000,
satu per buah, wajib untuk foto campuran. Contoh lengkap: [`contoh_uji/labels.csv`](contoh_uji/labels.csv).

## Tahap A — uji coba open-vocabulary (minggu 3–4, IAY)

1. Buka [`SmartPantry_YOLO.ipynb`](SmartPantry_YOLO.ipynb) di Google Colab
   (`File → Upload notebook`, atau buka dari GitHub), runtime T4 GPU.
2. Jalankan sel 0–6 berurutan. Notebook akan:
   - memasang ultralytics dan menautkan Google Drive (atau unggah `.zip` foto uji);
   - menjalankan **YOLO-World v2** (`yolov8s-worldv2.pt`) dan **YOLOE** (`yoloe-11s-seg.pt`) dengan 20 kelas,
     menampilkan kotak pada foto uji dan menilai kotak (IoU ≥ 0,5) + label kasar;
   - mencoba **ekspor TFLite**, mencatat berhasil/gagal, ukuran file, dan apakah nama kelas terbawa;
   - menulis `labels.json` (indeks → `catalogId`) dan folder `som/` (foto bertanda kotak bernomor + `marks.json`);
   - mencetak tabel ringkasan (`yolo_out/ringkasan_tahap_a.md`).
3. (Opsional, sel 7) nilai nama bahan via LLM: `eval_scan.py --mode som` pada folder `som/`.
4. Salin angka ke [`docs/uji-yolo.md`](../../docs/uji-yolo.md) dan isi **keputusan go/no-go**:
   lanjut tahap A, pindah ke tahap B, atau cadangan kotak dari LLM.

Alternatif tanpa notebook (skrip lama):

```
pip install -U ultralytics
python export_yolo.py --model yolov8s-worldv2.pt --test foto_uji/
python export_yolo.py --model yoloe-11s-seg.pt --yoloe --test foto_uji/
```

## Memasang model ke aplikasi (Android)

Aplikasi memakai plugin `ultralytics_yolo` (^0.8.2, AGPL-3.0) lewat `app/lib/services/yolo_detector.dart`.
Tanpa model, aplikasi tetap jalan: LLM mencari bahan sendiri (mode identify).

1. Ambil `.tflite` model pemenang dari `yolo_out/` (notebook) atau keluaran `export_yolo.py`
   (mis. `bahan_world_saved_model/bahan_world_float16.tflite`). Plugin membaca tata letak NHWC (onnx2tf)
   maupun NCHW (`format='litert'`), dan keluaran biasa maupun end-to-end (NMS di dalam model).
   - Linux/Colab: `export_yolo.py` memakai `format='tflite'`.
   - Windows: sejak Ultralytics 8.4.83 `format='tflite'` dialihkan ke `litert` (hanya Linux/macOS), jadi
     `export_yolo.py` memakai `format='saved_model'` (onnx2tf → `*_float16.tflite`) plus `tf_wrapper` agar
     kotak keluar 0–1. Perlu venv Python 3.12 dengan `tensorflow`, `tf_keras`, `onnx2tf` (`--no-deps`),
     `onnx`, `onnxslim`, `onnxruntime`, `onnx_graphsurgeon`, `sng4onnx`. Model yang dipakai sekarang:
     `yolov8s-worldv2.pt`, 640 px, ±25 MB (float16).
2. Ganti namanya persis menjadi `bahan_yolo.tflite` dan salin ke `app/assets/models/`.
3. Salin `labels.json` ke `app/assets/models/labels.json`. Format: `{"0": "tomat", "1": "cabai_merah", ...}`,
   indeks = urutan `CLASSES` (sama dengan urutan kelas di model), nilai = `catalogId` yang ada di `catalog.json`.
4. Dari folder `app/`: `flutter pub get` lalu `flutter build apk --release` (atau `flutter run` ke HP).
   Folder `assets/models/` sudah terdaftar di `pubspec.yaml`; tidak perlu mengubah kode.
5. Cek di HP: scan foto 3–5 bahan → kotak bernomor muncul di layar konfirmasi. Tanpa API key / offline,
   baris memakai label kasar YOLO (skor ≥ 0,5) yang dipetakan lewat `labels.json`.

Catatan:

- `*.tflite` di `app/assets/models/` di-`.gitignore`; simpan file model di Drive tim. `labels.json` boleh di-commit.
- Nama kelas dibaca dari metadata `.tflite` (Ultralytics menulis `names` saat ekspor). Indeks kelas = posisi nama
  itu di metadata, lalu `labels.json` memetakannya ke `catalogId`. Model tanpa metadata nama tetap bisa dipakai
  (plugin memberi nama `class N`), asalkan `labels.json` benar.
- Model segmentasi (mis. YOLOE `-seg`) juga bisa: hanya kotaknya yang dipakai. Task dibaca dari metadata.
- Saat dimuat, plugin menyalin aset ke folder dokumen aplikasi. Bila model di APK diganti, aplikasi menghapus
  salinan lama yang isinya berbeda, jadi cukup pasang APK baru.
- Hanya Android (minSdk 24, Kotlin Gradle plugin 2.3+; aplikasi sudah minSdk 26 dan Kotlin 2.4.20).
  iOS butuh `.mlpackage.zip` dan belum didukung aplikasi.
- Koordinat dari plugin mengikuti piksel mentah JPEG (Android mengabaikan tag EXIF Orientation); aplikasi
  memutar kotaknya sesuai EXIF agar cocok dengan foto yang ditampilkan dan foto set-of-mark.

## Evaluasi nama bahan — `tools/catalog/eval_scan.py`

Hanya pustaka standar Python. Key dan model dibaca dari env var atau `.env` di root repo (sudah di `.gitignore`):

```
SCAN_PROVIDER=openrouter          # atau gemini
SCAN_API_KEY=...                  # tidak pernah dicetak
SCAN_MODEL=...                    # id model vision
SCAN_FALLBACK_MODELS=...          # opsional, dipisah koma (OpenRouter)
```

```
python tools/catalog/eval_scan.py FOLDER_FOTO_UJI                    # mode identify (foto polos)
python tools/catalog/eval_scan.py yolo_out/<model>/som --mode som    # set-of-mark (foto dari notebook)
python tools/catalog/eval_scan.py tools/yolo/contoh_uji --dry-run    # tanpa API, untuk cek format / CI
```

- Prompt diambil langsung dari aplikasi (`setOfMarkPrompt` di `app/lib/services/set_of_mark.dart`; mode identify memakai
  `identifyPrompt(...)` bila sudah ada di `app/lib/services/`, selain itu prompt bawaan skrip). `--prompt-file` untuk
  `prompt_vN.txt`. SHA-1 prompt dicatat di hasil agar akurasi bisa dikaitkan ke versi prompt.
- Pemetaan label → `catalogId` memakai aturan `label_mapper.dart` lapis 1–3.
- Keluaran: `hasil_bahan.csv` (benar/terlewat/salah per bahan), `hasil_foto.csv` (per foto, termasuk kotak TP/FP/FN
  dan detik), `jawaban_mentah.jsonl`, `ringkasan.json`, plus ringkasan di layar (skenario 1, 1b, waktu).

## Tahap B — fine-tune YOLO11n (opsional)

Bagian "Tahap B" di notebook:

1. Kumpulkan ±50–100 foto per bahan di `dataset_bahan/mentah/` (sumber di Bagian 6.7). Sel B0 memastikan
   tidak ada foto uji yang ikut (cek hash SHA-1).
2. Sel B1: label awal otomatis dengan model tahap A → `pra_label/` (+ `classes.txt`); koreksi di Label Studio (lokal)
   atau Roboflow, ekspor format YOLO ke `images/` + `labels/`.
3. Sel B2: bagi train/val 80/20 dan tulis `bahan.yaml` (nama kelas = `catalogId`, urutan sama dengan `CLASSES`).
4. Sel B3: `yolo11n.pt`, 100 epoch, `imgsz=640`.
5. Sel B4: nilai pada foto uji yang **sama**, ekspor TFLite, bandingkan dengan tahap A di `docs/uji-yolo.md` §5.

Ultralytics berlisensi AGPL-3.0 (repo aplikasi ikut AGPL-3.0).
