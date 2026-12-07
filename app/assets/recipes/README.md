# Foto resep

Satu foto masakan jadi per resep, nama file `<id-resep>.webp` (sisi terpanjang 480 px, ±40–60 KB).

Urutan sumber (lihat Bagian 6.8 planning):
1. Foto sendiri saat mengecek resep.
2. Wikimedia Commons (CC BY / CC BY-SA, wajib kredit).
3. Openverse, Unsplash, Pexels.
4. Ilustrasi (diberi label "ilustrasi").

Jangan memakai foto dari Cookpad atau situs resep lain.
Kredit dicatat di `tools/catalog/data/recipes.json` pada field `image`:

```json
"image": { "file": "sayur_sop.webp", "credit": "Nama Pembuat", "license": "CC BY-SA 4.0", "url": "https://..." }
```
