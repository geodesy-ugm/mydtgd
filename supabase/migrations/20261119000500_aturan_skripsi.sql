-- =====================================================================
-- MyDTGD v2.0 — 05 · Keputusan 19 Nov 2026
--   1. Skripsi: Ketua Sidang SELALU = Pembimbing utama (ditegakkan database)
--   2. Level akses baru "pemantau": melihat semua data & rekap SIPINTAS tanpa
--      bisa mengubah (pengganti daftar ADMIN_EMAILS di rekapskripsi.js)
--   3. Mahasiswa tidak melihat nilai (sudah dijamin RLS penilaian; dipertegas)
-- Aman dijalankan ulang.
-- =====================================================================

-- ---------- 2. Level pemantau ----------
alter table core.akses drop constraint if exists akses_level_check;
alter table core.akses add constraint akses_level_check
  check (level in ('pengguna','pemantau','admin','cabut','superadmin'));

create or replace function private.level_akses(p_app text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_id    uuid := private.orang_saya();
  v_lvl   text;
  v_dasar text[];
begin
  if v_id is null then return null; end if;
  if exists (select 1 from core.akses a
             where a.orang_id = v_id and a.aplikasi_id = '*' and a.level = 'superadmin'
               and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date)) then
    return 'superadmin';
  end if;
  select a.level into v_lvl from core.akses a
  where a.orang_id = v_id and a.aplikasi_id = p_app
    and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date);
  if v_lvl = 'cabut' then return null; end if;
  if v_lvl in ('admin','pemantau','pengguna') then return v_lvl; end if;
  select ap.akses_dasar into v_dasar from core.aplikasi ap where ap.id = p_app and ap.aktif;
  if v_dasar && private.jenis_saya() then return 'pengguna'; end if;
  return null;
end $$;

-- admin, superadmin, atau pemantau → boleh MELIHAT semua
create or replace function private.bisa_lihat_semua(p_app text)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(private.level_akses(p_app) in ('admin','superadmin','pemantau'), false)
$$;
grant execute on function private.bisa_lihat_semua(text) to authenticated;

create or replace function private.boleh_lihat_ta(p_ta uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.bisa_lihat_semua('sipintas') or private.terlibat_ta(p_ta)
$$;

-- 3. Butir & nilai: admin/pemantau, penilai ybs, ketua sidang ujian tsb. Mahasiswa tidak pernah.
create or replace function private.boleh_lihat_penilaian(p_ujian uuid, p_penilai uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.bisa_lihat_semua('sipintas')
      or p_penilai = private.orang_saya()
      or private.peran_saya_di_ujian(p_ujian) = 'ketua'
$$;

create or replace function private.boleh_lihat_orang(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_orang = private.orang_saya()
      or (private.orang_saya() is not null and (
            exists (select 1 from core.dosen  d where d.orang_id = p_orang)
         or exists (select 1 from core.tendik t where t.orang_id = p_orang)
         or exists (select 1 from core.tamu   g where g.orang_id = p_orang)
         or exists (select 1 from core.thl    h where h.orang_id = p_orang)))
      or private.bisa_lihat_semua('sipintas')
      or exists (select 1 from sipintas.tugas_akhir t
                 where t.mahasiswa_id = p_orang and private.terlibat_ta(t.id))
$$;

drop policy if exists ta_baca on sipintas.tugas_akhir;
create policy ta_baca on sipintas.tugas_akhir for select to authenticated
  using ((select private.bisa_lihat_semua('sipintas')) or private.terlibat_ta(id));

drop policy if exists audit_baca on core.audit_log;
create policy audit_baca on core.audit_log for select to authenticated
  using ((select private.is_superadmin()) or (skema = 'sipintas' and (select private.is_admin('sipintas'))));

-- ---------- 1. Ketua sidang skripsi = pembimbing utama ----------

-- a) Tolak penguji "ketua" yang bukan pembimbing utama (khusus skripsi)
create or replace function private.cek_ketua_skripsi()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_jenis text; v_pb uuid;
begin
  if new.peran <> 'ketua' then return new; end if;
  select t.jenis, pb.orang_id into v_jenis, v_pb
  from sipintas.ujian u
  join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  left join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
  where u.id = new.ujian_id;
  if v_jenis = 'skripsi' and (v_pb is null or new.orang_id <> v_pb) then
    raise exception 'Untuk skripsi, Ketua Sidang harus Pembimbing utama. Atur pembimbing terlebih dahulu.'
      using errcode = '23514';
  end if;
  return new;
end $$;
drop trigger if exists trg_cek_ketua on sipintas.penguji;
create trigger trg_cek_ketua before insert or update on sipintas.penguji
  for each row execute function private.cek_ketua_skripsi();

-- b) Ujian skripsi baru → ketua otomatis diisi pembimbing utama
create or replace function private.isi_ketua_otomatis()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into sipintas.penguji (ujian_id, peran, orang_id)
  select new.id, 'ketua', pb.orang_id
  from sipintas.tugas_akhir t
  join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
  where t.id = new.tugas_akhir_id and t.jenis = 'skripsi'
  on conflict (ujian_id, peran) do nothing;
  return new;
end $$;
drop trigger if exists trg_isi_ketua on sipintas.ujian;
create trigger trg_isi_ketua after insert on sipintas.ujian
  for each row execute function private.isi_ketua_otomatis();

-- c) Pembimbing utama diganti → ketua ujian yang masih terbuka ikut diganti
--    (ujian yang sudah selesai/terkunci tidak disentuh, demi jejak historis)
create or replace function private.sinkron_ketua()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.urutan <> 1 then return new; end if;
  if not exists (select 1 from sipintas.tugas_akhir t where t.id = new.tugas_akhir_id and t.jenis = 'skripsi') then
    return new;
  end if;
  if exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
             where u.tugas_akhir_id = new.tugas_akhir_id and u.status = 'dijadwalkan' and not u.dikunci
               and g.peran <> 'ketua' and g.orang_id = new.orang_id) then
    raise exception 'Pembimbing baru sudah tercatat sebagai Penguji 1/2 pada ujian yang masih terbuka. Ganti penguji tersebut dulu.'
      using errcode = '23505';
  end if;
  insert into sipintas.penguji (ujian_id, peran, orang_id)
  select u.id, 'ketua', new.orang_id
  from sipintas.ujian u
  where u.tugas_akhir_id = new.tugas_akhir_id and u.status = 'dijadwalkan' and not u.dikunci
  on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
  return new;
end $$;
drop trigger if exists trg_sinkron_ketua on sipintas.pembimbing;
create trigger trg_sinkron_ketua after insert or update on sipintas.pembimbing
  for each row execute function private.sinkron_ketua();

-- Catatan: data impor lama (sumber = impor_sheet) dimasukkan dengan trigger
-- trg_cek_ketua dinonaktifkan sementara di file impor, karena di sheet ada
-- beberapa ujian lama dengan ketua ≠ pembimbing (dilaporkan di laporan impor).

-- ---------- 4. Butir kosong pada data lama ----------
-- Data impor lama: butir bernilai 0 = butir yang tidak diisi (sistem lama melewatinya
-- saat menghitung rerata). Disimpan sebagai NULL dan diabaikan oleh rata-rata.
-- Penilaian baru lewat kirim_nilai tetap wajib mengisi SEMUA butir.
alter table sipintas.penilaian_item alter column skor drop not null;
