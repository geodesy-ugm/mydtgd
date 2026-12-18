#!/usr/bin/env python3
"""Bangun SQL impor SIPINTAS PRGG dari spreadsheet "Penilaian PRGG" (Sheet1).

Input  (folder data/):
  * Penilaian PRGG - Sheet1.json — nilai Sheet1 A1:BS (ekspor values API, header 3 baris)
  * dosen.csv                     — kode_dosen,nama,nama_gelar (ekspor core.dosen)
Output (folder ../_impor_lokal/):
  * 12_impor_prgg.sql      — jalankan di SQL Editor SETELAH migrasi 20261120000300_prgg.sql
  * laporan_impor_prgg.md  — ringkasan & hal yang perlu dicek (data pribadi, jangan di-commit)

Kolom Sheet1:
  A No · B Nama · C NIM · D Kelompok · E NIU (=MID(C)) · F Pembimbing (rumus dari N) · G Judul
  H–M tautan (proposal, lap. pendahuluan, lap. antara, lap. akhir, poster, produk)
  N–P kode dosen Pembimbing / Penguji 1 / Penguji 2
  V/W tanggal & nama Pembimbing, X–AH 11 butir, AI rerata (=SUM/11)
  AJ/AK tanggal & nama Penguji 1, AL–AV 11 butir, AW rerata
  AX/AY tanggal & nama Penguji 2, AZ–BJ 11 butir, BK rerata
  BN nilai akhir (=50%·AI + 25%·AW + 25%·BK), BO huruf, BQ–BS email (rumus IF dari N–P)
Keputusan Calvin 20 Nov 2026:
  * No 17 (kel. 4) berstatus "mundur": skor sheet-nya tidak diimpor (dicatat di catatan anggota).
  * Skor 0 lainnya (No 103, kel. 23) = nilai sungguhan, diimpor apa adanya.
  * NIM salah ketik di sheet dikoreksi lewat KOREKSI_NIM (dicocokkan dengan NIU & nama di core).
Aman dijalankan ulang: data impor periode 2025/2026 dihapus lalu dibuat ulang (selama periode belum dikunci).
"""
import collections, csv, datetime, json, os, re, uuid

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
OUT = os.path.join(BASE, '..', '_impor_lokal'); os.makedirs(OUT, exist_ok=True)
PERIODE = '2025/2026'
NS = uuid.UUID('7c41d9e2-5b3a-4f08-9e6d-1a2b3c4d5e6f')
lap = collections.defaultdict(list)

MUNDUR = {17: 'Mundur (keputusan Calvin 20 Nov 2026): sheet hanya berisi skor Pembimbing butir 1 = 82, butir 2–11 = 0; '
              'Penguji 1 & 2 kosong. Skor tidak diimpor.'}
KOREKSI_NIM = {'22/503360/TK/55010': '22/503460/TK/55010'}   # Firsty Tisa Syahdilla: salah ketik di sheet (core: 503460)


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


# komponen → (kolom skor, kolom kode penilai, kolom nama penilai, kolom tanggal, kolom rerata sheet)
KOMPONEN = collections.OrderedDict([
    ('pembimbing', (cols('X', 'AH'),  'N', 'W',  'V',  'AI')),
    ('penguji1',   (cols('AL', 'AV'), 'O', 'AK', 'AJ', 'AW')),
    ('penguji2',   (cols('AZ', 'BJ'), 'P', 'AY', 'AX', 'BK')),
])
BOBOT = {'pembimbing': 50, 'penguji1': 25, 'penguji2': 25}
TAUTAN = [('H', 'link_proposal'), ('I', 'link_lap_pendahuluan'), ('J', 'link_lap_antara'),
          ('K', 'link_lap_akhir'), ('L', 'link_poster'), ('M', 'link_produk')]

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
vals = json.load(open(os.path.join(DATA, 'Penilaian PRGG - Sheet1.json'), encoding='utf-8'))['values']


def isi(row, c):
    i = col(c)
    return row[i] if i < len(row) else None


def teks(row, c):
    return re.sub(r'\s+', ' ', str(isi(row, c) or '')).strip()


mhs, kel = [], collections.OrderedDict()
for r in vals[3:]:
    if not teks(r, 'C'): continue
    nim0 = norm_nim(isi(r, 'C'))
    if not nim0:
        lap['NIM tidak valid (dilewati)'].append(f"No {isi(r, 'A')}: {isi(r, 'C')}"); continue
    nim = KOREKSI_NIM.get(nim0, nim0)
    if nim != nim0:
        lap['NIM dikoreksi'].append(f"No {isi(r, 'A')} {teks(r, 'B')}: {nim0} → {nim}")
    no = int(teks(r, 'A'))
    k = int(teks(r, 'D'))
    bn, bo = angka(isi(r, 'BN')), (teks(r, 'BO') or None)
    mhs.append(dict(no=no, nim=nim, nama=teks(r, 'B'), kel=k, row=r, bn=bn, bo=bo,
                    status='mundur' if no in MUNDUR else 'aktif', catatan=MUNDUR.get(no)))
    kel.setdefault(k, dict(anggota=[]))['anggota'].append(mhs[-1])

# judul & tautan per kelompok (baris pertama yang terisi; periksa keseragaman)
for k, info in kel.items():
    for c, kol in [('G', 'judul')] + TAUTAN:
        v = [teks(m['row'], c) for m in info['anggota'] if teks(m['row'], c)]
        if len(set(v)) > 1: lap['Isian kelompok tidak seragam'].append(f'Kelompok {k} {kol}: {set(v)}')
        val = v[0] if v else None
        if kol != 'judul' and val and not re.match(r'^https?://', val, re.I):
            lap['Tautan tidak valid (dikosongkan)'].append(f'Kelompok {k} {kol}: {val}'); val = None
        info[kol] = val

# penugasan & tanggal per kelompok per komponen
tugas = {}
for k, info in kel.items():
    for kode, (skor_cols, ckode, cnama, ctgl, _) in KOMPONEN.items():
        kodes = {teks(m['row'], ckode).upper() for m in info['anggota']} - {''}
        namas = {teks(m['row'], cnama) for m in info['anggota']} - {''}
        tgls = {tanggal(isi(m['row'], ctgl)) for m in info['anggota']} - {None}
        kd = next(iter(kodes)) if len(kodes) == 1 else None
        dari_nama = dosen_dari(next(iter(namas))) if len(namas) == 1 else None
        pen = kd if kd in KODE else dari_nama
        if kd and dari_nama and kd != dari_nama:
            lap['Kode penilai ≠ nama penilai di sheet'].append(f'Kelompok {k} {kode}: kode {kd}, nama → {dari_nama} (dipakai kode)')
        if namas and not dari_nama:
            lap['Nama penilai di sheet tidak dikenali (dipakai kode)'].append(f'Kelompok {k} {kode}: {namas}')
        if not pen:
            lap['Penilai tidak dikenali'].append(f'Kelompok {k} {kode}: kode "{kodes}", nama "{namas}"')
        if len(kodes) > 1 or len(namas) > 1:
            lap['Penilai tidak seragam dalam kelompok'].append(f'Kelompok {k} {kode}: {kodes} {namas}')
        if len(tgls) > 1:
            lap['Tanggal tidak seragam dalam kelompok'].append(f'Kelompok {k} {kode}: {sorted(tgls)}')
        tugas[(k, kode)] = dict(penilai=pen, tanggal=sorted(tgls)[0] if tgls else None)
    pens = [tugas[(k, kd)]['penilai'] for kd in KOMPONEN]
    if len(set(pens)) < len(pens):
        lap['Dosen yang sama memegang dua peran'].append(f'Kelompok {k}: {pens}')

# ------------------------------------------------------------------ periksa nilai & rumus sheet
banding, nol, belum = [], [], set()
for m in mhs:
    total, kosong = 0, []
    m['skor'] = {}
    for kode, (skor_cols, _, _, _, crerata) in KOMPONEN.items():
        sk = [angka(isi(m['row'], c)) for c in skor_cols]
        z = [n for n, s in enumerate(sk, 1) if s == 0]
        if z and m['status'] == 'aktif':
            nol.append(f"No {m['no']} (kel {m['kel']}) {kode}: skor 0 di butir {', '.join(map(str, z))} (diimpor sebagai 0)")
        if m['status'] != 'aktif':
            continue
        m['skor'][kode] = sk
        if any(s is None for s in sk):
            kosong.append(kode); belum.add((m['kel'], kode)); continue
        rr = angka(isi(m['row'], crerata))
        if rr is not None and abs(rr - sum(sk) / len(sk)) > 0.01:
            lap['Rerata sheet ≠ rerata butir'].append(f"No {m['no']} {kode}: sheet {rr:.2f}, butir {sum(sk) / len(sk):.2f}")
        total += BOBOT[kode] * sum(sk) / len(sk) / 100
    m['hitung'] = None if kosong or m['status'] != 'aktif' else round(total, 2)
    if kosong: lap['Nilai tidak lengkap (penilaian dibiarkan draf)'].append(f"No {m['no']} (kel {m['kel']}): {kosong}")
    if m['hitung'] is not None and m['bn'] is not None:
        banding.append((m, m['hitung'] - m['bn']))

# ------------------------------------------------------------------ SQL
uid = lambda *a: str(uuid.uuid5(NS, '|'.join(map(str, a))))
L = [f"""-- =====================================================================
-- Impor SIPINTAS PRGG {PERIODE} dari spreadsheet "Penilaian PRGG" (Sheet1)
-- Dibuat oleh tools/bangun_impor_prgg.py pada {datetime.date.today().isoformat()}.
-- DATA PRIBADI & NILAI — jangan di-commit / di-upload ke server.
-- Jalankan SETELAH migrasi 20261120000300_prgg.sql. Aman dijalankan ulang.
-- =====================================================================
begin;
set constraints all deferred;
do $$
declare v_per uuid := (select id from sipintas.prgg_periode where kode = '{PERIODE}');
begin
  if v_per is null then raise exception 'Periode {PERIODE} belum ada: jalankan migrasi PRGG dulu.'; end if;
  if (select dikunci from sipintas.prgg_periode where id = v_per) then raise exception 'Periode {PERIODE} sudah dikunci.'; end if;
  -- bersihkan impor sebelumnya (urutan: nilai → penilaian → anggota → kelompok)
  delete from sipintas.prgg_nilai n using sipintas.prgg_penilaian p, sipintas.prgg_kelompok k
   where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id = v_per;
  delete from sipintas.prgg_penilaian p using sipintas.prgg_kelompok k where p.kelompok_id = k.id and k.periode_id = v_per;
  delete from sipintas.prgg_anggota where periode_id = v_per;
  delete from sipintas.prgg_kelompok where periode_id = v_per;
end $$;

-- 1. Mahasiswa yang belum terdaftar di core.mahasiswa (dibuat tanpa email)
do $$
declare r record; v_id uuid;
begin
  for r in select * from (values
"""]
L.append(',\n'.join(f"    ({q(m['nim'])}, {q(m['nama'])})" for m in mhs))
L.append(f"""  ) as d(nim, nama) where not exists (select 1 from core.mahasiswa x where x.nim = d.nim) loop
    insert into core.orang (email, nama, catatan) values (null, r.nama, 'Dibuat oleh impor PRGG {PERIODE}')
    returning id into v_id;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
    values (v_id, r.nim, (2000 + left(r.nim, 2)::int)::smallint, 'S1');
  end loop;
end $$;
""")
kcols = ['judul'] + [k for _, k in TAUTAN]
L.append(f"-- 2. Kelompok (judul & tautan)\ninsert into sipintas.prgg_kelompok (id, periode_id, no, {', '.join(kcols)})\n"
         f"select v.id::uuid, p.id, v.no, {', '.join('v.' + c for c in kcols)}\nfrom sipintas.prgg_periode p, (values\n" +
         ',\n'.join(f"  ({q(uid(PERIODE, 'kel', k))}, {k}, " + ', '.join(q(info[c]) for c in kcols) + ")" for k, info in kel.items()) +
         f"\n) as v(id, no, {', '.join(kcols)}) where p.kode = '{PERIODE}';\n")
urut = {}
for k, info in kel.items():
    for i, m in enumerate(sorted(info['anggota'], key=lambda x: x['no']), 1): urut[m['nim']] = i
L.append("-- 3. Anggota (+ nilai yang dilaporkan sheet BN/BO sebagai pembanding)\n"
         "insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, status, nilai_tercatat, huruf_tercatat, catatan)\n"
         "select v.kel::uuid, m.orang_id, k.periode_id, v.urutan, v.status, v.bn, v.bo, v.catatan\nfrom (values\n" +
         ',\n'.join(f"  ({q(uid(PERIODE, 'kel', m['kel']))}, {q(m['nim'])}, {urut[m['nim']]}, {q(m['status'])}, {q(m['bn'])}, {q(m['bo'])}, {q(m['catatan'])})"
                    for m in mhs) +
         "\n) as v(kel, nim, urutan, status, bn, bo, catatan)\njoin core.mahasiswa m on m.nim = v.nim\n"
         "join sipintas.prgg_kelompok k on k.id = v.kel::uuid;\n")
pen_rows = []
for (k, kode), t in tugas.items():
    pen_rows.append(f"  ({q(uid(PERIODE, 'pen', k, kode))}, {q(uid(PERIODE, 'kel', k))}, {q(kode)}, {q(t['penilai'])}, {q(t['tanggal'])}, "
                    f"{'false' if (k, kode) in belum else 'true'})")
L.append("-- 4. Penilaian per kelompok × peran (final bila lengkap, sumber impor_sheet)\n"
         "insert into sipintas.prgg_penilaian (id, kelompok_id, komponen_id, penilai_id, tanggal, dikunci, dikirim_at, sumber, catatan)\n"
         "select v.id::uuid, v.kel::uuid, km.id, d.orang_id, v.tgl::date, v.final,\n"
         "       case when v.final then (coalesce(v.tgl::date, date '2026-01-28') + time '12:00') at time zone 'Asia/Jakarta' end, 'impor_sheet',\n"
         "       case when v.tgl is null then 'Tanggal penilaian tidak tercatat di sheet.' end\n"
         "from (values\n" + ',\n'.join(pen_rows) +
         "\n) as v(id, kel, kode, penilai, tgl, final)\njoin sipintas.prgg_kelompok k on k.id = v.kel::uuid\n"
         "join sipintas.prgg_komponen km on km.periode_id = k.periode_id and km.kode = v.kode\n"
         "join core.dosen d on d.kode_dosen = v.penilai;\n")
nil = []
for m in mhs:
    for kode, sk in m['skor'].items():
        for no, s in enumerate(sk, 1):
            if s is None: continue
            nil.append(f"({q(uid(PERIODE, 'pen', m['kel'], kode))},{q(m['nim'])},{no},{q(s)})")
L.append(f"-- 5. Skor per butir ({len(nil)} skor)\n"
         "insert into sipintas.prgg_nilai (penilaian_id, mahasiswa_id, butir_id, skor)\n"
         "select v.pen::uuid, m.orang_id, b.id, v.skor\nfrom (values\n" + ',\n'.join(nil) +
         "\n) as v(pen, nim, no, skor)\njoin core.mahasiswa m on m.nim = v.nim\n"
         "join sipintas.prgg_penilaian p on p.id = v.pen::uuid\n"
         "join sipintas.prgg_kelompok k on k.id = p.kelompok_id\n"
         "join sipintas.prgg_butir b on b.periode_id = k.periode_id and b.no = v.no;\n")
L.append(f"""-- 6. Pemeriksaan
select (select count(*) from sipintas.prgg_kelompok k join sipintas.prgg_periode p on p.id = k.periode_id where p.kode = '{PERIODE}') as kelompok,
       (select count(*) from sipintas.prgg_anggota a join sipintas.prgg_periode p on p.id = a.periode_id where p.kode = '{PERIODE}') as anggota,
       (select count(*) from sipintas.prgg_penilaian x join sipintas.prgg_kelompok k on k.id = x.kelompok_id
          join sipintas.prgg_periode p on p.id = k.periode_id where p.kode = '{PERIODE}') as penilaian,
       (select count(*) from sipintas.prgg_nilai n join sipintas.prgg_penilaian x on x.id = n.penilaian_id
          join sipintas.prgg_kelompok k on k.id = x.kelompok_id join sipintas.prgg_periode p on p.id = k.periode_id
         where p.kode = '{PERIODE}') as skor;
-- harapan: {len(kel)} kelompok, {len(mhs)} anggota, {len(tugas)} penilaian, {len(nil)} skor
commit;
""")
open(os.path.join(OUT, '12_impor_prgg.sql'), 'w', encoding='utf-8').write('\n'.join(L))

# ------------------------------------------------------------------ laporan
beda_huruf = [(m, d) for m, d in banding if huruf(m['hitung']) != (m['bo'] or '')]
d_ = [d for _, d in banding]
R = [f"# Laporan impor PRGG {PERIODE}", "",
     f"Dibuat {datetime.date.today().isoformat()} oleh `tools/bangun_impor_prgg.py`. **Data pribadi — jangan di-commit.**", "",
     f"- Mahasiswa: {len(mhs)} (mundur {sum(m['status'] == 'mundur' for m in mhs)}) · Kelompok: {len(kel)} · "
     f"Penilaian: {len(tugas)} (draf {len(belum)}) · Skor: {len(nil)}",
     f"- Nilai dihitung ulang vs nilai tercatat (BN): selisih min {min(d_):+.2f}, maks {max(d_):+.2f}; "
     f"huruf berubah **{len(beda_huruf)}** dari {len(banding)}", ""]
for judul, isi_ in lap.items():
    R += [f"## {judul} ({len(isi_)})", ""] + [f"- {x}" for x in isi_] + [""]
R += [f"## Skor 0 ({len(nol)})", "", "Keputusan 20 Nov 2026: nilai sungguhan (kecuali anggota mundur).", ""] + [f"- {x}" for x in nol] + [""]
if beda_huruf:
    R += ["## Huruf yang berubah", "", "| No | Kel | NIM | Tercatat | Huruf | Dihitung | Huruf |", "|---|---|---|---|---|---|---|"]
    R += [f"| {m['no']} | {m['kel']} | {m['nim']} | {m['bn']:.2f} | {m['bo']} | {m['hitung']:.2f} | {huruf(m['hitung'])} |" for m, _ in beda_huruf]
open(os.path.join(OUT, 'laporan_impor_prgg.md'), 'w', encoding='utf-8').write('\n'.join(R) + '\n')
print(f"OK: {len(mhs)} mahasiswa, {len(kel)} kelompok, {len(tugas)} penilaian ({len(belum)} draf), {len(nil)} skor; "
      f"selisih nilai {min(d_):+.2f}..{max(d_):+.2f}; huruf berubah {len(beda_huruf)}")
for judul, isi_ in lap.items(): print(f"  {judul}: {len(isi_)}")
