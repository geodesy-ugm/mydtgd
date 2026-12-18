#!/usr/bin/env python3
"""Bangun SQL impor SIPINTAS Kemah Kerja dari spreadsheet "Penilaian Kemah Kerja" (Sheet1).

Input  (folder data/):
  * Penilaian Kemah Kerja - Sheet1.json — nilai Sheet1 A1:CL (ekspor values API, header 3 baris)
  * dosen.csv                            — kode_dosen,nama,nama_gelar (ekspor core.dosen)
Output (folder ../_impor_lokal/):
  * 11_impor_kk.sql      — jalankan di SQL Editor SETELAH migrasi 20261120000100_kemah_kerja.sql
  * laporan_impor_kk.md  — ringkasan & hal yang perlu dicek (data pribadi, jangan di-commit)

Isi impor (periode 2025/2026):
  * mahasiswa yang belum ada di core.mahasiswa dibuat (nama + NIM, tanpa email)
  * kelompok (no, lokasi), anggota (urutan = No di sheet) + nilai_tercatat/huruf_tercatat (kolom CE/CF)
  * penilaian per kelompok × komponen (penilai dari kode G–J; pre-test dari nama dosen kolom M) — final, sumber impor_sheet
  * skor per butir: eLOK O · pre-test alat P–R · shift 1 X–AI · shift 2 AN–AW · shift 3 BB–BL · studio BQ–CB
  * Kolom total (S, T, AJ, AX, BM, CC, CE) tidak disimpan: dihitung ulang oleh view v_kk_rekap.
Keputusan Calvin 20 Nov 2026: nilai resmi = hitung ulang dengan rumus benar; kelompok 19 memakai rerata P–R;
skor 0 = isian kosong (tidak diimpor; penilaian kelompok itu dibiarkan draf agar bisa dilengkapi).
Aman dijalankan ulang: data impor periode 2025/2026 dihapus lalu dibuat ulang (selama periode belum dikunci).
"""
import collections, csv, datetime, json, os, re, uuid

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
OUT = os.path.join(BASE, '..', '_impor_lokal'); os.makedirs(OUT, exist_ok=True)
PERIODE = '2025/2026'
NS = uuid.UUID('3b8e2f0a-91c4-4d5e-a7b6-2c1d0e9f8a77')
lap = collections.defaultdict(list)


def col(a):
    n = 0
    for ch in a: n = n * 26 + ord(ch) - 64
    return n - 1


def cols(a, b):
    out = []
    for i in range(col(a), col(b) + 1):
        s, n = '', i + 1
        while n: n, r = divmod(n - 1, 26); s = chr(65 + r) + s
        out.append(s)
    return out


# komponen → (kolom skor, kolom kode penilai, kolom nama penilai, kolom tanggal)
KOMPONEN = {
    'elok':    (['O'],               None, None, 'N'),
    'pretest': (['P', 'Q', 'R'],     'F',  'M',  'N'),
    'shift1':  (cols('X', 'AI'),     'G',  'V',  'W'),
    'shift2':  (cols('AN', 'AW'),    'H',  'AL', 'AM'),
    'shift3':  (cols('BB', 'BL'),    'I',  'AZ', 'BA'),
    'studio':  (cols('BQ', 'CB'),    'J',  'BO', 'BP'),
}

# ------------------------------------------------------------------ dosen
dosen = [d for d in csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8')) if d['nama_gelar']]
KODE = {d['kode_dosen']: d for d in dosen}


def tok(s):
    s = s.lower().replace('’', '').replace("'", '').replace('`', '').replace(';', ' ')
    s = s.split(',')[0]
    s = re.sub(r'[^a-z ]', ' ', s)
    return [w for w in s.split() if w not in {'prof', 'dr', 'ir', 'eng', 'st', 'mt', 'msc', 'i', 'km', 'k', 'm', 'sp'}]


DTOK = {k: tok(d['nama']) for k, d in KODE.items()}


def dosen_dari(teks_):
    t = (str(teks_) if teks_ is not None else '').strip()
    if not t: return None
    if t.upper() in KODE: return t.upper()
    tt = tok(t)
    if not tt: return None
    joined = ''.join(tt)
    hit = [k for k, dt in DTOK.items() if dt and (all(w in tt for w in dt) or ''.join(dt) in joined)]
    return hit[0] if len(hit) == 1 else None


BULAN = {'januari': 1, 'februari': 2, 'pebruari': 2, 'maret': 3, 'april': 4, 'mei': 5, 'juni': 6, 'juli': 7,
         'agustus': 8, 'september': 9, 'oktober': 10, 'november': 11, 'nopember': 11, 'desember': 12}


def tanggal(v):
    s = str(v or '').strip()
    m = re.match(r'^(\d{1,2})\s*([A-Za-z]+)\s*(\d{4})$', s)
    if m and m[2].lower() in BULAN:
        return f'{int(m[3]):04d}-{BULAN[m[2].lower()]:02d}-{int(m[1]):02d}'
    return None


def norm_nim(s):
    s = re.sub(r'\s', '', str(s or '')).upper()
    m = re.match(r'^(\d{2})/?(\d{6})/?([A-Z]{2,4})/?(\d{5})$', s)
    return f'{m[1]}/{m[2]}/{m[3]}/{m[4]}' if m else None


def angka(v):
    s = str(v if v is not None else '').strip()
    if s == '' or s.startswith('#'): return None
    try: return float(s.replace(',', '.'))
    except ValueError: return None


def skor(v):
    """Skor butir dari sheet; 0 = isian kosong (formulir lama mengubah kosong menjadi 0)."""
    x = angka(v)
    return None if x == 0 else x


def q(v):
    if v is None: return 'null'
    if isinstance(v, (int, float)): return repr(round(v, 2))
    return "'" + str(v).replace("'", "''") + "'"


def huruf(x):
    for b, h in [(80, 'A'), (77.5, 'A-'), (75, 'A/B'), (72.5, 'B+'), (70, 'B'), (67.5, 'B-'), (65, 'B/C'),
                 (62.5, 'C+'), (60, 'C'), (57.5, 'C-'), (55, 'C/D'), (52.5, 'D+'), (50, 'D')]:
        if x >= b: return h
    return 'E'


# ------------------------------------------------------------------ baca sheet
vals = json.load(open(os.path.join(DATA, 'Penilaian Kemah Kerja - Sheet1.json'), encoding='utf-8'))['values']


def isi(row, c):
    i = col(c)
    return row[i] if i < len(row) else None


rows = []
for r in vals[3:]:
    if not str(isi(r, 'C') or '').strip(): continue
    rows.append(r)

mhs, kel = [], collections.OrderedDict()
for r in rows:
    nim = norm_nim(isi(r, 'C'))
    if not nim:
        lap['NIM tidak valid (dilewati)'].append(f"No {isi(r, 'A')}: {isi(r, 'C')}"); continue
    k = int(str(isi(r, 'D')).strip())
    nama = re.sub(r'\s+', ' ', str(isi(r, 'B'))).strip()
    ce, cf = angka(isi(r, 'CE')), (str(isi(r, 'CF') or '').strip() or None)
    mhs.append(dict(no=int(isi(r, 'A')), nim=nim, nama=nama, kel=k, row=r, ce=ce, cf=cf))
    kel.setdefault(k, dict(lokasi=str(isi(r, 'E') or '').strip() or None, anggota=[]))['anggota'].append(mhs[-1])

# penugasan & tanggal per kelompok per komponen (nilai baris pertama; periksa keseragaman)
tugas = {}
for k, info in kel.items():
    for kode, (skor_cols, ckode, cnama, ctgl) in KOMPONEN.items():
        kodes = {str(isi(m['row'], ckode) or '').strip().upper() for m in info['anggota']} if ckode else {''}
        namas = {str(isi(m['row'], cnama) or '').strip() for m in info['anggota']} if cnama else {''}
        tgls = {tanggal(isi(m['row'], ctgl)) for m in info['anggota']}
        kd = next(iter(kodes)) if len(kodes) == 1 else None
        dari_nama = dosen_dari(next(iter(namas))) if len(namas) == 1 and cnama else None
        pen = kd if kd in KODE else dari_nama
        if kode != 'elok':
            if kd and dari_nama and kd != dari_nama:
                lap['Kode penilai ≠ nama penilai di sheet'].append(f'Kelompok {k} {kode}: kode {kd}, nama → {dari_nama} (dipakai kode)')
            if not pen:
                lap['Penilai tidak dikenali'].append(f'Kelompok {k} {kode}: kode "{kd}", nama "{namas}"')
            if len(namas) > 1 or len(kodes) > 1:
                lap['Penilai tidak seragam dalam kelompok'].append(f'Kelompok {k} {kode}: {kodes} {namas}')
        if len(tgls) > 1:
            lap['Tanggal tidak seragam dalam kelompok'].append(f'Kelompok {k} {kode}: {tgls}')
        tugas[(k, kode)] = dict(penilai=None if kode == 'elok' else pen, tanggal=sorted(t for t in tgls if t)[0] if any(tgls) else None)

# ------------------------------------------------------------------ periksa nilai & rumus sheet
W = {'elok': (5, [1]), 'pretest': (10, [1, 1, 1]),
     'shift1': (19, [.55] * 6 + [1.57] * 2 + [3.14] * 4),
     'shift2': (18, [.55] * 3 + [3.675] * 2 + [.55] * 3 + [3.675] * 2),
     'shift3': (18, [.55] * 6 + [2.35] * 2 + [4, 3, 3]),
     'studio': (30, [1.66, 1.67, 1.67, 1.66, 1.66, 1.67, 1.67, 1.67, 1.67, 5, 5, 5])}
banding, nol, belum = [], [], set()
for m in mhs:
    total, kosong = 0, []
    for kode, (skor_cols, *_) in KOMPONEN.items():
        mentah = [angka(isi(m['row'], c)) for c in skor_cols]
        z = [c for c, s in zip(skor_cols, mentah) if s == 0]
        if z: nol.append(f"No {m['no']} (kel {m['kel']}) {kode}: skor 0 di {', '.join(z)}" + (' (semua butir)' if len(z) == len(mentah) else ''))
        sk = [skor(isi(m['row'], c)) for c in skor_cols]
        if any(s is None for s in sk):
            kosong.append(kode); belum.add((m['kel'], kode)); continue
        bk, wb = W[kode]
        total += bk * sum(w * s for w, s in zip(wb, sk)) / sum(wb) / 100
    m['hitung'] = None if kosong else round(total, 2)
    if kosong: lap['Nilai tidak lengkap'].append(f"No {m['no']}: {kosong}")
    if m['hitung'] is not None and m['ce'] is not None:
        banding.append((m, m['hitung'] - m['ce']))
    # kolom S (rerata alat) yang diketik manual & tidak sama dengan P–R
    s_sheet, pr = angka(isi(m['row'], 'S')), [angka(isi(m['row'], c)) for c in 'PQR']
    if s_sheet is not None and None not in pr and abs(s_sheet - sum(pr) / 3) > 0.01:
        lap['Kolom S (rerata pre-test alat) ≠ rerata P–R'].append(
            f"No {m['no']} (kel {m['kel']}): S = {s_sheet:.2f}, rerata P–R = {sum(pr) / 3:.2f}")

# ------------------------------------------------------------------ SQL
uid = lambda *a: str(uuid.uuid5(NS, '|'.join(map(str, a))))
L = [f"""-- =====================================================================
-- Impor SIPINTAS Kemah Kerja {PERIODE} dari spreadsheet "Penilaian Kemah Kerja" (Sheet1)
-- Dibuat oleh tools/bangun_impor_kk.py pada {datetime.date.today().isoformat()}.
-- DATA PRIBADI & NILAI — jangan di-commit / di-upload ke server.
-- Jalankan SETELAH migrasi 20261120000100_kemah_kerja.sql. Aman dijalankan ulang.
-- =====================================================================
begin;
do $$
declare v_per uuid := (select id from sipintas.kk_periode where kode = '{PERIODE}');
begin
  if v_per is null then raise exception 'Periode {PERIODE} belum ada: jalankan migrasi KK dulu.'; end if;
  if (select dikunci from sipintas.kk_periode where id = v_per) then raise exception 'Periode {PERIODE} sudah dikunci.'; end if;
  -- bersihkan impor sebelumnya (urutan: nilai → penilaian → anggota → kelompok)
  delete from sipintas.kk_nilai n using sipintas.kk_penilaian p, sipintas.kk_kelompok k
   where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id = v_per;
  delete from sipintas.kk_penilaian p using sipintas.kk_kelompok k where p.kelompok_id = k.id and k.periode_id = v_per;
  delete from sipintas.kk_anggota where periode_id = v_per;
  delete from sipintas.kk_kelompok where periode_id = v_per;
end $$;

-- 1. Mahasiswa yang belum terdaftar di core.mahasiswa (dibuat tanpa email)
"""]
L.append("""do $$
declare r record; v_id uuid;
begin
  for r in select * from (values
""")
L.append(',\n'.join(f"    ({q(m['nim'])}, {q(m['nama'])})" for m in mhs))
L.append("""  ) as d(nim, nama) where not exists (select 1 from core.mahasiswa x where x.nim = d.nim) loop
    insert into core.orang (email, nama, catatan) values (null, r.nama, 'Dibuat oleh impor Kemah Kerja 2025/2026')
    returning id into v_id;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
    values (v_id, r.nim, (2000 + left(r.nim, 2)::int)::smallint, 'S1');
  end loop;
end $$;
""")
# kelompok
L.append("-- 2. Kelompok\ninsert into sipintas.kk_kelompok (id, periode_id, no, lokasi)\nselect v.id::uuid, p.id, v.no, v.lokasi\n"
         "from sipintas.kk_periode p, (values\n" +
         ',\n'.join(f"  ({q(uid(PERIODE, 'kel', k))}, {k}, {q(info['lokasi'])})" for k, info in kel.items()) +
         f"\n) as v(id, no, lokasi) where p.kode = '{PERIODE}';\n")
# anggota
urut = {}
for k, info in kel.items():
    for i, m in enumerate(sorted(info['anggota'], key=lambda x: x['no']), 1): urut[m['nim']] = i
L.append("-- 3. Anggota (+ nilai yang dilaporkan di sheet sebagai pembanding)\n"
         "insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, nilai_tercatat, huruf_tercatat)\n"
         "select v.kel::uuid, m.orang_id, k.periode_id, v.urutan, v.ce, v.cf\nfrom (values\n" +
         ',\n'.join(f"  ({q(uid(PERIODE, 'kel', m['kel']))}, {q(m['nim'])}, {urut[m['nim']]}, {q(m['ce'])}, {q(m['cf'])})" for m in mhs) +
         "\n) as v(kel, nim, urutan, ce, cf)\njoin core.mahasiswa m on m.nim = v.nim\njoin sipintas.kk_kelompok k on k.id = v.kel::uuid;\n")
# penilaian
pen_rows = []
for (k, kode), t in tugas.items():
    pen_rows.append(f"  ({q(uid(PERIODE, 'pen', k, kode))}, {q(uid(PERIODE, 'kel', k))}, {q(kode)}, {q(t['penilai'])}, {q(t['tanggal'])}, "
                    f"{'false' if (k, kode) in belum else 'true'})")
L.append("-- 4. Penilaian per kelompok × komponen (final, sumber impor_sheet)\n"
         "insert into sipintas.kk_penilaian (id, kelompok_id, komponen_id, penilai_id, tanggal, dikunci, dikirim_at, sumber, catatan)\n"
         "select v.id::uuid, v.kel::uuid, km.id, d.orang_id, v.tgl::date, v.final,\n"
         "       case when v.final then (v.tgl::date + time '12:00') at time zone 'Asia/Jakarta' end, 'impor_sheet',\n"
         "       case when not v.final then 'Skor 0 di sheet dianggap kosong (keputusan 20 Nov 2026); lengkapi lalu kirim.' end\n"
         "from (values\n" + ',\n'.join(pen_rows) +
         "\n) as v(id, kel, kode, penilai, tgl, final)\njoin sipintas.kk_kelompok k on k.id = v.kel::uuid\n"
         "join sipintas.kk_komponen km on km.periode_id = k.periode_id and km.kode = v.kode\n"
         "left join core.dosen d on d.kode_dosen = v.penilai;\n")
# nilai
nil = []
for m in mhs:
    for kode, (skor_cols, *_) in KOMPONEN.items():
        for no, c in enumerate(skor_cols, 1):
            s = skor(isi(m['row'], c))
            if s is None: continue
            nil.append(f"({q(uid(PERIODE, 'pen', m['kel'], kode))},{q(m['nim'])},{q(kode)},{no},{q(s)})")
L.append(f"-- 5. Skor per butir ({len(nil)} skor)\n"
         "insert into sipintas.kk_nilai (penilaian_id, mahasiswa_id, butir_id, skor)\n"
         "select v.pen::uuid, m.orang_id, b.id, v.skor\nfrom (values\n" + ',\n'.join(nil) +
         "\n) as v(pen, nim, kode, no, skor)\njoin core.mahasiswa m on m.nim = v.nim\n"
         "join sipintas.kk_penilaian p on p.id = v.pen::uuid\n"
         "join sipintas.kk_komponen km on km.id = p.komponen_id and km.kode = v.kode\n"
         "join sipintas.kk_butir b on b.komponen_id = km.id and b.no = v.no;\n")
L.append(f"""-- 6. Pemeriksaan
select (select count(*) from sipintas.kk_kelompok k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '{PERIODE}') as kelompok,
       (select count(*) from sipintas.kk_anggota a join sipintas.kk_periode p on p.id = a.periode_id where p.kode = '{PERIODE}') as anggota,
       (select count(*) from sipintas.kk_penilaian x join sipintas.kk_kelompok k on k.id = x.kelompok_id
          join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '{PERIODE}') as penilaian,
       (select count(*) from sipintas.kk_nilai n join sipintas.kk_penilaian x on x.id = n.penilaian_id
          join sipintas.kk_kelompok k on k.id = x.kelompok_id join sipintas.kk_periode p on p.id = k.periode_id
         where p.kode = '{PERIODE}') as skor;
-- harapan: {len(kel)} kelompok, {len(mhs)} anggota, {len(tugas)} penilaian, {len(nil)} skor
commit;
""")
open(os.path.join(OUT, '11_impor_kk.sql'), 'w', encoding='utf-8').write('\n'.join(L))

# ------------------------------------------------------------------ laporan
beda_huruf = [(m, d) for m, d in banding if huruf(m['hitung']) != (m['cf'] or '')]
R = [f"# Laporan impor Kemah Kerja {PERIODE}", "",
     f"Dibuat {datetime.date.today().isoformat()} oleh `tools/bangun_impor_kk.py`. **Data pribadi — jangan di-commit.**", "",
     f"- Mahasiswa: {len(mhs)} · Kelompok: {len(kel)} · Penilaian: {len(tugas)} · Skor: {len(nil)}",
     f"- Nilai dihitung ulang (bobot benar) vs nilai tercatat di sheet (CE): selisih min {min(d for _, d in banding):+.2f}, "
     f"maks {max(d for _, d in banding):+.2f}, rata-rata {sum(d for _, d in banding) / len(banding):+.2f}",
     f"- Huruf berubah bila memakai rumus yang benar: **{len(beda_huruf)}** dari {len(banding)}", ""]
R += ["## Penyebab selisih", "",
      "1. Rumus **Total Shift 3** (BM) di semua baris: `…+4%*BJ*3%*BK+…` — tanda `*` seharusnya `+`. "
      "Bobot k3 4% dan 3% terkali, bukan dijumlah (umumnya menaikkan nilai ±2 poin).",
      "2. Kolom **S** (rerata pre-test alat) diketik manual di beberapa baris dan tidak sama dengan rerata P–R.", ""]
for judul, isi_ in lap.items():
    R += [f"## {judul} ({len(isi_)})", ""] + [f"- {x}" for x in isi_] + [""]
R += [f"## Skor 0 ({len(nol)})", "", f"Dianggap isian kosong (tidak diimpor). {len(belum)} penilaian kelompok dibiarkan draf; "
      "nilai akhir mahasiswa terkait muncul setelah dilengkapi.", ""] + [f"- {x}" for x in nol] + [""]
R += ["## Huruf yang berubah", "", "| No | Kel | NIM | Tercatat | Huruf | Dihitung | Huruf |", "|---|---|---|---|---|---|---|"]
R += [f"| {m['no']} | {m['kel']} | {m['nim']} | {m['ce']:.2f} | {m['cf']} | {m['hitung']:.2f} | {huruf(m['hitung'])} |" for m, _ in beda_huruf]
open(os.path.join(OUT, 'laporan_impor_kk.md'), 'w', encoding='utf-8').write('\n'.join(R) + '\n')
print(f"OK: {len(mhs)} mahasiswa, {len(kel)} kelompok, {len(tugas)} penilaian, {len(nil)} skor; huruf berubah {len(beda_huruf)}")
for judul, isi_ in lap.items(): print(f"  {judul}: {len(isi_)}")
