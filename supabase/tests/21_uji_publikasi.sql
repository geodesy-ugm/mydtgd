-- Uji Kinerja Publikasi SIRISMA (DB uji tests/db_publikasi.sh: semua migrasi + impor lokal + 20261207000100/0200).
-- Orang uji: calvin (superadmin), herisutanta (HST, pejabat Kaprodi S1 di DB uji), dediatunggal (DAT, dosen biasa).
\set ON_ERROR_STOP 1
\pset tuples_only on

create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.anon() returns void language plpgsql as $$
begin reset role; perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin if not ok then raise exception 'GAGAL: %', pesan; end if; raise notice 'OK  %', pesan; end $$;
create or replace function pg_temp.dsn(k text) returns uuid language sql as $$ select orang_id from core.dosen where kode_dosen = k $$;
create or replace function pg_temp.galat(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return null; exception when others then return sqlerrm; end $$;
create temp table x (k text primary key, v text);
insert into x select 'clv', orang_id::text from core.dosen where kode_dosen = 'CLV';
grant all on x to authenticated, anon;

-- 0. impor spreadsheet
reset role;
select pg_temp.cek((select count(*) from sirisma.pub_dosen) = 25, 'impor: 25 dosen dengan identitas peneliti');
select pg_temp.cek((select id_scopus from sirisma.pub_dosen where orang_id = pg_temp.dsn('RSF')) = array['59840378600','57212504813'], 'Ressy Fitria: 2 ID Scopus');
select pg_temp.cek((select id_sinta || '/' || id_scholar from sirisma.pub_dosen where orang_id = pg_temp.dsn('CLV')) = '6923945/xFUhWQkAAAAJ', 'CLV: ID SINTA & Scholar dari spreadsheet');
select pg_temp.cek((select count(*) from sirisma.pub_karya where 'impor_scopus' = any (sumber)) between 235 and 245, 'karya Scopus unik (241 EID) diimpor');
select pg_temp.cek((select count(*) from sirisma.pub_karya where sumber && array['impor_scopus'] and sumber && array['impor_scholar']) > 150, 'Scopus & Scholar tergabung lewat judul');
select pg_temp.cek((select jenis || ' ' || peringkat || ' ' || top10 from sirisma.pub_karya where scopus_eid = '2-s2.0-105030691813') = 'jurnal q1 true', 'CASCADE-3D: Q1, top 10%');
select pg_temp.cek((select count(distinct orang_id) from sirisma.pub_karya_dosen where karya_id = (select id from sirisma.pub_karya where scopus_eid = '2-s2.0-105030691813')) = 6,
  'CASCADE-3D: 6 dosen penulis (atribusi dari baris per dosen)');
select pg_temp.cek((select count(*) from sirisma.pub_karya where judul ~* '^(universitas|geodesy and geodynamics)$') = 0, 'baris Scholar sampah (judul = nama jurnal / tanpa venue) tidak diimpor');
select pg_temp.cek((select sinta_overall || '/' || scopus_h from sirisma.pub_metrik where orang_id = pg_temp.dsn('TAD') and bulan = date '2026-04-01') = '1916/' ||
  (select scopus_h from sirisma.pub_metrik where orang_id = pg_temp.dsn('TAD') and bulan = date '2026-04-01'), 'metrik April 2026: skor SINTA TAD 1916');
select pg_temp.cek((select count(*) from sirisma.pub_log where pemicu = 'impor') = 1, 'log impor satu baris');

-- 1. akses
select pg_temp.anon();
select pg_temp.cek(pg_temp.galat('select count(*) from sirisma.pub_karya') is not null, 'anon tidak bisa membaca pub_karya');
select pg_temp.cek(pg_temp.galat('select gerbang.pub_dosen(''salah'')') like '%Token GAS publikasi tidak valid%', 'gerbang: token salah ditolak');
select pg_temp.sebagai('dediatunggal@ugm.ac.id');
select pg_temp.cek(pg_temp.galat('select sirisma.pub_data()') like '%hanya untuk pejabat%', 'dosen biasa ditolak pub_data');
select pg_temp.cek(pg_temp.galat('select count(*) from sirisma.pub_karya') is not null, 'dosen tidak bisa membaca tabel langsung');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
insert into x values ('hst', sirisma.pub_data(2022::smallint, 2026::smallint)::text);
select pg_temp.cek((select (v::jsonb->>'superadmin')::boolean = false and jsonb_array_length(v::jsonb->'karya') > 100 from x where k = 'hst'), 'pejabat: pub_data 2022–2026 berisi karya');
select pg_temp.cek((select not exists (select 1 from jsonb_array_elements(v::jsonb->'karya') e where (e->>'tahun')::int not between 2022 and 2026) from x where k = 'hst'), 'karya hanya dalam rentang tahun');
select pg_temp.cek((select not ((v::jsonb->'sinkron'->'log'->0) ? 'galat') from x where k = 'hst'), 'pejabat tidak melihat rincian galat GAS');
select pg_temp.cek((select jsonb_array_length(v::jsonb->'sirisma') = 4 from x where k = 'hst'), 'artikel SIRISMA terbit yang tidak ada di sumber lain = tambahan (4 dari 5)');
select pg_temp.cek((select exists (select 1 from jsonb_array_elements(v::jsonb->'karya') e where e->>'judul' like 'Analysis of plasma bubble%' and e->>'sirisma_id' is not null) from x where k = 'hst'),
  'karya yang juga terbit di SIRISMA ditandai sirisma_id');
select pg_temp.cek(pg_temp.galat('select sirisma.pub_buat_token()') like '%superadmin%', 'pejabat tidak bisa membuat token');
select pg_temp.cek(pg_temp.galat($q$select sirisma.pub_koreksi(1, '{"disembunyikan":true}')$q$) like '%superadmin%', 'pejabat tidak bisa mengoreksi');
select pg_temp.cek(pg_temp.galat('select sirisma.pub_minta_ambil()') like '%superadmin%', 'pejabat tidak bisa meminta pengambilan');

-- 2. superadmin
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
insert into x values ('tok', sirisma.pub_buat_token());
select pg_temp.cek((select v like 'pub_%' and length(v) = 68 from x where k = 'tok'), 'superadmin membuat token');
select pg_temp.cek(pg_temp.galat($q$select sirisma.pub_simpan_dosen(pg_temp.dsn('CLV'), '{"id_scopus":["12a"]}')$q$) like '%ID Scopus%', 'validasi ID Scopus');
select pg_temp.cek(pg_temp.galat($q$select sirisma.pub_simpan_dosen(pg_temp.dsn('CLV'), '{"id_scholar":"pendek"}')$q$) like '%12 karakter%', 'validasi ID Scholar');
select pg_temp.cek(pg_temp.galat($q$select sirisma.pub_simpan_dosen(pg_temp.dsn('CLV'), '{"id_sinta":"6923945","id_scopus":["58730229200"],"id_scholar":"xFUhWQkAAAAJ","id_openalex":["https://openalex.org/A5000000009","A5000000008"],"openalex_tolak":["A5000000008"],"orcid":"https://orcid.org/0000-0002-1825-009X"}')$q$) is null,
  'simpan identitas (URL OpenAlex/ORCID dinormalisasi)');
reset role;
select pg_temp.cek((select id_openalex = array['A5000000009'] and openalex_tolak = array['A5000000008'] and orcid = '0000-0002-1825-009X' from sirisma.pub_dosen where orang_id = pg_temp.dsn('CLV')),
  'ID OpenAlex yang ditolak tidak disimpan di daftar aktif');
insert into x select 'kid', id::text from sirisma.pub_karya where scopus_eid = '2-s2.0-105030691813';
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sirisma.pub_koreksi((select v::bigint from x where k = 'kid'), jsonb_build_object('koreksi', jsonb_build_object('peringkat', 'q2'), 'tolak_dosen', jsonb_build_array(pg_temp.dsn('YLK'))));
insert into x values ('sa', sirisma.pub_data(2026::smallint, 2026::smallint)::text);
select pg_temp.cek((select e->>'peringkat' = 'q2' and (e->>'dikoreksi')::boolean and not (e->'dosen' ? pg_temp.dsn('YLK')::text) and (e->'dosen_ditolak' ? pg_temp.dsn('YLK')::text)
  from x, jsonb_array_elements(v::jsonb->'karya') e where k = 'sa' and e->>'id' = (select v from x where k = 'kid')), 'koreksi peringkat & atribusi dosen ditolak');
select sirisma.pub_koreksi((select v::bigint from x where k = 'kid'), '{"disembunyikan":true,"alasan":"uji"}');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select not exists (select 1 from jsonb_array_elements(sirisma.pub_data(2026::smallint, 2026::smallint)->'karya') e where e->>'id' = (select v from x where k = 'kid'))),
  'karya disembunyikan tidak terlihat pejabat');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((select exists (select 1 from jsonb_array_elements(sirisma.pub_data(2026::smallint, 2026::smallint)->'karya') e where e->>'id' = (select v from x where k = 'kid') and (e->>'disembunyikan')::boolean)),
  'superadmin tetap melihat karya disembunyikan (bertanda)');
select sirisma.pub_koreksi((select v::bigint from x where k = 'kid'), jsonb_build_object('koreksi', '{}'::jsonb, 'disembunyikan', false, 'pulihkan_dosen', jsonb_build_array(pg_temp.dsn('YLK'))));
reset role;
select pg_temp.cek((select koreksi = '{}'::jsonb and not disembunyikan from sirisma.pub_karya where id = (select v::bigint from x where k = 'kid'))
  and not (select ditolak from sirisma.pub_karya_dosen where karya_id = (select v::bigint from x where k = 'kid') and orang_id = pg_temp.dsn('YLK')), 'koreksi dapat dikembalikan');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sirisma' and tabel = 'pub_karya' and aksi = 'KOREKSI') = 3, 'koreksi tercatat di audit log');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sirisma.pub_atur('{"tahun_mulai":2021}');
select pg_temp.cek((sirisma.pub_data()->'sinkron'->>'tahun_mulai')::int = 2021, 'tahun mulai diatur superadmin');
select sirisma.pub_atur('{"tahun_mulai":null}');
select pg_temp.cek((sirisma.pub_data()->'sinkron'->>'tahun_mulai')::int = extract(year from now())::int - 1, 'tahun mulai otomatis = tahun lalu');
select sirisma.pub_minta_ambil();

-- 3. gerbang
select pg_temp.anon();
insert into x values ('cfg', gerbang.pub_dosen((select v from x where k = 'tok'), 'uji')::text);
select pg_temp.cek((select jsonb_array_length(v::jsonb->'dosen') = 25 and v::jsonb->>'diminta_at' is not null from x where k = 'cfg'), 'gerbang.pub_dosen: 25 dosen + permintaan terbaca');
insert into x values ('log', gerbang.pub_mulai((select v from x where k = 'tok'), 'permintaan', 2025::smallint, 'uji', 25)::text);
reset role;
select pg_temp.cek((select diminta_at is null from private.pub_gerbang), 'putaran permintaan mengosongkan permintaan');
select pg_temp.anon();
insert into x values ('t1', gerbang.pub_terima((select v from x where k = 'tok'), (select v::bigint from x where k = 'log'), (select v::uuid from x where k = 'clv'), jsonb_build_object(
  'karya', jsonb_build_array(
     jsonb_build_object('sumber','openalex','judul','CASCADE-3D: A GUI-Driven Framework for Automated 3D Building Model Reconstruction','doi','https://doi.org/10.1109/JSTARS.2026.3663677','openalex_id','W77','tahun',2026,'jenis','jurnal','skala','internasional'),
     jsonb_build_object('sumber','sinta_garuda','judul','Judul Uji Jurnal Nasional Terakreditasi Sinta Dua','tahun',2026,'jenis','jurnal','skala','nasional','peringkat','s2'),
     jsonb_build_object('sumber','openalex','judul','Judul uji jurnal nasional terakreditasi Sinta dua','tahun',2026,'jenis','jurnal','skala','nasional','doi','10.22146/uji.1'),
     jsonb_build_object('sumber','scholar','judul','x','tahun',2026)),
  'metrik', jsonb_build_object('sinta_overall', 15, 'scopus_h', 'bukan angka'),
  'openalex_ditemukan', jsonb_build_array('A5000000008','A5000000010','bukan-id'),
  'per_sumber', jsonb_build_object('openalex', 2, 'sinta_garuda', 1)))::text);
select pg_temp.cek((select v::jsonb->>'baru' = '1' and v::jsonb->>'diperbarui' = '2' from x where k = 't1'), 'pub_terima: 1 baru, 2 tergabung, judul terlalu pendek dilewati');
reset role;
select pg_temp.cek((select openalex_id = 'W77' and 'openalex' = any (sumber) and peringkat = 'q1' from sirisma.pub_karya where doi = '10.1109/jstars.2026.3663677'), 'OpenAlex bergabung lewat DOI (huruf besar/kecil & prefix doi.org), kuartil Scopus dipertahankan');
select pg_temp.cek((select count(*) = 1 and max(peringkat) = 's2' and max(doi) = '10.22146/uji.1' from sirisma.pub_karya where judul_norm = private.pub_norm('Judul Uji Jurnal Nasional Terakreditasi Sinta Dua')),
  'SINTA Garuda + OpenAlex bergabung lewat judul: akreditasi S2 (SINTA lebih dipercaya) + DOI dari OpenAlex');
select pg_temp.cek((select id_openalex = array['A5000000009','A5000000010'] from sirisma.pub_dosen where orang_id = pg_temp.dsn('CLV')), 'ID OpenAlex baru ditambahkan, yang ditolak & tidak valid diabaikan');
select pg_temp.cek((select sinta_overall = 15 and scopus_h is null from sirisma.pub_metrik where orang_id = pg_temp.dsn('CLV') and bulan = date_trunc('month', now() at time zone 'Asia/Jakarta')::date),
  'metrik bulan ini: nilai tidak valid diabaikan');
select pg_temp.cek((select dosen_selesai = 1 and karya_baru = 1 and (per_sumber->>'openalex')::int = 2 from sirisma.pub_log where id = (select v::bigint from x where k = 'log')), 'kemajuan log diperbarui');
select pg_temp.anon();
select gerbang.pub_selesai((select v from x where k = 'tok'), (select v::bigint from x where k = 'log'), 'selesai', 'uji selesai');
reset role;
select pg_temp.cek((select status = 'selesai' and selesai is not null from sirisma.pub_log where id = (select v::bigint from x where k = 'log')), 'pub_selesai menutup putaran');
select pg_temp.cek(pg_temp.galat($q$select gerbang.pub_terima('salah', null, null, '{}')$q$) like '%Token%', 'pub_terima menolak token salah');

-- 4. artikel SIRISMA yang cocok dengan karya hasil fetch (perbaikan 20261207000300)
reset role;
update sirisma.artikel set judul = (select judul from sirisma.pub_karya where judul like 'Performance Analysis of Point Cloud Classification Techniques%'),
       status = 'published', tanggal_terbit = date '2026-11-20' where kode_lama = 'PROSIDING_INTERNASIONAL_0004';
update sirisma.artikel set judul = (select judul from sirisma.pub_karya where judul like 'Modelling the local geoid of East Kalimantan%'),
       status = 'published', tanggal_terbit = date '2026-10-01' where kode_lama = 'JURNAL_Q1_0036';
select pg_temp.sebagai('herisutanta@ugm.ac.id');
delete from x where k = 'hst2';
insert into x values ('hst2', sirisma.pub_data(2026::smallint, 2026::smallint)::text);
reset role;
select pg_temp.cek((select e->>'sirisma_tipe' = 'prosiding' and e->>'sirisma_indeksasi' = 'pros_int' and e->'dosen' ? (select v from x where k = 'clv')
  from x, jsonb_array_elements(v::jsonb->'karya') e where k = 'hst2' and e->>'judul' like 'Performance Analysis of Point Cloud%'),
  'prosiding SIRISMA cocok dengan karya Scholar-saja: sirisma_tipe/indeksasi dikirim, CLV tetap penulis');
select pg_temp.cek((select e->'dosen' ? (select v from x where k = 'clv') and e->'dosen' ? (select orang_id::text from core.dosen where kode_dosen = 'LSH')
  and e->>'sirisma_indeksasi' = 'q1'
  from x, jsonb_array_elements(v::jsonb->'karya') e where k = 'hst2' and e->>'judul' like 'Modelling the local geoid of East Kalimantan%'),
  'artikel SIRISMA cocok dengan karya milik dosen lain: dosen penulis SIRISMA (CLV) ditambahkan ke atribusi');
select pg_temp.cek((select jsonb_array_length(v::jsonb->'sirisma') = 4 from x where k = 'hst2'), 'artikel yang cocok tidak dihitung dua kali sebagai tambahan SIRISMA');
\echo 'SEMUA UJI DB PUBLIKASI LULUS'
