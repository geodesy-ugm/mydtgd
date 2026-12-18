#!/usr/bin/env python3
"""Bangun SQL impor SIPINTAS Kerja Praktik dari spreadsheet "Penilaian KP" + respons Google Form instansi.

Input  (folder data/):
  * Penilaian KP - Sheet2.json  — periode 2025/2026 (angkatan 2022), nilai A1:AU (values API, header 3 baris)
  * Penilaian KP - Sheet1.json  — periode berjalan 2026/2027 (angkatan 2023), struktur sama
  * Form Penilaian Instansi KP - Responses.json — tab "Form Responses 1" spreadsheet respons Google Form
  * dosen.csv                    — kode_dosen,nama,nama_gelar (ekspor core.dosen)
Output (folder ../_impor_lokal/):
  * 13_impor_kp.sql      — jalankan di SQL Editor SETELAH migrasi 20261120000400_kerja_praktik.sql
  * laporan_impor_kp.md  — ringkasan & hal yang perlu dicek (data pribadi, jangan di-commit)

Kolom sheet (Sheet1 = Sheet2):
  A No · B Nama · C NIM · D Kelompok · E NIU (=MID) · F Pembimbing (rumus IF dari N) · G Judul usulan
  H Judul realisasi · I–K tautan proposal/laporan/poster · L Keterangan · N kode dosen pembimbing
  O Instansi · P Alamat instansi · Q Tanggal pelaksanaan ("19 Januari 2026 s.d. 19 Februari 2026") · R Durasi
  U/V tanggal & nama dosen, W–AB 6 butir dosen, AC rerata (=SUM/6)
  AE/AF tanggal & nama pembimbing instansi, AG–AN 8 butir instansi, AO rerata (=SUM/8), AP tautan bukti
  AR nilai akhir (=60%·AC + 40%·AO), AS huruf, AU email pembimbing (rumus IF dari N)
Aman dijalankan ulang: data kelompok periode yang diimpor dihapus lalu dibuat ulang (selama periode belum dikunci).
"""
import collections, csv, datetime, json, os, re

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
OUT = os.path.join(BASE, '..', '_impor_lokal'); os.makedirs(OUT, exist_ok=True)
lap = collections.defaultdict(list)

# ---------------------------------------------------------------- keputusan (ubah di sini bila perlu)
PERIODE = [
    # (kode, nama, file, status, komponen dibuka, catatan)
    ('2025/2026', 'Kerja Praktik 2025/2026', 'Penilaian KP - Sheet2.json', 'berjalan', True,
     'Diimpor dari spreadsheet "Penilaian KP" (Sheet2), angkatan 2022.'),
    ('2026/2027', 'Kerja Praktik 2026/2027', 'Penilaian KP - Sheet1.json', 'berjalan', True,
     'Diimpor dari spreadsheet "Penilaian KP" (Sheet1), angkatan 2023 — periode berjalan.'),
]
# NIM salah ketik di sheet → NIM di core (dicocokkan dengan NIM yang sudah ada)
KOREKSI_NIM = {
    '22/503360/TK/55010': '22/503460/TK/55010',   # Firsty Tisa Syahdilla — sama dengan koreksi PRGG
    '19/446548/TK/49643': '19/446538/TK/49643',   # Alfian Nur Hidayat — dikonfirmasi Calvin 20 Nov 2026 (446538)
}
# Mahasiswa mundur/pindah: skor sheet tidak diimpor
MUNDUR = {('2025/2026', '22/493315/TK/54034'):
          'Mundur/pindah tempat KP (kolom L: "Pindah tempat KP"); sheet berisi skor 0 di semua butir — tidak diimpor.'}
# Tanggal pelaksanaan salah ketik
KOREKSI_TANGGAL = {('2025/2026', 11): ('27 Desember 2025 s.d. 1 Maret 2025', '27 Desember 2025 s.d. 1 Maret 2026')}
# Skor 0 tunggal: 'nilai' = diimpor apa adanya (nilai sheet tetap), 'kosong' = dianggap belum diisi (penilaian jadi draf)
NOL_TUNGGAL = 'kosong'   # keputusan Calvin 20 Nov 2026 (No 28 Nicholas: butir 5 belum diisi)

BULAN = {'januari': 1, 'februari': 2, 'maret': 3, 'april': 4, 'mei': 5, 'juni': 6, 'juli': 7, 'agustus': 8,
         'september': 9, 'oktober': 10, 'november': 11, 'desember': 12}


def col(a):
    n = 0
    for ch in a: n = n * 26 + ord(ch) - 64
    return n - 1


def rng(a, b):
    return list(range(col(a), col(b) + 1))


def q(v):
    if v is None or v == '': return 'null'
    if isinstance(v, (int, float)): return repr(v)
    return "'" + str(v).replace("'", "''") + "'"


def tgl(s):
    s = (s or '').strip()
    if not s: return None
    m = re.match(r'^(\d{1,2})\s*([A-Za-z]+)\s*(\d{4})$', s)
    if not m: raise ValueError('tanggal tidak dikenal: %r' % s)
    return datetime.date(int(m.group(3)), BULAN[m.group(2).lower()], int(m.group(1)))


def rentang(s):
    s = (s or '').strip()
    if not s: return None, None
    a, b = re.split(r'\s*s\.d\.\s*', s)
    return tgl(a), tgl(b)


def angka(s):
    s = (s or '').strip().replace(',', '.')
    return None if s == '' else float(s)


def huruf(x):
    for t, h in [(80, 'A'), (77.5, 'A-'), (75, 'A/B'), (72.5, 'B+'), (70, 'B'), (67.5, 'B-'), (65, 'B/C'), (62.5, 'C+'),
                 (60, 'C'), (57.5, 'C-'), (55, 'C/D'), (52.5, 'D+'), (50, 'D')]:
        if x >= t: return h
    return 'E'


dosen = {r['kode_dosen']: r for r in csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8'))}
C_DOS, C_INS = rng('W', 'AB'), rng('AG', 'AN')

sql = ['-- 13 · Impor SIPINTAS Kerja Praktik (dibuat otomatis oleh tools/bangun_impor_kp.py)',
       '-- BERISI DATA PRIBADI: jangan di-commit / di-upload ke server. Hapus setelah dijalankan.',
       '-- Jalankan SETELAH migrasi 20261120000400_kerja_praktik.sql. Aman dijalankan ulang.',
       'begin;', '']
ringkas = {}

for kode, nama, fname, status, dibuka, catatan in PERIODE:
    rows = json.load(open(os.path.join(DATA, fname), encoding='utf-8'))['values'][3:]
    rows = [(r + [''] * 47)[:47] for r in rows if len(r) > 2 and r[2].strip()]
    per = f"(select id from sipintas.kp_periode where kode = {q(kode)})"
    sql += [f'-- ================= Periode {kode} ({fname}: {len(rows)} baris)',
            f"insert into sipintas.kp_periode (kode, nama, status, sumber, catatan) values ({q(kode)}, {q(nama)}, {q(status)}, 'impor_sheet', {q(catatan)})",
            '  on conflict (kode) do nothing;',
            f"do $$ begin if (select dikunci from sipintas.kp_periode where kode = {q(kode)}) then raise exception 'Periode {kode} sudah dikunci'; end if; end $$;",
            # komponen & butir disalin dari 2025/2026 bila belum ada
            f"""do $$
declare v_per uuid := {per}; v_src uuid := (select id from sipintas.kp_periode where kode = '2025/2026'); k record; v_kid int;
begin
  if v_per = v_src or exists (select 1 from sipintas.kp_komponen where periode_id = v_per) then return; end if;
  for k in select * from sipintas.kp_komponen where periode_id = v_src order by urutan loop
    insert into sipintas.kp_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, skala_respon, dibuka, petunjuk)
    values (v_per, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, k.skala_respon, {str(dibuka).lower()}, k.petunjuk) returning id into v_kid;
    insert into sipintas.kp_butir (komponen_id, no, pi, clo, uraian, rubrik, label_form, bobot)
    select v_kid, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.label_form, b.bobot from sipintas.kp_butir b where b.komponen_id = k.id;
  end loop;
end $$;""",
            # hapus data impor lama periode ini
            f"delete from sipintas.kp_nilai n using sipintas.kp_penilaian p, sipintas.kp_kelompok k where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id = {per};",
            f"delete from sipintas.kp_kelompok where periode_id = {per};", '']

    grup = collections.OrderedDict()
    for r in rows:
        grup.setdefault(int(r[3]), []).append(r)
    n_mhs = n_final = n_skor = 0
    for no in sorted(grup):
        rs = grup[no]
        kodes = {r[13].strip() for r in rs if r[13].strip()}
        if len(kodes) != 1: lap['Pembimbing tidak seragam/kosong'].append(f'{kode} kel {no}: {kodes}')
        kd = sorted(kodes)[0] if kodes else None
        if kd and kd not in dosen: lap['Kode dosen tidak dikenal'].append(f'{kode} kel {no}: {kd}')

        def pertama(c, rs=rs):
            v = [r[c].strip() for r in rs if r[c].strip()]
            if len(set(v)) > 1: lap['Isian kelompok tidak seragam (dipakai yang pertama)'].append(f'{kode} kel {no} kolom {c}: {sorted(set(v))}')
            return v[0] if v else None

        tq = pertama(col('Q'))
        if (kode, no) in KOREKSI_TANGGAL and tq == KOREKSI_TANGGAL[(kode, no)][0]:
            lap['Tanggal pelaksanaan dikoreksi'].append(f'{kode} kel {no}: "{tq}" → "{KOREKSI_TANGGAL[(kode, no)][1]}"')
            tq = KOREKSI_TANGGAL[(kode, no)][1]
        t1, t2 = rentang(tq)
        if t1 and t2 and t2 < t1: lap['Tanggal selesai < mulai'].append(f'{kode} kel {no}: {tq}')
        links = [pertama(col(c)) for c in 'IJK']
        sql.append(f"insert into sipintas.kp_kelompok (periode_id, no, pembimbing_id, instansi, alamat_instansi, tanggal_mulai, tanggal_selesai, "
                   f"judul_usulan, judul_realisasi, link_proposal, link_laporan, link_poster) values ({per}, {no}, "
                   f"(select orang_id from core.dosen where kode_dosen = {q(kd)}), {q(pertama(col('O')))}, {q(pertama(col('P')))}, "
                   f"{q(t1 and t1.isoformat())}, {q(t2 and t2.isoformat())}, {q(pertama(col('G')))}, {q(pertama(col('H')))}, "
                   f"{q(links[0])}, {q(links[1])}, {q(links[2])});")
        kel = f"(select id from sipintas.kp_kelompok where periode_id = {per} and no = {no})"
        lengkap = {'pembimbing': True, 'instansi': True}
        ada = {'pembimbing': False, 'instansi': False}
        tgl_kom = {'pembimbing': set(), 'instansi': set()}
        for urut, r in enumerate(rs, 1):
            nim = r[2].strip()
            if nim in KOREKSI_NIM:
                lap['NIM dikoreksi'].append(f'{kode} kel {no}: {r[1]} {nim} → {KOREKSI_NIM[nim]}')
                nim = KOREKSI_NIM[nim]
            mhs = f"(select orang_id from core.mahasiswa where nim = {q(nim)})"
            mund = MUNDUR.get((kode, nim))
            ds = [angka(r[c]) for c in C_DOS]
            ins = [angka(r[c]) for c in C_INS]
            komplit = all(x is not None for x in ds) and all(x is not None for x in ins)
            nt = angka(r[col('AR')]) if komplit and not mund else None
            ket = '; '.join(x for x in [r[col('L')].strip(), mund] if x)
            sql.append(f"insert into core.orang (nama, catatan) select {q(r[1].strip())}, 'Dibuat oleh impor KP' where not exists "
                       f"(select 1 from core.mahasiswa where nim = {q(nim)});")
            sql.append(f"insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select o.id, {q(nim)}, {2000 + int(nim[:2])}, 'S1' "
                       f"from core.orang o where o.catatan = 'Dibuat oleh impor KP' and o.nama = {q(r[1].strip())} "
                       f"and not exists (select 1 from core.mahasiswa where nim = {q(nim)}) limit 1;")
            sql.append(f"insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, status, keterangan, nilai_tercatat, huruf_tercatat) "
                       f"values ({kel}, {mhs}, {per}, {urut}, {q('mundur' if mund else 'aktif')}, {q(ket)}, {q(nt)}, {q(r[col('AS')].strip() if nt is not None else None)});")
            n_mhs += 1
            if mund:
                lap['Mundur (skor tidak diimpor)'].append(f'{kode} kel {no}: {r[1]} — {mund}')
                continue
            if komplit:
                p = sum(ds) / 6; i = sum(ins) / 8; tot = 0.6 * p + 0.4 * i
                if abs(round(tot, 2) - (angka(r[col('AR')]) or 0)) > 0.011: lap['Nilai dihitung ≠ sheet'].append(f'{kode} {r[1]}: {tot:.2f} vs {r[col("AR")]}')
                if huruf(round(tot, 2)) != r[col('AS')].strip(): lap['Huruf dihitung ≠ sheet'].append(f'{kode} {r[1]}')
            elif any(x is not None for x in ds + ins):
                lap['Skor sebagian'].append(f'{kode} kel {no}: {r[1]}')
            for kom, sk, ctgl in (('pembimbing', ds, 'U'), ('instansi', ins, 'AE')):
                pen = (f"(select p.id from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id "
                       f"where p.kelompok_id = {kel} and k.kode = '{kom}')")
                nol = [j for j, x in enumerate(sk, 1) if x == 0]
                if nol and len(nol) < len(sk):
                    lap['Skor 0 tunggal'].append(f'{kode} kel {no}: {r[1]} — {kom} butir {nol} = 0 → '
                                                + ('diimpor sebagai nilai 0' if NOL_TUNGGAL == 'nilai' else 'dianggap kosong'))
                    if NOL_TUNGGAL == 'kosong': sk = [None if x == 0 else x for x in sk]
                if any(x is None for x in sk): lengkap[kom] = False
                if any(x is not None for x in sk): ada[kom] = True
                if len({x for x in sk if x is not None}) == 1 and all(x is not None for x in sk):
                    lap[f'Skor seragam ({kom})'].append(f'{kode} kel {no}: {r[1]} = {sk[0]:g}')
                vals = [f"({pen}, {mhs}, (select b.id from sipintas.kp_butir b join sipintas.kp_komponen k on k.id = b.komponen_id "
                        f"where k.periode_id = {per} and k.kode = '{kom}' and b.no = {j}), {x:g})" for j, x in enumerate(sk, 1) if x is not None]
                if vals:
                    sql.append('insert into sipintas.kp_nilai (penilaian_id, mahasiswa_id, butir_id, skor) values ' + ', '.join(vals) + ';')
                    n_skor += len(vals)
                    if r[col(ctgl)].strip(): tgl_kom[kom].add(tgl(r[col(ctgl)]))
            # pembimbing instansi per mahasiswa
            nmI, tI, bI = r[col('AF')].strip(), r[col('AE')].strip(), r[col('AP')].strip()
            if any(x is not None for x in ins) and (nmI or tI or bI):
                pen = (f"(select p.id from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id "
                       f"where p.kelompok_id = {kel} and k.kode = 'instansi')")
                sql.append(f"insert into sipintas.kp_penilai_instansi (penilaian_id, mahasiswa_id, nama, tanggal, link_bukti) values "
                           f"({pen}, {mhs}, {q(nmI)}, {q(tI and tgl(tI).isoformat())}, {q(bI)});")
            if any(x is not None for x in ins) and not nmI:
                lap['Nama pembimbing instansi kosong'].append(f'{kode} kel {no}: {r[1]}')
        for kom in ('pembimbing', 'instansi'):
            if not ada[kom]: continue
            if len(tgl_kom[kom]) > 1: lap['Tanggal penilaian berbeda dalam kelompok (dipakai terakhir)'].append(f'{kode} kel {no} {kom}: {sorted(tgl_kom[kom])}')
            t = max(tgl_kom[kom]).isoformat() if tgl_kom[kom] else None
            if not t: lap['Tanggal penilaian kosong'].append(f'{kode} kel {no} {kom}')
            fin = lengkap[kom]
            n_final += fin
            sql.append(f"update sipintas.kp_penilaian p set tanggal = {q(t)}, dikunci = {str(fin).lower()}, "
                       f"dikirim_at = {'now()' if fin else 'null'}, sumber = 'impor_sheet' from sipintas.kp_komponen k "
                       f"where k.id = p.komponen_id and p.kelompok_id = {kel} and k.kode = '{kom}';")
        sql.append('')
    kosong = [no for no, rs in grup.items() if not any(r[col('W')].strip() or r[col('AG')].strip() for r in rs)]
    ringkas[kode] = dict(baris=len(rows), kelompok=len(grup), anggota=n_mhs, penilaian_final=n_final, skor=n_skor, kelompok_belum_dinilai=kosong)

# ---------------------------------------------------------------- respons Google Form instansi
fr = json.load(open(os.path.join(DATA, 'Form Penilaian Instansi KP - Responses.json'), encoding='utf-8'))['values']
hdr = [h.strip() for h in fr[0]]
sql.append('-- ================= Respons Google Form instansi')
for r in fr[1:]:
    r = (r + [''] * len(hdr))[:len(hdr)]
    d = dict(zip(hdr, r))
    obj = {'waktu': d['Timestamp'], 'email': d['Email Address'], 'nama': d['Nama Mahasiswa'], 'nim': d['NIM'],
           'pelaksanaan': d['Pelaksanaan Kerja Praktik'], 'nama_penilai': d['Nama Pembimbing Instansi'],
           'judul_laporan': d['Judul Laporan Kerja Praktik'],
           'skor': [d[h] for h in hdr if h.startswith('Materi Penilaian')],
           'keterampilan_khusus': d.get('Keterampilan khusus/kajian', ''), 'saran': d.get('Saran untuk mahasiswa', '')}
    sql.append(f"select private.kp_simpan_respon({q(json.dumps(obj, ensure_ascii=False))}::jsonb, 'impor_sheet', true);")
ringkas['respon_form'] = len(fr) - 1

sql += ['', '-- Pemeriksaan',
        "select p.kode, count(*) as anggota, count(r.nilai_akhir) as bernilai, "
        "count(*) filter (where r.huruf is distinct from r.huruf_tercatat and r.nilai_akhir is not null) as huruf_beda, "
        "max(abs(r.selisih_tercatat)) as selisih_maks "
        "from sipintas.v_kp_rekap r join sipintas.kp_periode p on p.id = r.periode_id group by p.kode order by 1;",
        "select count(*) as respon, count(mahasiswa_id) as respon_cocok from sipintas.kp_respon_instansi;",
        'commit;']
open(os.path.join(OUT, '13_impor_kp.sql'), 'w', encoding='utf-8').write('\n'.join(sql) + '\n')

md = ['# Laporan impor SIPINTAS Kerja Praktik', '', f'Dibuat {datetime.date.today()} oleh `tools/bangun_impor_kp.py`. **Data pribadi — jangan di-commit.**', '',
      '## Ringkasan', '']
for k, v in ringkas.items(): md.append(f'- **{k}**: {v}')
for k, v in lap.items():
    md += ['', f'## {k} ({len(v)})', ''] + [f'- {x}' for x in v]
open(os.path.join(OUT, 'laporan_impor_kp.md'), 'w', encoding='utf-8').write('\n'.join(md) + '\n')
print(json.dumps(ringkas, ensure_ascii=False, indent=1))
for k, v in lap.items(): print(f'{k}: {len(v)}')
