# Model YOLO di HP

Folder ini harus ada (terdaftar di `pubspec.yaml`), walau modelnya belum ada.

| File | Isi |
| --- | --- |
| `bahan_yolo.tflite` | Model deteksi hasil `tools/yolo/export_yolo.py` / `SmartPantry_YOLO.ipynb` (nama file **harus** persis ini) |
| `labels.json` | Indeks kelas -> `catalogId`, mis. `{"0": "tomat", "1": "cabai_merah"}` (urutan = `CLASSES`) |

- Tanpa `bahan_yolo.tflite`, aplikasi memakai `UnavailableDetector`: LLM mencari bahan sendiri (mode identify).
- `*.tflite` tidak di-commit (lihat `app/.gitignore`); file model disimpan di Google Drive tim.
  `labels.json` boleh di-commit (kecil).
- Hanya Android. iOS butuh `.mlpackage.zip` (belum didukung aplikasi).

Langkah lengkap: [`tools/yolo/README.md`](../../../tools/yolo/README.md) bagian "Memasang model ke aplikasi".
