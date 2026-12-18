-- Uji 20261206000100_pengguna_gabung.sql pada DB uji "t" (db_lengkap.sh + migrasi 202611xx/202612xx + impor 17 Sistem Asisten
-- + penyamaan 21). Kasus nyata dari data: Arya (email vs NIM), Krishna (THL vs mahasiswa S2), Flacintya (NIM salah ketik),
-- Iman (S1 lalu S2 → ditolak), Natasha (dua email). Satu transaksi lalu ROLLBACK.
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/19_uji_pengguna_gabung.sql
begin;
create temp table _hasil (no serial, uji text, ok boolean, ket text);
grant all on _hasil to authenticated; grant usage, select on sequence _hasil_no_seq to authenticated;
create or replace function pg_temp.sebagai(p_email text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, true); $$;
create or replace function pg_temp.cek(p_uji text, p_ok boolean, p_ket text default null) returns void language sql as $$
  insert into _hasil (uji, ok, ket) values (p_uji, coalesce(p_ok, false), p_ket); $$;
create or replace function pg_temp.gagal(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return null; exception when others then return sqlerrm; end $$;

create temp table _id as select
  (select id from core.orang where email = 'aryaputrasetianto@mail.ugm.ac.id') arya_e,
  (select orang_id from core.mahasiswa where nim = '23/521212/TK/57490') arya_m,
  (select id from core.orang where email = 'krishna.dut2002@mail.ugm.ac.id') kris_e,
  (select orang_id from core.mahasiswa where nim = '24/541050/PTK/15928') kris_m,
  (select id from core.orang where email = 'flacintyapreviarhardianaputri@mail.ugm.ac.id') fla_e,
  (select orang_id from core.mahasiswa where nim = '22/503569/TK/54869') fla_m,
  (select id from core.orang where email = 'imantaufiqqurrahman@mail.ugm.ac.id') iman_e,
  (select orang_id from core.mahasiswa where nim = '25/569788/PTK/16971') iman_m,
  (select id from core.orang where email = 'natasha.dev2003@mail.ugm.ac.id') nat_ugm,
  (select id from core.orang where email = 'definitelynatasha@gmail.com') nat_gmail,
  (select id from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id') calvin;
grant select on _id to authenticated;
create temp table _r (k text, j jsonb); grant all on _r to authenticated;
select pg_temp.cek('data uji ditemukan (9 kasus nyata)', (select num_nonnulls(arya_e, arya_m, kris_e, kris_m, fla_e, fla_m, iman_e, iman_m, nat_ugm, nat_gmail) = 10 from _id));
create temp table _n0 as select (select count(*) from sipintas.kk_nilai where mahasiswa_id = (select arya_m from _id)) kk_nilai;
grant select on _n0 to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------- hak & validasi
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek('non-superadmin ditolak', pg_temp.gagal('select core.pa_gabung_orang((select arya_e from _id), (select arya_m from _id))') ~ 'Hanya superadmin');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek('orang yang sama ditolak', pg_temp.gagal('select core.pa_gabung_orang((select arya_e from _id), (select arya_e from _id))') ~ 'berbeda');
select pg_temp.cek('akun sendiri tidak boleh jadi duplikat', pg_temp.gagal('select core.pa_gabung_orang((select arya_e from _id), (select calvin from _id))') ~ 'Akun Anda sendiri');

-- ---------------------------------------------------------------- Arya: pratinjau tidak mengubah apa pun
insert into _r select 'arya_p', core.pa_gabung_orang((select arya_e from _id), (select arya_m from _id), false);
select pg_temp.cek('pratinjau Arya: 52 baris dipindah (KK, KP) + profil mahasiswa',
  (select (j ->> 'total_baris')::int from _r where k = 'arya_p') = (select kk_nilai from _n0) + 3
  and (select j -> 'catatan' ->> 0 from _r where k = 'arya_p') ~ 'Profil mahasiswa \(NIM 23/521212/TK/57490', (select j::text from _r where k = 'arya_p'));
select pg_temp.cek('pratinjau tidak menyimpan (dua data masih ada, nilai KK masih di duplikat)',
  (select count(*) from core.orang where id in ((select arya_e from _id), (select arya_m from _id))) = 2
  and (select count(*) from sipintas.kk_nilai where mahasiswa_id = (select arya_m from _id)) = (select kk_nilai from _n0));

-- ---------------------------------------------------------------- Arya: simpan
select core.pa_gabung_orang((select arya_e from _id), (select arya_m from _id), true);
select pg_temp.cek('Arya: satu orang, email + NIM, jenis mahasiswa, login aktif',
  (select count(*) from core.orang where lower(nama) = 'arya putra setianto') = 1
  and exists (select 1 from core.orang o join core.mahasiswa m on m.orang_id = o.id
              where o.id = (select arya_e from _id) and m.nim = '23/521212/TK/57490' and o.aktif)
  and private.pa_jenis_orang((select arya_e from _id)) = array['mahasiswa']);
select pg_temp.cek('Arya: nilai KK & KP ikut pindah, duplikat terhapus',
  (select count(*) from sipintas.kk_nilai where mahasiswa_id = (select arya_e from _id)) = (select kk_nilai from _n0)
  and not exists (select 1 from core.orang where id = (select arya_m from _id))
  and exists (select 1 from sipintas.kp_anggota where mahasiswa_id = (select arya_e from _id)));
select pg_temp.cek('Arya: catatan penggabungan + audit atas nama superadmin',
  (select catatan from core.orang where id = (select arya_e from _id)) ~ 'Digabung dengan data ganda'
  and exists (select 1 from core.audit_log where tabel = 'orang' and aksi = 'DELETE' and baris_id = (select arya_m from _id)::text and aktor_email = 'calvin.wijaya@mail.ugm.ac.id'));
reset role; select pg_temp.sebagai('aryaputrasetianto@mail.ugm.ac.id'); set local role authenticated;
select pg_temp.cek('Arya kini login sebagai mahasiswa (Sistem Asisten, Dokumen, Lapor)',
  (core.portal_saya() ->> 'peran') = 'mahasiswa' and jsonb_array_length(core.portal_saya() -> 'apps') = 3);
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek('menggabung lagi duplikat yang sudah hilang → pesan jelas',
  pg_temp.gagal('select core.pa_gabung_orang((select arya_e from _id), (select arya_m from _id))') ~ 'sudah digabung');

-- ---------------------------------------------------------------- Krishna: THL + mahasiswa S2 → satu orang dua jenis
select core.pa_gabung_orang((select kris_e from _id), (select kris_m from _id), true);
select pg_temp.cek('Krishna: THL + mahasiswa S2 dalam satu orang',
  private.pa_jenis_orang((select kris_e from _id)) @> array['thl','mahasiswa']
  and exists (select 1 from core.akses where orang_id = (select kris_e from _id) and aplikasi_id = 'sigma'));

-- ---------------------------------------------------------------- Flacintya: dua NIM S1 (salah ketik) → wajib pilih NIM
select pg_temp.cek('dua NIM jenjang sama tanpa pilihan → minta pilih NIM',
  pg_temp.gagal('select core.pa_gabung_orang((select fla_e from _id), (select fla_m from _id), false)') ~ 'Pilih NIM yang benar');
select core.pa_gabung_orang((select fla_e from _id), (select fla_m from _id), true, '22/503569/TK/54869');
select pg_temp.cek('NIM pilihan (milik duplikat) dipakai; NIM lain dicatat; data SIPINTAS ikut',
  (select nim from core.mahasiswa where orang_id = (select fla_e from _id)) = '22/503569/TK/54869'
  and (select catatan from core.orang where id = (select fla_e from _id)) ~ 'NIM lain yang pernah tercatat: 22/502569/TK/54869'
  and not exists (select 1 from core.mahasiswa where nim like '00/000000%')
  and not exists (select 1 from sipintas.tugas_akhir where mahasiswa_id = (select fla_m from _id)));

-- ---------------------------------------------------------------- Iman: S1 lalu S2 → ditolak (dua status sah)
select pg_temp.cek('S1 + S2 beda jenjang ditolak dengan saran pindahkan email',
  pg_temp.gagal('select core.pa_gabung_orang((select iman_e from _id), (select iman_m from _id), false)') ~ 'jenjang berbeda.*pindahkan saja email');

-- ---------------------------------------------------------------- Natasha: dua email → email utama dipertahankan
insert into _r select 'nat', core.pa_gabung_orang((select nat_ugm from _id), (select nat_gmail from _id), true);
select pg_temp.cek('tabel satu-baris-per-orang (profil THL Sistem Asisten): baris duplikat dibuang & dilaporkan',
  (select j -> 'catatan' from _r where k = 'nat')::text ~ 'sistemasisten.thl_profil', (select (j -> 'catatan')::text from _r where k = 'nat'));
select pg_temp.cek('dua email: email UGM dipertahankan, email gmail tidak dipakai',
  (select email from core.orang where id = (select nat_ugm from _id)) = 'natasha.dev2003@mail.ugm.ac.id'
  and not exists (select 1 from core.orang where email = 'definitelynatasha@gmail.com'));

-- ---------------------------------------------------------------- bentrok unik → seluruh penggabungan batal + pesan
reset role;
insert into core.orang (email, nama) values ('kembar.a@mail.ugm.ac.id', 'Kembar Uji'), (null, 'Kembar Uji');
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, '23/999991/TK/99991', 2023, 'S1' from core.orang where email = 'kembar.a@mail.ugm.ac.id';
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, '23/999992/TK/99992', 2023, 'S1' from core.orang where nama = 'Kembar Uji' and email is null;
insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id)
select k.id, o.id, k.periode_id from (select id, periode_id from sipintas.kk_kelompok limit 1) k, core.orang o where o.nama = 'Kembar Uji';
set local role authenticated;
select pg_temp.cek('keduanya di kelompok KK yang sama → ditolak, menyebut tabelnya',
  pg_temp.gagal('select core.pa_gabung_orang((select id from core.orang where email = ''kembar.a@mail.ugm.ac.id''), (select id from core.orang where nama = ''Kembar Uji'' and email is null), true, ''23/999991/TK/99991'')')
  ~ 'kk_anggota', pg_temp.gagal('select core.pa_gabung_orang((select id from core.orang where email = ''kembar.a@mail.ugm.ac.id''), (select id from core.orang where nama = ''Kembar Uji'' and email is null), true, ''23/999991/TK/99991'')'));
select pg_temp.cek('…dan tidak ada yang berubah (kedua data utuh)', (select count(*) from core.orang where nama = 'Kembar Uji') = 2
  and (select count(*) from core.mahasiswa where nim in ('23/999991/TK/99991','23/999992/TK/99992')) = 2);

reset role;
select format('%s %s%s', case when ok then 'OK  ' else 'GAGAL' end, uji, case when not ok and ket is not null then ' — ' || ket else '' end) as hasil from _hasil order by no;
select count(*) filter (where ok) as lulus, count(*) filter (where not ok) as gagal from _hasil;
rollback;
