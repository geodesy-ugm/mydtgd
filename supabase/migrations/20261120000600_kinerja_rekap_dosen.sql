-- =====================================================================
-- MyDTGD v2.0 — Kinerja RLS + Rekap untuk dosen + Previu nilai (20 Nov 2026)
--
-- 1) KINERJA. Policy lama memanggil fungsi per BARIS (mis. boleh_lihat_ta(id)),
--    tiap fungsi menjalankan beberapa query → rekap 156 skripsi butuh ±3 detik,
--    dan akan tumbuh linear (ribuan data = puluhan detik).
--    Kini policy memakai himpunan id yang boleh dilihat, dihitung SEKALI per query
--    (fungsi set *_terlihat() → hashed subplan). Aturan akses TIDAK berubah.
-- 2) REKAP DOSEN. RPC sipintas.rekap_saya(jenis): rekap nilai mahasiswa yang
--    dibimbing/diuji pengguna (dosen biasa), tanpa membuka nilai per butir.
--    RPC sipintas.rincian_nilai(ta): nilai per tahap & peran untuk dialog rincian.
-- 3) PREVIU NILAI. RPC sipintas.previu_nilai(ujian): nilai seluruh panel (final
--    maupun draf) untuk musyawarah sebelum nilai dikirim & dikunci.
-- 4) Indeks tambahan untuk data bertahun-tahun.
-- Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- himpunan akses
create or replace function private.jenis_pantau()
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(j), '{}') from unnest(array['skripsi','tesis','disertasi']) j
  where private.pantau_sipintas(j)
$$;

-- Tugas akhir yang boleh dilihat: pantau/admin jenisnya, mahasiswa ybs, pembimbing, penguji
create or replace function private.ta_terlihat()
returns setof uuid language sql stable security definer set search_path = '' rows 300 as $$
  with me as (select private.orang_saya() as id), jp as (select private.jenis_pantau() as j)
  select t.id from sipintas.tugas_akhir t, jp where t.jenis = any (jp.j)
  union
  select t.id from sipintas.tugas_akhir t, me where t.mahasiswa_id = me.id
  union
  select p.tugas_akhir_id from sipintas.pembimbing p, me where p.orang_id = me.id
  union
  select u.tugas_akhir_id from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id, me where g.orang_id = me.id
$$;

create or replace function private.ujian_terlihat()
returns setof uuid language sql stable security definer set search_path = '' rows 600 as $$
  select u.id from sipintas.ujian u where u.tugas_akhir_id in (select private.ta_terlihat())
$$;

-- Penilaian (nilai per penguji) yang boleh dilihat: pantau/admin jenisnya, penilai sendiri,
-- atau penulis berita acara (mis. ketua sidang) pada ujian tsb — sama dengan boleh_lihat_penilaian()
create or replace function private.penilaian_terlihat()
returns setof uuid language sql stable security definer set search_path = '' rows 1000 as $$
  with me as (select private.orang_saya() as id), jp as (select private.jenis_pantau() as j)
  select p.id from sipintas.penilaian p
    join sipintas.ujian u on u.id = p.ujian_id
    join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id, jp
   where t.jenis = any (jp.j)
  union
  select p.id from sipintas.penilaian p, me where p.penilai_id = me.id
  union
  select p.id from sipintas.penilaian p
    join sipintas.penguji g on g.ujian_id = p.ujian_id
    join sipintas.ujian u on u.id = g.ujian_id
    join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
    join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = g.peran, me
   where g.orang_id = me.id and pt.penulis_ba
$$;

-- Orang yang boleh dilihat — sama dengan boleh_lihat_orang() tetapi berbasis himpunan
create or replace function private.orang_terlihat()
returns setof uuid language plpgsql stable security definer set search_path = '' rows 2000 as $$
declare v_me uuid := private.orang_saya();
begin
  if v_me is null then return; end if;
  if private.bisa_lihat_semua('sipintas') then          -- admin/pemantau SIPINTAS: semua orang
    return query select o.id from core.orang o;
    return;
  end if;
  return query
    select v_me
    union select orang_id from core.dosen
    union select orang_id from core.tendik
    union select orang_id from core.tamu
    union select orang_id from core.thl
    union select t.mahasiswa_id from sipintas.tugas_akhir t
           where t.id in (select p.tugas_akhir_id from sipintas.pembimbing p where p.orang_id = v_me
                          union select u.tugas_akhir_id from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id where g.orang_id = v_me)
    union select a.mahasiswa_id from sipintas.kk_anggota a
           where a.kelompok_id in (select p.kelompok_id from sipintas.kk_penilaian p where p.penilai_id = v_me)
    union select a.mahasiswa_id from sipintas.prgg_anggota a
           where a.kelompok_id in (select p.kelompok_id from sipintas.prgg_penilaian p where p.penilai_id = v_me)
    union select a.mahasiswa_id from sipintas.kp_anggota a
           where a.kelompok_id in (select k.id from sipintas.kp_kelompok k where k.pembimbing_id = v_me);
end $$;

-- Jenis yang boleh dikelola (admin/superadmin) dan himpunan turunannya, untuk policy tulis
create or replace function private.jenis_admin()
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(j), '{}') from unnest(array['skripsi','tesis','disertasi']) j
  where private.admin_sipintas(j)
$$;
create or replace function private.ta_admin()
returns setof uuid language sql stable security definer set search_path = '' rows 300 as $$
  select t.id from sipintas.tugas_akhir t where t.jenis = any (private.jenis_admin())
$$;
create or replace function private.ujian_admin()
returns setof uuid language sql stable security definer set search_path = '' rows 600 as $$
  select u.id from sipintas.ujian u where u.tugas_akhir_id in (select private.ta_admin())
$$;

grant execute on function private.jenis_pantau(), private.ta_terlihat(), private.ujian_terlihat(),
  private.penilaian_terlihat(), private.orang_terlihat(), private.jenis_admin(), private.ta_admin(), private.ujian_admin() to authenticated;

-- ---------------------------------------------------------------- policy tulis (FOR ALL juga berlaku saat membaca!)
-- Versi lama memanggil admin_sipintas() per baris pada SETIAP SELECT. Kini dihitung sekali.
drop policy if exists ta_tulis on sipintas.tugas_akhir;
create policy ta_tulis on sipintas.tugas_akhir for all to authenticated
  using (jenis in (select unnest(private.jenis_admin()))) with check (jenis in (select unnest(private.jenis_admin())));
drop policy if exists pb_tulis on sipintas.pembimbing;
create policy pb_tulis on sipintas.pembimbing for all to authenticated
  using (tugas_akhir_id in (select private.ta_admin())) with check (tugas_akhir_id in (select private.ta_admin()));
drop policy if exists ujian_tulis on sipintas.ujian;
create policy ujian_tulis on sipintas.ujian for all to authenticated
  using (tugas_akhir_id in (select private.ta_admin())) with check (tugas_akhir_id in (select private.ta_admin()));
drop policy if exists pub_tulis on sipintas.publikasi;
create policy pub_tulis on sipintas.publikasi for all to authenticated
  using (tugas_akhir_id in (select private.ta_admin())) with check (tugas_akhir_id in (select private.ta_admin()));
drop policy if exists penguji_tulis on sipintas.penguji;
create policy penguji_tulis on sipintas.penguji for all to authenticated
  using (ujian_id in (select private.ujian_admin())) with check (ujian_id in (select private.ujian_admin()));

-- ---------------------------------------------------------------- policy baca baru
drop policy if exists ta_baca on sipintas.tugas_akhir;
create policy ta_baca on sipintas.tugas_akhir for select to authenticated
  using (id in (select private.ta_terlihat()));

drop policy if exists pb_baca on sipintas.pembimbing;
create policy pb_baca on sipintas.pembimbing for select to authenticated
  using (tugas_akhir_id in (select private.ta_terlihat()));

drop policy if exists ujian_baca on sipintas.ujian;
create policy ujian_baca on sipintas.ujian for select to authenticated
  using (tugas_akhir_id in (select private.ta_terlihat()));

drop policy if exists pub_baca on sipintas.publikasi;
create policy pub_baca on sipintas.publikasi for select to authenticated
  using (tugas_akhir_id in (select private.ta_terlihat()));

drop policy if exists penguji_baca on sipintas.penguji;
create policy penguji_baca on sipintas.penguji for select to authenticated
  using (ujian_id in (select private.ujian_terlihat()));

drop policy if exists catatan_baca on sipintas.catatan_revisi;
create policy catatan_baca on sipintas.catatan_revisi for select to authenticated
  using (ujian_id in (select private.ujian_terlihat()));

drop policy if exists rapat_baca on sipintas.rapat;
create policy rapat_baca on sipintas.rapat for select to authenticated
  using (ujian_id in (select private.ujian_terlihat()));

drop policy if exists nilai_baca on sipintas.penilaian;
create policy nilai_baca on sipintas.penilaian for select to authenticated
  using (id in (select private.penilaian_terlihat()));

drop policy if exists item_baca on sipintas.penilaian_item;
create policy item_baca on sipintas.penilaian_item for select to authenticated
  using (penilaian_id in (select private.penilaian_terlihat()));

drop policy if exists orang_baca on core.orang;
create policy orang_baca on core.orang for select to authenticated
  using ((select private.is_superadmin()) or id in (select private.orang_terlihat()));

drop policy if exists mhs_baca on core.mahasiswa;
create policy mhs_baca on core.mahasiswa for select to authenticated
  using ((select private.is_superadmin()) or orang_id in (select private.orang_terlihat()));

-- ---------------------------------------------------------------- indeks
create index if not exists ujian_tanggal_idx on sipintas.ujian (tanggal);
create index if not exists ujian_ta_tahap_idx on sipintas.ujian (tugas_akhir_id, tahap);
create index if not exists tugas_akhir_jenis_status_idx on sipintas.tugas_akhir (jenis, status);
create index if not exists penilaian_ujian_idx on sipintas.penilaian (ujian_id);

-- ---------------------------------------------------------------- rekap untuk dosen biasa
-- Mahasiswa yang dibimbing atau diuji pengguna pada jenis tsb (bukan seluruh angkatan).
create or replace function sipintas.rekap_saya(p_jenis text)
returns jsonb language sql stable security definer set search_path = '' as $$
  with me as (select private.orang_saya() as id),
  ta as (
    select p.tugas_akhir_id as id from sipintas.pembimbing p, me where p.orang_id = me.id
    union
    select u.tugas_akhir_id from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id, me where g.orang_id = me.id)
  select coalesce(jsonb_agg(to_jsonb(r) || jsonb_build_object(
           'pembimbing', v.pembimbing, 'pembimbing_id', v.pembimbing_id,
           'proposal_tanggal', v.proposal_tanggal, 'akhir_tanggal', v.akhir_tanggal, 'angkatan', v.angkatan,
           'peran_saya', (select string_agg(distinct x.peran, ',') from (
               select 'pembimbing' as peran from sipintas.pembimbing p, me where p.tugas_akhir_id = r.tugas_akhir_id and p.orang_id = me.id
               union all
               select g.peran from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id, me
                where u.tugas_akhir_id = r.tugas_akhir_id and g.orang_id = me.id) x))), '[]'::jsonb)
  from sipintas.v_rekap r
  join sipintas.v_ta v on v.id = r.tugas_akhir_id
  where r.jenis = p_jenis and r.tugas_akhir_id in (select id from ta)
$$;
revoke execute on function sipintas.rekap_saya(text) from public, anon;
grant  execute on function sipintas.rekap_saya(text) to authenticated;

-- Rincian nilai per tahap & peran (angka rerata penilai, bukan butir) untuk dialog rekap
create or replace function sipintas.rincian_nilai(p_tugas_akhir_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_saya uuid := private.orang_saya();
begin
  if v_saya is null then raise exception 'Anda belum masuk.' using errcode = '42501'; end if;
  if not (private.pantau_sipintas(private.jenis_ta(p_tugas_akhir_id))
       or exists (select 1 from sipintas.pembimbing p where p.tugas_akhir_id = p_tugas_akhir_id and p.orang_id = v_saya)
       or exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
                  where u.tugas_akhir_id = p_tugas_akhir_id and g.orang_id = v_saya)) then
    raise exception 'Hanya pembimbing, penguji, admin, atau pemantau.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(n) order by n.tahap, n.percobaan), '[]'::jsonb)
          from sipintas.v_nilai_ujian n where n.tugas_akhir_id = p_tugas_akhir_id);
end $$;
revoke execute on function sipintas.rincian_nilai(uuid) from public, anon;
grant  execute on function sipintas.rincian_nilai(uuid) to authenticated;

-- ---------------------------------------------------------------- previu nilai (musyawarah)
-- Untuk penguji ujian tsb (atau admin/pemantau): nilai SEMUA penilai pada ujian terakhir tiap
-- tahap tugas akhir ini — final maupun draf — agar panel dapat bermusyawarah sebelum mengunci.
create or replace function sipintas.previu_nilai(p_ujian_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_saya uuid := private.orang_saya();
  v_ta uuid; v_jenis text;
begin
  select u.tugas_akhir_id, t.jenis into v_ta, v_jenis
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id;
  if v_ta is null then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if v_saya is null or not (private.pantau_sipintas(v_jenis)
       or exists (select 1 from sipintas.penguji g where g.ujian_id = p_ujian_id and g.orang_id = v_saya)) then
    raise exception 'Previu nilai hanya untuk penguji ujian ini, admin, atau pemantau.' using errcode = '42501';
  end if;
  return (
    with akhir as (
      select distinct on (u.tahap) u.id, u.tahap, u.percobaan, u.status, u.dikunci
      from sipintas.ujian u where u.tugas_akhir_id = v_ta and u.status <> 'dibatalkan'
      order by u.tahap, u.percobaan desc)
    select jsonb_build_object('jenis', v_jenis, 'ujian', coalesce(jsonb_agg(jsonb_build_object(
      'ujian_id', a.id, 'tahap', a.tahap, 'percobaan', a.percobaan, 'status', a.status, 'dikunci', a.dikunci,
      'nilai', (select coalesce(jsonb_agg(jsonb_build_object('peran', g.peran, 'nilai', p.nilai, 'dikunci', coalesce(p.dikunci, false),
                                                             'ada', p.id is not null, 'saya', g.orang_id = v_saya)), '[]'::jsonb)
                from sipintas.penguji g left join sipintas.penilaian p on p.ujian_id = g.ujian_id and p.peran = g.peran
                where g.ujian_id = a.id))), '[]'::jsonb))
    from akhir a);
end $$;
revoke execute on function sipintas.previu_nilai(uuid) from public, anon;
grant  execute on function sipintas.previu_nilai(uuid) to authenticated;
