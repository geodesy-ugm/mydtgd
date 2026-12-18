-- =====================================================================
-- MyDTGD v2.0 — Pesan Ruang: PESERTA / UNDANGAN agenda (26 Nov 2026)
-- Keputusan Calvin: agenda (mis. rapat departemen) dapat diberi tag peserta agar muncul di "Agenda hari ini"
-- pada Pengingat portal orang yang terlibat, walaupun bukan ia yang memesan.
--   * Jenis tag: seluruh dosen aktif, seluruh tendik aktif, dosen satu lab, perorangan (dosen/tendik). Tag kelompok
--     disimpan sebagai ATURAN (bukan daftar email): dosen baru otomatis ikut, yang nonaktif otomatis keluar.
--   * Yang boleh mengatur: pemesan (agenda miliknya) dan admin/superadmin (semua agenda); non-admin tidak untuk
--     tanggal lampau (sama dengan aturan ubah). Satu agenda atau "agenda ini & berikutnya" dalam seri.
--   * Tidak mengirim email; kirim email undangan hanya bila dipilih (notifikasi jenis 'undangan').
--   * Orang di CC tetap dianggap terlibat (perilaku lama tidak berubah).
-- Isi: tabel pesanruang.peserta, private.pr_terlibat(), RPC pesanruang.atur_peserta(); agenda() + rincian() mengirim
-- tanda `diundang` & daftar peserta; core.ringkasan_saya() menghitung agenda undangan.
-- Jalankan SETELAH 20261126000200_pengguna_akses.sql. Aman dijalankan ulang.
-- =====================================================================

create table if not exists pesanruang.peserta (
  id           bigint generated always as identity primary key,
  pesanan_id   bigint not null references pesanruang.pesanan(id) on delete cascade,
  jenis        text not null check (jenis in ('dosen','tendik','lab','orang')),
  nilai        text not null default '',
  dibuat_oleh  uuid references core.orang(id) on delete set null,
  created_at   timestamptz not null default now(),
  unique (pesanan_id, jenis, nilai),
  check ((jenis in ('dosen','tendik') and nilai = '') or (jenis in ('lab','orang') and btrim(nilai) <> ''))
);
comment on table pesanruang.peserta is 'Tag peserta agenda: dosen/tendik (seluruh yang aktif), lab (nama lab dosen), orang (email). Untuk Pengingat portal.';
create index if not exists peserta_jenis_nilai_idx on pesanruang.peserta (jenis, nilai);
alter table pesanruang.peserta enable row level security;
revoke all on pesanruang.peserta from public, anon, authenticated;
drop trigger if exists trg_audit on pesanruang.peserta;
create trigger trg_audit after insert or delete on pesanruang.peserta for each row execute function private.catat_audit();

-- notifikasi: jenis baru 'undangan'
do $$
declare c text;
begin
  for c in select conname from pg_constraint where conrelid = 'pesanruang.notifikasi'::regclass and contype = 'c'
            and pg_get_constraintdef(oid) like '%jenis%' loop
    execute format('alter table pesanruang.notifikasi drop constraint %I', c);
  end loop;
  alter table pesanruang.notifikasi add constraint notifikasi_jenis_check check (jenis in ('baru','ubah','batal','undangan'));
end $$;

-- ---------------------------------------------------------------- keterlibatan pengguna yang sedang login
-- 'pemesan' | 'undangan' (di-CC atau di-tag) | null
create or replace function private.pr_terlibat(p_id bigint, p_pemilik uuid, p_email_pemilik text, p_cc text[])
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_email text := private.email_saya();
  v_jenis text[];
  v_lab   text;
begin
  if v_me is null then return null; end if;
  if p_pemilik = v_me or (p_pemilik is null and p_email_pemilik = v_email) then return 'pemesan'; end if;
  if v_email = any (coalesce(p_cc, '{}')) then return 'undangan'; end if;
  if not exists (select 1 from pesanruang.peserta t where t.pesanan_id = p_id) then return null; end if;
  v_jenis := private.jenis_saya();
  select nullif(btrim(d.lab), '') into v_lab from core.dosen d where d.orang_id = v_me;
  if exists (select 1 from pesanruang.peserta t where t.pesanan_id = p_id and (
        (t.jenis = 'dosen' and 'dosen' = any (v_jenis)) or (t.jenis = 'tendik' and 'tendik' = any (v_jenis))
        or (t.jenis = 'lab' and 'dosen' = any (v_jenis) and t.nilai = v_lab) or (t.jenis = 'orang' and t.nilai = v_email))) then
    return 'undangan';
  end if;
  return null;
end $$;

-- Label & daftar peserta satu agenda. p_nama = tampilkan nama perorangan (pengguna Pesan Ruang); selain itu hanya kelompok.
create or replace function private.pr_peserta_json(p_id bigint, p_nama boolean)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.j order by x.urut, x.lbl), '[]') from (
    select case t.jenis when 'dosen' then 1 when 'tendik' then 2 when 'lab' then 3 else 4 end urut,
           coalesce(o.nama, t.nilai) lbl,
           jsonb_build_object('jenis', t.jenis, 'nilai', t.nilai,
             'label', case t.jenis when 'dosen' then 'Seluruh Dosen' when 'tendik' then 'Seluruh Tendik'
                                    when 'lab' then 'Dosen Lab. ' || t.nilai
                                    else coalesce(nullif(d.nama_gelar, ''), o.nama, t.nilai) end) j
    from pesanruang.peserta t
    left join core.orang o on t.jenis = 'orang' and o.email = t.nilai
    left join core.dosen d on d.orang_id = o.id
    where t.pesanan_id = p_id and (p_nama or t.jenis <> 'orang')
    union all
    select 5, '', jsonb_build_object('jenis', 'orang_jumlah', 'nilai', count(*)::text, 'label', count(*) || ' orang lainnya')
    from pesanruang.peserta t where t.pesanan_id = p_id and t.jenis = 'orang' and not p_nama having count(*) > 0
  ) x
$$;

-- Daftar email penerima dari daftar tag (untuk email undangan opsional).
create or replace function private.pr_email_peserta(p jsonb)
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct e), '{}') from (
    select o.email e from core.dosen d join core.orang o on o.id = d.orang_id
     where o.aktif and d.status in ('Aktif','') and exists (select 1 from jsonb_array_elements(p) x where x ->> 'jenis' = 'dosen')
    union all
    select o.email from core.tendik t join core.orang o on o.id = t.orang_id
     where o.aktif and t.status in ('Aktif','') and exists (select 1 from jsonb_array_elements(p) x where x ->> 'jenis' = 'tendik')
    union all
    select o.email from core.dosen d join core.orang o on o.id = d.orang_id
     where o.aktif and d.status in ('Aktif','') and d.lab in (select x ->> 'nilai' from jsonb_array_elements(p) x where x ->> 'jenis' = 'lab')
    union all
    select x ->> 'nilai' from jsonb_array_elements(p) x where x ->> 'jenis' = 'orang'
  ) s where e is not null
$$;

revoke all on function private.pr_terlibat(bigint, uuid, text, text[]), private.pr_peserta_json(bigint, boolean),
  private.pr_email_peserta(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC: atur peserta
-- p_peserta = [{"jenis":"dosen"}, {"jenis":"lab","nilai":"Survei Hidrografi"}, {"jenis":"orang","nilai":"x@ugm.ac.id"}, …]
-- Mengganti seluruh tag pada agenda ini (atau agenda ini & berikutnya dalam seri).
create or replace function pesanruang.atur_peserta(p_id bigint, p_peserta jsonb, p_lingkup text default 'satu', p_kirim_email boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  x        pesanruang.pesanan;
  v_admin  boolean := private.pr_admin();
  v_saya   uuid := private.orang_saya();
  v_ids    bigint[];
  v_bersih jsonb := '[]';
  v_baru   jsonb;
  v_email  text[];
  e        jsonb;
  v_j      text;
  v_n      text;
  v_pemilik_email text;
begin
  select * into x from pesanruang.pesanan where id = p_id for update;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if v_saya is null or not (v_admin or private.pr_milik(x)) then
    raise exception 'Anda hanya dapat mengatur peserta pada pesanan milik sendiri.' using errcode = '42501';
  end if;
  if not v_admin and x.tanggal < private.pr_hari_ini() then
    raise exception 'Agenda yang sudah lewat hanya bisa diubah admin.' using errcode = '22023';
  end if;
  if p_peserta is null or jsonb_typeof(p_peserta) <> 'array' then raise exception 'Daftar peserta tidak valid.' using errcode = '22023'; end if;
  for e in select * from jsonb_array_elements(p_peserta) loop
    v_j := e ->> 'jenis'; v_n := btrim(coalesce(e ->> 'nilai', ''));
    if v_j in ('dosen','tendik') then v_n := '';
    elsif v_j = 'lab' then
      if not exists (select 1 from core.dosen d where d.lab = v_n) then raise exception 'Lab "%" tidak dikenal.', v_n using errcode = '22023'; end if;
    elsif v_j = 'orang' then
      v_n := lower(v_n);
      if not exists (select 1 from core.orang o where o.email = v_n and o.aktif
                     and (exists (select 1 from core.dosen d where d.orang_id = o.id) or exists (select 1 from core.tendik t where t.orang_id = o.id))) then
        raise exception 'Peserta % tidak ada di daftar dosen/tendik.', v_n using errcode = '22023';
      end if;
    else
      raise exception 'Jenis peserta "%" tidak dikenal.', coalesce(v_j, '') using errcode = '22023';
    end if;
    if not v_bersih @> jsonb_build_array(jsonb_build_object('jenis', v_j, 'nilai', v_n)) then
      v_bersih := v_bersih || jsonb_build_array(jsonb_build_object('jenis', v_j, 'nilai', v_n));
    end if;
  end loop;
  if (select count(*) from jsonb_array_elements(v_bersih) z where z ->> 'jenis' = 'orang') > 100 then
    raise exception 'Peserta perorangan maksimal 100 orang.' using errcode = '22023';
  end if;

  if p_lingkup = 'seri' and x.seri_id is not null then
    select array_agg(id order by tanggal) into v_ids from pesanruang.pesanan where seri_id = x.seri_id and tanggal >= x.tanggal;
  else
    v_ids := array[x.id];
  end if;

  -- tag yang baru ditambahkan (dibanding agenda ini) → untuk email undangan
  select coalesce(jsonb_agg(z), '[]') into v_baru from jsonb_array_elements(v_bersih) z
  where not exists (select 1 from pesanruang.peserta t where t.pesanan_id = x.id and t.jenis = z ->> 'jenis' and t.nilai = z ->> 'nilai');

  delete from pesanruang.peserta where pesanan_id = any (v_ids);
  insert into pesanruang.peserta (pesanan_id, jenis, nilai, dibuat_oleh)
  select i, z ->> 'jenis', z ->> 'nilai', v_saya from unnest(v_ids) i, jsonb_array_elements(v_bersih) z;

  if p_kirim_email and jsonb_array_length(v_baru) > 0 then
    v_pemilik_email := coalesce((select o.email from core.orang o where o.id = x.pemilik_id), x.email_pemilik);
    v_email := array(select u from unnest(private.pr_email_peserta(v_baru)) u
                     where u <> coalesce(v_pemilik_email, '') and not (u = any (x.cc)));
    if cardinality(v_email) > 150 then raise exception 'Penerima email undangan terlalu banyak (maks 150).' using errcode = '22023'; end if;
    if cardinality(v_email) > 0 then
      perform private.pr_antre('undangan', v_ids, coalesce(v_pemilik_email, private.email_saya()), v_email,
        jsonb_build_object('undangan_peserta', (select jsonb_agg(j ->> 'label') from jsonb_array_elements(private.pr_peserta_json(x.id, true)) j)));
    end if;
  end if;
  return jsonb_build_object('ok', true, 'jumlah_agenda', cardinality(v_ids), 'jumlah_tag', jsonb_array_length(v_bersih),
                            'email', coalesce(cardinality(v_email), 0));
end $$;
revoke all on function pesanruang.atur_peserta(bigint, jsonb, text, boolean) from public, anon;
grant execute on function pesanruang.atur_peserta(bigint, jsonb, text, boolean) to authenticated, service_role;

-- ---------------------------------------------------------------- agenda(): + diundang
create or replace function pesanruang.agenda(p_dari date, p_sampai date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_admin boolean := private.pr_admin();
  v_id    uuid    := private.orang_saya();
  v_email text    := private.email_saya();
  v_jenis text[]  := case when private.orang_saya() is not null then private.jenis_saya() else '{}' end;
  v_lab   text    := (select nullif(btrim(d.lab), '') from core.dosen d where d.orang_id = private.orang_saya());
begin
  if p_dari is null or p_sampai is null or p_sampai < p_dari then
    raise exception 'Rentang tanggal tidak valid.' using errcode = '22023';
  end if;
  if p_sampai - p_dari > 100 then
    raise exception 'Rentang agenda maksimal 100 hari per permintaan.' using errcode = '22023';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', x.id, 'seri_id', x.seri_id, 'tipe', x.tipe, 'tanggal', x.tanggal,
            'mulai', to_char(x.mulai, 'HH24:MI'), 'selesai', to_char(x.selesai, 'HH24:MI'),
            'ruang', x.ruang_kode, 'acara', x.acara, 'pic', x.pic, 'peserta', x.peserta, 'versi', x.versi,
            'saya', x.saya, 'ubah', v_admin or x.saya, 'bentrok_lama', x.bentrok_lama,
            'diundang', not x.saya and v_id is not null and (v_email = any (x.cc) or exists (
               select 1 from pesanruang.peserta t where t.pesanan_id = x.id and (
                 (t.jenis = 'dosen' and 'dosen' = any (v_jenis)) or (t.jenis = 'tendik' and 'tendik' = any (v_jenis))
                 or (t.jenis = 'lab' and 'dosen' = any (v_jenis) and t.nilai = v_lab) or (t.jenis = 'orang' and t.nilai = v_email)))),
            'bertag', exists (select 1 from pesanruang.peserta t where t.pesanan_id = x.id))
          order by x.tanggal, x.mulai, x.ruang_kode), '[]')
    from (select p.*, (v_email is not null and case when p.pemilik_id is not null then p.pemilik_id = v_id
                                                  else p.email_pemilik = v_email end) as saya
          from pesanruang.pesanan p where p.tanggal between p_dari and p_sampai) x);
end $$;
revoke all on function pesanruang.agenda(date, date) from public;
grant execute on function pesanruang.agenda(date, date) to anon, authenticated, service_role;

-- ---------------------------------------------------------------- rincian(): + peserta & peran saya
create or replace function pesanruang.rincian(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  p       pesanruang.pesanan;
  v_admin boolean := private.pr_admin();
  v_hak   boolean;
  v       jsonb;
  s       pesanruang.seri;
begin
  select * into p from pesanruang.pesanan where id = p_id;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  v_hak := v_admin or private.pr_milik(p);
  v := private.pr_json(p, v_admin);
  if p.seri_id is not null then
    select * into s from pesanruang.seri where id = p.seri_id;
    v := v || jsonb_build_object('seri', jsonb_build_object('mode', s.mode, 'tanggal_awal', s.tanggal_awal,
            'tanggal_akhir', s.tanggal_akhir, 'hari_ulang', s.hari_ulang,
            'jumlah', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id),
            'berikutnya', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id and x.tanggal >= p.tanggal)));
  end if;
  v := v || jsonb_build_object('peserta', private.pr_peserta_json(p.id, private.pr_level() is not null),
                               'peran', private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc));
  if v_hak then
    v := v || jsonb_build_object(
      'pemilik', jsonb_build_object('email', coalesce((select o.email from core.orang o where o.id = p.pemilik_id), p.email_pemilik),
                                   'nama', (select o.nama from core.orang o where o.id = p.pemilik_id)),
      'cc', to_jsonb(p.cc), 'cc_label', p.cc_label,
      'cc_nama', (select coalesce(jsonb_agg(jsonb_build_object('email', e, 'nama', o.nama) order by u.n), '[]')
                  from unnest(p.cc) with ordinality u(e, n) left join core.orang o on o.email = u.e),
      'dibuat', jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'at', p.created_at, 'sumber', p.sumber),
      'diubah', case when p.diubah_oleh is not null then jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.diubah_oleh), 'at', p.updated_at) end);
  end if;
  return v;
end $$;
revoke all on function pesanruang.rincian(bigint) from public;
grant execute on function pesanruang.rincian(bigint) to anon, authenticated, service_role;

-- ---------------------------------------------------------------- Pengingat portal: agenda saya = dipesan / di-CC / di-tag
create or replace function core.ringkasan_saya()
returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_me      uuid := private.orang_saya();
  v_email   text := private.email_saya();
  v_now     timestamp := (now() at time zone 'Asia/Jakarta');
  v_hari    date := (now() at time zone 'Asia/Jakarta')::date;
  v_jam     time := (now() at time zone 'Asia/Jakarta')::time;
  v_senin   date := date_trunc('week', (now() at time zone 'Asia/Jakarta'))::date;
  r_pen jsonb; r_asi jsonb; r_por jsonb; r_ris jsonb; r_age jsonb;
  n1 int; n2 int; n3 int; n4 int; n5 int; n6 int; d1 date; x jsonb; v_per uuid; v_txt text;
  a_hari jsonb; t_hari jsonb; v_jam_thl numeric;
begin
  if v_me is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;

  -- ------------------------------------------------------------ 1. PENILAIAN (SIPINTAS)
  if private.level_akses('sipintas') is not null then
    begin
      -- Skripsi / tesis / disertasi: ujian dijadwalkan, belum dikunci, nilai saya belum final
      select coalesce(jsonb_object_agg(jenis, n), '{}'), coalesce(sum(n), 0), min(t)
        into x, n1, d1
        from (select k.jenis, count(*)::int as n,
                     min(k.tanggal) filter (where k.tanggal >= v_hari) as t
                from sipintas.v_kartu_ujian k
               where k.peran_saya is not null and k.status_ujian = 'dijadwalkan'
                 and not k.dikunci and k.penilaian_saya_final is not true
               group by k.jenis) q;
      -- Kemah Kerja, Kerja Praktik, PRGG (aturan sama dengan beranda SIPINTAS)
      begin
        select count(*) into n2 from sipintas.v_kk_kartu k
         where k.dibuka and k.status <> 'final' and not coalesce(k.periode_dikunci, false);
      exception when others then n2 := 0; end;
      begin
        select count(*) into n3 from sipintas.v_kp_kartu k
         where not coalesce(k.periode_dikunci, false)
           and exists (select 1 from jsonb_array_elements(coalesce(k.penilaian, '[]'::jsonb)) e
                        where (e ->> 'dibuka')::boolean and coalesce(e ->> 'status', '') <> 'final');
      exception when others then n3 := 0; end;
      begin
        select count(*) into n4 from sipintas.v_prgg_kartu k
         where k.status <> 'final' and not coalesce(k.periode_dikunci, false);
      exception when others then n4 := 0; end;

      x := x || jsonb_strip_nulls(jsonb_build_object(
             'kk', nullif(n2, 0), 'kp', nullif(n3, 0), 'prgg', nullif(n4, 0)));
      r_pen := jsonb_build_object(
        'menunggu', n1 + n2 + n3 + n4,
        'rincian', x,
        'ujian_terdekat', d1);
    exception when others then
      r_pen := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 2. ASISTEN (Sistem Asisten)
  if private.level_akses('sistemasisten') is not null then
    begin
      select p.id, p.nama into v_per, v_txt from sistemasisten.periode p where p.aktif limit 1;

      -- Sebagai dosen pengampu kelas di periode aktif
      select count(*) filter (where d.status = 'menunggu'),
             count(*) filter (where d.status = 'diterima')
        into n1, n2
        from sistemasisten.pendaftaran d
        join sistemasisten.kelas k on k.id = d.kelas_id
        join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id and kd.orang_id = v_me
       where k.periode_id = v_per;
      select count(*) into n3
        from sistemasisten.logbook l
        join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id and d.status = 'diterima'
        join sistemasisten.kelas k on k.id = d.kelas_id and k.periode_id = v_per
        join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id and kd.orang_id = v_me
       where l.catatan_dosen is null and l.tanggal between v_hari - 14 and v_hari;

      -- Sebagai asisten (mahasiswa diterima di periode aktif)
      select count(distinct d.id), count(l.id) filter (where l.tanggal >= v_senin and l.tanggal <= v_hari)
        into n4, n5
        from sistemasisten.pendaftaran d
        join sistemasisten.kelas k on k.id = d.kelas_id and k.periode_id = v_per
        left join sistemasisten.logbook l on l.pendaftaran_id = d.id
       where d.orang_id = v_me and d.status = 'diterima';

      select coalesce(jsonb_agg(distinct l.tanggal order by l.tanggal), '[]')
        into a_hari
        from sistemasisten.logbook l
        join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id and d.orang_id = v_me and d.status = 'diterima'
        join sistemasisten.kelas k on k.id = d.kelas_id and k.periode_id = v_per
       where l.tanggal between v_senin and v_senin + 6;

      -- Sebagai THL: logbook hari ini & minggu ini
      select count(*) into n6 from sistemasisten.thl_logbook t where t.orang_id = v_me and t.tanggal = v_hari;
      select coalesce(jsonb_agg(distinct t.tanggal order by t.tanggal), '[]'), coalesce(sum(t.jumlah_jam), 0)
        into t_hari, v_jam_thl
        from sistemasisten.thl_logbook t
       where t.orang_id = v_me and t.tanggal between v_senin and v_senin + 6;

      r_asi := jsonb_build_object(
        'periode', v_txt,
        'pendaftaran_buka', coalesce((select p.pendaftaran = 'buka' from sistemasisten.periode p where p.id = v_per), false),
        'dosen', case when exists (select 1 from sistemasisten.kelas_dosen kd join sistemasisten.kelas k on k.id = kd.kelas_id
                                   where kd.orang_id = v_me and k.periode_id = v_per)
                      then jsonb_build_object('pendaftar_menunggu', n1, 'asisten_aktif', n2, 'logbook_belum_dicek', n3) end,
        'asisten', case when n4 > 0 then jsonb_build_object('kelas', n4, 'logbook_minggu_ini', n5, 'hari_terisi', a_hari) end,
        'thl', case when 'thl' = any (private.jenis_saya())
                    then jsonb_build_object('logbook_hari_ini', n6 > 0, 'hari_terisi', t_hari, 'jam_minggu_ini', v_jam_thl) end,
        'senin', v_senin, 'hari_ini', v_hari);
    exception when others then
      r_asi := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 3. PORTOFOLIO (SIPORTO)
  if private.level_akses('siporto') is not null then
    begin
      -- MK yang saya ampu pada semester aktif + semester yang dibuka admin.
      -- "Sudah" bila ada portofolio kelas reguler (bukan IUP) — sama dengan beranda SIPORTO.
      select count(*) filter (where not q.sudah), count(*),
             (select g.semester_aktif from siporto.pengaturan g where g.id)
        into n1, n2, v_txt
        from (select w.id,
                     exists (select 1 from siporto.portofolio p where p.penawaran_id = w.id and p.kelas <> 'IUP') as sudah
                from siporto.penawaran w
                join siporto.mata_kuliah m on m.id = w.mk_id
                join siporto.pengampu g on g.penawaran_id = w.id and g.orang_id = v_me
               where m.sumber_sipintas is null
                 and w.semester in (select unnest(s.semester_aktif || s.semester_buka) from siporto.pengaturan s where s.id)
             ) q;
      r_por := jsonb_build_object('belum', n1, 'mk_diampu', n2, 'semester', v_txt,
                                  'label_semester', private.sp_label_semester(v_txt));
    exception when others then
      r_por := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 4. RISET (SIRISMA)
  if private.level_akses('sirisma') is not null then
    begin
      with mine as (
        select a.* from sirisma.artikel a
         where a.pemilik_id = v_me
            or exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.orang_id = v_me))
      select count(*) filter (where status <> 'published'),
             count(*) filter (where status <> 'published' and updated_at < now() - interval '30 days'),
             count(*) filter (where not urutan_dicek),
             count(*) filter (where status = 'published' and tahun = extract(year from v_hari)::int)
        into n1, n2, n3, n4
        from mine;
      r_ris := jsonb_build_object('berjalan', n1, 'perlu_update', n2, 'cek_urutan', n3, 'terbit_tahun_ini', n4);
    exception when others then
      r_ris := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 5. AGENDA HARI INI (Pesan Ruang)
  if private.level_akses('pesanruang') is not null then
    begin
      select count(*) into n1 from pesanruang.pesanan p where p.tanggal = v_hari;
      select count(*) into n2 from pesanruang.pesanan p
       where p.tanggal = v_hari and private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc) is not null;
      select count(*) into n3 from pesanruang.pesanan p
       where p.tanggal = v_hari and private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc) = 'undangan';
      -- Agenda saya berikutnya (sedang berlangsung atau berikutnya hari ini)
      select jsonb_build_object('acara', p.acara, 'ruang', p.ruang_kode,
                                'mulai', to_char(p.mulai, 'HH24:MI'), 'selesai', to_char(p.selesai, 'HH24:MI'),
                                'berlangsung', p.mulai <= v_jam,
                                'peran', private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc))
        into x
        from pesanruang.pesanan p
       where p.tanggal = v_hari and p.selesai > v_jam and private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc) is not null
       order by p.mulai limit 1;
      r_age := jsonb_build_object('tanggal', v_hari, 'jam_sekarang', to_char(v_jam, 'HH24:MI'),
        'agenda_saya', n2, 'agenda_undangan', n3, 'agenda_departemen', n1, 'berikutnya', x,
        'daftar', coalesce((
          select jsonb_agg(jsonb_build_object('acara', q.acara, 'ruang', q.ruang_kode,
                                              'mulai', to_char(q.mulai, 'HH24:MI'), 'selesai', to_char(q.selesai, 'HH24:MI'), 'peran', q.peran)
                           order by q.mulai)
            from (select p.acara, p.ruang_kode, p.mulai, p.selesai,
                          private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc) peran from pesanruang.pesanan p
                   where p.tanggal = v_hari and private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc) is not null
                   order by p.mulai limit 8) q), '[]'));
    exception when others then
      r_age := jsonb_build_object('galat', true);
    end;
  end if;

  return jsonb_build_object(
    'dibuat', v_now,
    'penilaian', r_pen, 'asisten', r_asi, 'portofolio', r_por, 'riset', r_ris, 'agenda', r_age);
end $$;
revoke all on function core.ringkasan_saya() from public, anon;
grant execute on function core.ringkasan_saya() to authenticated;
