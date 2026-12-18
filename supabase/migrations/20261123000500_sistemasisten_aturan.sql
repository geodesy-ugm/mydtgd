-- =====================================================================
-- MyDTGD v2.0 — SISTEM ASISTEN: revisi aturan (23 Nov 2026, siang)
-- Jalankan SETELAH 20261123000400_sistemasisten.sql dan SEBELUM _impor_lokal/17_impor_sistemasisten.sql. Aman dijalankan ulang.
--
-- Keputusan Calvin:
--  1. Tolak otomatis: selama periode dibuka, keputusan di satu kelas tidak memengaruhi kelas lain (mahasiswa yang ditolak
--     di kelas A tetap menunggu di kelas B). Saat admin MENUTUP periode, semua pendaftar yang masih menunggu → ditolak.
--  2. Pendaftaran yang ditolak tidak menghabiskan jatah 2 MK (sudah begitu; tidak berubah).
--  3. Logbook asisten yang tanggalnya sudah lewat TIDAK bisa diubah maupun dihapus (sebelumnya: masih bisa diubah 7 hari).
--     Pengaturan batas_ubah_logbook dihapus. Admin tetap bisa menghapus logbook yang salah.
--  4. Logbook THL tetap tanpa larangan isi mundur. 5. Reviu tetap tidak tampil ke mahasiswa.
-- =====================================================================

create or replace function private.sa_tolak_otomatis(p_periode uuid, p_kode text default null)
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  -- Keputusan 23 Nov 2026 (revisi): saat periode pendaftaran ditutup, SEMUA pendaftar yang masih menunggu keputusan
  -- ditolak (kelas lain di MK yang sama tetap bisa menunggu selama periode masih dibuka). p_kode dipertahankan untuk
  -- kompatibilitas; bila diisi hanya MK itu yang diproses.
  update sistemasisten.pendaftaran d
  set status = 'ditolak', alasan = 'Otomatis: periode pendaftaran ditutup tanpa keputusan dosen pengampu.',
      diputuskan_at = now(), diputuskan_oleh = null
  from sistemasisten.kelas k
  where d.kelas_id = k.id and k.periode_id = p_periode and d.status = 'menunggu'
    and (p_kode is null or k.kode_mk = p_kode);
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function sistemasisten.putuskan(p_id uuid, p_status text, p_alasan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid;
  d    sistemasisten.pendaftaran;
  k    sistemasisten.kelas;
  pr   sistemasisten.periode;
  v_n  int := 0;
begin
  select * into d from sistemasisten.pendaftaran where id = p_id for update;
  if not found then raise exception 'Pendaftaran tidak ditemukan.'; end if;
  v_me := private.sa_cek_kelola_kelas(d.kelas_id, 'memutuskan pendaftar');
  if p_status not in ('diterima','ditolak','menunggu') then raise exception 'Status tidak dikenal.'; end if;
  select * into k from sistemasisten.kelas where id = d.kelas_id for update;
  select * into pr from sistemasisten.periode where id = k.periode_id;
  if not pr.aktif and not private.sa_admin() then
    raise exception 'Keputusan periode sebelumnya hanya bisa diubah admin.' using errcode = '42501';
  end if;
  if p_status = 'diterima' and d.status <> 'diterima'
     and (select count(*) from sistemasisten.pendaftaran x where x.kelas_id = k.id and x.status = 'diterima') >= k.kuota_asisten then
    raise exception 'Kuota asisten kelas ini (%) sudah terpenuhi. Naikkan kuota di Daftar MK bila memang perlu.', k.kuota_asisten;
  end if;
  if p_status = 'menunggu' and exists (select 1 from sistemasisten.logbook l where l.pendaftaran_id = d.id) then
    raise exception 'Asisten ini sudah mengisi logbook; keputusan tidak bisa dibatalkan.';
  end if;
  update sistemasisten.pendaftaran
  set status = p_status, alasan = case when p_status = 'ditolak' then private.sa_teks(p_alasan, 500) end,
      diputuskan_oleh = case when p_status = 'menunggu' then null else v_me end,
      diputuskan_at = case when p_status = 'menunggu' then null else now() end
  where id = p_id;
  return jsonb_build_object('status', p_status, 'ditolak_otomatis', v_n);
end $$;

create or replace function sistemasisten.simpan_logbook(p_id uuid, p_pendaftaran uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me   uuid := private.sa_cek_boleh();
  v_hari date := private.sa_hari_ini();
  d      sistemasisten.pendaftaran;
  l      sistemasisten.logbook;
  pr     sistemasisten.periode;
  v_id   uuid := p_id;
  v_tgl  date;
  v_jm   time; v_js time;
  v_link text;
begin
  if v_id is not null then
    select * into l from sistemasisten.logbook where id = v_id for update;
    if not found then raise exception 'Logbook tidak ditemukan.'; end if;
    select * into d from sistemasisten.pendaftaran where id = l.pendaftaran_id;
  else
    select * into d from sistemasisten.pendaftaran where id = p_pendaftaran;
  end if;
  if d.id is null or d.orang_id <> v_me then raise exception 'Logbook hanya bisa diisi oleh asisten yang bersangkutan.' using errcode = '42501'; end if;
  if d.status <> 'diterima' then raise exception 'Logbook hanya untuk asisten yang sudah diterima.'; end if;
  select p.* into pr from sistemasisten.periode p join sistemasisten.kelas k on k.periode_id = p.id where k.id = d.kelas_id;
  if not pr.aktif then raise exception 'Logbook periode % sudah ditutup (hanya bisa dilihat).', pr.nama; end if;

  begin v_tgl := (p ->> 'tanggal')::date; exception when others then v_tgl := null; end;
  if v_tgl is null then raise exception 'Tanggal wajib diisi.'; end if;
  if v_id is null then
    if v_tgl < v_hari then
      raise exception 'Logbook tidak bisa dibuat untuk tanggal yang sudah lewat (%). Isi logbook di hari pertemuan (hari ini) atau untuk jadwal ke depan.',
        to_char(v_tgl, 'DD-MM-YYYY') using hint = 'backdate';
    end if;
  else
    if l.tanggal < v_hari then
      raise exception 'Logbook tanggal % sudah lewat dan tidak bisa diubah lagi.', to_char(l.tanggal, 'DD-MM-YYYY') using hint = 'backdate';
    end if;
    if v_tgl <> l.tanggal and v_tgl < v_hari then
      raise exception 'Tanggal logbook tidak bisa dipindah ke tanggal yang sudah lewat.' using hint = 'backdate';
    end if;
  end if;
  if v_tgl > v_hari + 180 then raise exception 'Tanggal terlalu jauh ke depan.'; end if;
  begin
    v_jm := nullif(p ->> 'jam_mulai', '')::time; v_js := nullif(p ->> 'jam_selesai', '')::time;
  exception when others then raise exception 'Format jam tidak valid (HH:MM).';
  end;
  if v_jm is null or v_js is null or v_js <= v_jm then raise exception 'Jam mulai & selesai wajib diisi, jam selesai setelah jam mulai.'; end if;
  if private.sa_teks(p ->> 'materi', 3000) is null then raise exception 'Materi/aktivitas wajib diisi.'; end if;
  v_link := private.sa_url(p ->> 'link_dokumentasi', 'Link dokumentasi');
  if v_link is null or v_link !~* '^https://(drive|docs)\.google\.com/' then
    raise exception 'Link dokumentasi wajib berupa tautan Google Drive (https://drive.google.com/…).';
  end if;
  begin
    if v_id is null then
      insert into sistemasisten.logbook (pendaftaran_id, tanggal, minggu_ke, jam_mulai, jam_selesai, materi, jenis, jumlah_hadir, link_dokumentasi)
      values (d.id, v_tgl, coalesce(nullif(p ->> 'minggu_ke', '')::smallint, ceil(extract(day from v_tgl) / 7.0)::smallint), v_jm, v_js, private.sa_teks(p ->> 'materi', 3000),
              coalesce(nullif(p ->> 'jenis', ''), 'Praktikum'), nullif(p ->> 'jumlah_hadir', '')::smallint, v_link)
      returning id into v_id;
    else
      update sistemasisten.logbook set tanggal = v_tgl, minggu_ke = nullif(p ->> 'minggu_ke', '')::smallint, jam_mulai = v_jm, jam_selesai = v_js,
        materi = private.sa_teks(p ->> 'materi', 3000), jenis = coalesce(nullif(p ->> 'jenis', ''), jenis),
        jumlah_hadir = nullif(p ->> 'jumlah_hadir', '')::smallint, link_dokumentasi = v_link
      where id = v_id;
    end if;
  exception when check_violation then raise exception 'Isian logbook tidak valid (minggu ke 1–6, jenis Praktikum/Tutor, jumlah hadir 0–1000).';
  end;
  return v_id;
end $$;

create or replace function sistemasisten.hapus_logbook(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); v_owner uuid; v_aktif boolean; v_tgl date;
begin
  select d.orang_id, p.aktif, l.tanggal into v_owner, v_aktif, v_tgl
  from sistemasisten.logbook l join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id
  join sistemasisten.kelas k on k.id = d.kelas_id join sistemasisten.periode p on p.id = k.periode_id where l.id = p_id;
  if v_owner is null then raise exception 'Logbook tidak ditemukan.'; end if;
  if private.sa_admin() then
    delete from sistemasisten.logbook where id = p_id;
    return;
  end if;
  if v_owner <> v_me or not v_aktif then
    raise exception 'Hanya asisten yang bersangkutan (periode aktif) atau admin yang dapat menghapus logbook.' using errcode = '42501';
  end if;
  if v_tgl < private.sa_hari_ini() then
    raise exception 'Logbook tanggal % sudah lewat dan tidak bisa dihapus.', to_char(v_tgl, 'DD-MM-YYYY');
  end if;
  delete from sistemasisten.logbook where id = p_id;
end $$;

alter table sistemasisten.pengaturan drop column if exists batas_ubah_logbook;

create or replace function sistemasisten.referensi()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g sistemasisten.pengaturan;
begin
  perform private.sa_cek_boleh();
  select * into g from sistemasisten.pengaturan where id;
  return jsonb_build_object(
    'periode', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nama', p.nama, 'aktif', p.aktif, 'pendaftaran', p.pendaftaran,
                                  'dibuka_at', p.dibuka_at, 'ditutup_at', p.ditutup_at) order by p.urutan desc) from sistemasisten.periode p), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'nama_pendek', o.nama)
                                order by o.nama)
                       from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and d.status in ('Aktif','')), '[]'),
    'mata_kuliah', coalesce((select jsonb_agg(jsonb_build_object('kode', mk.kode, 'nama', mk.nama, 'sks', mk.sks, 'semester', mk.semester) order by mk.kode)
                             from sistemasisten.mata_kuliah mk), '[]'),
    'pengaturan', jsonb_build_object('maks_mk', g.maks_mk, 'grup_wa_url', g.grup_wa_url,
                                     'ketentuan_url', g.ketentuan_url, 'target_media_bulan', g.target_media_bulan,
                                     'target_media_tahun', g.target_media_tahun, 'updated_at', g.updated_at));
end $$;

create or replace function sistemasisten.simpan_pengaturan(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v sistemasisten.pengaturan; v_me uuid := private.sa_cek_admin('mengubah pengaturan');
begin
  begin
    update sistemasisten.pengaturan set
      maks_mk = coalesce(nullif(p ->> 'maks_mk', '')::smallint, maks_mk),
      grup_wa_url = case when p ? 'grup_wa_url' then private.sa_url(p ->> 'grup_wa_url', 'Tautan grup WhatsApp') else grup_wa_url end,
      ketentuan_url = case when p ? 'ketentuan_url' then private.sa_url(p ->> 'ketentuan_url', 'Tautan ketentuan asisten') else ketentuan_url end,
      target_media_bulan = coalesce(nullif(p ->> 'target_media_bulan', '')::smallint, target_media_bulan),
      target_media_tahun = coalesce(nullif(p ->> 'target_media_tahun', '')::smallint, target_media_tahun),
      diubah_oleh = v_me, updated_at = now()
    where id returning * into v;
  exception when check_violation then
    raise exception 'Pengaturan tidak valid (maks. MK 1–5, tautan https://).';
  end;
  return to_jsonb(v);
end $$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sa\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function sistemasisten.putuskan(uuid, text, text), sistemasisten.simpan_logbook(uuid, uuid, jsonb),
  sistemasisten.hapus_logbook(uuid), sistemasisten.referensi(), sistemasisten.simpan_pengaturan(jsonb) to authenticated;

notify pgrst, 'reload schema';
