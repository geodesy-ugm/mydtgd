#!/usr/bin/env python3
"""Bangun _impor_lokal/28_impor_statistik_skripsi.sql + laporan dari "Statistik Ujian Skripsi Per Tahun.xlsx".

Pakai (dari folder D:\\MyDTGD):
    python supabase/tools/bangun_impor_statistik_skripsi.py "<file.xlsx>" [folder_keluaran]
    default folder_keluaran = supabase/_impor_lokal

Aturan (30 Des 2026):
  * Lembar yang dibaca: "Tahun YYYY" (2022-2027). Yang diimpor hanya baris bernomor (kolom B). Baris tanpa nomor adalah
    pengulangan mahasiswa yang sama (ujian ulang/ganti judul), jadi tidak dihitung lagi. Nomor urut = urutan barisnya
    (nomor ketikan di 2025 ada yang ganda).
  * Tahun statistik = lembarnya. Bulan dari tanggal yang diketik; bila tidak ada tanggal, dari kelompok nomor per bulan
    (kolom A/K yang mulai lagi dari 1). Salah ketik yang jelas dibetulkan di KOREKSI, dengan alasannya.
  * Kode dosen Excel dipadankan ke kode dosen MyDTGD (ALIAS) atau nama (NAMA_DOSEN); sisanya disimpan sebagai kode.
  * Rekap 2021 (hanya jumlah per angkatan) dan jumlah mahasiswa per angkatan diambil dari lembar "Tahun 2026".
  * Skrip SQL: satu blok DO (atomik), aman diulang: baris yang sudah ada tidak ditimpa. Setiap baris ditautkan ke skripsi
    SIPINTAS bila nama sama dan angkatan berdekatan; yang punya seminar akhir di SIPINTAS dibaca dari SIPINTAS.
"""
import json
import os
import re
import sys
from collections import Counter, OrderedDict, defaultdict
from datetime import date, datetime

import openpyxl

AKAR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
KBK = ("SP", "HID", "GGGF", "FPJ", "GIIG")
BULAN = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"]
AWALAN = {"ja": 1, "fe": 2, "ma": 3, "ap": 4, "me": 5, "jun": 6, "jul": 7, "ag": 8, "au": 8, "se": 9, "ok": 10, "oc": 10, "no": 11, "de": 12}

ALIAS = {"ABD": "ABS", "MAA": "IMA", "RLA": "RAN", "CCP": "CPT", "RES": "RSF",   # kode lama -> core.dosen.kode_dosen
         "BLN": "BLM"}                                                             # salah ketik di lembar 2022
NAMA_DOSEN = {"DJR": "Djurdjani", "PRN": "Prijono"}                               # purna tugas, dicari lewat nama
TANPA_PADANAN = {"WJY", "BDN"}                                                    # tidak ada di Pengguna & Akses

# (tahun lembar, baris) -> (bulan, tanggal, alasan)
KOREKSI = {
    (2023, 3): (1, date(2023, 1, 17), "diketik 17-1-2022 di lembar 2023"),
    (2023, 124): (12, date(2023, 12, 20), "diketik 'Rabu, 20 Jan' di kelompok Desember; 20 Des 2023 memang Rabu"),
    (2024, 117): (12, date(2025, 1, 2), "ujian Kamis, 2 Januari 2025; dicatat di lembar 2024 (kelompok Desember)"),
    (2025, 101): (8, date(2025, 8, 14), "diketik 'Kamis, 14 Juli' di kelompok Agustus; 14 Agu 2025 memang Kamis"),
    (2027, 3): (1, date(2027, 1, 7), "diketik 7-1-2026 di lembar 2027"),
}

SQL = """-- =====================================================================
-- IMPOR Statistik Skripsi (SIPINTAS -> Dashboard Eksekutif -> Statistik Skripsi). Dibuat %(waktu)s dari %(sumber)s.
-- DATA PRIBADI (nama mahasiswa): jangan di-commit. Jalankan sekali di SQL Editor, SETELAH migrations/20261230000400_statistik_skripsi.sql.
-- Aman diulang: baris yang sudah ada (tahun + nomor urut) tidak ditimpa. Hasil di bawah: semua tahun harus "cocok".
-- =====================================================================
do $impor$
declare
  d jsonb := $data$%(data)s$data$::jsonb;
  n int;
begin
  insert into sipintas.ss_arsip (tahun, no_urut, bulan, tanggal, nama, angkatan, kbk, pembimbing_kode, penguji1_kode, penguji2_kode,
                                 pembimbing_id, penguji1_id, penguji2_id, judul, catatan, tugas_akhir_id)
  with peta as (   -- kode di Excel -> orang di Pengguna & Akses
    select k.key as kode, coalesce(
             (select x.orang_id from core.dosen x where x.kode_dosen = k.value ->> 'k'),
             (select o.id from core.orang o join core.dosen x on x.orang_id = o.id
              where k.value ? 'n' and o.nama ~* ('\\m' || (k.value ->> 'n') || '\\M') order by o.created_at limit 1)) as id
    from jsonb_each(d -> 'kode') k
  ), b as (
    select (x ->> 0)::int as tahun, (x ->> 1)::int as no_urut, (x ->> 2)::int as bulan, (x ->> 3)::date as tanggal, x ->> 4 as nama,
           (x ->> 5)::int as angkatan, x ->> 6 as kbk, x ->> 7 as pb, x ->> 8 as p1, x ->> 9 as p2, x ->> 10 as judul, x ->> 11 as catatan
    from jsonb_array_elements(d -> 'baris') x
  )
  select b.tahun, b.no_urut, b.bulan, b.tanggal, b.nama, b.angkatan, b.kbk, b.pb, b.p1, b.p2,
         (select id from peta where kode = b.pb), (select id from peta where kode = b.p1), (select id from peta where kode = b.p2), b.judul, b.catatan,
         (select t.id from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id join core.orang o on o.id = t.mahasiswa_id
          where t.jenis = 'skripsi' and private.ss_kunci(o.nama) = private.ss_kunci(b.nama)
            and abs(coalesce(m.angkatan, 2000 + left(m.nim, 2)::int) - b.angkatan) <= 1 limit 1)
  from b
  on conflict (tahun, no_urut) do nothing;
  get diagnostics n = row_count;
  raise notice '%% baris arsip baru', n;

  insert into sipintas.ss_rekap (tahun, angkatan, jumlah)
  select (x ->> 0)::int, (x ->> 1)::int, (x ->> 2)::int from jsonb_array_elements(d -> 'rekap') x on conflict do nothing;
  insert into sipintas.ss_angkatan (angkatan, jumlah, catatan)
  select (x ->> 0)::int, (x ->> 1)::int, x ->> 2 from jsonb_array_elements(d -> 'angkatan') x on conflict do nothing;
end $impor$;

-- hasil: jumlah per tahun dibanding Excel, lalu yang belum punya seminar akhir di SIPINTAS dan yang berpindah tahun
with h (tahun, n) as (values %(harap)s),
a as (
  select x.*, (select u.tanggal from sipintas.ujian u where u.tugas_akhir_id = x.tugas_akhir_id and u.tahap = 'akhir' and u.status <> 'dibatalkan'
                 and u.tanggal is not null order by u.percobaan desc limit 1) as sip
  from sipintas.ss_arsip x
)
select bagian, di_excel, tersimpan, dibaca_dari_sipintas, hasil from (
  select 1 as grup, h.tahun::int as urut, 'Tahun ' || h.tahun as bagian, h.n as di_excel, count(a.id) as tersimpan, count(a.sip) as dibaca_dari_sipintas,
         case when count(a.id) = h.n then 'cocok' else 'BEDA' end as hasil
  from h left join a on a.tahun = h.tahun group by h.tahun, h.n
  union all
  select 2, a.tahun, 'Belum ada seminar akhir di SIPINTAS, dibaca dari Excel: ' || a.nama, null, null, null,
         coalesce(to_char(a.tanggal, 'DD-MM-YYYY'), 'bulan ' || a.bulan) || case when a.tugas_akhir_id is null then '; nama tidak ditemukan di SIPINTAS' else '' end
  from a where a.tahun >= 2026 and a.sip is null
  union all
  select 3, a.tahun, 'Berpindah tahun menurut SIPINTAS: ' || a.nama, null, null, null,
         'Excel ' || a.tahun || ' -> SIPINTAS ' || to_char(a.sip, 'DD-MM-YYYY')
  from a where extract(year from a.sip) <> a.tahun
) z order by grup, urut, bagian;
"""


def teks(v):
    return " ".join(str(v).split()) if v not in (None, "") else None


def urai(v, th):
    """Sel tanggal -> (bulan, tanggal). '20 Fe' -> Februari; 'Juli' -> bulan saja; 'Jumat pagi' -> (None, None)."""
    if isinstance(v, datetime): return v.month, v.date()
    t = (teks(v) or "").lower()
    bln = lambda w: AWALAN.get(w[:3]) or AWALAN.get(w[:2]) if w[:3] not in ("mar", "mei", "may") else {"mar": 3}.get(w[:3], 5)
    m = re.search(r"(\d{1,2})\s*([a-z]{2,})", t)
    if m:
        b = bln(m.group(2))
        if not b: return None, None
        try: return b, date(th, b, int(m.group(1)))
        except ValueError: return b, None
    return (bln(t), None) if re.fullmatch(r"(januari|februari|maret|april|mei|juni|juli|agustus|september|oktober|november|desember)", t) else (None, None)


def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    path, out = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else os.path.join(AKAR, "supabase", "_impor_lokal")
    W = openpyxl.load_workbook(path, data_only=True)
    baris, lewat, koreksi, kode_asing = [], [], [], Counter()
    for ws in W:
        m = re.fullmatch(r"Tahun (20\d\d)", ws.title.strip())
        if not m: continue
        th, kel = int(m.group(1)), []
        for r in range(3, ws.max_row + 1):
            nama = teks(ws.cell(r, 3).value)
            if not nama or not isinstance(ws.cell(r, 3).value, str): continue
            no, ang, tgl = ws.cell(r, 2).value, ws.cell(r, 5).value, ws.cell(r, 9).value
            if not isinstance(no, int):
                lewat.append(f"{ws.title} baris {r}: {nama} (tanpa nomor, tanggal {teks(tgl) or '-'})"); continue
            if not isinstance(ang, int): sys.exit(f"{ws.title} baris {r}: angkatan '{ang}' tidak dikenali.")
            bln, t = urai(tgl, th); ket = None
            if (th, r) in KOREKSI:
                bln, t, ket = KOREKSI[(th, r)]; koreksi.append(f"{ws.title} baris {r}, {nama}: {ket}")
            kb = (teks(ws.cell(r, 4).value) or "").upper(); kb = kb if kb in KBK else None
            dsn = []
            for c in (6, 7, 8):
                k = (teks(ws.cell(r, c).value) or "").upper()
                if not re.fullmatch(r"[A-Z]{3}", k): sys.exit(f"{ws.title} baris {r}: kode dosen '{k}' tidak dikenali.")
                if k in TANPA_PADANAN: kode_asing[(k, th)] += 1
                dsn.append(k)
            x = dict(th=th, r=r, no=sum(y["th"] == th for y in baris) + 1, bln=bln, t=t, nama=nama, ang=2000 + ang, kbk=kb, dsn=dsn, judul=teks(ws.cell(r, 10).value), ket=ket,
                     urut=next((ws.cell(r, c).value for c in (1, 11) if isinstance(ws.cell(r, c).value, int)), None))
            baris.append(x)
            if kel and x["urut"] and kel[-1][-1]["urut"] and x["urut"] == kel[-1][-1]["urut"] + 1: kel[-1].append(x)   # nomor per bulan berlanjut
            else: kel.append([x])
        for g in kel:                                       # tanpa tanggal -> bulan kelompoknya
            b = Counter(x["bln"] for x in g if x["bln"])
            for x in g:
                if not x["bln"] and b:
                    x["bln"] = b.most_common(1)[0][0]; koreksi.append(f"{ws.title} baris {x['r']}, {x['nama']}: tanpa tanggal, bulan {BULAN[x['bln'] - 1]} menurut kelompok nomornya")
    nama_ganda = [n for n, c in Counter(re.sub(r"[^a-z ]", "", x["nama"].lower()) for x in baris).items() if c > 1]
    if nama_ganda: sys.exit(f"Mahasiswa muncul dua kali: {nama_ganda}")

    # ---------------------------------------------------------------- jumlah mahasiswa per angkatan & rekap 2021 (lembar Tahun 2026)
    s = W["Tahun 2026"]
    per = Counter((x["th"], x["ang"]) for x in baris)
    rekap = [[2021, s[f"U{r}"].value, s[f"V{r}"].value] for r in range(131, 140) if isinstance(s[f"V{r}"].value, int)]
    r21 = {a: n for _, a, n in rekap}
    akhir22 = lambda a: r21.get(a, 0) + per[(2022, a)]      # yang sudah ujian sebelum 2023
    F = openpyxl.load_workbook(path)["Tahun 2026"]
    angkatan = []
    for r, a in ((121, 2017), (122, 2018)):                 # Excel menulis sisa mahasiswa per awal 2023
        n = s[f"AB{r}"].value; angkatan.append([a, n + akhir22(a), f"sisa {n} mahasiswa per awal 2023 + {akhir22(a)} yang ujian sebelumnya (Excel)"])
    for r in range(123, 127):
        a, n, f = s[f"V{r}"].value, s[f"AB{r}"].value, str(F[f"AB{r}"].value)
        angkatan.append([a, n, f"{f[1:].replace('-', ' - ')} (Excel)" if f.startswith("=") else "dari Excel"])

    # ---------------------------------------------------------------- SQL
    kode = {k: ({"n": NAMA_DOSEN[k]} if k in NAMA_DOSEN else {"k": ALIAS.get(k, k)}) for k in sorted({k for x in baris for k in x["dsn"]}) if k not in TANPA_PADANAN}
    data = dict(kode=kode, rekap=rekap, angkatan=angkatan,
                baris=[[x["th"], x["no"], x["bln"], x["t"].isoformat() if x["t"] else None, x["nama"], x["ang"], x["kbk"], *x["dsn"], x["judul"], x["ket"]] for x in baris])
    asc = lambda t: str(t).encode("ascii", "ignore").decode()
    jml = Counter(x["th"] for x in baris)
    isi = SQL % dict(waktu=datetime.now().strftime("%Y-%m-%d %H:%M"), sumber=asc(os.path.basename(path)),
                     data=json.dumps(data, ensure_ascii=True, separators=(",", ":")), harap=", ".join(f"({t}, {n})" for t, n in sorted(jml.items())))
    isi.encode("ascii")
    assert isi.count("$data$") == 2
    os.makedirs(out, exist_ok=True)
    f_sql = os.path.join(out, "28_impor_statistik_skripsi.sql")
    with open(f_sql, "w", encoding="ascii", newline="\n") as f: f.write(isi)

    # ---------------------------------------------------------------- laporan: hitungan ulang dari daftar vs angka di lembar Tahun 2026
    beda = []
    def cek(sel, seharusnya, apa):
        v = s[sel].value; v = 0 if v in (None, "-") else v
        if v != seharusnya: beda.append((sel, apa, v, seharusnya))
    hit = lambda **k: sum(all(x[a] == b for a, b in k.items()) for x in baris)
    for j, th in enumerate((2023, 2024, 2025, 2026)):
        for i in range(12): cek("UVWX"[j] + str(143 + i), hit(th=th, bln=i + 1), f"Ujian per bulan, {BULAN[i]} {th}")
        for i in range(12): cek("TVXZ"[j] + str(101 + i), hit(th=th, bln=i + 1, ang=th - 4), f"Angkatan {th - 4}, {BULAN[i]} {th}")
    for i, k in enumerate(KBK): cek(f"T{121 + i}", hit(th=2026, kbk=k), f"Lab/KBK {k} 2026")
    for r in range(131, 140):
        a = s[f"U{r}"].value
        for j, th in enumerate(range(2022, 2027)): cek("WXYZ"[j] + str(r) if j < 4 else f"AA{r}", hit(th=th, ang=a), f"Angkatan {a}, ujian {th}")
    for c, th in zip(("V", "W", "X", "Y", "Z", "AA"), range(2021, 2027)): cek(f"{c}130", sum(r21.values()) if th == 2021 else hit(th=th), f"Jumlah ujian {th}")
    for r in range(100, 124):
        k = s[f"N{r}"].value; k = "CCP" if k == "CPT" else k
        cek(f"O{r}", sum(x["th"] == 2026 and x["dsn"][0] == k for x in baris), f"Pembimbing {k} 2026")
        cek(f"P{r}", sum(x["th"] == 2026 and k in x["dsn"][1:] for x in baris), f"Penguji {k} 2026")
    L = ["# Laporan impor Statistik Skripsi", "", f"Sumber: `{os.path.basename(path)}`. Dibuat {datetime.now():%Y-%m-%d %H:%M}.", "",
         "| Tahun | Baris diimpor | Tanpa bulan | Tanpa Lab/KBK |", "|---|---|---|---|"]
    L += [f"| {t} | {n} | {hit(th=t, bln=None)} | {hit(th=t, kbk=None)} |" for t, n in sorted(jml.items())]
    L += ["", "Jumlah mahasiswa per angkatan: " + "; ".join(f"{a} = {n} ({c})" for a, n, c in angkatan) + ".", "Rekap 2021 per angkatan: " + ", ".join(f"{a} = {n}" for _, a, n in rekap) + "."]
    for judul, xs in (("Baris yang tidak diimpor (tanpa nomor urut, mahasiswa yang sama sudah tercatat)", lewat), ("Tanggal/bulan yang dibetulkan", koreksi),
                      ("Kode dosen tanpa data orang di Pengguna & Akses (ditampilkan sebagai kode)", [f"{k}: {n} kali di {t}" for (k, t), n in sorted(kode_asing.items())])):
        L += ["", f"## {judul}", ""] + ([f"- {x}" for x in xs] or ["- tidak ada"])
    L += ["", "## Sel di lembar Tahun 2026 yang tidak sama dengan daftarnya", "", "Hitungan ulang dari daftar Excel saja (belum memakai tanggal SIPINTAS).", "",
          "| Sel | Isi | Di Excel | Dari daftar |", "|---|---|---|---|"] + [f"| {a} | {b} | {c} | {d} |" for a, b, c, d in beda]
    with open(os.path.join(out, "laporan_impor_statistik_skripsi.md"), "w", encoding="utf-8", newline="\n") as f: f.write("\n".join(L) + "\n")
    print(f"{f_sql}: {len(baris)} baris ({', '.join(f'{t}: {n}' for t, n in sorted(jml.items()))}); {len(koreksi)} tanggal dibetulkan, {len(lewat)} baris dilewati, {len(beda)} sel Excel berbeda")


if __name__ == "__main__":
    main()
