-- =====================================================================
-- SIPINTAS Kerja Praktik — kelola anggota kelompok tanpa unggah ulang CSV (24 Nov 2026)
-- Jalankan SETELAH 20261122000200_kp_kinerja_admin.sql. Aman dijalankan ulang.
--
-- Permintaan Calvin (24 Nov 2026): admin KP dapat menambah, mengubah, memindah, menukar, dan
-- mengeluarkan anggota satu kelompok tanpa mengunggah ulang CSV satu angkatan (pola sama dengan PRGG).
--
-- Isi:
--   1. v_kp_anggota + kolom data_kp (mahasiswa dibuat oleh admin/impor KP → nama/email boleh diubah admin KP)
--      dan ada_nilai (sudah punya skor di kelompok ini → tidak bisa dipindah/ditukar/dikeluarkan).
--   2. RPC kp_kelola_anggota(kelompok, aksi, data): tambah | ubah | pindah | tukar | keluarkan.
--      * tambah   {nim, nama?, email?}  — NIM terdaftar cukup NIM-nya; anggota kelompok lain (tanpa nilai) dipindah.
--      * ubah     {mahasiswa_id, status?, keterangan?, nama?, email?}
--      * pindah   {mahasiswa_id, kelompok: nomor}  — nomor yang belum ada dibuat sebagai kelompok baru.
--      * tukar    {mahasiswa_id, dengan: mahasiswa_id anggota kelompok lain di periode yang sama}
--      * keluarkan {mahasiswa_id}  — data mahasiswa tetap ada.
--      Data pembimbing instansi milik mahasiswa (nama/email/bukti/tautan respons Google Form) ikut berpindah.
--      Respons Google Form yang belum tertaut dicocokkan ulang setelah mahasiswa baru ditambahkan.
-- Semua perubahan tercatat di core.audit_log (trigger audit kp_anggota yang sudah ada).
-- =====================================================================

-- ---------------------------------------------------------------- 1. view anggota (kolom baru di akhir)
create or replace view sipintas.v_kp_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.instansi, a.mahasiswa_id, m.nim, m.niu, o.nama, o.email,
       a.urutan, a.status, a.keterangan, a.nilai_tercatat, a.huruf_tercatat,
       coalesce(o.catatan, '') ~ '\mKP\M' as data_kp,
       exists (select 1 from sipintas.kp_penilaian p join sipintas.kp_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
               where p.kelompok_id = a.kelompok_id) as ada_nilai
from sipintas.kp_anggota a
join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

grant select on sipintas.v_kp_anggota to authenticated;

-- ---------------------------------------------------------------- 2. helper
-- Sudah punya skor di kelompok ini?
create or replace function private.kp_anggota_bernilai(p_kelompok uuid, p_mhs uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
                 where p.kelompok_id = p_kelompok and n.mahasiswa_id = p_mhs)
$$;

-- Pindahkan anggota (tanpa nilai) dari satu kelompok ke kelompok lain di periode yang sama,
-- beserta data pembimbing instansinya. Status, keterangan, dan nilai/huruf tercatat ikut.
create or replace function private.kp_pindah_anggota(p_dari uuid, p_ke uuid, p_mhs uuid, p_urutan smallint default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_ang record;
begin
  select a.* into v_ang from sipintas.kp_anggota a where a.kelompok_id = p_dari and a.mahasiswa_id = p_mhs;
  -- data pembimbing instansi (tanpa skor) → penilaian instansi kelompok tujuan
  update sipintas.kp_penilai_instansi pi
     set penilaian_id = tujuan.id
    from sipintas.kp_penilaian asal
    join sipintas.kp_penilaian tujuan on tujuan.kelompok_id = p_ke and tujuan.komponen_id = asal.komponen_id
   where pi.penilaian_id = asal.id and asal.kelompok_id = p_dari and pi.mahasiswa_id = p_mhs
     and not exists (select 1 from sipintas.kp_penilai_instansi x where x.penilaian_id = tujuan.id and x.mahasiswa_id = p_mhs);
  delete from sipintas.kp_penilai_instansi pi using sipintas.kp_penilaian p
   where pi.penilaian_id = p.id and p.kelompok_id = p_dari and pi.mahasiswa_id = p_mhs;
  delete from sipintas.kp_anggota a where a.kelompok_id = p_dari and a.mahasiswa_id = p_mhs;
  insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, status, keterangan, nilai_tercatat, huruf_tercatat)
  values (p_ke, p_mhs, v_ang.periode_id,
          coalesce(p_urutan, (select coalesce(max(a.urutan), 0) + 1 from sipintas.kp_anggota a where a.kelompok_id = p_ke)),
          v_ang.status, v_ang.keterangan, v_ang.nilai_tercatat, v_ang.huruf_tercatat);
end $$;
revoke execute on function private.kp_anggota_bernilai(uuid, uuid), private.kp_pindah_anggota(uuid, uuid, uuid, smallint) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. RPC kelola anggota
create or replace function sipintas.kp_kelola_anggota(p_kelompok_id uuid, p_aksi text, p_data jsonb)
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
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.kp_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kp_periode_terkunci(v_kel.periode_id) then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;

  if p_aksi = 'tambah' then
    v_nim := upper(regexp_replace(coalesce(p_data ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      raise exception 'NIM "%" tidak sesuai format 22/498460/TK/54677.', p_data ->> 'nim' using errcode = '22023';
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
                 where m.niu = split_part(v_nim, '/', 2)
                    or (split_part(m.nim, '/', 1) = split_part(v_nim, '/', 1) and split_part(m.nim, '/', 3) = split_part(v_nim, '/', 3)
                        and split_part(m.nim, '/', 4) = split_part(v_nim, '/', 4)));
      if v_teks is not null then
        raise exception 'NIM % belum terdaftar, tetapi mirip dengan %. Periksa kembali NIM-nya.', v_nim, v_teks using errcode = '22023';
      end if;
      insert into core.orang (email, nama, catatan) values (v_email, v_nama, 'Dibuat oleh admin KP') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, 'S1');
      v_pesan := format('Mahasiswa baru %s – %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    else
      select o.nama into v_nama from core.orang o where o.id = v_mhs;
      v_pesan := format('%s – %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    end if;
    select a.* into v_ang from sipintas.kp_anggota a where a.periode_id = v_kel.periode_id and a.mahasiswa_id = v_mhs;
    if found then
      if v_ang.kelompok_id = p_kelompok_id then
        raise exception '% sudah menjadi anggota kelompok ini.', v_nim using errcode = '23505';
      end if;
      select k.no into v_no from sipintas.kp_kelompok k where k.id = v_ang.kelompok_id;
      if private.kp_anggota_bernilai(v_ang.kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah.', v_nim, v_no using errcode = '23503';
      end if;
      perform private.kp_pindah_anggota(v_ang.kelompok_id, p_kelompok_id, v_mhs);
      v_pesan := format('%s – %s dipindah dari kelompok %s ke kelompok %s.', v_nim, v_nama, v_no, v_kel.no);
    else
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (p_kelompok_id, v_mhs, v_kel.periode_id,
              (select coalesce(max(a.urutan), 0) + 1 from sipintas.kp_anggota a where a.kelompok_id = p_kelompok_id));
    end if;
    -- respons Google Form yang belum tertaut ke siapa pun
    update sipintas.kp_respon_instansi r set mahasiswa_id = v_mhs
     where r.mahasiswa_id is null and private.kp_cocok_nim(r.nim_teks) = v_mhs;
    if found then
      warn := warn || jsonb_build_object('pesan', 'Respons Google Form pembimbing instansi untuk mahasiswa ini ditemukan dan ditautkan; muat di formulir Instansi.');
    end if;
    v_cek := array[p_kelompok_id];

  elsif p_aksi in ('ubah', 'pindah', 'tukar', 'keluarkan') then
    v_mhs := nullif(p_data ->> 'mahasiswa_id', '')::uuid;
    select a.* into v_ang from sipintas.kp_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
    if not found then raise exception 'Mahasiswa ini bukan anggota kelompok %.', v_kel.no using errcode = 'P0002'; end if;
    select o.id, o.nama, o.email, o.catatan, m.nim into v_orang
      from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.id = v_mhs;

    if p_aksi = 'ubah' then
      v_status := coalesce(nullif(p_data ->> 'status', ''), v_ang.status);
      if v_status not in ('aktif', 'mundur') then raise exception 'Status harus aktif atau mundur.' using errcode = '22023'; end if;
      if v_status <> v_ang.status
         or (p_data ? 'keterangan' and nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '') is distinct from v_ang.keterangan) then
        update sipintas.kp_anggota
           set status = v_status,
               keterangan = case when p_data ? 'keterangan' then nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '') else keterangan end
         where kelompok_id = p_kelompok_id and mahasiswa_id = v_mhs;
      end if;
      if p_data ? 'nama' or p_data ? 'email' then
        v_nama  := coalesce(nullif(btrim(regexp_replace(coalesce(p_data ->> 'nama', ''), '\s+', ' ', 'g')), ''), v_orang.nama);
        v_email := case when p_data ? 'email' then nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '') else v_orang.email end;
        if v_nama is distinct from v_orang.nama or v_email is distinct from v_orang.email then
          if coalesce(v_orang.catatan, '') !~ '\mKP\M' then
            raise exception 'Data induk % dikelola superadmin MyDTGD; nama/email tidak dapat diubah dari KP.', v_orang.nim using errcode = '42501';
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
      if private.kp_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah (ubah status menjadi "mundur" bila perlu).', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      select k.id into v_tujuan from sipintas.kp_kelompok k where k.periode_id = v_kel.periode_id and k.no = v_no;
      if v_tujuan is null then
        insert into sipintas.kp_kelompok (periode_id, no) values (v_kel.periode_id, v_no) returning id into v_tujuan;
        warn := warn || jsonb_build_object('pesan', format('Kelompok %s belum ada dan telah dibuat; atur pembimbingnya di tab "Atur pembimbing" dan lengkapi data KP-nya.', v_no));
      end if;
      perform private.kp_pindah_anggota(p_kelompok_id, v_tujuan, v_mhs);
      v_pesan := format('%s – %s dipindah ke kelompok %s.', v_orang.nim, v_orang.nama, v_no);
      v_cek := array[v_tujuan];

    elsif p_aksi = 'tukar' then
      select a.*, k.no, o.nama, m.nim into v_lain
        from sipintas.kp_anggota a join sipintas.kp_kelompok k on k.id = a.kelompok_id
        join core.orang o on o.id = a.mahasiswa_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
       where a.periode_id = v_kel.periode_id and a.mahasiswa_id = nullif(p_data ->> 'dengan', '')::uuid;
      if not found then raise exception 'Mahasiswa penukar tidak ditemukan di periode ini.' using errcode = 'P0002'; end if;
      if v_lain.kelompok_id = p_kelompok_id then raise exception 'Keduanya sudah di kelompok yang sama.' using errcode = '22023'; end if;
      if private.kp_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa ditukar.', v_orang.nim, v_kel.no using errcode = '23503';
      end if;
      if private.kp_anggota_bernilai(v_lain.kelompok_id, v_lain.mahasiswa_id) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa ditukar.', v_lain.nim, v_lain.no using errcode = '23503';
      end if;
      perform private.kp_pindah_anggota(p_kelompok_id, v_lain.kelompok_id, v_mhs, v_lain.urutan);
      perform private.kp_pindah_anggota(v_lain.kelompok_id, p_kelompok_id, v_lain.mahasiswa_id, v_ang.urutan);
      v_pesan := format('%s – %s (kel. %s) ditukar dengan %s – %s (kel. %s).', v_orang.nim, v_orang.nama, v_kel.no, v_lain.nim, v_lain.nama, v_lain.no);
      v_cek := array[p_kelompok_id, v_lain.kelompok_id];

    else  -- keluarkan
      if private.kp_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dikeluarkan. Ubah statusnya menjadi "mundur".', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      delete from sipintas.kp_penilai_instansi pi using sipintas.kp_penilaian p
       where pi.penilaian_id = p.id and p.kelompok_id = p_kelompok_id and pi.mahasiswa_id = v_mhs;
      delete from sipintas.kp_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
      v_pesan := format('%s – %s dikeluarkan dari kelompok %s (data mahasiswa & respons Google Form tetap ada).', v_orang.nim, v_orang.nama, v_kel.no);
    end if;
  else
    raise exception 'Aksi "%" tidak dikenal.', p_aksi using errcode = '22023';
  end if;

  -- kelompok yang menerima anggota baru tetapi nilainya sudah final → perlu dibuka agar anggota itu dapat dinilai
  select string_agg(format('kel. %s %s', x.kelompok_no, x.komponen_nama), ', ' order by x.kelompok_no, x.komponen_urutan) into v_teks
    from sipintas.v_kp_penilaian x where x.kelompok_id = any (v_cek) and x.dikunci;
  if v_teks is not null then
    warn := warn || jsonb_build_object('pesan', format('Penilaian yang sudah final (%s) belum memuat anggota baru; buka kuncinya agar pembimbing dapat melengkapi nilai.', v_teks));
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', v_mhs, 'kelompok_tujuan', v_tujuan);
end $$;

revoke execute on function sipintas.kp_kelola_anggota(uuid, text, jsonb) from public, anon;
grant execute on function sipintas.kp_kelola_anggota(uuid, text, jsonb) to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
