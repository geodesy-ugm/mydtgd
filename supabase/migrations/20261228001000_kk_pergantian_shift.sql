-- =====================================================================
-- SIPINTAS Kemah Kerja: hari pergantian shift (28 Des 2026)
-- Jalankan setelah 20261228000100_kk_monitoring.sql. Aman dijalankan ulang; tidak mengubah tabel maupun data.
--
-- Hari terakhir suatu shift lazimnya juga hari pertama shift berikutnya, misalnya
--   Shift 1: 27-31 Des, Shift 2: 31 Des - 4 Jan, Shift 3: 4-8 Jan.
-- Sebelumnya jadwal seperti ini ditolak, dan satu tanggal dianggap milik satu shift saja. Sekarang:
--   * kk_atur_jadwal     : shift boleh beririsan, asal tanggal mulai dan selesainya tetap berurutan.
--   * isi progres        : pada hari pergantian dosen kedua shift dapat mengisi, masing-masing sampai pekerjaan shift-nya
--                          (dosen Shift 1 tetap tidak mengisi detil; dosen Shift 2 mengisi detil dan boleh melanjutkan kerangka).
--   * kk_simpan_presensi : tetap satu presensi per tanggal; dosen kedua shift sama-sama dapat mengisinya.
-- =====================================================================

-- Shift yang bertugas pada suatu tanggal: {1}, {1,2} pada hari pergantian, null di luar jadwal
create or replace function private.kk_shift_bertugas(p_periode uuid, p_tanggal date)
returns int[] language sql stable security definer set search_path = '' as $$
  select array_agg(j.shift::int order by j.shift)
    from sipintas.kk_jadwal j where j.periode_id = p_periode and p_tanggal between j.mulai and j.selesai
$$;

-- Penjaga tanggal: berhenti dengan pesan bila tanggal itu tidak dapat diisi; hasilnya shift yang bertugas
create or replace function private.kk_cek_tugas(p_periode uuid, p_tanggal date)
returns int[] language plpgsql stable security definer set search_path = '' as $$
declare v_shift int[];
begin
  if private.kk_periode_terkunci(p_periode) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if not exists (select 1 from sipintas.kk_jadwal j where j.periode_id = p_periode) then
    raise exception 'Jadwal shift belum diatur oleh admin Kemah Kerja.' using errcode = '55000';
  end if;
  if p_tanggal is null then raise exception 'Tanggal wajib diisi.' using errcode = '22023'; end if;
  v_shift := private.kk_shift_bertugas(p_periode, p_tanggal);
  if v_shift is null then
    raise exception 'Tanggal % di luar jadwal shift Kemah Kerja.', to_char(p_tanggal, 'DD-MM-YYYY') using errcode = '22023';
  end if;
  if p_tanggal > private.kk_hari_ini() and not private.kk_admin() then
    raise exception 'Tanggal % belum berlangsung.', to_char(p_tanggal, 'DD-MM-YYYY') using errcode = '22023';
  end if;
  return v_shift;
end $$;

-- p_kerja = shift pekerjaan: 1 kerangka, 2 detil, 3 plotting dan uji peta
create or replace function private.kk_cek_isi(p_kelompok uuid, p_tanggal date, p_kerja int)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_kel record; v_layak int[];
begin
  perform private.kk_cek_lihat_monitoring();
  select k.no, k.periode_id into v_kel from sipintas.kk_kelompok k where k.id = p_kelompok;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  -- shift bertugas yang berhak atas pekerjaan ini: shift pekerjaan itu sendiri atau shift sesudahnya yang melanjutkan
  v_layak := array(select s from unnest(private.kk_cek_tugas(v_kel.periode_id, p_tanggal)) s where s >= p_kerja order by s);
  if private.kk_admin() then return; end if;
  if cardinality(v_layak) = 0 then
    raise exception 'Progres Shift % baru dapat diisi mulai tanggal Shift %.', p_kerja, p_kerja using errcode = '42501';
  end if;
  if not (v_layak && private.kk_shift_saya(v_kel.periode_id, p_kelompok)) then
    raise exception 'Progres Shift % kelompok % tanggal % hanya dapat diisi dosen pembimbing Shift % kelompok itu atau admin Kemah Kerja.',
      p_kerja, v_kel.no, to_char(p_tanggal, 'DD-MM-YYYY'), array_to_string(v_layak, ' atau ') using errcode = '42501';
  end if;
end $$;

-- Presensi satu tanggal, boleh banyak mahasiswa sekaligus: { "<mahasiswa_id>": "H" | "T" | "S" | "I" | "A" | null }. null = kosongkan.
-- Hasil: presensi seluruh mahasiswa pada tanggal itu (dosen lain bisa sedang mengisi kelompok lain).
create or replace function sipintas.kk_simpan_presensi(p_periode_id uuid, p_tanggal date, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_shift int[]; v_saya uuid := private.orang_saya();
begin
  perform private.kk_cek_lihat_monitoring();
  if not exists (select 1 from sipintas.kk_periode p where p.id = p_periode_id) then
    raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002';
  end if;
  v_shift := private.kk_cek_tugas(p_periode_id, p_tanggal);
  if not private.kk_admin() and not (v_shift && private.kk_shift_saya(p_periode_id)) then
    raise exception 'Presensi tanggal % hanya dapat diisi dosen pembimbing Shift % atau admin Kemah Kerja.', to_char(p_tanggal, 'DD-MM-YYYY'), array_to_string(v_shift, ' atau ')
      using errcode = '42501';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_each_text(p_data) d where d.value is not null and d.value not in ('H', 'T', 'S', 'I', 'A')) then
    raise exception 'Status presensi harus H, T, S, I, atau A.' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_each_text(p_data) d where not exists (
               select 1 from sipintas.kk_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = d.key::uuid and a.status = 'aktif')) then
    raise exception 'Ada mahasiswa yang bukan anggota aktif Kemah Kerja periode ini. Muat ulang halaman.' using errcode = '22023';
  end if;
  delete from sipintas.kk_presensi pr using jsonb_each_text(p_data) d
   where pr.periode_id = p_periode_id and pr.tanggal = p_tanggal and pr.mahasiswa_id = d.key::uuid and d.value is null;
  insert into sipintas.kk_presensi as pr (periode_id, mahasiswa_id, tanggal, status, diisi_oleh)
  select p_periode_id, d.key::uuid, p_tanggal, d.value, v_saya from jsonb_each_text(p_data) d where d.value is not null
  on conflict (periode_id, tanggal, mahasiswa_id) do update
     set status = excluded.status, diisi_oleh = excluded.diisi_oleh, updated_at = now()
   where pr.status is distinct from excluded.status;
  return coalesce((select jsonb_object_agg(pr.mahasiswa_id, pr.status) from sipintas.kk_presensi pr
                    where pr.periode_id = p_periode_id and pr.tanggal = p_tanggal), '{}'::jsonb);
end $$;

-- Jadwal ketiga shift. Bila ada presensi/progres di luar jadwal baru, tidak disimpan dulu dan jumlahnya dilaporkan;
-- p_hapus = true menghapus catatan itu lalu menyimpan jadwal (tercatat di audit).
create or replace function sipintas.kk_atur_jadwal(p_periode_id uuid, p_jadwal jsonb, p_hapus boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_m date[] := '{}'; v_s date[] := '{}'; v_luar date[]; v_pres int; v_prog int; t text;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kk_periode p where p.id = p_periode_id) then raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_jadwal is null or jsonb_typeof(p_jadwal) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for i in 1..3 loop
    r := (select x.value from jsonb_array_elements(p_jadwal) x where x.value ->> 'shift' = i::text limit 1);
    v_m[i] := nullif(r ->> 'mulai', '')::date; v_s[i] := nullif(r ->> 'selesai', '')::date;
    if v_m[i] is null or v_s[i] is null then raise exception 'Tanggal mulai dan selesai Shift % wajib diisi.', i using errcode = '22023'; end if;
    if v_s[i] < v_m[i] then raise exception 'Tanggal selesai Shift % lebih awal daripada tanggal mulainya.', i using errcode = '22023'; end if;
    if v_s[i] - v_m[i] > 30 then raise exception 'Shift % lebih dari 31 hari. Periksa kembali tanggalnya.', i using errcode = '22023'; end if;
    -- shift boleh beririsan (hari pergantian), asal mulai dan selesainya berurutan; aturan yang sama ada di dialog jadwal (masalahJadwal)
    if i > 1 and v_m[i] <= v_m[i - 1] then raise exception 'Shift % harus dimulai setelah Shift % dimulai.', i, i - 1 using errcode = '22023'; end if;
    if i > 1 and v_s[i] <= v_s[i - 1] then raise exception 'Shift % harus selesai setelah Shift % selesai.', i, i - 1 using errcode = '22023'; end if;
  end loop;

  select array_agg(distinct x.tanggal order by x.tanggal), count(*) filter (where x.jenis = 'presensi'), count(*) filter (where x.jenis = 'progres')
    into v_luar, v_pres, v_prog
    from (select 'presensi' as jenis, pr.tanggal from sipintas.kk_presensi pr where pr.periode_id = p_periode_id
          union all select 'progres', y.tanggal from sipintas.kk_kelompok k join (
              select kelompok_id, tanggal from sipintas.kk_kerangka union all select kelompok_id, tanggal from sipintas.kk_detil
              union all select kelompok_id, tanggal from sipintas.kk_plot union all select kelompok_id, tanggal from sipintas.kk_uji_peta) y on y.kelompok_id = k.id
             where k.periode_id = p_periode_id) x
   where not (x.tanggal between v_m[1] and v_s[1] or x.tanggal between v_m[2] and v_s[2] or x.tanggal between v_m[3] and v_s[3]);
  if v_pres + v_prog > 0 then
    if not coalesce(p_hapus, false) then
      return jsonb_build_object('disimpan', false, 'presensi', v_pres, 'progres', v_prog, 'tanggal', to_jsonb(v_luar));
    end if;
    delete from sipintas.kk_presensi pr where pr.periode_id = p_periode_id and pr.tanggal = any (v_luar);
    foreach t in array array['kk_kerangka', 'kk_detil', 'kk_plot', 'kk_uji_peta'] loop
      execute format('delete from sipintas.%I x using sipintas.kk_kelompok k where k.id = x.kelompok_id and k.periode_id = $1 and x.tanggal = any ($2)', t)
        using p_periode_id, v_luar;
    end loop;
  end if;

  insert into sipintas.kk_jadwal as j (periode_id, shift, mulai, selesai)
  select p_periode_id, i, v_m[i], v_s[i] from generate_series(1, 3) i
  on conflict (periode_id, shift) do update set mulai = excluded.mulai, selesai = excluded.selesai, updated_at = now()
   where (j.mulai, j.selesai) is distinct from (excluded.mulai, excluded.selesai);
  return jsonb_build_object('disimpan', true, 'presensi', v_pres, 'progres', v_prog, 'jadwal', private.kk_jadwal_json(p_periode_id));
end $$;

-- pengganti: kk_shift_bertugas dan kk_cek_tugas
drop function if exists private.kk_cek_tanggal(uuid, date);
drop function if exists private.kk_shift_tanggal(uuid, date);
revoke execute on function private.kk_shift_bertugas(uuid, date), private.kk_cek_tugas(uuid, date) from public, anon, authenticated;

notify pgrst, 'reload schema';
