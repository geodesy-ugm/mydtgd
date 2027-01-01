-- =====================================================================
-- MyDTGD v2.0 - PESAN RUANG: SIMULASI JADWAL, ATURAN & URUTAN PRIORITAS (1 Jan 2027)
-- Lanjutan 20270101000100, dari empat chat Pak Cecep (Sekprodi S1) yang diteruskan Calvin, 1 Jan 2027:
--   1. Jadwal pasti fakultas untuk MK bersama FT (mahasiswa tingkat 1), jam 07.00-09.30:
--      Aljabar & Fisika Dasar Senin/Rabu sesi 1; Kalkulus & Kimia Dasar Selasa/Kamis sesi 1; Humaniora Digital Jumat sesi 2.
--   2. Mahasiswa semester atas yang mengulang MK semester bawah, dan MK pilihan yang bersamaan dengan MK wajib, kini diperiksa;
--      tiap aturan punya tingkat (urutan prioritas): 3 wajib, 2 diutamakan, 1 imbauan, 0 tidak diperiksa.
--   3. Ruang III.3, III.4, III.7 diprioritaskan untuk S2, S3, dan IUP.
--   4. Jumat 09.00-11.00 dianjurkan kosong satu semester (kuliah umum, sosialisasi, rapat KBK, RKD). Sifatnya imbauan.
--
-- Semua angka di atas adalah PENGATURAN per semester (jd_semester.aturan), diubah dari tombol "Aturan jadwal" di halaman, bukan di sini.
-- Semester baru menyalin aturan semester terakhir.
--
-- Aturan yang sama ada di pesanruang/js/jadwal-aturan.js (daftar ATURAN); ubah keduanya bersama-sama.
-- supabase/tests/uji_jadwal_aturan.js membandingkan hasil keduanya pada jadwal dan aturan acak.
--
-- Jalankan SETELAH 20270101000100_pesanruang_jadwal.sql. Aman dijalankan ulang: aturan yang sudah diubah dari halaman tidak ditimpa.
-- Jangan menjalankan ulang 20270101000100 tanpa menjalankan berkas ini lagi sesudahnya (fungsi pemeriksaannya kembali ke versi lama).
-- Uji: supabase/tests/35_uji_jadwal_aturan.sql (db_jadwal.sh).
-- =====================================================================

do $$
begin
  if to_regclass('pesanruang.jd_semester') is null then
    raise exception 'Jalankan dahulu 20270101000100_pesanruang_jadwal.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------- 1. pengaturan aturan per semester
-- Bawaan. tingkat hanya berisi aturan yang boleh diubah; dosen, mahasiswa (wajib-wajib), ruang, dan jam selalu wajib.
create or replace function private.jd_aturan_bawaan()
returns jsonb language sql immutable set search_path = '' as $$
  select '{
    "bracket": [
      {"mk": "Aljabar Linear",    "hari": [1, 3], "sesi": 1, "mulai": "07:00"},
      {"mk": "Fisika Dasar",      "hari": [1, 3], "sesi": 1, "mulai": "07:00"},
      {"mk": "Kalkulus",          "hari": [2, 4], "sesi": 1, "mulai": "07:00"},
      {"mk": "Kimia Dasar",       "hari": [2, 4], "sesi": 1, "mulai": "07:00"},
      {"mk": "Humaniora Digital", "hari": [5],    "sesi": 2, "mulai": null}
    ],
    "iup": false,
    "kosong": [{"hari": 5, "mulai": "09:00", "selesai": "11:00", "ket": "kuliah umum, sosialisasi mahasiswa, rapat KBK, dan RKD"}],
    "ruang": {"III.3": ["IUP", "S2", "MBR", "S3"], "III.4": ["IUP", "S2", "MBR", "S3"], "III.7": ["IUP", "S2", "MBR", "S3"]},
    "tingkat": {
      "bracket": 3, "jatah": 3, "pilihanwajib": 3, "kapasitas": 3,
      "ulang": 2, "lintas": 2, "pilihan": 2, "jambracket": 2, "tanparuang": 2, "kapasitasprak": 2,
      "jamkosong": 1, "ruangprioritas": 1, "sglc": 1, "jenisruang": 1,
      "u_kapasitas": 3, "u_ulang": 2, "u_lintas": 2, "u_padat": 2, "u_dosen": 2, "u_tanparuang": 2
    }
  }'::jsonb
$$;

-- Lengkapi kunci yang belum ada dengan bawaan.
create or replace function private.jd_aturan(p jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select b || coalesce(p, '{}') || jsonb_build_object('tingkat', (b -> 'tingkat') || coalesce(p -> 'tingkat', '{}')) from private.jd_aturan_bawaan() b
$$;

create or replace function private.jd_tingkat(p_atur jsonb, p_id text)
returns int language sql immutable set search_path = '' as $$
  select case when p_id in ('dosen','mahasiswa','ruang','jam','u_mahasiswa','u_ruang','u_libur','u_jam') then 3 else coalesce((p_atur -> 'tingkat' ->> p_id)::int, 2) end
$$;

alter table pesanruang.jd_semester add column if not exists aturan jsonb not null default '{}' check (jsonb_typeof(aturan) = 'object');
comment on column pesanruang.jd_semester.aturan is 'Aturan jadwal: bracket (jadwal pasti MK bersama FT, menurut nama MK), iup, kosong (jam yang dianjurkan kosong), ruang (prioritas program), tingkat (3 wajib, 2 diutamakan, 1 imbauan, 0 tidak diperiksa). Lihat private.jd_aturan_bawaan().';

-- Semester baru memakai aturan semester terakhir; kunci yang belum ada selalu dilengkapi.
create or replace function private.jd_isi_aturan()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.aturan = '{}'::jsonb then
    new.aturan := coalesce((select s.aturan from pesanruang.jd_semester s where s.kode <> new.kode order by s.kode desc limit 1), '{}');
  end if;
  new.aturan := private.jd_aturan(new.aturan);
  return new;
end $$;
drop trigger if exists trg_aturan on pesanruang.jd_semester;
create trigger trg_aturan before insert or update of aturan on pesanruang.jd_semester for each row execute function private.jd_isi_aturan();
update pesanruang.jd_semester set aturan = private.jd_aturan(aturan) where aturan is distinct from private.jd_aturan(aturan);

-- ---------------------------------------------------------------- 2. jadwal pasti fakultas
-- Baris jadwal pasti untuk satu MK menurut namanya di SIPORTO (S1 reguler; IUP bila dinyalakan), atau null.
create or replace function private.jd_ft(p_atur jsonb, p_program text, p_nama text)
returns jsonb language sql immutable set search_path = '' as $$
  select t.b from jsonb_array_elements(p_atur -> 'bracket') with ordinality t(b, o)
  where (p_program = 'S1' or (p_program = 'IUP' and (p_atur ->> 'iup')::boolean)) and lower(btrim(t.b ->> 'mk')) = lower(btrim(p_nama))
  order by t.o limit 1
$$;

-- Apakah satu pertemuan berada di hari yang benar dan utuh di dalam sesinya.
create or replace function private.jd_dalam_ft(p_ft jsonb, p_hari int, p_slot int, p_lama int)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(p_ft -> 'hari' @> to_jsonb(p_hari) and p_slot > ((p_ft ->> 'sesi')::int - 1) * 3 and p_slot + p_lama - 1 <= (p_ft ->> 'sesi')::int * 3, false)
$$;

-- Jam nyata satu pertemuan. MK bersama FT memakai jam fakultas (07.00-09.30), yang lain jam slot departemen.
create or replace function private.jd_waktu(p_ft jsonb, p_hari int, p_slot int, p_lama int)
returns table (mulai time, selesai time) language sql immutable set search_path = '' as $$
  select case when k.ft then k.awal + make_interval(mins => k.n * 50) else a.mulai end, case when k.ft then k.awal + make_interval(mins => (k.n + p_lama) * 50) else z.selesai end
  from private.jd_slot() a join private.jd_slot() z on z.no = least(p_slot + p_lama - 1, 12)
  cross join lateral (select private.jd_dalam_ft(p_ft, p_hari, p_slot, p_lama) and p_ft ->> 'mulai' is not null as ft, (p_ft ->> 'mulai')::time as awal, p_slot - ((p_ft ->> 'sesi')::int - 1) * 3 - 1 as n) k
  where a.no = p_slot
$$;

-- ---------------------------------------------------------------- 3. pemeriksaan (sama dengan jadwal-aturan.js)
create or replace function private.jd_periksa(p_sim uuid)
returns table (kunci text, jenis text, keras boolean, a text, b text)
language sql stable security definer set search_path = '' as $$
  with x as materialized (select * from private.jd_blok(p_sim)),
  c as materialized (select t.* from pesanruang.jd_simulasi s join pesanruang.jd_semester t on t.kode = s.semester where s.id = p_sim),
  -- MK semester ini beserta jadwal pasti fakultasnya (ft)
  m as materialized (select q.id, q.program, q.semester_ke as ke, q.sifat in ('P','PW') as pil, private.jd_ft(c.aturan, q.program, n.nama) as ft
                     from c join pesanruang.jd_mk q on q.semester = c.kode join siporto.mata_kuliah n on n.id = q.mk_id),
  ft as (select distinct m.program, coalesce(m.ke, 0) as ke, h::int as hari, (m.ft ->> 'sesi')::int as sesi from m cross join lateral jsonb_array_elements_text(m.ft -> 'hari') h where m.ft is not null),
  kosong as (select distinct (w ->> 'hari')::int as hari, s.no from c cross join lateral jsonb_array_elements(c.aturan -> 'kosong') w
             join private.jd_slot() s on s.mulai < (w ->> 'selesai')::time and s.selesai > (w ->> 'mulai')::time),
  r as (select x.b, x.hari, x.slot, x.lama, x.jenis, x.kuota, x.program, x.ke, 'D:' || q.kode as rk, q.kode, q.kapasitas, q.kelompok, null::smallint[] as jatah, false as luar
        from x join pesanruang.ruang q on q.kode = x.ruang
        union all
        select x.b, x.hari, x.slot, x.lama, x.jenis, x.kuota, x.program, x.ke, 'L:' || q.id, null, q.kapasitas, 'luar', nullif(q.jatah, '{}'), true
        from x join pesanruang.jd_ruang q on q.id = x.ruang_luar),
  pakai as (select x.b, x.hari, 'D:' || x.ruang as rk, x.slot as s, x.slot + x.lama as e from x join pesanruang.ruang q on q.kode = x.ruang and q.cek_bentrok
            union all select x.b, x.hari, 'L:' || x.ruang_luar, x.slot, x.slot + x.lama from x join pesanruang.jd_ruang q on q.id = x.ruang_luar and not q.bebas
            union all select x.b, x.hari, 'D:' || x.arah, x.slot, x.slot + 1 from x join pesanruang.ruang q on q.kode = x.arah and q.cek_bentrok),
  p as (select u.b as a, v.b as b, u.kelas as ka, v.kelas as kb, u.mk as ma, v.mk as mb, u.jenis as ja, v.jenis as jb, u.sifat as sa, v.sifat as sb,
               (u.program = v.program and coalesce(u.ke, 0) = coalesce(v.ke, 0)) as seangkatan, u.kel as la, v.kel as lb
        from x u join x v on v.hari = u.hari and u.b collate "C" < v.b collate "C" and u.slot < v.slot + v.lama and v.slot < u.slot + u.lama),
  -- MK yang diambil mahasiswa semester lain: satu jalur = MK (teori/praktikum) x kelompok mahasiswa (4A). Tertutup bila SEMUA kelasnya
  -- bersamaan dengan kuliah wajib kelompok itu; kelas yang belum dijadwalkan dianggap masih bisa.
  kls as materialized (select k.id, k.jd_mk, k.jenis, k.label, m.program, m.ke, m.pil, count(*) over (partition by k.jd_mk, k.jenis) as n from m join pesanruang.jd_kelas k on k.jd_mk = m.id where m.ke is not null),
  grup as (select q.program, q.ke, d.label from (select distinct m.program, m.ke from m where m.ke is not null) q
           left join (select distinct k.program, k.ke, k.label from kls k where k.jenis = 'teori' and k.n >= 2) d on d.program = q.program and d.ke = q.ke),
  jalur as materialized (select distinct case when k.pil then 'lintas' else 'ulang' end as aturan, k.jd_mk, k.jenis, g.program, g.ke, g.label
            from kls k join grup g on g.program = k.program and g.ke <> k.ke and case when k.pil then least(g.ke, k.ke) >= 5 else g.ke > k.ke end),
  kena as materialized (select distinct u.kelas, v.ke, l.label
            from x u join x v on v.program = u.program and v.ke <> u.ke and v.sifat not in ('P','PW') and v.hari = u.hari and u.slot < v.slot + v.lama and v.slot < u.slot + u.lama
            join grup l on l.program = v.program and l.ke = v.ke and (l.label is null or v.kel is null or l.label = any (v.kel))),
  z (kunci, jenis, a, b) as (
    select 'jam|' || x.b, 'jam', x.b, null from x, c
      where x.slot + x.lama - 1 > 12 or (x.slot <= 6 and x.slot + x.lama - 1 > 6)
         or exists (select 1 from generate_series(x.slot::int, x.slot + x.lama - 1) g where (x.hari * 100 + g)::smallint = any (c.slot_tutup))
    union all
    select 'bracket|' || x.b, 'bracket', x.b, null from x join m on m.id = x.mk where m.ft is not null and not private.jd_dalam_ft(m.ft, x.hari, x.slot, x.lama)
    union all
    select 'jambracket|' || x.b, 'jambracket', x.b, null from x join m on m.id = x.mk where m.ft is null
       and exists (select 1 from ft where ft.program = x.program and ft.ke = coalesce(x.ke, 0) and ft.hari = x.hari and ft.sesi between ceil(x.slot / 3.0) and least(4, ceil((x.slot + x.lama - 1) / 3.0)))
    union all
    select 'jamkosong|' || x.b, 'jamkosong', x.b, null from x join m on m.id = x.mk where m.ft is null
       and exists (select 1 from kosong k where k.hari = x.hari and k.no between x.slot and least(x.slot + x.lama - 1, 12))
    union all
    select 'tanparuang|' || x.b, 'tanparuang', x.b, null from x where x.ruang is null and x.ruang_luar is null
    union all
    select 'jatah|' || r.b, 'jatah', r.b, null from r where r.jatah is not null
       and exists (select 1 from generate_series(r.slot::int, least(r.slot + r.lama - 1, 12)) g where not (r.hari * 10 + ceil(g / 3.0))::smallint = any (r.jatah))
    union all
    select q.j || '|' || r.b || '|' || r.rk, q.j, r.b, null from r cross join lateral (select case when r.jenis = 'teori' then 'kapasitas' else 'kapasitasprak' end as j) q where r.kapasitas is not null and r.kuota > r.kapasitas
    union all
    select 'ruangprioritas|' || r.b, 'ruangprioritas', r.b, null from r, c where not r.luar and jsonb_array_length(coalesce(c.aturan -> 'ruang' -> r.kode, '[]')) > 0 and not (c.aturan -> 'ruang' -> r.kode) ? r.program
    union all
    select 'jenisruang|' || r.b, 'jenisruang', r.b, null from r
      where (r.jenis = 'praktikum' and r.kelompok in ('kuliah','sidang')) or (r.jenis = 'teori' and r.kelompok = 'lab')
    union all
    select 'sglc|' || r.b, 'sglc', r.b, null from r where r.jenis = 'teori' and r.program = 'S1' and r.ke <= 2 and not r.luar
    union all
    select 'dosen|' || p.a || '|' || p.b, 'dosen', p.a, p.b from p
      where exists (select 1 from pesanruang.jd_pengampu g join pesanruang.jd_pengampu h on h.orang_id = g.orang_id where g.kelas_id = p.ka and h.kelas_id = p.kb)
    union all
    select q.j || '|' || q.a || '|' || q.b, q.j, q.a, q.b
    from (select p.*, case when p.ma <> p.mb and ((p.sa in ('P','PW') and p.sb in ('P','PW')) or (p.sa = 'U' and p.sb = 'U')) then 'pilihan'
                           when p.ma <> p.mb and (p.sa in ('P','PW')) <> (p.sb in ('P','PW')) then 'pilihanwajib' else 'mahasiswa' end as j
          from p where p.seangkatan and not (p.ma = p.mb and p.ja = p.jb and p.ka <> p.kb) and (p.la is null or p.lb is null or p.la && p.lb)) q
    union all
    select j.aturan || '|' || j.jd_mk || '|' || j.jenis || '|' || j.program || '|' || j.ke || '|' || coalesce(j.label, ''), j.aturan, null, null
    from jalur j where not exists (select 1 from kls k where k.jd_mk = j.jd_mk and k.jenis = j.jenis
                                     and not exists (select 1 from kena t where t.kelas = k.id and t.ke = j.ke and t.label is not distinct from j.label))
    union all
    select distinct 'ruang|' || u.rk || '|' || u.b || '|' || v.b, 'ruang', u.b, v.b
    from pakai u join pakai v on v.hari = u.hari and v.rk = u.rk and u.b collate "C" < v.b collate "C" and u.s < v.e and v.s < u.e)
  select z.kunci, z.jenis, t.n = 3, z.a, z.b from z cross join c cross join lateral (select private.jd_tingkat(c.aturan, z.jenis) as n) t where t.n > 0
$$;

create or replace function private.jd_periksa_ujian(p_sim uuid)
returns table (kunci text, jenis text, keras boolean, a text, b text)
language sql stable security definer set search_path = '' as $$
  with s as (select q.*, private.jd_atur_ujian(q.pengaturan) as atur from pesanruang.jd_simulasi q where q.id = p_sim),
  c as (select t.*, case when s.jenis = 'uts' then t.uts_mulai else t.uas_mulai end as dari, case when s.jenis = 'uts' then t.uts_selesai else t.uas_selesai end as sampai
        from s join pesanruang.jd_semester t on t.kode = s.semester),
  u as materialized (
    select j.jd_mk, j.tanggal, j.sesi, m.program, coalesce(m.semester_ke, 0) as ke, m.sifat in ('P','PW') as pil, k.kuota,
           (select coalesce(array_agg('D:' || z), '{}') from unnest(j.ruang) z) || (select coalesce(array_agg('L:' || z), '{}') from unnest(j.ruang_luar) z) as rk,
           k.ids
    from s join pesanruang.jd_ujian j on j.simulasi_id = s.id join pesanruang.jd_mk m on m.id = j.jd_mk and m.ujian
    join lateral (select sum(x.kuota)::int as kuota, array_agg(x.id) as ids from pesanruang.jd_kelas x where x.jd_mk = m.id and x.jenis = 'teori') k on k.kuota is not null),
  daya as (select u.jd_mk, bool_or(d.kapasitas is null) as bebas, sum(floor(d.kapasitas * (s.atur ->> 'isi')::numeric / 100)) as n
           from s, u cross join lateral unnest(u.rk) z
           left join lateral (select q.kapasitas from pesanruang.ruang q where 'D:' || q.kode = z union all select q.kapasitas from pesanruang.jd_ruang q where 'L:' || q.id = z) d on true
           group by u.jd_mk),
  p as (select x.jd_mk as a, y.jd_mk as b, x.rk as ra, y.rk as rb, x.ids as ia, y.ids as ib,
               case when x.program <> y.program then null when x.ke = y.ke then 'mahasiswa' when x.ke = 0 or y.ke = 0 then null
                    when not x.pil and not y.pil then 'ulang' when x.pil <> y.pil and least(x.ke, y.ke) >= 5 then 'lintas' end as hub
        from u x join u y on y.tanggal = x.tanggal and y.sesi = x.sesi and x.jd_mk < y.jd_mk),
  z (kunci, jenis, a, b) as (
    select 'libur|' || u.jd_mk, 'libur', u.jd_mk::text, null::text from u, c, s
      where u.tanggal not between c.dari and c.sampai or extract(isodow from u.tanggal) = 7 or (extract(isodow from u.tanggal) = 6 and not (s.atur ->> 'sabtu')::boolean)
         or exists (select 1 from jsonb_array_elements(c.libur) l where (l ->> 't')::date = u.tanggal) or u.sesi > jsonb_array_length(s.atur -> 'sesi')
    union all
    select 'jam|' || u.jd_mk, 'jam', u.jd_mk::text, null from u, c, s
      where 506 = any (c.slot_tutup) and extract(isodow from u.tanggal) = 5 and (s.atur -> 'sesi' -> (u.sesi - 1) ->> 0)::time < '13:00' and (s.atur -> 'sesi' -> (u.sesi - 1) ->> 1)::time > '11:30'
    union all
    select 'tanparuang|' || u.jd_mk, 'tanparuang', u.jd_mk::text, null from u where cardinality(u.rk) = 0
    union all
    select 'kapasitas|' || u.jd_mk, 'kapasitas', u.jd_mk::text, null from u join daya d on d.jd_mk = u.jd_mk where not d.bebas and d.n < u.kuota
    union all
    select p.hub || '|' || p.a || '|' || p.b, p.hub, p.a::text, p.b::text from p where p.hub is not null
    union all
    select 'ruang|' || q || '|' || p.a || '|' || p.b, 'ruang', p.a::text, p.b::text from p cross join lateral unnest(p.ra) q
      where q = any (p.rb) and not exists (select 1 from pesanruang.jd_ruang k where 'L:' || k.id = q and k.bebas) and not exists (select 1 from pesanruang.ruang k where 'D:' || k.kode = q and not k.cek_bentrok)
    union all
    select 'dosen|' || p.a || '|' || p.b, 'dosen', p.a::text, p.b::text from p
      where exists (select 1 from pesanruang.jd_pengampu g join pesanruang.jd_pengampu h on h.orang_id = g.orang_id where g.kelas_id = any (p.ia) and h.kelas_id = any (p.ib))
    union all
    select 'padat|' || q.jd_mk || '|' || q.program || '|' || q.ke || '|' || q.tanggal, 'padat', q.jd_mk::text, null
    from (select u.*, count(*) over (partition by u.program, u.ke, u.tanggal) as n from u) q, s where q.n > (s.atur ->> 'maks')::int)
  select z.kunci, z.jenis, t.n = 3, z.a, z.b from z cross join c cross join lateral (select private.jd_tingkat(c.aturan, 'u_' || z.jenis) as n) t where t.n > 0
$$;

-- Dahulu "MK pilihan bersamaan dengan MK wajib" tercatat sebagai bentrok mahasiswa; izin yang sudah diberikan dipindah ke nama barunya.
update pesanruang.jd_izin i set kunci = 'pilihanwajib' || substr(i.kunci, 10)
from pesanruang.jd_simulasi s, pesanruang.jd_kelas ka, pesanruang.jd_mk ma, pesanruang.jd_kelas kb, pesanruang.jd_mk mb
where s.id = i.simulasi_id and s.jenis = 'kuliah' and i.kunci like 'mahasiswa|%'
  and ka.id::text = split_part(split_part(i.kunci, '|', 2), ':', 1) and ma.id = ka.jd_mk and kb.id::text = split_part(split_part(i.kunci, '|', 3), ':', 1) and mb.id = kb.jd_mk
  and ma.id <> mb.id and (ma.sifat in ('P','PW')) <> (mb.sifat in ('P','PW'))
  and not exists (select 1 from pesanruang.jd_izin z where z.simulasi_id = i.simulasi_id and z.kunci = 'pilihanwajib' || substr(i.kunci, 10));

-- Bolehkan satu bentrok (alasan wajib) atau batalkan izinnya (alasan null). Bentrok ruang, jam tertutup, jatah ruang, dan tanggal ujian tidak bisa.
create or replace function pesanruang.jd_bolehkan(p_simulasi uuid, p_kunci text, p_alasan text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true);
begin
  perform private.jd_cek_simulasi(p_simulasi, null, '{kuliah,uts,uas}');
  if p_alasan is null then delete from pesanruang.jd_izin where simulasi_id = p_simulasi and kunci = p_kunci; return; end if;
  if coalesce(split_part(p_kunci, '|', 1), '') not in ('dosen','mahasiswa','bracket','pilihanwajib','kapasitas','ulang','lintas','pilihan','jambracket','tanparuang','kapasitasprak','jamkosong','ruangprioritas','sglc','jenisruang','padat') then
    raise exception 'Bentrok ruang, jam yang ditutup, jatah ruang, dan tanggal ujian tidak bisa dibolehkan.' using errcode = '22023';
  end if;
  if btrim(p_alasan) = '' or length(btrim(p_alasan)) > 200 then raise exception 'Alasan wajib diisi (maksimal 200 karakter).' using errcode = '22023'; end if;
  insert into pesanruang.jd_izin (simulasi_id, kunci, alasan, oleh) values (p_simulasi, p_kunci, btrim(p_alasan), v_saya)
  on conflict (simulasi_id, kunci) do update set alasan = excluded.alasan, oleh = excluded.oleh, created_at = now();
end $$;

-- ---------------------------------------------------------------- 4. terbit: jam MK bersama FT mengikuti fakultas
-- Sama dengan 20270101000100 kecuali jam mulai dan selesai kuliah kini dari private.jd_waktu.
create or replace function private.jd_sasaran(p_sim uuid)
returns table (kunci text, tanggal date, mulai time, selesai time, ruang text, acara text, pic text, peserta int, dosen uuid[], hari int, grup uuid)
language plpgsql stable security definer set search_path = '' as $$
declare s pesanruang.jd_simulasi; c pesanruang.jd_semester; v_atur jsonb;
begin
  select * into s from pesanruang.jd_simulasi where id = p_sim;
  select * into c from pesanruang.jd_semester where kode = s.semester;
  if s.jenis = 'kuliah' then
    return query
    with b as (
      select x.*, split_part(x.b, ':', 2) as n, d.ids, left(coalesce(nullif(concat_ws('/', d.kode, k.dosen_luar), ''), 'Pengajaran DTGD'), 150) as pic, private.jd_ft(c.aturan, x.program, q.nama) as ft
      from private.jd_blok(p_sim) x join pesanruang.jd_kelas k on k.id = x.kelas join pesanruang.jd_mk m on m.id = x.mk join siporto.mata_kuliah q on q.id = m.mk_id
      left join lateral (select array_agg(g.orang_id) as ids, string_agg(private.jd_kode_dosen(g.orang_id), '/' order by g.urutan) as kode from pesanruang.jd_pengampu g where g.kelas_id = x.kelas) d on true
    ), r as (
      select b.*, 'R' as bag, b.ruang as rg, b.lama::int as pakai from b where b.ruang is not null
      union all select b.*, 'P', b.arah, 1 from b where b.arah is not null and b.arah is distinct from b.ruang
    )
    select 'K|' || s.semester || '|' || r.kelas || '|' || r.n || '|' || r.bag, h.t, w.mulai, w.selesai, r.rg,
           left(r.judul || case when r.bag = 'P' then ' (pengarahan)' else '' end, 500), r.pic, r.kuota, r.ids, r.hari::int, null::uuid
    from r cross join lateral private.jd_waktu(r.ft, r.hari, r.slot, r.pakai) w
    join (select g::date as t from generate_series(c.kuliah_mulai, c.kuliah_selesai, interval '1 day') g) h on extract(isodow from h.t) = r.hari
    where h.t not between c.uts_mulai and c.uts_selesai and not exists (select 1 from jsonb_array_elements(c.libur) l where (l ->> 't')::date = h.t);
  else
    v_atur := private.jd_atur_ujian(s.pengaturan);
    return query
    select 'U|' || s.semester || '|' || s.jenis || '|' || m.id || '|' || z.kode, u.tanggal, (v_atur -> 'sesi' -> (u.sesi - 1) ->> 0)::time, (v_atur -> 'sesi' -> (u.sesi - 1) ->> 1)::time, z.kode,
           left(upper(s.jenis) || ' ' || q.nama || case when m.program in ('S1','IUP') then ' (' || k.label || ')' when m.program = 'MBR' then ' S2 MBR' else ' ' || m.program end, 500),
           left(coalesce(nullif(k.pic, ''), 'Pengajaran DTGD'), 150), case when cardinality(u.ruang) + cardinality(u.ruang_luar) = 1 then k.kuota end, k.ids, null::int,
           case when cardinality(u.ruang) > 1 then md5('ujian|' || s.semester || '|' || s.jenis || '|' || m.id)::uuid end
    from pesanruang.jd_ujian u join pesanruang.jd_mk m on m.id = u.jd_mk and m.ujian join siporto.mata_kuliah q on q.id = m.mk_id
    cross join lateral (
      select sum(x.kuota)::int as kuota, string_agg(coalesce(m.semester_ke::text, '') || x.label, ', ' order by x.label) as label,
             (select array_agg(distinct g.orang_id) from pesanruang.jd_pengampu g join pesanruang.jd_kelas y on y.id = g.kelas_id where y.jd_mk = m.id and y.jenis = 'teori') as ids,
             (select string_agg(distinct private.jd_kode_dosen(g.orang_id), '/') from pesanruang.jd_pengampu g join pesanruang.jd_kelas y on y.id = g.kelas_id where y.jd_mk = m.id and y.jenis = 'teori') as pic
      from pesanruang.jd_kelas x where x.jd_mk = m.id and x.jenis = 'teori') k
    cross join lateral unnest(u.ruang) z(kode)
    where u.simulasi_id = p_sim and k.kuota is not null and u.sesi <= jsonb_array_length(v_atur -> 'sesi');
  end if;
end $$;

-- ---------------------------------------------------------------- 5. RPC simpan aturan
-- p: {bracket, iup, kosong, ruang, tingkat}; hanya kunci yang ada yang diubah. Mengembalikan aturan lengkap.
create or replace function pesanruang.jd_simpan_aturan(p_kode text, p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_saya uuid := private.jd_cek(true); v jsonb; x jsonb; k text; v_isi jsonb; v_teks text; v_hari jsonb; v_sesi int; v_a time; v_b time; v_awal time;
  c_hari constant text[] := '{Senin,Selasa,Rabu,Kamis,Jumat,Sabtu}'; c_program constant text[] := '{S1,IUP,S2,MBR,S3}';
begin
  select s.aturan into v from pesanruang.jd_semester s where s.kode = p_kode for update;
  if not found then raise exception 'Semester % belum disiapkan di Simulasi Jadwal.', coalesce(p_kode, '-') using errcode = 'P0002'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Aturan tidak valid.' using errcode = '22023'; end if;
  begin
    if p ? 'bracket' then
      v_isi := '[]';
      if jsonb_array_length(p -> 'bracket') > 30 then raise exception 'Jadwal pasti fakultas maksimal 30 mata kuliah.' using errcode = '22023'; end if;
      for x in select e from jsonb_array_elements(p -> 'bracket') e loop
        v_teks := btrim(coalesce(x ->> 'mk', '')); v_sesi := (x ->> 'sesi')::int; v_a := nullif(x ->> 'mulai', '')::time;
        if v_teks = '' or length(v_teks) > 150 then raise exception 'Isi nama mata kuliah di jadwal pasti fakultas.' using errcode = '22023'; end if;
        if exists (select 1 from jsonb_array_elements(v_isi) b where lower(b ->> 'mk') = lower(v_teks)) then raise exception '% tercantum dua kali di jadwal pasti fakultas.', v_teks using errcode = '22023'; end if;
        select coalesce(jsonb_agg(distinct h::int), '[]') into v_hari from jsonb_array_elements_text(coalesce(x -> 'hari', '[]')) h where h::int between 1 and 6;
        if v_hari = '[]' then raise exception 'Pilih hari untuk %.', v_teks using errcode = '22023'; end if;
        if coalesce(v_sesi, 0) not between 1 and 4 then raise exception 'Pilih sesi 1-4 untuk %.', v_teks using errcode = '22023'; end if;
        select t.mulai into v_awal from private.jd_slot() t where t.no = (v_sesi - 1) * 3 + 1;
        if v_a is not null and abs(extract(epoch from v_a - v_awal)) > 1800 then
          raise exception 'Jam mulai % paling jauh 30 menit dari awal sesi % (%).', v_teks, v_sesi, to_char(v_awal, 'HH24.MI') using errcode = '22023';
        end if;
        v_isi := v_isi || jsonb_build_array(jsonb_build_object('mk', v_teks, 'hari', v_hari, 'sesi', v_sesi, 'mulai', to_char(v_a, 'HH24:MI')));
      end loop;
      v := v || jsonb_build_object('bracket', v_isi);
    end if;
    if p ? 'iup' then v := v || jsonb_build_object('iup', coalesce((p ->> 'iup')::boolean, false)); end if;
    if p ? 'kosong' then
      v_isi := '[]';
      if jsonb_array_length(p -> 'kosong') > 20 then raise exception 'Jam yang dianjurkan kosong maksimal 20 baris.' using errcode = '22023'; end if;
      for x in select e from jsonb_array_elements(p -> 'kosong') e order by (e ->> 'hari')::int, e ->> 'mulai' loop
        v_a := nullif(x ->> 'mulai', '')::time; v_b := nullif(x ->> 'selesai', '')::time;
        if coalesce((x ->> 'hari')::int, 0) not between 1 and 6 then raise exception 'Pilih hari untuk jam yang dianjurkan kosong.' using errcode = '22023'; end if;
        if v_a is null or v_b is null or v_b <= v_a then raise exception 'Jam kosong hari % tidak valid: isi jam mulai dan selesai berurutan.', c_hari[(x ->> 'hari')::int] using errcode = '22023'; end if;
        v_isi := v_isi || jsonb_build_array(jsonb_build_object('hari', (x ->> 'hari')::int, 'mulai', to_char(v_a, 'HH24:MI'), 'selesai', to_char(v_b, 'HH24:MI'), 'ket', left(btrim(coalesce(x ->> 'ket', '')), 150)));
      end loop;
      v := v || jsonb_build_object('kosong', v_isi);
    end if;
    if p ? 'ruang' then
      v_isi := '{}';
      for k, x in select e.key, e.value from jsonb_each(p -> 'ruang') e loop
        if not exists (select 1 from pesanruang.ruang r where r.kode = k) then raise exception 'Ruang % tidak ada di Pesan Ruang.', k using errcode = '22023'; end if;
        if exists (select 1 from jsonb_array_elements_text(x) e where not e = any (c_program)) then raise exception 'Program prioritas ruang % tidak dikenal.', k using errcode = '22023'; end if;
        if jsonb_array_length(x) > 0 then v_isi := v_isi || jsonb_build_object(k, (select jsonb_agg(q.e order by array_position(c_program, q.e)) from (select distinct e from jsonb_array_elements_text(x) e) q)); end if;
      end loop;
      v := v || jsonb_build_object('ruang', v_isi);
    end if;
    if p ? 'tingkat' then
      for k, v_teks in select e.key, e.value from jsonb_each_text(p -> 'tingkat') e loop
        if not (private.jd_aturan_bawaan() -> 'tingkat') ? k or coalesce(v_teks, '') !~ '^[0-3]$' then raise exception 'Tingkat aturan "%" tidak dikenal atau tidak bisa diubah.', k using errcode = '22023'; end if;
        v := jsonb_set(v, array['tingkat', k], to_jsonb(v_teks::int));
      end loop;
    end if;
  exception
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow or numeric_value_out_of_range or invalid_parameter_value then
      if sqlerrm ~ '^(Jadwal|Isi|Pilih|Jam|Ruang|Program|Tingkat)|dua kali' then raise; end if;
      raise exception 'Ada hari, jam, atau isian aturan yang tidak valid.' using errcode = '22023';
  end;
  update pesanruang.jd_semester set aturan = v, diubah_oleh = v_saya where kode = p_kode returning aturan into v;
  return v;
end $$;
comment on function pesanruang.jd_simpan_aturan(text, jsonb) is 'Aturan jadwal satu semester: jadwal pasti fakultas, jam dianjurkan kosong, ruang prioritas, tingkat tiap aturan.';

-- ---------------------------------------------------------------- 6. hak panggil
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where (n.nspname = 'private' and p.proname like 'jd\_%') or (n.nspname = 'pesanruang' and p.proname like 'jd\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.nspname = 'pesanruang' then execute format('grant execute on function %s to authenticated, service_role', f.sig); end if;
  end loop;
end $$;

notify pgrst, 'reload schema';

-- Hasil di SQL Editor: jadwal pasti fakultas tiap semester dan apakah MK-nya sudah ada di SIPORTO.
select s.kode as semester, b ->> 'mk' as mk_bersama_ft, (select string_agg(('{Senin,Selasa,Rabu,Kamis,Jumat,Sabtu}'::text[])[h::int], '/') from jsonb_array_elements_text(b -> 'hari') h) as hari,
       b ->> 'sesi' as sesi, coalesce(b ->> 'mulai', 'jam departemen') as mulai,
       coalesce((select string_agg(k.tahun || ' semester ' || coalesce(m.semester::text, '?'), ', ' order by k.tahun desc) from siporto.mata_kuliah m join siporto.kurikulum k on k.id = m.kurikulum_id and k.jenjang = 'S1'
                 where m.aktif and lower(btrim(m.nama)) = lower(btrim(b ->> 'mk'))), 'belum ada di SIPORTO') as kurikulum
from pesanruang.jd_semester s cross join lateral jsonb_array_elements(s.aturan -> 'bracket') b order by s.kode desc, 3, 2;
