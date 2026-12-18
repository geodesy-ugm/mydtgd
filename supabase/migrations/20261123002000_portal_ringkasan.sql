-- =====================================================================
-- MyDTGD v2.0 — Pengingat portal ("Pengingat untuk Anda")
-- core.ringkasan_saya(): satu panggilan dari portal → angka pengingat
-- dari 5 sistem untuk pengguna yang sedang login:
--   penilaian (SIPINTAS) · asisten (Sistem Asisten) · portofolio (SIPORTO)
--   riset (SIRISMA) · agenda (Pesan Ruang)
--
-- Aman:
--   * SECURITY DEFINER, tetapi setiap angka dihitung HANYA untuk orang yang
--     sedang login (private.orang_saya()) dan hanya bila ia punya akses ke
--     aplikasi tsb (private.level_akses). Tidak mengembalikan data orang lain
--     selain nama acara/ruang agenda (yang memang publik di layar agenda).
--   * Tiap bagian dibungkus EXCEPTION → bila satu sistem bermasalah, bagian
--     lain tetap tampil (bagian itu bernilai {"galat": true}).
--   * Hanya baca (STABLE). Tanggal mengikuti zona Asia/Jakarta.
-- Jalankan di SQL Editor setelah semua migrasi sistem. Schema core sudah diekspos.
-- =====================================================================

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
       where p.tanggal = v_hari and (p.pemilik_id = v_me or v_email = any (p.cc));
      -- Agenda saya berikutnya (sedang berlangsung atau berikutnya hari ini)
      select jsonb_build_object('acara', p.acara, 'ruang', p.ruang_kode,
                                'mulai', to_char(p.mulai, 'HH24:MI'), 'selesai', to_char(p.selesai, 'HH24:MI'),
                                'berlangsung', p.mulai <= v_jam)
        into x
        from pesanruang.pesanan p
       where p.tanggal = v_hari and p.selesai > v_jam and (p.pemilik_id = v_me or v_email = any (p.cc))
       order by p.mulai limit 1;
      r_age := jsonb_build_object('tanggal', v_hari, 'jam_sekarang', to_char(v_jam, 'HH24:MI'),
        'agenda_saya', n2, 'agenda_departemen', n1, 'berikutnya', x,
        'daftar', coalesce((
          select jsonb_agg(jsonb_build_object('acara', q.acara, 'ruang', q.ruang_kode,
                                              'mulai', to_char(q.mulai, 'HH24:MI'), 'selesai', to_char(q.selesai, 'HH24:MI'))
                           order by q.mulai)
            from (select p.acara, p.ruang_kode, p.mulai, p.selesai from pesanruang.pesanan p
                   where p.tanggal = v_hari and (p.pemilik_id = v_me or v_email = any (p.cc))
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
comment on function core.ringkasan_saya() is
  'Pengingat portal MyDTGD (penilaian, asisten, portofolio, riset, agenda) untuk pengguna yang sedang login.';
