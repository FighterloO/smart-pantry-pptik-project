"""Evaluasi akurasi scan SmartPantry terhadap foto uji (Bagian 6.6 & 10 planning).

Mengirim tiap foto di sebuah folder ke penyedia AI (OpenRouter / Gemini, format OpenAI
`chat/completions`) memakai prompt yang SAMA dengan aplikasi, memetakan jawaban ke katalog
dengan aturan yang sama dengan `label_mapper.dart` (lapis 1-3), lalu menulis CSV hasil
dan ringkasan akurasi untuk laporan (docs/uji-scan.md).

Pemakaian:
  python tools/catalog/eval_scan.py FOLDER_FOTO                  # mode identify (tanpa YOLO)
  python tools/catalog/eval_scan.py FOLDER_FOTO --mode som       # set-of-mark: foto bertanda
                                                                 # dari notebook + marks.json
  python tools/catalog/eval_scan.py FOLDER_FOTO --dry-run        # tanpa memanggil API (untuk CI)

Isi FOLDER_FOTO:
  labels.csv   kolom: file, bahan_benar, kotak (opsional)
                 file        : nama file foto (relatif ke folder)
                 bahan_benar : catalogId dipisah "|", boleh dengan jumlah: "tomat=3|wortel"
                 kotak       : kotak benar dipisah "|", tiap kotak "catalogId:ymin xmin ymax xmax"
                               skala 0-1000 (spasi, bukan koma, agar tak perlu tanda kutip)
               Baris yang kolom file-nya diawali "#" diabaikan.
  marks.json   (hanya --mode som) {"nama_file": [[ymin,xmin,ymax,xmax], ...]} skala 0-1000,
               urutan = nomor kotak 1..n. Notebook tools/yolo/SmartPantry_YOLO.ipynb menulis
               folder yolo_out/<model>/som/ berisi labels.csv, marks.json, dan foto yang SUDAH
               bertanda kotak bernomor (nama file sama). Bila ada subfolder marked/, foto
               bertanda diambil dari sana dan foto di folder utama dianggap foto polos.

Konfigurasi (env var atau file .env di root repo / folder kerja; JANGAN di-commit):
  SCAN_PROVIDER         openrouter (default) | gemini
  SCAN_API_KEY          key penyedia (atau OPENROUTER_API_KEY / GEMINI_API_KEY)
  SCAN_MODEL            id model vision (bisa ditimpa --model)
  SCAN_FALLBACK_MODELS  (opsional) id model cadangan dipisah koma (khusus OpenRouter)
  SCAN_BASE_URL         (opsional) timpa base URL penyedia
API key tidak pernah dicetak atau ditulis ke file hasil.

Keluaran (folder --out, default FOLDER_FOTO/hasil_eval/<model>_<waktu>/):
  hasil_bahan.csv      satu baris per bahan: benar / terlewat / salah (+ label, lapis, jumlah)
  hasil_foto.csv       satu baris per foto: ringkasan nama, kotak (IoU >= 0,5), waktu respons
  jawaban_mentah.jsonl jawaban teks model per foto (untuk audit)
  ringkasan.json       angka ringkasan (juga dicetak ke layar)

Hanya memakai pustaka standar Python 3.10+.
"""

from __future__ import annotations

import argparse
import base64
import csv
import datetime as dt
import hashlib
import json
import math
import os
import re
import socket
import statistics
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG_CSV = Path(__file__).resolve().parent / "data" / "catalog.csv"
SOM_DART = ROOT / "app" / "lib" / "services" / "set_of_mark.dart"
SERVICES_DIR = ROOT / "app" / "lib" / "services"

PROVIDERS = {
    "openrouter": "https://openrouter.ai/api/v1",
    "gemini": "https://generativelanguage.googleapis.com/v1beta/openai",
}
KEY_FALLBACK_ENV = {"openrouter": "OPENROUTER_API_KEY", "gemini": "GEMINI_API_KEY"}

IOU_THRESHOLD = 0.5
FUZZY_THRESHOLD = 0.90  # sama dengan LabelMapper.fuzzyThreshold
TARGET_SECONDS = 10.0
IMAGE_TYPES = {".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp"}

# Teks pengguna yang dikirim aplikasi (scan_pipeline.dart _askWithFallback; Bagian 6.1).
USER_TEXT_IDENTIFY = "Kenali semua bahan di foto."
USER_TEXT_SOM = "Sebutkan isi kotak 1 sampai {n}."

# Dipakai HANYA bila app/lib/services/*.dart belum punya `identifyPrompt(Iterable<String> ...)`.
# Salinan identifyPrompt di set_of_mark.dart (alur B); sumber Dart selalu diutamakan.
BUILTIN_IDENTIFY_PROMPT = """\
Kamu pengenal bahan makanan mentah.
Sebutkan SETIAP bahan makanan yang terlihat di foto beserta jumlahnya.
Pilih catalog_id HANYA dari daftar: {ids}.
Jika bukan bahan di daftar, isi catalog_id null dan tulis namanya di label.
Beri box [ymin,xmin,ymax,xmax] skala 0-1000 untuk tiap bahan (satu kotak meliputi semua buah bahan itu).
Jawab HANYA JSON:
{{"items":[{{"catalog_id":"tomat","label":"tomat","count":4,"unit":"buah","confidence":0.9,"box":[140,80,700,420]}}]}}
"""


class FatalError(Exception):
    """Kesalahan yang menghentikan seluruh evaluasi (mis. key tidak valid)."""


# --------------------------------------------------------------------------- katalog & pemetaan


@dataclass
class Catalog:
    ids: list[str]  # urutan seperti catalog.csv
    detectable: list[str]  # id yang dikirim ke model (detectable=1)
    by_name: dict[str, str]  # nama/sinonim ternormalisasi -> id


def load_catalog(path: Path = CATALOG_CSV) -> Catalog:
    ids: list[str] = []
    detectable: list[str] = []
    by_name: dict[str, str] = {}
    with path.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            cid = row["id"].strip()
            ids.append(cid)
            if row.get("detectable", "").strip() == "1":
                detectable.append(cid)
            names = [row.get("name", "")] + (row.get("synonyms") or "").split("|")
            for n in names:
                key = normalize(n)
                if key:
                    by_name.setdefault(key, cid)
    return Catalog(ids, detectable, by_name)


_NOISE = {"segar", "mentah", "tua", "muda", "besar", "kecil", "potong", "buah", "biji"}


def normalize(s: str) -> str:
    """Sama dengan LabelMapper.normalize di label_mapper.dart."""
    s = re.sub(r"[^a-z\s]", " ", s.lower())
    return " ".join(w for w in s.split() if w and w not in _NOISE)


def jaro_winkler(a: str, b: str) -> float:
    """Port langsung jaroWinkler() di label_mapper.dart agar skornya identik."""
    if a == b:
        return 1.0
    if not a or not b:
        return 0.0
    rng = max(0, max(len(a), len(b)) // 2 - 1)
    a_m = [False] * len(a)
    b_m = [False] * len(b)
    matches = 0
    for i in range(len(a)):
        lo = max(0, i - rng)
        hi = min(i + rng + 1, len(b))
        for j in range(lo, hi):
            if b_m[j] or a[i] != b[j]:
                continue
            a_m[i] = b_m[j] = True
            matches += 1
            break
    if matches == 0:
        return 0.0
    t = 0
    k = 0
    for i in range(len(a)):
        if not a_m[i]:
            continue
        while not b_m[k]:
            k += 1
        if a[i] != b[k]:
            t += 1
        k += 1
    m = float(matches)
    jaro = (m / len(a) + m / len(b) + (m - t / 2) / m) / 3
    prefix = 0
    for i in range(min(4, len(a), len(b))):
        if a[i] != b[i]:
            break
        prefix += 1
    return jaro + prefix * 0.1 * (1 - jaro)


def map_label(cat: Catalog, catalog_id: object, label: str) -> tuple[str | None, int, float]:
    """(catalogId | None, lapis, skor). Lapis: 1 id model, 2 nama persis, 3 fuzzy, 0 tidak cocok.

    Lapis 4 (embedding) tidak dijalankan di sini; label yang lolos ke lapis 4 tercatat lapis 0.
    """
    if isinstance(catalog_id, str) and catalog_id in cat.ids:
        return catalog_id, 1, 1.0
    n = normalize(label or "")
    if not n:
        return None, 0, 0.0
    if n in cat.by_name:
        return cat.by_name[n], 2, 1.0
    best_id, best = "", 0.0
    for name, cid in cat.by_name.items():
        s = jaro_winkler(n, name)
        if s > best:
            best, best_id = s, cid
    if best >= FUZZY_THRESHOLD:
        return best_id, 3, best
    return None, 0, best


# --------------------------------------------------------------------------- prompt


def extract_dart_prompt(path: Path, func: str, ids: list[str]) -> str | None:
    """Ambil isi `String <func>(Iterable<String> x) => '''...''';` dari file Dart."""
    if not path.is_file():
        return None
    src = path.read_text(encoding="utf-8")
    m = re.search(
        r"String\s+" + re.escape(func) + r"\s*\(\s*Iterable<String>\s+(\w+)\s*\)\s*=>\s*'''(.*?)'''",
        src,
        re.S,
    )
    if not m:
        return None
    param, body = m.group(1), m.group(2)
    # Dart membuang baris pertama string multi-baris bila hanya berisi spasi.
    body = re.sub(r"\A[ \t]*\r?\n", "", body)
    joined = ", ".join(ids)
    body = re.sub(r"\$\{\s*" + re.escape(param) + r"\.join\(\s*'([^']*)'\s*\)\s*\}",
                  lambda mm: mm.group(1).join(ids), body)
    body = body.replace("$" + param, joined)
    if re.search(r"(?<!\\)\$", body):
        raise SystemExit(f"Prompt di {path.name}:{func} memakai interpolasi yang belum didukung eval_scan.py")
    return body.replace("\\$", "$").replace("\r\n", "\n")


def resolve_prompt(mode: str, ids: list[str], prompt_file: Path | None) -> tuple[str, str]:
    """(prompt, sumber). Urutan: --prompt-file, sumber Dart aplikasi, cadangan bawaan."""
    if prompt_file:
        text = prompt_file.read_text(encoding="utf-8")
        text = text.replace("{catalog_ids}", ", ".join(ids))
        return text, str(prompt_file)
    if mode == "som":
        p = extract_dart_prompt(SOM_DART, "setOfMarkPrompt", ids)
        if p is None:
            raise SystemExit(f"setOfMarkPrompt tidak ditemukan di {SOM_DART}; pakai --prompt-file")
        return p, f"{SOM_DART.relative_to(ROOT).as_posix()}:setOfMarkPrompt"
    for dart in sorted(SERVICES_DIR.glob("*.dart")) if SERVICES_DIR.is_dir() else []:
        p = extract_dart_prompt(dart, "identifyPrompt", ids)
        if p is not None:
            return p, f"{dart.relative_to(ROOT).as_posix()}:identifyPrompt"
    return BUILTIN_IDENTIFY_PROMPT.format(ids=", ".join(ids)), "bawaan eval_scan.py (aplikasi belum punya identifyPrompt)"


# --------------------------------------------------------------------------- data uji


Box = list[float]  # [ymin, xmin, ymax, xmax] skala 0-1000


@dataclass
class Sample:
    file: str
    expected: dict[str, int | None]  # catalogId -> jumlah (None = tidak dicek)
    gt_boxes: list[tuple[str, Box]] = field(default_factory=list)


def parse_box(text: str) -> Box:
    v = [float(x) for x in re.split(r"[\s,;]+", text.strip()) if x]
    if len(v) != 4:
        raise ValueError(f"kotak harus 4 angka: {text!r}")
    if any(x < 0 or x > 1000 for x in v) or v[0] >= v[2] or v[1] >= v[3]:
        raise ValueError(f"kotak tidak valid (ymin<ymax, xmin<xmax, 0-1000): {text!r}")
    return v


def load_labels(folder: Path, cat: Catalog) -> list[Sample]:
    path = folder / "labels.csv"
    if not path.is_file():
        raise SystemExit(f"Tidak ada {path}")
    samples: list[Sample] = []
    errors: list[str] = []
    with path.open(encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        missing = {"file", "bahan_benar"} - set(reader.fieldnames or [])
        if missing:
            raise SystemExit(f"labels.csv kurang kolom: {', '.join(sorted(missing))}")
        for no, row in enumerate(reader, start=2):
            name = (row.get("file") or "").strip()
            if not name or name.startswith("#"):
                continue
            expected: dict[str, int | None] = {}
            for part in (row.get("bahan_benar") or "").split("|"):
                part = part.strip()
                if not part:
                    continue
                cid, _, qty = part.partition("=")
                cid = cid.strip()
                if cid not in cat.ids:
                    errors.append(f"baris {no}: catalogId tidak dikenal '{cid}'")
                    continue
                expected[cid] = int(qty) if qty.strip() else None
            boxes: list[tuple[str, Box]] = []
            for part in (row.get("kotak") or "").split("|"):
                if not part.strip():
                    continue
                cid, sep, coords = part.partition(":")
                cid = cid.strip()
                if not sep or cid not in cat.ids:
                    errors.append(f"baris {no}: kotak '{part}' harus 'catalogId:ymin xmin ymax xmax'")
                    continue
                try:
                    boxes.append((cid, parse_box(coords)))
                except ValueError as e:
                    errors.append(f"baris {no}: {e}")
                    continue
                expected.setdefault(cid, None)
            # Jumlah benar dari banyaknya kotak bila tidak ditulis eksplisit.
            for cid in expected:
                if expected[cid] is None and boxes:
                    expected[cid] = sum(1 for c, _ in boxes if c == cid) or None
            if not expected:
                errors.append(f"baris {no}: bahan_benar kosong")
            if not (folder / name).is_file():
                errors.append(f"baris {no}: file tidak ada: {name}")
            elif (folder / name).suffix.lower() not in IMAGE_TYPES:
                errors.append(f"baris {no}: jenis file tidak didukung: {name}")
            samples.append(Sample(name, expected, boxes))
    if errors:
        raise SystemExit("labels.csv tidak valid:\n  " + "\n  ".join(errors))
    if not samples:
        raise SystemExit("labels.csv tidak berisi foto")
    return samples


def load_marks(folder: Path, samples: list[Sample]) -> dict[str, list[Box]]:
    path = folder / "marks.json"
    if not path.is_file():
        raise SystemExit(f"--mode som butuh {path} (ditulis oleh notebook YOLO)")
    raw = json.loads(path.read_text(encoding="utf-8"))
    marks: dict[str, list[Box]] = {}
    for s in samples:
        if s.file not in raw:
            raise SystemExit(f"marks.json tidak memuat {s.file}")
        marks[s.file] = [parse_box(" ".join(str(x) for x in b)) for b in raw[s.file]]
    return marks


# --------------------------------------------------------------------------- metrik kotak


def iou(a: Box, b: Box) -> float:
    ih = max(0.0, min(a[2], b[2]) - max(a[0], b[0]))
    iw = max(0.0, min(a[3], b[3]) - max(a[1], b[1]))
    inter = ih * iw
    union = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return inter / union if union > 0 else 0.0


def match_boxes(pred: list[Box], gt: list[Box], thr: float = IOU_THRESHOLD) -> list[tuple[int, int, float]]:
    """Pencocokan rakus 1-1: pasangan IoU tertinggi dulu. Kembalikan (i_pred, i_gt, iou)."""
    pairs = sorted(
        ((iou(p, g), i, j) for i, p in enumerate(pred) for j, g in enumerate(gt)),
        reverse=True,
    )
    used_p: set[int] = set()
    used_g: set[int] = set()
    out = []
    for v, i, j in pairs:
        if v < thr:
            break
        if i in used_p or j in used_g:
            continue
        used_p.add(i)
        used_g.add(j)
        out.append((i, j, v))
    return out


# --------------------------------------------------------------------------- panggilan API


@dataclass
class Config:
    provider: str
    base_url: str
    api_key: str
    model: str
    fallback: list[str]
    timeout: float
    retries: int


def load_env_file(paths: list[Path]) -> None:
    """Baca KEY=VALUE sederhana dari .env tanpa menimpa env var yang sudah ada."""
    for p in paths:
        if not p.is_file():
            continue
        for line in p.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, _, v = line.partition("=")
            k = k.strip().removeprefix("export ").strip()
            v = v.strip().strip('"').strip("'")
            os.environ.setdefault(k, v)


def build_body(cfg_model: str, fallback: list[str], provider: str, system: str, user_text: str,
               image: bytes, mime: str) -> dict:
    """Sama dengan AiClient.ask() di ai_client.dart."""
    return {
        "model": cfg_model,
        **({"models": [cfg_model, *fallback]} if provider == "openrouter" and fallback else {}),
        "temperature": 0,
        "response_format": {"type": "json_object"},
        "messages": [
            {"role": "system", "content": system},
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": user_text},
                    {"type": "image_url",
                     "image_url": {"url": f"data:{mime};base64,{base64.b64encode(image).decode('ascii')}"}},
                ],
            },
        ],
    }


def call_api(cfg: Config, body: dict) -> tuple[str, str]:
    """Kirim permintaan; kembalikan (teks jawaban, model yang menjawab)."""
    data = json.dumps(body).encode("utf-8")
    headers = {
        "Authorization": f"Bearer {cfg.api_key}",
        "Content-Type": "application/json",
        "User-Agent": "SmartPantry-eval/1.0",
    }
    if cfg.provider == "openrouter":
        headers["X-Title"] = "SmartPantry"
    url = cfg.base_url.rstrip("/") + "/chat/completions"
    last = "tidak diketahui"
    for attempt in range(cfg.retries + 1):
        req = urllib.request.Request(url, data=data, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=cfg.timeout) as res:
                payload = json.loads(res.read().decode("utf-8"))
            if isinstance(payload, dict) and payload.get("error"):
                last = f"error penyedia: {str(payload['error'])[:200]}"
                continue
            choice = (payload.get("choices") or [{}])[0]
            content = (choice.get("message") or {}).get("content")
            if isinstance(content, list):  # sebagian penyedia mengirim potongan teks
                content = "".join(p.get("text", "") for p in content if isinstance(p, dict))
            if not isinstance(content, str) or not content.strip():
                last = "jawaban model kosong"
                continue
            return content, str(payload.get("model") or cfg.model)
        except urllib.error.HTTPError as e:
            # Jangan cetak header/permintaan: berisi API key.
            if e.code in (401, 403):
                raise FatalError(f"Kunci API ditolak ({e.code}). Periksa SCAN_API_KEY / SCAN_PROVIDER.")
            last = f"HTTP {e.code}"
            if e.code == 429 and attempt < cfg.retries:
                wait = float(e.headers.get("Retry-After") or 0) or 10.0 * (attempt + 1)
                print(f"    429 (kuota/batas laju), tunggu {wait:.0f} dtk...", file=sys.stderr)
                time.sleep(min(wait, 120))
                continue
            if e.code < 500 and e.code != 429:
                break
        except (TimeoutError, socket.timeout):
            last = "timeout"
        except urllib.error.URLError as e:
            last = f"koneksi gagal ({type(e.reason).__name__})"
        except (json.JSONDecodeError, UnicodeDecodeError):
            last = "jawaban HTTP bukan JSON"
    raise RuntimeError(last)


def extract_json(content: str) -> dict:
    """Sama dengan parseItems/parseMarks: ambil dari '{' pertama sampai '}' terakhir."""
    start, end = content.find("{"), content.rfind("}")
    if start < 0 or end <= start:
        raise ValueError("format jawaban model tidak dikenali")
    obj = json.loads(content[start:end + 1])
    if not isinstance(obj, dict):
        raise ValueError("jawaban bukan objek JSON")
    return obj


def dart_box(raw: object) -> Box | None:
    """Sama dengan DetectedItem._parseBox."""
    if not isinstance(raw, list) or len(raw) != 4:
        return None
    v = [round(x) if isinstance(x, (int, float)) and not isinstance(x, bool) else -1 for x in raw]
    if any(x < 0 or x > 1000 for x in v) or v[0] >= v[2] or v[1] >= v[3]:
        return None
    return [float(x) for x in v]


def num(x: object, default: float) -> float:
    return float(x) if isinstance(x, (int, float)) and not isinstance(x, bool) else default


# --------------------------------------------------------------------------- simulasi --dry-run


def simulate(mode: str, s: Sample, marks: list[Box] | None) -> str:
    """Jawaban 'sempurna' dari label benar, agar alur CSV/metrik teruji tanpa API."""
    if mode == "identify":
        items = []
        for cid, qty in s.expected.items():
            boxes = [b for c, b in s.gt_boxes if c == cid]
            box = ([min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes),
                    max(b[3] for b in boxes)] if boxes else None)
            items.append({"catalog_id": cid, "label": cid.replace("_", " "), "count": qty or 1,
                          "unit": "buah", "confidence": 0.9, "box": box})
        return json.dumps({"items": items})
    out = []
    names = list(s.expected)
    for i, b in enumerate(marks or [], start=1):
        best = max(((iou(b, g), c) for c, g in s.gt_boxes), default=(0.0, None))
        cid = best[1] if best[0] >= IOU_THRESHOLD else (names[(i - 1) % len(names)] if not s.gt_boxes else None)
        out.append({"id": i, "catalog_id": cid, "label": (cid or "tidak dikenal").replace("_", " "),
                    "confidence": 0.9})
    return json.dumps({"marks": out, "extra": []})


# --------------------------------------------------------------------------- penilaian satu foto


@dataclass
class Pred:
    catalog_id: str | None
    label: str
    layer: int
    count: float
    confidence: float
    box: Box | None


def parse_prediction(mode: str, obj: dict, cat: Catalog, marks: list[Box] | None) -> list[Pred]:
    preds: list[Pred] = []
    if mode == "identify":
        for it in obj.get("items") or []:
            if not isinstance(it, dict):
                continue
            label = str(it.get("label") or "").strip()
            if not label and it.get("catalog_id") is None:
                continue
            cid, layer, _ = map_label(cat, it.get("catalog_id"), label)
            preds.append(Pred(cid, label, layer, num(it.get("count"), 1),
                              min(max(num(it.get("confidence"), 0.5), 0), 1), dart_box(it.get("box"))))
        return preds
    n = len(marks or [])
    seen: set[int] = set()
    for m in obj.get("marks") or []:
        if not isinstance(m, dict):
            continue
        mid = m.get("id")
        if not isinstance(mid, (int, float)) or isinstance(mid, bool):
            continue
        mid = int(mid)
        if mid < 1 or mid > n or mid in seen:  # sama dengan parseMarks: di luar 1..n diabaikan
            continue
        seen.add(mid)
        label = str(m.get("label") or "").strip()
        cid, layer, _ = map_label(cat, m.get("catalog_id"), label)
        preds.append(Pred(cid, label, layer, 1, min(max(num(m.get("confidence"), 0.5), 0), 1), marks[mid - 1]))
    # Kotak YOLO yang tidak disebut LLM tetap ada (di aplikasi memakai label kasar YOLO).
    for i, b in enumerate(marks or [], start=1):
        if i not in seen:
            preds.append(Pred(None, "(tidak disebut)", 0, 1, 0.0, b))
    for it in obj.get("extra") or []:
        if not isinstance(it, dict):
            continue
        label = str(it.get("label") or "").strip()
        if not label and it.get("catalog_id") is None:
            continue
        cid, layer, _ = map_label(cat, it.get("catalog_id"), label)
        preds.append(Pred(cid, label, layer, num(it.get("count"), 1),
                          min(max(num(it.get("confidence"), 0.5), 0), 1), dart_box(it.get("box"))))
    return preds


def score_sample(s: Sample, preds: list[Pred], mode: str, marks: list[Box] | None) -> tuple[list[dict], dict]:
    rows: list[dict] = []
    by_id: dict[str, list[Pred]] = {}
    for p in preds:
        if p.catalog_id:
            by_id.setdefault(p.catalog_id, []).append(p)
    correct = 0
    count_ok = 0
    count_checked = 0
    for cid, qty in s.expected.items():
        hits = by_id.get(cid, [])
        got = sum(p.count for p in hits)
        ok_qty = None
        if qty is not None and hits:
            count_checked += 1
            ok_qty = abs(got - qty) < 1e-9
            count_ok += int(ok_qty)
        correct += int(bool(hits))
        rows.append({
            "status": "benar" if hits else "terlewat",
            "bahan_benar": cid,
            "catalog_id_hasil": cid if hits else "",
            "label_model": "; ".join(p.label for p in hits),
            "lapis": min((p.layer for p in hits), default=""),
            "jumlah_benar": "" if qty is None else qty,
            "jumlah_hasil": (f"{got:g}" if hits else ""),
            "jumlah_cocok": "" if ok_qty is None else ("ya" if ok_qty else "tidak"),
            "confidence": f"{max((p.confidence for p in hits), default=0):.2f}" if hits else "",
        })
    wrong_ids = [cid for cid in by_id if cid not in s.expected]
    for cid in wrong_ids:
        hits = by_id[cid]
        rows.append({"status": "salah", "bahan_benar": "", "catalog_id_hasil": cid,
                     "label_model": "; ".join(p.label for p in hits), "lapis": min(p.layer for p in hits),
                     "jumlah_benar": "", "jumlah_hasil": f"{sum(p.count for p in hits):g}", "jumlah_cocok": "",
                     "confidence": f"{max(p.confidence for p in hits):.2f}"})
    unknown = [p for p in preds if not p.catalog_id and p.label != "(tidak disebut)"]
    for p in unknown:
        rows.append({"status": "tidak_dikenal", "bahan_benar": "", "catalog_id_hasil": "",
                     "label_model": p.label, "lapis": 0, "jumlah_benar": "", "jumlah_hasil": f"{p.count:g}",
                     "jumlah_cocok": "", "confidence": f"{p.confidence:.2f}"})

    n = len(s.expected)
    summary = {
        "n_bahan": n, "benar": correct, "terlewat": n - correct, "salah": len(wrong_ids),
        "tidak_dikenal": len(unknown),
        "akurasi_foto": round(correct / n, 4) if n else 0.0,
        "lulus_80": "ya" if n and correct / n >= 0.8 else "tidak",
        "jumlah_cek": count_checked, "jumlah_cocok": count_ok,
        "kotak_benar": len(s.gt_boxes), "kotak_hasil": "", "tp": "", "fp": "", "fn": "", "tp_label": "",
    }
    if s.gt_boxes:
        if mode == "som":
            # Kotak YOLO (marks.json) satu per buah, dibandingkan dengan kotak benar per buah.
            label_of: list[str | None] = [None] * len(marks or [])
            for p in preds:
                for i, b in enumerate(marks or []):
                    if p.box is b and p.label != "(tidak disebut)":
                        label_of[i] = p.catalog_id
            pred_items = list(zip(label_of, marks or []))
            gt_items = s.gt_boxes
        else:
            # identifyPrompt meminta SATU kotak per bahan (meliputi semua buahnya), jadi kotak benar
            # digabung per catalogId menjadi kotak pembungkus sebelum dibandingkan.
            pred_items = [(p.catalog_id, p.box) for p in preds if p.box]
            merged: dict[str, Box] = {}
            for cid, b in s.gt_boxes:
                m = merged.get(cid)
                merged[cid] = b if m is None else [min(m[0], b[0]), min(m[1], b[1]), max(m[2], b[2]), max(m[3], b[3])]
            gt_items = list(merged.items())
        matched = match_boxes([b for _, b in pred_items], [b for _, b in gt_items])
        summary.update(kotak_benar=len(gt_items), kotak_hasil=len(pred_items), tp=len(matched),
                       fp=len(pred_items) - len(matched), fn=len(gt_items) - len(matched),
                       # kotak tepat DAN nama bahannya benar
                       tp_label=sum(1 for i, j, _ in matched if pred_items[i][0] == gt_items[j][0]))
    return rows, summary


# --------------------------------------------------------------------------- utama


def safe_name(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "-", s).strip("-")[:60] or "model"


def ratio(a: float, b: float) -> float | None:
    return round(a / b, 4) if b else None


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Evaluasi akurasi scan SmartPantry pada folder foto uji.")
    ap.add_argument("folder", type=Path, help="folder berisi foto + labels.csv (+ marks.json untuk som)")
    ap.add_argument("--mode", choices=["identify", "som"], default="identify",
                    help="identify = foto polos (tanpa YOLO); som = foto bertanda kotak bernomor")
    ap.add_argument("--model", help="id model (menimpa SCAN_MODEL)")
    ap.add_argument("--provider", choices=sorted(PROVIDERS), help="menimpa SCAN_PROVIDER")
    ap.add_argument("--prompt-file", type=Path,
                    help="pakai prompt dari file (mis. prompt_v3.txt); '{catalog_ids}' diganti daftar id")
    ap.add_argument("--user-text", help="timpa teks pengguna yang dikirim bersama foto")
    ap.add_argument("--env-file", type=Path, help="file .env tambahan")
    ap.add_argument("--out", type=Path, help="folder keluaran")
    ap.add_argument("--limit", type=int, help="hanya N foto pertama")
    ap.add_argument("--delay", type=float, default=4.0, help="jeda antar-permintaan, detik (tier gratis)")
    ap.add_argument("--timeout", type=float, default=30.0, help="batas waktu per permintaan, detik")
    ap.add_argument("--retries", type=int, default=1, help="percobaan ulang bila 429/5xx/timeout")
    ap.add_argument("--dry-run", action="store_true", help="jangan panggil API; pakai jawaban simulasi")
    args = ap.parse_args(argv)

    folder: Path = args.folder
    if not folder.is_dir():
        raise SystemExit(f"Folder tidak ada: {folder}")

    cat = load_catalog()
    samples = load_labels(folder, cat)
    if args.limit:
        samples = samples[: args.limit]
    marks = load_marks(folder, samples) if args.mode == "som" else {}
    prompt, prompt_src = resolve_prompt(args.mode, cat.detectable, args.prompt_file)
    prompt_sha = hashlib.sha1(prompt.encode("utf-8")).hexdigest()[:10]

    load_env_file([p for p in [args.env_file, ROOT / ".env", Path.cwd() / ".env"] if p])
    provider = (args.provider or os.environ.get("SCAN_PROVIDER") or "openrouter").lower()
    if provider not in PROVIDERS:
        raise SystemExit(f"SCAN_PROVIDER tidak dikenal: {provider}")
    model = args.model or os.environ.get("SCAN_MODEL", "")
    if args.dry_run:
        model = model or "dry-run"
        cfg = None
    else:
        key = os.environ.get("SCAN_API_KEY") or os.environ.get(KEY_FALLBACK_ENV[provider], "")
        if not key:
            raise SystemExit("API key belum diisi: set SCAN_API_KEY di env atau .env (jangan di-commit)")
        if not model:
            raise SystemExit("Model belum diisi: set SCAN_MODEL atau pakai --model")
        cfg = Config(provider, os.environ.get("SCAN_BASE_URL") or PROVIDERS[provider], key, model,
                     [m.strip() for m in os.environ.get("SCAN_FALLBACK_MODELS", "").split(",") if m.strip()],
                     args.timeout, max(0, args.retries))

    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    out: Path = args.out or folder / "hasil_eval" / f"{safe_name(model)}_{args.mode}_{stamp}"
    out.mkdir(parents=True, exist_ok=True)

    print(f"Foto     : {len(samples)} dari {folder}")
    print(f"Mode     : {args.mode}{' (DRY-RUN, tanpa API)' if args.dry_run else ''}")
    print(f"Penyedia : {provider}  model: {model}")
    print(f"Prompt   : {prompt_src}  sha1:{prompt_sha}")
    print(f"Keluaran : {out}")

    bahan_rows: list[dict] = []
    foto_rows: list[dict] = []
    raw_log = (out / "jawaban_mentah.jsonl").open("w", encoding="utf-8")
    try:
        for idx, s in enumerate(samples, start=1):
            img_path = folder / s.file
            som_marks = marks.get(s.file) if args.mode == "som" else None
            if args.mode == "som" and (folder / "marked" / s.file).is_file():
                img_path = folder / "marked" / s.file  # foto yang sudah diberi kotak bernomor
            image = img_path.read_bytes()
            mime = IMAGE_TYPES[img_path.suffix.lower()]
            user_text = args.user_text or (
                USER_TEXT_SOM.format(n=len(som_marks or [])) if args.mode == "som" else USER_TEXT_IDENTIFY)
            body = build_body(model, cfg.fallback if cfg else [], provider, prompt, user_text, image, mime)
            size_kb = len(json.dumps(body)) / 1024

            status, error, answered_by, content = "ok", "", model, ""
            t0 = time.perf_counter()
            try:
                if args.dry_run:
                    content = simulate(args.mode, s, som_marks)
                else:
                    content, answered_by = call_api(cfg, body)
            except FatalError as e:
                raise SystemExit(str(e))
            except RuntimeError as e:
                status, error = "gagal", str(e)
            seconds = time.perf_counter() - t0

            preds: list[Pred] = []
            if status == "ok":
                try:
                    preds = parse_prediction(args.mode, extract_json(content), cat, som_marks)
                except (ValueError, json.JSONDecodeError) as e:
                    status, error = "format", str(e)[:120]
            raw_log.write(json.dumps({"file": s.file, "status": status, "error": error,
                                      "model": answered_by, "detik": round(seconds, 3), "jawaban": content},
                                     ensure_ascii=False) + "\n")

            rows, summ = score_sample(s, preds, args.mode, som_marks)
            for r in rows:
                bahan_rows.append({"file": s.file, **r, "detik": f"{seconds:.2f}"})
            foto_rows.append({"file": s.file, "status": status, "error": error, **summ,
                              "detik": f"{seconds:.2f}", "permintaan_kb": f"{size_kb:.0f}",
                              "model": answered_by, "mode": args.mode, "prompt_sha1": prompt_sha})
            print(f"[{idx}/{len(samples)}] {s.file}: {summ['benar']}/{summ['n_bahan']} benar, "
                  f"{summ['salah']} salah, {seconds:.1f} dtk{'' if status == 'ok' else ' - ' + status + ': ' + error}")
            if not args.dry_run and idx < len(samples):
                time.sleep(max(0.0, args.delay))
    finally:
        raw_log.close()

    bahan_fields = ["file", "status", "bahan_benar", "catalog_id_hasil", "label_model", "lapis",
                    "jumlah_benar", "jumlah_hasil", "jumlah_cocok", "confidence", "detik"]
    with (out / "hasil_bahan.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=bahan_fields)
        w.writeheader()
        w.writerows(bahan_rows)
    with (out / "hasil_foto.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(foto_rows[0]))
        w.writeheader()
        w.writerows(foto_rows)

    summary = summarize(foto_rows, args, provider, model, prompt_src, prompt_sha)
    (out / "ringkasan.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    print_summary(summary)
    return 0


def summarize(foto: list[dict], args: argparse.Namespace, provider: str, model: str,
              prompt_src: str, prompt_sha: str) -> dict:
    ok = [r for r in foto if r["status"] == "ok"]
    times = [float(r["detik"]) for r in ok]
    single = [r for r in foto if r["n_bahan"] == 1]
    multi = [r for r in foto if r["n_bahan"] > 1]
    n_bahan = sum(r["n_bahan"] for r in foto)
    benar = sum(r["benar"] for r in foto)
    salah = sum(r["salah"] for r in foto)
    boxed = [r for r in foto if r["kotak_benar"]]
    tp = sum(int(r["tp"] or 0) for r in boxed)
    fp = sum(int(r["fp"] or 0) for r in boxed)
    fn = sum(int(r["fn"] or 0) for r in boxed)
    return {
        "waktu": dt.datetime.now().isoformat(timespec="seconds"),
        "dry_run": args.dry_run, "mode": args.mode, "penyedia": provider, "model": model,
        "prompt": prompt_src, "prompt_sha1": prompt_sha,
        "foto": len(foto), "foto_gagal": len(foto) - len(ok),
        # Skenario 1: foto 1 bahan
        "skenario1_foto": len(single), "skenario1_benar": sum(r["benar"] for r in single),
        "skenario1_akurasi": ratio(sum(r["benar"] for r in single), len(single)),
        "skenario1_lulus": (sum(r["benar"] for r in single) >= math.ceil(0.8 * len(single))) if single else None,
        # Skenario 1b: foto campuran
        "skenario1b_foto": len(multi),
        "skenario1b_foto_lulus_80": sum(1 for r in multi if r["lulus_80"] == "ya"),
        "bahan_total": n_bahan, "bahan_benar": benar, "bahan_salah": salah,
        "recall_nama": ratio(benar, n_bahan), "precision_nama": ratio(benar, benar + salah),
        "jumlah_cek": sum(r["jumlah_cek"] for r in foto), "jumlah_cocok": sum(r["jumlah_cocok"] for r in foto),
        "kotak_tp": tp, "kotak_fp": fp, "kotak_fn": fn,
        "kotak_precision": ratio(tp, tp + fp), "kotak_recall": ratio(tp, tp + fn),
        "kotak_sumber": "YOLO (marks.json)" if args.mode == "som" else "LLM",
        "detik_rata2": round(statistics.mean(times), 2) if times else None,
        "detik_median": round(statistics.median(times), 2) if times else None,
        "detik_maks": round(max(times), 2) if times else None,
        "foto_maks_10_dtk": sum(1 for t in times if t <= TARGET_SECONDS),
    }


def pct(v: float | None) -> str:
    return "-" if v is None else f"{v * 100:.1f}%"


def print_summary(s: dict) -> None:
    print("\n=== Ringkasan" + (" (DRY-RUN: angka simulasi, bukan hasil model)" if s["dry_run"] else "") + " ===")
    print(f"Foto: {s['foto']} (gagal {s['foto_gagal']})  model: {s['model']}  prompt sha1: {s['prompt_sha1']}")
    if s["skenario1_foto"]:
        print(f"Skenario 1  : {s['skenario1_benar']}/{s['skenario1_foto']} benar ({pct(s['skenario1_akurasi'])})"
              f" -> {'LULUS' if s['skenario1_lulus'] else 'BELUM'} (target >= 80%)")
    if s["skenario1b_foto"]:
        print(f"Skenario 1b : {s['skenario1b_foto_lulus_80']}/{s['skenario1b_foto']} foto >= 80% bahan dikenali")
    print(f"Nama bahan  : recall {pct(s['recall_nama'])}  precision {pct(s['precision_nama'])}"
          f"  ({s['bahan_benar']}/{s['bahan_total']} benar, {s['bahan_salah']} salah)")
    if s["jumlah_cek"]:
        print(f"Jumlah buah : {s['jumlah_cocok']}/{s['jumlah_cek']} cocok")
    if s["kotak_tp"] + s["kotak_fp"] + s["kotak_fn"]:
        print(f"Kotak ({s['kotak_sumber']}, IoU >= {IOU_THRESHOLD}): precision {pct(s['kotak_precision'])}"
              f"  recall {pct(s['kotak_recall'])}  (TP {s['kotak_tp']}, FP {s['kotak_fp']}, FN {s['kotak_fn']})")
    if s["detik_rata2"] is not None:
        print(f"Waktu respons: rata-rata {s['detik_rata2']} dtk, median {s['detik_median']}, maks {s['detik_maks']}"
              f"; {s['foto_maks_10_dtk']} foto <= {TARGET_SECONDS:g} dtk")


if __name__ == "__main__":
    sys.exit(main())
