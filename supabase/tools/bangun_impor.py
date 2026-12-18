#!/usr/bin/env python3
"""Bangun SQL impor MyDTGD (core + SIPINTAS skripsi) dari ekspor spreadsheet.
Input  : data/dosen.csv, data/tendik.json, data/mahasiswa.json, data/penilaian.json, data/catatan.json
Output : out/06_impor_core.sql, out/07_impor_skripsi.sql, out/laporan_impor.md
"""
import csv, json, re, sys, collections, datetime, os

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data'); OUT = os.path.join(BASE, 'out')
os.makedirs(OUT, exist_ok=True)
lap = collections.defaultdict(list)          # laporan per kategori

def q(s):  # literal SQL
    return 'null' if s is None or s == '' else "'" + str(s).replace("'", "''") + "'"

# ------------------------------------------------------------------ core
dosen = list(csv.DictReader(open(os.path.join(DATA, 'dosen.csv'), encoding='utf-8')))
tendik = json.load(open(os.path.join(DATA, 'tendik.json')))
mhs_rows = json.load(open(os.path.join(DATA, 'mahasiswa.json')))['values']
mhs_hdr, mhs_rows = mhs_rows[0], [r + [''] * (7 - len(r)) for r in mhs_rows[1:] if r and r[0].strip()]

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

MHS_BY_NIM = {r[1].strip().upper(): r for r in mhs_rows}
MHS_BY_NAMA = collections.defaultdict(list)
for r in mhs_rows: MHS_BY_NAMA[r[3].strip().lower()].append(r)

def norm_nim(s):
    s = re.sub(r'\s', '', (s or '')).upper()
    m = re.match(r'^(\d{2})/?(\d{6})/?([A-Z]{2,4})/?(\d{5})$', s)
    return f'{m[1]}/{m[2]}/{m[3]}/{m[4]}' if m else None

# Akses awal (dari spreadsheet Akses + daftar admin yang tertanam di JS skripsi)
AKSES = [
    ('calvin.wijaya@mail.ugm.ac.id', '*', 'superadmin', None, 'Dari tab Akses'),
    ('helmy@ugm.ac.id', 'sipintas', 'admin', 'admin skripsi', 'Admin di proposalskripsi.js, ujianskripsi.js, rekapskripsi.js'),
    ('afiat@ugm.ac.id', 'sipintas', 'pemantau', 'rekap skripsi', 'Tercantum di ADMIN_EMAILS rekapskripsi.js'),
    ('cecep.pratama@ugm.ac.id', 'sipintas', 'pemantau', 'rekap skripsi', 'Tercantum di ADMIN_EMAILS rekapskripsi.js'),
    ('herisutanta@ugm.ac.id', 'sipintas', 'pemantau', 'rekap skripsi', 'Tercantum di ADMIN_EMAILS rekapskripsi.js'),
    ('madeandi@ugm.ac.id', 'sipintas', 'pemantau', 'rekap skripsi', 'Tercantum di ADMIN_EMAILS rekapskripsi.js'),
]

def status_ok(s): return (s or '').strip() or 'Aktif'

core = ['-- 06 · Impor data orang & akses dari "Autentifikasi MyDTGD" (dibuat otomatis oleh bangun_impor.py)',
        '-- BERISI DATA PRIBADI: jangan di-commit / di-upload ke server. Hapus setelah dijalankan.',
        'begin;', '']
def upsert_orang(email, nama):
    return (f"insert into core.orang (email, nama) values ({q(email.strip().lower())}, {q(nama.strip())}) "
            f"on conflict (email) do update set nama = excluded.nama;")
def oid(email): return f"(select id from core.orang where email = {q(email.strip().lower())})"

for d in dosen:
    core.append(upsert_orang(d['email'], d['nama']))
    core.append("insert into core.dosen (orang_id, kode_dosen, nama_gelar, nip, kbk, lab, prodi_homebase, status) values "
                f"({oid(d['email'])}, {q(d['kode_dosen'].strip())}, {q(d['nama_gelar'])}, {q(d['nip'])}, {q(d['kbk'])}, "
                f"{q(d['lab'])}, {q(d['prodi_homebase'])}, {q(status_ok(d['status']))}) on conflict (orang_id) do update set "
                "kode_dosen = excluded.kode_dosen, nama_gelar = excluded.nama_gelar, nip = excluded.nip, kbk = excluded.kbk, "
                "lab = excluded.lab, prodi_homebase = excluded.prodi_homebase, status = excluded.status;")
core.append('')
for e, nama, nip, jab, st in tendik:
    core.append(upsert_orang(e, nama))
    core.append(f"insert into core.tendik (orang_id, nip, jabatan, status) values ({oid(e)}, {q(nip)}, {q(jab)}, {q(status_ok(st))}) "
                "on conflict (orang_id) do update set nip = excluded.nip, jabatan = excluded.jabatan, status = excluded.status;")
core.append('')
mhs_vals = []
for r in mhs_rows:
    e, nim, niu, nama, ang, jen, st = [c.strip() for c in r[:7]]
    nimn = norm_nim(nim)
    if not nimn: lap['Mahasiswa (tab) NIM tidak valid'].append(f'{nim} {nama}'); continue
    mhs_vals.append({'email': e.lower(), 'nim': nimn, 'nama': nama, 'angkatan': int(ang) if ang.isdigit() else None,
                     'jenjang': jen or 'S1', 'status': status_ok(st)})
core.append("with d as (select * from jsonb_to_recordset($json$" + json.dumps(mhs_vals, ensure_ascii=False) +
            "$json$::jsonb) as x(email text, nim text, nama text, angkatan smallint, jenjang text, status text)),")
core.append("o as (insert into core.orang (email, nama) select email, nama from d on conflict (email) do update set nama = excluded.nama returning id, email)")
core.append("insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, status) select o.id, d.nim, d.angkatan, d.jenjang, d.status "
            "from d join o using (email) on conflict (orang_id) do update set nim = excluded.nim, angkatan = excluded.angkatan, "
            "jenjang = excluded.jenjang, status = excluded.status;")
core.append('')
for e, app, lvl, peran, cat in AKSES:
    core.append(f"insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, catatan) values ({oid(e)}, {q(app)}, {q(lvl)}, "
                f"{q(peran)}, {q(cat)}) on conflict (orang_id, aplikasi_id) do update set level = excluded.level, "
                "peran_khusus = excluded.peran_khusus, catatan = excluded.catatan;")
core += ['', 'commit;', '',
         "select (select count(*) from core.dosen) dosen, (select count(*) from core.tendik) tendik, "
         "(select count(*) from core.mahasiswa) mahasiswa, (select count(*) from core.akses) akses;"]
open(os.path.join(OUT, '06_impor_core.sql'), 'w', encoding='utf-8').write('\n'.join(core) + '\n')

# ------------------------------------------------------------------ skripsi
P = json.load(open(os.path.join(DATA, 'penilaian.json')))['values']
rows = [r + [''] * (100 - len(r)) for r in P if len(r) > 2 and r[2].strip()]
C = json.load(open(os.path.join(DATA, 'catatan.json')))['values']
cat_by_nim = {}
for r in C:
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

# hitung ulang (simulasi rumus database) untuk laporan perubahan nilai
def rata(xs):
    xs = [x for x in xs if x is not None]
    return sum(xs) / len(xs)
def hitung(t, skor):
    if t == 'proposal': return round(rata(skor), 2)
    return round((2 * rata(skor[:7]) + 2 * rata(skor[7:10]) + rata(skor[10:12])) / 5, 2)
for ta in data:
    for u in ta['ujian']:
        for peran, v in u['nilai'].items():
            baru = hitung(u['tahap'], v['skor'])
            if v['lama'] is not None and abs(baru - v['lama']) > 0.005:
                lap['Nilai penilai berubah setelah dihitung ulang dari butir'].append(
                    f"{ta['nama']} ({ta['nim']}) {u['tahap']}/{peran}: sheet {v['lama']:.2f} → database {baru:.2f}")

js = json.dumps(data, ensure_ascii=False)
assert '$json$' not in js
sk = f"""-- 07 · Impor SIPINTAS Skripsi dari spreadsheet "Penilaian Skripsi" + "Catatan Skripsi"
-- Dibuat otomatis oleh bangun_impor.py. BERISI DATA PRIBADI & NILAI: jangan di-commit / di-upload ke server.
-- Jalankan SETELAH 06_impor_core.sql. Aman dijalankan ulang (menghapus data impor_sheet lama terlebih dahulu).
begin;

delete from sipintas.tugas_akhir where jenis = 'skripsi' and sumber = 'impor_sheet';
alter table sipintas.penguji disable trigger trg_cek_pembimbing;   -- data lama: ketua ≠ pembimbing dibiarkan apa adanya

do $imp$
declare
  d jsonb := $json${js}$json$::jsonb;
  t jsonb; u jsonb; pr text; v_m uuid; v_ta uuid; v_u uuid; v_p uuid; v_penilai uuid;
begin
  for t in select * from jsonb_array_elements(d) loop
    select orang_id into v_m from core.mahasiswa where nim = t->>'nim';
    if v_m is null then
      insert into core.orang (email, nama) values (nullif(t->>'email',''), t->>'nama')
        on conflict (email) do update set nama = excluded.nama returning id into v_m;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
        values (v_m, t->>'nim', (2000 + left(t->>'nim', 2)::int)::smallint, 'S1');
    end if;

    insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, judul_akhir, link_proposal, link_naskah,
                                      no_urut, sumber, catatan_admin)
    values ('skripsi', v_m, t->>'status', t->>'judul_proposal', t->>'judul_akhir', t->>'link_proposal', t->>'link_naskah',
            (t->>'no_urut')::int, 'impor_sheet', t->>'catatan_admin')
    returning id into v_ta;

    if t->>'pembimbing' is not null then
      insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id)
      values (v_ta, 1, (select orang_id from core.dosen where kode_dosen = t->>'pembimbing'));
    end if;

    for u in select * from jsonb_array_elements(t->'ujian') loop
      insert into sipintas.ujian (tugas_akhir_id, tahap, tanggal, status, dikunci)
      values (v_ta, u->>'tahap', (u->>'tanggal')::date, u->>'status', u->>'status' = 'selesai')
      returning id into v_u;                                  -- trigger mengisi ketua = pembimbing

      for pr in select * from jsonb_object_keys(u->'penguji') loop
        insert into sipintas.penguji (ujian_id, peran, orang_id)
        values (v_u, pr, (select orang_id from core.dosen where kode_dosen = u->'penguji'->>pr))
        on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
      end loop;

      for pr in select * from jsonb_object_keys(u->'nilai') loop
        select orang_id into v_penilai from sipintas.penguji where ujian_id = v_u and peran = pr;
        insert into sipintas.penilaian (ujian_id, peran, penilai_id, dikunci, dikirim_at, sumber)
        values (v_u, pr, v_penilai, true, (u->>'tanggal')::timestamptz, 'impor_sheet')
        returning id into v_p;
        insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor)
        select v_p, r.id, (u->'nilai'->pr->'skor'->>(r.no - 1))::numeric
        from sipintas.rubrik r where r.jenis = 'skripsi' and r.tahap = u->>'tahap' and r.aktif;
        update sipintas.penilaian set nilai = private.hitung_penilaian(v_p) where id = v_p;
      end loop;

      if u ? 'catatan' then
        insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran)
        values (v_u, u->'catatan'->>'judul', u->'catatan'->>'metode', u->'catatan'->>'penulisan', u->'catatan'->>'saran');
      end if;
    end loop;
  end loop;
end $imp$;

alter table sipintas.penguji enable trigger trg_cek_pembimbing;
commit;

-- Ringkasan
select status, count(*) from sipintas.tugas_akhir group by status order by 1;
select huruf, count(*) from sipintas.v_rekap group by huruf order by 1;
"""
open(os.path.join(OUT, '07_impor_skripsi.sql'), 'w', encoding='utf-8').write(sk)

# ------------------------------------------------------------------ laporan
L = ['# Laporan impor SIPINTAS Skripsi', '',
     f'Dibuat {datetime.datetime.now():%Y-%m-%d %H:%M}. Sumber: Sheet1 Penilaian Skripsi ({len(rows)} baris), Catatan Skripsi, Autentifikasi MyDTGD.', '',
     f'- Tugas akhir diimpor: **{len(data)}**',
     f"- Status: " + ', '.join(f'{k} {v}' for k, v in collections.Counter(t['status'] for t in data).most_common()),
     f"- Ujian: {sum(len(t['ujian']) for t in data)} · Penilaian: {sum(len(u['nilai']) for t in data for u in t['ujian'])} · Catatan revisi: {sum('catatan' in u for t in data for u in t['ujian'])}",
     f'- Orang: dosen {len(dosen)}, tendik {len(tendik)}, mahasiswa (tab) {len(mhs_vals)}', '']
for k, v in lap.items():
    L.append(f'## {k} ({len(v)})'); L += [f'- {x}' for x in v]; L.append('')
open(os.path.join(OUT, 'laporan_impor.md'), 'w', encoding='utf-8').write('\n'.join(L))
print('\n'.join(L[:8])); print({k: len(v) for k, v in lap.items()})
