#!/usr/bin/env python3
"""Sinkron SIPINTAS Skripsi dari spreadsheet "Penilaian Skripsi" (MyDTGD v1) ke Supabase.

Selama dosen masih menilai di sheet lama, jalankan ini untuk memeriksa & memasukkan data baru:

  python supabase/tools/sinkron_skripsi.py "<ekspor Penilaian Skripsi>" [--catatan "<ekspor Catatan Skripsi>"]

Ekspor: Google Sheets → File → Download → Comma-separated values (.csv) untuk tab Sheet1
(atau ekspor multi-tab berawalan "## Sheet name:"; yang dipakai hanya Sheet1).
Keluaran (BERISI DATA PRIBADI & NILAI — jangan di-commit / diunggah ke server):
  supabase/_impor_lokal/19_sinkron_skripsi_cek.sql       → jalankan dulu: hanya MELAPORKAN perbedaan
  supabase/_impor_lokal/19_sinkron_skripsi_terapkan.sql  → menerapkan (tambah/perbarui; tidak menghapus)
  supabase/_impor_lokal/laporan_sinkron_skripsi.md
Butuh migrasi 20261125000200_sinkron_sheet_skripsi.sql di Supabase.
"""
import csv, io, json, re, sys, collections, datetime, os

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
OUT = os.path.join(BASE, '..', '_impor_lokal')
os.makedirs(OUT, exist_ok=True)
lap = collections.defaultdict(list)

args = [a for a in sys.argv[1:] if not a.startswith('--')]
if not args:
    sys.exit(__doc__)
FILE_NILAI = args[0]
FILE_CATATAN = sys.argv[sys.argv.index('--catatan') + 1] if '--catatan' in sys.argv else None

dosen = list(csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8')))

KODE = {d['kode_dosen'].strip(): d for d in dosen}
ALIAS = {'YKL': 'YLK', 'YUL': 'YLK'}

def tok(s):
    s = s.lower().replace('’', '').replace("'", '').replace('`', '')
    s = s.split(',')[0]                                   # buang gelar belakang
    s = re.sub(r'[^a-z ]', ' ', s)
    return [w for w in s.split() if w not in {'prof', 'dr', 'ir', 'eng', 'st', 'mt', 'msc'}]

DTOK = {k: tok(d['nama']) for k, d in KODE.items()}

def dosen_dari(teks):
    t = (teks or '').strip()
    if not t: return None
    u = t.upper()
    if u in KODE: return u
    if u in ALIAS: return ALIAS[u]
    tt = tok(t)
    if not tt: return None
    hit = [k for k, dt in DTOK.items() if dt and all(w in tt for w in dt)]
    if len(hit) == 1: return hit[0]
    if len(tt) == 1:
        hit = [k for k, dt in DTOK.items() if tt[0] in dt]
        if len(hit) == 1: return hit[0]
    return None


def norm_nim(s):
    s = re.sub(r'\s', '', (s or '')).upper()
    m = re.match(r'^(\d{2})/?(\d{6})/?([A-Z]{2,4})/?(\d{5})$', s)
    return f'{m[1]}/{m[2]}/{m[3]}/{m[4]}' if m else None


def baca_sheet(path, tab='Sheet1'):
    """CSV biasa, atau ekspor multi-tab berawalan '## Sheet name: …'. Mengembalikan baris mentah (tanpa padding)."""
    teks = open(path, encoding='utf-8-sig').read()
    if teks.startswith('## Sheet name:'):
        bagian = re.split(r'^## Sheet name: (.*)$', teks, flags=re.M)
        tabs = {bagian[i].strip(): bagian[i + 1] for i in range(1, len(bagian), 2)}
        teks = tabs.get(tab) or next(iter(tabs.values()))
    return list(csv.reader(io.StringIO(teks.lstrip('\n'))))

def gabung_baris_patah(raw):
    """Sel berisi baris baru yang tidak dikutip memecah satu baris sheet menjadi beberapa baris CSV.
    Baris lanjutan dikenali dari kolom B (No) yang terisi tetapi bukan angka."""
    hasil = []
    for r in raw:
        if hasil and len(r) > 1 and r[1].strip() and not r[1].strip().isdigit() and not r[0].strip():
            prev = hasil[-1]
            prev[-1] = prev[-1] + '\n' + r[0]
            prev.extend(r[1:])
            lap['Baris terpecah digabung (sel berisi baris baru)'].append(f"No {prev[1]} · {prev[2]}")
        else:
            hasil.append(list(r))
    return hasil

raw = baca_sheet(FILE_NILAI)
i0 = next((i for i, r in enumerate(raw) if len(r) > 2 and r[1].strip().isdigit() and r[2].strip()), 0)
raw = raw[i0:]                                   # buang baris judul (3 baris)
raw = gabung_baris_patah(raw)
rows = []
for r in raw:
    r = [c.strip() for c in r] + [''] * max(0, 100 - len(r))
    if len(r) > 2 and r[2]:
        # judul & pembimbing tertukar (E berisi judul, F berisi nama dosen)
        if not dosen_dari(r[4]) and dosen_dari(r[5]) and len(r[4]) > 25:
            lap['Kolom Pembimbing (E) dan Judul Proposal (F) tertukar di sheet — dibaca terbalik'].append(f"No {r[1]} · {r[2]}")
            r[4], r[5] = r[5], r[4]
        rows.append(r)

# tab Mahasiswa (Autentifikasi) opsional — dipakai memperbaiki NIM kosong/salah ketik lewat nama
MHS_BY_NIM, MHS_BY_NAMA = {}, collections.defaultdict(list)
if os.path.exists(os.path.join(DATA, 'mahasiswa.json')):
    for m in json.load(open(os.path.join(DATA, 'mahasiswa.json')))['values'][1:]:
        m = m + [''] * (7 - len(m))
        if m[0].strip() and norm_nim(m[1]):
            MHS_BY_NIM[norm_nim(m[1])] = m; MHS_BY_NAMA[m[3].strip().lower()].append(m)
cat_by_nim = {}
if FILE_CATATAN:
    for r in baca_sheet(FILE_CATATAN):
        r = r + [''] * (14 - len(r))
        n = norm_nim(r[2])
        if n and any(x.strip() for x in r[5:9] + r[10:14]): cat_by_nim[n] = r

STATUS = {'seminar proposal': 'seminar_proposal', 'revisi proposal': 'revisi_proposal', 'seminar akhir': 'seminar_akhir',
          'revisi skripsi': 'revisi_akhir', 'selesai': 'selesai'}
BULAN = {b: i + 1 for i, b in enumerate(['januari', 'februari', 'maret', 'april', 'mei', 'juni', 'juli', 'agustus',
                                         'september', 'oktober', 'november', 'desember'])}
BULAN.update({'january': 1, 'february': 2, 'march': 3, 'may': 5, 'june': 6, 'july': 7, 'august': 8,
              'october': 10, 'december': 12, 'agustus': 8, 'okt': 10, 'des': 12})
def tgl(s):
    m = re.match(r'^\s*(\d{1,2})\s*([A-Za-z]+)\s*(\d{4})\s*$', s or '')
    if m and m[2].lower() in BULAN:
        try: return datetime.date(int(m[3]), BULAN[m[2].lower()], int(m[1])).isoformat()
        except ValueError: pass
    if (s or '').strip(): lap['Tanggal tidak terbaca'].append(s)
    return None
def num(x):
    try:
        v = float(str(x).replace(',', '.'))
        return v if 0 <= v <= 100 else None
    except ValueError: return None

TAHAP = {  # kolom: kode[ketua,p1,p2], tanggal, [(peran, kolom_nama, kolom_butir_awal)], jumlah butir
    'proposal': dict(kode=[6, 7, 8], tgl=16, blok=[('ketua', 17, 18), ('penguji1', 26, 27), ('penguji2', 35, 36)], n=7),
    'akhir':    dict(kode=[11, 12, 13], tgl=46, blok=[('ketua', 47, 48), ('penguji1', 61, 62), ('penguji2', 75, 76)], n=12),
}

def label(r): return f"No {r[1].strip() or '?'} · {r[2].strip()}"

# kelompokkan per NIM (gabung baris ganda)
groups, order = collections.OrderedDict(), []
for r in rows:
    nim = norm_nim(r[3])
    if not nim:
        cand = MHS_BY_NAMA.get(r[2].strip().lower(), [])
        if len(cand) == 1:
            nim = norm_nim(cand[0][1]); lap['NIM diperbaiki dari tab Mahasiswa (cocok nama)'].append(f"{label(r)}: '{r[3]}' → {nim}")
        else:
            lap['DILEWATI: NIM kosong/tidak valid & tidak ditemukan di tab Mahasiswa'].append(f"{label(r)}: '{r[3]}'"); continue
    elif nim != r[3].strip():
        lap['NIM dibakukan'].append(f"{label(r)}: '{r[3]}' → {nim}")
    groups.setdefault(nim, []).append(r)

def isi(r, idx): return any(r[i].strip() for i in idx)

data = []
for nim, rs in groups.items():
    if len(rs) > 1:
        rs.sort(key=lambda r: (not r[0].strip(), -sum(1 for c in r if c.strip())))
        lap['Baris ganda digabung (baris berstatus diutamakan, kolom kosong diisi dari baris lain)'].append(
            f"{nim}: " + ' + '.join(label(r) for r in rs))
    base = list(rs[0])
    for other in rs[1:]:
        for i in range(100):
            if not base[i].strip() and other[i].strip(): base[i] = other[i]
    r = base
    st_raw = r[0].strip().lower()
    st = STATUS.get(st_raw)
    catatan_admin = []
    tm = MHS_BY_NIM.get(nim)
    # kelengkapan
    lengkap = {t: all(num(r[c + k]) is not None for _, _, c in TAHAP[t]['blok'] for k in range(TAHAP[t]['n'])) for t in TAHAP}
    ada = {t: isi(r, TAHAP[t]['kode'] + [TAHAP[t]['tgl']] + [c for _, _, c in TAHAP[t]['blok']]) for t in TAHAP}
    if not st:
        st = 'selesai' if lengkap['akhir'] else 'seminar_akhir' if ada['akhir'] else 'revisi_proposal' if lengkap['proposal'] else 'seminar_proposal'
        catatan_admin.append('Status kosong di sheet; diisi otomatis dari kelengkapan nilai — mohon dicek.')
        lap['Status kosong → diisi otomatis'].append(f"{label(r)} ({nim}) → {st}")
    if st == 'selesai' and not (lengkap['proposal'] and lengkap['akhir']):
        catatan_admin.append('Berstatus Selesai tetapi nilai belum lengkap di sheet.')
        lap['Selesai tetapi nilai tidak lengkap'].append(f"{label(r)} ({nim}) proposal={'lengkap' if lengkap['proposal'] else 'kurang'}, akhir={'lengkap' if lengkap['akhir'] else 'kurang'}")
    pb = dosen_dari(r[4]) or dosen_dari(r[6]) or dosen_dari(r[11])
    if not pb: lap['Pembimbing tidak dikenali'].append(f"{label(r)}: '{r[4]}'")
    ta = dict(nim=nim, nama=(tm[3].strip() if tm else r[2].strip()), email=(tm[0].strip().lower() if tm else None),
              status=st, judul_proposal=r[5].strip() or None, judul_akhir=r[10].strip() or None,
              link_proposal=r[9].strip() if r[9].strip().startswith('https://') else None,
              link_naskah=r[14].strip() if r[14].strip().startswith('https://') else None,
              no_urut=int(r[1]) if r[1].strip().isdigit() else None, pembimbing=pb,
              catatan_admin=' '.join(catatan_admin) or None, ujian=[])
    for t, cfg in TAHAP.items():
        if not ada[t]: continue
        if t == 'proposal':
            u_st = 'dijadwalkan' if st == 'seminar_proposal' else 'selesai'
        else:
            u_st = 'selesai' if st in ('revisi_akhir', 'selesai') else 'dijadwalkan'
        u = dict(tahap=t, tanggal=tgl(r[cfg['tgl']]), status=u_st, penguji={}, nilai={})
        for (peran, kn, kb), kk in zip(cfg['blok'], cfg['kode']):
            kode = dosen_dari(r[kk]) or dosen_dari(r[kn])
            if r[kk].strip() and r[kn].strip() and dosen_dari(r[kk]) and dosen_dari(r[kn]) and dosen_dari(r[kk]) != dosen_dari(r[kn]):
                lap['Kode penguji ≠ nama penilai di kolom nilai (dipakai nama penilai, karena dialah yang mengisi)'].append(
                    f"{label(r)} {t}/{peran}: kode {r[kk]} vs nama '{r[kn]}'")
                kode = dosen_dari(r[kn])
            skor = [num(r[kb + k]) for k in range(cfg['n'])]
            punya_skor = any(r[kb + k].strip() for k in range(cfg['n']))
            if peran == 'ketua' and kode and pb and kode != pb:
                lap['Ketua sidang ≠ pembimbing di sheet (data lama dipertahankan apa adanya)'].append(
                    f"{label(r)} {t}: ketua {kode}, pembimbing {pb}")
            if not kode and peran == 'ketua' and pb:
                kode = pb                       # aturan skripsi: ketua = pembimbing
            if not kode and (r[kk].strip() or r[kn].strip() or punya_skor):
                lap['Penguji tidak dikenali'].append(f"{label(r)} {t}/{peran}: kode '{r[kk]}', nama '{r[kn]}'")
            if kode:
                if kode in u['penguji'].values():
                    lap['Penguji ganda dalam satu ujian (yang kedua diabaikan)'].append(f"{label(r)} {t}/{peran}: {kode}"); continue
                u['penguji'][peran] = kode
            if punya_skor:
                if None in skor:
                    lap['Nilai tidak lengkap/tidak valid (penilaian dilewati)'].append(f"{label(r)} {t}/{peran}")
                elif not kode:
                    lap['Nilai ada tetapi penilai tidak dikenali (penilaian dilewati)'].append(f"{label(r)} {t}/{peran}")
                else:
                    if 0 in skor:   # keputusan 19 Nov: butir 0 data lama = tidak diisi
                        lap['Butir bernilai 0 dianggap kosong (keputusan: 0 = kosong)'].append(
                            f"{label(r)} {t}/{peran}: butir " + ', '.join(str(i + 1) for i, x in enumerate(skor) if x == 0))
                        skor = [None if x == 0 else x for x in skor]
                    u['nilai'][peran] = {'skor': skor, 'lama': num(r[kb + cfg['n']])}
        cr = cat_by_nim.get(nim)
        if cr:
            a = 5 if t == 'proposal' else 10
            vals = [cr[a + i].strip() or None for i in range(4)]
            if any(vals): u['catatan'] = dict(zip(['judul', 'metode', 'penulisan', 'saran'], vals))
        ta['ujian'].append(u)
    data.append(ta)


js = json.dumps(data, ensure_ascii=False)
assert '$json$' not in js
def sql(terapkan):
    return f"""-- Sinkron SIPINTAS Skripsi dari sheet "Penilaian Skripsi" — {'TERAPKAN' if terapkan else 'CEK (tidak mengubah apa pun)'}
-- Dibuat {datetime.datetime.now():%Y-%m-%d %H:%M} oleh supabase/tools/sinkron_skripsi.py dari {os.path.basename(FILE_NILAI)}.
-- BERISI DATA PRIBADI & NILAI: jangan di-commit / diunggah ke server. Hapus setelah dipakai.
-- Hasil: satu baris per mahasiswa yang berbeda (baru / ubah / konflik / galat / hanya_di_sipintas).
select * from private.sinkron_sheet_skripsi($json${js}$json$::jsonb, {'true' if terapkan else 'false'})
order by case aksi when 'galat' then 0 when 'konflik' then 1 when 'baru' then 2 when 'ubah' then 3 else 4 end, nim;
"""
open(os.path.join(OUT, '19_sinkron_skripsi_cek.sql'), 'w', encoding='utf-8').write(sql(False))
open(os.path.join(OUT, '19_sinkron_skripsi_terapkan.sql'), 'w', encoding='utf-8').write(sql(True))
L = ['# Laporan baca sheet — sinkron SIPINTAS Skripsi', '',
     f'Dibuat {datetime.datetime.now():%Y-%m-%d %H:%M}. Sumber: {os.path.basename(FILE_NILAI)} ({len(rows)} baris berisi)' +
     (f', catatan: {os.path.basename(FILE_CATATAN)}' if FILE_CATATAN else ' (tanpa Catatan Skripsi)') + '.', '',
     f'- Skripsi terbaca: **{len(data)}**',
     '- Status: ' + ', '.join(f'{k} {v}' for k, v in collections.Counter(t['status'] for t in data).most_common()), '']
for k, v in lap.items():
    L.append(f'## {k} ({len(v)})'); L += [f'- {x}' for x in v]; L.append('')
open(os.path.join(OUT, 'laporan_sinkron_skripsi.md'), 'w', encoding='utf-8').write('\n'.join(L))
print('\n'.join(L[:6])); print({k: len(v) for k, v in lap.items()})
print('→', os.path.normpath(os.path.join(OUT, '19_sinkron_skripsi_cek.sql')))
