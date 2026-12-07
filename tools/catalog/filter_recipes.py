"""Saring kandidat resep dari dataset Kaggle "Indonesian Food Recipes" (canggih).

Siapkan dulu (unduh manual dari Kaggle, perlu akun):
    tools/catalog/kaggle/dataset-ayam.csv
    tools/catalog/kaggle/dataset-tahu.csv
    tools/catalog/kaggle/dataset-tempe.csv
    tools/catalog/kaggle/dataset-telur.csv
    (nama file bebas, semua *.csv di folder itu dibaca; kolom: Title, Ingredients, Steps, Loves, URL)

Pemakaian:
    python tools/catalog/filter_recipes.py
    python tools/catalog/filter_recipes.py --min-match 0.8 --top 60

Keluaran: tools/catalog/kandidat_resep.csv  (untuk DIPILIH dan DITULIS ULANG oleh tim, bukan langsung dipakai)
  kolom: kategori, judul, loves, cocok_persen, bahan_cocok, bahan_tidak_dikenal, url

Aturan hak cipta: daftar bahan boleh dipakai; langkah memasak WAJIB ditulis ulang dan URL dicantumkan.
Folder kaggle/ dan kandidat_resep.csv tidak di-commit (lihat .gitignore).
Hanya memakai pustaka standar Python 3.10+.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CATALOG = HERE / "data" / "catalog.csv"
KAGGLE_DIR = HERE / "kaggle"
OUT = HERE / "kandidat_resep.csv"

# Baris bahan yang tidak dihitung (air, bumbu dapur pelengkap yang hampir selalu ada)
IGNORE = re.compile(
    r"\b(air|es batu|secukupnya|garam|gula|merica|lada|penyedap|kaldu bubuk|royco|masako|"
    r"minyak|micin|msg|kecap|saus|sambal botol|tepung|maizena|santan instan)\b"
)
NOISE = re.compile(r"[\d½¼¾/.,()\-]+|\b(buah|butir|siung|ikat|batang|lembar|sdm|sdt|gr|gram|kg|ons|ml|liter|"
                   r"potong|papan|bungkus|sachet|secukupnya|sesuai selera|iris|cincang|haluskan|geprek|"
                   r"kecil|besar|sedang|ukuran|biji|helai|ruas|cm|gelas|mangkuk|sejumput)\b")


def load_catalog() -> list[tuple[str, list[str]]]:
    rows = []
    with open(CATALOG, encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            names = [r["name"].lower()] + [s.strip().lower() for s in r["synonyms"].split("|") if s.strip()]
            # nama terpanjang dulu agar "cabai rawit" menang atas "cabai"
            rows.append((r["id"], sorted(names, key=len, reverse=True)))
    return rows


def split_ingredients(text: str) -> list[str]:
    parts = re.split(r"--|\n|;", text or "")
    return [p.strip().lower() for p in parts if p.strip()]


def match_line(line: str, catalog: list[tuple[str, list[str]]]) -> str | None:
    best: tuple[int, str] | None = None
    for cid, names in catalog:
        for n in names:
            if re.search(rf"\b{re.escape(n)}\b", line):
                if best is None or len(n) > best[0]:
                    best = (len(n), cid)
                break
    return best[1] if best else None


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-match", type=float, default=0.8, help="minimal porsi bahan yang dikenali katalog")
    ap.add_argument("--top", type=int, default=50, help="jumlah kandidat per kategori (file)")
    args = ap.parse_args()

    files = sorted(KAGGLE_DIR.glob("*.csv"))
    if not files:
        sys.exit(f"Tidak ada CSV di {KAGGLE_DIR}. Unduh dataset dari Kaggle dulu.")
    catalog = load_catalog()

    out_rows = []
    seen_titles: set[str] = set()
    for path in files:
        kategori = path.stem.replace("dataset-", "")
        cands = []
        with open(path, encoding="utf-8", newline="") as f:
            for r in csv.DictReader(f):
                title = (r.get("Title") or "").strip()
                key = re.sub(r"[^a-z ]", "", title.lower()).strip()
                if not title or key in seen_titles:
                    continue
                lines = [l for l in split_ingredients(r.get("Ingredients", "")) if not IGNORE.search(l)]
                if len(lines) < 2:
                    continue
                matched, unknown = [], []
                for l in lines:
                    cid = match_line(l, catalog)
                    if cid:
                        matched.append(cid)
                    else:
                        unknown.append(NOISE.sub(" ", l).strip() or l)
                ratio = len(matched) / len(lines)
                if ratio < args.min_match:
                    continue
                loves = int(re.sub(r"\D", "", r.get("Loves", "0") or "0") or 0)
                cands.append((loves, ratio, title, key, matched, unknown, r.get("URL", "")))
        cands.sort(key=lambda c: (c[1], c[0]), reverse=True)
        for loves, ratio, title, key, matched, unknown, url in cands[: args.top]:
            seen_titles.add(key)
            out_rows.append({
                "kategori": kategori,
                "judul": title,
                "loves": loves,
                "cocok_persen": round(ratio * 100),
                "bahan_cocok": " | ".join(dict.fromkeys(matched)),
                "bahan_tidak_dikenal": " | ".join(unknown),
                "url": url,
            })
        print(f"{path.name}: {len(cands)} lolos saring, diambil {min(len(cands), args.top)}")

    with open(OUT, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(out_rows[0].keys()) if out_rows else ["kategori"])
        w.writeheader()
        w.writerows(out_rows)
    print(f"Tulis {OUT.relative_to(HERE.parents[1])}: {len(out_rows)} kandidat")
    print("Langkah berikutnya: pilih resep, tulis ulang langkah, isi recipes.json (lihat Bagian 8 planning).")


if __name__ == "__main__":
    main()
