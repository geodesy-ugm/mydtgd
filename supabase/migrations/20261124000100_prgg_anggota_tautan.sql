-- =====================================================================
-- SIPINTAS PRGG — kelola anggota tanpa unggah ulang + tautan dokumen per mata kuliah (24 Nov 2026)
-- Jalankan SETELAH 20261122000300_prgg_mk_kinerja.sql. Aman dijalankan ulang.
--
-- Keputusan Calvin (24 Nov 2026):
--   * Admin PRGG dapat menambah, memindah, mengeluarkan, dan mengubah status anggota satu kelompok
--     tanpa mengunggah ulang CSV satu angkatan. Kelompok berlaku untuk PRGG I dan PRGG II.
--   * Judul topik SATU per kelompok (sama untuk PRGG I & II); TAUTAN dokumen (proposal, laporan,
--     poster, produk) TERPISAH per mata kuliah → tabel baru sipintas.prgg_tautan.
--
-- Isi:
--   1. Tabel prgg_tautan (kelompok × mata kuliah, 6 tautan) + pemindahan tautan lama ke mata kuliah
--      pertama periode itu; kolom link_* di prgg_kelompok dihapus.
--   2. View v_prgg_kelompok & v_prgg_kartu dibuat ulang (tautan kartu = tautan mata kuliah kartu itu);
--      v_prgg_anggota + kolom data_prgg & ada_nilai (petunjuk untuk dialog kelompok).
--   3. RPC prgg_simpan_kelompok(kelompok, data, mk): judul (admin / pembimbing kelompok) dan tautan
--      per mata kuliah (admin / pembimbing mata kuliah itu).
--   4. RPC prgg_kelola_anggota(kelompok, aksi, data): tambah | ubah | pindah | keluarkan.
-- =====================================================================

-- ---------------------------------------------------------------- 1. tabel tautan per mata kuliah
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'prgg_kelompok_id_periode_key') then
    alter table sipintas.prgg_kelompok add constraint prgg_kelompok_id_periode_key unique (id, periode_id);
  end if;
end $$;

create table if not exists sipintas.prgg_tautan (
  kelompok_id           uuid not null,
  mk_id                 integer not null,
  periode_id            uuid not null,
  link_proposal         text check (link_proposal         ~* '^https?://'),
  link_lap_pendahuluan  text check (link_lap_pendahuluan  ~* '^https?://'),
  link_lap_antara       text check (link_lap_antara       ~* '^https?://'),
  link_lap_akhir        text check (link_lap_akhir        ~* '^https?://'),
  link_poster           text check (link_poster           ~* '^https?://'),
  link_produk           text check (link_produk           ~* '^https?://'),
  updated_at            timestamptz not null default now(),
  primary key (kelompok_id, mk_id),
  foreign key (kelompok_id, periode_id) references sipintas.prgg_kelompok (id, periode_id) on delete cascade,
  foreign key (mk_id, periode_id) references sipintas.prgg_mk (id, periode_id) on delete cascade
);
create index if not exists prgg_tautan_periode on sipintas.prgg_tautan (periode_id);
create index if not exists prgg_tautan_mk on sipintas.prgg_tautan (mk_id);

-- Kunci periode juga membekukan tautan
create or replace function private.prgg_cek_terbuka()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_per uuid; j jsonb := to_jsonb(coalesce(new, old));
begin
  if tg_table_name in ('prgg_kelompok', 'prgg_butir', 'prgg_tautan') then
    v_per := (j ->> 'periode_id')::uuid;
  elsif tg_table_name in ('prgg_anggota', 'prgg_penilaian') then
    v_per := private.prgg_periode_kelompok((j ->> 'kelompok_id')::uuid);
  else
    select private.prgg_periode_kelompok(p.kelompok_id) into v_per
    from sipintas.prgg_penilaian p where p.id = (j ->> 'penilaian_id')::uuid;
  end if;
  if private.prgg_periode_terkunci(v_per) and current_setting('mydtgd.prgg_buka', true) is distinct from 'ya' then
    raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000';
  end if;
  return coalesce(new, old);
end $$;

drop trigger if exists trg_prgg_terbuka on sipintas.prgg_tautan;
create trigger trg_prgg_terbuka before insert or update or delete on sipintas.prgg_tautan
  for each row execute function private.prgg_cek_terbuka();
drop trigger if exists trg_upd on sipintas.prgg_tautan;
create trigger trg_upd before update on sipintas.prgg_tautan for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sipintas.prgg_tautan;
create trigger trg_audit after insert or update or delete on sipintas.prgg_tautan
  for each row execute function private.catat_audit('kelompok_id');

alter table sipintas.prgg_tautan enable row level security;
drop policy if exists prgg_tautan_baca on sipintas.prgg_tautan;
create policy prgg_tautan_baca on sipintas.prgg_tautan for select to authenticated
  using ((select private.prgg_pantau()) or kelompok_id in (select private.prgg_kelompok_saya()));
-- tidak ada policy tulis: tautan hanya diubah lewat RPC prgg_simpan_kelompok
revoke all on sipintas.prgg_tautan from public, anon, authenticated;
grant select on sipintas.prgg_tautan to authenticated;
grant all on sipintas.prgg_tautan to service_role;

-- View lama bergantung pada kolom link_* prgg_kelompok → buang dulu, buat ulang di bagian 2
drop view if exists sipintas.v_prgg_kartu;
drop view if exists sipintas.v_prgg_kelompok;

-- Pindahkan tautan lama (satu set per kelompok) ke mata kuliah pertama periode itu, lalu hapus kolomnya
do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'sipintas' and table_name = 'prgg_kelompok' and column_name = 'link_proposal') then
    perform set_config('mydtgd.prgg_buka', 'ya', true);       -- periode terkunci (mis. 2025/2026) tetap ikut dipindah
    insert into sipintas.prgg_tautan (kelompok_id, mk_id, periode_id, link_proposal, link_lap_pendahuluan, link_lap_antara,
                                      link_lap_akhir, link_poster, link_produk)
    select k.id, (select m.id from sipintas.prgg_mk m where m.periode_id = k.periode_id order by m.urutan limit 1), k.periode_id,
           k.link_proposal, k.link_lap_pendahuluan, k.link_lap_antara, k.link_lap_akhir, k.link_poster, k.link_produk
    from sipintas.prgg_kelompok k
    where coalesce(k.link_proposal, k.link_lap_pendahuluan, k.link_lap_antara, k.link_lap_akhir, k.link_poster, k.link_produk) is not null
      and exists (select 1 from sipintas.prgg_mk m where m.periode_id = k.periode_id)
    on conflict (kelompok_id, mk_id) do nothing;
    perform set_config('mydtgd.prgg_buka', '', true);
    alter table sipintas.prgg_kelompok
      drop column link_proposal, drop column link_lap_pendahuluan, drop column link_lap_antara,
      drop column link_lap_akhir, drop column link_poster, drop column link_produk;
  end if;
end $$;

-- ---------------------------------------------------------------- 2. view
create view sipintas.v_prgg_kelompok with (security_invoker = true) as
select kl.id, kl.periode_id, kl.no, kl.judul, kl.catatan, kl.updated_at,
       (select string_agg(distinct v.penilai_nama, '; ') from sipintas.v_prgg_penilaian v
         where v.kelompok_id = kl.id and v.komponen_kode = 'pembimbing') as pembimbing,
       (select jsonb_agg(jsonb_build_object('penilaian_id', v.id, 'mk', v.mk_kode, 'mk_nama', v.mk_nama, 'komponen', v.komponen_kode,
                                            'peran', v.peran_penilai, 'penilai_id', v.penilai_id, 'nama', v.penilai_nama,
                                            'kode', v.penilai_kode, 'status', v.status, 'tanggal', v.tanggal)
                         order by v.mk_urutan, v.komponen_urutan)
          from sipintas.v_prgg_penilaian v where v.kelompok_id = kl.id) as penilai,
       (select jsonb_agg(to_jsonb(t) - 'kelompok_id' - 'periode_id' - 'updated_at' order by t.mk_id)
          from sipintas.prgg_tautan t where t.kelompok_id = kl.id) as tautan,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'mundur')::int as jumlah_mundur
from sipintas.prgg_kelompok kl;

create view sipintas.v_prgg_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       t.link_proposal, t.link_lap_pendahuluan, t.link_lap_antara, t.link_lap_akhir, t.link_poster, t.link_produk,
       (select x.penilai_nama from sipintas.v_prgg_penilaian x
         where x.kelompok_id = v.kelompok_id and x.mk_id = v.mk_id and x.komponen_kode = 'pembimbing') as pembimbing,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status)
                         order by a.urutan nulls last, o.nama)
          from sipintas.prgg_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota
from sipintas.v_prgg_penilaian v
join sipintas.prgg_periode per on per.id = v.periode_id
left join sipintas.prgg_tautan t on t.kelompok_id = v.kelompok_id and t.mk_id = v.mk_id
where v.penilai_id = private.orang_saya() and v.dibuka;

-- Anggota: + data_prgg (mahasiswa dibuat oleh admin/impor PRGG → nama/email boleh diubah admin PRGG)
--          + ada_nilai (sudah punya skor di kelompok ini → tidak bisa dipindah/dikeluarkan)
create or replace view sipintas.v_prgg_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.judul, a.mahasiswa_id, m.nim, o.nama, o.email,
       a.urutan, a.status, a.nilai_tercatat, a.huruf_tercatat, a.catatan,
       coalesce(o.catatan, '') ~* 'PRGG' as data_prgg,
       exists (select 1 from sipintas.prgg_penilaian p join sipintas.prgg_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
               where p.kelompok_id = a.kelompok_id) as ada_nilai
from sipintas.prgg_anggota a
join sipintas.prgg_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

grant select on sipintas.v_prgg_kelompok, sipintas.v_prgg_kartu, sipintas.v_prgg_anggota to authenticated;

-- kolom yang tersisa untuk tulis langsung (admin PRGG, RLS)
revoke insert, update on sipintas.prgg_kelompok from authenticated;
grant insert (periode_id, no, judul, catatan), update (no, judul, catatan), delete on sipintas.prgg_kelompok to authenticated;

-- ---------------------------------------------------------------- 3. simpan judul & tautan
drop function if exists sipintas.prgg_simpan_kelompok(uuid, jsonb);
create or replace function sipintas.prgg_simpan_kelompok(p_kelompok_id uuid, p_data jsonb, p_mk_id integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kel     record;
  v_kol     text;
  v_val     text;
  v_admin   boolean := private.prgg_admin();
  v_link    boolean := false;
begin
  if private.orang_saya() is null then raise exception 'Belum login.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.prgg_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.prgg_periode_terkunci(v_kel.periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if p_mk_id is not null and not exists (select 1 from sipintas.prgg_mk m where m.id = p_mk_id and m.periode_id = v_kel.periode_id) then
    raise exception 'Mata kuliah tidak ada di periode kelompok ini.' using errcode = '22023';
  end if;

  for v_kol, v_val in select key, value #>> '{}' from jsonb_each(p_data) loop
    if v_kol not in ('judul','link_proposal','link_lap_pendahuluan','link_lap_antara','link_lap_akhir','link_poster','link_produk') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_kol using errcode = '22023';
    end if;
    v_val := nullif(btrim(regexp_replace(coalesce(v_val, ''), '\s+', ' ', 'g')), '');
    if v_kol = 'judul' then
      -- judul berlaku untuk semua mata kuliah: admin atau pembimbing kelompok ini (mata kuliah mana pun)
      if not (v_admin or exists (select 1 from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id
                                 where p.kelompok_id = p_kelompok_id and k.kode = 'pembimbing' and p.penilai_id = private.orang_saya())) then
        raise exception 'Hanya admin PRGG atau pembimbing kelompok ini yang dapat mengubah judul.' using errcode = '42501';
      end if;
      if v_val is not null and length(v_val) > 500 then raise exception 'Judul terlalu panjang (maks. 500 karakter).' using errcode = '22023'; end if;
      update sipintas.prgg_kelompok set judul = v_val where id = p_kelompok_id and judul is distinct from v_val;
    else
      if p_mk_id is null then raise exception 'Pilih mata kuliah untuk tautan dokumen.' using errcode = '22023'; end if;
      if not (v_admin or exists (select 1 from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id
                                 where p.kelompok_id = p_kelompok_id and k.mk_id = p_mk_id and k.kode = 'pembimbing'
                                   and p.penilai_id = private.orang_saya())) then
        raise exception 'Hanya admin PRGG atau pembimbing mata kuliah ini yang dapat mengubah tautan.' using errcode = '42501';
      end if;
      if v_val is not null and v_val !~* '^https?://\S+$' then
        raise exception 'Tautan harus diawali http:// atau https:// (tanpa spasi).' using errcode = '22023';
      end if;
      if not v_link then
        insert into sipintas.prgg_tautan (kelompok_id, mk_id, periode_id) values (p_kelompok_id, p_mk_id, v_kel.periode_id)
        on conflict (kelompok_id, mk_id) do nothing;
        v_link := true;
      end if;
      execute format('update sipintas.prgg_tautan set %I = $1 where kelompok_id = $2 and mk_id = $3 and %I is distinct from $1', v_kol, v_kol)
        using v_val, p_kelompok_id, p_mk_id;
    end if;
  end loop;
  -- baris tautan yang kosong semua tidak perlu disimpan
  delete from sipintas.prgg_tautan t where t.kelompok_id = p_kelompok_id and t.mk_id = p_mk_id
    and coalesce(t.link_proposal, t.link_lap_pendahuluan, t.link_lap_antara, t.link_lap_akhir, t.link_poster, t.link_produk) is null;
  return (select to_jsonb(x) from sipintas.v_prgg_kelompok x where x.id = p_kelompok_id);
end $$;

-- ---------------------------------------------------------------- 4. kelola anggota satu kelompok
-- p_aksi:
--   'tambah'    {nim, nama, email}        → mahasiswa baru dibuat bila NIM belum ada (nama wajib); bila ia
--                                            anggota kelompok lain di periode ini, ia dipindah (selama belum bernilai)
--   'ubah'      {mahasiswa_id, status, nama, email}
--                                          → status aktif/mundur; nama/email hanya untuk mahasiswa yang dibuat
--                                            oleh admin/impor PRGG (data induk lain dikelola superadmin)
--   'pindah'    {mahasiswa_id, kelompok}  → ke nomor kelompok lain (dibuat bila belum ada); ditolak bila sudah bernilai
--   'keluarkan' {mahasiswa_id}            → ditolak bila sudah bernilai (tandai "mundur")
create or replace function sipintas.prgg_kelola_anggota(p_kelompok_id uuid, p_aksi text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kel    record;
  v_ang    record;
  v_mhs    uuid;
  v_nim    text;
  v_nama   text;
  v_email  text;
  v_teks   text;
  v_tujuan uuid;
  v_no     int;
  v_pesan  text;
  warn     jsonb := '[]';
  v_status text;
  v_orang  record;
  v_dari   uuid;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.prgg_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.prgg_periode_terkunci(v_kel.periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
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
      insert into core.orang (email, nama, catatan) values (v_email, v_nama, 'Dibuat oleh admin PRGG') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, 'S1');
      v_pesan := format('Mahasiswa baru %s – %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    else
      select o.nama into v_nama from core.orang o where o.id = v_mhs;
      v_pesan := format('%s – %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    end if;
    select a.* into v_ang from sipintas.prgg_anggota a where a.periode_id = v_kel.periode_id and a.mahasiswa_id = v_mhs;
    if found then
      if v_ang.kelompok_id = p_kelompok_id then
        raise exception '% sudah menjadi anggota kelompok ini.', v_nim using errcode = '23505';
      end if;
      select k.no into v_no from sipintas.prgg_kelompok k where k.id = v_ang.kelompok_id;
      if exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                 where p.kelompok_id = v_ang.kelompok_id and n.mahasiswa_id = v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah.', v_nim, v_no using errcode = '23503';
      end if;
      delete from sipintas.prgg_anggota a where a.kelompok_id = v_ang.kelompok_id and a.mahasiswa_id = v_mhs;
      v_pesan := format('%s – %s dipindah dari kelompok %s ke kelompok %s.', v_nim, v_nama, v_no, v_kel.no);
    end if;
    insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
    values (p_kelompok_id, v_mhs, v_kel.periode_id,
            coalesce((select max(a.urutan) from sipintas.prgg_anggota a where a.kelompok_id = p_kelompok_id), 0) + 1);
    v_tujuan := p_kelompok_id;

  elsif p_aksi in ('ubah', 'pindah', 'keluarkan') then
    v_mhs := nullif(p_data ->> 'mahasiswa_id', '')::uuid;
    select a.* into v_ang from sipintas.prgg_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
    if not found then raise exception 'Mahasiswa ini bukan anggota kelompok %.', v_kel.no using errcode = 'P0002'; end if;
    select o.id, o.nama, o.email, o.catatan, m.nim into v_orang
      from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.id = v_mhs;

    if p_aksi = 'ubah' then
      v_status := coalesce(nullif(p_data ->> 'status', ''), v_ang.status);
      if v_status not in ('aktif', 'mundur') then raise exception 'Status harus aktif atau mundur.' using errcode = '22023'; end if;
      if v_status <> v_ang.status then
        update sipintas.prgg_anggota set status = v_status where kelompok_id = p_kelompok_id and mahasiswa_id = v_mhs;
      end if;
      if p_data ? 'nama' or p_data ? 'email' then
        v_nama  := coalesce(nullif(btrim(regexp_replace(coalesce(p_data ->> 'nama', ''), '\s+', ' ', 'g')), ''), v_orang.nama);
        v_email := case when p_data ? 'email' then nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '') else v_orang.email end;
        if v_nama is distinct from v_orang.nama or v_email is distinct from v_orang.email then
          if coalesce(v_orang.catatan, '') !~* 'PRGG' then
            raise exception 'Data induk % dikelola superadmin MyDTGD; nama/email tidak dapat diubah dari PRGG.', v_orang.nim using errcode = '42501';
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
      v_pesan := format('Data %s diperbarui.', v_orang.nim);
      v_tujuan := p_kelompok_id;

    elsif p_aksi = 'pindah' then
      v_teks := btrim(coalesce(p_data ->> 'kelompok', ''));
      if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then raise exception 'Nomor kelompok tujuan tidak valid.' using errcode = '22023'; end if;
      v_no := v_teks::int;
      if v_no = v_kel.no then raise exception 'Mahasiswa sudah di kelompok %.', v_no using errcode = '22023'; end if;
      if exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                 where p.kelompok_id = p_kelompok_id and n.mahasiswa_id = v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah (tandai "mundur" bila perlu).', v_orang.nim, v_kel.no using errcode = '23503';
      end if;
      select k.id into v_tujuan from sipintas.prgg_kelompok k where k.periode_id = v_kel.periode_id and k.no = v_no;
      if v_tujuan is null then
        insert into sipintas.prgg_kelompok (periode_id, no) values (v_kel.periode_id, v_no) returning id into v_tujuan;
        warn := warn || jsonb_build_object('pesan', format('Kelompok %s belum ada dan telah dibuat; atur penilainya di tab "Atur penilai".', v_no));
      end if;
      delete from sipintas.prgg_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, status)
      values (v_tujuan, v_mhs, v_kel.periode_id,
              coalesce((select max(a.urutan) from sipintas.prgg_anggota a where a.kelompok_id = v_tujuan), 0) + 1, v_ang.status);
      v_pesan := format('%s – %s dipindah ke kelompok %s.', v_orang.nim, v_orang.nama, v_no);

    else  -- keluarkan
      if exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                 where p.kelompok_id = p_kelompok_id and n.mahasiswa_id = v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dikeluarkan. Ubah statusnya menjadi "mundur".', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      delete from sipintas.prgg_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
      v_pesan := format('%s – %s dikeluarkan dari kelompok %s (data mahasiswa tetap ada).', v_orang.nim, v_orang.nama, v_kel.no);
    end if;
  else
    raise exception 'Aksi "%" tidak dikenal.', p_aksi using errcode = '22023';
  end if;

  -- penilaian kelompok tujuan yang sudah final perlu dibuka agar anggota baru dapat dinilai
  if p_aksi in ('tambah', 'pindah') or (p_aksi = 'ubah' and v_status = 'aktif' and v_ang.status = 'mundur') then
    select string_agg(distinct x.mk_nama || ' ' || x.peran_penilai, ', ') into v_teks
      from sipintas.v_prgg_penilaian x where x.kelompok_id = v_tujuan and x.dikunci;
    if v_teks is not null then
      warn := warn || jsonb_build_object('pesan', format('Penilaian yang sudah final di kelompok ini (%s) belum memuat mahasiswa ini; buka kuncinya agar penilai dapat melengkapi nilai.', v_teks));
    end if;
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', v_mhs);
end $$;

-- ---------------------------------------------------------------- grant
revoke execute on function sipintas.prgg_simpan_kelompok(uuid, jsonb, integer), sipintas.prgg_kelola_anggota(uuid, text, jsonb) from public, anon;
grant execute on function sipintas.prgg_simpan_kelompok(uuid, jsonb, integer), sipintas.prgg_kelola_anggota(uuid, text, jsonb) to authenticated;
grant execute on all functions in schema sipintas, private to service_role;

-- Pemeriksaan
select p.kode, count(t.*) as kelompok_bertautan from sipintas.prgg_periode p left join sipintas.prgg_tautan t on t.periode_id = p.id group by p.kode order by p.kode;
