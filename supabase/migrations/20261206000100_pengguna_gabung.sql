-- =====================================================================
-- MyDTGD v2.0 — PENGGUNA & AKSES: GABUNGKAN DATA ORANG GANDA (6 Des 2026)
--
-- Masalah: satu orang bisa tercatat dua kali di core.orang karena impor per aplikasi, mis.
--   * "Arya Putra Setianto" dari impor Sistem Asisten (punya email, tanpa profil mahasiswa) dan
--   * "Arya Putra Setianto" dari impor Kemah Kerja (profil mahasiswa + NIM, tanpa email → tidak bisa masuk).
-- core.pa_gabung_orang(utama, duplikat) memindahkan SEMUA data milik duplikat ke data utama lalu menghapus duplikat:
--   1. email (bila utama belum punya) + status login ikut email;
--   2. profil mahasiswa/dosen/tendik/THL/tamu yang hanya dimiliki duplikat;
--      bila keduanya mahasiswa: hanya boleh jenjang sama (mis. NIM salah ketik) dan superadmin memilih NIM yang dipakai;
--      beda jenjang (S1 lalu S2) DITOLAK — itu dua status mahasiswa yang sah, cukup pindahkan email ke data yang aktif;
--   3. akses aplikasi (yang belum dimiliki utama) dan pejabat (email);
--   4. setiap baris di tabel aplikasi mana pun yang merujuk duplikat (dicari otomatis dari foreign key ke core.orang dan
--      core.mahasiswa — saat ini 93 kolom: nilai SIPINTAS, portofolio SIPORTO, logbook, pelanggaran, pesanan ruang, dst.).
-- p_simpan = false → PRATINJAU: semua langkah benar-benar dijalankan lalu dibatalkan, sehingga bentrok (mis. orang yang
-- sama terdaftar dua kali di kelas yang sama) sudah ketahuan sebelum disimpan. Khusus superadmin. Tercatat di audit.
-- Jalankan SETELAH 20261126000200_pengguna_akses.sql. Aman dijalankan ulang.
-- =====================================================================

create or replace function private.pa_gabung_jalankan(p_utama uuid, p_duplikat uuid, p_nim text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  u core.orang; d core.orang; mu core.mahasiswa; md core.mahasiswa;
  r record; n bigint; v_total bigint := 0;
  v_pindah jsonb := '[]'; v_cat text[] := '{}';
  v_tmp constant text := '00/000000/ZZZZ/00000';   -- NIM sementara selama profil berpindah (unik dalam transaksi ini)
  v_kode text;
begin
  select * into u from core.orang where id = p_utama for update;
  select * into d from core.orang where id = p_duplikat for update;
  select * into mu from core.mahasiswa where orang_id = u.id;
  select * into md from core.mahasiswa where orang_id = d.id;

  -- ---------- 1. email & login
  if d.email is not null then
    if u.email is null then
      update core.orang set email = null where id = d.id;
      update core.orang set email = d.email, aktif = d.aktif where id = u.id;
      v_cat := v_cat || format('Email %s dan status login (%s) diambil dari data duplikat.', d.email, case when d.aktif then 'aktif' else 'nonaktif' end);
    else
      v_cat := v_cat || format('Email duplikat %s tidak dipakai (tetap %s).', d.email, u.email);
      if exists (select 1 from core.eksekutif e where e.email = d.email) then
        if exists (select 1 from core.eksekutif e where e.email = u.email) then
          delete from core.eksekutif where email = d.email;
          v_cat := v_cat || format('Pejabat dengan email %s dihapus (data utama sudah pejabat).', d.email);
        else
          update core.eksekutif set email = u.email where email = d.email;
          v_cat := v_cat || format('Pejabat dipindah dari %s ke %s.', d.email, u.email);
        end if;
      end if;
    end if;
  end if;

  -- ---------- 2. profil mahasiswa (dirujuk sipintas.tugas_akhir → harus pindah sebelum duplikat dihapus)
  if md.orang_id is not null then
    if mu.orang_id is null then
      update core.mahasiswa set nim = v_tmp where orang_id = d.id;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi, status)
      values (u.id, md.nim, md.angkatan, md.jenjang, md.prodi, md.status);
      v_cat := v_cat || format('Profil mahasiswa (NIM %s, %s %s, %s) dipindah ke data utama.', md.nim, md.jenjang, md.angkatan, md.status);
    else
      if mu.jenjang is distinct from md.jenjang then
        raise exception 'Keduanya punya profil mahasiswa dengan jenjang berbeda (% % dan % %). Itu dua status mahasiswa yang sah (mis. S1 lalu S2), jadi tidak digabung. Bila tujuannya agar bisa masuk, pindahkan saja email ke data jenjang yang sedang aktif.',
          mu.jenjang, mu.nim, md.jenjang, md.nim using errcode = '22023';
      end if;
      if p_nim is null or p_nim not in (mu.nim, md.nim) then
        raise exception 'Keduanya punya NIM (% dan %). Pilih NIM yang benar.', mu.nim, md.nim using errcode = '22023';
      end if;
      if p_nim = md.nim then
        update core.mahasiswa set nim = v_tmp where orang_id = d.id;
        update core.mahasiswa set nim = md.nim, angkatan = md.angkatan, prodi = coalesce(md.prodi, mu.prodi), status = md.status where orang_id = u.id;
        v_cat := v_cat || format('NIM dipakai %s; NIM %s dibuang.', md.nim, mu.nim);
      else
        v_cat := v_cat || format('NIM dipakai %s; NIM %s dibuang.', mu.nim, md.nim);
      end if;
      update core.orang set catatan = left(concat_ws(' · ', nullif(catatan, ''), 'NIM lain yang pernah tercatat: ' ||
        case when p_nim = md.nim then mu.nim else md.nim end), 1000) where id = u.id;
    end if;
  end if;

  -- ---------- 3. profil lain (dosen: kode unik → dikosongkan dulu di duplikat)
  if exists (select 1 from core.dosen where orang_id = d.id) then
    if exists (select 1 from core.dosen where orang_id = u.id) then
      v_cat := v_cat || 'Keduanya dosen: profil dosen data utama dipertahankan.'::text;
    else
      select kode_dosen into v_kode from core.dosen where orang_id = d.id;
      update core.dosen set kode_dosen = null where orang_id = d.id;
      insert into core.dosen (orang_id, kode_dosen, nama_gelar, nip, kbk, lab, prodi_homebase, status)
      select u.id, v_kode, nama_gelar, nip, kbk, lab, prodi_homebase, status from core.dosen where orang_id = d.id;
      v_cat := v_cat || 'Profil dosen dipindah ke data utama.'::text;
    end if;
  end if;
  insert into core.tendik (orang_id, nip, jabatan, status) select u.id, nip, jabatan, status from core.tendik where orang_id = d.id
  on conflict (orang_id) do nothing;
  if found then v_cat := v_cat || 'Profil tendik dipindah ke data utama.'::text; end if;
  insert into core.thl (orang_id, no_hp, unit, periode_kontrak, status) select u.id, no_hp, unit, periode_kontrak, status from core.thl where orang_id = d.id
  on conflict (orang_id) do nothing;
  if found then v_cat := v_cat || 'Profil THL dipindah ke data utama.'::text; end if;
  insert into core.tamu (orang_id, nama_gelar, instansi, keperluan, berlaku_sampai)
  select u.id, nama_gelar, instansi, keperluan, berlaku_sampai from core.tamu where orang_id = d.id
  on conflict (orang_id) do nothing;
  if found then v_cat := v_cat || 'Profil tamu dipindah ke data utama.'::text; end if;

  -- ---------- 4. akses aplikasi (yang sudah dimiliki utama dipertahankan)
  for r in select a.* from core.akses a where a.orang_id = d.id loop
    if exists (select 1 from core.akses x where x.orang_id = u.id and x.aplikasi_id = r.aplikasi_id) then
      v_cat := v_cat || format('Akses %s duplikat (%s) tidak dipakai; data utama sudah punya akses %s.', r.aplikasi_id, r.level,
        (select x.level from core.akses x where x.orang_id = u.id and x.aplikasi_id = r.aplikasi_id));
    else
      insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, berlaku_sampai, catatan, diberikan_oleh, cakupan)
      values (u.id, r.aplikasi_id, r.level, r.peran_khusus, r.berlaku_sampai, r.catatan, r.diberikan_oleh, r.cakupan);
      v_cat := v_cat || format('Akses %s (%s) dipindah.', r.aplikasi_id, r.level);
    end if;
  end loop;

  -- ---------- 5. semua tabel aplikasi yang merujuk duplikat (dicari dari foreign key)
  for r in
    select c.conrelid::regclass as tabel, a.attname as kolom, n2.nspname as skema, cl.relname as nama,
           exists (select 1 from pg_constraint k where k.conrelid = c.conrelid and k.contype in ('p','u') and k.conkey = c.conkey) as satu_satu
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    join pg_class cl on cl.oid = c.conrelid
    join pg_namespace n2 on n2.oid = cl.relnamespace
    where c.contype = 'f' and cardinality(c.conkey) = 1
      and c.confrelid in ('core.orang'::regclass, 'core.mahasiswa'::regclass)
      and not (n2.nspname = 'core' and cl.relname in ('dosen','tendik','mahasiswa','thl','tamu')
               or (n2.nspname = 'core' and cl.relname = 'akses' and a.attname = 'orang_id'))
    order by 3, 4, 2
  loop
    -- Tabel satu-baris-per-orang (kolom ini sendiri unik, mis. profil THL Sistem Asisten): bila data utama sudah punya
    -- barisnya, baris duplikat dibuang (dilaporkan di pratinjau) agar tidak bentrok.
    if r.satu_satu then
      execute format('delete from %s where %I = $2 and exists (select 1 from %s x where x.%I = $1)', r.tabel, r.kolom, r.tabel, r.kolom)
        using u.id, d.id;
      get diagnostics n = row_count;
      if n > 0 then
        v_cat := v_cat || format('%s.%s: data utama sudah punya baris sendiri; baris milik duplikat dibuang.', r.skema, r.nama);
      end if;
    end if;
    execute format('update %s set %I = $1 where %I = $2', r.tabel, r.kolom, r.kolom) using u.id, d.id;
    get diagnostics n = row_count;
    if n > 0 then
      v_pindah := v_pindah || jsonb_build_object('tabel', r.skema || '.' || r.nama, 'kolom', r.kolom, 'baris', n);
      v_total := v_total + n;
    end if;
  end loop;

  -- ---------- 6. hapus duplikat (profil & akses sisa ikut terhapus) + catat di data utama
  delete from core.mahasiswa where orang_id = d.id;
  delete from core.orang where id = d.id;
  update core.orang set catatan = left(concat_ws(' · ', nullif(catatan, ''),
         format('Digabung dengan data ganda "%s"%s pada %s', d.nama, coalesce(' (' || d.email || ')', ''), to_char(now() at time zone 'Asia/Jakarta', 'DD-MM-YYYY'))), 1000)
  where id = u.id;

  return jsonb_build_object('pindah', v_pindah, 'total_baris', v_total, 'catatan', to_jsonb(v_cat));
end $$;

create or replace function core.pa_gabung_orang(p_utama uuid, p_duplikat uuid, p_simpan boolean default false, p_nim text default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v jsonb; u core.orang; d core.orang; v_tabel text; v_kendala text; v_pesan text; v_skema text;
begin
  perform private.pa_wajib_superadmin();
  if p_utama is null or p_duplikat is null or p_utama = p_duplikat then
    raise exception 'Pilih dua data orang yang berbeda.' using errcode = '22023';
  end if;
  select * into u from core.orang where id = p_utama;
  select * into d from core.orang where id = p_duplikat;
  if u.id is null or d.id is null then raise exception 'Data orang tidak ditemukan (mungkin sudah digabung).' using errcode = 'P0002'; end if;
  if d.id = private.orang_saya() then
    raise exception 'Akun Anda sendiri tidak bisa menjadi data yang dihapus; jadikan akun Anda sebagai data utama.' using errcode = '42501';
  end if;

  begin
    v := private.pa_gabung_jalankan(p_utama, p_duplikat, p_nim);
    if not p_simpan then
      raise exception 'pratinjau' using errcode = 'P0099';   -- batalkan semua perubahan; hasil v tetap tersimpan di variabel
    end if;
  exception
    when sqlstate 'P0099' then null;
    when unique_violation then
      get stacked diagnostics v_tabel = table_name, v_kendala = constraint_name, v_pesan = message_text, v_skema = schema_name;
      v_tabel := concat_ws('.', nullif(v_skema, ''), v_tabel);
      raise exception 'Tidak bisa digabung: kedua data sama-sama tercatat di % (%), sehingga akan menjadi ganda. Hapus salah satu catatan itu di aplikasinya, lalu coba lagi.',
        coalesce(v_tabel, '?'), coalesce(v_kendala, v_pesan) using errcode = '23505';
  end;

  return v || jsonb_build_object('disimpan', p_simpan,
    'utama', jsonb_build_object('id', u.id, 'nama', u.nama, 'email', u.email),
    'duplikat', jsonb_build_object('id', d.id, 'nama', d.nama, 'email', d.email));
end $$;

revoke all on function private.pa_gabung_jalankan(uuid, uuid, text), core.pa_gabung_orang(uuid, uuid, boolean, text) from public, anon;
grant execute on function core.pa_gabung_orang(uuid, uuid, boolean, text) to authenticated;
