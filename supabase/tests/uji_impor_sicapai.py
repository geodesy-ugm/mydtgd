#!/usr/bin/env python3
"""Uji round-trip impor SICAPAI: setiap sel spreadsheet "Database TCK DTGD" (Master, 2025, 2026, Definisi) dibandingkan
dengan isi DB uji (jalankan tepat setelah tests/db_sicapai.sh, sebelum 10_uji_sicapai.sql mengubah data).
Kolom L/M/N spreadsheet (nilai tersimpan) dibandingkan dengan kolom hitung database capaian/persen/tercapai."""
import os, re, sys
from decimal import Decimal

import openpyxl, psycopg2

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "tools", "data", "Database TCK DTGD.xlsx")
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
from bangun_impor_sicapai import PETA_PIC, BIDANG  # noqa: E402

ok, gagal = 0, []


def cek(kondisi, pesan):
    global ok
    if kondisi:
        ok += 1
    else:
        gagal.append(pesan)


def d(v):
    if v is None or (isinstance(v, str) and not v.strip()):
        return None
    return Decimal(str(v))


def norm(s):
    return re.sub(r"\s+", " ", str(s or "")).strip().lower()


wb = openpyxl.load_workbook(SRC, data_only=True)
definisi = {norm(r[1]): str(r[2]).strip() for r in wb["Definisi"].iter_rows(min_row=2, values_only=True) if r[0] and r[1] and r[2]}
con = psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t")
cur = con.cursor()
BID_REV = {v: k for k, v in BIDANG.items()}

for sheet, pid in (("Master", "master"), ("2025", "2025"), ("2026", "2026")):
    ws = wb[sheet]
    cur.execute("""select no, urutan, bidang, program, nama, definisi, keterangan, sumber, target, tw1, tw2, tw3, tw4, capaian, persen,
                          tercapai, tidak_mungkin, bukti_url,
                          array(select o.email from sicapai.pic p join core.orang o on o.id = p.orang_id where p.indikator_id = i.id order by 1)
                   from sicapai.indikator i where periode = %s order by urutan""", (pid,))
    db = {r[0]: r for r in cur.fetchall()}
    n, prev_b, prev_c = 0, None, None
    for i in range(2, ws.max_row + 1):
        v = [c.value for c in ws[i]]
        if v[0] is None or not str(v[0]).strip():
            continue
        n += 1
        no = str(int(v[0]) if isinstance(v[0], float) and v[0].is_integer() else v[0]).strip().lower()
        r = db.get(no)
        cek(r is not None, f"{pid} {no}: tidak ada di DB")
        if not r:
            continue
        b = v[1] if v[1] and str(v[1]).strip() else prev_b
        c = v[2] if v[2] and str(v[2]).strip() else prev_c
        prev_b, prev_c = b, c
        cek(r[1] == n, f"{pid} {no}: urutan {r[1]} ≠ {n}")
        cek(BID_REV[r[2]] == b, f"{pid} {no}: bidang")
        cek((r[3] or None) == (str(c).strip() if c else None), f"{pid} {no}: program")
        cek(r[4] == str(v[3]).strip(), f"{pid} {no}: nama")
        cek(r[5] == definisi.get(norm(v[3])), f"{pid} {no}: definisi")
        cek(r[6] == ((str(v[5]).strip() or None) if v[5] else None), f"{pid} {no}: keterangan")
        sumber = v[16] if len(v) > 16 else None
        cek(r[7] == ((str(sumber).strip() or None) if sumber else None), f"{pid} {no}: sumber")
        cek(r[8] == (d(v[6]) or 0), f"{pid} {no}: target {r[8]} ≠ {v[6]}")
        for k in range(4):
            cek(r[9 + k] == d(v[7 + k]), f"{pid} {no}: TW{k+1} {r[9+k]} ≠ {v[7+k]}")
        cek(abs(r[13] - (d(v[11]) or 0)) < Decimal("0.0001"), f"{pid} {no}: capaian {r[13]} ≠ L {v[11]}")
        cek(abs(r[14] - d(v[12])) < Decimal("0.00001"), f"{pid} {no}: persen {r[14]} ≠ M {v[12]}")
        cek(r[15] == (str(v[13]).strip() == "Tercapai"), f"{pid} {no}: status {r[15]} ≠ N {v[13]}")
        ket_p = v[15] if len(v) > 15 and sheet == "2026" else None
        cek(r[16] == (str(ket_p or "").strip() == "Tidak Mungkin Tercapai"), f"{pid} {no}: tidak_mungkin")
        cek(r[17] == ((str(v[14]).strip() or None) if v[14] else None), f"{pid} {no}: bukti")
        pics = sorted(PETA_PIC[p.strip()] for p in str(v[4] or "").split(",") if p.strip())
        cek(list(r[18]) == pics, f"{pid} {no}: PIC {r[18]} ≠ {pics}")
    cek(len(db) == n, f"{pid}: jumlah DB {len(db)} ≠ sheet {n}")

print(f"{ok} pemeriksaan lulus, {len(gagal)} gagal")
for g in gagal[:40]:
    print("  GAGAL:", g)
sys.exit(1 if gagal else 0)
