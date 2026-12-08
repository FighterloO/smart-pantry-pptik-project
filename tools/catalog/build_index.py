"""Bangun data referensi SmartPantry (Bagian 6.6 planning).

Masukan  : tools/catalog/data/{catalog.csv, recipes.json, bumbu.json, prices.csv, models.json}
Keluaran : app/assets/data/{catalog,recipes,bumbu,prices,models}.json  (dibundel di APK)
           data/{prices,models}.json                            (diunduh app via tombol "Perbarui")

Pemakaian:
  python tools/catalog/build_index.py                 # validasi + tulis JSON tanpa embedding
  python tools/catalog/build_index.py --embed         # + embedding via API (butuh key di env)

Env untuk --embed (key milik developer sendiri, JANGAN di-commit; boleh taruh di file .env):
  EMBED_API_KEY   = key OpenRouter / Gemini
  EMBED_BASE_URL  = https://openrouter.ai/api/v1  (default)
  EMBED_MODEL     = id model embedding
  EMBED_DIM       = (opsional) potong vektor ke N dimensi bila model mendukung
Hanya memakai pustaka standar Python 3.10+.
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import math
import os
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = Path(__file__).resolve().parent / "data"
APP_ASSETS = ROOT / "app" / "assets" / "data"
PUBLIC_DATA = ROOT / "data"

VALID_UNITS = {
    "buah", "siung", "ikat", "batang", "butir", "potong", "papan", "gram", "kg",
    "sdt", "sdm", "ml", "liter", "bungkus", "lembar",
}


class ValidationError(Exception):
    pass


def load_env_file() -> None:
    env = ROOT / ".env"
    if not env.exists():
        return
    for line in env.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            os.environ.setdefault(k.strip(), v.strip())


def read_catalog() -> list[dict]:
    items, seen = [], set()
    with open(SRC / "catalog.csv", encoding="utf-8", newline="") as f:
        for n, row in enumerate(csv.DictReader(f), start=2):
            cid = row["id"].strip()
            if not cid or cid in seen:
                raise ValidationError(f"catalog.csv baris {n}: id kosong/duplikat '{cid}'")
            seen.add(cid)
            for col in ("default_unit", "market_unit"):
                if row[col] not in VALID_UNITS:
                    raise ValidationError(f"catalog.csv baris {n}: satuan '{row[col]}' tidak dikenal")
            items.append({
                "id": cid,
                "name": row["name"].strip(),
                "synonyms": [s.strip() for s in row["synonyms"].split("|") if s.strip()],
                "category": row["category"].strip(),
                "detectable": row["detectable"] == "1",
                "shelfDays": {"ruang": int(row["shelf_ruang"]), "kulkas": int(row["shelf_kulkas"])},
                "defaultUnit": row["default_unit"],
                "marketUnit": row["market_unit"],
                "minBuy": float(row["min_buy"]),
                "gramsPerUnit": float(row["grams_per_unit"]),
                "staple": row["staple"] == "1",
            })
    detectable = sum(1 for i in items if i["detectable"])
    if detectable != 20:
        print(f"PERINGATAN: bahan detectable = {detectable} (proposal: 20)", file=sys.stderr)
    return items


def read_recipes(catalog_ids: set[str]) -> list[dict]:
    data = json.loads((SRC / "recipes.json").read_text(encoding="utf-8"))
    recipes, seen = data["items"], set()
    for r in recipes:
        if r["id"] in seen:
            raise ValidationError(f"recipes.json: id duplikat '{r['id']}'")
        seen.add(r["id"])
        if not r.get("source"):
            raise ValidationError(f"recipes.json '{r['id']}': sumber wajib diisi")
        img = r.get("image")
        if img:
            if not img.get("credit") or not img.get("license"):
                raise ValidationError(f"recipes.json '{r['id']}': gambar wajib punya credit dan license")
            if not (APP_ASSETS.parent / "recipes" / img["file"]).exists():
                print(f"PERINGATAN: file gambar {img['file']} belum ada di app/assets/recipes/", file=sys.stderr)
        for ing in r["ingredients"]:
            if ing["catalogId"] not in catalog_ids:
                raise ValidationError(f"recipes.json '{r['id']}': bahan '{ing['catalogId']}' tidak ada di katalog")
            if ing["unit"] not in VALID_UNITS:
                raise ValidationError(f"recipes.json '{r['id']}': satuan '{ing['unit']}' tidak dikenal")
            if not ing["qty"] > 0:
                raise ValidationError(f"recipes.json '{r['id']}': qty '{ing['catalogId']}' harus > 0")
        if not r.get("title") or not r.get("ingredients") or not r.get("steps"):
            raise ValidationError(f"recipes.json '{r['id']}': judul, bahan, dan langkah wajib diisi")
        ids = [i["catalogId"] for i in r["ingredients"]]
        if len(ids) != len(set(ids)):
            raise ValidationError(f"recipes.json '{r['id']}': bahan yang sama ditulis dua kali")
    return recipes


def read_bumbu(catalog_ids: set[str], recipes: list[dict]) -> dict:
    data = json.loads((SRC / "bumbu.json").read_text(encoding="utf-8"))
    ids = set()
    for b in data["items"]:
        if b["id"] in ids:
            raise ValidationError(f"bumbu.json: id duplikat '{b['id']}'")
        ids.add(b["id"])
        if not b.get("name") or not b.get("paste") or not b.get("steps"):
            raise ValidationError(f"bumbu.json '{b['id']}': name, paste, dan steps wajib diisi")
        for cid in b["paste"]:
            if cid not in catalog_ids:
                raise ValidationError(f"bumbu.json '{b['id']}': bahan '{cid}' tidak ada di katalog")
    for r in recipes:
        if r.get("bumbu") and r["bumbu"] not in ids:
            raise ValidationError(f"recipes.json '{r['id']}': bumbu '{r['bumbu']}' tidak ada di bumbu.json")
    return {"items": data["items"]}


def read_prices(catalog: dict[str, dict]) -> dict:
    catalog_ids = set(catalog)
    items = {}
    with open(SRC / "prices.csv", encoding="utf-8", newline="") as f:
        for n, row in enumerate(csv.DictReader(f), start=2):
            cid = row["catalog_id"].strip()
            if cid not in catalog_ids:
                raise ValidationError(f"prices.csv baris {n}: '{cid}' tidak ada di katalog")
            if not row["source"].strip() or not row["date"].strip():
                raise ValidationError(f"prices.csv baris {n}: sumber dan tanggal wajib diisi")
            if cid in items:
                raise ValidationError(f"prices.csv baris {n}: '{cid}' muncul dua kali")
            if row["unit"].strip() != catalog[cid]["marketUnit"]:
                raise ValidationError(
                    f"prices.csv baris {n}: satuan '{row['unit']}' harus sama dengan satuan pasar "
                    f"'{catalog[cid]['marketUnit']}' di katalog")
            try:
                dt.date.fromisoformat(row["date"].strip())
                price = int(row["price"])
            except ValueError:
                raise ValidationError(f"prices.csv baris {n}: harga harus bilangan bulat dan tanggal YYYY-MM-DD")
            if price <= 0:
                raise ValidationError(f"prices.csv baris {n}: harga harus > 0")
            items[cid] = {
                "unit": row["unit"].strip(),
                "price": price,
                "source": row["source"].strip(),
                "date": row["date"].strip(),
            }
    missing = sorted(catalog_ids - items.keys())
    if missing:
        print(f"PERINGATAN: {len(missing)} bahan belum punya harga: {', '.join(missing)}", file=sys.stderr)
    # "built" = tanggal data harga terbaru (bukan tanggal build), supaya hasil build deterministik
    # dan CI bisa membandingkan aset tanpa gagal hanya karena hari berganti.
    latest = max((v["date"] for v in items.values()), default="")
    return {"region": "DKI Jakarta", "built": latest, "items": items}


def embed(texts: list[str]) -> tuple[list[list[float]], str]:
    key = os.environ.get("EMBED_API_KEY")
    model = os.environ.get("EMBED_MODEL")
    if not key or not model:
        raise SystemExit("Set EMBED_API_KEY dan EMBED_MODEL (lihat docstring).")
    base = os.environ.get("EMBED_BASE_URL", "https://openrouter.ai/api/v1").rstrip("/")
    dim = int(os.environ["EMBED_DIM"]) if os.environ.get("EMBED_DIM") else None
    out: list[list[float]] = []
    for i in range(0, len(texts), 32):
        body = {"model": model, "input": texts[i:i + 32]}
        if dim:
            body["dimensions"] = dim
        req = urllib.request.Request(
            f"{base}/embeddings",
            data=json.dumps(body).encode(),
            headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=60) as res:
            data = json.loads(res.read())
        out.extend(d["embedding"] for d in sorted(data["data"], key=lambda d: d["index"]))
    normed = []
    for v in out:
        v = v[:dim] if dim else v
        n = math.sqrt(sum(x * x for x in v)) or 1.0
        normed.append([round(x / n, 4) for x in v])
    return normed, model


def write(path: Path, obj: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"  tulis {path.relative_to(ROOT)} ({path.stat().st_size / 1024:.1f} KB)")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--embed", action="store_true", help="hitung embedding lewat API")
    args = ap.parse_args()
    load_env_file()

    try:
        catalog = read_catalog()
        ids = {c["id"] for c in catalog}
        recipes = read_recipes(ids)
        bumbu = read_bumbu(ids, recipes)
        prices = read_prices({c["id"]: c for c in catalog})
    except ValidationError as e:
        raise SystemExit(f"VALIDASI GAGAL: {e}")
    models = json.loads((SRC / "models.json").read_text(encoding="utf-8"))

    meta = {"embedModel": None, "dim": 0}
    if args.embed:
        names = {c["id"]: c["name"] for c in catalog}
        cat_txt = [f"{c['name']}; {', '.join(c['synonyms'])}; {c['category']}" for c in catalog]
        rec_txt = [f"{r['title']}; bahan: {', '.join(names[i['catalogId']] for i in r['ingredients'])}" for r in recipes]
        vecs, model = embed(cat_txt + rec_txt)
        for c, v in zip(catalog, vecs[:len(catalog)]):
            c["emb"] = v
        for r, v in zip(recipes, vecs[len(catalog):]):
            r["emb"] = v
        meta.update(embedModel=model, dim=len(vecs[0]))

    print("Validasi lulus. Menulis keluaran:")
    write(APP_ASSETS / "catalog.json", {"meta": meta, "items": catalog})
    write(APP_ASSETS / "recipes.json", {"meta": meta, "items": recipes})
    write(APP_ASSETS / "bumbu.json", bumbu)
    write(APP_ASSETS / "prices.json", prices)
    write(APP_ASSETS / "models.json", models)
    write(PUBLIC_DATA / "prices.json", prices)
    write(PUBLIC_DATA / "models.json", models)


if __name__ == "__main__":
    main()
