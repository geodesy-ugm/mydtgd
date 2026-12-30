-- =====================================================================
-- MyDTGD v2.0 - SIPORTO: periksa nama untuk NIM yang sudah dikenal (30 Des 2026)
-- Jalankan setelah 20261230000100_siporto_cek_nim.sql. Aman dijalankan ulang. Tidak mengubah data.
--
-- Latar: bila kolom NIM dan nama di file nilai bergeser, nilai masuk ke mahasiswa lain dan namanya ikut tertimpa tanpa peringatan.
-- 1. siporto.cek_nama(penawaran, [{nim, nama}]): NIM yang sudah dikenal (punya nilai di SIPORTO atau ada di data induk) tetapi
--    namanya di file jelas berbeda, beserta nama tercatat dan NIM lain yang namanya cocok. Hanya memberi tahu; dosen yang memilih.
--    Nama yang disingkat, terpotong, dibalik, atau sedikit salah ketik dianggap orang yang sama dan tidak ditanyakan.
-- 2. siporto.simpan_porto: nama tercatat tidak lagi ditimpa nama di file, kecuali
--    a. mahasiswa itu belum punya nilai di kelas lain,
--    b. nama di file adalah bentuk lebih lengkap dari nama tercatat, atau
--    c. dosen memilih memperbaruinya (p.ganti_nama = daftar NIM, dikirim js/siporto.js).
--    Fungsi yang sedang terpasang ditambal pada satu baris itu saja, sehingga perbaikan akses 19 Des (20261219000100) tetap ada.
--    Bila 20261123000600 atau 20261219000100 dijalankan ulang, jalankan lagi berkas ini.
-- =====================================================================

-- Nama orang yang sama, bila NIM-nya sudah sama? Lebih longgar daripada sp_nama_mirip: cukup satu kata nama yang ditulis,
-- atau ejaannya mirip (koefisien Dice pasangan huruf minimal 0,6; di data asli dua orang berbeda paling tinggi 0,64, umumnya di bawah 0,5).
create or replace function private.sp_nama_cocok(a text, b text)
returns boolean language sql immutable set search_path = '' as $$
  with n as (
    select k.ka, k.kb, array_to_string(k.ka, '') as ra, array_to_string(k.kb, '') as rb
    from (select private.sp_kata(a) as ka, private.sp_kata(b) as kb) k
  ),
  x as (select substr(n.ra, i, 2) as g, count(*) as c from n, generate_series(1, length(n.ra) - 1) i group by 1),
  y as (select substr(n.rb, i, 2) as g, count(*) as c from n, generate_series(1, length(n.rb) - 1) i group by 1)
  select private.sp_nama_mirip(a, b)
      or (cardinality(n.ka) = 1 and length(n.ra) >= 3 and n.ra = any (n.kb))
      or (cardinality(n.kb) = 1 and length(n.rb) >= 3 and n.rb = any (n.ka))
      or coalesce(2.0 * (select sum(least(x.c, y.c)) from x join y on y.g = x.g) / nullif(length(n.ra) + length(n.rb) - 2, 0), 0) >= 0.6
  from n
$$;

-- Isian = bentuk lebih lengkap dari nama tercatat? Terusannya ('Rangga Uji' -> 'Rangga Uji Pratama') atau kepanjangan singkatannya
-- ('R. Uji P.' -> 'Rangga Uji Pratama'). Kata yang disisipkan di tengah tidak dihitung: bisa jadi orang lain.
create or replace function private.sp_nama_lebih_lengkap(p_isian text, p_tercatat text)
returns boolean language sql immutable set search_path = '' as $$
  select length(n.ri) > length(n.rt)
     and (starts_with(n.ri, n.rt)
          or (cardinality(n.ki) = cardinality(n.kt) and not exists (select 1 from unnest(n.ki, n.kt) as q(i, t) where not starts_with(q.i, q.t))))
  from (select k.ki, k.kt, array_to_string(k.ki, '') as ri, array_to_string(k.kt, '') as rt
        from (select private.sp_kata(p_isian) as ki, private.sp_kata(p_tercatat) as kt) k) n
$$;

-- Nama yang disimpan saat NIM sudah ada di siporto.mahasiswa (dipanggil simpan_porto).
create or replace function private.sp_nama_dipakai(p_nim text, p_tercatat text, p_isian text, p_ganti jsonb)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when jsonb_typeof(p_ganti) = 'array' and p_ganti ? p_nim then p_isian
    when not exists (select 1 from siporto.nilai_mahasiswa v where v.nim = p_nim) then p_isian   -- saat mengganti, nilai kelas ini sudah dihapus lebih dulu
    when private.sp_nama_lebih_lengkap(p_isian, p_tercatat) then p_isian
    else p_tercatat end
$$;

create or replace function siporto.cek_nama(p_penawaran uuid, p_mahasiswa jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' set jit = off as $$   -- jit hanya memperlambat kueri sekecil ini
begin
  perform private.sp_cek_boleh();
  if private.sp_boleh_isi(p_penawaran) is null then
    raise exception 'Anda tidak dapat membuat portofolio untuk mata kuliah ini.' using errcode = '42501';
  end if;
  if coalesce(jsonb_typeof(p_mahasiswa), 'null') <> 'array' then return '[]'; end if;
  if jsonb_array_length(p_mahasiswa) > 1000 then raise exception 'Maksimal 1000 mahasiswa per kelas.'; end if;
  return coalesce((
    with isian as (
      select (e.ord - 1)::int as i, upper(regexp_replace(coalesce(e.v ->> 'nim', ''), '\s', '', 'g')) as nim, private.sp_teks(e.v ->> 'nama', 150) as nama,
             private.sp_kata(e.v ->> 'nama') as kata, array_to_string(private.sp_kata(e.v ->> 'nama'), '') as rapat
      from jsonb_array_elements(p_mahasiswa) with ordinality e(v, ord)
    ),
    kenal as materialized (   -- definisi "dikenal" sama dengan siporto.cek_nim
      select z.nim, z.nama, z.induk, left(z.nim, 2) as angk, split_part(z.nim, '/', 3) as fak,
             private.sp_kata(z.nama) as kata, array_to_string(private.sp_kata(z.nama), '') as rapat
      from (select coalesce(s.nim, c.nim) as nim, coalesce(s.nama, o.nama) as nama, c.nim is not null as induk
            from (select m.nim, m.nama from siporto.mahasiswa m where exists (select 1 from siporto.nilai_mahasiswa v where v.nim = m.nim)) s
            full join core.mahasiswa c on c.nim = s.nim
            left join core.orang o on o.id = c.orang_id) z
    ),
    beda as materialized (
      select b.*, k.nama as tercatat, k.induk, k.angk, k.fak
      from isian b join kenal k on k.nim = b.nim
      where b.rapat <> '' and k.rapat <> '' and b.rapat <> k.rapat
        and (not private.sp_nama_cocok(b.nama, k.nama)
             or exists (select 1 from kenal z where z.rapat = b.rapat and z.fak = k.fak))   -- mirip, tetapi persis nama mahasiswa lain
    ),
    persis as materialized (   -- pemilik nama itu (kode fakultas sama)
      select b.i, k.nim, k.nama, k.induk, k.angk = b.angk as seangkatan from beda b join kenal k on k.rapat = b.rapat and k.fak = b.fak and k.nim <> b.nim
    ),
    calon as (   -- tanpa nama yang persis sama: yang namanya mirip; penyaring kata/awalan hanya untuk kecepatan
      select * from persis
      union all
      select b.i, k.nim, k.nama, k.induk, k.angk = b.angk
      from beda b join kenal k on k.fak = b.fak and k.nim <> b.nim and (k.kata && b.kata or starts_with(k.rapat, b.rapat) or starts_with(b.rapat, k.rapat))
      where not exists (select 1 from persis x where x.i = b.i) and private.sp_nama_mirip(b.nama, k.nama)
    ),
    urut as (
      select c.*, row_number() over (partition by c.i order by c.seangkatan desc, c.mk desc, c.nim) as no
      from (select q.*, (select count(distinct v.portofolio_id) from siporto.nilai_mahasiswa v where v.nim = q.nim) as mk from calon q) c
    )
    select jsonb_agg(jsonb_build_object('i', b.i, 'nim', b.nim, 'nama', b.nama, 'tercatat', b.tercatat, 'induk', b.induk,
                                        'mk', (select count(distinct v.portofolio_id) from siporto.nilai_mahasiswa v where v.nim = b.nim),
                                        'mirip', coalesce((select jsonb_agg(jsonb_build_object('nim', u.nim, 'nama', u.nama, 'mk', u.mk, 'induk', u.induk) order by u.no)
                                                           from urut u where u.i = b.i and u.no <= 3), '[]')) order by b.i)
    from beda b), '[]');
end $$;
comment on function siporto.cek_nama(uuid, jsonb) is 'NIM isian nilai yang sudah dikenal tetapi namanya di file berbeda dari yang tercatat (mis. kolom NIM dan nama bergeser). Hanya membaca.';

-- simpan_porto: tambal satu baris pada fungsi yang sedang terpasang
do $$
declare
  v_src text := pg_get_functiondef('siporto.simpan_porto(uuid, text, jsonb, boolean)'::regprocedure);
  v_lama text := 'on conflict (nim) do update set nama = excluded.nama,';
begin
  if position('sp_nama_dipakai' in v_src) > 0 then return; end if;   -- sudah ditambal
  if position(v_lama in v_src) = 0 then
    raise exception 'simpan_porto: baris yang harus ditambal tidak ditemukan. Tidak ada yang diubah.';
  end if;
  execute replace(v_src, v_lama,
    'on conflict (nim) do update set nama = private.sp_nama_dipakai(siporto.mahasiswa.nim, siporto.mahasiswa.nama, excluded.nama, p -> ''ganti_nama''),');
end $$;

revoke all on function siporto.cek_nama(uuid, jsonb) from public, anon;
grant execute on function siporto.cek_nama(uuid, jsonb) to authenticated, service_role;
revoke all on function private.sp_nama_cocok(text, text), private.sp_nama_lebih_lengkap(text, text), private.sp_nama_dipakai(text, text, text, jsonb)
  from public, anon, authenticated;

notify pgrst, 'reload schema';
