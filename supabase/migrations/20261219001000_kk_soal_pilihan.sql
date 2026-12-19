-- =====================================================================
-- SIPINTAS Kemah Kerja - soal pilihan Pre-test Alat (19 Des 2026)
-- Jalankan SETELAH 20261124001000_kk_kelola_anggota_luas.sql. Aman dijalankan ulang.
--
-- Permintaan Calvin (19 Des 2026):
--   Pre-test Alat punya dua butir "Soal pilihan pertama/kedua (a/b/c/d)". Penguji dapat MENCATAT
--   soal pilihan yang dipakai untuk setiap mahasiswa (opsional; yang wajib tetap skornya), supaya
--   terlihat soal mana yang belum diujikan di kelompok itu, dan keempat pilihan soal lebih menonjol.
--
-- Isi:
--   1. kk_butir.pilihan (jsonb, opsional): daftar soal pilihan [{kode, label, singkat}] untuk satu butir.
--      Diisi untuk butir "Soal pilihan ..." komponen pretest di SEMUA periode. kk_buat_periode ikut menyalin.
--   2. Tabel kk_pilihan (penilaian x mahasiswa x butir -> kode soal). Dibaca seperti kk_nilai (RLS set-based),
--      ditulis hanya lewat RPC kk_kirim_nilai; ikut terkunci bila periode dikunci; tercatat di audit log.
--      Baris pilihan mahasiswa ikut terhapus bila ia dikeluarkan/dipindah dari kelompok.
--   3. kk_kirim_nilai(p_penilaian_id, p_skor, p_final, p_tanggal, p_pilihan jsonb default null)
--      p_pilihan = { "<mahasiswa_id>": { "<butir_id>": "a" | null } }  (null / "" = hapus pilihan).
--      Validasi: butir harus punya daftar pilihan, kode harus ada di daftar, satu mahasiswa tidak boleh
--      mendapat soal yang sama di dua butir pilihan komponen yang sama.
--      Pemanggilan lama (tanpa p_pilihan) tetap berjalan dan tidak mengubah pilihan yang tersimpan.
-- File ini murni ASCII.
-- =====================================================================

-- ---------------------------------------------------------------- 1. daftar soal pilihan per butir
alter table sipintas.kk_butir add column if not exists pilihan jsonb;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'kk_butir_pilihan_larik') then
    alter table sipintas.kk_butir add constraint kk_butir_pilihan_larik
      check (pilihan is null or (jsonb_typeof(pilihan) = 'array' and jsonb_array_length(pilihan) between 2 and 12));
  end if;
end $$;
comment on column sipintas.kk_butir.pilihan is
  'Opsional: daftar soal pilihan [{kode, label, singkat}] yang dapat dicatat penilai per mahasiswa (tabel kk_pilihan).';

update sipintas.kk_butir b
   set pilihan = '[{"kode":"a","label":"Setting satuan dan setting pengukuran","singkat":"Setting satuan & pengukuran"},
                   {"kode":"b","label":"Cek alat/kalibrasi (kolimasi, indeks vertikal, konstanta jarak)","singkat":"Cek alat/kalibrasi"},
                   {"kode":"c","label":"Pengukuran sudut dan jarak","singkat":"Sudut & jarak"},
                   {"kode":"d","label":"Pengukuran detil dan manajemen data perekaman","singkat":"Detil & data rekaman"}]'::jsonb
  from sipintas.kk_komponen k
 where k.id = b.komponen_id and k.kode = 'pretest' and b.uraian ilike 'soal pilihan%' and b.pilihan is null;

-- ---------------------------------------------------------------- 2. tabel pilihan per mahasiswa
create table if not exists sipintas.kk_pilihan (
  penilaian_id  uuid not null references sipintas.kk_penilaian(id) on delete cascade,
  mahasiswa_id  uuid not null references core.orang(id),
  butir_id      integer not null references sipintas.kk_butir(id) on delete cascade,
  kode          text not null check (kode ~ '^[a-z0-9]{1,3}$'),
  updated_at    timestamptz not null default now(),
  primary key (penilaian_id, mahasiswa_id, butir_id)
);
create index if not exists kk_pilihan_mhs on sipintas.kk_pilihan (mahasiswa_id);

alter table sipintas.kk_pilihan enable row level security;
drop policy if exists kk_pilihan_baca on sipintas.kk_pilihan;
create policy kk_pilihan_baca on sipintas.kk_pilihan for select to authenticated
  using ((select private.kk_pantau()) or penilaian_id in (select private.kk_penilaian_saya()));
revoke all on sipintas.kk_pilihan from public, anon, authenticated;
grant select on sipintas.kk_pilihan to authenticated;
grant all on sipintas.kk_pilihan to service_role;

drop trigger if exists trg_audit on sipintas.kk_pilihan;
create trigger trg_audit after insert or update or delete on sipintas.kk_pilihan
  for each row execute function private.catat_audit('penilaian_id');
drop trigger if exists trg_kk_terbuka on sipintas.kk_pilihan;
create trigger trg_kk_terbuka before insert or update or delete on sipintas.kk_pilihan
  for each row execute function private.kk_cek_terbuka();

-- Anggota dikeluarkan / dipindah dari kelompok -> catatan soal pilihannya di kelompok lama dihapus.
create or replace function private.kk_hapus_pilihan_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from sipintas.kk_pilihan x using sipintas.kk_penilaian p
   where x.penilaian_id = p.id and p.kelompok_id = old.kelompok_id and x.mahasiswa_id = old.mahasiswa_id;
  return old;
end $$;
revoke execute on function private.kk_hapus_pilihan_anggota() from public, anon, authenticated;
drop trigger if exists trg_kk_anggota_pilihan on sipintas.kk_anggota;
create trigger trg_kk_anggota_pilihan after delete on sipintas.kk_anggota
  for each row execute function private.kk_hapus_pilihan_anggota();

-- ---------------------------------------------------------------- 3. kk_kirim_nilai + p_pilihan
drop function if exists sipintas.kk_kirim_nilai(uuid, jsonb, boolean, date);
create or replace function sipintas.kk_kirim_nilai(
  p_penilaian_id uuid, p_skor jsonb, p_final boolean default false, p_tanggal date default null,
  p_pilihan jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_admin boolean := private.kk_admin();
  v       record;
  m       record;
  b       record;
  v_mhs   uuid;
  v_butir integer;
  v_skor  numeric;
  v_kurang integer;
  v_kode  text;
  v_daftar jsonb;
  v_ganda text;
begin
  if v_me is null then raise exception 'Belum login.' using errcode = '42501'; end if;

  select p.*, k.pengisi, k.dibuka, k.periode_id, per.dikunci as per_dikunci
    into v
  from sipintas.kk_penilaian p
  join sipintas.kk_komponen k on k.id = p.komponen_id
  join sipintas.kk_periode per on per.id = k.periode_id
  where p.id = p_penilaian_id
  for update of p;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;

  if not v_admin then
    if v.pengisi <> 'penilai' or v.penilai_id is distinct from v_me then
      raise exception 'Anda bukan penilai kelompok ini untuk komponen tersebut.' using errcode = '42501';
    end if;
    if not v.dibuka then raise exception 'Penilaian komponen ini belum/tidak dibuka.' using errcode = '55000'; end if;
  end if;
  if v.per_dikunci then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if v.dikunci then raise exception 'Nilai sudah final. Minta admin KK membuka kunci bila perlu diubah.' using errcode = '55000'; end if;
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;
  if p_pilihan is not null and jsonb_typeof(p_pilihan) not in ('object', 'null') then
    raise exception 'Format soal pilihan tidak valid.' using errcode = '22023';
  end if;

  for m in select key, value from jsonb_each(p_skor) loop
    begin v_mhs := m.key::uuid;
    exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
    if not exists (select 1 from sipintas.kk_anggota a
                   where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
      raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
    end if;
    if jsonb_typeof(m.value) <> 'object' then raise exception 'Format skor tidak valid.' using errcode = '22023'; end if;

    for b in select key, value from jsonb_each(m.value) loop
      begin v_butir := b.key::integer;
      exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kk_butir x where x.id = v_butir and x.komponen_id = v.komponen_id) then
        raise exception 'Butir % bukan bagian komponen ini.', b.key using errcode = '22023';
      end if;
      if b.value is null or jsonb_typeof(b.value) = 'null' or (jsonb_typeof(b.value) = 'string' and btrim(b.value #>> '{}') = '') then
        delete from sipintas.kk_nilai n where n.penilaian_id = v.id and n.mahasiswa_id = v_mhs and n.butir_id = v_butir;
        continue;
      end if;
      begin v_skor := (b.value #>> '{}')::numeric;
      exception when others then raise exception 'Skor harus angka 0-100.' using errcode = '22023'; end;
      if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus 0-100 (ditemukan %).', v_skor using errcode = '22023'; end if;
      insert into sipintas.kk_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      values (v.id, v_mhs, v_butir, round(v_skor, 2))
      on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    end loop;
  end loop;

  -- soal pilihan (opsional)
  if p_pilihan is not null and jsonb_typeof(p_pilihan) = 'object' then
    for m in select key, value from jsonb_each(p_pilihan) loop
      begin v_mhs := m.key::uuid;
      exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kk_anggota a
                     where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
        raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
      end if;
      if jsonb_typeof(m.value) <> 'object' then raise exception 'Format soal pilihan tidak valid.' using errcode = '22023'; end if;
      for b in select key, value from jsonb_each(m.value) loop
        begin v_butir := b.key::integer;
        exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
        select x.pilihan into v_daftar from sipintas.kk_butir x where x.id = v_butir and x.komponen_id = v.komponen_id;
        if not found then raise exception 'Butir % bukan bagian komponen ini.', b.key using errcode = '22023'; end if;
        if v_daftar is null then raise exception 'Butir % tidak memiliki soal pilihan.', b.key using errcode = '22023'; end if;
        v_kode := case when jsonb_typeof(b.value) = 'string' then lower(btrim(b.value #>> '{}')) end;
        if b.value is null or jsonb_typeof(b.value) = 'null' or v_kode = '' then
          delete from sipintas.kk_pilihan x where x.penilaian_id = v.id and x.mahasiswa_id = v_mhs and x.butir_id = v_butir;
          continue;
        end if;
        if v_kode is null or not exists (select 1 from jsonb_array_elements(v_daftar) e where e ->> 'kode' = v_kode) then
          raise exception 'Soal pilihan "%" tidak tersedia untuk butir ini.', b.value #>> '{}' using errcode = '22023';
        end if;
        insert into sipintas.kk_pilihan (penilaian_id, mahasiswa_id, butir_id, kode)
        values (v.id, v_mhs, v_butir, v_kode)
        on conflict (penilaian_id, mahasiswa_id, butir_id) do update set kode = excluded.kode, updated_at = now()
        where sipintas.kk_pilihan.kode is distinct from excluded.kode;
      end loop;
    end loop;
    select string_agg(distinct format('%s (soal %s)', o.nama, x.kode), ', ') into v_ganda
      from sipintas.kk_pilihan x join core.orang o on o.id = x.mahasiswa_id
     where x.penilaian_id = v.id
     group by x.mahasiswa_id, x.kode having count(*) > 1;
    if v_ganda is not null then
      raise exception 'Soal pilihan yang sama dipilih dua kali untuk %. Pilih soal yang berbeda.', v_ganda using errcode = '22023';
    end if;
  end if;

  if p_final then
    select count(*) into v_kurang
    from sipintas.kk_anggota a
    cross join sipintas.kk_butir bt
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and bt.komponen_id = v.komponen_id
      and not exists (select 1 from sipintas.kk_nilai n
                      where n.penilaian_id = v.id and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bt.id);
    if v_kurang > 0 then
      raise exception 'Masih ada % skor kosong. Lengkapi semua butir untuk semua anggota sebelum mengirim.', v_kurang
        using errcode = '22023';
    end if;
  end if;

  update sipintas.kk_penilaian set
    dikunci    = p_final,
    dikirim_at = case when p_final then now() else dikirim_at end,
    tanggal    = case when p_final then coalesce(p_tanggal, tanggal, private.kk_hari_ini()) else coalesce(p_tanggal, tanggal) end,
    diisi_oleh = v_me,
    sumber     = case when v.penilai_id is not null and v.penilai_id = v_me then 'sipintas' else 'admin' end
  where id = v.id;

  return (select to_jsonb(x) from sipintas.v_kk_penilaian x where x.id = v.id);
end $$;

revoke execute on function sipintas.kk_kirim_nilai(uuid, jsonb, boolean, date, jsonb) from public, anon;
grant execute on function sipintas.kk_kirim_nilai(uuid, jsonb, boolean, date, jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------- 4. periode baru ikut menyalin daftar pilihan
create or replace function sipintas.kk_buat_periode(
  p_kode text, p_nama text, p_salin_dari uuid default null, p_semester text default null,
  p_tanggal_mulai date default null, p_tanggal_selesai date default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_src uuid := p_salin_dari; k record; v_k integer;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  insert into sipintas.kk_periode (kode, nama, semester, tanggal_mulai, tanggal_selesai)
  values (btrim(p_kode), btrim(p_nama), p_semester, p_tanggal_mulai, p_tanggal_selesai)
  returning id into v_id;
  if v_src is null then
    select p.id into v_src from sipintas.kk_periode p where p.id <> v_id
    order by coalesce(p.tanggal_mulai, p.created_at::date) desc, p.created_at desc limit 1;
  end if;
  for k in select * from sipintas.kk_komponen where periode_id = v_src order by urutan loop
    insert into sipintas.kk_komponen (periode_id, kode, nama, grup, urutan, bobot, pengisi, peran_penilai, dibuka, petunjuk)
    values (v_id, k.kode, k.nama, k.grup, k.urutan, k.bobot, k.pengisi, k.peran_penilai, false, k.petunjuk)
    returning id into v_k;
    insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot, pilihan)
    select v_k, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.bobot, b.pilihan from sipintas.kk_butir b where b.komponen_id = k.id;
  end loop;
  return v_id;
end $$;
