# YOLO untuk SmartPantry

Peran YOLO: menemukan **di mana** bahan berada (kotak + jumlah) langsung di HP.
LLM menamai isi tiap kotak lewat set-of-mark. Lihat Bagian 6.0 dan 6.7 planning.

## Tahap A — uji coba open-vocabulary (minggu 3–4, IAY)

1. Buka Google Colab, unggah `export_yolo.py` dan folder foto uji.
2. `pip install -U ultralytics`
3. `python export_yolo.py --model yolov8s-worldv2.pt --test foto_uji/`
4. Ulangi dengan YOLOE: `python export_yolo.py --model yoloe-11s-seg.pt --yoloe --test foto_uji/`
5. Catat di `docs/uji-yolo.md`: ekspor TFLite berhasil/tidak, kotak tepat berapa persen,
   label kasar benar berapa persen, waktu per foto di HP, ukuran file.
6. Putuskan: lanjut tahap A, pindah ke tahap B, atau cadangan kotak dari LLM.

## Tahap B — fine-tune YOLO11n (opsional)

1. Kumpulkan ±50–100 foto per bahan (lihat sumber di Bagian 6.7). Data uji jangan ikut dilatih.
2. Label awal otomatis dengan model tahap A, koreksi di Label Studio (lokal) atau Roboflow.
3. Latih di Colab/Kaggle: `yolo detect train model=yolo11n.pt data=bahan.yaml epochs=100 imgsz=640`
4. Ekspor: `yolo export model=runs/detect/train/weights/best.pt format=tflite`
5. Bandingkan dengan tahap A memakai data uji yang sama.

Dataset foto disimpan di Google Drive tim, **bukan** di repo.
