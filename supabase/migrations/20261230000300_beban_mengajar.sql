-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS - Dashboard Eksekutif: Pembagian Beban Mengajar (30 Des 2026)
-- Pengganti "Pembagian Beban Mengajar.xlsx" (matriks beban tugas dosen per semester).
--
-- Model (sama dengan Excel):
--   * Satu KOLOM matriks = satu kelas mata kuliah pada satu semester dan satu lembar
--     (program S1 reguler / IUP per semester kurikulum, S2, S2 MBR, S3).
--   * Satu SEL = porsi dosen di kelas itu: 1 = penuh; pecahan = sebagian pertemuan (4/14).
--   * Baris tanpa nama di Excel (dosen luar) = kolom "luar" pada kelas.
-- Rumus:
--   jumlah pengampu (kelas) = jumlah semua isian kolom, termasuk dosen luar
--   beban dosen (SKS)       = jumlah kelas x isian x SKS / jumlah pengampu
--   Akibatnya jumlah beban semua pengampu satu kelas selalu = jumlah kelas x SKS.
--
-- Sumber data:
--   * Mata kuliah (kode, nama, SKS, sifat) dibaca langsung dari SIPORTO (siporto.mata_kuliah), tidak disalin.
--     sks_khusus / sifat_khusus hanya diisi bila berbeda atau kosong di SIPORTO, dan ditandai di layar.
--   * Dosen dari core.dosen (Pengguna & Akses): Aktif, Tugas Belajar, dan Pensiun (purna tugas yang diperbantukan).
--
-- Akses: HANYA superadmin (baca dan tulis), diperiksa di private.bm_cek(). Bila kelak dibuka untuk pejabat,
--   cukup ubah fungsi itu. Tabel memakai RLS tanpa grant; semua lewat RPC sipintas.bm_*.
--
-- Jalankan SETELAH 20261230000200_siporto_cek_nama.sql. Aman dijalankan ulang. Tidak perlu mengubah Exposed schemas.
-- Uji: supabase/tests/32_uji_beban_mengajar.sql (lihat db_beban_mengajar.sh).
-- =====================================================================

-- ---------------------------------------------------------------- 1. tabel
create table if not exists sipintas.bm_semester (
  kode        text primary key check (kode ~ '^(19|20)[0-9]{2}-[12]$'),
  sks_normal  numeric(4,2) not null default 4 check (sks_normal between 0 and 24),
  dikunci     boolean not null default false,
  catatan     text check (length(catatan) <= 1000),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table sipintas.bm_semester is 'Semester yang punya matriks beban mengajar. Kode sama dengan SIPORTO: 2026-1 = Gasal 2026/2027, 2026-2 = Genap 2026/2027.';
comment on column sipintas.bm_semester.sks_normal is 'Beban normal per dosen aktif (SKS) untuk menghitung kelebihan mengajar; di Excel: 4.';

create table if not exists sipintas.bm_kelas (
  id            uuid primary key default gen_random_uuid(),
  semester      text not null references sipintas.bm_semester(kode) on update cascade on delete cascade,
  program       text not null check (program in ('S1','IUP','S2','MBR','S3')),
  semester_ke   smallint check (semester_ke between 1 and 8),
  mk_id         uuid not null references siporto.mata_kuliah(id),
  kelas         text not null default 'A' check (kelas ~ '^[A-Z0-9]{1,5}$'),
  jumlah_kelas  smallint not null default 1 check (jumlah_kelas between 1 and 20),
  sks_khusus    numeric(4,2) check (sks_khusus between 0 and 24),
  sifat_khusus  text check (sifat_khusus in ('W','PW','P','U')),
  luar          text check (luar ~ '^[0-9]{1,3}([.][0-9]{1,4})?(/[1-9][0-9]{0,2})?$'),
  luar_nilai    numeric generated always as (split_part(luar, '/', 1)::numeric / coalesce(nullif(split_part(luar, '/', 2), '')::numeric, 1)) stored,
  luar_dari     text check (length(luar_dari) <= 120),
  catatan       text check (length(catatan) <= 500),
  urutan        smallint not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint bm_kelas_lembar_cek check ((program in ('S1','IUP')) = (semester_ke is not null)),
  constraint bm_kelas_luar_cek check (luar_nilai > 0 and luar_nilai <= 20)
);
create unique index if not exists bm_kelas_uq on sipintas.bm_kelas (semester, program, coalesce(semester_ke, 0), mk_id, kelas);
create index if not exists bm_kelas_mk_idx on sipintas.bm_kelas (mk_id);
comment on table sipintas.bm_kelas is 'Kolom matriks beban mengajar: satu kelas mata kuliah per semester dan lembar (program + semester kurikulum).';
comment on column sipintas.bm_kelas.luar is 'Dosen luar yang diminta (baris tanpa nama di Excel): jumlah orang atau pecahan pertemuan. Ikut dihitung sebagai pengampu.';
comment on column sipintas.bm_kelas.sks_khusus is 'SKS yang dipakai bila berbeda dengan SIPORTO. Kosong = mengikuti SIPORTO.';

create table if not exists sipintas.bm_isi (
  kelas_id    uuid not null references sipintas.bm_kelas(id) on delete cascade,
  orang_id    uuid not null references core.orang(id),
  isian       text not null check (isian ~ '^[0-9]{1,3}([.][0-9]{1,4})?(/[1-9][0-9]{0,2})?$'),
  nilai       numeric generated always as (split_part(isian, '/', 1)::numeric / coalesce(nullif(split_part(isian, '/', 2), '')::numeric, 1)) stored,
  updated_at  timestamptz not null default now(),
  primary key (kelas_id, orang_id),
  constraint bm_isi_nilai_cek check (nilai > 0 and nilai <= 20)
);
create index if not exists bm_isi_orang_idx on sipintas.bm_isi (orang_id);
comment on table sipintas.bm_isi is 'Isi matriks: porsi dosen di satu kelas. isian disimpan seperti diketik (1, 0.5, 4/14); nilai = hasil baginya.';

do $$
declare t text;
begin
  foreach t in array array['bm_semester','bm_kelas','bm_isi'] loop
    execute format('alter table sipintas.%I enable row level security', t);
    execute format('revoke all on sipintas.%I from public, anon, authenticated', t);
    execute format('drop trigger if exists trg_upd on sipintas.%I', t);
    execute format('create trigger trg_upd before update on sipintas.%I for each row execute function private.set_updated_at()', t);
  end loop;
end $$;
drop trigger if exists trg_audit on sipintas.bm_semester;
create trigger trg_audit after insert or update or delete on sipintas.bm_semester for each row execute function private.catat_audit('kode');
drop trigger if exists trg_audit on sipintas.bm_kelas;
create trigger trg_audit after insert or update or delete on sipintas.bm_kelas for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.bm_isi;
create trigger trg_audit after insert or update or delete on sipintas.bm_isi for each row execute function private.catat_audit('kelas_id');

-- ---------------------------------------------------------------- 2. fungsi bantu
-- Satu-satunya pintu akses fitur ini.
create or replace function private.bm_cek()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or not coalesce(private.is_superadmin(), false) then
    raise exception 'Pembagian Beban Mengajar hanya untuk superadmin.' using errcode = '42501';
  end if;
end $$;

-- Semester harus ada dan tidak dikunci (baris semester dikunci selama transaksi agar tidak balapan dengan "Kunci").
create or replace function private.bm_cek_ubah(p_semester text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_kunci boolean;
begin
  perform private.bm_cek();
  select s.dikunci into v_kunci from sipintas.bm_semester s where s.kode = p_semester for share;
  if not found then raise exception 'Semester % belum punya matriks beban mengajar.', coalesce(p_semester, '-') using errcode = 'P0002'; end if;
  if v_kunci then raise exception '% sudah dikunci. Buka kunci dahulu untuk mengubah.', private.sp_label_semester(p_semester) using errcode = '55000'; end if;
end $$;

-- Rapikan isian: ' 4 / 14 ' -> '4/14'; '0,5' -> '0.5'; kosong atau 0 -> null (hapus). Format lain ditolak.
create or replace function private.bm_isian(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := replace(regexp_replace(coalesce(p, ''), '\s', '', 'g'), ',', '.'); n numeric;
begin
  if v = '' then return null; end if;
  if v !~ '^[0-9]{1,3}([.][0-9]{1,4})?(/[1-9][0-9]{0,2})?$' then
    raise exception 'Isian "%" tidak dikenali. Tulis 1, 0,5, atau pecahan pertemuan seperti 4/14.', left(p, 20) using errcode = '22023';
  end if;
  n := split_part(v, '/', 1)::numeric / coalesce(nullif(split_part(v, '/', 2), '')::numeric, 1);
  if n = 0 then return null; end if;
  if n > 20 then raise exception 'Isian "%" terlalu besar (maksimal 20).', left(p, 20) using errcode = '22023'; end if;
  return v;
end $$;

create or replace function private.bm_jenjang(p_program text)
returns text language sql immutable set search_path = '' as $$
  select case p_program when 'S1' then 'S1' when 'IUP' then 'S1' when 'S2' then 'S2' when 'MBR' then 'S2' when 'S3' then 'S3' end
$$;

-- Kunci urut dosen = urutan di Excel (masa kerja): NIP PNS/PPPK dulu menurut TMT lalu tanggal lahir, kemudian pegawai tetap UGM.
create or replace function private.bm_urut_dosen(p_nip text)
returns text language sql immutable set search_path = '' as $$
  select case when p_nip ~ '^(19|20)[0-9]{16}$' then '0' || substr(p_nip, 9, 6) || substr(p_nip, 1, 8)
              when p_nip ~ '^111[0-9]{15}$'     then '1' || substr(p_nip, 10, 6) || substr(p_nip, 4, 6)
              else '2' end
$$;

-- ---------------------------------------------------------------- 3. RPC baca
-- Data satu tahun akademik (Gasal + Genap) untuk semester terpilih. p_semester null/tidak ada -> semester terbaru.
create or replace function sipintas.bm_data(p_semester text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_sem text; v_dua text[];
begin
  perform private.bm_cek();
  select s.kode into v_sem from sipintas.bm_semester s order by (s.kode = p_semester) desc nulls last, s.kode desc limit 1;
  v_dua := array[left(v_sem, 4) || '-1', left(v_sem, 4) || '-2'];
  return jsonb_build_object(
    'semester', v_sem,
    'semester_siporto', (select g.semester_aktif from siporto.pengaturan g where g.id),
    'dibuat', now(),
    'daftar', coalesce((select jsonb_agg(jsonb_build_object('kode', s.kode, 'label', private.sp_label_semester(s.kode), 'sks_normal', s.sks_normal,
                   'dikunci', s.dikunci, 'catatan', s.catatan, 'updated_at', s.updated_at,
                   'kelas', (select count(*) from sipintas.bm_kelas k where k.semester = s.kode)) order by s.kode desc)
                 from sipintas.bm_semester s), '[]'),
    'kelas', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'semester', k.semester, 'program', k.program, 'ke', k.semester_ke,
                   'mk_id', k.mk_id, 'kode', m.kode, 'nama', m.nama, 'kurikulum', m.kurikulum_id, 'sks', m.sks, 'sifat', m.sifat, 'mk_aktif', m.aktif,
                   'kelas', k.kelas, 'n', k.jumlah_kelas, 'sks_khusus', k.sks_khusus, 'sifat_khusus', k.sifat_khusus,
                   'luar', k.luar, 'luar_dari', k.luar_dari, 'catatan', k.catatan, 'urutan', k.urutan)
                   order by k.semester, k.program, k.semester_ke, k.urutan, m.kode, k.kelas)
                 from sipintas.bm_kelas k join siporto.mata_kuliah m on m.id = k.mk_id where k.semester = any (v_dua)), '[]'),
    'isi', coalesce((select jsonb_agg(jsonb_build_array(i.kelas_id, i.orang_id, i.isian))
                 from sipintas.bm_isi i join sipintas.bm_kelas k on k.id = i.kelas_id where k.semester = any (v_dua)), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'kode', x.kode, 'nama', x.nama, 'gelar', x.gelar, 'status', x.status) order by x.urut, x.nama)
                 from (select o.id, d.kode_dosen as kode, o.nama, coalesce(d.nama_gelar, o.nama) as gelar, coalesce(nullif(d.status, ''), 'Aktif') as status,
                              private.bm_urut_dosen(d.nip) as urut
                       from core.orang o left join core.dosen d on d.orang_id = o.id
                       where (d.orang_id is not null and d.status <> 'Nonaktif' and (o.aktif or d.status = 'Pensiun'))
                          or exists (select 1 from sipintas.bm_isi i join sipintas.bm_kelas k on k.id = i.kelas_id
                                     where i.orang_id = o.id and k.semester = any (v_dua))) x), '[]'));
end $$;
comment on function sipintas.bm_data(text) is 'Matriks beban mengajar satu tahun akademik (superadmin). NIP tidak dikirim; hanya dipakai untuk urutan.';

-- Katalog MK SIPORTO untuk satu program; tawar/pengampu dari penawaran SIPORTO pada semester itu.
create or replace function sipintas.bm_katalog(p_program text, p_semester text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.bm_cek();
  if private.bm_jenjang(p_program) is null then raise exception 'Program tidak dikenal.' using errcode = '22023'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'kode', m.kode, 'nama', m.nama, 'sks', m.sks, 'ke', m.semester, 'sifat', m.sifat,
                          'kurikulum', m.kurikulum_id, 'tahun', c.tahun, 'tawar', w.id is not null,
                          'pengampu', coalesce((select jsonb_agg(coalesce(d.kode_dosen, o.nama) order by g.urutan)
                                                from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                                                where g.penawaran_id = w.id), '[]'))
                          order by c.tahun desc, m.semester nulls last, m.kode)
                   from siporto.mata_kuliah m
                   join siporto.kurikulum c on c.id = m.kurikulum_id and c.jenjang = private.bm_jenjang(p_program)
                   left join siporto.penawaran w on w.mk_id = m.id and w.semester = p_semester
                   where m.aktif), '[]');
end $$;

-- ---------------------------------------------------------------- 4. RPC tulis
-- Semester baru: kosong, atau menyalin susunan MK (dan pembagian dosennya) dari semester lain.
create or replace function sipintas.bm_buat_semester(p_kode text, p_salin text default null, p_isi boolean default true)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_kode text := btrim(coalesce(p_kode, '')); v_asal sipintas.bm_semester; n_kelas int := 0; n_isi int := 0;
begin
  perform private.bm_cek();
  if v_kode !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Kode semester tidak valid (contoh 2026-2 = Genap 2026/2027).' using errcode = '22023'; end if;
  if exists (select 1 from sipintas.bm_semester s where s.kode = v_kode) then
    raise exception 'Matriks % sudah ada.', private.sp_label_semester(v_kode) using errcode = '23505';
  end if;
  if nullif(p_salin, '') is not null then
    select * into v_asal from sipintas.bm_semester s where s.kode = p_salin;
    if not found then raise exception 'Semester asal tidak ditemukan.' using errcode = 'P0002'; end if;
  end if;
  insert into sipintas.bm_semester (kode, sks_normal) values (v_kode, coalesce(v_asal.sks_normal, 4));
  if v_asal.kode is not null then
    with peta as materialized (
      select gen_random_uuid() as baru, k.* from sipintas.bm_kelas k where k.semester = v_asal.kode
    ), kls as (
      insert into sipintas.bm_kelas (id, semester, program, semester_ke, mk_id, kelas, jumlah_kelas, sks_khusus, sifat_khusus, luar, luar_dari, catatan, urutan)
      select p.baru, v_kode, p.program, p.semester_ke, p.mk_id, p.kelas, p.jumlah_kelas, p.sks_khusus, p.sifat_khusus,
             case when p_isi then p.luar end, case when p_isi then p.luar_dari end, p.catatan, p.urutan
      from peta p returning id
    ), sel as (
      insert into sipintas.bm_isi (kelas_id, orang_id, isian)
      select p.baru, i.orang_id, i.isian from peta p join sipintas.bm_isi i on i.kelas_id = p.id where p_isi
      returning 1
    )
    select (select count(*) from kls), (select count(*) from sel) into n_kelas, n_isi;
  end if;
  return jsonb_build_object('kode', v_kode, 'kelas', n_kelas, 'isi', n_isi);
end $$;

-- Pengaturan semester: beban normal, catatan, kunci/buka kunci. Selain dikunci, perubahan butuh semester yang terbuka.
create or replace function sipintas.bm_atur_semester(p_kode text, p jsonb)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_normal numeric;
begin
  perform private.bm_cek();
  if not exists (select 1 from sipintas.bm_semester s where s.kode = p_kode) then raise exception 'Semester tidak ditemukan.' using errcode = 'P0002'; end if;
  if p ? 'sks_normal' or p ? 'catatan' then
    perform private.bm_cek_ubah(p_kode);
    if p ? 'sks_normal' then
      if coalesce(p ->> 'sks_normal', '') !~ '^[0-9]{1,2}([.][0-9]{1,2})?$' or (p ->> 'sks_normal')::numeric > 24 then
        raise exception 'Beban normal harus 0-24 SKS.' using errcode = '22023';
      end if;
      v_normal := (p ->> 'sks_normal')::numeric;
    end if;
    update sipintas.bm_semester s set sks_normal = coalesce(v_normal, s.sks_normal),
      catatan = case when p ? 'catatan' then private.sp_teks(p ->> 'catatan', 1000) else s.catatan end
    where s.kode = p_kode;
  end if;
  if p ? 'dikunci' then
    update sipintas.bm_semester s set dikunci = coalesce((p ->> 'dikunci')::boolean, false) where s.kode = p_kode;
  end if;
end $$;

create or replace function sipintas.bm_hapus_semester(p_kode text)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.bm_cek_ubah(p_kode);
  delete from sipintas.bm_semester where kode = p_kode;
end $$;

-- Tambah MK ke satu lembar: setiap MK x setiap label kelas = satu kolom. Kolom yang sudah ada dilewati.
-- p_pengampu = true -> kolom baru langsung diisi 1 untuk dosen pengampu di penawaran SIPORTO semester itu.
create or replace function sipintas.bm_tambah_kelas(p_semester text, p_program text, p_ke int, p_mk uuid[], p_kelas text[], p_pengampu boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_urut int; v_mk uuid; v_kls text; v_id uuid; n int := 0; n_lewat int := 0; n_isi int := 0; x int;
begin
  perform private.bm_cek_ubah(p_semester);
  if private.bm_jenjang(p_program) is null then raise exception 'Program tidak dikenal.' using errcode = '22023'; end if;
  if (p_program in ('S1','IUP')) <> (p_ke is not null) or (p_ke is not null and p_ke not between 1 and 8) then
    raise exception 'Semester kurikulum tidak sesuai untuk program ini.' using errcode = '22023';
  end if;
  if coalesce(cardinality(p_mk), 0) = 0 then raise exception 'Pilih minimal satu mata kuliah.' using errcode = '22023'; end if;
  if cardinality(p_mk) > 60 then raise exception 'Maksimal 60 mata kuliah sekali tambah.' using errcode = '22023'; end if;
  if coalesce(cardinality(p_kelas), 0) not between 1 and 10 or exists (select 1 from unnest(p_kelas) y where y is null or y !~ '^[A-Z0-9]{1,5}$') then
    raise exception 'Label kelas harus huruf besar/angka, 1-5 karakter (mis. A, B, IUP).' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(p_mk) y where not exists (
       select 1 from siporto.mata_kuliah m join siporto.kurikulum c on c.id = m.kurikulum_id
       where m.id = y and c.jenjang = private.bm_jenjang(p_program))) then
    raise exception 'Ada mata kuliah yang tidak ditemukan di SIPORTO untuk jenjang %.', private.bm_jenjang(p_program) using errcode = '22023';
  end if;
  select coalesce(max(k.urutan), 0) into v_urut from sipintas.bm_kelas k
  where k.semester = p_semester and k.program = p_program and k.semester_ke is not distinct from p_ke;
  foreach v_mk in array p_mk loop
    foreach v_kls in array p_kelas loop
      if exists (select 1 from sipintas.bm_kelas k where k.semester = p_semester and k.program = p_program
                   and k.semester_ke is not distinct from p_ke and k.mk_id = v_mk and k.kelas = v_kls) then
        n_lewat := n_lewat + 1; continue;
      end if;
      v_urut := v_urut + 1;
      -- kelas tambahan mengikuti SKS/sifat khusus kelas lain MK yang sama di lembar ini
      insert into sipintas.bm_kelas (semester, program, semester_ke, mk_id, kelas, urutan, sks_khusus, sifat_khusus)
      select p_semester, p_program, p_ke, v_mk, v_kls, v_urut, s.sks_khusus, s.sifat_khusus
      from (select 1) satu left join lateral (
        select k.sks_khusus, k.sifat_khusus from sipintas.bm_kelas k where k.semester = p_semester and k.program = p_program
          and k.semester_ke is not distinct from p_ke and k.mk_id = v_mk limit 1) s on true
      returning id into v_id;
      n := n + 1;
      if coalesce(p_pengampu, false) then
        insert into sipintas.bm_isi (kelas_id, orang_id, isian)
        select v_id, g.orang_id, '1' from siporto.penawaran w join siporto.pengampu g on g.penawaran_id = w.id
        where w.semester = p_semester and w.mk_id = v_mk;
        get diagnostics x = row_count; n_isi := n_isi + x;
      end if;
    end loop;
  end loop;
  return jsonb_build_object('ditambah', n, 'dilewati', n_lewat, 'isi', n_isi);
end $$;

-- Ubah satu kolom. SKS & sifat berlaku untuk semua kelas MK itu di lembar yang sama; sisanya hanya kelas ini.
-- Nilai SKS/sifat yang sama dengan SIPORTO disimpan sebagai kosong (= mengikuti SIPORTO).
create or replace function sipintas.bm_ubah_kelas(p_id uuid, p jsonb)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare k sipintas.bm_kelas; m siporto.mata_kuliah; v_sks numeric; v_sifat text; v_kelas text;
begin
  perform private.bm_cek();
  select * into k from sipintas.bm_kelas where id = p_id;
  if not found then raise exception 'Kelas tidak ditemukan. Muat ulang data.' using errcode = 'P0002'; end if;
  perform private.bm_cek_ubah(k.semester);
  select * into m from siporto.mata_kuliah where id = k.mk_id;

  if p ? 'sks' then
    if nullif(btrim(coalesce(p ->> 'sks', '')), '') is not null then
      if (p ->> 'sks') !~ '^[0-9]{1,2}([.,][0-9]{1,2})?$' or replace(p ->> 'sks', ',', '.')::numeric > 24 then
        raise exception 'SKS harus 0-24.' using errcode = '22023';
      end if;
      v_sks := nullif(replace(p ->> 'sks', ',', '.')::numeric, m.sks::numeric);
    end if;
    update sipintas.bm_kelas x set sks_khusus = v_sks
    where x.semester = k.semester and x.program = k.program and x.semester_ke is not distinct from k.semester_ke and x.mk_id = k.mk_id
      and x.sks_khusus is distinct from v_sks;
  end if;
  if p ? 'sifat' then
    v_sifat := nullif(upper(btrim(coalesce(p ->> 'sifat', ''))), '');
    if v_sifat is not null and v_sifat not in ('W','PW','P','U') then raise exception 'Sifat harus W, PW, P, atau U.' using errcode = '22023'; end if;
    v_sifat := nullif(v_sifat, coalesce(m.sifat, ''));
    update sipintas.bm_kelas x set sifat_khusus = v_sifat
    where x.semester = k.semester and x.program = k.program and x.semester_ke is not distinct from k.semester_ke and x.mk_id = k.mk_id
      and x.sifat_khusus is distinct from v_sifat;
  end if;
  if p ? 'n' then
    if coalesce(p ->> 'n', '') !~ '^[0-9]{1,2}$' or (p ->> 'n')::int not between 1 and 20 then
      raise exception 'Jumlah kelas harus 1-20.' using errcode = '22023';
    end if;
    update sipintas.bm_kelas set jumlah_kelas = (p ->> 'n')::int where id = p_id;
  end if;
  if p ? 'kelas' then
    v_kelas := upper(btrim(coalesce(p ->> 'kelas', '')));
    if v_kelas !~ '^[A-Z0-9]{1,5}$' then raise exception 'Label kelas harus huruf/angka, 1-5 karakter (mis. A, B, IUP).' using errcode = '22023'; end if;
    if exists (select 1 from sipintas.bm_kelas x where x.id <> p_id and x.semester = k.semester and x.program = k.program
                 and x.semester_ke is not distinct from k.semester_ke and x.mk_id = k.mk_id and x.kelas = v_kelas) then
      raise exception 'Kelas % untuk % sudah ada di lembar ini.', v_kelas, m.nama using errcode = '23505';
    end if;
    update sipintas.bm_kelas set kelas = v_kelas where id = p_id;
  end if;
  if p ? 'luar' then update sipintas.bm_kelas set luar = private.bm_isian(p ->> 'luar') where id = p_id; end if;
  if p ? 'luar_dari' then update sipintas.bm_kelas set luar_dari = private.sp_teks(p ->> 'luar_dari', 120) where id = p_id; end if;
  if p ? 'catatan' then update sipintas.bm_kelas set catatan = private.sp_teks(p ->> 'catatan', 500) where id = p_id; end if;
end $$;

create or replace function sipintas.bm_hapus_kelas(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_sem text;
begin
  perform private.bm_cek();
  select k.semester into v_sem from sipintas.bm_kelas k where k.id = p_id;
  if not found then raise exception 'Kelas tidak ditemukan. Muat ulang data.' using errcode = 'P0002'; end if;
  perform private.bm_cek_ubah(v_sem);
  delete from sipintas.bm_kelas where id = p_id;
end $$;

-- Susun ulang kolom: urutan = posisi id di larik.
create or replace function sipintas.bm_urutkan(p_semester text, p_ids uuid[])
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.bm_cek_ubah(p_semester);
  if coalesce(cardinality(p_ids), 0) not between 1 and 500 then raise exception 'Daftar kolom tidak valid.' using errcode = '22023'; end if;
  update sipintas.bm_kelas k set urutan = u.posisi
  from unnest(p_ids) with ordinality as u(id, posisi)
  where k.id = u.id and k.semester = p_semester and k.urutan is distinct from u.posisi::smallint;
end $$;

-- Simpan perubahan sel sekaligus. p_baris = [{k: kelas_id, o: orang_id | null (dosen luar), v: isian | null (kosongkan)}].
-- Semua tersimpan atau tidak sama sekali.
create or replace function sipintas.bm_simpan_isi(p_semester text, p_baris jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare b jsonb; v_k uuid; v_o uuid; v text; n int := 0;
begin
  perform private.bm_cek_ubah(p_semester);
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then raise exception 'Tidak ada perubahan.' using errcode = '22023'; end if;
  if jsonb_array_length(p_baris) > 1000 then raise exception 'Maksimal 1000 sel sekali simpan.' using errcode = '22023'; end if;
  for b in select x from jsonb_array_elements(p_baris) x loop
    v_k := (b ->> 'k')::uuid; v_o := nullif(b ->> 'o', '')::uuid; v := private.bm_isian(b ->> 'v');
    if not exists (select 1 from sipintas.bm_kelas k where k.id = v_k and k.semester = p_semester) then
      raise exception 'Kolom mata kuliah sudah dihapus atau berpindah semester. Muat ulang data.' using errcode = 'P0002';
    end if;
    if v_o is null then
      update sipintas.bm_kelas set luar = v where id = v_k and luar is distinct from v;
    elsif v is null then
      delete from sipintas.bm_isi where kelas_id = v_k and orang_id = v_o;
    else
      if not exists (select 1 from core.dosen d where d.orang_id = v_o) then raise exception 'Dosen tidak dikenal.' using errcode = '22023'; end if;
      insert into sipintas.bm_isi (kelas_id, orang_id, isian) values (v_k, v_o, v)
      on conflict (kelas_id, orang_id) do update set isian = excluded.isian where sipintas.bm_isi.isian is distinct from excluded.isian;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- 5. SIPORTO: MK yang dipakai matriks tidak boleh dihapus permanen
-- (sama dengan 20261123000600, ditambah pemeriksaan sipintas.bm_kelas)
create or replace function siporto.hapus_mk(p_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('menghapus mata kuliah');
  if exists (select 1 from siporto.penawaran where mk_id = p_id) or exists (select 1 from sipintas.bm_kelas where mk_id = p_id) then
    update siporto.mata_kuliah set aktif = false where id = p_id;
    return 'nonaktif';
  end if;
  delete from siporto.mata_kuliah where id = p_id;
  if not found then raise exception 'MK tidak ditemukan.'; end if;
  return 'dihapus';
end $$;

-- ---------------------------------------------------------------- 6. SIPINTAS: daftar pilihan dosen
-- Purna tugas tanpa email (dimasukkan khusus untuk matriks ini) tidak bisa login, jadi jangan muncul di pilihan
-- pembimbing/penguji SIPINTAS. Kolom & opsi view sama dengan 20261119000600; hanya klausa where yang baru.
create or replace view sipintas.v_dosen with (security_invoker = true) as
select d.orang_id, d.kode_dosen, o.nama, coalesce(d.nama_gelar, o.nama) as nama_gelar, o.email, d.status
from core.dosen d join core.orang o on o.id = d.orang_id
where not (d.status is not distinct from 'Pensiun' and o.email is null);

-- ---------------------------------------------------------------- 7. grant
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'sipintas' and p.proname like 'bm\_%' loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'bm\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
revoke all on function siporto.hapus_mk(uuid) from public, anon;
grant execute on function siporto.hapus_mk(uuid) to authenticated, service_role;

notify pgrst, 'reload schema';
