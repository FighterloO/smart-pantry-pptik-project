# Laporan uji coba YOLO — tahap A (langkah 06, minggu 3–4)

> Template. Isi bagian bertanda `…`. Hasil mentah ada di Google Drive tim (`SmartPantry/yolo_out/`),
> **bukan** di repo. Rujukan: planning Bagian 6.0, 6.7, 10 dan tabel risiko (baris "Ekspor YOLO").

| | |
| --- | --- |
| Tanggal uji | … |
| Penguji | … (PIC: IAY, MB) |
| Notebook | `tools/yolo/SmartPantry_YOLO.ipynb` (commit `…`) |
| Versi ultralytics | … (dicetak di sel 0 notebook) |
| `IMGSZ` / `CONF` | 640 / 0,25 (ubah di sel 1 bila perlu, catat di sini) |
| Data uji | 20 foto 1 bahan + 5 foto campuran 3–5 bahan, folder `SmartPantry/foto_uji/` |
| HP uji | 1. … (kelas menengah) 2. … (kelas bawah) |

Pertanyaan yang dijawab:

1. Apakah model open-vocabulary dengan 20 kelas (`set_classes`) **bisa diekspor ke TFLite** dan nama kelasnya ikut terbawa?
2. Seberapa **tepat kotaknya** (precision/recall IoU ≥ 0,5) dan seberapa sering **label kasar** YOLO benar?
3. Berapa **ukuran** dan **waktu inferensi** di HP?

## 1. Ekspor TFLite

Diisi dari sel 5–6 notebook (`ringkasan_tahap_a.md` / `.json`).

| Model | `set_classes` OK? | Ekspor TFLite | Waktu ekspor (dtk) | File & ukuran (MB) | Kelas terbawa? | Selisih kotak .tflite vs .pt | Catatan / pesan galat |
| --- | --- | --- | --- | --- | --- | --- | --- |
| YOLO-World v2 (`yolov8s-worldv2.pt`) | ya / tidak | berhasil / gagal | … | float32: … · float16: … | ya / tidak | … | … |
| YOLOE (`yoloe-11s-seg.pt`) | ya / tidak | berhasil / gagal | … | float32: … · float16: … | ya / tidak | … | … |
| (opsional) YOLO-World v2 m | … | … | … | … | … | … | … |

"Kelas terbawa" = nama kelas di `.tflite` sama persis dengan 20 teks `CLASSES` (kolom `kelas_terbawa` di notebook).
Bila **tidak**, model hasil ekspor kembali ke kosakata bawaan dan tidak bisa dipakai di HP walau ekspornya "berhasil".

## 2. Kotak & label kasar (foto uji yang sama untuk semua model)

### 2a. Skenario 1 — 20 foto 1 bahan: label kasar YOLO

Label kasar = kelas kotak dengan skor tertinggi. Dipakai di HP saat offline (skenario 1c) dan bila LLM tidak menyebut nomor kotak.

| No | Foto | Bahan benar | YOLO-World: label top-1 | Benar? | YOLOE: label top-1 | Benar? |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `01_….jpg` | tomat | … | ✓ / ✗ | … | ✓ / ✗ |
| … | | | | | | |
| 20 | | | | | | |
| | | **Total benar** | | **…/20** | | **…/20** |

### 2b. Skenario 1b — 5 foto campuran: kotak (IoU ≥ 0,5)

Isi dari `deteksi_<model>.csv` (kolom `kotak_benar`, `n_kotak`, `tp`, `fp`, `fn`, `tp_kelas`, `jumlah_cocok`).

| Foto | Bahan sebenarnya | Kotak benar (GT) | Model | Kotak YOLO | TP | FP | FN | Kotak tepat + label kasar benar | Jumlah buah cocok |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `c01_….jpg` | tomat×2, wortel, … | … | YOLO-World | … | … | … | … | … | …/… |
| `c01_….jpg` | | | YOLOE | … | … | … | … | … | …/… |
| … | | | | | | | | | |
| **Total** | | **…** | YOLO-World | **…** | **…** | **…** | **…** | **…** | **…/…** |
| **Total** | | **…** | YOLOE | **…** | **…** | **…** | **…** | **…** | **…/…** |

| Model | Precision kotak | Recall kotak | Precision kotak (.tflite) | Recall kotak (.tflite) |
| --- | --- | --- | --- | --- |
| YOLO-World v2 | … | … | … | … |
| YOLOE | … | … | … | … |

### Cara menghitung precision/recall kotak (IoU ≥ 0,5)

Sama di notebook dan `tools/catalog/eval_scan.py`:

1. Kotak benar (*ground truth*, GT) ditulis di kolom `kotak` `labels.csv`: satu kotak per buah/ikat, format
   `catalogId:ymin xmin ymax xmax` skala 0–1000.
2. IoU dua kotak = luas irisan ÷ luas gabungan.
3. Pencocokan **satu-satu, rakus**: semua pasangan (kotak YOLO, kotak GT) diurutkan dari IoU terbesar; pasangan diambil
   bila IoU ≥ 0,5 dan kedua kotak belum terpakai.
4. **TP** = kotak YOLO yang mendapat pasangan; **FP** = kotak YOLO tanpa pasangan (salah/ganda);
   **FN** = kotak GT tanpa pasangan (terlewat).
5. Dijumlahkan untuk 5 foto campuran, lalu:
   - **Precision** = TP ÷ (TP + FP) — dari semua kotak YOLO, berapa yang tepat.
   - **Recall** = TP ÷ (TP + FN) — dari semua bahan sebenarnya, berapa yang terkotak.
6. Pencocokan ini **mengabaikan nama kelas** (akurasi kotak dilaporkan terpisah dari akurasi nama, sesuai Bagian 10).
   Kolom `tp_kelas` menghitung TP yang label kasarnya juga benar.

Contoh: GT 18 kotak, YOLO 20 kotak, 15 pasangan IoU ≥ 0,5 → TP 15, FP 5, FN 3 → precision 15/20 = 75 %, recall 15/18 = 83 %.

## 3. Di HP (setelah `.tflite` dipasang oleh alur B) — skenario 1c

| HP | Model | Ukuran APK bertambah (MB) | Waktu kotak tampil (dtk, median 5×) | Mode pesawat: kotak + label kasar tampil? | Bisa dikoreksi & disimpan? | Rekaman layar |
| --- | --- | --- | --- | --- | --- | --- |
| … | … | … | … (target ≤ 1 dtk, maks 2) | ya / tidak | ya / tidak | tautan Drive |

## 4. Keputusan go/no-go tahap A

Centang yang terpenuhi untuk model terbaik:

| # | Kriteria | Ambang | Hasil | Lulus? |
| --- | --- | --- | --- | --- |
| A1 | Ekspor TFLite berhasil **dan** kelas terbawa | wajib | … | ☐ |
| A2 | `.tflite` berjalan di HP lewat `ultralytics_yolo` | wajib | … | ☐ |
| A3 | Recall kotak 5 foto campuran (IoU ≥ 0,5) | ≥ 0,70 | … | ☐ |
| A4 | Precision kotak 5 foto campuran | ≥ 0,60 | … | ☐ |
| A5 | Waktu kotak tampil di HP kelas bawah | ≤ 2 dtk (target 1 dtk) | … | ☐ |
| A6 | Ukuran file `.tflite` | ≤ 30 MB | … | ☐ |
| A7 | Label kasar top-1 benar (20 foto 1 bahan) | dicatat; ≥ 10/20 baik untuk mode offline | … | ☐ |

Ambang A3–A7 adalah usulan tim agar keputusan bisa diulang; ubah di sini bila disepakati lain.
Target akhir **nama** bahan (≥ 16/20, skenario 1) diukur di [`uji-scan.md`](uji-scan.md) karena nama berasal dari LLM.

**Keputusan** (pilih satu, tulis alasan dan tanggal):

- ☐ **GO tahap A** — A1–A6 lulus. Pakai `…` (`bahan_yolo.tflite` + `labels.json`) di aplikasi.
- ☐ **Tahap B** — A1 dan A2 lulus tetapi A3/A4/A7 kurang: fine-tune YOLO11n (bagian Tahap B notebook), bandingkan
  dengan data uji yang sama, isi tabel di bawah.
- ☐ **Cadangan** — A1 atau A2 gagal untuk semua model dan tahap B tidak sempat: kotak dari LLM
  (mode identify, `box` di jawaban model), YOLO dimatikan.

Alasan: …

## 5. (Opsional) Tahap B — perbandingan

| Model | Foto latih (train/val) | Epoch | mAP50 val | Precision kotak uji | Recall kotak uji | Label top-1 benar | Ukuran .tflite (MB) | Waktu di HP (dtk) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Tahap A terbaik: … | – | – | – | … | … | …/20 | … | … |
| YOLO11n fine-tune | …/… | … | … | … | … | …/20 | … | … |

Foto uji tidak ikut dilatih (dicek otomatis di sel B0 notebook dengan hash SHA-1).
