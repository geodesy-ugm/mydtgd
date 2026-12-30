#!/usr/bin/env python3
"""Bangun _impor_lokal/27_impor_beban_mengajar_<semester>.sql + laporan dari "Pembagian Beban Mengajar.xlsx".

Pakai (dari folder D:\\MyDTGD):
    python supabase/tools/bangun_impor_beban_mengajar.py "<file.xlsx>" 2026-2 [folder_keluaran]
    2026-1 = Gasal 2026/2027, 2026-2 = Genap 2026/2027 (kode semester SIPORTO)
    default folder_keluaran = supabase/_impor_lokal

Aturan (30 Des 2026):
  * Lembar yang dibaca: "Sem N" (S1 reguler), "IUP Sem N", "S2", "S2 - MBR", "S3". Judul semester di tiap lembar
    diabaikan karena banyak yang tidak diperbarui; semester ditentukan argumen kedua.
  * Yang diimpor hanya kolom yang TERLIHAT dan punya nama mata kuliah. Kolom tersembunyi = sisa file lama berisi
    pengisi "1" di baris dosen luar; kolom tersembunyi yang memuat nama dosen dilaporkan.
  * Kolom kembar (nama sama) di lembar S1 = kelas A, B, ...; lembar IUP = kelas IUP.
  * Isi sel disimpan seperti diketik: =4/14 -> 4/14.
  * Baris terakhir tanpa nama (kuning/oranye, nomor 42/40) = dosen luar yang diminta.
  * Mata kuliah dipadankan ke katalog SIPORTO: S1 ke Kurikulum 2026 (nama sama setelah "&" = "dan"), lalu daftar
    PADANAN di bawah. Nama, kode, dan sifat selalu mengikuti SIPORTO; sifat dari Excel hanya dipakai bila SIPORTO
    kosong. SKS Excel yang berbeda disimpan sebagai SKS khusus dan ditandai di layar.
  * Dosen dipadankan lewat kode dosen. Purna tugas dicatat di core.dosen dengan status Pensiun, tanpa email/login.
  * Skrip SQL: satu blok DO (atomik); menolak bila matriks semester itu sudah berisi. Di akhir menampilkan
    perbandingan beban per dosen dengan hitungan ulang dari Excel.
"""
import csv
import json
import os
import re
import sys
from collections import Counter, OrderedDict, defaultdict
from datetime import datetime
from fractions import Fraction

import openpyxl
from openpyxl.utils import column_index_from_string, get_column_letter

AKAR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

DOSEN = [  # pola nama di Excel -> kode dosen (core.dosen.kode_dosen)
    (r"rochmad", "RMY"), (r"diyono", "DYN"), (r"nurroh?c?h?mat", "NRW"), (r"leni s", "LSH"), (r"harintaka", "HRT"),
    (r"catur", "CAR"), (r"yulaikhah", "YLK"), (r"bilal", "BLM"), (r"basith", "ABS"), (r"purnama", "PBS"),
    (r"dwi lestari", "DWL"), (r"trias", "TAD"), (r"heri sutanta", "HST"), (r"made andi", "IMA"), (r"dedi atunggal", "DAT"),
    (r"bambang kun", "BKC"), (r"ruli andaru", "RAN"), (r"cecep", "CPT"), (r"dany puguh", "DPL"), (r"hilmiyati", "HIL"),
    (r"maritsa", "MFN"), (r"ressy", "RSF"), (r"febrian", "FFS"), (r"bagas", "MBS"), (r"calvin", "CLV"),
]
PURNA = OrderedDict([  # purna tugas yang masih diperbantukan (keterangan Calvin 30 Des 2026)
    ("prijono", ("Prijono Nugroho D.", "Ir. Prijono Nugroho D., MS., Ph.D.")),
    ("djurdjani", ("Djurdjani", "Ir. Djurdjani, M.S., M.Eng., Ph.D.")),
    ("subaryono", ("Subaryono", "Ir. Subaryono, MA., Ph.D.")),
    ("istarno", ("Istarno", "Dr. Ir. Istarno, Dip. LIS., MT.")),
])

# (jenjang, nama di Excel yang dinormalkan) -> (kurikulum, kode, nama di SIPORTO, catatan bila namanya berbeda)
PADANAN = {
    # S1 yang namanya berbeda / tidak ada di Kurikulum 2026
    ("S1", "praktikum sig"): ("S1-2026", "TKGD262403", "Praktikum Sistem Informasi Geografis", None),
    ("S1", "konsep keteknikan untuk peradaban"): ("S1-2026", "UNKU262116", "Keterampilan Masa Depan Berkelanjutan", "padanan resmi KKUP di Kurikulum 2026"),
    ("S1", "kkup"): ("S1-2026", "UNKU262116", "Keterampilan Masa Depan Berkelanjutan", "padanan resmi KKUP di Kurikulum 2026"),
    ("S1", "pendidikan agama"): ("S1-2021", "FIU214701", "Pendidikan Agama", "Kurikulum 2026 memecahnya per agama; dipakai MK gabungan K2021"),
    ("S1", "proyek rekayasa geodesi-geomatika"): ("S1-2021", "TKD214703", "Proyek Rekayasa Geodesi-Geomatika", "nama & SKS sama dengan K2021"),
    ("S1", "industri geospasial"): ("S1-2021", "TKD214783", "Industri Geospasial", "nama sama dengan K2021; di K2026: Industri dan Kewirausahaan Geospasial"),
    # S2
    ("S2", "sistem referensi dan penentuan posisi"): ("S2-2021", "TKD226201", "Sistem Referensi dan Penentuan Posisi", None),
    ("S2", "komputasi spasial"): ("S2-2021", "TKD226205", "Komputasi Geospasial", "nama di SIPORTO berbeda, pengampunya sama"),
    ("S2", "pemodelan deformasi dan geodinamika"): ("S2-2021", "TKD227202", "Pemodelan Deformasi dan Geodinamika", None),
    ("S2", "sains data geospasial"): ("S2-2021", "TKD227203", "Sains Data Geospasial", None),
    ("S2", "manajemen pertanahan"): ("S2-2021", "TKD227105", "Manajemen Pertanahan", None),
    ("S2", "penetapan dan penegasan batas laut"): ("S2-2021", "TKD227207", "Penetapan dan Penegasan Batas Laut", None),
    ("S2", "penetapan dan penegasan batas darat"): ("S2-2021", "TKD227107", "Penetapan dan Penegasan Batas Darat", None),
    ("S2", "ekstraksi informasi citra"): ("S2-2021", "TKD227209", "Ekstraksi Informasi Citra", None),
    ("S2", "pemetaan dengan sensor aktif"): ("S2-2021", "TKD227110", "Pemetaan dengan Sensor Aktif", None),
    ("S2", "pemodelan dan visualisasi 3d"): ("S2-2021", "TKD227112", "Pemodelan dan Visualisasi 3D", None),
    ("S2", "sistem pengambilan keputusan berbasis spasial"): ("S2-2021", "TKD227204", "Sistem Pengambilan Keputusan Berbasis Spasial", None),
    ("S2", "estimasi dan analisis data"): ("S2-2021", "TKD226104", "Estimasi dan Analisis Data", None),
    ("S2", "metodologi penelitian"): ("S2-2021", "TKD226204", "Metodologi Penelitian", None),
    ("S2", "filsafat ilmu pengetahuan"): ("S2-2021", "TANPAKODE-S2-04", "Filsafat Ilmu", "nama di SIPORTO lebih pendek"),
    ("S2", "pengembangan pertanahan"): ("S2-2021", "TKD227206", "Pengembangan Pertanahan", None),
    ("S2", "pemetaan laut lanjut"): ("S2-2021", "TKD227113", "Pemetaan Laut Lanjut", None),
    ("S2", "manajemen perbatasan"): ("S2-2021", "TKD227208", "Manajemen Perbatasan", None),
    ("S2", "seminar 1"): ("S2-2021", "TKD227114", "Seminar 1", None),
    ("S2", "seminar 2"): ("S2-2021", "TKD227115", "Seminar 2", None),
    ("S2", "seminar 3"): ("S2-2021", "TKD227116", "Seminar 3", None),
    ("S2", "proposal penelitian"): ("S2-2021", "TKD227213", "Proposal Penelitian", None),
    ("S2", "penelitian 1"): ("S2-2021", "TKD227214", "Penelitian 1", None),
    ("S2", "penelitian 2"): ("S2-2021", "TKD227215", "Penelitian 2", None),
    ("S2", "publikasi 1"): ("S2-2021", "TKD227216", "Publikasi 1", None),
    ("S2", "publikasi 2"): ("S2-2021", "TKD227217", "Publikasi 2", None),
    # S3
    ("S3", "metodologi penelitian"): ("S3-2021", "TKD228101", "Metodologi Penelitian", None),
    ("S3", "topik khusus geomatika"): ("S3-2021", "TKD228103", "Topik Khusus Teknik Geomatika", None),
    ("S3", "penyiapan dan analisis data"): ("S3-2021", "TKD228104", "Penyiapan dan Metode Analisis Data", None),
    ("S3", "topik lanjut pengembangan iig dan pertanahan"): ("S3-2021", "TKD228206", "Infrastruktur Informasi Pertanahan dan Geospasial", "PERLU DICEK: paling dekat, namanya tidak persis"),
}
SIFAT = {"W": "W", "WK": "PW", "PW": "PW", "P": "P", "U": "U"}
JENJANG = {"S1": "S1", "IUP": "S1", "S2": "S2", "MBR": "S2", "S3": "S3"}
LABEL = {"S1": "S1 Reguler", "IUP": "S1 IUP", "S2": "S2", "MBR": "S2 MBR", "S3": "S3"}


def norm(s):
    s = re.sub(r"\s+", " ", str(s or "").replace("&", " dan ").replace("\u2019", "'")).strip().lower()
    return s


def lembar(nama):
    """Nama lembar -> (program, semester_ke) atau None."""
    n = norm(nama)
    m = re.fullmatch(r"sem(?:ester)? (\d)", n)
    if m: return "S1", int(m.group(1))
    m = re.fullmatch(r"iup sem(?:ester)? (\d)", n)
    if m: return "IUP", int(m.group(1))
    if n == "s2": return "S2", None
    if re.fullmatch(r"s2 ?-? ?mbr", n): return "MBR", None
    if n == "s3": return "S3", None
    return None


def angka(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else 0


def isian(rumus, nilai):
    """Isi sel -> teks seperti diketik ('1', '4/14', '0.5') atau None."""
    if isinstance(rumus, str) and rumus.startswith("="):
        m = re.fullmatch(r"=\s*(\d+(?:\.\d+)?)\s*/\s*(\d+)\s*", rumus)
        if m: return f"{m.group(1)}/{m.group(2)}"
    if not angka(nilai): return None
    f = Fraction(nilai).limit_denominator(1000)
    return str(f.numerator) if f.denominator == 1 else format(round(float(nilai), 4), "g")


def pecahan(t):
    a, _, b = t.partition("/")
    return Fraction(a) / Fraction(b or 1)


def siapa(nama):
    n = norm(nama)
    for pola, kode in DOSEN:
        if re.search(pola, n): return kode
    for kunci in PURNA:
        if kunci in n: return "purna:" + kunci
    return None


def katalog_2026():
    p = os.path.join(AKAR, "siporto", "assets", "template", "mk_kurikulum2026_S1.csv")
    with open(p, encoding="utf-8-sig", newline="") as f:
        return {norm(r["nama"]): ("S1-2026", r["kode"], r["nama"], None) for r in csv.DictReader(f, delimiter=";")}


def baca(path):
    wb, wv = openpyxl.load_workbook(path), openpyxl.load_workbook(path, data_only=True)
    k26 = katalog_2026()
    kolom, lap = [], defaultdict(list)
    excel_lembar = {}
    for nama in wb.sheetnames:
        jenis = lembar(nama)
        if not jenis: continue
        prog, ke = jenis
        ws, wd = wb[nama], wv[nama]
        rs = next(r for r in range(1, 20) if norm(ws.cell(r, 3).value) == "bobot sks")
        rnm, r0 = rs + 3, rs + 4
        c_jml = next(c for c in range(4, ws.max_column + 1) if norm(ws.cell(rnm, c).value) == "jumlah kelas")
        sembunyi = {i for d in ws.column_dimensions.values() if d.hidden for i in range(d.min, d.max + 1)}
        baris, r_luar = [], None
        for r in range(r0, ws.max_row + 1):
            nm = ws.cell(r, 3).value
            if nm and str(nm).strip(): baris.append((r, str(nm).strip())); continue
            if any(angka(wd.cell(r, c).value) for c in range(4, c_jml)): r_luar = r
            break
        # beban menurut Excel (apa adanya) per dosen di lembar ini
        excel_lembar[nama] = {siapa(n) or n: wd.cell(r, c_jml + 1).value for r, n in baris}
        kembar, urut = Counter(), 0
        for c in range(4, c_jml):
            huruf = get_column_letter(c)
            mk = ws.cell(rnm, c).value
            mk = re.sub(r"\s+", " ", str(mk)).strip() if mk else ""
            isi = [(siapa(n), isian(ws.cell(r, c).value, wd.cell(r, c).value), n) for r, n in baris]
            isi = [x for x in isi if x[1]]
            ada_dosen = bool(isi)
            if c in sembunyi or not re.search(r"[a-z]", mk.lower()):
                if ada_dosen:
                    lap["tersembunyi"].append(f"{nama}!{huruf}: kolom tersembunyi/tanpa nama MK, tetapi berisi angka untuk "
                                              + ", ".join(n for _, _, n in isi) + f" (SKS {ws.cell(rs, c).value}). Tidak diimpor.")
                continue
            kunci = (JENJANG[prog], norm(mk))
            pad = PADANAN.get(kunci) or (k26.get(kunci[1]) if kunci[0] == "S1" else None)
            if not pad:
                lap["tanpa_padanan"].append(f"{nama}!{huruf}: {mk}")
                continue
            for kd, _, n in isi:
                if not kd: lap["dosen_tak_dikenal"].append(f"{nama}!{huruf}: {n}")
            kembar[pad[1]] += 1
            kls = ("IUP" + (str(kembar[pad[1]]) if kembar[pad[1]] > 1 else "")) if prog == "IUP" else chr(64 + kembar[pad[1]])
            urut += 1
            luar = isian(ws.cell(r_luar, c).value, wd.cell(r_luar, c).value) if r_luar else None
            sifat = SIFAT.get(str(ws.cell(rs - 1, c).value or "").strip().upper())
            kolom.append(dict(lembar=nama, sel=huruf, program=prog, ke=ke, excel=mk, kurikulum=pad[0], kode=pad[1], nama=pad[2], ket=pad[3],
                              kelas=kls, n=int(angka(wd.cell(rs + 2, c).value) or 1), sks=angka(wd.cell(rs, c).value), sifat=sifat, luar=luar,
                              urutan=urut, isi=[[kd, v] for kd, v, _ in isi if kd]))
    # rekap Excel apa adanya
    gab = {}
    if "Matriks-Gab" in wv.sheetnames:
        g = wv["Matriks-Gab"]
        for r in range(6, 36):
            kd = siapa(g.cell(r, 3).value)
            if kd: gab[kd] = dict(total=angka(g.cell(r, 4).value), s1=angka(g.cell(r, 6).value), s2=angka(g.cell(r, 8).value))
    return kolom, lap, excel_lembar, gab


def hitung(kolom):
    beban = defaultdict(lambda: defaultdict(Fraction))
    for k in kolom:
        q = sum((pecahan(v) for _, v in k["isi"]), Fraction(0)) + (pecahan(k["luar"]) if k["luar"] else 0)
        for kd, v in k["isi"]:
            beban[kd][k["program"]] += k["n"] * pecahan(v) * Fraction(str(k["sks"])) / q
    return beban


SQL = r"""-- =====================================================================
-- MyDTGD v2.0 - IMPOR PEMBAGIAN BEBAN MENGAJAR %(label)s (dibuat %(waktu)s oleh supabase/tools/bangun_impor_beban_mengajar.py)
-- Sumber: %(sumber)s. Berisi data beban dosen: jangan di-commit/upload; hapus setelah dijalankan.
-- Jalankan SETELAH migrations/20261230000300_beban_mengajar.sql (SQL Editor -> tempel -> Run). Satu blok, atomik.
-- Bila matriks %(sem)s sudah berisi, skrip berhenti tanpa mengubah apa pun.
-- Hasil akhir = tabel perbandingan: semua baris harus "cocok".
-- =====================================================================
do $impor$
declare
  d jsonb := $j$%(data)s$j$;
  v_sem text := d ->> 'semester'; k jsonb; i jsonb; p jsonb; v_mk uuid; v_sks numeric; v_sifat text; v_id uuid; v_o uuid; v_kurang text;
begin
  if to_regclass('sipintas.bm_kelas') is null then
    raise exception 'Jalankan dahulu migrasi 20261230000300_beban_mengajar.sql.';
  end if;
  if exists (select 1 from sipintas.bm_kelas x where x.semester = v_sem) then
    raise exception 'Matriks %% sudah berisi data. Impor dihentikan agar tidak menimpa. Untuk mengulang, hapus dahulu semesternya di SIPINTAS.', v_sem;
  end if;

  -- semua mata kuliah harus sudah ada di SIPORTO; bila ada yang kurang, tidak ada yang disimpan
  select string_agg(distinct (x ->> 'kurikulum') || ' ' || (x ->> 'kode') || ' ' || (x ->> 'nama'), '; ') into v_kurang
  from jsonb_array_elements(d -> 'kolom') x
  where not exists (select 1 from siporto.mata_kuliah m where m.kurikulum_id = x ->> 'kurikulum' and (m.kode = x ->> 'kode' or lower(m.nama) = lower(x ->> 'nama')));
  if v_kurang is not null then
    raise exception 'Impor dibatalkan, belum ada yang disimpan. Mata kuliah berikut belum ada di SIPORTO: %%. Tambahkan dahulu di SIPORTO (Kelola, Mata kuliah), lalu jalankan lagi.', v_kurang;
  end if;

  -- purna tugas: pakai data dosen yang sudah ada bila namanya sama, selain itu tambah tanpa email & tanpa login.
  -- Orang yang tercatat sebagai tamu tidak diubah menjadi dosen, karena hak aksesnya ikut berubah.
  for p in select x from jsonb_array_elements(d -> 'purna') x loop
    v_o := null;
    select o.id into v_o from core.orang o join core.dosen y on y.orang_id = o.id
    where o.nama ~* ('\m' || (p ->> 'kunci') || '\M') order by o.created_at limit 1;
    if v_o is null then
      insert into core.orang (nama, aktif, catatan)
      values (p ->> 'nama', false, 'Dosen purna tugas yang masih diperbantukan mengajar (Pembagian Beban Mengajar).') returning id into v_o;
    end if;
    insert into core.dosen (orang_id, nama_gelar, status) values (v_o, p ->> 'gelar', 'Pensiun') on conflict (orang_id) do nothing;
  end loop;

  insert into sipintas.bm_semester (kode, catatan) values (v_sem, d ->> 'catatan') on conflict (kode) do nothing;

  for k in select x from jsonb_array_elements(d -> 'kolom') x loop
    select m.id, m.sks, m.sifat into v_mk, v_sks, v_sifat from siporto.mata_kuliah m
    where m.kurikulum_id = k ->> 'kurikulum' and (m.kode = k ->> 'kode' or lower(m.nama) = lower(k ->> 'nama'))
    order by (lower(m.nama) = lower(k ->> 'nama')) desc, (m.kode = k ->> 'kode') desc limit 1;
    insert into sipintas.bm_kelas (semester, program, semester_ke, mk_id, kelas, jumlah_kelas, sks_khusus, sifat_khusus, luar, urutan)
    values (v_sem, k ->> 'program', (k ->> 'ke')::smallint, v_mk, k ->> 'kelas', (k ->> 'n')::smallint,
            case when (k ->> 'sks')::numeric is distinct from v_sks then (k ->> 'sks')::numeric end,
            case when v_sifat is null then k ->> 'sifat' end, k ->> 'luar', (k ->> 'urutan')::smallint)
    returning id into v_id;
    for i in select x from jsonb_array_elements(k -> 'isi') x loop
      v_o := null;
      if i ->> 0 like 'purna:%%' then
        select o.id into v_o from core.orang o join core.dosen y on y.orang_id = o.id
        where o.nama ~* ('\m' || substr(i ->> 0, 7) || '\M') order by (y.status = 'Pensiun') desc limit 1;
      else
        select y.orang_id into v_o from core.dosen y where y.kode_dosen = i ->> 0;
      end if;
      if v_o is null then raise exception 'Dosen %% tidak ditemukan di Pengguna & Akses.', i ->> 0; end if;
      insert into sipintas.bm_isi (kelas_id, orang_id, isian) values (v_id, v_o, i ->> 1);
    end loop;
  end loop;
end $impor$;

-- Pemeriksaan: beban per dosen di sistem dibandingkan hitungan ulang dari Excel (rumus yang benar)
with harap (kunci, nama, sks) as (values
%(harap)s
), k as (
  select x.id, x.jumlah_kelas, coalesce(x.sks_khusus, m.sks, 0) as sks,
         coalesce(x.luar_nilai, 0) + coalesce((select sum(i.nilai) from sipintas.bm_isi i where i.kelas_id = x.id), 0) as pengampu
  from sipintas.bm_kelas x join siporto.mata_kuliah m on m.id = x.mk_id where x.semester = '%(sem)s'
), b as (
  select coalesce(y.kode_dosen, lower(split_part(o.nama, ' ', 1))) as kunci, sum(k.jumlah_kelas * i.nilai * k.sks / k.pengampu) as sks
  from sipintas.bm_isi i join k on k.id = i.kelas_id join core.orang o on o.id = i.orang_id left join core.dosen y on y.orang_id = o.id group by 1
)
select * from (
  select 1 as no, h.nama as dosen, round(b.sks, 3) as beban_sistem, round(h.sks, 3) as beban_excel,
         case when abs(coalesce(b.sks, 0) - h.sks) < 0.001 then 'cocok' else 'BEDA' end as hasil
  from harap h left join b on b.kunci = h.kunci
  union all
  select 2, 'JUMLAH', round((select sum(sks) from b), 3), round((select sum(sks) from harap), 3),
         (select count(*) from k) || ' kelas, ' || (select count(*) from sipintas.bm_isi i join k on k.id = i.kelas_id) || ' isian'
) t order by no, dosen;
"""


def main():
    if len(sys.argv) < 3 or not re.fullmatch(r"(19|20)\d{2}-[12]", sys.argv[2]):
        sys.exit(__doc__)
    path, sem = sys.argv[1], sys.argv[2]
    out = sys.argv[3] if len(sys.argv) > 3 else os.path.join("supabase", "_impor_lokal")
    kolom, lap, excel_lembar, gab = baca(path)
    paritas = 1 if sem.endswith("-1") else 0
    salah = {k["lembar"] for k in kolom if k["ke"] and k["ke"] % 2 != paritas}
    if salah: sys.exit(f"Lembar {sorted(salah)} tidak cocok dengan semester {sem} (Gasal = semester ganjil, Genap = genap).")
    if lap["dosen_tak_dikenal"]: sys.exit("Dosen tidak dikenal, lengkapi DOSEN/PURNA: " + "; ".join(lap["dosen_tak_dikenal"]))
    beban = hitung(kolom)
    label = ("Gasal " if paritas else "Genap ") + f"{sem[:4]}/{int(sem[:4]) + 1}"
    nama_dosen = {}
    wb = openpyxl.load_workbook(path, read_only=True)
    for n in wb.sheetnames:
        if n == "Matriks-Gab":
            for r in wb[n].iter_rows(min_row=6, max_row=35, min_col=3, max_col=3, values_only=True):
                if siapa(r[0]): nama_dosen[siapa(r[0])] = str(r[0]).strip()
    purna = [dict(kunci=k, nama=v[0], gelar=v[1]) for k, v in PURNA.items()]
    data = dict(semester=sem, catatan=None, purna=purna,
                kolom=[{x: k[x] for x in ("program", "ke", "kurikulum", "kode", "nama", "kelas", "n", "sks", "sifat", "luar", "urutan", "isi")} for k in kolom])
    q = lambda s: "'" + str(s).replace("'", "''") + "'"
    asc = lambda s: str(s).replace("\u2019", "'").encode("ascii", "ignore").decode()
    kunci = lambda kd: kd[6:] if kd.startswith("purna:") else kd
    harap = ",\n".join(f"  ({q(kunci(kd))}, {q(asc(nama_dosen.get(kd, kd)))}, {float(sum(b.values())):.6f})" for kd, b in sorted(beban.items()))
    isi = SQL % dict(label=label, waktu=datetime.now().strftime("%Y-%m-%d %H:%M"), sumber=asc(os.path.basename(path)), sem=sem,
                     data=json.dumps(data, ensure_ascii=True, separators=(",", ":")), harap=harap)
    isi.encode("ascii")
    os.makedirs(out, exist_ok=True)
    f_sql = os.path.join(out, f"27_impor_beban_mengajar_{sem}.sql")
    with open(f_sql, "w", encoding="ascii", newline="\n") as f: f.write(isi)

    # ---------------------------------------------------------------- laporan
    L = [f"# Laporan impor beban mengajar {label}", "", f"Sumber: `{os.path.basename(path)}`. Dibuat {datetime.now():%Y-%m-%d %H:%M}.", "",
         f"- {len(kolom)} kelas, {sum(len(k['isi']) for k in kolom)} isian dosen, {sum(1 for k in kolom if k['luar'])} kelas dengan dosen luar.", ""]
    L += ["## Padanan mata kuliah ke SIPORTO", "", "| Lembar | Di Excel | Kelas | SKS | SIPORTO | Catatan |", "|---|---|---|---|---|---|"]
    for k in kolom:
        L.append(f"| {k['lembar']} | {k['excel']} | {k['kelas']} | {k['sks']} | {k['kurikulum']} {k['kode']} {k['nama']} | {k['ket'] or ''} |")
    for judul, kk in (("Kolom yang tidak diimpor", "tersembunyi"), ("Mata kuliah tanpa padanan (tidak diimpor)", "tanpa_padanan")):
        if lap[kk]: L += ["", f"## {judul}", ""] + [f"- {x}" for x in lap[kk]]
    L += ["", "## Beban per dosen: rumus yang benar dibanding lembar Matriks-Gab", "",
          "| Dosen | S1 | IUP | S2 | MBR | S3 | Jumlah | Matriks-Gab | Selisih |", "|---|---|---|---|---|---|---|---|---|"]
    urut = [k for _, k in DOSEN] + ["purna:" + k for k in PURNA]
    tot = defaultdict(Fraction)
    for kd in urut:
        b = beban.get(kd, {})
        j = sum(b.values(), Fraction(0)); g = gab.get(kd, {}).get("total")
        for p in LABEL: tot[p] += b.get(p, 0) if b else 0
        tot["j"] += j; tot["g"] += Fraction(g or 0)
        L.append("| " + " | ".join([nama_dosen.get(kd, kd)] + [f"{float(b.get(p, 0)):.2f}" if b and b.get(p) else "" for p in LABEL]
                                   + [f"{float(j):.2f}", "" if g is None else f"{g:.2f}", "" if g is None else f"{float(j) - g:+.2f}"]) + " |")
    L.append("| **Jumlah** | " + " | ".join(f"{float(tot[p]):.2f}" for p in LABEL) + f" | {float(tot['j']):.2f} | {float(tot['g']):.2f} | {float(tot['j'] - tot['g']):+.2f} |")
    with open(os.path.join(out, "laporan_impor_beban_mengajar.md"), "w", encoding="utf-8", newline="\n") as f: f.write("\n".join(L) + "\n")
    print(f"{f_sql}: {len(kolom)} kelas, {sum(len(k['isi']) for k in kolom)} isian; laporan_impor_beban_mengajar.md")
    for kk, v in lap.items():
        for x in v: print(f"  [{kk}] {x}")


if __name__ == "__main__":
    main()
