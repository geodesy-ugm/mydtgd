#!/usr/bin/env python3
"""Bangun SQL impor SIPINTAS Tesis dari ekspor spreadsheet.

Input  (folder data/):
  * Penilaian Tesis.xlsx   — Sheet1 (139 kolom A–EI, header 2 baris)
  * Catatan Tesis.xlsx     — Sheet1 (revisi proposal F–I, revisi seminar K–N)
  * dosen.csv              — kode_dosen,nama,nama_gelar (ekspor core.dosen)
Output (folder out/):
  * 09_impor_tesis.sql     — jalankan SETELAH migrasi 08 (aman dijalankan ulang)
  * laporan_impor_tesis.md — temuan + perbandingan nilai lama vs baru (bila --db)

Aturan (keputusan Calvin 19 Nov 2026):
  * Pembimbing utama selalu Penguji 2 (bobot 0,5) di proposal, seminar, publikasi.
    Panel lama disusun ulang per ORANG: pembimbing → penguji2, ketua tetap ketua,
    anggota lain → penguji1. Bila pembimbing = ketua atau tidak ada di panel,
    susunan sheet dipertahankan dan dilaporkan.
  * Nilai dihitung ulang dari butir; butir 0 = tidak diisi (NULL).
  * Penilai tanpa butir sama sekali tetapi ada rerata tertulis → nilai lama
    disimpan tanpa rincian butir (dilaporkan).

Pemakaian:
  python3 bangun_impor_tesis.py                       # hanya membuat SQL + laporan temuan
  python3 bangun_impor_tesis.py --db "psql -h … -d t" # + jalankan di DB uji & bandingkan nilai
"""
import csv, json, re, os, sys, glob, subprocess, collections, datetime
from decimal import Decimal, ROUND_HALF_UP
import openpyxl

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data'); OUT = os.path.join(BASE, 'out')
os.makedirs(OUT, exist_ok=True)
lap = collections.defaultdict(list)

def cari(pola):
    f = sorted(glob.glob(os.path.join(DATA, pola)))
    if not f: sys.exit(f'File tidak ditemukan: data/{pola}')
    return f[0]

# ------------------------------------------------------------------ dosen
dosen = [d for d in csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8')) if d['nama_gelar']]
KODE = {d['kode_dosen']: d for d in dosen}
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
    tt = tok(t)
    if not tt: return None
    joined = ''.join(tt)
    hit = [k for k, dt in DTOK.items() if dt and (all(w in tt for w in dt) or ''.join(dt) in joined)]
    if len(hit) == 1: return hit[0]
    return None

# ------------------------------------------------------------------ util
BULAN = {'januari': 1, 'februari': 2, 'pebruari': 2, 'maret': 3, 'april': 4, 'mei': 5, 'juni': 6, 'juli': 7,
         'agustus': 8, 'september': 9, 'oktober': 10, 'november': 11, 'nopember': 11, 'desember': 12}

def tanggal(v):
    if v is None or v == '': return None
    if isinstance(v, (datetime.datetime, datetime.date)): return v.strftime('%Y-%m-%d')
    m = re.match(r'^\s*(\d{1,2})\s*([A-Za-z]+)\s*(\d{4})\s*$', str(v))
    if m and m[2].lower() in BULAN:
        return f'{int(m[3]):04d}-{BULAN[m[2].lower()]:02d}-{int(m[1]):02d}'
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

# ------------------------------------------------------------------ baca sheet
wb = openpyxl.load_workbook(cari('Penilaian Tesis*.xlsx'), data_only=True, read_only=True)
ws = wb['Sheet1']
rows = [list(r) for r in ws.iter_rows(min_row=3, values_only=True)]
rows = [r for r in rows if teks(isi(r, 2))]

wc = openpyxl.load_workbook(cari('Catatan Tesis*.xlsx'), data_only=True, read_only=True)
cat_rows = [list(r) for r in wc[wc.sheetnames[0]].iter_rows(min_row=3, values_only=True)]
CATATAN = {}
for r in cat_rows:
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

# tahap → (kolom kode penguji, kolom nama blok pertama, jumlah butir, langkah blok, kolom NA sheet, kolom tanggal)
TAHAP = {
    'proposal':  dict(kode=(6, 7, 8),    blok=(21, 33, 45),  butir=10, na=57,  tgl=16),
    'publikasi': dict(kode=(11, 12, 13), blok=(59, 71, 83),  butir=10, na=95,  tgl=17),
    'akhir':     dict(kode=(11, 12, 13), blok=(97, 108, 119), butir=9, na=130, tgl=17),
}
PERAN = ('ketua', 'penguji1', 'penguji2')
NAMA_TAHAP = {'proposal': 'proposal', 'akhir': 'seminar', 'publikasi': 'publikasi'}

data, banding, nim_terpakai = [], {}, {}
for r in rows:
    no = teks(isi(r, 1)); nama = teks(isi(r, 2))
    if no and re.fullmatch(r'\d+(\.0+)?', no): no = str(int(float(no)))
    ket = f'No {no} ({nama})'
    nim = norm_nim(isi(r, 3))
    if not nim:
        lap['NIM tidak valid — baris dilewati'].append(f'{ket}: "{isi(r, 3)}"'); continue
    if str(isi(r, 3)).strip() != nim:
        lap['NIM dinormalkan'].append(f'{ket}: "{str(isi(r, 3)).strip()}" → {nim}')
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

    link_prop_raw = teks(isi(r, 9))
    if link_prop_raw and not tautan(link_prop_raw):
        lap['Link tidak valid → dikosongkan'].append(f'{ket} link proposal: "{link_prop_raw[:60]}…"')

    t = dict(nim=nim, nama=nama, status=status, no_urut=int(float(no)) if no else None,
             judul_proposal=f_jd, judul_akhir=teks(isi(r, 10)),
             link_proposal=tautan(isi(r, 9)), link_naskah=tautan(isi(r, 15)),
             pembimbing=pb, catatan_admin=[], ujian=[], publikasi=None)

    # ---- publikasi (data, bukan nilai)
    jp_raw, sp_raw, venue = teks(isi(r, 18)), (teks(isi(r, 19)) or '').lower(), teks(isi(r, 20))
    jp = next((k for pola, k in JENIS_PUB if jp_raw and pola in jp_raw.lower()), None)
    if jp_raw and jp and jp_raw.lower() not in [x.lower() for x in (
            'Konferensi/seminar nasional', 'Konferensi/seminar internasional', 'Jurnal nasional',
            'Jurnal nasional terakreditasi Sinta 3 dan 4', 'Jurnal nasional terakreditasi Sinta 1 dan 2',
            'Jurnal internasional bereputasi')]:
        lap['Jenis publikasi tidak baku → dipetakan'].append(f'{ket}: "{jp_raw}" → {jp}')
    if jp or sp_raw or venue or tautan(isi(r, 14)):
        t['publikasi'] = dict(jenis=jp, status=sp_raw if sp_raw in STATUS_PUB else None,
                              venue=venue, link=tautan(isi(r, 14)))
        if venue and venue.lower() in ('jurnal contoh', 'contoh', 'tes', 'test'):
            lap['Nama jurnal tampak data uji'].append(f'{ket}: "{venue}"')

    # ---- ujian per tahap
    lama = {}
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
            nol = [i + 1 for i, v in enumerate(sk) if v == 0]
            sk = [None if v in (None, 0) else v for v in sk]
            ada_butir = any(v is not None for v in sk)
            if nol and ada_butir:
                lap['Butir bernilai 0 → dianggap tidak diisi'].append(
                    f'{ket} {NAMA_TAHAP[tahap]} {PERAN[j]} butir {nol}')
            blok.append(dict(penilai=penilai, skor=sk, ada=ada_butir, rata=rata))
        dinilai = [b for b in blok if b['ada'] or (b['rata'] and b['rata'] > 0)]
        # Panel dasar: kode penguji (peran sesuai kolom kode). Penilai dicocokkan ke panel per ORANG.
        if all(kode):
            panel = list(kode)
            for j, b in enumerate(blok):
                if b['penilai'] and b['penilai'] not in panel and (b['ada'] or b['rata']):
                    lap['Penilai tidak tercantum di kode penguji (penilai menggantikan kode di posisi bloknya)'].append(
                        f'{ket} {NAMA_TAHAP[tahap]} {PERAN[j]}: kode {panel[j]}, dinilai {b["penilai"]}')
                    panel[j] = b['penilai']
            for j, b in enumerate(blok):
                if b['penilai'] is None: b['penilai'] = panel[j]
            pindah = [f'{b["penilai"]} di blok {PERAN[j]} = {PERAN[panel.index(b["penilai"])]}'
                      for j, b in enumerate(blok) if (b['ada'] or b['rata']) and b['penilai'] in panel and panel[j] != b['penilai']]
            if pindah:
                lap['Blok nilai tidak sesuai kolom kode (peran mengikuti kode)'].append(f'{ket} {NAMA_TAHAP[tahap]}: ' + '; '.join(pindah))
        else:
            panel = [b['penilai'] or k for b, k in zip(blok, kode)]
            for j, b in enumerate(blok):
                if b['penilai'] is None: b['penilai'] = panel[j]
            if any(panel) and dinilai:
                lap['Kode penguji kosong → panel diambil dari nama penilai'].append(f'{ket} {NAMA_TAHAP[tahap]}')
        if not any(panel): continue
        # ujian seminar/publikasi hanya dibuat bila TA sudah di tahap akhir atau sudah ada nilai
        if tahap != 'proposal' and status == 'seminar_proposal' and not dinilai:
            if tahap == 'akhir':
                t['catatan_admin'].append(f'Kode penguji seminar sudah diisi di sheet: {", ".join(p or "-" for p in panel)}.')
                lap['Status Proposal tetapi kode penguji seminar sudah diisi (ujian belum dibuat; dicatat di catatan admin)'].append(ket)
            continue

        # susun ulang: pembimbing → penguji2
        peran_baru = dict(zip(PERAN, panel))
        if pb and pb in panel and panel[0] != pb:
            lain = [p for p in panel if p != pb and p != panel[0]]
            peran_baru = {'ketua': panel[0], 'penguji1': lain[0] if lain else None, 'penguji2': pb}
            if panel[2] != pb:
                lap['Pembimbing dipindah ke Penguji 2 (bobot 0,5)'].append(f'{ket} {NAMA_TAHAP[tahap]}')
        elif pb and panel[0] == pb:
            lap['Pembimbing = Ketua (susunan sheet dipertahankan)'].append(f'{ket} {NAMA_TAHAP[tahap]}')
        elif pb and pb not in panel:
            lap['Pembimbing tidak ada di panel (susunan sheet dipertahankan)'].append(
                f'{ket} {NAMA_TAHAP[tahap]}: {", ".join(p or "-" for p in panel)}')
        orang_ke_peran = {v: k for k, v in peran_baru.items() if v}

        nilai = {}
        for j, b in enumerate(blok):
            if not b['penilai']: continue
            pr = orang_ke_peran.get(b['penilai'], PERAN[j])
            if b['ada']:
                nilai[pr] = dict(skor=b['skor'], lama=b['rata'])
            elif b['rata'] and b['rata'] > 0:
                nilai[pr] = dict(skor=None, lama=b['rata'])
                lap['Nilai lama tanpa rincian butir (disimpan apa adanya)'].append(
                    f'{ket} {NAMA_TAHAP[tahap]} {pr}: {b["rata"]}')
        lengkap = len(nilai) == 3
        if dinilai and not lengkap:
            lap['Penilaian belum lengkap → ujian dibiarkan terbuka'].append(
                f'{ket} {NAMA_TAHAP[tahap]}: {len(nilai)}/3 penilai')
        tahap_lewat = (tahap == 'proposal' and status in ('seminar_akhir', 'selesai')) or status == 'selesai'
        selesai = lengkap or tahap_lewat
        u = dict(tahap=tahap, tanggal=tanggal(isi(r, c['tgl'])), status='selesai' if selesai else 'dijadwalkan',
                 penguji={k: v for k, v in peran_baru.items() if v}, nilai=nilai)
        if teks(isi(r, c['tgl'])) and not u['tanggal']:
            lap['Tanggal tidak terbaca'].append(f'{ket} {NAMA_TAHAP[tahap]}: "{isi(r, c["tgl"])}"')
        cat = CATATAN.get(nim, {}).get('akhir' if tahap == 'akhir' else 'proposal') if tahap != 'publikasi' else None
        if cat: u['catatan'] = cat
        t['ujian'].append(u)
        lama[tahap] = angka(isi(r, c['na']))

    if status == 'seminar_akhir' and not any(u['tahap'] == 'akhir' for u in t['ujian']):
        lap['Status Sidang Akhir tanpa penguji seminar'].append(ket)
    if status == 'selesai' and len([u for u in t['ujian'] if len(u['nilai']) == 3]) < 3:
        lap['Status Selesai tetapi nilai belum lengkap'].append(ket)
        t['catatan_admin'].append('Berstatus Selesai tetapi nilai belum lengkap di sheet.')
    if status == 'seminar_akhir' and len([u for u in t['ujian'] if len(u['nilai']) == 3]) == 3:
        lap['Status Sidang Akhir padahal ketiga nilai lengkap (status tidak diubah)'].append(ket)
    t['catatan_admin'] = ' '.join(t['catatan_admin']) or None
    banding[nim] = dict(no=no, nama=nama, lama=lama, na=angka(isi(r, 131)), huruf=teks(isi(r, 132)))
    data.append(t)

# ------------------------------------------------------------------ SQL
js = json.dumps(data, ensure_ascii=False)
assert '$json$' not in js
TRG = ['sipintas.penguji disable trigger trg_cek_pembimbing', 'sipintas.penguji disable trigger trg_sinkron_panel_publikasi',
       'sipintas.ujian disable trigger trg_isi_pembimbing', 'sipintas.ujian disable trigger trg_buat_publikasi']
sql = f"""-- 09 · Impor SIPINTAS Tesis dari spreadsheet "Penilaian Tesis" + "Catatan Tesis"
-- Dibuat otomatis oleh tools/bangun_impor_tesis.py. BERISI DATA PRIBADI & NILAI: jangan di-commit / di-upload.
-- Jalankan SETELAH migrasi 08. Aman dijalankan ulang (menghapus impor tesis lama lebih dahulu).
begin;

delete from sipintas.tugas_akhir where jenis = 'tesis' and sumber = 'impor_sheet';
{chr(10).join(f'alter table {x};' for x in TRG)}

do $imp$
declare
  d jsonb := $json${js}$json$;
  t jsonb; u jsonb; pr text;
  v_m uuid; v_ta uuid; v_u uuid; v_p uuid; v_penilai uuid;
begin
  for t in select * from jsonb_array_elements(d) loop
    select orang_id into v_m from core.mahasiswa where nim = t->>'nim';
    if v_m is null then
      insert into core.orang (nama) values (t->>'nama') returning id into v_m;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi)
      values (v_m, t->>'nim', (2000 + left(t->>'nim', 2)::int)::smallint, 'S2', 'Magister Teknik Geomatika');
    end if;

    insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, judul_akhir, link_proposal, link_naskah,
                                      no_urut, sumber, catatan_admin)
    values ('tesis', v_m, t->>'status', t->>'judul_proposal', t->>'judul_akhir', t->>'link_proposal', t->>'link_naskah',
            (t->>'no_urut')::int, 'impor_sheet', t->>'catatan_admin')
    returning id into v_ta;

    if t->>'pembimbing' is not null then
      insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id)
      values (v_ta, 1, (select orang_id from core.dosen where kode_dosen = t->>'pembimbing'));
    end if;

    if jsonb_typeof(t->'publikasi') = 'object' then
      insert into sipintas.publikasi (tugas_akhir_id, jenis_publikasi, status_publikasi, nama_venue, link_naskah)
      values (v_ta, t->'publikasi'->>'jenis', t->'publikasi'->>'status', t->'publikasi'->>'venue', t->'publikasi'->>'link');
    end if;

    for u in select * from jsonb_array_elements(t->'ujian') loop
      insert into sipintas.ujian (tugas_akhir_id, tahap, tanggal, status, dikunci)
      values (v_ta, u->>'tahap', (u->>'tanggal')::date, u->>'status', u->>'status' = 'selesai')
      returning id into v_u;

      for pr in select * from jsonb_object_keys(u->'penguji') loop
        insert into sipintas.penguji (ujian_id, peran, orang_id)
        values (v_u, pr, (select orang_id from core.dosen where kode_dosen = u->'penguji'->>pr));
      end loop;

      for pr in select * from jsonb_object_keys(u->'nilai') loop
        select orang_id into v_penilai from sipintas.penguji where ujian_id = v_u and peran = pr;
        insert into sipintas.penilaian (ujian_id, peran, penilai_id, dikunci, dikirim_at, sumber, nilai, catatan)
        values (v_u, pr, v_penilai, true, (u->>'tanggal')::timestamptz, 'impor_sheet',
                case when jsonb_typeof(u->'nilai'->pr->'skor') = 'array' then null else (u->'nilai'->pr->>'lama')::numeric end,
                case when jsonb_typeof(u->'nilai'->pr->'skor') = 'array' then null else 'Nilai lama dari sheet tanpa rincian butir.' end)
        returning id into v_p;
        if jsonb_typeof(u->'nilai'->pr->'skor') = 'array' then
          insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor)
          select v_p, r.id, (u->'nilai'->pr->'skor'->>(r.no - 1))::numeric
          from sipintas.rubrik r where r.jenis = 'tesis' and r.tahap = u->>'tahap' and r.aktif;
          update sipintas.penilaian set nilai = private.hitung_penilaian(v_p) where id = v_p;
        end if;
      end loop;

      if u ? 'catatan' then
        insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran)
        values (v_u, u->'catatan'->>'judul', u->'catatan'->>'metode', u->'catatan'->>'penulisan', u->'catatan'->>'saran');
      end if;
    end loop;
  end loop;
end $imp$;

{chr(10).join(f'alter table {x.replace("disable", "enable")};' for x in TRG)}
commit;

-- Ringkasan
select status, count(*) from sipintas.tugas_akhir where jenis = 'tesis' group by status order by 1;
select huruf, count(*) from sipintas.v_rekap where jenis = 'tesis' group by huruf order by 1;
"""
open(os.path.join(OUT, '09_impor_tesis.sql'), 'w', encoding='utf-8').write(sql)

# ------------------------------------------------------------------ laporan
L = ['# Laporan impor SIPINTAS Tesis', '',
     f'Dibuat {datetime.datetime.now():%Y-%m-%d %H:%M} dari {len(rows)} baris sheet → {len(data)} tesis, '
     f'{sum(len(t["ujian"]) for t in data)} ujian, '
     f'{sum(len(u["nilai"]) for t in data for u in t["ujian"])} penilaian, '
     f'{sum(1 for t in data for u in t["ujian"] if "catatan" in u)} catatan revisi.', '',
     '**Berisi data pribadi & nilai — jangan di-commit.**', '']
st = collections.Counter(t['status'] for t in data)
L += ['Status: ' + ', '.join(f'{k} {v}' for k, v in sorted(st.items())), '']
for k, v in lap.items():
    L += [f'## {k} ({len(v)})', ''] + [f'- {x}' for x in v] + ['']

if '--db' in sys.argv:
    psql = sys.argv[sys.argv.index('--db') + 1].split()
    hasil = subprocess.run(psql + ['-v', 'ON_ERROR_STOP=1', '-q', '-f', os.path.join(OUT, '09_impor_tesis.sql')],
                           capture_output=True, text=True)
    if hasil.returncode: sys.exit('Impor gagal:\n' + hasil.stderr)
    q = ("select nim, nilai_proposal, nilai_akhir, nilai_publikasi, nilai_ta, huruf "
         "from sipintas.v_rekap where jenis = 'tesis'")
    out = subprocess.run(psql + ['-At', '-F', '|', '-c', q], capture_output=True, text=True, check=True).stdout
    baru = {}
    for ln in out.strip().splitlines():
        n, p, a, pub, na, h = ln.split('|')
        f = lambda x: float(x) if x else None
        baru[n] = dict(proposal=f(p), akhir=f(a), publikasi=f(pub), na=f(na), huruf=h or None)
    L += ['## Perbandingan nilai sheet vs database', '',
          '| No | Nama | Proposal lama → baru | Seminar lama → baru | Publikasi lama → baru | NA lama → baru | Huruf |',
          '|---|---|---|---|---|---|---|']
    berubah_huruf, palsu = [], 0
    for nim, b in banding.items():
        n = baru.get(nim, {})
        if b['na'] is not None and n.get('na') is None and b['huruf']:
            palsu += 1; continue
        if n.get('na') is None: continue
        g = lambda x: '–' if x is None else str(Decimal(str(x)).quantize(Decimal('0.01'), ROUND_HALF_UP))
        hh = b['huruf'] if b['huruf'] == n['huruf'] else f"**{b['huruf']} → {n['huruf']}**"
        if b['huruf'] != n['huruf']: berubah_huruf.append(f"No {b['no']} {b['nama']}: {b['huruf']} → {n['huruf']}")
        L.append(f"| {b['no']} | {b['nama']} | {g(b['lama'].get('proposal'))} → {g(n['proposal'])} | "
                 f"{g(b['lama'].get('akhir'))} → {g(n['akhir'])} | {g(b['lama'].get('publikasi'))} → {g(n['publikasi'])} | "
                 f"{g(b['na'])} → {g(n['na'])} | {hh} |")
    L += ['', f'Tesis dengan NA lengkap: {sum(1 for v in baru.values() if v["na"] is not None)}. '
              f'Huruf palsu di sheet (NA dihitung dari data tidak lengkap) yang kini kosong: {palsu}.', '',
          f'**Huruf berubah: {len(berubah_huruf)}**', ''] + [f'- {x}' for x in berubah_huruf] + ['']

open(os.path.join(OUT, 'laporan_impor_tesis.md'), 'w', encoding='utf-8').write('\n'.join(L))
print('\n'.join(L[:8]))
print(f'→ out/09_impor_tesis.sql, out/laporan_impor_tesis.md')
