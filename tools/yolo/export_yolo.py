"""Uji coba YOLO open-vocabulary untuk SmartPantry (langkah 06 planning).

Versi lengkap (penilaian kotak, cek ekspor, foto set-of-mark, tahap B): SmartPantry_YOLO.ipynb.
CLASSES di bawah harus sama dengan CLASSES di notebook.

Jalankan di Google Colab (GPU tidak wajib untuk ekspor):
    !pip install -U ultralytics
    !python export_yolo.py --model yolov8s-worldv2.pt
    !python export_yolo.py --model yoloe-11s-seg.pt --yoloe

Keluaran:
    bahan_yolo.tflite  -> salin ke app/assets/models/
    labels.json        -> indeks kelas -> catalogId (salin ke app/assets/models/)

Catatan:
- Ekspor TFLite setelah set_classes BELUM terdokumentasi resmi; skrip ini justru untuk membuktikannya.
- Ultralytics berlisensi AGPL-3.0 (repo aplikasi ikut AGPL-3.0).
"""

from __future__ import annotations

import argparse
import json
import platform
from pathlib import Path

# Teks prompt (bahasa Inggris, lebih dikenal model) -> catalogId di catalog.csv
CLASSES: list[tuple[str, str]] = [
    ("tomato", "tomat"),
    ("red chili", "cabai_merah"),
    ("bird's eye chili", "cabai_rawit"),
    ("shallot", "bawang_merah"),
    ("garlic", "bawang_putih"),
    ("onion", "bawang_bombay"),
    ("potato", "kentang"),
    ("carrot", "wortel"),
    ("cabbage", "kubis"),
    ("mustard greens", "sawi_hijau"),
    ("water spinach", "kangkung"),
    ("spinach", "bayam"),
    ("eggplant", "terong"),
    ("cucumber", "mentimun"),
    ("green beans", "buncis"),
    ("egg", "telur_ayam"),
    ("tofu", "tahu"),
    ("tempeh", "tempe"),
    ("raw chicken", "daging_ayam"),
    ("lime", "jeruk_nipis"),
]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="yolov8s-worldv2.pt")
    ap.add_argument("--yoloe", action="store_true", help="pakai kelas YOLOE alih-alih YOLO-World")
    ap.add_argument("--imgsz", type=int, default=640)
    ap.add_argument("--test", type=Path, help="folder foto uji untuk dicoba setelah set_classes")
    args = ap.parse_args()

    names = [p for p, _ in CLASSES]
    if args.yoloe:
        from ultralytics import YOLOE

        model = YOLOE(args.model)
        model.set_classes(names, model.get_text_pe(names))
    else:
        from ultralytics import YOLO

        model = YOLO(args.model)
        model.set_classes(names)

    model.save("bahan_world.pt")

    if args.test:
        for r in model.predict(source=str(args.test), conf=0.25, save=True, imgsz=args.imgsz):
            found = [names[int(c)] for c in r.boxes.cls]
            print(f"{Path(r.path).name}: {found}")

    if platform.system() == "Windows":
        # Ultralytics >= 8.4.83 mengalihkan format='tflite' ke 'litert' (hanya Linux/macOS).
        # Ekspor saved_model (onnx2tf) jalan di Windows dan ikut menghasilkan *_float16.tflite (+ metadata).
        # tf_wrapper: kotak keluaran ternormalisasi 0-1 seperti ekspor tflite/litert (dibutuhkan YOLO('*.tflite')).
        from ultralytics.utils.export.tensorflow import tf_wrapper

        tf_wrapper(model.model)
        out = next(Path(model.export(format="saved_model", imgsz=args.imgsz)).glob("*_float16.tflite"))
    else:
        out = model.export(format="tflite", imgsz=args.imgsz)
    print("TFLite:", out)

    Path("labels.json").write_text(
        json.dumps({str(i): cid for i, (_, cid) in enumerate(CLASSES)}, indent=2),
        encoding="utf-8",
    )
    print("labels.json ditulis")


if __name__ == "__main__":
    main()
