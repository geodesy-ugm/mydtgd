-- Fungsi bantu sementara untuk 34_uji_jadwal.sql dan 35_uji_jadwal_aturan.sql (dipanggil lewat \ir, hidup selama satu sesi psql).
create or replace function pg_temp.tanpa_istirahat() returns void language sql as   -- aturan istirahat (20270101000300) dan ruang (…0400) diuji di 36 dan 37; di berkas lain dimatikan
$$ update pesanruang.jd_semester set aturan = jsonb_set(aturan, '{tingkat}', aturan -> 'tingkat' || '{"maksmhs":0,"jedamhs":0,"maksdosen":0,"jedadosen":0,"sglc":1}') || '{"sglc":{"semester":[1,2],"mk":[]},"briefing":[]}' $$;
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', case when e is null then '' else json_build_object('email', e, 'role', 'authenticated')::text end, false) $$;
create or replace function pg_temp.harus_gagal(q text, pesan text, kode text default null) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if kode is not null and sqlstate <> kode then raise exception 'GAGAL: % -> sqlstate % (%), seharusnya %', pesan, sqlstate, sqlerrm, kode; end if;
    raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return;
  end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create temp table kv (k text primary key, v text);
grant all on kv to authenticated, anon;
create or replace function pg_temp.simpan(p_k text, p_v text) returns text language sql as $$ insert into kv values (p_k, p_v) on conflict (k) do update set v = excluded.v returning v $$;
create or replace function pg_temp.ambil(p text) returns text language sql as $$ select v from kv where k = p $$;
-- hari ke-n sejak Senin minggu pertama kuliah (Senin dua minggu lagi)
create or replace function pg_temp.t(n int) returns date language sql stable as $$ select (date_trunc('week', private.pr_hari_ini())::date + 14 + n) $$;
create or replace function pg_temp.kalender(p jsonb default '{}') returns jsonb language sql stable as $$
  select jsonb_build_object('kuliah_mulai', pg_temp.t(0), 'kuliah_selesai', pg_temp.t(109), 'uts_mulai', pg_temp.t(49), 'uts_selesai', pg_temp.t(60),
    'uas_mulai', pg_temp.t(112), 'uas_selesai', pg_temp.t(123), 'libur', jsonb_build_array(jsonb_build_object('t', pg_temp.t(14), 'k', 'Libur uji'), jsonb_build_object('t', pg_temp.t(114), 'k', 'Libur UAS'))) || p $$;
create or replace function pg_temp.data() returns jsonb language sql stable as $$ select pesanruang.jd_data('2026-2') $$;
-- id kelas menurut judul & jenis, mis. ('4A Sistem Informasi Geografis')
create or replace function pg_temp.kls(p_judul text) returns text language plpgsql stable as $$
declare v text[];
begin
  select array_agg(k ->> 'id') into v from jsonb_array_elements(pg_temp.data() -> 'kelas') k where k ->> 'judul' = p_judul;
  if coalesce(cardinality(v), 0) <> 1 then raise exception 'GAGAL: kelas "%" ditemukan % kali', p_judul, coalesce(cardinality(v), 0); end if;
  return v[1];
end $$;
create or replace function pg_temp.mk(p_kode text, p_program text default 'S1') returns text language sql stable as $$ select m ->> 'id' from jsonb_array_elements(pg_temp.data() -> 'mk') m where m ->> 'kode' = p_kode and m ->> 'program' = p_program $$;
create or replace function pg_temp.sim(p_nama text, p_jenis text default 'kuliah') returns jsonb language sql stable as $$ select s from jsonb_array_elements(pg_temp.data() -> 'simulasi') s where s ->> 'nama' = p_nama and s ->> 'jenis' = p_jenis $$;
-- taruh satu pertemuan (h null = keluarkan)
create or replace function pg_temp.taruh(p_sim text, p_judul text, p_ke int, h int, s int, r text, a text default null) returns int language sql volatile as $$
  select pesanruang.jd_simpan_posisi((pg_temp.sim(p_sim) ->> 'id')::uuid, (pg_temp.sim(p_sim) ->> 'versi')::int, jsonb_build_array(jsonb_build_object('k', pg_temp.kls(p_judul), 'n', p_ke, 'h', h, 's', s, 'r', r, 'a', a))) $$;
create or replace function pg_temp.masalah(p_sim text, p_jenis text default 'kuliah') returns text language plpgsql volatile as $$
declare v_id uuid := (pg_temp.sim(p_sim, p_jenis) ->> 'id')::uuid; v text;
begin
  select string_agg(m.jenis || case when m.keras then '!' else '' end, ',' order by m.jenis, m.keras) into v
  from (select * from pg_temp.periksa(v_id) where p_jenis = 'kuliah' union all select * from pg_temp.periksa_ujian(v_id) where p_jenis <> 'kuliah') m;
  return coalesce(v, '');
end $$;
-- jembatan ke fungsi private (hanya untuk uji)
create or replace function pg_temp.periksa(p uuid) returns table (kunci text, jenis text, keras boolean, a text, b text) language sql security definer as $$ select * from private.jd_periksa(p) $$;
create or replace function pg_temp.periksa_ujian(p uuid) returns table (kunci text, jenis text, keras boolean, a text, b text) language sql security definer as $$ select * from private.jd_periksa_ujian(p) $$;
create or replace function pg_temp.hitung(q text) returns bigint language plpgsql volatile security definer as $$ declare n bigint; begin execute q into n; return n; end $$;
create or replace function pg_temp.jalankan(q text) returns void language plpgsql volatile security definer as $$ begin execute q; end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
