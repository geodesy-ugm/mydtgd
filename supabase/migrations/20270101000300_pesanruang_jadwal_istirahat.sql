-- =====================================================================
-- MyDTGD 2.0 - Pesan Ruang: Simulasi Jadwal, tahap 3 (permintaan Calvin, 1 Jan 2027 malam)
--   1. Istirahat: batas kelas per hari dan jeda di antara dua kelas, untuk mahasiswa sekelas dan untuk dosen.
--      Empat aturan baru: maksmhs, jedamhs (diutamakan), maksdosen, jedadosen (imbauan); angkanya di aturan -> 'istirahat'.
--   2. Mengambil jadwal dari semester lain: padanan MK antarkurikulum (jd_setara), impor menerima tanda "tidak diujikan".
-- Jalankan SETELAH 20270101000200_pesanruang_jadwal_aturan.sql. Aman dijalankan ulang; aturan yang sudah diubah tidak tertimpa.
-- Aturan yang sama ada di pesanruang/js/jadwal-aturan.js; keduanya dibandingkan oleh supabase/tests/uji_jadwal_aturan.js.
-- Bila 20270101000100 atau 20270101000200 dijalankan ulang, jalankan lagi berkas ini.
-- =====================================================================

do $$
begin
  if to_regprocedure('private.jd_aturan_bawaan()') is null then
    raise exception 'Jalankan dahulu 20270101000200_pesanruang_jadwal_aturan.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------- 1. bawaan aturan
-- istirahat: maks = kelas per hari untuk satu kelompok mahasiswa (6A), maks_dosen = untuk satu dosen, jeda = menit minimal di antara dua kelas.
-- Istirahat siang 12.20-13.00 (40 menit) dihitung sebagai jeda; isi 50 bila harus ada satu jam kuliah yang kosong.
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
    "istirahat": {"maks": 3, "maks_dosen": 3, "jeda": 40},
    "tingkat": {
      "bracket": 3, "jatah": 3, "pilihanwajib": 3, "kapasitas": 3,
      "ulang": 2, "lintas": 2, "pilihan": 2, "jambracket": 2, "tanparuang": 2, "kapasitasprak": 2, "maksmhs": 2, "jedamhs": 2,
      "jamkosong": 1, "ruangprioritas": 1, "maksdosen": 1, "jedadosen": 1, "sglc": 1, "jenisruang": 1,
      "u_kapasitas": 3, "u_ulang": 2, "u_lintas": 2, "u_padat": 2, "u_dosen": 2, "u_tanparuang": 2
    }
  }'::jsonb
$$;

-- Lengkapi kunci yang belum ada dengan bawaan.
create or replace function private.jd_aturan(p jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select b || coalesce(p, '{}') || jsonb_build_object('tingkat', (b -> 'tingkat') || coalesce(p -> 'tingkat', '{}'), 'istirahat', (b -> 'istirahat') || coalesce(p -> 'istirahat', '{}')) from private.jd_aturan_bawaan() b
$$;
update pesanruang.jd_semester set aturan = private.jd_aturan(aturan) where aturan is distinct from private.jd_aturan(aturan);

-- ---------------------------------------------------------------- 2. pemeriksaan (sama dengan jadwal-aturan.js)
-- Yang dihitung per hari adalah kelas, bukan pertemuan: dua pertemuan dari kelas yang sama di hari yang sama terhitung satu, dan boleh bersambung.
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
  -- istirahat: batas kelas per hari dan jeda di antara dua kelas. gh = blok x kelompok mahasiswanya; w = blok dengan jam sebenarnya (MK bersama FT memakai jam fakultas)
  ist as (select coalesce((c.aturan -> 'istirahat' ->> 'maks')::int, 3) as maks, coalesce((c.aturan -> 'istirahat' ->> 'maks_dosen')::int, 3) as maksd, coalesce((c.aturan -> 'istirahat' ->> 'jeda')::int, 40) as jeda from c),
  lbl as (select q.program, q.ke, array_agg(distinct q.label) as ls from (select m.program, coalesce(m.ke, 0) as ke, k.label, count(*) over (partition by k.jd_mk) as n from m join pesanruang.jd_kelas k on k.jd_mk = m.id and k.jenis = 'teori') q where q.n >= 2 group by 1, 2),
  gh as (select x.kelas, x.hari, x.program, coalesce(x.ke, 0) as ke, l as label from x left join lbl on lbl.program = x.program and lbl.ke = coalesce(x.ke, 0) cross join lateral unnest(coalesce(x.kel, lbl.ls, '{""}'::text[])) l),
  w as materialized (select x.*, extract(epoch from t.mulai) / 60 as dari, extract(epoch from t.selesai) / 60 as sampai from x join m on m.id = x.mk cross join lateral private.jd_waktu(m.ft, x.hari, x.slot, x.lama) t),
  sambung as (select least(u.b collate "C", v.b collate "C") as a, greatest(u.b collate "C", v.b collate "C") as b, u.kelas as ka, v.kelas as kb,
                     (u.program = v.program and coalesce(u.ke, 0) = coalesce(v.ke, 0) and not (u.mk = v.mk and u.jenis = v.jenis) and (u.kel is null or v.kel is null or u.kel && v.kel)) as mhs
              from ist, w u join w v on v.hari = u.hari and v.kelas <> u.kelas and u.slot + u.lama <= v.slot where v.dari - u.sampai < ist.jeda),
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
    from pakai u join pakai v on v.hari = u.hari and v.rk = u.rk and u.b collate "C" < v.b collate "C" and u.s < v.e and v.s < u.e
    union all
    select 'jedamhs|' || s.a || '|' || s.b, 'jedamhs', s.a, s.b from sambung s where s.mhs
    union all
    select 'jedadosen|' || s.a || '|' || s.b, 'jedadosen', s.a, s.b from sambung s
      where exists (select 1 from pesanruang.jd_pengampu g join pesanruang.jd_pengampu h on h.orang_id = g.orang_id where g.kelas_id = s.ka and h.kelas_id = s.kb)
    union all
    select 'maksmhs|' || q.program || '|' || q.ke || '|' || q.hari, 'maksmhs', null, null
    from (select gh.program, gh.ke, gh.hari, gh.label, count(distinct gh.kelas) as n from gh group by 1, 2, 3, 4) q, ist group by q.program, q.ke, q.hari, ist.maks having max(q.n) > ist.maks
    union all
    select 'maksdosen|' || g.orang_id || '|' || x.hari, 'maksdosen', null, null from ist, x join pesanruang.jd_pengampu g on g.kelas_id = x.kelas group by g.orang_id, x.hari, ist.maksd having count(distinct x.kelas) > ist.maksd)
  select z.kunci, z.jenis, t.n = 3, z.a, z.b from z cross join c cross join lateral (select private.jd_tingkat(c.aturan, z.jenis) as n) t where t.n > 0
$$;

-- Bolehkan satu bentrok (alasan wajib) atau batalkan izinnya (alasan null). Bentrok ruang, jam tertutup, jatah ruang, dan tanggal ujian tidak bisa.
create or replace function pesanruang.jd_bolehkan(p_simulasi uuid, p_kunci text, p_alasan text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true);
begin
  perform private.jd_cek_simulasi(p_simulasi, null, '{kuliah,uts,uas}');
  if p_alasan is null then delete from pesanruang.jd_izin where simulasi_id = p_simulasi and kunci = p_kunci; return; end if;
  if coalesce(split_part(p_kunci, '|', 1), '') not in ('dosen','mahasiswa','bracket','pilihanwajib','kapasitas','ulang','lintas','pilihan','jambracket','tanparuang','kapasitasprak','jamkosong','ruangprioritas','sglc','jenisruang','maksmhs','jedamhs','maksdosen','jedadosen','padat') then
    raise exception 'Bentrok ruang, jam yang ditutup, jatah ruang, dan tanggal ujian tidak bisa dibolehkan.' using errcode = '22023';
  end if;
  if btrim(p_alasan) = '' or length(btrim(p_alasan)) > 200 then raise exception 'Alasan wajib diisi (maksimal 200 karakter).' using errcode = '22023'; end if;
  insert into pesanruang.jd_izin (simulasi_id, kunci, alasan, oleh) values (p_simulasi, p_kunci, btrim(p_alasan), v_saya)
  on conflict (simulasi_id, kunci) do update set alasan = excluded.alasan, oleh = excluded.oleh, created_at = now();
end $$;

-- ---------------------------------------------------------------- 3. RPC simpan aturan (+ istirahat)
-- p: {bracket, iup, kosong, ruang, istirahat, tingkat}; hanya kunci yang ada yang diubah. Mengembalikan aturan lengkap.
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
    if p ? 'istirahat' then
      for k, v_teks in select e.key, e.value from jsonb_each_text(p -> 'istirahat') e loop
        if k not in ('maks','maks_dosen','jeda') then raise exception 'Batas "%" tidak dikenal.', k using errcode = '22023'; end if;
        if k <> 'jeda' and v_teks::int not between 1 and 12 then raise exception 'Batas kelas per hari diisi 1 sampai 12.' using errcode = '22023'; end if;
        if k = 'jeda' and v_teks::int not between 0 and 180 then raise exception 'Jeda antarkelas diisi 0 sampai 180 menit.' using errcode = '22023'; end if;
        v := jsonb_set(v, array['istirahat', k], to_jsonb(v_teks::int));
      end loop;
    end if;
    if p ? 'tingkat' then
      for k, v_teks in select e.key, e.value from jsonb_each_text(p -> 'tingkat') e loop
        if not (private.jd_aturan_bawaan() -> 'tingkat') ? k or coalesce(v_teks, '') !~ '^[0-3]$' then raise exception 'Tingkat aturan "%" tidak dikenal atau tidak bisa diubah.', k using errcode = '22023'; end if;
        v := jsonb_set(v, array['tingkat', k], to_jsonb(v_teks::int));
      end loop;
    end if;
  exception
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow or numeric_value_out_of_range or invalid_parameter_value then
      if sqlerrm ~ '^(Jadwal|Isi|Pilih|Jam|Ruang|Program|Tingkat|Batas|Jeda)|dua kali' then raise; end if;
      raise exception 'Ada hari, jam, atau isian aturan yang tidak valid.' using errcode = '22023';
  end;
  update pesanruang.jd_semester set aturan = v, diubah_oleh = v_saya where kode = p_kode returning aturan into v;
  return v;
end $$;
comment on function pesanruang.jd_simpan_aturan(text, jsonb) is 'Aturan jadwal satu semester: jadwal pasti fakultas, jam dianjurkan kosong, ruang prioritas, istirahat (batas per hari dan jeda), tingkat tiap aturan.';
comment on column pesanruang.jd_semester.aturan is 'Aturan jadwal: bracket (jadwal pasti MK bersama FT, menurut nama MK), iup, kosong (jam yang dianjurkan kosong), ruang (prioritas program), istirahat (batas kelas per hari dan jeda), tingkat (3 wajib, 2 diutamakan, 1 imbauan, 0 tidak diperiksa). Lihat private.jd_aturan_bawaan().';

-- ---------------------------------------------------------------- 4. mengambil jadwal dari semester lain
-- Padanan MK antarkurikulum dari SIPORTO: [[mk kurikulum baru, mk kurikulum lama], ...]. Jadwalnya sendiri dibaca lewat jd_data(semester asal).
create or replace function pesanruang.jd_setara()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.jd_cek(true);
  return coalesce((select jsonb_agg(jsonb_build_array(e.mk_id, e.mk_lama_id) order by e.mk_id, e.mk_lama_id) from siporto.mk_ekuivalen e), '[]');
end $$;
comment on function pesanruang.jd_setara() is 'Pasangan MK setara antarkurikulum (siporto.mk_ekuivalen), untuk mengambil jadwal dari semester yang kurikulumnya berbeda.';

-- Impor: baris boleh membawa "ujian": false (MK yang tidak diujikan di semester asalnya).
create or replace function pesanruang.jd_impor(p_semester text, p_rows jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb; k jsonb; m pesanruang.jd_mk; v_jenjang text; v_kode text; n int := 0; nk int := 0; lewat int := 0;
begin
  perform private.jd_cek(true); perform private.jd_cek_semester(p_semester);
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Pilih minimal satu mata kuliah.' using errcode = '22023'; end if;
  if jsonb_array_length(p_rows) > 300 then raise exception 'Maksimal 300 mata kuliah sekali impor.' using errcode = '22023'; end if;
  for r in select x from jsonb_array_elements(p_rows) x loop
    select c.jenjang, q.kode into v_jenjang, v_kode from siporto.mata_kuliah q join siporto.kurikulum c on c.id = q.kurikulum_id where q.id = (r ->> 'mk_id')::uuid;
    if v_jenjang is null or v_jenjang is distinct from (case r ->> 'program' when 'IUP' then 'S1' when 'MBR' then 'S2' else r ->> 'program' end) then
      raise exception 'Ada mata kuliah yang tidak ditemukan di SIPORTO untuk program %.', coalesce(r ->> 'program', '-') using errcode = '22023';
    end if;
    begin
      insert into pesanruang.jd_mk (semester, program, mk_id, semester_ke, sifat, sks_teori, sks_praktikum, ujian)
      values (p_semester, r ->> 'program', (r ->> 'mk_id')::uuid, nullif(r ->> 'ke', '')::int, coalesce(nullif(r ->> 'sifat', ''), 'W'),
              (r ->> 'teori')::int, coalesce((r ->> 'praktikum')::int, 0), (r ->> 'teori')::int > 0 and coalesce((r ->> 'ujian')::boolean, true))
      on conflict (semester, program, mk_id) do nothing returning * into m;
    exception when check_violation or not_null_violation or numeric_value_out_of_range or invalid_text_representation then
      raise exception '%: SKS, sifat, atau semester tidak valid.', v_kode using errcode = '22023';
    end;
    if m.id is null then lewat := lewat + 1; continue; end if;
    for k in select x from jsonb_array_elements(coalesce(r -> 'kelas', '[]')) x loop
      perform private.jd_tulis_kelas(m, null, k); nk := nk + 1;
    end loop;
    if not exists (select 1 from pesanruang.jd_kelas x where x.jd_mk = m.id) then raise exception '%: minimal satu kelas.', v_kode using errcode = '22023'; end if;
    n := n + 1; m := null;
  end loop;
  return jsonb_build_object('mk', n, 'kelas', nk, 'dilewati', lewat);
end $$;

-- ---------------------------------------------------------------- 5. hak panggil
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

-- Hasil di SQL Editor: batas dan tingkat aturan istirahat tiap semester.
select s.kode as semester, s.aturan -> 'istirahat' ->> 'maks' as kelas_mahasiswa_per_hari, s.aturan -> 'istirahat' ->> 'maks_dosen' as kelas_dosen_per_hari, s.aturan -> 'istirahat' ->> 'jeda' as jeda_menit,
       (select string_agg(t.nama || ': ' || (array['tidak diperiksa','imbauan','diutamakan','wajib'])[(s.aturan -> 'tingkat' ->> t.id)::int + 1], ', ' order by t.n)
        from (values (1, 'maksmhs', 'batas mahasiswa'), (2, 'jedamhs', 'jeda mahasiswa'), (3, 'maksdosen', 'batas dosen'), (4, 'jedadosen', 'jeda dosen')) t(n, id, nama)) as tingkat
from pesanruang.jd_semester s order by s.kode desc;
