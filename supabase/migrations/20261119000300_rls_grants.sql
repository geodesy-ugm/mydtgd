-- =====================================================================
-- MyDTGD v2.0 — 03 · Hak akses (GRANT) + Row Level Security
-- Prinsip:
--   * anon (belum login) TIDAK punya akses apa pun ke core/sipintas.
--   * authenticated hanya mendapat izin minimum; RLS menyaring barisnya.
--   * Nilai hanya bisa ditulis lewat RPC sipintas.kirim_nilai (tidak ada
--     INSERT/UPDATE langsung ke tabel penilaian dari browser).
--   * Kunci service_role / secret key TIDAK PERNAH dipakai di frontend.
-- =====================================================================

-- ---------- Bersihkan izin bawaan ----------
revoke all on schema core, sipintas, private from public, anon;
revoke all on all tables    in schema core, sipintas from public, anon, authenticated;
revoke all on all functions in schema core, sipintas, private from public, anon, authenticated;
alter default privileges in schema core, sipintas, private revoke execute on functions from public;
alter default privileges in schema core, sipintas revoke all on tables from anon, authenticated;

-- ---------- Izin untuk pengguna yang sudah login ----------
grant usage on schema core, sipintas, private to authenticated;

-- Baca: semua tabel (baris disaring RLS)
grant select on all tables in schema core, sipintas to authenticated;

-- Tulis langsung: hanya tabel yang dikelola admin (RLS membatasi ke admin)
grant insert, update, delete on
  sipintas.tugas_akhir, sipintas.pembimbing, sipintas.ujian, sipintas.penguji,
  sipintas.rubrik, sipintas.bobot_kelompok, sipintas.bobot_peran, sipintas.bobot_tahap, sipintas.skala_huruf
to authenticated;
grant insert, update, delete on
  core.orang, core.dosen, core.tendik, core.mahasiswa, core.thl, core.tamu, core.aplikasi, core.akses
to authenticated;   -- RLS: superadmin saja

-- Fungsi bantu yang dipakai di dalam policy/view (schema private tidak diekspos ke API)
grant execute on function
  private.email_saya(), private.orang_saya(), private.jenis_saya(), private.level_akses(text),
  private.is_admin(text), private.is_superadmin(), private.terlibat_ta(uuid), private.boleh_lihat_ta(uuid),
  private.ta_dari_ujian(uuid), private.peran_saya_di_ujian(uuid), private.boleh_lihat_penilaian(uuid, uuid),
  private.boleh_lihat_orang(uuid)
to authenticated;

-- RPC yang boleh dipanggil dari browser
grant execute on function
  sipintas.huruf(numeric),
  sipintas.kirim_nilai(uuid, jsonb, boolean, text),
  sipintas.buka_kunci_penilaian(uuid, text),
  sipintas.simpan_catatan_revisi(uuid, text, text, text, text),
  sipintas.simpan_berita_acara(uuid, time, time, text, text),
  sipintas.tambah_mahasiswa(text, text, text, smallint)
to authenticated;

-- service_role (skrip impor/backup di server, bukan di browser)
grant usage on schema core, sipintas, private to service_role;
grant all on all tables in schema core, sipintas to service_role;
grant execute on all functions in schema core, sipintas, private to service_role;

-- ---------- Aktifkan RLS di SEMUA tabel ----------
do $$
declare r record;
begin
  for r in select schemaname, tablename from pg_tables where schemaname in ('core','sipintas') loop
    execute format('alter table %I.%I enable row level security', r.schemaname, r.tablename);
  end loop;
end $$;

-- =====================================================================
-- CORE
-- =====================================================================
create policy orang_baca on core.orang for select to authenticated
  using ((select private.is_superadmin()) or private.boleh_lihat_orang(id));
create policy orang_tulis on core.orang for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy dosen_baca on core.dosen for select to authenticated
  using ((select private.orang_saya()) is not null);
create policy dosen_tulis on core.dosen for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy mhs_baca on core.mahasiswa for select to authenticated
  using ((select private.is_superadmin()) or private.boleh_lihat_orang(orang_id));
create policy mhs_tulis on core.mahasiswa for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy tendik_baca on core.tendik for select to authenticated
  using (orang_id = (select private.orang_saya()) or (select private.is_superadmin()));
create policy tendik_tulis on core.tendik for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy thl_baca on core.thl for select to authenticated
  using (orang_id = (select private.orang_saya()) or (select private.is_superadmin()));
create policy thl_tulis on core.thl for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy tamu_baca on core.tamu for select to authenticated
  using (orang_id = (select private.orang_saya()) or (select private.is_superadmin())
         or (select private.is_admin('sipintas')));
create policy tamu_tulis on core.tamu for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy aplikasi_baca on core.aplikasi for select to authenticated
  using ((select private.orang_saya()) is not null);
create policy aplikasi_tulis on core.aplikasi for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy akses_baca on core.akses for select to authenticated
  using (orang_id = (select private.orang_saya()) or (select private.is_superadmin())
         or private.is_admin(aplikasi_id));
create policy akses_tulis on core.akses for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

create policy audit_baca on core.audit_log for select to authenticated
  using ((select private.is_superadmin()) or (skema = 'sipintas' and (select private.is_admin('sipintas'))));
-- audit_log: tidak ada policy tulis → hanya trigger (SECURITY DEFINER) yang bisa menulis

-- =====================================================================
-- SIPINTAS
-- =====================================================================
create policy ta_baca on sipintas.tugas_akhir for select to authenticated
  using ((select private.is_admin('sipintas')) or private.terlibat_ta(id));
create policy ta_tulis on sipintas.tugas_akhir for all to authenticated
  using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));

create policy pb_baca on sipintas.pembimbing for select to authenticated
  using (private.boleh_lihat_ta(tugas_akhir_id));
create policy pb_tulis on sipintas.pembimbing for all to authenticated
  using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));

create policy ujian_baca on sipintas.ujian for select to authenticated
  using (private.boleh_lihat_ta(tugas_akhir_id));
create policy ujian_tulis on sipintas.ujian for all to authenticated
  using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));

create policy penguji_baca on sipintas.penguji for select to authenticated
  using (private.boleh_lihat_ta(private.ta_dari_ujian(ujian_id)));
create policy penguji_tulis on sipintas.penguji for all to authenticated
  using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));

-- Penilaian: baca terbatas, TIDAK ADA policy tulis (hanya lewat RPC SECURITY DEFINER)
create policy nilai_baca on sipintas.penilaian for select to authenticated
  using (private.boleh_lihat_penilaian(ujian_id, penilai_id));
create policy item_baca on sipintas.penilaian_item for select to authenticated
  using (exists (select 1 from sipintas.penilaian p where p.id = penilaian_id));  -- mewarisi RLS penilaian

create policy catatan_baca on sipintas.catatan_revisi for select to authenticated
  using (private.boleh_lihat_ta(private.ta_dari_ujian(ujian_id)));   -- mahasiswa ybs bisa membaca revisinya

-- Data referensi: dibaca semua pengguna terdaftar, diubah admin SIPINTAS
create policy rubrik_baca  on sipintas.rubrik         for select to authenticated using ((select private.orang_saya()) is not null);
create policy bk_baca      on sipintas.bobot_kelompok for select to authenticated using ((select private.orang_saya()) is not null);
create policy bpr_baca     on sipintas.bobot_peran    for select to authenticated using ((select private.orang_saya()) is not null);
create policy bt_baca      on sipintas.bobot_tahap    for select to authenticated using ((select private.orang_saya()) is not null);
create policy skala_baca   on sipintas.skala_huruf    for select to authenticated using ((select private.orang_saya()) is not null);
create policy rubrik_tulis on sipintas.rubrik         for all to authenticated using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));
create policy bk_tulis     on sipintas.bobot_kelompok for all to authenticated using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));
create policy bpr_tulis    on sipintas.bobot_peran    for all to authenticated using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));
create policy bt_tulis     on sipintas.bobot_tahap    for all to authenticated using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));
create policy skala_tulis  on sipintas.skala_huruf    for all to authenticated using ((select private.is_admin('sipintas'))) with check ((select private.is_admin('sipintas')));
