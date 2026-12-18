#!/usr/bin/env python3
"""Sinkron SIPINTAS Tesis dari spreadsheet "Penilaian Tesis" (MyDTGD v1) ke Supabase.

Selama dosen masih menilai di sheet lama, jalankan ini untuk MEMERIKSA apakah semua data sheet
(baris baru maupun nilai/jadwal/status yang berubah) sudah ada di Supabase, lalu memasukkannya:

  python supabase/tools/sinkron_tesis.py "<ekspor Penilaian Tesis>" [--catatan "<ekspor Catatan Tesis>"]

Ekspor: Google Sheets → File → Download → Microsoft Excel (.xlsx) atau Comma-separated values (.csv)
untuk tab Sheet1 (ekspor multi-tab berawalan "## Sheet name:" juga bisa; yang dipakai Sheet1).
Butuh data/dosen.csv (kode_dosen,nama,nama_gelar) — sama dengan impor awal.

Keluaran (BERISI DATA PRIBADI & NILAI — jangan di-commit / diunggah ke server):
  supabase/_impor_lokal/20_sinkron_tesis_cek.sql       → jalankan dulu di SQL Editor: hanya MELAPORKAN perbedaan
  supabase/_impor_lokal/20_sinkron_tesis_terapkan.sql  → menerapkan (tambah/perbarui; tidak menghapus)
  supabase/_impor_lokal/laporan_sinkron_tesis.md       → temuan saat membaca sheet
Butuh migrasi 20261125001300_tesis_pendaftaran_sinkron.sql di Supabase.

Aturan membaca sheet SAMA dengan impor awal (tools/bangun_impor_tesis.py, keputusan Calvin 19 Nov 2026):
pembimbing utama = Penguji 2 (bobot 0,5) di proposal/seminar/publikasi; butir 0 = tidak diisi;
Sidang Akhir dengan ketiga nilai lengkap = Selesai.
"""
import csv, io, json, re, os, sys, collections, datetime

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
OUT = os.path.join(BASE, '..', '_impor_lokal')
os.makedirs(OUT, exist_ok=True)
lap = collections.defaultdict(list)

args = [a for i, a in enumerate(sys.argv[1:], 1) if not a.startswith('--') and sys.argv[i - 1] != '--catatan']
if not args:
    sys.exit(__doc__)
FILE_NILAI = args[0]
FILE_CATATAN = sys.argv[sys.argv.index('--catatan') + 1] if '--catatan' in sys.argv else None

# ------------------------------------------------------------------ dosen
dosen = [d for d in csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8-sig')) if d.get('nama_gelar')]
KODE = {d['kode_dosen'].strip(): d for d in dosen}
ALIAS = {'YKL': 'YLK', 'YUL': 'YLK'}

def tok(s):
    s = s.lower().replace('’', '').replace("'", '').replace('`', '').replace(';', ' ')
    s = s.split(',')[0]
    s = re.sub(r'[^a-z ]', ' ', s)
    return [w for w in s.split() if w not in {'prof', 'dr', 'ir', 'eng', 'st', 'mt', 'msc', 'i'}]

DTOK = {k: tok(d['nama']) for k, d in KODE.items()}

def dosen_dari(teks):
    t = (str(teks) if teks is not None else '').strip()
    if not t: return None
    u = t.upper()
    if u in KODE: return u
    if u in ALIAS: return ALIAS[u]
    m = re.search(r'\(\s*([A-Za-z]{3})\s*\)[\s.]*$', t)          # "… (CAR)"
    if m and m[1].upper() in KODE: return m[1].upper()
    tt = tok(t)
    if not tt: return None
    joined = ''.join(tt)
    hit = [k for k, dt in DTOK.items() if dt and (all(w in tt for w in dt) or ''.join(dt) in joined)]
    return hit[0] if len(hit) == 1 else None

# ------------------------------------------------------------------ util (sama dengan bangun_impor_tesis.py)
BULAN = {'januari': 1, 'februari': 2, 'pebruari': 2, 'maret': 3, 'april': 4, 'mei': 5, 'juni': 6, 'juli': 7,
         'agustus': 8, 'september': 9, 'oktober': 10, 'november': 11, 'nopember': 11, 'desember': 12}

def tanggal(v):
    if v is None or v == '': return None
    if isinstance(v, (datetime.datetime, datetime.date)): return v.strftime('%Y-%m-%d')
    m = re.match(r'^\s*(\d{1,2})\s*([A-Za-z]+)\s*(\d{4})\s*$', str(v))
    if m and m[2].lower() in BULAN:
        return f'{int(m[3]):04d}-{BULAN[m[2].lower()]:02d}-{int(m[1]):02d}'
    m = re.match(r'^\s*(\d{4})-(\d{2})-(\d{2})', str(v))
    if m: return f'{m[1]}-{m[2]}-{m[3]}'
    return None

def norm_nim(s):
    s = re.sub(r'\s', '', str(s or '')).upper()
    m = re.match(r'^(\d{2})/?(\d{6})/?([A-Z]{2,4})/?(\d{5})$', s)
    return f'{m[1]}/{m[2]}/{m[3]}/{m[4]}' if m else None

def teks(v):
    if v is None: return None
    s = re.sub(r'\s+', ' ', str(v)).strip()
    return s or None

def angka(v):
    if v is None or v == '': return None
    try: return float(str(v).replace(',', '.'))
    except ValueError: return None

def tautan(v):
    s = teks(v)
    return s if s and s.startswith('https://') else None

def isi(row, i):
    return row[i] if i < len(row) else None

# ------------------------------------------------------------------ baca sheet (xlsx / csv / ekspor multi-tab)
def baca(path, tab='Sheet1'):
    if path.lower().endswith(('.xlsx', '.xlsm')):
        import openpyxl
        wb = openpyxl.load_workbook(path, data_only=True, read_only=True)
        ws = wb[tab] if tab in wb.sheetnames else wb[wb.sheetnames[0]]
        return [list(r) for r in ws.iter_rows(values_only=True)]
    t = open(path, encoding='utf-8-sig').read()
    if t.startswith('## Sheet name:'):
        bagian = re.split(r'^## Sheet name: (.*)$', t, flags=re.M)
        tabs = {bagian[i].strip(): bagian[i + 1] for i in range(1, len(bagian), 2)}
        t = tabs.get(tab) or next(iter(tabs.values()))
    return list(csv.reader(io.StringIO(t.lstrip('\n'))))

def data_mulai(raw, kol_no=1, kol_isi=2):
    """Lewati baris judul: baris data pertama = kolom No berisi angka dan kolom berikutnya terisi."""
    for i, r in enumerate(raw):
        no = teks(isi(r, kol_no))
        if no and re.fullmatch(r'\d+(\.0+)?', no) and teks(isi(r, kol_isi)):
            return i
    return len(raw)

def gabung_baris_patah(raw):
    """Sel berisi baris baru yang tidak dikutip memecah satu baris sheet menjadi beberapa baris CSV."""
    hasil = []
    for r in raw:
        no = teks(isi(r, 1))
        if hasil and no and not re.fullmatch(r'\d+(\.0+)?', no) and not teks(isi(r, 0)) and isinstance(isi(r, 1), str):
            prev = hasil[-1]
            prev[-1] = (prev[-1] or '') + '\n' + (r[0] or '')
            prev.extend(r[1:])
            lap['Baris terpecah digabung (sel berisi baris baru)'].append(f'No {prev[1]} · {prev[2]}')
        else:
            hasil.append(list(r))
    return hasil

raw = baca(FILE_NILAI)
raw = raw[data_mulai(raw):]
if not FILE_NILAI.lower().endswith(('.xlsx', '.xlsm')):
    raw = gabung_baris_patah(raw)
rows = [r for r in raw if teks(isi(r, 2))]

CATATAN = {}
if FILE_CATATAN:
    cr = baca(FILE_CATATAN)
    cr = cr[min(2, len(cr)):] if FILE_CATATAN.lower().endswith(('.xlsx', '.xlsm')) else cr
    for r in cr:
        n = norm_nim(isi(r, 2))
        if not n: continue
        p = dict(zip(['judul', 'metode', 'penulisan', 'saran'], [teks(isi(r, i)) for i in range(5, 9)]))
        a = dict(zip(['judul', 'metode', 'penulisan', 'saran'], [teks(isi(r, i)) for i in range(10, 14)]))
        CATATAN[n] = {'proposal': p if any(p.values()) else None, 'akhir': a if any(a.values()) else None}

STATUS = {'proposal': 'seminar_proposal', 'sidang akhir': 'seminar_akhir', 'selesai': 'selesai'}
JENIS_PUB = [('jurnal internasional', 'jurnal_internasional'), ('sinta 1', 'jurnal_sinta_1_2'),
             ('sinta 3', 'jurnal_sinta_3_4'), ('jurnal nasional', 'jurnal_nasional'),
             ('konferensi/seminar internasional', 'konferensi_internasional'),
             ('konferensi/seminar nasional', 'konferensi_nasional')]
STATUS_PUB = {'submitted', 'diterima', 'dipublikasikan', 'dipresentasikan'}
# tahap → kolom (indeks 0) kode penguji, blok nilai per penilai, jumlah butir, NA sheet, tanggal
TAHAP = {
    'proposal':  dict(kode=(6, 7, 8),    blok=(21, 33, 45),  butir=10, na=57,  tgl=16),
    'akhir':     dict(kode=(11, 12, 13), blok=(97, 108, 119), butir=9, na=130, tgl=17),
    'publikasi': dict(kode=(11, 12, 13), blok=(59, 71, 83),  butir=10, na=95,  tgl=17),
}
PERAN = ('ketua', 'penguji1', 'penguji2')
NAMA_TAHAP = {'proposal': 'proposal', 'akhir': 'seminar', 'publikasi': 'publikasi'}

data, nim_terpakai = [], {}
for r in rows:
    no = teks(isi(r, 1)); nama = teks(isi(r, 2))
    if no and re.fullmatch(r'\d+(\.0+)?', no): no = str(int(float(no)))
    ket = f'No {no} ({nama})'
    nim = norm_nim(isi(r, 3))
    if not nim:
        lap['NIM tidak valid — baris dilewati'].append(f'{ket}: "{isi(r, 3)}"'); continue
    if nim in nim_terpakai:
        lap['NIM ganda — baris kedua dilewati'].append(f'{ket} sama dengan No {nim_terpakai[nim]}'); continue
    nim_terpakai[nim] = no

    st_sheet = (teks(isi(r, 0)) or '').lower()
    status = STATUS.get(st_sheet)
    if not status:
        lap['Status tidak dikenal → seminar_proposal'].append(f'{ket}: "{isi(r, 0)}"'); status = 'seminar_proposal'

    e_pb, f_jd = teks(isi(r, 4)), teks(isi(r, 5))
    pb = dosen_dari(e_pb)
    if pb is None and dosen_dari(f_jd):
        lap['Kolom Pembimbing & Judul tertukar → diperbaiki'].append(ket)
        pb, f_jd = dosen_dari(f_jd), e_pb
    if pb is None:
        lap['Pembimbing tidak dikenali'].append(f'{ket}: "{e_pb}"')

    t = dict(nim=nim, nama=nama, status=status, no_urut=int(float(no)) if no else None,
             judul_proposal=f_jd, judul_akhir=teks(isi(r, 10)),
             link_proposal=tautan(isi(r, 9)), link_naskah=tautan(isi(r, 15)),
             pembimbing=pb, catatan_admin=[], ujian=[], publikasi=None)

    jp_raw, sp_raw, venue = teks(isi(r, 18)), (teks(isi(r, 19)) or '').lower(), teks(isi(r, 20))
    jp = next((k for pola, k in JENIS_PUB if jp_raw and pola in jp_raw.lower()), None)
    if jp or sp_raw or venue or tautan(isi(r, 14)):
        t['publikasi'] = dict(jenis=jp, status=sp_raw if sp_raw in STATUS_PUB else None,
                              venue=venue, link=tautan(isi(r, 14)))

    for tahap, c in TAHAP.items():
        kode = [dosen_dari(isi(r, i)) for i in c['kode']]
        for i, k in zip(c['kode'], kode):
            if teks(isi(r, i)) and not k:
                lap['Kode penguji tidak dikenali'].append(f'{ket} {NAMA_TAHAP[tahap]}: "{isi(r, i)}"')
        blok = []
        for j, b in enumerate(c['blok']):
            nm = teks(isi(r, b))
            sk = [angka(isi(r, b + 1 + i)) for i in range(c['butir'])]
            rata = angka(isi(r, b + 1 + c['butir']))
            penilai = dosen_dari(nm) if nm else None
            if nm and not penilai:
                lap['Nama penilai tidak dikenali'].append(f'{ket} {NAMA_TAHAP[tahap]} {PERAN[j]}: "{nm}"')
            sk = [None if v in (None, 0) else v for v in sk]
            blok.append(dict(penilai=penilai, skor=sk, ada=any(v is not None for v in sk), rata=rata))
        dinilai = [b for b in blok if b['ada'] or (b['rata'] and b['rata'] > 0)]
        if all(kode):
            panel = list(kode)
            for j, b in enumerate(blok):
                if b['penilai'] and b['penilai'] not in panel and (b['ada'] or b['rata']):
                    panel[j] = b['penilai']
            for j, b in enumerate(blok):
                if b['penilai'] is None: b['penilai'] = panel[j]
        else:
            panel = [b['penilai'] or k for b, k in zip(blok, kode)]
            for j, b in enumerate(blok):
                if b['penilai'] is None: b['penilai'] = panel[j]
        if not any(panel): continue
        if tahap != 'proposal' and status == 'seminar_proposal' and not dinilai:
            continue

        peran_baru = dict(zip(PERAN, panel))
        if pb and pb in panel and panel[0] != pb:
            lain = [p for p in panel if p != pb and p != panel[0]]
            peran_baru = {'ketua': panel[0], 'penguji1': lain[0] if lain else None, 'penguji2': pb}
        orang_ke_peran = {v: k for k, v in peran_baru.items() if v}

        nilai = {}
        for j, b in enumerate(blok):
            if not b['penilai']: continue
            pr = orang_ke_peran.get(b['penilai'], PERAN[j])
            if b['ada']:
                nilai[pr] = dict(skor=b['skor'], lama=b['rata'])
            elif b['rata'] and b['rata'] > 0:
                nilai[pr] = dict(skor=None, lama=b['rata'])
        lengkap = len(nilai) == 3
        tahap_lewat = (tahap == 'proposal' and status in ('seminar_akhir', 'selesai')) or status == 'selesai'
        u = dict(tahap=tahap, tanggal=tanggal(isi(r, c['tgl'])), status='selesai' if (lengkap or tahap_lewat) else 'dijadwalkan',
                 penguji={k: v for k, v in peran_baru.items() if v}, nilai=nilai)
        if teks(isi(r, c['tgl'])) and not u['tanggal']:
            lap['Tanggal tidak terbaca'].append(f'{ket} {NAMA_TAHAP[tahap]}: "{isi(r, c["tgl"])}"')
        cat = CATATAN.get(nim, {}).get('akhir' if tahap == 'akhir' else 'proposal') if tahap != 'publikasi' else None
        if cat: u['catatan'] = cat
        t['ujian'].append(u)

    if status == 'seminar_akhir' and len([u for u in t['ujian'] if len(u['nilai']) == 3]) == 3:
        lap['Status Sidang Akhir padahal ketiga nilai lengkap → Selesai (keputusan 19 Nov)'].append(ket)
        t['status'] = 'selesai'
        for u in t['ujian']: u['status'] = 'selesai'
    t['catatan_admin'] = ' '.join(t['catatan_admin']) or None
    data.append(t)

# ------------------------------------------------------------------ SQL + laporan
js = json.dumps(data, ensure_ascii=False)
assert '$json$' not in js
def sql(terapkan):
    return f"""-- Sinkron SIPINTAS Tesis dari sheet "Penilaian Tesis" — {'TERAPKAN' if terapkan else 'CEK (tidak mengubah apa pun)'}
-- Dibuat {datetime.datetime.now():%Y-%m-%d %H:%M} oleh supabase/tools/sinkron_tesis.py dari {os.path.basename(FILE_NILAI)}.
-- BERISI DATA PRIBADI & NILAI: jangan di-commit / diunggah ke server. Hapus setelah dipakai.
-- Hasil: satu baris per mahasiswa yang berbeda (baru / ubah / konflik / galat / no_urut / hanya_di_sipintas).
-- Tidak ada baris hasil = semua data sheet sudah ada & sama di Supabase.
select * from private.sinkron_sheet_tesis($json${js}$json$::jsonb, {'true' if terapkan else 'false'})
order by case aksi when 'galat' then 0 when 'konflik' then 1 when 'baru' then 2 when 'ubah' then 3 when 'no_urut' then 5 else 4 end, nim;
"""
open(os.path.join(OUT, '20_sinkron_tesis_cek.sql'), 'w', encoding='utf-8').write(sql(False))
open(os.path.join(OUT, '20_sinkron_tesis_terapkan.sql'), 'w', encoding='utf-8').write(sql(True))
L = ['# Laporan baca sheet — sinkron SIPINTAS Tesis', '',
     f'Dibuat {datetime.datetime.now():%Y-%m-%d %H:%M}. Sumber: {os.path.basename(FILE_NILAI)} ({len(rows)} baris berisi)' +
     (f', catatan: {os.path.basename(FILE_CATATAN)}' if FILE_CATATAN else ' (tanpa Catatan Tesis — catatan revisi tidak dibandingkan)') + '.', '',
     f'- Tesis terbaca: **{len(data)}**',
     '- Status: ' + ', '.join(f'{k} {v}' for k, v in collections.Counter(t['status'] for t in data).most_common()),
     f'- Ujian: {sum(len(t["ujian"]) for t in data)} · penilaian: {sum(len(u["nilai"]) for t in data for u in t["ujian"])}', '']
for k, v in lap.items():
    L.append(f'## {k} ({len(v)})'); L += [f'- {x}' for x in v]; L.append('')
open(os.path.join(OUT, 'laporan_sinkron_tesis.md'), 'w', encoding='utf-8').write('\n'.join(L))
print('\n'.join(L[:7])); print({k: len(v) for k, v in lap.items()})
print('→', os.path.normpath(os.path.join(OUT, '20_sinkron_tesis_cek.sql')))
