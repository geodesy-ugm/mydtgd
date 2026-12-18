-- =====================================================================
-- SIPINTAS · Kemah Kerja — kelola anggota tanpa unggah ulang + luas lokasi dalam m² (24 Nov 2026)
-- Jalankan SETELAH 20261123000900_kk_kartu_periode_baru.sql. Aman dijalankan ulang.
--
-- Permintaan Calvin (24 Nov 2026):
--   1. Admin KK dapat menambah, mengubah, memindah, menukar, dan mengeluarkan anggota satu kelompok
--      tanpa mengunggah ulang CSV satu angkatan (pola sama dengan PRGG/KP).
--   2. Luas poligon lokasi: file boleh berisi luas dalam hektare atau m². Sistem menyimpan luas dalam m²
--      (dikonversi di browser saat unggah) dan menampilkan ha + m².
--
-- Isi:
--   1. v_kk_anggota + kolom data_kk (mahasiswa dibuat oleh impor/admin KK → nama/email boleh diubah admin KK)
--      dan ada_nilai (sudah punya skor di kelompok ini → tidak bisa dipindah/ditukar/dikeluarkan).
--   2. RPC kk_kelola_anggota(kelompok, aksi, data): tambah | ubah | pindah | tukar | keluarkan.
--      * tambah    {nim, nama?, email?}  — NIM terdaftar cukup NIM-nya; anggota kelompok lain (tanpa nilai) dipindah.
--      * ubah      {mahasiswa_id, status?, keterangan?, nama?, email?}
--      * pindah    {mahasiswa_id, kelompok: nomor}  — nomor yang belum ada dibuat sebagai kelompok baru.
--      * tukar     {mahasiswa_id, dengan: mahasiswa_id anggota kelompok lain di periode yang sama}
--      * keluarkan {mahasiswa_id}  — data mahasiswa tetap ada.
--   3. RPC kk_hapus_kelompok(kelompok) — hanya bila belum ada skor; penugasan & anggota ikut terhapus.
--   4. kk_impor_kelompok: mahasiswa baru diberi penanda "Dibuat oleh impor kelompok Kemah Kerja".
--   5. kk_lokasi.luas = m². RPC kk_koreksi_luas_set(set, 'ha') untuk set yang telanjur diunggah dengan luas hektare.
-- Semua perubahan tercatat di core.audit_log (trigger audit kk_anggota/kk_kelompok yang sudah ada).
-- =====================================================================

-- ---------------------------------------------------------------- 1. view anggota (kolom baru di akhir)
create or replace view sipintas.v_kk_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.lokasi, a.mahasiswa_id, m.nim, o.nama, o.email,
       a.urutan, a.status, a.nilai_tercatat, a.huruf_tercatat, a.catatan,
       coalesce(o.catatan, '') ~* '(kemah kerja|\mKK\M)' as data_kk,
       exists (select 1 from sipintas.kk_penilaian p join sipintas.kk_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
               where p.kelompok_id = a.kelompok_id) as ada_nilai
from sipintas.kk_anggota a
join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

grant select on sipintas.v_kk_anggota to authenticated;

-- ---------------------------------------------------------------- 2. helper
create or replace function private.kk_anggota_bernilai(p_kelompok uuid, p_mhs uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                 where p.kelompok_id = p_kelompok and n.mahasiswa_id = p_mhs)
$$;

-- Pindahkan anggota (tanpa nilai) ke kelompok lain di periode yang sama; status, catatan, nilai tercatat ikut.
create or replace function private.kk_pindah_anggota(p_dari uuid, p_ke uuid, p_mhs uuid, p_urutan smallint default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_ang record;
begin
  select a.* into v_ang from sipintas.kk_anggota a where a.kelompok_id = p_dari and a.mahasiswa_id = p_mhs;
  delete from sipintas.kk_anggota a where a.kelompok_id = p_dari and a.mahasiswa_id = p_mhs;
  insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, status, catatan, nilai_tercatat, huruf_tercatat)
  values (p_ke, p_mhs, v_ang.periode_id,
          coalesce(p_urutan, (select coalesce(max(a.urutan), 0) + 1 from sipintas.kk_anggota a where a.kelompok_id = p_ke)),
          v_ang.status, v_ang.catatan, v_ang.nilai_tercatat, v_ang.huruf_tercatat);
end $$;
revoke execute on function private.kk_anggota_bernilai(uuid, uuid), private.kk_pindah_anggota(uuid, uuid, uuid, smallint) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. RPC kelola anggota
create or replace function sipintas.kk_kelola_anggota(p_kelompok_id uuid, p_aksi text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kel    record;
  v_ang    record;
  v_lain   record;
  v_orang  record;
  v_mhs    uuid;
  v_nim    text;
  v_nama   text;
  v_email  text;
  v_teks   text;
  v_tujuan uuid;
  v_no     int;
  v_status text;
  v_pesan  text;
  warn     jsonb := '[]';
  v_cek    uuid[] := '{}';
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.kk_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(v_kel.periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;

  if p_aksi = 'tambah' then
    v_nim := upper(regexp_replace(coalesce(p_data ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      raise exception 'NIM "%" tidak sesuai format 23/521212/TK/57490.', p_data ->> 'nim' using errcode = '22023';
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(p_data ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      raise exception 'Email "%" tidak valid.', v_email using errcode = '22023';
    end if;
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
    if v_mhs is null then
      if v_nama is null then raise exception 'NIM % belum terdaftar; nama wajib diisi.', v_nim using errcode = '22023'; end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        raise exception 'Email % sudah dipakai orang lain.', v_email using errcode = '23505';
      end if;
      v_teks := (select string_agg(m.nim || ' (' || o.nama || ')', ', ') from core.mahasiswa m join core.orang o on o.id = m.orang_id
                 where split_part(m.nim, '/', 2) = split_part(v_nim, '/', 2)
                    or (split_part(m.nim, '/', 1) = split_part(v_nim, '/', 1) and split_part(m.nim, '/', 3) = split_part(v_nim, '/', 3)
                        and split_part(m.nim, '/', 4) = split_part(v_nim, '/', 4)));
      if v_teks is not null then
        raise exception 'NIM % belum terdaftar, tetapi mirip dengan %. Periksa kembali NIM-nya.', v_nim, v_teks using errcode = '22023';
      end if;
      insert into core.orang (email, nama, catatan) values (v_email, v_nama, 'Dibuat oleh admin Kemah Kerja') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, 'S1');
      v_pesan := format('Mahasiswa baru %s – %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    else
      select o.nama into v_nama from core.orang o where o.id = v_mhs;
      v_pesan := format('%s – %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    end if;
    select a.* into v_ang from sipintas.kk_anggota a where a.periode_id = v_kel.periode_id and a.mahasiswa_id = v_mhs;
    if found then
      if v_ang.kelompok_id = p_kelompok_id then
        raise exception '% sudah menjadi anggota kelompok ini.', v_nim using errcode = '23505';
      end if;
      select k.no into v_no from sipintas.kk_kelompok k where k.id = v_ang.kelompok_id;
      if private.kk_anggota_bernilai(v_ang.kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah.', v_nim, v_no using errcode = '23503';
      end if;
      perform private.kk_pindah_anggota(v_ang.kelompok_id, p_kelompok_id, v_mhs);
      v_pesan := format('%s – %s dipindah dari kelompok %s ke kelompok %s.', v_nim, v_nama, v_no, v_kel.no);
    else
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (p_kelompok_id, v_mhs, v_kel.periode_id,
              (select coalesce(max(a.urutan), 0) + 1 from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id));
    end if;
    v_cek := array[p_kelompok_id];

  elsif p_aksi in ('ubah', 'pindah', 'tukar', 'keluarkan') then
    v_mhs := nullif(p_data ->> 'mahasiswa_id', '')::uuid;
    select a.* into v_ang from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
    if not found then raise exception 'Mahasiswa ini bukan anggota kelompok %.', v_kel.no using errcode = 'P0002'; end if;
    select o.id, o.nama, o.email, o.catatan, m.nim into v_orang
      from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.id = v_mhs;

    if p_aksi = 'ubah' then
      v_status := coalesce(nullif(p_data ->> 'status', ''), v_ang.status);
      if v_status not in ('aktif', 'mundur') then raise exception 'Status harus aktif atau mundur.' using errcode = '22023'; end if;
      if v_status <> v_ang.status
         or (p_data ? 'keterangan' and nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '') is distinct from v_ang.catatan) then
        update sipintas.kk_anggota
           set status = v_status,
               catatan = case when p_data ? 'keterangan' then nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '') else catatan end
         where kelompok_id = p_kelompok_id and mahasiswa_id = v_mhs;
      end if;
      if p_data ? 'nama' or p_data ? 'email' then
        v_nama  := coalesce(nullif(btrim(regexp_replace(coalesce(p_data ->> 'nama', ''), '\s+', ' ', 'g')), ''), v_orang.nama);
        v_email := case when p_data ? 'email' then nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '') else v_orang.email end;
        if v_nama is distinct from v_orang.nama or v_email is distinct from v_orang.email then
          if coalesce(v_orang.catatan, '') !~* '(kemah kerja|\mKK\M)' then
            raise exception 'Data induk % dikelola superadmin MyDTGD; nama/email tidak dapat diubah dari Kemah Kerja.', v_orang.nim using errcode = '42501';
          end if;
          if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
            raise exception 'Email "%" tidak valid.', v_email using errcode = '22023';
          end if;
          if v_email is not null and exists (select 1 from core.orang o where o.email = v_email and o.id <> v_mhs) then
            raise exception 'Email % sudah dipakai orang lain.', v_email using errcode = '23505';
          end if;
          update core.orang set nama = v_nama, email = v_email where id = v_mhs;
        end if;
      end if;
      v_pesan := format('Data %s – %s diperbarui.', v_orang.nim, coalesce(v_nama, v_orang.nama));
      if v_status = 'aktif' and v_ang.status = 'mundur' then v_cek := array[p_kelompok_id]; end if;

    elsif p_aksi = 'pindah' then
      v_teks := btrim(coalesce(p_data ->> 'kelompok', ''));
      if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then raise exception 'Nomor kelompok tujuan tidak valid.' using errcode = '22023'; end if;
      v_no := v_teks::int;
      if v_no = v_kel.no then raise exception 'Mahasiswa sudah di kelompok %.', v_no using errcode = '22023'; end if;
      if private.kk_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah (ubah status menjadi "mundur" bila perlu).', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      select k.id into v_tujuan from sipintas.kk_kelompok k where k.periode_id = v_kel.periode_id and k.no = v_no;
      if v_tujuan is null then
        insert into sipintas.kk_kelompok (periode_id, no) values (v_kel.periode_id, v_no) returning id into v_tujuan;
        warn := warn || jsonb_build_object('pesan', format('Kelompok %s belum ada dan telah dibuat; atur penilainya di tab "Atur penilai" dan lokasinya di tab "Lokasi (peta)".', v_no));
      end if;
      perform private.kk_pindah_anggota(p_kelompok_id, v_tujuan, v_mhs);
      v_pesan := format('%s – %s dipindah ke kelompok %s.', v_orang.nim, v_orang.nama, v_no);
      v_cek := array[v_tujuan];

    elsif p_aksi = 'tukar' then
      select a.*, k.no, o.nama, m.nim into v_lain
        from sipintas.kk_anggota a join sipintas.kk_kelompok k on k.id = a.kelompok_id
        join core.orang o on o.id = a.mahasiswa_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
       where a.periode_id = v_kel.periode_id and a.mahasiswa_id = nullif(p_data ->> 'dengan', '')::uuid;
      if not found then raise exception 'Mahasiswa penukar tidak ditemukan di periode ini.' using errcode = 'P0002'; end if;
      if v_lain.kelompok_id = p_kelompok_id then raise exception 'Keduanya sudah di kelompok yang sama.' using errcode = '22023'; end if;
      if private.kk_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa ditukar.', v_orang.nim, v_kel.no using errcode = '23503';
      end if;
      if private.kk_anggota_bernilai(v_lain.kelompok_id, v_lain.mahasiswa_id) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa ditukar.', v_lain.nim, v_lain.no using errcode = '23503';
      end if;
      perform private.kk_pindah_anggota(p_kelompok_id, v_lain.kelompok_id, v_mhs, v_lain.urutan);
      perform private.kk_pindah_anggota(v_lain.kelompok_id, p_kelompok_id, v_lain.mahasiswa_id, v_ang.urutan);
      v_pesan := format('%s – %s (kel. %s) ditukar dengan %s – %s (kel. %s).', v_orang.nim, v_orang.nama, v_kel.no, v_lain.nim, v_lain.nama, v_lain.no);
      v_cek := array[p_kelompok_id, v_lain.kelompok_id];

    else  -- keluarkan
      if private.kk_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dikeluarkan. Ubah statusnya menjadi "mundur".', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      delete from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
      v_pesan := format('%s – %s dikeluarkan dari kelompok %s (data mahasiswa tetap ada).', v_orang.nim, v_orang.nama, v_kel.no);
    end if;
  else
    raise exception 'Aksi "%" tidak dikenal.', p_aksi using errcode = '22023';
  end if;

  -- kelompok yang menerima anggota baru tetapi penilaiannya sudah final → perlu dibuka agar anggota itu dapat dinilai
  select string_agg(format('kel. %s %s', x.kelompok_no, x.komponen_nama), ', ' order by x.kelompok_no, x.komponen_urutan) into v_teks
    from sipintas.v_kk_penilaian x where x.kelompok_id = any (v_cek) and x.dikunci;
  if v_teks is not null then
    warn := warn || jsonb_build_object('pesan', format('Penilaian yang sudah final (%s) belum memuat anggota baru; buka kuncinya agar penilai dapat melengkapi nilai.', v_teks));
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', v_mhs, 'kelompok_tujuan', v_tujuan);
end $$;

-- ---------------------------------------------------------------- 4. RPC hapus kelompok (tanpa skor)
create or replace function sipintas.kk_hapus_kelompok(p_kelompok_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_kel record; v_ang int;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.kk_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(v_kel.periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id where p.kelompok_id = p_kelompok_id) then
    raise exception 'Kelompok % sudah punya nilai; tidak bisa dihapus. Pindahkan anggota yang belum bernilai atau ubah statusnya menjadi "mundur".', v_kel.no
      using errcode = '23503';
  end if;
  select count(*) into v_ang from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id;
  delete from sipintas.kk_penilaian p where p.kelompok_id = p_kelompok_id;
  delete from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id;
  delete from sipintas.kk_kelompok k where k.id = p_kelompok_id;
  return jsonb_build_object('kelompok', v_kel.no, 'anggota', v_ang);
end $$;

-- ---------------------------------------------------------------- 5. luas lokasi = m²
comment on column sipintas.kk_lokasi.luas is 'Luas poligon dalam m² (file berisi hektare dikonversi saat unggah).';

-- Koreksi set yang telanjur diunggah dengan atribut luas dalam hektare (disimpan apa adanya sebagai "m²").
create or replace function sipintas.kk_koreksi_luas_set(p_set_id uuid, p_satuan_file text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if p_satuan_file is distinct from 'ha' then raise exception 'Satuan yang dapat dikoreksi: ha.' using errcode = '22023'; end if;
  if not exists (select 1 from sipintas.kk_lokasi_set s where s.id = p_set_id) then raise exception 'Set lokasi tidak ditemukan.' using errcode = 'P0002'; end if;
  update sipintas.kk_lokasi set luas = round(luas * 10000, 2) where set_id = p_set_id and luas is not null;
  get diagnostics v_n = row_count;
  update sipintas.kk_lokasi_set set keterangan = concat_ws(E'\n', keterangan,
           format('%s: luas %s poligon dikoreksi dari ha ke m² oleh %s', to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI'), v_n, private.email_saya()))
   where id = p_set_id;
  return jsonb_build_object('jumlah', v_n);
end $$;

-- ---------------------------------------------------------------- 6. impor kelompok: penanda mahasiswa baru dibuat oleh KK
create or replace function sipintas.kk_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; v_baris int; v_kel int; v_nim text; v_nama text; v_email text; v_mhs uuid; v_ada record; v_teks text;
  galat jsonb := '[]'; warn jsonb := '[]'; g record; v_kid uuid;
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kk_periode where id = p_periode_id) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kk_imp2 (baris int, kelompok int, nim text, nama text, email text, mahasiswa_id uuid) on commit drop;
  truncate pg_temp.kk_imp2;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    if jsonb_typeof(r) <> 'object' then galat := galat || jsonb_build_object('baris', v_baris, 'pesan', 'Baris tidak valid'); continue; end if;
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks)); continue;
    end if;
    v_kel := v_teks::int;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim')); continue;
    end if;
    if exists (select 1 from pg_temp.kk_imp2 t where t.nim = v_nim) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali di file', v_nim)); continue;
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(r ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email "%s" tidak valid', v_email)); continue;
    end if;
    v_mhs := (select m.orang_id from core.mahasiswa m where m.nim = v_nim);
    if v_mhs is null then
      if v_nama is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi', v_nim)); continue;
      end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email %s sudah dipakai orang lain', v_email)); continue;
      end if;
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s – %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    insert into pg_temp.kk_imp2 values (v_baris, v_kel, v_nim, v_nama, v_email, v_mhs);
  end loop;

  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.kk_imp2 t
           join sipintas.kk_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;
  if p_ganti then
    for g in select kl.no, m.nim, exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                                         where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp2 t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp2), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp2),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.kk_imp2 t
                           where not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.kk_imp2 where mahasiswa_id is null)),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select distinct t.kelompok from pg_temp.kk_imp2 t loop
    if not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok) then
      insert into sipintas.kk_kelompok (periode_id, no) values (p_periode_id, g.kelompok);
      n_kel_baru := n_kel_baru + 1;
    end if;
  end loop;
  for g in select * from pg_temp.kk_imp2 t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok Kemah Kerja') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.kk_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kk_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.kk_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kk_anggota a where a.kelompok_id = v_kid));
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.kk_anggota set status = 'aktif' where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    update pg_temp.kk_imp2 set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;
  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp2 t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.kk_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.kk_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp2), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp2),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------- grant
revoke execute on function sipintas.kk_kelola_anggota(uuid, text, jsonb), sipintas.kk_hapus_kelompok(uuid),
  sipintas.kk_koreksi_luas_set(uuid, text) from public, anon;
grant execute on function sipintas.kk_kelola_anggota(uuid, text, jsonb), sipintas.kk_hapus_kelompok(uuid),
  sipintas.kk_koreksi_luas_set(uuid, text) to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
