# Laporan uji scan bahan — skenario 1, 1b, 1c

> Template. Isi bagian bertanda `…`. Rujukan: planning Bagian 6.1–6.3 dan 10.
> Uji kotak YOLO (ekspor, precision/recall) ada di [`uji-yolo.md`](uji-yolo.md); laporan ini menilai **hasil akhir scan**
> (nama bahan setelah pemetaan, jumlah, waktu) di aplikasi, dengan `tools/catalog/eval_scan.py` sebagai pembanding.

| | |
| --- | --- |
| Tanggal uji | … |
| Penguji | … (QA: ADY) |
| Versi APK / commit | … |
| Penyedia & model | `…` (OpenRouter / Gemini), cadangan: `…` |
| Versi prompt | sha1 `…` (dicetak `eval_scan.py`; sumber: `app/lib/services/set_of_mark.dart`) |
| Model YOLO | `…` (dari keputusan di `uji-yolo.md`) |
| HP uji | 1. … 2. … (kelas bawah) |
| Kondisi | cahaya siang dalam ruangan, foto dari atas ±30–40 cm |

## Persiapan data uji

Folder `SmartPantry/foto_uji/` di Drive tim (bukan di repo), sama untuk aplikasi, notebook YOLO, dan `eval_scan.py`:

```
foto_uji/
  labels.csv
  01_tomat.jpg … 20_jeruk_nipis.jpg      skenario 1 (1 bahan per foto)
  c01_campuran.jpg … c05_campuran.jpg    skenario 1b (3–5 bahan per foto)
```

`labels.csv` (contoh lengkap: `tools/yolo/contoh_uji/labels.csv`):

```
file,bahan_benar,kotak
01_tomat.jpg,tomat=3,
c01_campuran.jpg,tomat|wortel|bawang_merah,tomat:100 100 300 300|tomat:100 350 300 550|wortel:400 100 600 700|bawang_merah:650 650 900 900
```

- `bahan_benar`: `catalogId` dipisah `|`, boleh `=jumlah`. Jumlah otomatis dari banyaknya kotak bila kolom `kotak` diisi.
- `kotak`: satu kotak per buah/ikat, `catalogId:ymin xmin ymax xmax` skala 0–1000 (wajib untuk foto campuran).
- Foto uji **tidak boleh** dipakai untuk melatih YOLO (tahap B).

## Skenario 1 — 20 foto, 1 bahan per foto

**Target:** ≥ 16/20 benar **dan** rata-rata ≤ 10 dtk per scan (tekan foto → layar konfirmasi, dari log debug aplikasi).

| No | Foto | Bahan benar | Label model | Hasil pemetaan (`catalogId`) | Lapis (1–4 / offline) | Benar? | Detik (aplikasi) | Detik `eval_scan` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `01_tomat.jpg` | tomat | … | … | … | ✓ / ✗ | … | … |
| 2 | | | | | | | | |
| … | | | | | | | | |
| 20 | | | | | | | | |
| | | | | | | **…/20** | rata-rata **…** | rata-rata **…** |

Lapis pemetaan (Bagian 6.3): 1 = `catalog_id` dari model, 2 = nama/sinonim persis, 3 = fuzzy Jaro-Winkler ≥ 0,90,
4 = embedding, offline = label kasar YOLO. `eval_scan.py` menjalankan lapis 1–3 dengan aturan yang sama dengan
`label_mapper.dart`; label yang baru cocok di lapis 4 tercatat sebagai `tidak_dikenal` di `hasil_bahan.csv`.

Hasil: ☐ LULUS ☐ BELUM — catatan: …

## Skenario 1b — 5 foto campuran (3–5 bahan per foto)

**Target:** ≥ 80 % bahan per foto dikenali; kotak menutupi bahan yang benar.

| Foto | Bahan sebenarnya | Terdeteksi benar | Salah | Terlewat | Kotak tepat (IoU ≥ 0,5) | Jumlah buah terhitung benar | ≥ 80 %? | Detik |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `c01_campuran.jpg` | … | … | … | … | …/… | …/… | ya / tidak | … |
| `c02_campuran.jpg` | | | | | | | | |
| `c03_campuran.jpg` | | | | | | | | |
| `c04_campuran.jpg` | | | | | | | | |
| `c05_campuran.jpg` | | | | | | | | |
| **Total** | **…** | **…** | **…** | **…** | **…/…** | **…/…** | **…/5 foto** | |

- **Akurasi nama** (dari LLM + pemetaan): recall nama = benar ÷ bahan sebenarnya; precision nama = benar ÷ (benar + salah).
- **Kotak YOLO** dilaporkan terpisah: precision = TP ÷ (TP + FP), recall = TP ÷ (TP + FN), pencocokan satu-satu IoU ≥ 0,5
  (cara lengkap di [`uji-yolo.md` §2b](uji-yolo.md#cara-menghitung-precisionrecall-kotak-iou--05)).

| Ringkasan 1b | Nilai |
| --- | --- |
| Recall nama | … |
| Precision nama | … |
| Precision kotak YOLO | … |
| Recall kotak YOLO | … |
| Jumlah buah cocok | …/… |

Hasil: ☐ LULUS ☐ BELUM — catatan: …

## Skenario 1c — mode pesawat, foto 5 bahan

**Target:** kotak + label kasar YOLO tampil ≤ 2 dtk, bisa dikoreksi lalu disimpan, tanpa internet.

| HP | Foto | Waktu kotak tampil (dtk) | Kotak tampil | Label kasar benar | Koreksi manual berhasil | Tersimpan di Dapur | Rekaman layar |
| --- | --- | --- | --- | --- | --- | --- | --- |
| … | `c0…` | … | …/5 | …/5 | ya / tidak | ya / tidak | tautan Drive |

Hasil: ☐ LULUS ☐ BELUM — catatan: …

## Pembanding: `eval_scan.py`

Mengirim foto uji langsung ke penyedia AI dengan prompt yang sama dengan aplikasi, sehingga bisa diulang tiap 2 minggu
(model gratis sering berganti) dan untuk memilih model di `models.json` (langkah 05).

```
# key & model di .env root repo (JANGAN di-commit): SCAN_PROVIDER, SCAN_API_KEY, SCAN_MODEL, SCAN_FALLBACK_MODELS
python tools/catalog/eval_scan.py FOLDER_FOTO_UJI                       # identify: foto polos, LLM mencari sendiri
python tools/catalog/eval_scan.py "…/yolo_out/<model>/som" --mode som   # set-of-mark: foto bertanda dari notebook
python tools/catalog/eval_scan.py tools/yolo/contoh_uji --dry-run       # cek format tanpa API
```

Keluaran di `FOLDER/hasil_eval/<model>_<mode>_<waktu>/`: `hasil_bahan.csv`, `hasil_foto.csv`, `jawaban_mentah.jsonl`,
`ringkasan.json`. Waktu `eval_scan` hanya waktu respons API (tanpa kompres foto dan YOLO di HP).
Di mode `som` kotak yang dinilai adalah kotak YOLO (satu per buah). Di mode `identify` kotaknya dari LLM, satu per bahan
(sesuai `identifyPrompt`), sehingga kotak benar digabung per bahan menjadi kotak pembungkus sebelum dibandingkan.

| Model | Mode | Skenario 1 benar | Recall nama 1b | Precision nama 1b | Kotak P/R | Rata-rata dtk | Gagal / format salah |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `…` | som | …/20 | … | … | …/… | … | … |
| `…` | identify | …/20 | … | … | (kotak LLM) | … | … |
| `…` | som | …/20 | … | … | …/… | … | … |

Model terpilih untuk `models.json`: `visionPrimary = …`, `visionFallback = […]` — alasan: …

## Kesimpulan

| Skenario | Target | Hasil | Lulus? |
| --- | --- | --- | --- |
| 1 | ≥ 16/20 benar, ≤ 10 dtk | …/20, … dtk | ☐ |
| 1b | ≥ 80 % bahan per foto; kotak menutupi bahan benar | …/5 foto, kotak P … R … | ☐ |
| 1c | kotak + label kasar ≤ 2 dtk, offline, bisa dikoreksi & disimpan | … dtk | ☐ |

Masalah yang ditemukan (tautkan GitHub Issues): …
