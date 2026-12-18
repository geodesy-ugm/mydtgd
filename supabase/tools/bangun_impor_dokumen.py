#!/usr/bin/env python3
"""Bangun SQL impor Dokumen Geodesi dari spreadsheet "Database Dokumen & Panduan Geodesi".

Masukan (ekspor nilai sheet sebagai JSON array-of-rows, baris pertama = header):
  tools/data/dokumen_daftar.json   ← tab Daftar_Dokumen
  tools/data/dokumen_riwayat.json  ← tab Log_Riwayat_Versi
Keluaran: migrations/20261122000600_impor_dokumen.sql (+ ringkasan di stdout)

Aturan:
  * Baris ber-ID → dokumen.dokumen (kode lama dipertahankan). ID_File_Drive berawalan http → url, selain itu → drive_id.
  * Tanggal sheet D/M/YYYY (locale Indonesia). Log_Versi "Versi Terbaru" (isian bawaan) → kosong.
  * Baris TANPA ID (disembunyikan sistem lama: GAS doGet melewati baris tanpa ID) dicocokkan ke dokumen
    berkategori sama dengan deskripsi sama → dijadikan riwayat versi dokumen tersebut. Yang tidak cocok dilaporkan.
  * Tab Log_Riwayat_Versi → dokumen.riwayat_versi.
  * Aman dijalankan ulang: dokumen ON CONFLICT (kode) DO NOTHING (tidak menimpa suntingan di aplikasi),
    riwayat hanya ditambahkan bila belum ada (dokumen, versi, berkas sama).
Data ini tidak berisi data pribadi (hanya katalog dokumen), jadi boleh berada di folder migrations.
"""
import json, os, re, sys
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "migrations", "20261122000600_impor_dokumen.sql")
KAT = {"panduan": "panduan", "jaminan mutu": "jaminan_mutu", "peraturan": "peraturan", "link": "link"}
DRIVE = re.compile(r"^[A-Za-z0-9_-]{25,200}$")


def baca(nama):
    with open(os.path.join(HERE, "data", nama), encoding="utf-8") as f:
        rows = json.load(f)
    head = [h.strip() for h in rows[0]]
    return [dict(zip(head, [str(c).strip() for c in r] + [""] * (len(head) - len(r)))) for r in rows[1:]]


def tgl(s):
    m = re.match(r"^(\d{1,2})/(\d{1,2})/(\d{4})$", s or "")
    if not m: return None
    return date(int(m[3]), int(m[2]), int(m[1])).isoformat()


def q(v):
    if v is None or v == "": return "null"
    return "'" + str(v).replace("'", "''") + "'"


def arr(tags):
    t = sorted({x.lstrip("#").lower() for x in re.split(r"[\s,;]+", tags or "") if x.strip("#")})
    return "array[" + ", ".join(q(x) for x in t) + "]::text[]" if t else "'{}'::text[]"


def sumber(v):
    v = (v or "").strip()
    if v.startswith("https://"): return None, v
    if DRIVE.match(v): return v, None
    raise ValueError("sumber tidak dikenal: " + v)


def main():
    daftar, riwayat = baca("dokumen_daftar.json"), baca("dokumen_riwayat.json")
    dok, tanpa_id, masalah = [], [], []
    for r in daftar:
        if not r.get("Judul"): continue
        kat = KAT.get(r["Kategori"].lower())
        if not kat:
            masalah.append(f"kategori tidak dikenal: {r['Kategori']} ({r['Judul']})"); continue
        (tanpa_id if not r["ID_Dokumen"] else dok).append({**r, "_kat": kat})

    lines = ["-- MyDTGD v2.0 — Dokumen Geodesi · impor dari spreadsheet (dibuat otomatis oleh tools/bangun_impor_dokumen.py)",
             "-- Jalankan SETELAH 20261122000500_dokumen.sql. Aman dijalankan ulang: dokumen yang sudah ada tidak ditimpa.",
             "begin;", ""]
    for r in dok:
        d, u = sumber(r["ID_File_Drive"])
        th = r["ID_Thumbnail"] if DRIVE.match(r["ID_Thumbnail"] or "") else d
        log = None if r["Log_Versi"].lower() == "versi terbaru" else r["Log_Versi"]
        lines.append("insert into dokumen.dokumen (kode, kategori, judul, deskripsi, versi, drive_id, url, thumbnail_id, tanggal_update, tag, catatan_versi) values ("
                     + ", ".join([q(r["ID_Dokumen"].upper()), q(r["_kat"]), q(r["Judul"]), q(r["Deskripsi"]), q(r["Versi_Sekarang"]),
                                  q(d), q(u), q(th), q(tgl(r["Tanggal_Update"])), arr(r["Tag"]), q(log)])
                     + ") on conflict (kode) do nothing;")

    def tambah_riwayat(kode, versi, src, tanggal, catatan):
        d, u = sumber(src)
        lines.append(
            "insert into dokumen.riwayat_versi (dokumen_id, versi, drive_id, url, tanggal_rilis, catatan) "
            f"select d.id, {q(versi)}, {q(d)}, {q(u)}, {q(tanggal)}, {q(catatan)} from dokumen.dokumen d where d.kode = {q(kode)} "
            "and not exists (select 1 from dokumen.riwayat_versi r where r.dokumen_id = d.id "
            f"and r.versi is not distinct from {q(versi)} and r.drive_id is not distinct from {q(d)} and r.url is not distinct from {q(u)});")

    lines.append("")
    lines.append("-- Baris tanpa ID di Daftar_Dokumen (tersembunyi di sistem lama) → riwayat versi dokumen yang cocok")
    cocok = []
    for r in tanpa_id:
        kand = [x for x in dok if x["_kat"] == r["_kat"] and x["Deskripsi"].strip().lower() == r["Deskripsi"].strip().lower()]
        if len(kand) != 1:
            masalah.append(f"baris tanpa ID tidak bisa dicocokkan: {r['Judul']} {r['Versi_Sekarang']}"); continue
        tambah_riwayat(kand[0]["ID_Dokumen"].upper(), r["Versi_Sekarang"], r["ID_File_Drive"], tgl(r["Tanggal_Update"]),
                       f"Versi sebelumnya: {r['Judul']}")
        cocok.append(f"{r['Judul']} {r['Versi_Sekarang']} ({r['Tanggal_Update']}) → riwayat {kand[0]['ID_Dokumen']}")

    lines.append("")
    lines.append("-- Tab Log_Riwayat_Versi")
    for r in riwayat:
        if not r.get("ID_Dokumen"): continue
        tambah_riwayat(r["ID_Dokumen"].upper(), r["Versi"], r["ID_File_Drive"], tgl(r["Tanggal_Rilis"]), r["Catatan_Perubahan"] or None)
    lines += ["", "commit;", ""]

    with open(OUT, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    per = {}
    for r in dok: per[r["_kat"]] = per.get(r["_kat"], 0) + 1
    print(f"dokumen: {len(dok)} {per}")
    print(f"riwayat dari baris tanpa ID: {len(cocok)}"); [print("  ", c) for c in cocok]
    print(f"riwayat dari Log_Riwayat_Versi: {sum(1 for r in riwayat if r.get('ID_Dokumen'))}")
    if masalah: print("PERHATIAN:"); [print("  ", m) for m in masalah]
    print("→", os.path.normpath(OUT))


if __name__ == "__main__":
    sys.exit(main())
