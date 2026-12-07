# Harga yang belum ada (perlu survei tim)

Diperiksa 7 Desember 2026. Dari 68 bahan di `catalog.csv`, 18 sudah punya harga bersumber di `prices.csv`.
50 bahan di bawah ini **tidak tersedia** di sumber resmi yang bisa diakses, jadi harganya dikosongkan
(tidak dikarang):

- **Info Pangan Jakarta** (`infopangan.jakarta.go.id`): hanya 45 komoditas publik. Tidak ada sayur daun, tahu,
  tempe, atau bumbu dapur selain bawang, cabai, dan garam.
- **PIHPS Nasional BI** (`bi.go.id/hargapangan`): hanya 10 kelompok komoditas strategis, dan semuanya sudah
  tercakup oleh Info Pangan Jakarta. Untuk daging ayam per kg dipakai PIHPS.
- **Panel Harga Bapanas**: tidak bisa diakses dari jaringan kami (koneksi habis waktu).
- **SP2KP Kemendag**: situsnya memakai reCAPTCHA, jadi tidak diambil otomatis.

## Cara mengisi

1. Survei 1 pasar tradisional di DKI Jakarta (planning Bagian 5, prioritas 4), atau cek ulang sumber resmi.
2. Tambah baris ke `prices.csv` dengan format `catalog_id,unit,price,source,date`.
   - `unit` **wajib sama** dengan kolom "Satuan pasar" di tabel bawah (dicek oleh `build_index.py`).
   - `source` contoh: `Survei tim di Pasar Minggu, Jakarta Selatan (nama surveyor)`.
   - `date` dalam format `YYYY-MM-DD`.
3. Jalankan `python tools/catalog/build_index.py`, commit `prices.csv` beserta `app/assets/data/` dan `data/`.

Kolom "Dipakai resep" = jumlah resep di `recipes.json` yang memakai bahan itu. Dahulukan baris di atas.

### Prioritas 1: bahan yang bisa dideteksi kamera (12)

| catalog_id | Bahan | Satuan pasar | Dipakai resep |
|---|---|---|---|
| tempe | Tempe | papan (±250 g) | 7 |
| kubis | Kubis | kg | 8 |
| wortel | Wortel | kg | 7 |
| tahu | Tahu | potong (±80 g) | 5 |
| jeruk_nipis | Jeruk nipis | kg | 5 |
| bawang_bombay | Bawang bombay | kg | 3 |
| sawi_hijau | Sawi hijau | ikat | 3 |
| mentimun | Mentimun | kg | 3 |
| bayam | Bayam | ikat | 2 |
| terong | Terong | kg | 2 |
| kangkung | Kangkung | ikat | 1 |
| buncis | Buncis | kg | 1 |

### Prioritas 2: bahan lain yang dipakai resep (29)

| catalog_id | Bahan | Satuan pasar | Dipakai resep | Catatan |
|---|---|---|---|---|
| daun_bawang | Daun bawang | ikat | 14 | |
| merica | Merica bubuk | bungkus | 13 | staple, catat isi bungkus |
| daun_salam | Daun salam | ikat | 10 | |
| kecap_manis | Kecap manis | bungkus | 9 | bumbu dasar (staple), catat isi bungkus |
| lengkuas | Lengkuas | kg | 8 | |
| ketumbar | Ketumbar bubuk | bungkus | 8 | staple, catat isi bungkus |
| kemiri | Kemiri | kg | 6 | |
| kunyit | Kunyit | kg | 6 | |
| saus_tiram | Saus tiram | bungkus | 6 | |
| jahe | Jahe | kg | 5 | |
| daun_jeruk | Daun jeruk | ikat | 5 | |
| gula_merah | Gula merah | kg | 5 | |
| seledri | Seledri | ikat | 4 | |
| serai | Serai | ikat | 4 | |
| tauge | Tauge | kg | 4 | |
| kacang_panjang | Kacang panjang | ikat | 4 | |
| asam_jawa | Asam jawa | bungkus | 3 | |
| santan | Santan kemasan | bungkus | 3 | ukuran 65 ml |
| kecap_asin | Kecap asin | bungkus | 2 | |
| kemangi | Kemangi | ikat | 2 | |
| terasi | Terasi | bungkus | 2 | |
| kacang_tanah | Kacang tanah | kg | 2 | |
| labu_siam | Labu siam | kg | 2 | |
| tepung_beras | Tepung beras | bungkus | 1 | ukuran 500 g |
| mi_instan | Mi instan | bungkus | 1 | |
| bihun | Bihun | bungkus | 1 | |
| jagung | Jagung manis | kg | 1 | |
| brokoli | Brokoli | kg | 1 | |
| udang | Udang | kg | 1 | |

### Prioritas 3: bahan katalog yang belum dipakai resep (9)

| catalog_id | Bahan | Satuan pasar |
|---|---|---|
| kaldu_bubuk | Kaldu bubuk | bungkus |
| saus_sambal | Saus sambal | bungkus |
| bawang_goreng | Bawang goreng | bungkus |
| cabai_hijau | Cabai hijau | kg |
| mi_telur | Mi telur | bungkus |
| sawi_putih | Sawi putih | kg |
| pakcoy | Pakcoy | ikat |
| jamur_tiram | Jamur tiram | kg |
| ikan_teri | Ikan teri | kg |

Catatan `cabai_hijau`: Info Pangan Jakarta punya komoditas "Cabe Rawit Ijo Besar", tetapi namanya tidak jelas
sama dengan cabai hijau besar, jadi tidak dipakai. Konfirmasi dulu sebelum memetakannya.

## Memperbarui 18 harga yang sudah ada

Snapshot mentah sumber disimpan di `tools/catalog/data/sumber/` sebagai bukti.

- Info Pangan Jakarta: `GET https://infopangan.jakarta.go.id/api2/v1/public/master-data/commodities`
  (opsional `?date=YYYY-MM-DD`). Harga yang tampil di situs adalah field `newest_price`
  (rata-rata pasar DKI pada `newest_price_date`).
- PIHPS BI: halaman Tabel Harga > Pasar Tradisional > Daerah, provinsi DKI Jakarta, komoditas
  "Daging Ayam Ras Segar".
