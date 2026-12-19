-- =====================================================================
-- 20261219000100_perbaikan_akses_null.sql - MyDTGD (19 Des 2026)
-- Menutup celah kontrol akses akibat logika NULL (temuan uji penetrasi 19 Des, audit-mydtgd-2026-12-18.md A & B):
--  A. 21 fungsi hub/bimbingan SIPINTAS memeriksa pemilik dengan `x <> private.orang_saya()`.
--     Untuk akun Google yang tidak terdaftar / sudah nonaktif / tamu kedaluwarsa, orang_saya() = NULL,
--     sehingga perbandingan bernilai NULL dan pengecekan terlewati (contoh: siapa pun bisa menghapus
--     pengajuan/logbook KP, pengajuan/bimbingan/tema PRGG bila tahu UUID-nya).
--     Perbaikan: guard di awal fungsi -> tolak 42501 bila orang_saya() NULL.
--  B. siporto.simpan_narasi / simpan_porto dan sistemasisten.media_hapus membandingkan pembuat dengan
--     `=`; data hasil impor punya pembuat NULL -> dosen mana pun bisa menimpa narasi 303 portofolio impor.
--     Perbaikan: coalesce(... , false). Pola sama dirapikan di sirisma.simpan_artikel / hapus_artikel
--     (pemilik_id boleh NULL; saat ini belum ada data yang rentan).
-- Isi fungsi lain tidak berubah (dibangkitkan dari definisi terkini setelah migrasi 20261218000300).
-- Aman dijalankan ulang (create or replace). Jalankan SETELAH semua migrasi sebelumnya (termasuk 20261218000300).
-- Uji: supabase/tests/30_uji_akses_null.sql (44 pemeriksaan; gagal pada DB tanpa migrasi ini).
-- Fungsi: bimbingan_tanggapan_hapus, bimbingan_tanggapi, kp_daftar_ajukan, kp_daftar_berangkat, kp_daftar_hapus, kp_daftar_putus_keluar, kp_daftar_selesai, kp_daftar_simpan, kp_daftar_undang, kp_logbook_hapus, kp_logbook_simpan, prgg_bimbingan_hapus, prgg_bimbingan_simpan, prgg_daftar_ajukan, prgg_daftar_hapus, prgg_daftar_putus_keluar, prgg_daftar_simpan, prgg_daftar_tautan, prgg_daftar_undang, prgg_tema_hapus, prgg_tema_simpan, siporto.simpan_narasi, siporto.simpan_porto, sistemasisten.media_hapus, sirisma.simpan_artikel, sirisma.hapus_artikel
-- =====================================================================
CREATE OR REPLACE FUNCTION sipintas.bimbingan_tanggapan_hapus(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c record; v_ta uuid;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select c0.*, b.tugas_akhir_id into c from sipintas.ta_bimbingan_catatan c0 join sipintas.ta_bimbingan b on b.id = c0.bimbingan_id where c0.id = p_id;
  if not found then raise exception 'Tanggapan tidak ditemukan.' using errcode = 'P0002'; end if;
  if c.dosen_id <> private.orang_saya() then raise exception 'Hanya penulis tanggapan yang dapat menghapusnya.' using errcode = '42501'; end if;
  v_ta := c.tugas_akhir_id;
  delete from sipintas.ta_bimbingan_catatan where id = p_id;
  return sipintas.bimbingan_log(v_ta);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.bimbingan_tanggapi(p_bimbingan uuid, p_isi text, p_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b record; c record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into b from sipintas.ta_bimbingan where id = p_bimbingan;
  if not found then raise exception 'Catatan bimbingan tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.bimbingan_pembimbing(b.tugas_akhir_id) then
    raise exception 'Hanya dosen pembimbing skripsi ini yang dapat memberi tanggapan.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_isi, '')), '') is null then raise exception 'Tanggapan tidak boleh kosong.' using errcode = '22023'; end if;
  if char_length(p_isi) > 4000 then raise exception 'Tanggapan maksimal 4000 karakter.' using errcode = '22023'; end if;
  if p_id is null then
    insert into sipintas.ta_bimbingan_catatan (bimbingan_id, dosen_id, isi) values (p_bimbingan, private.orang_saya(), btrim(p_isi));
  else
    select * into c from sipintas.ta_bimbingan_catatan where id = p_id and bimbingan_id = p_bimbingan;
    if not found or c.dosen_id <> private.orang_saya() then
      raise exception 'Hanya penulis tanggapan yang dapat mengubahnya.' using errcode = '42501';
    end if;
    update sipintas.ta_bimbingan_catatan set isi = btrim(p_isi) where id = p_id;
  end if;
  return sipintas.bimbingan_log(b.tugas_akhir_id);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_ajukan(p_daftar uuid, p_ajukan boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_kurang text[] := '{}';
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not p_ajukan then
    if d.status <> 'diajukan' then raise exception 'Hanya pengajuan berstatus "diajukan" yang dapat ditarik.' using errcode = '55000'; end if;
    update sipintas.kp_daftar set status = 'draf', diajukan_at = null where id = p_daftar;
    return private.kp_daftar_json(p_daftar);
  end if;
  if d.status not in ('draf','revisi') then raise exception 'Pengajuan sudah dikirim.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status = 'diundang') then
    v_kurang := array_append(v_kurang, 'semua anggota yang diundang harus menerima/menolak (atau batalkan undangannya)');
  end if;
  if d.instansi is null then v_kurang := array_append(v_kurang, 'instansi'); end if;
  if d.tanggal_mulai is null or d.tanggal_selesai is null then v_kurang := array_append(v_kurang, 'tanggal mulai & selesai'); end if;
  if d.calon_pembimbing_id is null then v_kurang := array_append(v_kurang, 'calon dosen pembimbing'); end if;
  if d.link_proposal is null then v_kurang := array_append(v_kurang, 'tautan proposal'); end if;
  if array_length(v_kurang, 1) > 0 then
    raise exception 'Belum bisa diajukan, lengkapi: %.', array_to_string(v_kurang, '; ') using errcode = '22023';
  end if;
  update sipintas.kp_daftar set status = 'diajukan', diajukan_at = now() where id = p_daftar;
  return private.kp_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_berangkat(p_daftar uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status <> 'disetujui' then raise exception 'Siap berangkat hanya setelah pengajuan disetujui.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status in ('diundang','minta_keluar')) then
    raise exception 'Masih ada undangan atau pengajuan keluar yang belum diselesaikan.' using errcode = '55000';
  end if;
  delete from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status = 'ditolak';
  update sipintas.kp_daftar set status = 'berangkat', berangkat_at = now(), kunci_anggota = true where id = p_daftar;
  perform private.kp_daftar_sinkron(p_daftar);
  return private.kp_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_hapus(p_daftar uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status not in ('draf','diajukan','revisi','ditolak') then
    raise exception 'Pengajuan yang sudah disetujui tidak dapat dihapus; hubungi admin KP.' using errcode = '55000';
  end if;
  delete from sipintas.kp_daftar where id = p_daftar;
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_putus_keluar(p_daftar uuid, p_mahasiswa uuid, p_setuju boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status = 'minta_keluar') then
    raise exception 'Tidak ada pengajuan keluar dari mahasiswa ini.' using errcode = 'P0002';
  end if;
  if p_setuju then
    if d.kelompok_id is not null and private.kp_anggota_bernilai(d.kelompok_id, p_mahasiswa) then
      raise exception 'Mahasiswa ini sudah punya nilai di penilaian KP; hubungi admin KP.' using errcode = '23503';
    end if;
    delete from sipintas.kp_logbook where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and diperiksa_at is null;
    delete from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
    if d.kelompok_id is not null then perform private.kp_daftar_sinkron(p_daftar); end if;
  else
    update sipintas.kp_daftar_anggota set status = 'diterima' where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
  end if;
  return private.kp_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_selesai(p_daftar uuid, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_lap text := private.kp_tautan(p_data, 'link_laporan'); v_pos text := private.kp_tautan(p_data, 'link_poster');
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status not in ('berangkat','selesai') then raise exception 'Laporan akhir dikirim setelah siap berangkat.' using errcode = '55000'; end if;
  if v_lap is null or v_pos is null then raise exception 'Tautan laporan akhir dan poster wajib diisi.' using errcode = '22023'; end if;
  update sipintas.kp_daftar set link_laporan = v_lap, link_poster = v_pos, status = 'selesai', selesai_at = coalesce(selesai_at, now())
   where id = p_daftar;
  if d.kelompok_id is not null then
    update sipintas.kp_kelompok set link_laporan = v_lap, link_poster = v_pos where id = d.kelompok_id;
  end if;
  return private.kp_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_simpan(p_daftar uuid, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_k text; v_mulai date; v_selesai date; v_calon uuid; v_lat numeric; v_lng numeric;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengubah data pengajuan.' using errcode = '42501'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if d.status in ('selesai','ditolak') then raise exception 'Pengajuan sudah ditutup.' using errcode = '55000'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('instansi','alamat_instansi','kontak_instansi','lat','lng','tanggal_mulai','tanggal_selesai','judul',
                   'calon_pembimbing_id','link_proposal','link_surat') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_k using errcode = '22023';
    end if;
    if d.status = 'berangkat' and v_k not in ('link_proposal','link_surat') then
      raise exception 'Sudah siap berangkat: lokasi, tanggal, dan data KP terkunci. Hubungi admin KP bila perlu perubahan.' using errcode = '55000';
    end if;
    if d.status = 'disetujui' and v_k = 'calon_pembimbing_id' then
      raise exception 'Dosen pembimbing sudah ditetapkan admin.' using errcode = '55000';
    end if;
  end loop;
  begin
    v_mulai   := case when p_data ? 'tanggal_mulai'   then nullif(p_data ->> 'tanggal_mulai', '')::date   else d.tanggal_mulai end;
    v_selesai := case when p_data ? 'tanggal_selesai' then nullif(p_data ->> 'tanggal_selesai', '')::date else d.tanggal_selesai end;
  exception when others then raise exception 'Format tanggal tidak valid (gunakan YYYY-MM-DD).' using errcode = '22023';
  end;
  if v_mulai is not null and v_selesai is not null and v_selesai < v_mulai then
    raise exception 'Tanggal selesai tidak boleh sebelum tanggal mulai.' using errcode = '22023';
  end if;
  v_calon := case when p_data ? 'calon_pembimbing_id' then nullif(p_data ->> 'calon_pembimbing_id', '')::uuid else d.calon_pembimbing_id end;
  if v_calon is not null and v_calon is distinct from d.calon_pembimbing_id
     and not exists (select 1 from core.dosen where orang_id = v_calon and status in ('Aktif','')) then
    raise exception 'Calon pembimbing harus dosen aktif.' using errcode = '22023';
  end if;
  begin
    v_lat := case when p_data ? 'lat' then nullif(p_data ->> 'lat', '')::numeric else d.lat end;
    v_lng := case when p_data ? 'lng' then nullif(p_data ->> 'lng', '')::numeric else d.lng end;
  exception when others then raise exception 'Koordinat tidak valid.' using errcode = '22023';
  end;
  if (v_lat is null) <> (v_lng is null) or v_lat not between -90 and 90 or v_lng not between -180 and 180 then
    raise exception 'Koordinat tidak valid.' using errcode = '22023';
  end if;
  update sipintas.kp_daftar set
    instansi        = case when p_data ? 'instansi'        then private.kp_teks(p_data, 'instansi', 300)        else instansi end,
    alamat_instansi = case when p_data ? 'alamat_instansi' then private.kp_teks(p_data, 'alamat_instansi', 500) else alamat_instansi end,
    kontak_instansi = case when p_data ? 'kontak_instansi' then private.kp_teks(p_data, 'kontak_instansi', 300) else kontak_instansi end,
    judul           = case when p_data ? 'judul'           then private.kp_teks(p_data, 'judul', 500)           else judul end,
    link_proposal   = case when p_data ? 'link_proposal'   then private.kp_tautan(p_data, 'link_proposal')      else link_proposal end,
    link_surat      = case when p_data ? 'link_surat'      then private.kp_tautan(p_data, 'link_surat')         else link_surat end,
    tanggal_mulai = v_mulai, tanggal_selesai = v_selesai, calon_pembimbing_id = v_calon,
    lat = round(v_lat, 6), lng = round(v_lng, 6)
  where id = p_daftar;
  if d.kelompok_id is not null then perform private.kp_daftar_sinkron(p_daftar); end if;
  return private.kp_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_daftar_undang(p_daftar uuid, p_nim text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_nim text := upper(regexp_replace(coalesce(p_nim, ''), '\s', '', 'g')); v_mhs uuid; v_n int; v_ada record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengundang anggota.' using errcode = '42501'; end if;
  if d.status in ('berangkat','selesai','ditolak') then raise exception 'Anggota tidak dapat diubah pada tahap ini; hubungi admin KP.' using errcode = '55000'; end if;
  if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then raise exception 'NIM "%" tidak sesuai format 23/521212/TK/57490.', p_nim using errcode = '22023'; end if;
  select m.orang_id into v_mhs from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.nim = v_nim and o.aktif;
  if v_mhs is null then raise exception 'NIM % belum terdaftar di MyDTGD. Pastikan NIM benar atau hubungi admin departemen.', v_nim using errcode = 'P0002'; end if;
  select * into v_ada from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_mhs;
  if found and v_ada.status <> 'ditolak' then raise exception '% sudah ada di daftar anggota.', v_nim using errcode = '23505'; end if;
  select count(*) into v_n from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status in ('diundang','diterima','minta_keluar');
  if v_n >= 4 then raise exception 'Maksimal 4 anggota per kelompok (termasuk ketua).' using errcode = '22023'; end if;
  if private.kp_daftar_aktif(v_mhs) is not null then
    raise exception '% sudah tergabung dalam pengajuan KP lain.', v_nim using errcode = '23505';
  end if;
  if v_ada.id is not null then
    update sipintas.kp_daftar_anggota set status = 'diundang', diundang_at = now(), direspons_at = null where id = v_ada.id;
  else
    insert into sipintas.kp_daftar_anggota (daftar_id, mahasiswa_id, urutan)
    values (p_daftar, v_mhs, (select coalesce(max(urutan), 0) + 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar));
  end if;
  return private.kp_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_logbook_hapus(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into l from sipintas.kp_logbook where id = p_id;
  if not found or l.mahasiswa_id <> private.orang_saya() then raise exception 'Hanya penulis yang dapat menghapus entri logbook.' using errcode = '42501'; end if;
  if l.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat dihapus.' using errcode = '55000'; end if;
  delete from sipintas.kp_logbook where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION sipintas.kp_logbook_simpan(p_daftar uuid, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_me uuid := private.orang_saya(); d record; v_id uuid; v_minggu int; v_tgl date; v_lama record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.kp_daftar where id = p_daftar;
  if not found or not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status in ('diterima','minta_keluar')) then
    raise exception 'Hanya anggota kelompok yang dapat mengisi logbook.' using errcode = '42501';
  end if;
  if d.status not in ('disetujui','berangkat') then
    raise exception 'Logbook diisi setelah pengajuan disetujui dan sebelum KP dinyatakan selesai.' using errcode = '55000';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  begin
    v_minggu := (p_data ->> 'minggu_ke')::int;
    v_tgl := nullif(p_data ->> 'tanggal', '')::date;
  exception when others then raise exception 'Minggu ke- atau tanggal tidak valid.' using errcode = '22023';
  end;
  if v_minggu is null or v_minggu not between 1 and 52 then raise exception 'Minggu ke- harus 1-52.' using errcode = '22023'; end if;
  if nullif(btrim(coalesce(p_data ->> 'kegiatan', '')), '') is null then raise exception 'Uraian kegiatan wajib diisi.' using errcode = '22023'; end if;
  if char_length(p_data ->> 'kegiatan') > 4000 then raise exception 'Uraian kegiatan maksimal 4000 karakter.' using errcode = '22023'; end if;
  v_id := nullif(p_data ->> 'id', '')::uuid;
  if v_id is null then
    select id into v_id from sipintas.kp_logbook where daftar_id = p_daftar and mahasiswa_id = v_me and minggu_ke = v_minggu;
    if v_id is not null then raise exception 'Logbook minggu ke-% sudah ada; ubah entri yang ada.', v_minggu using errcode = '23505'; end if;
    insert into sipintas.kp_logbook (daftar_id, mahasiswa_id, minggu_ke, tanggal, kegiatan, link)
    values (p_daftar, v_me, v_minggu, v_tgl, btrim(p_data ->> 'kegiatan'), private.kp_tautan(p_data, 'link')) returning id into v_id;
  else
    select * into v_lama from sipintas.kp_logbook where id = v_id and daftar_id = p_daftar;
    if not found or v_lama.mahasiswa_id <> v_me then raise exception 'Hanya penulis yang dapat mengubah entri logbook.' using errcode = '42501'; end if;
    if v_lama.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat diubah.' using errcode = '55000'; end if;
    if exists (select 1 from sipintas.kp_logbook where daftar_id = p_daftar and mahasiswa_id = v_me and minggu_ke = v_minggu and id <> v_id) then
      raise exception 'Logbook minggu ke-% sudah ada.', v_minggu using errcode = '23505';
    end if;
    update sipintas.kp_logbook set minggu_ke = v_minggu, tanggal = v_tgl, kegiatan = btrim(p_data ->> 'kegiatan'),
           link = private.kp_tautan(p_data, 'link') where id = v_id;
  end if;
  return sipintas.kp_logbook_daftar(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_bimbingan_hapus(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into b from sipintas.prgg_bimbingan where id = p_id;
  if not found or b.mahasiswa_id <> private.orang_saya() then raise exception 'Hanya pencatat yang dapat menghapus entri ini.' using errcode = '42501'; end if;
  if b.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat dihapus.' using errcode = '55000'; end if;
  delete from sipintas.prgg_bimbingan where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_bimbingan_simpan(p_daftar uuid, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_me uuid := private.orang_saya(); d record; v_id uuid; v_tgl date; v_mk int; v_lama record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if not found or not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status in ('diterima','minta_keluar')) then
    raise exception 'Hanya anggota kelompok yang dapat mengisi log bimbingan.' using errcode = '42501';
  end if;
  if d.status <> 'disetujui' then raise exception 'Log bimbingan diisi setelah kelompok disetujui.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  begin
    v_tgl := nullif(p_data ->> 'tanggal', '')::date;
    v_mk := nullif(p_data ->> 'mk_id', '')::int;
  exception when others then raise exception 'Tanggal atau mata kuliah tidak valid.' using errcode = '22023';
  end;
  if v_tgl is null then raise exception 'Tanggal bimbingan wajib diisi.' using errcode = '22023'; end if;
  if v_mk is not null and not exists (select 1 from sipintas.prgg_mk where id = v_mk and periode_id = d.periode_id) then
    raise exception 'Mata kuliah tidak termasuk periode kelompok ini.' using errcode = '22023';
  end if;
  if nullif(btrim(coalesce(p_data ->> 'topik', '')), '') is null then raise exception 'Topik/hasil bimbingan wajib diisi.' using errcode = '22023'; end if;
  if char_length(p_data ->> 'topik') > 4000 then raise exception 'Topik/hasil bimbingan maksimal 4000 karakter.' using errcode = '22023'; end if;
  v_id := nullif(p_data ->> 'id', '')::uuid;
  if v_id is null then
    insert into sipintas.prgg_bimbingan (daftar_id, mahasiswa_id, mk_id, tanggal, topik, link)
    values (p_daftar, v_me, v_mk, v_tgl, btrim(p_data ->> 'topik'), private.prgg_url(p_data, 'link'));
  else
    select * into v_lama from sipintas.prgg_bimbingan where id = v_id and daftar_id = p_daftar;
    if not found or v_lama.mahasiswa_id <> v_me then raise exception 'Hanya pencatat yang dapat mengubah entri ini.' using errcode = '42501'; end if;
    if v_lama.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat diubah.' using errcode = '55000'; end if;
    update sipintas.prgg_bimbingan set mk_id = v_mk, tanggal = v_tgl, topik = btrim(p_data ->> 'topik'), link = private.prgg_url(p_data, 'link')
     where id = v_id;
  end if;
  return sipintas.prgg_bimbingan_daftar(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_daftar_ajukan(p_daftar uuid, p_ajukan boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_kurang text[] := '{}'; v_n int; at record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not p_ajukan then
    if d.status <> 'diajukan' then raise exception 'Hanya pengajuan berstatus "diajukan" yang dapat ditarik.' using errcode = '55000'; end if;
    update sipintas.prgg_daftar set status = 'draf', diajukan_at = null where id = p_daftar;
    return private.prgg_daftar_json(p_daftar);
  end if;
  if d.status not in ('draf','revisi') then raise exception 'Pengajuan sudah dikirim.' using errcode = '55000'; end if;
  select * into at from sipintas.prgg_daftar_atur where periode_id = d.periode_id;
  if not coalesce(at.tahap1_buka, false) then raise exception 'Pengajuan kelompok mandiri (Tahap I) sedang tidak dibuka.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status = 'diundang') then
    v_kurang := array_append(v_kurang, 'semua anggota yang diundang harus menerima/menolak (atau batalkan undangannya)');
  end if;
  select count(*) into v_n from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status in ('diterima','minta_keluar');
  if v_n < coalesce(at.anggota_min, 3) then
    v_kurang := array_append(v_kurang, format('minimal %s anggota bergabung (sekarang %s)', coalesce(at.anggota_min, 3), v_n));
  end if;
  if d.judul is null then v_kurang := array_append(v_kurang, 'tema/judul PRGG'); end if;
  if d.calon_pembimbing_id is null then v_kurang := array_append(v_kurang, 'calon dosen pembimbing'); end if;
  if array_length(v_kurang, 1) > 0 then
    raise exception 'Belum bisa diajukan, lengkapi: %.', array_to_string(v_kurang, '; ') using errcode = '22023';
  end if;
  update sipintas.prgg_daftar set status = 'diajukan', diajukan_at = now() where id = p_daftar;
  return private.prgg_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_daftar_hapus(p_daftar uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status = 'disetujui' then raise exception 'Kelompok yang sudah disetujui tidak dapat dihapus; hubungi admin PRGG.' using errcode = '55000'; end if;
  delete from sipintas.prgg_daftar where id = p_daftar;
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_daftar_putus_keluar(p_daftar uuid, p_mahasiswa uuid, p_setuju boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status = 'minta_keluar') then
    raise exception 'Tidak ada pengajuan keluar dari mahasiswa ini.' using errcode = 'P0002';
  end if;
  if p_setuju then
    if d.kelompok_id is not null and private.prgg_bernilai(d.kelompok_id, p_mahasiswa) then
      raise exception 'Mahasiswa ini sudah punya nilai PRGG; hubungi admin PRGG.' using errcode = '23503';
    end if;
    delete from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
    if d.kelompok_id is not null then perform private.prgg_daftar_sinkron(p_daftar); end if;
  else
    update sipintas.prgg_daftar_anggota set status = 'diterima' where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
  end if;
  return private.prgg_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_daftar_simpan(p_daftar uuid, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_k text; v_calon uuid;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengubah pengajuan.' using errcode = '42501'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if d.status not in ('draf','diajukan','revisi') then
    raise exception 'Pengajuan sudah diputus. Judul kelompok selanjutnya diubah oleh dosen pembimbing/admin PRGG.' using errcode = '55000';
  end if;
  if d.sumber = 'tema' then raise exception 'Kelompok dari tema dosen tidak mengubah tema di sini.' using errcode = '55000'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('judul','deskripsi','calon_pembimbing_id') then raise exception 'Kolom "%" tidak dapat diubah.', v_k using errcode = '22023'; end if;
  end loop;
  begin
    v_calon := case when p_data ? 'calon_pembimbing_id' then nullif(p_data ->> 'calon_pembimbing_id', '')::uuid else d.calon_pembimbing_id end;
  exception when others then raise exception 'Calon pembimbing tidak valid.' using errcode = '22023';
  end;
  if v_calon is not null and v_calon is distinct from d.calon_pembimbing_id
     and not exists (select 1 from core.dosen where orang_id = v_calon and status in ('Aktif','')) then
    raise exception 'Calon pembimbing harus dosen aktif.' using errcode = '22023';
  end if;
  update sipintas.prgg_daftar set
    judul     = case when p_data ? 'judul'     then private.prgg_teks(p_data, 'judul', 500)      else judul end,
    deskripsi = case when p_data ? 'deskripsi' then private.prgg_teks(p_data, 'deskripsi', 3000) else deskripsi end,
    calon_pembimbing_id = v_calon
  where id = p_daftar;
  return private.prgg_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_daftar_tautan(p_daftar uuid, p_mk_id integer, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_k text; v_v text;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang mengirim tautan dokumen.' using errcode = '42501'; end if;
  if d.status <> 'disetujui' or d.kelompok_id is null then raise exception 'Tautan dokumen diisi setelah kelompok disetujui.' using errcode = '55000'; end if;
  if not exists (select 1 from sipintas.prgg_mk where id = p_mk_id and periode_id = d.periode_id) then
    raise exception 'Mata kuliah tidak termasuk periode kelompok ini.' using errcode = '22023';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  insert into sipintas.prgg_tautan (kelompok_id, mk_id, periode_id) values (d.kelompok_id, p_mk_id, d.periode_id)
  on conflict (kelompok_id, mk_id) do nothing;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('link_proposal','link_lap_pendahuluan','link_lap_antara','link_lap_akhir','link_poster','link_produk') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_k using errcode = '22023';
    end if;
    v_v := private.prgg_url(p_data, v_k);
    execute format('update sipintas.prgg_tautan set %I = $1 where kelompok_id = $2 and mk_id = $3 and %I is distinct from $1', v_k, v_k)
      using v_v, d.kelompok_id, p_mk_id;
  end loop;
  delete from sipintas.prgg_tautan t where t.kelompok_id = d.kelompok_id and t.mk_id = p_mk_id
    and coalesce(t.link_proposal, t.link_lap_pendahuluan, t.link_lap_antara, t.link_lap_akhir, t.link_poster, t.link_produk) is null;
  return private.prgg_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_daftar_undang(p_daftar uuid, p_nim text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; v_nim text := upper(regexp_replace(coalesce(p_nim, ''), '\s', '', 'g')); v_mhs uuid; v_n int; v_ada record;
        v_maks int; v_no int;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengundang anggota.' using errcode = '42501'; end if;
  if d.status = 'ditolak' then raise exception 'Pengajuan sudah ditolak.' using errcode = '55000'; end if;
  if d.status = 'disetujui' and d.kunci_anggota then
    raise exception 'Kelompok sudah disetujui: buka kunci anggota dulu untuk menambah anggota.' using errcode = '55000';
  end if;
  if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then raise exception 'NIM "%" tidak sesuai format 22/498460/TK/54677.', p_nim using errcode = '22023'; end if;
  select m.orang_id into v_mhs from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.nim = v_nim and o.aktif;
  if v_mhs is null then raise exception 'NIM % belum terdaftar di MyDTGD. Pastikan NIM benar atau hubungi admin departemen.', v_nim using errcode = 'P0002'; end if;
  select * into v_ada from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_mhs;
  if found and v_ada.status <> 'ditolak' then raise exception '% sudah ada di daftar anggota.', v_nim using errcode = '23505'; end if;
  v_maks := coalesce((select anggota_maks from sipintas.prgg_daftar_atur where periode_id = d.periode_id), 5);
  select count(*) into v_n from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status in ('diundang','diterima','minta_keluar');
  if v_n >= v_maks then raise exception 'Maksimal % anggota per kelompok (termasuk ketua).', v_maks using errcode = '22023'; end if;
  if private.prgg_daftar_aktif(v_mhs, d.periode_id) is not null then
    raise exception '% sudah tergabung dalam kelompok PRGG lain.', v_nim using errcode = '23505';
  end if;
  v_no := private.prgg_sudah_berkelompok(v_mhs, d.periode_id, d.kelompok_id);
  if v_no is not null then raise exception '% sudah tercatat di kelompok PRGG % periode ini.', v_nim, v_no using errcode = '23505'; end if;
  if v_ada.id is not null then
    update sipintas.prgg_daftar_anggota set status = 'diundang', diundang_at = now(), direspons_at = null where id = v_ada.id;
  else
    insert into sipintas.prgg_daftar_anggota (daftar_id, mahasiswa_id, urutan)
    values (p_daftar, v_mhs, (select coalesce(max(urutan), 0) + 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar));
  end if;
  return private.prgg_daftar_json(p_daftar);
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_tema_hapus(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t record;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  select * into t from sipintas.prgg_tema where id = p_id for update;
  if not found then raise exception 'Tema tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.prgg_daftar_admin() then
    if t.dosen_id <> private.orang_saya() then raise exception 'Hanya pengusul tema atau admin.' using errcode = '42501'; end if;
    if not coalesce((select tema_buka from sipintas.prgg_daftar_atur where periode_id = t.periode_id), false) then
      raise exception 'Pemasangan tema PRGG sedang tidak dibuka.' using errcode = '55000';
    end if;
    if exists (select 1 from sipintas.prgg_bid where tema_id = p_id) then
      raise exception 'Tema ini sudah dipilih mahasiswa; nonaktifkan saja (atau minta admin menghapusnya).' using errcode = '55000';
    end if;
  end if;
  if exists (select 1 from sipintas.prgg_daftar d where d.tema_id = p_id and d.status = 'disetujui') then
    raise exception 'Kelompok untuk tema ini sudah ditetapkan; batalkan penetapan dulu.' using errcode = '55000';
  end if;
  delete from sipintas.prgg_tema where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION sipintas.prgg_tema_simpan(p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_me uuid := private.orang_saya(); v_admin boolean := private.prgg_daftar_admin(); v_id uuid; t sipintas.prgg_tema; v_per uuid;
        v_dosen uuid; v_kuota int; v_judul text; v_maks int; v_k text;
begin
  -- 19 Des 2026: akun tak terdaftar/nonaktif (orang_saya() NULL) membuat cek pemilik bernilai NULL dan terlewati
  if private.orang_saya() is null then
    raise exception 'Akun Anda tidak terdaftar atau sudah tidak aktif di MyDTGD.' using errcode = '42501';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('id','periode_id','dosen_id','judul','deskripsi','kbk','kuota','aktif') then
      raise exception 'Kolom "%" tidak dikenal.', v_k using errcode = '22023';
    end if;
  end loop;
  v_id := nullif(p_data ->> 'id', '')::uuid;
  if v_id is not null then
    select * into t from sipintas.prgg_tema where id = v_id for update;
    if not found then raise exception 'Tema tidak ditemukan.' using errcode = 'P0002'; end if;
    v_per := t.periode_id;
    if not v_admin and t.dosen_id <> v_me then raise exception 'Hanya pengusul tema atau admin yang dapat mengubahnya.' using errcode = '42501'; end if;
    if exists (select 1 from sipintas.prgg_daftar d where d.tema_id = v_id and d.status = 'disetujui') then
      raise exception 'Kelompok untuk tema ini sudah ditetapkan; tema tidak dapat diubah.' using errcode = '55000';
    end if;
  else
    v_per := coalesce(nullif(p_data ->> 'periode_id', '')::uuid, private.prgg_periode_daftar());
    if v_per is null then raise exception 'Belum ada periode pendaftaran PRGG.' using errcode = '55000'; end if;
  end if;
  if private.prgg_periode_terkunci(v_per) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if not v_admin then
    if not exists (select 1 from core.dosen where orang_id = v_me) then raise exception 'Hanya dosen yang dapat memasang tema PRGG.' using errcode = '42501'; end if;
    if not coalesce((select tema_buka from sipintas.prgg_daftar_atur where periode_id = v_per), false) then
      raise exception 'Pemasangan tema PRGG sedang tidak dibuka.' using errcode = '55000';
    end if;
    v_dosen := v_me;
  else
    v_dosen := coalesce(nullif(p_data ->> 'dosen_id', '')::uuid, t.dosen_id, v_me);
    if not exists (select 1 from core.dosen where orang_id = v_dosen) then raise exception 'Pilih dosen pengusul.' using errcode = '22023'; end if;
  end if;
  v_judul := case when p_data ? 'judul' then private.prgg_teks(p_data, 'judul', 300) else t.judul end;
  if v_judul is null or char_length(v_judul) < 3 then raise exception 'Judul tema wajib diisi (min. 3 karakter).' using errcode = '22023'; end if;
  v_maks := coalesce((select anggota_maks from sipintas.prgg_daftar_atur where periode_id = v_per), 5);
  begin
    v_kuota := coalesce(nullif(p_data ->> 'kuota', '')::int, t.kuota, v_maks);
  exception when others then raise exception 'Kuota tidak valid.' using errcode = '22023';
  end;
  if v_kuota < 1 or v_kuota > v_maks then raise exception 'Kuota tema 1-% mahasiswa (maks. anggota kelompok).', v_maks using errcode = '22023'; end if;
  if v_id is null then
    insert into sipintas.prgg_tema (periode_id, dosen_id, judul, deskripsi, kbk, kuota, aktif, dibuat_oleh)
    values (v_per, v_dosen, v_judul, private.prgg_teks(p_data, 'deskripsi', 3000), private.prgg_teks(p_data, 'kbk', 100), v_kuota,
            coalesce((p_data ->> 'aktif')::boolean, true), v_me)
    returning id into v_id;
  else
    update sipintas.prgg_tema set dosen_id = v_dosen, judul = v_judul,
      deskripsi = case when p_data ? 'deskripsi' then private.prgg_teks(p_data, 'deskripsi', 3000) else deskripsi end,
      kbk = case when p_data ? 'kbk' then private.prgg_teks(p_data, 'kbk', 100) else kbk end,
      kuota = v_kuota, aktif = coalesce((p_data ->> 'aktif')::boolean, aktif)
    where id = v_id;
  end if;
  return (select to_jsonb(x) from sipintas.prgg_tema x where x.id = v_id);
end $function$;

CREATE OR REPLACE FUNCTION siporto.simpan_narasi(p_id uuid, p_evaluasi text, p_rencana text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_me uuid := private.sp_cek_boleh(); p record;
begin
  select * into p from siporto.portofolio where id = p_id;
  if not found then raise exception 'Portofolio tidak ditemukan.'; end if;
  if not (private.sp_admin() or private.sp_pengampu(p.penawaran_id) or coalesce(p.dibuat_oleh = v_me, false)) then
    raise exception 'Hanya pembuat, dosen pengampu, atau admin yang dapat mengubah portofolio ini.' using errcode = '42501';
  end if;
  update siporto.portofolio set evaluasi = private.sp_teks(p_evaluasi, 20000), rencana = private.sp_teks(p_rencana, 20000), diubah_oleh = v_me
  where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION siporto.simpan_porto(p_penawaran uuid, p_kelas text, p jsonb, p_ganti boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_me uuid := private.sp_cek_boleh(); v_boleh text := private.sp_boleh_isi(p_penawaran);
  v_kelas text := upper(btrim(coalesce(p_kelas, ''))); v_k text; v_jen text; v jsonb; r jsonb; v_id uuid; v_lama record;
begin
  if v_boleh is null then raise exception 'Anda tidak dapat membuat portofolio untuk mata kuliah ini.' using errcode = '42501'; end if;
  if v_kelas !~ '^[A-Z0-9]{1,5}$' then raise exception 'Kelas tidak valid (contoh: A, B, C, IUP).'; end if;
  select m.kurikulum_id, k.jenjang into v_k, v_jen
  from siporto.penawaran w join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id where w.id = p_penawaran;
  v := private.sp_validasi_porto(p, v_k);
  r := private.sp_hitung(v -> 'asesmen', v -> 'mahasiswa');

  select * into v_lama from siporto.portofolio where penawaran_id = p_penawaran and kelas = v_kelas for update;
  if found then
    if not coalesce(p_ganti, false) then
      raise exception 'Portofolio kelas % untuk mata kuliah ini sudah ada. Pilih "Ganti" untuk memperbarui.', v_kelas;
    end if;
    if not (private.sp_admin() or private.sp_pengampu(p_penawaran) or coalesce(v_lama.dibuat_oleh = v_me, false)) then
      raise exception 'Hanya pembuat, dosen pengampu, atau admin yang dapat mengganti portofolio ini.' using errcode = '42501';
    end if;
    v_id := v_lama.id;
    delete from siporto.asesmen where portofolio_id = v_id;
    delete from siporto.nilai_item where portofolio_id = v_id;
    delete from siporto.capaian_kelas where portofolio_id = v_id;
    delete from siporto.nilai_mahasiswa where portofolio_id = v_id;
    update siporto.portofolio set jumlah_cpmk = (v ->> 'jumlah_cpmk')::int, cpl = array(select jsonb_array_elements_text(v -> 'cpl')),
      bobot_kategori = v -> 'bobot_kategori', jumlah_mahasiswa = jsonb_array_length(v -> 'mahasiswa'),
      evaluasi = v ->> 'evaluasi', rencana = v ->> 'rencana', sumber = 'sistem', diubah_oleh = v_me, versi = versi + 1
    where id = v_id;
  else
    insert into siporto.portofolio (penawaran_id, kelas, jumlah_cpmk, cpl, bobot_kategori, jumlah_mahasiswa, evaluasi, rencana, sumber, dibuat_oleh, diubah_oleh)
    values (p_penawaran, v_kelas, (v ->> 'jumlah_cpmk')::int, array(select jsonb_array_elements_text(v -> 'cpl')), v -> 'bobot_kategori',
            jsonb_array_length(v -> 'mahasiswa'), v ->> 'evaluasi', v ->> 'rencana', 'sistem', v_me, v_me)
    returning id into v_id;
  end if;

  if v_boleh = 'tanpa_pengampu' then
    insert into siporto.pengampu (penawaran_id, orang_id, urutan) values (p_penawaran, v_me, 1) on conflict do nothing;
  end if;

  insert into siporto.asesmen (portofolio_id, urutan, cpmk, tipe, deskripsi, bobot, maks, cpl, pi)
  select v_id, x.urutan, x.cpmk, x.tipe, x.deskripsi, x.bobot, x.maks, x.cpl, x.pi
  from jsonb_to_recordset(v -> 'asesmen') as x(urutan int, cpmk int, tipe text, deskripsi text, bobot numeric, maks numeric, cpl text, pi text);

  insert into siporto.mahasiswa (nim, nama, jenjang)
  select x.nim, x.nama, v_jen from jsonb_to_recordset(v -> 'mahasiswa') as x(nim text, nama text)
  on conflict (nim) do update set nama = excluded.nama, jenjang = coalesce(siporto.mahasiswa.jenjang, excluded.jenjang);

  insert into siporto.nilai_item (portofolio_id, nim, urutan, skor)
  select v_id, x.nim, e.key::int, (e.value #>> '{}')::numeric
  from jsonb_to_recordset(v -> 'mahasiswa') as x(nim text, skor jsonb) cross join jsonb_each(x.skor) e;

  insert into siporto.capaian_kelas (portofolio_id, jenis, kode, nilai, bobot)
  select v_id, 'cpmk', x.kode, x.nilai, x.bobot from jsonb_to_recordset(r -> 'cpmk') as x(kode text, nilai numeric, bobot numeric)
  union all select v_id, 'cpl', x.kode, x.nilai, null from jsonb_to_recordset(r -> 'cpl') as x(kode text, nilai numeric)
  union all select v_id, 'pi', x.kode, x.nilai, null from jsonb_to_recordset(r -> 'pi') as x(kode text, nilai numeric);

  insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
  select v_id, x.nim, e.key, (e.value #>> '{}')::numeric
  from jsonb_to_recordset(r -> 'mahasiswa') as x(nim text, pi jsonb) cross join jsonb_each(x.pi) e;

  return jsonb_build_object('id', v_id, 'hasil', r);
end $function$;

CREATE OR REPLACE FUNCTION sistemasisten.media_hapus(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_me uuid := private.sa_cek_boleh(); m sistemasisten.media_pesanan;
begin
  select * into m from sistemasisten.media_pesanan where id = p_id for update;
  if not found then raise exception 'Pesanan tidak ditemukan.'; end if;
  if not (private.sa_pemantau_thl() or (coalesce(m.dicatat_oleh = v_me, false) and m.status = 'request')) then
    raise exception 'Hanya pencatat (selama masih Request) atau pemantau/admin yang dapat menghapus pesanan.' using errcode = '42501';
  end if;
  delete from sistemasisten.media_pesanan where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION sirisma.simpan_artikel(p_id uuid, p jsonb, p_versi timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_me    uuid := private.sir_cek_boleh();
  v_adm   boolean := private.sir_admin();
  v       sirisma.artikel;
  v_tipe  text := p ->> 'tipe';
  v_ind   text := p ->> 'indeksasi';
  v_st    text := coalesce(nullif(p ->> 'status', ''), 'draft');
  v_judul text := private.sir_teks(p ->> 'judul', 1000);
  v_thn   smallint;
  v_url   text := private.sir_url(p ->> 'url_publikasi', 'URL artikel terbit');
  v_tgl   date;
  v_tst   date;
  v_dulu  boolean;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Data artikel tidak valid.'; end if;
  if v_judul is null or length(v_judul) < 5 then raise exception 'Judul artikel wajib diisi (minimal 5 huruf).'; end if;
  if v_tipe not in ('jurnal','prosiding','buku') then raise exception 'Tipe artikel harus Jurnal, Prosiding, atau Buku.'; end if;
  if not exists (select 1 from sirisma.indeksasi i where i.kode = v_ind and i.tipe = v_tipe) then
    raise exception 'Target indeksasi tidak sesuai dengan tipe artikel.';
  end if;
  if not exists (select 1 from sirisma.status_ref s where s.tipe = v_tipe and s.kode = v_st) then
    raise exception 'Status tidak dikenal untuk tipe %.', v_tipe;
  end if;
  begin
    v_thn := nullif(p ->> 'tahun_target', '')::smallint;
  exception when others then raise exception 'Tahun target harus berupa angka tahun.';
  end;
  if v_thn is null or v_thn < 2000 or v_thn > 2100 then raise exception 'Tahun target wajib diisi (2000-2100).'; end if;
  begin
    v_tgl := nullif(p ->> 'tanggal_terbit', '')::date;
    v_tst := nullif(p ->> 'tanggal_status', '')::date;
  exception when others then raise exception 'Format tanggal tidak valid (YYYY-MM-DD).';
  end;
  if v_tst is not null and (v_tst > current_date + 1 or v_tst < date '2000-01-01') then raise exception 'Tanggal status tidak boleh di masa depan.'; end if;
  if v_st = 'published' then
    if v_url is null then raise exception 'URL artikel terbit (DOI/tautan) wajib diisi untuk status Published.'; end if;
    v_tgl := coalesce(v_tgl, v_tst, current_date);
    if v_tgl > current_date + 1 then raise exception 'Tanggal terbit tidak boleh di masa depan.'; end if;
  else
    v_tgl := null;
  end if;

  if p_id is null then
    perform set_config('sirisma.tanggal_status', coalesce(v_tst::text, ''), true);
    insert into sirisma.artikel (judul, tipe, indeksasi, venue, tahun_target, status, url_publikasi, tanggal_terbit, catatan,
                                 sumber, pemilik_id, dibuat_oleh, diubah_oleh)
    values (v_judul, v_tipe, v_ind, private.sir_teks(p ->> 'venue', 500), v_thn, v_st, v_url, v_tgl,
            left(nullif(btrim(p ->> 'catatan'), ''), 2000), 'sirisma', v_me, v_me, v_me)
    returning * into v;
    perform private.sir_tulis_penulis(v.id, p -> 'penulis');
    perform set_config('sirisma.tanggal_status', '', true);
    return v.id;
  end if;

  select * into v from sirisma.artikel where id = p_id for update;
  if v.id is null then raise exception 'Artikel tidak ditemukan (mungkin sudah dihapus).'; end if;
  v_dulu := exists (select 1 from sirisma.penulis x where x.artikel_id = p_id and x.orang_id = v_me and x.jenis = 'dosen');
  if not (v_adm or coalesce(v.pemilik_id = v_me, false) or v_dulu) then
    raise exception 'Anda tidak dapat mengubah artikel ini (hanya pemilik, dosen penulis, atau admin).' using errcode = '42501';
  end if;
  if p_versi is not null and date_trunc('milliseconds', v.updated_at) <> date_trunc('milliseconds', p_versi) then
    raise exception 'Artikel ini sudah diubah orang lain sejak halaman dibuka. Muat ulang lalu ulangi perubahan.' using errcode = '40001';
  end if;
  perform set_config('sirisma.tanggal_status', coalesce(v_tst::text, ''), true);
  update sirisma.artikel set
    judul = v_judul, tipe = v_tipe, indeksasi = v_ind, venue = private.sir_teks(p ->> 'venue', 500), tahun_target = v_thn,
    status = v_st, url_publikasi = v_url, tanggal_terbit = v_tgl, catatan = left(nullif(btrim(p ->> 'catatan'), ''), 2000),
    diubah_oleh = v_me
  where id = p_id;
  perform set_config('sirisma.tanggal_status', '', true);
  if p ? 'penulis' then
    perform private.sir_tulis_penulis(p_id, p -> 'penulis');
    -- dosen penulis (bukan pemilik/admin) tidak boleh mengeluarkan dirinya sendiri - akses artikel akan hilang
    if not v_adm and v.pemilik_id is distinct from v_me and v_dulu
       and not exists (select 1 from sirisma.penulis x where x.artikel_id = p_id and x.orang_id = v_me) then
      raise exception 'Anda tidak dapat menghapus diri sendiri dari daftar penulis. Minta pemilik artikel (%) melakukannya.',
        coalesce((select o.nama from core.orang o where o.id = v.pemilik_id), 'pembuat') using errcode = '42501';
    end if;
    update sirisma.artikel set urutan_dicek = true where id = p_id and not urutan_dicek;
  end if;
  return p_id;
end $function$;

CREATE OR REPLACE FUNCTION sirisma.hapus_artikel(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_me uuid := private.sir_cek_boleh();
  v    sirisma.artikel;
begin
  select * into v from sirisma.artikel where id = p_id;
  if v.id is null then raise exception 'Artikel tidak ditemukan (mungkin sudah dihapus).'; end if;
  if not (private.sir_admin() or coalesce(v.pemilik_id = v_me, false)) then
    raise exception 'Hanya pemilik artikel (pembuat) atau admin yang dapat menghapus. Anda tetap dapat mengubahnya.' using errcode = '42501';
  end if;
  delete from sirisma.artikel where id = p_id;
end $function$;
