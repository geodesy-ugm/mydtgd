-- =====================================================================
-- MyDTGD v2.0 - SIPORTO: periksa NIM saat dosen mengunggah nilai (30 Des 2026)
-- Jalankan setelah 20261123000800_siporto_semester.sql. Aman dijalankan ulang. Tidak mengubah data.
--
-- Latar: enam mahasiswa pernah tercatat dengan dua NIM karena salah ketik, sehingga nilainya terpecah.
-- siporto.cek_nim(penawaran, [{nim, nama}]) mengembalikan NIM yang BELUM DIKENAL tetapi MIRIP mahasiswa tercatat:
--   1. NIU sama (angkatan, kode fakultas, atau nomor fakultas salah);
--   2. kode + nomor fakultas sama (NIU salah);
--   3. angkatan sama dan namanya sama (NIU dan nomor fakultas sama-sama salah).
-- Dikenal = punya nilai di SIPORTO atau ada di data induk (core.mahasiswa).
-- Hanya memberi tahu: dosen yang memilih NIM mana yang benar (js/siporto.js); simpan_porto tidak berubah.
-- =====================================================================

-- Kata-kata nama, huruf kecil tanpa tanda baca: 'M. Rizki P.' -> {m,rizki,p}
create or replace function private.sp_kata(p text)
returns text[] language sql immutable set search_path = '' as $$
  select regexp_split_to_array(btrim(regexp_replace(lower(coalesce(p, '')), '[^a-z]+', ' ', 'g')), ' ')
$$;

-- Semua kata x ada di y? Singkatan boleh ('muh' atau 'm' untuk 'muhammad'), asal minimal dua kata dan satu kata utuh sama.
create or replace function private.sp_kata_termuat(x text[], y text[])
returns boolean language sql immutable set search_path = '' as $$
  select cardinality(x) >= 2
     and exists (select 1 from unnest(x) i where length(i) >= 3 and i = any (y))
     and not exists (select 1 from unnest(x) i where not exists (select 1 from unnest(y) j where starts_with(j, i)))
$$;

-- Nama orang yang sama? Sama tanpa spasi/tanda baca, terpotong di belakang (minimal 9 huruf), atau disingkat / kata tengahnya hilang.
create or replace function private.sp_nama_mirip(a text, b text)
returns boolean language sql immutable set search_path = '' as $$
  select q.ra <> '' and q.rb <> '' and (
           q.ra = q.rb
           or (least(length(q.ra), length(q.rb)) >= 9 and (starts_with(q.ra, q.rb) or starts_with(q.rb, q.ra)))
           or private.sp_kata_termuat(q.ka, q.kb) or private.sp_kata_termuat(q.kb, q.ka))
  from (select k.ka, k.kb, array_to_string(k.ka, '') as ra, array_to_string(k.kb, '') as rb
        from (select private.sp_kata(a) as ka, private.sp_kata(b) as kb) k) q
$$;

create or replace function siporto.cek_nim(p_penawaran uuid, p_mahasiswa jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_boleh();
  if private.sp_boleh_isi(p_penawaran) is null then
    raise exception 'Anda tidak dapat membuat portofolio untuk mata kuliah ini.' using errcode = '42501';
  end if;
  if coalesce(jsonb_typeof(p_mahasiswa), 'null') <> 'array' then return '[]'; end if;
  if jsonb_array_length(p_mahasiswa) > 1000 then raise exception 'Maksimal 1000 mahasiswa per kelas.'; end if;
  return coalesce((
    with isian as (   -- NIM dinormalkan seperti private.sp_validasi_porto; format yang salah sudah ditolak di sana
      select (e.ord - 1)::int as i, n.nim, private.sp_teks(e.v ->> 'nama', 150) as nama
      from jsonb_array_elements(p_mahasiswa) with ordinality e(v, ord)
      cross join lateral (select upper(regexp_replace(coalesce(e.v ->> 'nim', ''), '\s', '', 'g')) as nim) n
      where n.nim ~ '^[0-9]{2}/[0-9]{4,7}/[A-Z]{2,4}/[0-9]{3,6}$'
    ),
    kenal as materialized (
      select z.nim, z.nama, z.induk, left(z.nim, 2) as angk, split_part(z.nim, '/', 2) as niu, split_part(z.nim, '/', 3) as fak, split_part(z.nim, '/', 4) as nif,
             private.sp_kata(z.nama) as kata, array_to_string(private.sp_kata(z.nama), '') as rapat
      from (select coalesce(s.nim, c.nim) as nim, coalesce(s.nama, o.nama) as nama, c.nim is not null as induk
            from (select m.nim, m.nama from siporto.mahasiswa m where exists (select 1 from siporto.nilai_mahasiswa v where v.nim = m.nim)) s
            full join core.mahasiswa c on c.nim = s.nim
            left join core.orang o on o.id = c.orang_id) z
    ),
    baru as materialized (
      select b.*, left(b.nim, 2) as angk, split_part(b.nim, '/', 2) as niu, split_part(b.nim, '/', 3) as fak, split_part(b.nim, '/', 4) as nif,
             private.sp_kata(b.nama) as kata, array_to_string(private.sp_kata(b.nama), '') as rapat
      from isian b where not exists (select 1 from kenal k where k.nim = b.nim)
    ),
    mirip as (   -- penyaring kata/awalan sebelum sp_nama_mirip hanya untuk kecepatan (syarat perlu, tidak mengubah hasil)
      select b.i, k.nim, k.nama, k.induk, k.niu = b.niu as niu_sama, k.nif = b.nif and k.fak = b.fak as nif_sama, private.sp_nama_mirip(b.nama, k.nama) as nama_sama,
             (select count(distinct v.portofolio_id) from siporto.nilai_mahasiswa v where v.nim = k.nim) as mk
      from baru b join kenal k on k.niu = b.niu or (k.nif = b.nif and k.fak = b.fak)
                                  or (k.angk = b.angk and (k.kata && b.kata or starts_with(k.rapat, b.rapat) or starts_with(b.rapat, k.rapat))
                                      and private.sp_nama_mirip(b.nama, k.nama))
    ),
    urut as (   -- bila ada yang namanya cocok, hanya itu yang ditampilkan
      select m.*, row_number() over (partition by m.i order by m.nama_sama desc, m.niu_sama desc, m.nif_sama desc, m.mk desc, m.nim) as no
      from mirip m where m.nama_sama or not exists (select 1 from mirip x where x.i = m.i and x.nama_sama)
    )
    select jsonb_agg(jsonb_build_object('i', b.i, 'nim', b.nim, 'nama', b.nama, 'mirip', q.daftar) order by b.i)
    from baru b
    join (select u.i, jsonb_agg(jsonb_build_object('nim', u.nim, 'nama', u.nama, 'mk', u.mk, 'induk', u.induk, 'nama_sama', u.nama_sama) order by u.no) as daftar
          from urut u where u.no <= 3 group by u.i) q on q.i = b.i), '[]');
end $$;
comment on function siporto.cek_nim(uuid, jsonb) is 'NIM isian nilai yang belum dikenal tetapi mirip mahasiswa tercatat (kemungkinan salah ketik). Hanya membaca.';

revoke all on function siporto.cek_nim(uuid, jsonb) from public, anon;
grant execute on function siporto.cek_nim(uuid, jsonb) to authenticated, service_role;
revoke all on function private.sp_kata(text), private.sp_kata_termuat(text[], text[]), private.sp_nama_mirip(text, text) from public, anon, authenticated;

notify pgrst, 'reload schema';
