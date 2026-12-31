-- Uji presensi datang/pulang THL berbasis lokasi. Jalankan pada DB SEGAR:
--   bash supabase/tests/db_sistemasisten.sh
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/15d_uji_sistemasisten_presensi.sql
-- Setiap pemeriksaan mencetak NOTICE "OK …"; kegagalan menghentikan skrip.
\set QUIET on
\set ON_ERROR_STOP on
set client_min_messages = notice;

create or replace procedure public.sebagai(p_email text) language plpgsql as $$
begin perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false); end $$;
-- harus_gagal(sql, potongan pesan, hint)
drop function if exists public.harus_gagal(text, text);
create or replace function public.harus_gagal(p_sql text, p_pesan text, p_hint text default null) returns void language plpgsql as $$
declare v_h text;
begin
  begin
    execute p_sql;
  exception when others then
    get stacked diagnostics v_h = pg_exception_hint;
    if sqlerrm not ilike '%' || p_pesan || '%' then raise exception 'Pesan berbeda untuk [%]: % (diharapkan: %)', p_sql, sqlerrm, p_pesan; end if;
    if p_hint is not null and v_h is distinct from p_hint then raise exception 'Hint berbeda untuk [%]: % (diharapkan: %)', p_sql, v_h, p_hint; end if;
    raise notice 'OK ditolak: % → %', left(p_sql, 70), left(sqlerrm, 120);
    return;
  end;
  raise exception 'Seharusnya gagal: %', p_sql;
end $$;
drop routine if exists public.ok(boolean, text);
create or replace function public.ok(p boolean, p_teks text) returns void language plpgsql as $$
begin if not coalesce(p, false) then raise exception 'GAGAL: %', p_teks; end if; raise notice 'OK %', p_teks; end $$;
create or replace function public.uji_orang(p text) returns uuid language sql stable security definer as $$ select id from core.orang where email = p $$;
create or replace function public.uji_pk(p text) returns uuid language sql stable security definer as $$ select id from sistemasisten.thl_pekerjaan where nama = p $$;
create or replace function public.uji_hari() returns date language sql stable as $$ select (now() at time zone 'Asia/Jakarta')::date $$;
-- Lokasi perangkat rekaan: geser sekian meter ke utara/timur dari titik Departemen.
create or replace function public.uji_lok(p_utara double precision, p_timur double precision, p_akurasi double precision default 20) returns jsonb language sql immutable as $$
  select jsonb_build_object('lat', -7.7640957 + p_utara / 111195.08, 'lng', 110.3726583 + p_timur / (111195.08 * cos(radians(-7.7640957))), 'akurasi', p_akurasi) $$;
-- Majukan jam datang sesi terbuka (tanpa melewati tengah malam WIB) supaya durasinya masuk akal.
create or replace function public.uji_mundur(p_email text, p_lama interval, p_hari int default 0) returns void language sql security definer as $$
  update sistemasisten.thl_presensi set
    tanggal = tanggal - p_hari,
    masuk_at = greatest(masuk_at - p_lama, (tanggal::timestamp at time zone 'Asia/Jakarta')) - make_interval(days => p_hari)
  where orang_id = public.uji_orang(p_email) and pulang_at is null and logbook_id is null and tanggal = public.uji_hari() $$;
create or replace function public.uji_sesi(p_email text) returns uuid language sql stable security definer as $$
  select id from sistemasisten.thl_presensi where orang_id = public.uji_orang(p_email) and pulang_at is null and logbook_id is null order by tanggal desc limit 1 $$;
create or replace function public.uji_log_akhir(p_email text) returns sistemasisten.thl_logbook language sql stable security definer as $$
  select l from sistemasisten.thl_logbook l where l.orang_id = public.uji_orang(p_email) order by l.created_at desc, l.tanggal desc limit 1 $$;
create or replace function public.uji_presensi(p_logbook uuid) returns sistemasisten.thl_presensi language sql stable security definer as $$
  select s from sistemasisten.thl_presensi s where s.logbook_id = p_logbook $$;
grant usage on schema public to authenticated;
grant execute on all functions in schema public to authenticated;
grant execute on procedure public.sebagai(text) to authenticated;

\set duta '''krishna.dut2002@mail.ugm.ac.id'''
\set davina '''davinamarsya@mail.ugm.ac.id'''
set role authenticated;

-- ======================================================== 1. pengaturan titik presensi
call sebagai(:duta);
select ok((select p ->> 'tempat' = 'Departemen Teknik Geodesi FT UGM' and (p ->> 'radius')::int = 150 and (p ->> 'wajib')::boolean and not p ? 'lat'
           from (select sistemasisten.thl_saya() -> 'presensi' p) x), 'THL melihat tempat & radius (tanpa koordinat titik)');
select harus_gagal($$select sistemasisten.atur_presensi('{"radius":5000}')$$, 'Hanya pemantau THL');
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal($$select sistemasisten.atur_presensi('{"radius":5000}')$$, 'Hanya pemantau THL');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select (p ->> 'lat')::numeric = -7.7640957 and (p ->> 'lng')::numeric = 110.3726583 from (select sistemasisten.thl_monitor() -> 'presensi' p) x),
          'pemantau melihat koordinat titik bawaan');
select harus_gagal($$select sistemasisten.atur_presensi('{"radius":5}')$$, 'radius 30');
select harus_gagal($$select sistemasisten.atur_presensi('{"lat":110.37,"lng":-7.76}')$$, 'koordinat harus di Indonesia');
select harus_gagal($$select sistemasisten.atur_presensi('{"lat":"abc"}')$$, 'tidak valid');
select ok((sistemasisten.atur_presensi('{"radius":200}') ->> 'radius')::int = 200, 'pemantau mengubah radius');
select ok((sistemasisten.atur_presensi('{"radius":150}') ->> 'lat')::numeric = -7.7640957, 'isian lain tidak ikut berubah');

-- ======================================================== 2. logbook THL tidak bisa diketik manual / mundur
call sebagai(:duta);
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(null, jsonb_build_object('pekerjaan_id', %L, 'tanggal', uji_hari(), 'jam_masuk','08:00','jam_pulang','16:30','aktivitas','Menyusun borang'))$$,
                   uji_pk('Jaminan Mutu DTGD')), 'lewat presensi');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(null, jsonb_build_object('pekerjaan_id', %L, 'tanggal', uji_hari() - 3, 'jam_masuk','08:00','jam_pulang','16:30','aktivitas','Menyusun borang'))$$,
                   uji_pk('Jaminan Mutu DTGD')), 'lewat presensi');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(%L, '{"aktivitas":"Diubah setelah lewat tanggal"}')$$, (uji_log_akhir(:duta)).id), 'sudah lewat', 'backdate');
select harus_gagal(format('select sistemasisten.hapus_logbook_thl(%L)', (uji_log_akhir(:duta)).id), 'hanya bisa dihapus pemantau');

-- ======================================================== 3. presensi datang: lokasi
select harus_gagal(format('select sistemasisten.presensi_datang(%L, null)', uji_pk('Jaminan Mutu DTGD')), 'tidak terbaca', 'lokasi');
select harus_gagal(format($$select sistemasisten.presensi_datang(%L, '{"lat":"NaN","lng":110.37,"akurasi":10}')$$, uji_pk('Jaminan Mutu DTGD')), 'tidak terbaca', 'lokasi');
select harus_gagal(format($$select sistemasisten.presensi_datang(%L, '{"lat":"x","lng":{},"akurasi":10}')$$, uji_pk('Jaminan Mutu DTGD')), 'tidak terbaca', 'lokasi');
select harus_gagal(format($$select sistemasisten.presensi_datang(%L, '{"lat":-7.7640957,"lng":110.3726583}')$$, uji_pk('Jaminan Mutu DTGD')), 'tidak terbaca', 'lokasi');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(160, 0))', uji_pk('Jaminan Mutu DTGD')), '160 m dari Departemen Teknik Geodesi', 'area');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(0, 3200))', uji_pk('Jaminan Mutu DTGD')), '3,2 km dari', 'area');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(10, 0, 1400))', uji_pk('Jaminan Mutu DTGD')), 'kurang akurat', 'akurasi');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(10, 0))', uji_pk('Media DTGD')), 'tidak terdaftar');
select harus_gagal('select sistemasisten.presensi_datang(null, uji_lok(10, 0))', 'tidak terdaftar');
select ok((sistemasisten.thl_saya() -> 'sesi') = 'null'::jsonb, 'percobaan yang ditolak tidak tersimpan');
select set_config('uji.n0', jsonb_array_length(sistemasisten.thl_saya() -> 'logbook')::text, false);
select ok((select x ->> 'area' = 'di_area' and (x ->> 'jarak')::int = 141 and x ->> 'jam_masuk' = to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI')
           from (select sistemasisten.presensi_datang(uji_pk('Jaminan Mutu DTGD'), uji_lok(100, 100)) x) y), 'presensi datang di dalam radius: jarak & jam server tercatat');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(0, 0))', uji_pk('Jaminan Mutu DTGD')), 'sudah presensi datang');
select ok((select s ->> 'pekerjaan_id' = uji_pk('Jaminan Mutu DTGD')::text and (s ->> 'tanggal')::date = uji_hari() from (select sistemasisten.thl_saya() -> 'sesi' s) x), 'THL melihat sesi yang sedang berjalan');
select ok(jsonb_array_length(sistemasisten.thl_saya() -> 'logbook') = current_setting('uji.n0')::int, 'logbook baru terbentuk saat presensi pulang, bukan saat datang');

-- ======================================================== 4. presensi pulang: lokasi + aktivitas
select set_config('uji.s1', uji_sesi(:duta)::text, false);
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'Menyusun borang akreditasi', uji_lok(5, 5))$$, current_setting('uji.s1')), 'baru saja');
reset role; select uji_mundur(:duta, interval '2 hours 5 minutes'); set role authenticated;
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, '   ', uji_lok(5, 5))$$, current_setting('uji.s1')), 'Aktivitas wajib');
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'kerja', uji_lok(5, 5))$$, current_setting('uji.s1')), 'minimal 10 huruf');
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'Menyusun borang akreditasi', uji_lok(5000, 5))$$, current_setting('uji.s1')), '5 km dari', 'area');
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'Menyusun borang akreditasi', null)$$, current_setting('uji.s1')), 'tidak terbaca', 'lokasi');
call sebagai(:davina);
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'Menutup presensi orang lain', uji_lok(5, 5))$$, current_setting('uji.s1')), 'tidak ditemukan');
call sebagai(:duta);
select sistemasisten.presensi_pulang(current_setting('uji.s1')::uuid, E'Menyusun borang akreditasi\n- kriteria 4', uji_lok(5, 5, 12));
select ok((select l.jam_masuk = date_trunc('minute', s.masuk_at at time zone 'Asia/Jakarta')::time and l.jam_pulang = date_trunc('minute', s.pulang_at at time zone 'Asia/Jakarta')::time
             and l.tanggal = uji_hari() and l.sumber = 'presensi' and l.jumlah_jam = round((extract(epoch from (l.jam_pulang - l.jam_masuk)) / 3600)::numeric, 2)
             and l.aktivitas like E'%\n- kriteria 4' and s.pulang_jarak = 7 and s.pulang_akurasi = 12 and s.masuk_jarak = 141
           from (select uji_log_akhir(:duta) l) a, lateral (select uji_presensi((a.l).id) s) b, lateral (select (a.l).*) l, lateral (select (b.s).*) s),
          'presensi pulang membentuk logbook: jam & durasi dari waktu server, bukti lokasi tersimpan');
select ok((sistemasisten.thl_saya() -> 'sesi') = 'null'::jsonb and jsonb_array_length(sistemasisten.thl_saya() -> 'logbook') = current_setting('uji.n0')::int + 1, 'sesi tertutup, logbook bertambah satu');
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'Pulang dua kali hari ini', uji_lok(5, 5))$$, current_setting('uji.s1')), 'sudah ditutup');

-- ======================================================== 5. ubah di hari yang sama: hanya aktivitas & pekerjaan
select set_config('uji.l1', (uji_log_akhir(:duta)).id::text, false);
select ok((select (l ->> 'bisa_ubah')::boolean and l ->> 'sumber' = 'presensi' from jsonb_array_elements(sistemasisten.thl_saya() -> 'logbook') l where l ->> 'id' = current_setting('uji.l1')), 'logbook hari ini masih bisa diperbaiki');
select sistemasisten.simpan_logbook_thl(current_setting('uji.l1')::uuid, jsonb_build_object('aktivitas', 'Menyusun borang akreditasi (lengkap)', 'pekerjaan_id', uji_pk('Penyusunan Buku Book Chapter Geo-Land-SEA 2025')));
select ok((select l.aktivitas = 'Menyusun borang akreditasi (lengkap)' and l.pekerjaan_id = uji_pk('Penyusunan Buku Book Chapter Geo-Land-SEA 2025') from uji_log_akhir(:duta) l), 'aktivitas & pekerjaan hari ini bisa diperbaiki');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(%L, '{"aktivitas":"Menyusun borang akreditasi","jam_masuk":"06:00","jam_pulang":"23:59"}')$$, current_setting('uji.l1')), 'tidak bisa diubah');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(%L, jsonb_build_object('aktivitas','Menyusun borang akreditasi','tanggal', uji_hari() - 1))$$, current_setting('uji.l1')), 'tidak bisa diubah');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(%L, jsonb_build_object('aktivitas','Menyusun borang akreditasi','pekerjaan_id', %L))$$, current_setting('uji.l1'), uji_pk('Media DTGD')), 'tidak terdaftar');
select harus_gagal(format('select sistemasisten.hapus_logbook_thl(%L)', current_setting('uji.l1')), 'hanya bisa dihapus pemantau');
call sebagai(:davina);
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(%L, '{"aktivitas":"Mengubah milik orang lain"}')$$, current_setting('uji.l1')), 'tidak ditemukan');
-- data kiriman aplikasi lama (jam sama persis) tetap diterima untuk hari ini
call sebagai(:duta);
select sistemasisten.simpan_logbook_thl(l.id, jsonb_build_object('aktivitas', 'Menyusun borang akreditasi final', 'pekerjaan_id', l.pekerjaan_id, 'tanggal', l.tanggal,
  'jam_masuk', to_char(l.jam_masuk, 'HH24:MI'), 'jam_pulang', to_char(l.jam_pulang, 'HH24:MI'))) from uji_log_akhir(:duta) l;
select ok((uji_log_akhir(:duta)).aktivitas = 'Menyusun borang akreditasi final', 'ubah aktivitas dengan jam yang sama tetap diterima');

-- ======================================================== 6. sesi kedua di hari yang sama
select ok((sistemasisten.presensi_datang(uji_pk('Penyusunan Buku Book Chapter Geo-Land-SEA 2025'), uji_lok(0, 0)) ->> 'jarak')::int = 0, 'boleh presensi datang lagi setelah pulang');

-- ======================================================== 7. lupa presensi pulang
reset role; select uji_mundur(:duta, interval '1 minute', 1); set role authenticated;
select ok((select (t -> 'sesi') = 'null'::jsonb and jsonb_array_length(t -> 'tanpa_pulang') = 1 and (t -> 'tanpa_pulang' -> 0 ->> 'tanggal')::date = uji_hari() - 1
           from (select sistemasisten.thl_saya() t) x), 'sesi kemarin tampil sebagai "tanpa presensi pulang"');
select set_config('uji.s2', uji_sesi(:duta)::text, false);
select harus_gagal(format($$select sistemasisten.presensi_pulang(%L, 'Menyusul mengisi kemarin', uji_lok(5, 5))$$, current_setting('uji.s2')), 'tidak bisa diisi mundur', 'backdate');
select harus_gagal(format($$select sistemasisten.koreksi_presensi(null, %L, '{"jam_pulang":"16:00","aktivitas":"Koreksi sendiri","alasan":"Lupa pulang"}')$$, current_setting('uji.s2')), 'Hanya pemantau THL');
select ok(sistemasisten.presensi_datang(uji_pk('Jaminan Mutu DTGD'), uji_lok(-20, 10)) ->> 'id' is not null, 'lupa pulang kemarin tidak menghalangi presensi hari ini');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select count(*) = 1 from jsonb_array_elements(sistemasisten.thl_monitor(to_char(uji_hari() - 1, 'YYYY-MM')) -> 'terbuka') s
           where s ->> 'id' = current_setting('uji.s2') and not (s ->> 'hari_ini')::boolean), 'pemantau melihat sesi tanpa presensi pulang');
select harus_gagal(format($$select sistemasisten.koreksi_presensi(null, %L, '{"jam_pulang":"23:59","aktivitas":"Menyusun buku","alasan":""}')$$, current_setting('uji.s2')), 'Alasan koreksi wajib');
select harus_gagal(format($$select sistemasisten.koreksi_presensi(null, %L, '{"jam_masuk":"09:00","jam_pulang":"08:00","aktivitas":"Menyusun buku","alasan":"Lupa presensi pulang"}')$$, current_setting('uji.s2')), 'Jam pulang harus');
select set_config('uji.l2', sistemasisten.koreksi_presensi(null, current_setting('uji.s2')::uuid, '{"jam_masuk":"08:00","jam_pulang":"16:00","aktivitas":"Menyusun buku","alasan":"Lupa presensi pulang"}')::text, false);
select ok((select l ->> 'sumber' = 'koreksi' and l ->> 'dikoreksi_oleh' = 'Cecep Pratama' and l ->> 'alasan_koreksi' = 'Lupa presensi pulang' and (l ->> 'jumlah_jam')::numeric = 8
             and (l ->> 'tanggal')::date = uji_hari() - 1 and (l -> 'presensi' ->> 'masuk_jarak') is not null and l -> 'presensi' ->> 'pulang_area' is null
           from jsonb_array_elements(sistemasisten.thl_monitor(to_char(uji_hari() - 1, 'YYYY-MM')) -> 'logbook') l where l ->> 'id' = current_setting('uji.l2')),
          'koreksi pemantau: jam terhitung, tercatat siapa & alasannya, bukti datang tetap tersimpan');
select harus_gagal(format($$select sistemasisten.koreksi_presensi(null, %L, '{"jam_pulang":"17:00","aktivitas":"Dua kali","alasan":"Dua kali"}')$$, current_setting('uji.s2')), 'sudah ditutup');
call sebagai(:duta);
select ok((select jsonb_array_length(t -> 'tanpa_pulang') = 0 from (select sistemasisten.thl_saya() t) x), 'setelah dikoreksi, hilang dari daftar lupa pulang');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(%L, '{"aktivitas":"Mengubah hasil koreksi"}')$$, current_setting('uji.l2')), 'sudah lewat', 'backdate');

-- ======================================================== 8. catat manual & ubah oleh pemantau (tugas di luar kampus, GPS bermasalah)
call sebagai('cecep.pratama@ugm.ac.id');
select harus_gagal(format($$select sistemasisten.koreksi_presensi(null, null, jsonb_build_object('orang_id', uji_orang('davinamarsya@mail.ugm.ac.id'), 'pekerjaan_id', %L, 'tanggal', uji_hari(),
  'jam_masuk','08:00','jam_pulang','12:00','aktivitas','Liputan','alasan','Bertugas di luar'))$$, uji_pk('Jaminan Mutu DTGD')), 'tidak terdaftar');
select harus_gagal(format($$select sistemasisten.koreksi_presensi(null, null, jsonb_build_object('orang_id', uji_orang('davinamarsya@mail.ugm.ac.id'), 'pekerjaan_id', %L, 'tanggal', uji_hari() + 1,
  'jam_masuk','08:00','jam_pulang','12:00','aktivitas','Liputan','alasan','Bertugas di luar'))$$, uji_pk('Media DTGD')), 'belum terjadi');
select set_config('uji.l3', sistemasisten.koreksi_presensi(null, null, jsonb_build_object('orang_id', uji_orang('davinamarsya@mail.ugm.ac.id'), 'pekerjaan_id', uji_pk('Media DTGD'),
  'tanggal', uji_hari() - 2, 'jam_masuk','08:00','jam_pulang','12:00','aktivitas','Liputan wisuda di Grha Sabha','alasan','Bertugas di luar kampus'))::text, false);
select sistemasisten.koreksi_presensi(current_setting('uji.l3')::uuid, null, '{"jam_pulang":"13:30","alasan":"Acara mundur"}');
call sebagai(:davina);
select ok((select l ->> 'jam_masuk' = '08:00' and l ->> 'jam_pulang' = '13:30' and (l ->> 'jumlah_jam')::numeric = 5.5 and (l ->> 'dikoreksi')::boolean and l ->> 'alasan_koreksi' = 'Acara mundur'
                  and l ->> 'aktivitas' = 'Liputan wisuda di Grha Sabha' and not (l ->> 'bisa_ubah')::boolean
           from jsonb_array_elements(sistemasisten.thl_saya(extract(year from uji_hari() - 2)::int) -> 'logbook') l where l ->> 'id' = current_setting('uji.l3')),
          'THL melihat catatan manual pemantau beserta alasannya');
select harus_gagal('select sistemasisten.thl_monitor()', 'Monitor THL hanya');
select harus_gagal($$select sistemasisten.koreksi_presensi(null, null, '{}')$$, 'Hanya pemantau THL');
select harus_gagal(format('select sistemasisten.hapus_presensi(%L)', uji_sesi(:duta)), 'Hanya pemantau THL');
call sebagai('nuri_ana@ugm.ac.id');
select sistemasisten.hapus_logbook_thl(current_setting('uji.l3')::uuid);
call sebagai(:davina);
select ok(jsonb_array_length(sistemasisten.thl_saya(extract(year from uji_hari() - 2)::int) -> 'logbook')
          = (select count(*) from jsonb_array_elements(sistemasisten.thl_saya(extract(year from uji_hari() - 2)::int) -> 'logbook') l where l ->> 'id' <> current_setting('uji.l3')), 'admin menghapus catatan yang salah');

-- ======================================================== 9. hapus sesi salah; logbook dari presensi terhapus beserta buktinya
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select count(*) = 1 from jsonb_array_elements(sistemasisten.thl_monitor() -> 'terbuka') s where (s ->> 'hari_ini')::boolean), 'monitor: satu THL sedang hadir');
select sistemasisten.hapus_presensi(uji_sesi(:duta));
select ok((select count(*) = 0 from jsonb_array_elements(sistemasisten.thl_monitor() -> 'terbuka') s where (s ->> 'hari_ini')::boolean), 'pemantau menghapus sesi yang salah');
select harus_gagal('select sistemasisten.hapus_presensi(gen_random_uuid())', 'tidak ditemukan');
select sistemasisten.hapus_logbook_thl(current_setting('uji.l1')::uuid);
reset role;
select ok(not exists (select 1 from sistemasisten.thl_presensi where id = current_setting('uji.s1')::uuid) and not exists (select 1 from sistemasisten.thl_logbook where id = current_setting('uji.l1')::uuid),
          'logbook & bukti presensinya terhapus bersama (tidak muncul lagi sebagai "lupa pulang")');
select ok(exists (select 1 from core.audit_log where tabel = 'thl_presensi' and aksi = 'DELETE' and baris_id = current_setting('uji.s1')), 'penghapusan tercatat di audit log');
set role authenticated;

-- ======================================================== 10. lokasi tidak diwajibkan → tetap tercatat dengan tanda
call sebagai('cecep.pratama@ugm.ac.id');
select ok(not (sistemasisten.atur_presensi('{"wajib":false}') ->> 'wajib')::boolean, 'pemantau mematikan kewajiban lokasi');
call sebagai(:duta);
select ok((select x ->> 'area' = 'luar_area' and (x ->> 'jarak')::int between 7990 and 8010 from (select sistemasisten.presensi_datang(uji_pk('Jaminan Mutu DTGD'), uji_lok(8000, 0)) x) y), 'di luar area: tercatat dengan tanda');
reset role; select uji_mundur(:duta, interval '30 minutes'); set role authenticated;
select sistemasisten.presensi_pulang(uji_sesi(:duta), 'Mengerjakan dari rumah', null);
select ok((select s.pulang_area = 'tanpa_lokasi' and s.pulang_jarak is null and s.masuk_area = 'luar_area' from uji_presensi((uji_log_akhir(:duta)).id) s), 'tanpa GPS: tercatat "tanpa lokasi"');
select ok((select x ->> 'area' = 'luar_area' from (select sistemasisten.presensi_datang(uji_pk('Jaminan Mutu DTGD'), uji_lok(0, 0, 900)) x) y), 'akurasi buruk tidak dianggap di area');
call sebagai('cecep.pratama@ugm.ac.id');
select sistemasisten.atur_presensi('{"wajib":true}');
select sistemasisten.hapus_presensi(uji_sesi(:duta));

-- ======================================================== 11. keanggotaan & pekerjaan
call sebagai(:davina);
select ok(sistemasisten.presensi_datang(uji_pk('Media DTGD'), uji_lok(30, 0)) ->> 'id' is not null, 'THL media presensi datang');
reset role; select uji_mundur(:davina, interval '1 hour'); set role authenticated;
call sebagai('cecep.pratama@ugm.ac.id');
select sistemasisten.atur_anggota_thl(uji_pk('Media DTGD'), 'davinamarsya@mail.ugm.ac.id', false);
call sebagai(:davina);
select ok((sistemasisten.presensi_pulang(uji_sesi(:davina), 'Mengedit video profil', uji_lok(30, 0)) ->> 'logbook_id') is not null, 'dikeluarkan di tengah hari: presensi pulang tetap bisa diselesaikan');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(30, 0))', uji_pk('Media DTGD')), 'tidak terdaftar');
call sebagai('cecep.pratama@ugm.ac.id');
select sistemasisten.atur_anggota_thl(uji_pk('Media DTGD'), 'davinamarsya@mail.ugm.ac.id', true);
select set_config('uji.pkbaru', sistemasisten.simpan_pekerjaan(null, '{"nama":"Pekerjaan Uji Presensi","tahun":2026}')::text, false);
select sistemasisten.atur_anggota_thl(current_setting('uji.pkbaru')::uuid, 'davinamarsya@mail.ugm.ac.id', true);
call sebagai(:davina);
select ok(sistemasisten.presensi_datang(current_setting('uji.pkbaru')::uuid, uji_lok(30, 0)) ->> 'id' is not null, 'sesi kedua untuk pekerjaan lain');
call sebagai('cecep.pratama@ugm.ac.id');
select harus_gagal(format('select sistemasisten.hapus_pekerjaan(%L)', current_setting('uji.pkbaru')), 'sudah memiliki');
select sistemasisten.hapus_presensi(uji_sesi(:davina));
select sistemasisten.simpan_pekerjaan(current_setting('uji.pkbaru')::uuid, '{"nama":"Pekerjaan Uji Presensi","tahun":2026,"aktif":false}');
call sebagai(:davina);
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(30, 0))', current_setting('uji.pkbaru')), 'tidak terdaftar');
call sebagai('cecep.pratama@ugm.ac.id');
select sistemasisten.hapus_pekerjaan(current_setting('uji.pkbaru')::uuid);
select ok(true, 'pekerjaan tanpa logbook & presensi bisa dihapus');

-- ======================================================== 12. monitor
select sistemasisten.atur_anggota_thl(uji_pk('Media DTGD'), 'mhs.empat@mail.ugm.ac.id', true);   -- THL yang masih mahasiswa aktif
select ok((select (m ->> 'hari_ini')::date = uji_hari() and (m -> 'presensi' ->> 'radius')::int = 150
             and (select count(*) from jsonb_array_elements(m -> 'thl') t where not (t ->> 'pegawai')::boolean) >= 3
             and (select (t ->> 'pegawai')::boolean from jsonb_array_elements(m -> 'thl') t where t ->> 'email' = 'fadilasobasita@mail.ugm.ac.id')
             and (select not (t ->> 'pegawai')::boolean from jsonb_array_elements(m -> 'thl') t where t ->> 'email' = 'mhs.empat@mail.ugm.ac.id')
           from (select sistemasisten.thl_monitor() m) x), 'monitor: pengaturan, tanggal server, dan penanda pegawai (tendik media) vs THL/mahasiswa');
select ok((select l -> 'presensi' ->> 'masuk_area' = 'di_area' and l -> 'presensi' ->> 'pulang_area' = 'di_area' and (l -> 'presensi' ->> 'pulang_jarak')::int = 30 and l ->> 'dikoreksi_oleh' is null
           from jsonb_array_elements(sistemasisten.thl_monitor() -> 'logbook') l where l ->> 'aktivitas' = 'Mengedit video profil'), 'monitor: jarak datang & pulang per logbook');

-- ======================================================== 13. akses & privasi
call sebagai('tidak.terdaftar@gmail.com');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(0, 0))', uji_pk('Media DTGD')), 'tidak memiliki akses');
select harus_gagal('select sistemasisten.koreksi_presensi(null, null, ''{}'')', 'tidak memiliki akses');
call sebagai('mhs.satu@mail.ugm.ac.id');
select harus_gagal(format('select sistemasisten.presensi_datang(%L, uji_lok(0, 0))', uji_pk('Media DTGD')), 'tidak terdaftar');
select harus_gagal('select * from sistemasisten.thl_presensi', 'permission denied');
reset role;
set role anon;
select harus_gagal('select sistemasisten.presensi_datang(gen_random_uuid(), null)', 'permission denied');
reset role;
select ok((select relrowsecurity from pg_class where oid = 'sistemasisten.thl_presensi'::regclass) and not has_table_privilege('authenticated', 'sistemasisten.thl_presensi', 'select')
          and not has_function_privilege('authenticated', 'private.sa_cek_lokasi(jsonb)', 'execute') and not has_function_privilege('authenticated', 'private.sa_cek_pemantau()', 'execute'),
          'tabel & helper presensi tidak bisa diakses langsung');
select ok(not exists (select 1 from information_schema.columns where table_schema = 'sistemasisten' and table_name = 'thl_presensi' and column_name ~* 'lat|lng|lon|koordinat|ip')
          and not exists (select 1 from core.audit_log where tabel = 'thl_presensi' and (coalesce(data_baru, '{}') || coalesce(data_lama, '{}'))::text ~ '"lat"|"lng"'),
          'koordinat THL tidak disimpan (hanya jarak & akurasi)');
select ok((select count(*) from core.audit_log where tabel = 'pengaturan' and skema = 'sistemasisten' and aksi = 'UPDATE') >= 4, 'perubahan titik/radius tercatat di audit log');

-- satu orang satu sesi terbuka per hari: dijaga indeks unik (ketukan ganda / dua perangkat)
select harus_gagal(format($$insert into sistemasisten.thl_presensi (orang_id, pekerjaan_id, tanggal, masuk_area) select %L, %L, uji_hari(), 'di_area' from generate_series(1, 2)$$,
                   uji_orang(:davina), uji_pk('Media DTGD')), 'thl_presensi_terbuka_idx');

select 'SEMUA UJI PRESENSI THL LULUS' hasil;
