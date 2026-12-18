-- =====================================================================
-- MyDTGD v2.0 — LAPOR GEODESI × SIPORTO (23 Nov 2026)
-- Mata kuliah transparansi nilai bersumber dari SIPORTO (sumber tunggal MK), bukan lagi laporgeodesi.mata_kuliah.
-- Panduan: Project doc claude/siporto-sinkron-mk.md.
--
-- * Daftar MK = MK yang DITAWARKAN di SIPORTO pada semester masa transparansi (private.sp_mk_semester):
--   masa "Gasal 2026/2027" → semester SIPORTO 2026-1, "Genap 2025/2026" → 2025-2. Mahasiswa hanya melihat MK jenjangnya.
-- * Dosen tujuan OTOMATIS = semua pengampu MK di SIPORTO (berurutan). Bila MK belum punya pengampu di SIPORTO, mahasiswa
--   memilih 1–3 dosen seperti sebelumnya. Aturan "dosen pertama yang menanggapi mengunci" tetap.
-- * transparansi.mk_siporto (uuid → siporto.mata_kuliah) + salinan kode/nama MK. Data lama (57) tetap tanpa mk_siporto.
-- * laporgeodesi.mata_kuliah (101 MK impor "List MK DTGD") menjadi ARSIP (aktif = false), tidak dipakai formulir.
--   RPC simpan_mata_kuliah dihapus (MK dikelola di SIPORTO → Kelola → Mata kuliah / Penawaran & pengampu).
-- * Saran MK pada isian "Mata kuliah" (Pelanggaran Ujian, terima aduan) juga dari SIPORTO (semester sesi ujian).
--
-- Jalankan SETELAH 20261123000800_siporto_semester.sql (butuh private.sp_mk_semester). Aman dijalankan ulang.
-- =====================================================================

alter table laporgeodesi.transparansi add column if not exists mk_siporto uuid references siporto.mata_kuliah(id);
comment on column laporgeodesi.transparansi.mk_siporto is 'MK SIPORTO (siporto.mata_kuliah.id) — null untuk data lama sebelum 23 Nov 2026. mk_kode/mk_nama = salinan saat diajukan.';
create index if not exists transparansi_mk_siporto_idx on laporgeodesi.transparansi (mk_siporto);

-- SIPORTO mengizinkan s.d. 8 pengampu per MK (S2 ada yang 5) → semua pengampu menerima pengajuan.
alter table laporgeodesi.transparansi_dosen drop constraint if exists transparansi_dosen_urutan_check;
alter table laporgeodesi.transparansi_dosen add constraint transparansi_dosen_urutan_check check (urutan between 1 and 8);

-- Arsip daftar MK lama
update laporgeodesi.mata_kuliah set aktif = false where aktif;
comment on table laporgeodesi.mata_kuliah is 'ARSIP (impor "List MK DTGD" S1, 22 Nov 2026). Sejak 23 Nov 2026 MK transparansi diambil dari SIPORTO (laporgeodesi.mk_semester).';
drop function if exists laporgeodesi.simpan_mata_kuliah(bigint, jsonb);

-- Semester masa transparansi dalam kode SIPORTO (YYYY-1 Gasal, YYYY-2 Genap).
create or replace function private.lg_sem_transparansi()
returns text language sql stable security definer set search_path = '' as $$
  select m.tahun_akademik || case m.semester when 'Gasal' then '-1' else '-2' end from laporgeodesi.masa_transparansi m where m.id
$$;
revoke all on function private.lg_sem_transparansi() from public, anon, authenticated;

-- ---------------------------------------------------------------- daftar MK dari SIPORTO
-- p_semester: kode SIPORTO (2026-1); null = semester masa transparansi. Mahasiswa hanya melihat MK jenjangnya.
create or replace function laporgeodesi.mk_semester(p_semester text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.lg_cek_boleh();
  v_sem text := coalesce(nullif(btrim(p_semester), ''), private.lg_sem_transparansi());
  v_jj  text;
begin
  if v_sem !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Kode semester tidak valid (contoh 2026-1).'; end if;
  select m.jenjang into v_jj from core.mahasiswa m where m.orang_id = v_me and not private.lg_pemantau();
  return jsonb_build_object(
    'semester', v_sem,
    'label', case right(v_sem, 1) when '1' then 'Gasal ' else 'Genap ' end || left(v_sem, 4) || '/' || (left(v_sem, 4)::int + 1),
    'jenjang', v_jj,
    'mk', coalesce((
      select jsonb_agg(jsonb_build_object('mk_id', x.mk_id, 'kode', x.kode, 'nama', x.nama, 'sks', x.sks, 'jenjang', x.jenjang,
               'kurikulum_id', x.kurikulum_id, 'semester_kurikulum', x.semester_kurikulum,
               'pengampu', (select coalesce(jsonb_agg(jsonb_build_object('orang_id', g ->> 'orang_id', 'nama', g ->> 'nama',
                                     'kode_dosen', g ->> 'kode_dosen') order by (g ->> 'urutan')::int), '[]'::jsonb)
                            from jsonb_array_elements(x.pengampu) g))
             order by x.jenjang, x.nama, x.kode)
      from private.sp_mk_semester(v_sem) x
      where v_jj is null or x.jenjang = v_jj), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- JSON pengajuan (+ mk_siporto)
create or replace function private.lg_trans_json(t laporgeodesi.transparansi, p_lihat text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', t.id, 'no_lama', t.no_lama, 'nim', t.nim, 'nama', t.nama, 'mk_siporto', t.mk_siporto, 'mk_kode', t.mk_kode, 'mk_nama', t.mk_nama,
    'kelas', t.kelas, 'semester', t.semester, 'tahun_akademik', t.tahun_akademik, 'nilai_awal', t.nilai_awal,
    'hal', t.hal, 'alasan', t.alasan, 'status', t.status, 'nilai_hasil', t.nilai_hasil, 'tanggapan', t.tanggapan,
    'direspon_at', t.direspon_at, 'diajukan_at', t.diajukan_at, 'updated_at', t.updated_at,
    'ada_lampiran', exists (select 1 from laporgeodesi.transparansi_lampiran l where l.transparansi_id = t.id),
    'dosen', (select coalesce(jsonb_agg(jsonb_build_object('urutan', x.urutan, 'id', x.dosen_id,
                'nama', coalesce(dd.nama_gelar, o.nama, x.nama_lama)) order by x.urutan), '[]'::jsonb)
              from laporgeodesi.transparansi_dosen x left join core.orang o on o.id = x.dosen_id
              left join core.dosen dd on dd.orang_id = x.dosen_id where x.transparansi_id = t.id),
    'direspon_oleh', case when p_lihat = 'mahasiswa' then null
                          else (select jsonb_build_object('id', o.id, 'nama', coalesce(dd.nama_gelar, o.nama))
                                from core.orang o left join core.dosen dd on dd.orang_id = o.id where o.id = t.direspon_oleh) end)
$$;
revoke all on function private.lg_trans_json(laporgeodesi.transparansi, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- ajukan / ubah (MK dari SIPORTO)
-- p = {mk_id: uuid SIPORTO, kelas, nilai_awal, hal, alasan, dosen: [orang_id…] (hanya dipakai bila MK belum punya pengampu)}
create or replace function laporgeodesi.ajukan_transparansi(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me   uuid := private.lg_cek_boleh();
  v_m    core.mahasiswa;
  v_nama text;
  v_masa laporgeodesi.masa_transparansi;
  v_sem  text;
  v_mkid uuid;
  v_mk   record;
  v_id   uuid := p_id;
  v_dsn  uuid[];
  i      int;
begin
  select * into v_m from core.mahasiswa where orang_id = v_me;
  if not found then raise exception 'Pengajuan transparansi nilai hanya untuk mahasiswa.' using errcode = '42501'; end if;
  select nama into v_nama from core.orang where id = v_me;
  select * into v_masa from laporgeodesi.masa_transparansi where id;
  if not coalesce(v_masa.buka, false) then raise exception 'Masa pengajuan transparansi nilai sedang ditutup.'; end if;
  v_sem := private.lg_sem_transparansi();
  begin
    v_mkid := nullif(p ->> 'mk_id', '')::uuid;
  exception when others then v_mkid := null;
  end;
  select x.* into v_mk from private.sp_mk_semester(v_sem) x where x.mk_id = v_mkid;
  if not found then
    raise exception 'Pilih mata kuliah dari daftar MK yang ditawarkan pada % (SIPORTO).', v_masa.semester || ' ' || v_masa.tahun_akademik || '/' || (v_masa.tahun_akademik + 1);
  end if;
  if v_m.jenjang is not null and v_mk.jenjang <> v_m.jenjang then raise exception 'Mata kuliah ini bukan untuk jenjang %.', v_m.jenjang; end if;
  if coalesce(p ->> 'kelas', '') not in ('A','B','C','IUP') then raise exception 'Pilih kelas.'; end if;
  if coalesce(p ->> 'nilai_awal', '') not in ('B+','B','B-','B/C','C+','C','C-','C/D','D+','D','E','T') then
    raise exception 'Pilih nilai saat ini (A, A-, dan A/B tidak dapat diajukan).';
  end if;
  if private.lg_teks(p ->> 'hal', 2000) is null or private.lg_teks(p ->> 'alasan', 4000) is null then
    raise exception 'Hal yang dikonfirmasi dan alasan wajib diisi.';
  end if;

  -- Dosen tujuan: pengampu SIPORTO; bila belum ada, pilihan mahasiswa (1–3 dosen terdaftar).
  select array_agg((g ->> 'orang_id')::uuid order by (g ->> 'urutan')::int) into v_dsn
  from jsonb_array_elements(v_mk.pengampu) g where (g ->> 'orang_id') is not null;
  if coalesce(array_length(v_dsn, 1), 0) = 0 then
    select array_agg(distinct x::uuid) into v_dsn from jsonb_array_elements_text(coalesce(p -> 'dosen', '[]'::jsonb)) x where x <> '';
    if coalesce(array_length(v_dsn, 1), 0) = 0 then raise exception 'MK ini belum memiliki dosen pengampu di SIPORTO — pilih minimal satu dosen pengampu.'; end if;
    if array_length(v_dsn, 1) > 3 then raise exception 'Maksimal 3 dosen pengampu.'; end if;
    if (select count(*) from core.dosen d where d.orang_id = any(v_dsn)) <> array_length(v_dsn, 1) then raise exception 'Dosen pengampu tidak dikenal.'; end if;
  end if;
  v_dsn := v_dsn[1:8];

  if v_id is null then
    if (select count(*) from laporgeodesi.transparansi t where t.mahasiswa_id = v_me and t.status = 'diajukan') >= 3 then
      raise exception 'Anda sudah memiliki 3 pengajuan yang belum ditanggapi. Tunggu hingga ditanggapi terlebih dahulu.';
    end if;
    if exists (select 1 from laporgeodesi.transparansi t where t.mahasiswa_id = v_me and t.status = 'diajukan' and t.mk_siporto = v_mk.mk_id) then
      raise exception 'Pengajuan untuk mata kuliah ini masih menunggu tanggapan.';
    end if;
    insert into laporgeodesi.transparansi (mahasiswa_id, nim, nama, mk_siporto, mk_kode, mk_nama, kelas, semester, tahun_akademik,
                                           nilai_awal, hal, alasan)
    values (v_me, v_m.nim, v_nama, v_mk.mk_id, v_mk.kode, v_mk.nama, p ->> 'kelas', v_masa.semester, v_masa.tahun_akademik,
            p ->> 'nilai_awal', private.lg_teks(p ->> 'hal', 2000), private.lg_teks(p ->> 'alasan', 4000))
    returning id into v_id;
  else
    if exists (select 1 from laporgeodesi.transparansi t where t.mahasiswa_id = v_me and t.status = 'diajukan' and t.mk_siporto = v_mk.mk_id and t.id <> v_id) then
      raise exception 'Pengajuan untuk mata kuliah ini masih menunggu tanggapan.';
    end if;
    update laporgeodesi.transparansi t set mk_siporto = v_mk.mk_id, mk_kode = v_mk.kode, mk_nama = v_mk.nama, kelas = p ->> 'kelas',
      nilai_awal = p ->> 'nilai_awal', hal = private.lg_teks(p ->> 'hal', 2000), alasan = private.lg_teks(p ->> 'alasan', 4000)
    where t.id = v_id and t.mahasiswa_id = v_me and t.status = 'diajukan';
    if not found then raise exception 'Pengajuan tidak bisa diubah (sudah ditanggapi atau bukan milik Anda).'; end if;
    delete from laporgeodesi.transparansi_dosen where transparansi_id = v_id;
  end if;
  for i in 1 .. array_length(v_dsn, 1) loop
    insert into laporgeodesi.transparansi_dosen (transparansi_id, urutan, dosen_id) values (v_id, i, v_dsn[i]);
  end loop;
  return v_id;
end $$;

revoke all on function laporgeodesi.mk_semester(text) from public, anon;
grant execute on function laporgeodesi.mk_semester(text), laporgeodesi.ajukan_transparansi(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';
