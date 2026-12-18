#!/usr/bin/env python3
"""Bangun SQL impor SIPINTAS Disertasi dari spreadsheet "Penilaian Disertasi" (Sheet1).

Input  (folder data/):
  * Penilaian Disertasi - Sheet1.json — nilai Sheet1 A1:IU (ekspor values API, header 3 baris)
  * dosen.csv                          — kode_dosen,nama,nama_gelar (ekspor core.dosen)
Output (folder ../_impor_lokal/):
  * 10_impor_disertasi.sql       — jalankan di SQL Editor SETELAH migrasi 09
  * laporan_impor_disertasi.md   — ringkasan & hal yang perlu dicek (data pribadi, jangan di-commit)

Keputusan Calvin 19 Nov 2026: baris No 1 (Dedi Atunggal) = data uji → dilewati.
Aman dijalankan ulang (UUID deterministik + ON CONFLICT DO NOTHING).
"""
import collections, csv, datetime, json, os, re, sys, uuid

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
OUT = os.path.join(BASE, '..', '_impor_lokal'); os.makedirs(OUT, exist_ok=True)
LEWATI_NO = {1}                      # data uji/simulasi
NS = uuid.UUID('6d1f6c8e-6a0b-4f7e-9d1c-5e2b0a9d3f11')
lap = collections.defaultdict(list)

# ------------------------------------------------------------------ dosen
dosen = [d for d in csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8')) if d['nama_gelar']]
KODE = {d['kode_dosen']: d for d in dosen}

def tok(s):
    s = s.lower().replace('’', '').replace("'", '').replace('`', '').replace(';', ' ')
    s = s.split(',')[0]
    s = re.sub(r'[^a-z ]', ' ', s)
    return [w for w in s.split() if w not in {'prof', 'dr', 'ir', 'eng', 'st', 'mt', 'msc', 'i', 'km', 'k', 'm'}]

DTOK = {k: tok(d['nama']) for k, d in KODE.items()}

def dosen_dari(teks):
    t = (str(teks) if teks is not None else '').strip()
    if not t: return None
    if t.upper() in KODE: return t.upper()
    tt = tok(t)
    if not tt: return None
    joined = ''.join(tt)
    hit = [k for k, dt in DTOK.items() if dt and (all(w in tt for w in dt) or ''.join(dt) in joined)]
    return hit[0] if len(hit) == 1 else None

# ------------------------------------------------------------------ util
BULAN = {'januari': 1, 'februari': 2, 'pebruari': 2, 'maret': 3, 'april': 4, 'mei': 5, 'juni': 6, 'juli': 7,
         'agustus': 8, 'september': 9, 'oktober': 10, 'november': 11, 'nopember': 11, 'desember': 12}

def tanggal(v):
    if v is None or str(v).strip() == '': return None
    s = str(v).strip()
    if re.fullmatch(r'\d{5}', s):                                   # nomor seri Sheets
        return (datetime.date(1899, 12, 30) + datetime.timedelta(days=int(s))).isoformat()
    m = re.match(r'^(\d{1,2})\s*([A-Za-z]+)\s*(\d{4})$', s)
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
    if v is None or str(v).strip() == '' or str(v).startswith('#'): return None
    try: return float(str(v).replace(',', '.'))
    except ValueError: return None

def isi(row, i):
    return row[i] if i < len(row) else None

def q(v):
    if v is None: return 'null'
    if isinstance(v, (int, float)): return repr(v)
    return "'" + str(v).replace("'", "''") + "'"

def uid(*bagian):
    return str(uuid.uuid5(NS, '|'.join(map(str, bagian))))

# ------------------------------------------------------------------ tata letak Sheet1 (indeks kolom 0-based)
# tahap: (kolom tanggal, jumlah butir, [(peran, kolom nama)], lebar blok per penilai)
TAHAP = {
    'komprehensif': (12, 2, [('ketua', 13), ('promotor', 17), ('kopromotor1', 21), ('kopromotor2', 25), ('pembahas1', 29)]),
    'seminar1':     (35, 2, [('ketua', 36), ('promotor', 40), ('kopromotor1', 44), ('kopromotor2', 48)]),
    'seminar2':     (54, 2, [('ketua', 55), ('promotor', 59), ('kopromotor1', 63), ('kopromotor2', 67),
                             ('pembahas1', 71), ('pembahas2', 75)]),
    'kelayakan':    (81, 5, [('ketua', 82), ('penguji1', 89), ('penguji2', 96)]),
    'tertutup':     (181, 4, [('ketua', 182), ('promotor', 188), ('kopromotor1', 194), ('kopromotor2', 200),
                              ('pembahas1', 206), ('pembahas2', 212), ('eksternal1', 218), ('eksternal2', 224)]),
    'naskah_akhir': (232, 1, [('ketua', 233), ('promotor', 235), ('kopromotor1', 237), ('kopromotor2', 239),
                              ('pembahas1', 241), ('pembahas2', 243)]),
    'kinerja':      (247, 1, [('promotor', 248), ('kopromotor1', 250), ('kopromotor2', 252)]),
}
PUBLIKASI = [105, 130, 155]          # blok Publikasi 1–3: judul, jurnal, jenis, status, tanggal, lalu 3 penilai × 6 kolom
URUT_TAHAP = ['komprehensif', 'seminar1', 'seminar2', 'kelayakan', 'publikasi', 'tertutup', 'naskah_akhir', 'kinerja']
STATUS = {'ujian komprehensif': 'komprehensif', 'seminar 1': 'seminar1', 'seminar 2': 'seminar2',
          'ujian kelayakan': 'kelayakan', 'ujian tertutup': 'tertutup', 'naskah akhir': 'naskah_akhir',
          'kinerja': 'kinerja', 'selesai': 'selesai'}
JENIS_PUB = {'konferensi/seminar nasional': 'konferensi_nasional', 'konferensi/seminar internasional': 'konferensi_internasional',
             'jurnal nasional': 'jurnal_nasional', 'jurnal nasional terakreditasi': 'jurnal_terakreditasi',
             'jurnal internasional bereputasi': 'jurnal_internasional'}
STATUS_PUB = {'diterima': 'diterima', 'dipublikasikan': 'dipublikasikan'}

def blok_penilai(row, kol, n):
    """→ (nama, [skor…], rata_sheet). Blok 1 butir: Nama, Nilai."""
    nama = teks(isi(row, kol))
    skor = [angka(isi(row, kol + 1 + i)) for i in range(n)]
    rata = angka(isi(row, kol + 1 + n)) if n > 1 else skor[0]
    return nama, skor, rata

# ------------------------------------------------------------------ baca
nilai = json.load(open(os.path.join(DATA, 'Penilaian Disertasi - Sheet1.json'), encoding='utf-8'))['values']
baris = nilai[3:]
sql = ['-- Impor SIPINTAS Disertasi (dibangkitkan tools/bangun_impor_disertasi.py). Jalankan setelah migrasi 09.',
       'begin;']
ringkas = collections.Counter()

for r in baris:
    no = teks(isi(r, 1)); nama = teks(isi(r, 2))
    if not nama: continue
    if no and no.isdigit() and int(no) in LEWATI_NO:
        lap['Dilewati (data uji)'].append(f'No {no} {nama}'); continue
    nim = norm_nim(isi(r, 3))
    if not nim:
        lap['Dilewati (NIM tidak valid)'].append(f'No {no} {nama}: {isi(r, 3)!r}'); continue
    status = STATUS.get((teks(isi(r, 0)) or '').lower())
    if not status:
        lap['Status kosong → komprehensif'].append(f'No {no} {nama}'); status = 'komprehensif'
    ta, orang = uid('ta', nim), uid('orang', nim)
    ringkas['disertasi'] += 1

    sql.append(f'\n-- No {no} · {nama} · {nim}')
    sql.append(f"insert into core.orang (id, nama) select {q(orang)}, {q(nama)} "
               f"where not exists (select 1 from core.mahasiswa where nim = {q(nim)}) on conflict (id) do nothing;")
    sql.append(f"insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select {q(orang)}, {q(nim)}, {2000 + int(nim[:2])}, 'S3' "
               f"where not exists (select 1 from core.mahasiswa where nim = {q(nim)}) on conflict do nothing;")
    mhs = f"(select orang_id from core.mahasiswa where nim = {q(nim)})"
    sql.append(f"insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal, judul_akhir, no_urut, sumber) "
               f"values ({q(ta)}, 'disertasi', {mhs}, {q(status)}, {q(teks(isi(r, 5)))}, {q(teks(isi(r, 6)))}, {no or 'null'}, 'impor_sheet') "
               f"on conflict do nothing;")

    # Tim promotor: Promotor (kolom E) + Ko-Promotor dari blok mana pun yang terisi
    tim = {1: dosen_dari(isi(r, 4))}
    if not tim[1]: lap['Promotor tidak dikenali'].append(f'No {no} {nama}: {isi(r, 4)!r}')
    for t, (_, n, peran) in TAHAP.items():
        for p, kol in peran:
            u = {'promotor': 1, 'kopromotor1': 2, 'kopromotor2': 3}.get(p)
            nm = teks(isi(r, kol))
            if u and nm and not tim.get(u):
                tim[u] = dosen_dari(nm)
                if not tim[u]: lap['Ko-Promotor tidak dikenali (perlu dicatat sebagai tamu)'].append(f'No {no} {nama}: {nm}')
    for u, k in sorted(tim.items()):
        if k:
            sql.append(f"insert into sipintas.pembimbing values ({q(ta)}, {u}, (select orang_id from core.dosen where kode_dosen = {q(k)})) "
                       f"on conflict do nothing;")

    def ujian(tahap, ke, tgl, penilai):
        """penilai: [(peran, nama, skor[], rata_sheet)] → SQL ujian + penguji + penilaian."""
        if not tgl and not any(nm for _, nm, _, _ in penilai): return
        idx_ini, idx_status = URUT_TAHAP.index(tahap), (URUT_TAHAP.index(status) if status in URUT_TAHAP else 99)
        terbuka = idx_ini >= idx_status          # tahap berjalan → masih bisa dinilai/di-BA
        uj = uid('ujian', nim, tahap, ke)
        sql.append(f"insert into sipintas.ujian (id, tugas_akhir_id, tahap, ke, tanggal, status, dikunci) values "
                   f"({q(uj)}, {q(ta)}, {q(tahap)}, {ke}, {q(tgl)}, {q('dijadwalkan' if terbuka else 'selesai')}, {str(not terbuka).lower()}) "
                   f"on conflict do nothing;")
        ringkas['ujian'] += 1
        for peran, nm, skor, rata in penilai:
            if not nm: continue
            k = dosen_dari(nm)
            if not k:
                lap['Penilai tidak dikenali (tidak diimpor)'].append(f'{nama} · {tahap} {peran}: {nm}'); continue
            if peran in ('promotor', 'kopromotor1', 'kopromotor2'):
                u = {'promotor': 1, 'kopromotor1': 2, 'kopromotor2': 3}[peran]
                if tim.get(u) != k:
                    lap['Tim promotor berbeda dengan slot'].append(f'{nama} · {tahap} {peran}: {nm}')
            org = f"(select orang_id from core.dosen where kode_dosen = {q(k)})"
            sql.append(f"insert into sipintas.penguji values ({q(uj)}, {q(peran)}, {org}) on conflict do nothing;")
            if any(s is None for s in skor):
                if any(s is not None for s in skor):
                    lap['Butir tidak lengkap (penilaian tidak diimpor)'].append(f'{nama} · {tahap} {peran}')
                continue
            pid = uid('penilaian', nim, tahap, ke, peran)
            hitung = round(sum(skor) / len(skor) + 1e-9, 2)
            if rata is not None and abs(hitung - rata) > 0.005:
                lap['Rata2 sheet ≠ rata-rata butir (dipakai rata-rata butir)'].append(f'{nama} · {tahap} {peran}: sheet {rata} → {hitung}')
            sql.append(f"insert into sipintas.penilaian (id, ujian_id, peran, penilai_id, dikunci, dikirim_at, sumber) values "
                       f"({q(pid)}, {q(uj)}, {q(peran)}, {org}, true, {q(tgl)}, 'impor_sheet') on conflict do nothing;")
            for i, s in enumerate(skor, 1):
                sql.append(f"insert into sipintas.penilaian_item select {q(pid)}, id, {s} from sipintas.rubrik "
                           f"where jenis = 'disertasi' and tahap = {q(tahap)} and no = {i} on conflict do nothing;")
            sql.append(f"update sipintas.penilaian set nilai = private.hitung_penilaian(id) where id = {q(pid)};")
            ringkas['penilaian'] += 1

    for t, (kt, n, peran) in TAHAP.items():
        ujian(t, 1, tanggal(isi(r, kt)), [(p,) + blok_penilai(r, kol, n) for p, kol in peran])

    for ke, b in enumerate(PUBLIKASI, 1):
        judul, jurnal = teks(isi(r, b)), teks(isi(r, b + 1))
        jenis = JENIS_PUB.get((teks(isi(r, b + 2)) or '').lower())
        st = STATUS_PUB.get((teks(isi(r, b + 3)) or '').lower())
        penilai = [(p,) + blok_penilai(r, b + 5 + 6 * i, 4) for i, p in enumerate(['ketua', 'penguji1', 'penguji2'])]
        if judul or jurnal:
            sql.append(f"insert into sipintas.publikasi (tugas_akhir_id, ke, judul, jenis_publikasi, status_publikasi, nama_venue) values "
                       f"({q(ta)}, {ke}, {q(judul)}, {q(jenis)}, {q(st)}, {q(jurnal)}) on conflict do nothing;")
            ringkas['publikasi'] += 1
        ujian('publikasi', ke, tanggal(isi(r, b + 4)), penilai)

sql.append('commit;')
sql.append("\nselect nim, nama, status, nilai_komprehensif, huruf_komprehensif, komponen_lengkap from sipintas.v_rekap_disertasi order by nim;")
open(os.path.join(OUT, '10_impor_disertasi.sql'), 'w', encoding='utf-8').write('\n'.join(sql) + '\n')

md = ['# Laporan impor SIPINTAS Disertasi', '',
      f'Dibangkitkan {datetime.date.today().isoformat()} · ' + ' · '.join(f'{k} {v}' for k, v in ringkas.items()), '']
for k, v in lap.items():
    md.append(f'## {k} ({len(v)})'); md += [f'- {x}' for x in v]; md.append('')
open(os.path.join(OUT, 'laporan_impor_disertasi.md'), 'w', encoding='utf-8').write('\n'.join(md))
print('\n'.join(md))
