#!/usr/bin/env python3
"""Uji round-trip impor AKURASI: isi tabel akurasi.* harus SAMA PERSIS dengan spreadsheet asal.
Pakai: python3 supabase/tests/uji_impor_akurasi.py   (DB uji "t" di /tmp:54329, sudah menjalankan migrasi 000800 + 000900)
Diperiksa: semua kolom teks LAMTEK (termasuk kolom Q Rumus_Indikator & R Rumus_Kriteria byte demi byte),
bobot kolom O (presisi penuh vs nilai tersimpan xlsx), var_kuantitatif (kolom P), IABEE, relasi, status, simulasi.
"""
import csv, json, os, sys
import openpyxl, psycopg2, psycopg2.extras

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "tools", "data")
db = psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t")
cur = db.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
wb = openpyxl.load_workbook(os.path.join(DATA, "akurasi_database.xlsx"), data_only=True)
gagal, n = [], 0


def cek(kond, pesan):
    global n
    n += 1
    if not kond: gagal.append(pesan)


def t(v):
    if v is None: return None
    if isinstance(v, float) and v.is_integer(): v = int(v)
    s = str(v)
    return s if s.strip() else None


KOL = {"Kelompok": "kelompok", "Bagian": "bagian", "Sub_Bagian": "sub_bagian", "Kriteria": "kriteria", "Indikator": "indikator",
       "No_Tabel_LKPS": "referensi", "Deskripsi_Skor_4": "deskripsi_skor_4", "Tipe": "tipe",
       "Rumus_Indikator": "rumus_indikator", "Rumus_Kriteria": "rumus_kriteria"}
for sheet, jen in {"LAMTEK_Sarjana": "S1", "LAMTEK_Magister": "S2", "LAMTEK_Doktor": "S3"}.items():
    ws = wb[sheet]
    head = [c.value for c in ws[1]]
    cur.execute("select * from akurasi.lamtek where jenjang = %s order by urutan", [jen])
    rows = {r["id"]: r for r in cur.fetchall()}
    jumlah = 0
    for r in ws.iter_rows(min_row=2, values_only=True):
        if not t(r[0]): continue
        jumlah += 1
        d = dict(zip(head, r))
        x = rows.get(d["ID_Indikator"])
        cek(x is not None, f"{d['ID_Indikator']} tidak ada di DB")
        if not x: continue
        for k, c in KOL.items():
            asal = t(d[k])
            if x["id"] == "LAMTEK_S3_0055" and c == "rumus_indikator":   # satu-satunya koreksi yang disengaja
                asal = asal.replace("( 2 + (( 2 * NLP) / 3);", "(2 + ((2 * NLP) / 3));")
            cek(asal == x[c], f"{x['id']}.{c} beda: {asal!r} ≠ {x[c]!r}")
        cek((d["Syarat_Unggul"] == "Ya") == x["syarat_unggul"], f"{x['id']} syarat_unggul")
        cek((d["Prioritas"] == "Ya") == x["prioritas"], f"{x['id']} prioritas")
        cek(int(d["No"]) == x["no"] and t(d["ID_Kriteria"]) == x["id_kriteria"], f"{x['id']} no/id_kriteria")
        cek((t(d["Simbol"]) or None) == x["simbol"], f"{x['id']} simbol")
        varr = [v.strip() for v in (t(d["Var_Kuantitatif"]) or "").split(",") if v.strip()]
        cek(varr == list(x["var_kuantitatif"]), f"{x['id']} var_kuantitatif {varr} ≠ {x['var_kuantitatif']}")
        if d["Bobot"] in (None, ""):
            cek(x["bobot"] is None, f"{x['id']} bobot seharusnya kosong")
        else:
            cek(x["bobot"] is not None and abs(float(x["bobot"]) - float(d["Bobot"])) < 1e-6, f"{x['id']} bobot {x['bobot']} ≠ {d['Bobot']}")
            cek(x["bobot_rumus"] and x["bobot_rumus"].startswith("="), f"{x['id']} bobot_rumus kosong")
    cek(jumlah == len(rows), f"{sheet}: jumlah baris {jumlah} ≠ DB {len(rows)}")

ws = wb["IABEE"]; head = [c.value for c in ws[1]]
cur.execute("select * from akurasi.iabee"); rows = {r["id"]: r for r in cur.fetchall()}
for r in ws.iter_rows(min_row=2, values_only=True):
    if not t(r[0]): continue
    d = dict(zip(head, r)); x = rows.get(d["ID_Kriteria"])
    cek(x is not None, f"{d['ID_Kriteria']} tidak ada")
    if not x: continue
    for k, c in {"Kriteria": "kriteria", "Sub_Kriteria": "sub_kriteria", "Sub_Sub_Kriteria": "sub_sub_kriteria",
                 "Kriteria_Evaluasi": "kriteria_evaluasi", "Referensi_Tabel_Suplemen": "referensi", "Bobot_Perhatian": "bobot_perhatian"}.items():
        cek(t(d[k]) == x[c], f"{x['id']}.{c} beda")
    cek(int(d["No_Item"]) == x["no_item"], f"{x['id']} no_item")

ws = wb["IABEExLAMTEK"]
cur.execute("select * from akurasi.relasi order by urutan"); rel = cur.fetchall()
src = [r for r in ws.iter_rows(min_row=2, values_only=True) if t(r[0])]
cek(len(src) == len(rel), "jumlah grup relasi")
sp = lambda v: [x.strip() for x in (v or "").split(",") if x.strip()]
for s, x in zip(src, rel):
    cek(s[0].strip() == x["topik"] and sp(s[1]) == x["iabee"] and sp(s[2]) == x["lamtek_s1"] and sp(s[3]) == x["lamtek_s2"]
        and sp(s[4]) == x["lamtek_s3"], f"relasi {s[0]} beda")

with open(os.path.join(DATA, "akurasi_transaksi.csv"), encoding="utf-8-sig") as f:
    tr = [r for r in csv.DictReader(f) if r["ID_Simulasi"].strip()]
cur.execute("select * from akurasi.simulasi"); sim = {r["kode"]: r for r in cur.fetchall()}
for r in tr:
    x = sim.get(r["ID_Simulasi"])
    cek(x is not None, f"simulasi {r['ID_Simulasi']} tidak ada")
    if not x: continue
    cek(json.loads(r["Data_Detail"]) == x["detail"], f"{x['kode']} detail beda")
    cek(abs(float(r["Total_Skor"]) - float(x["total_skor"])) < 0.005 and r["Nama_Simulasi"] == x["nama"], f"{x['kode']} skor/nama")

cur.execute("select count(*) c from akurasi.status_akreditasi"); cek(cur.fetchone()["c"] == 4, "status akreditasi 4 baris")

print(f"{n - len(gagal)}/{n} pemeriksaan impor lulus")
for g in gagal[:40]: print("  GAGAL:", g)
sys.exit(1 if gagal else 0)
