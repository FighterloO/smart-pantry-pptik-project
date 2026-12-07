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
