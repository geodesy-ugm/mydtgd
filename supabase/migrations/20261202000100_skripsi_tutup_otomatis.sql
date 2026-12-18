-- =====================================================================
-- MyDTGD v2.0 — SIPINTAS · Tutup ujian otomatis (2 Des 2026)
--
-- Masalah: setelah ketiga penguji mengirim nilai, admin harus membuka kartu tiap mahasiswa untuk
-- mencentang "Kunci semua nilai" dan mengubah status ujian Dijadwalkan → Selesai. Bisa terlupa.
-- Aturan baru (per jenis, sekarang hanya skripsi — seminar proposal & seminar akhir):
--   bila SEMUA penilai wajib (Ketua Sidang, Penguji 1, Penguji 2) sudah mengirim nilai final dan
--   admin belum menutup ujian dalam 24 jam sejak nilai terakhir masuk, ujian otomatis:
--   status = selesai, dikunci = true, ditutup_otomatis_at = waktu penutupan.
--   Syarat tambahan (bawaan aktif): hasil Berita Acara sudah diisi Ketua Sidang/admin — karena setelah
--   dikunci BA tidak bisa diubah lagi. Bila BA belum diisi, ujian TIDAK ditutup dan muncul di
--   admin sebagai "BA belum diisi". Pengecualian: nilai yang semuanya berasal dari sheet v1
--   (sumber impor_sheet) — BA-nya dibuat di luar sistem, jadi tidak ditunggu.
-- Penjalan: pg_cron tiap 15 menit (Supabase Cron) + cadangan saat admin membuka daftar SIPINTAS.
-- Pengaturan (superadmin, lewat SQL): sipintas.tutup_otomatis (aktif, jeda, wajib_ba) per jenis.
-- Jalankan SETELAH 20261128000100_sistemasisten_disiplin_akhir.sql. Aman dijalankan ulang.
-- =====================================================================

alter table sipintas.ujian add column if not exists ditutup_otomatis_at timestamptz;
comment on column sipintas.ujian.ditutup_otomatis_at is 'Diisi bila ujian ditutup & dikunci otomatis oleh sistem (bukan admin).';

create table if not exists sipintas.tutup_otomatis (
  jenis      text primary key references sipintas.aturan_jenis(jenis),
  aktif      boolean not null default true,
  jeda       interval not null default interval '24 hours'
             check (jeda between interval '1 hour' and interval '30 days'),
  wajib_ba   boolean not null default true,       -- tunggu hasil Berita Acara terisi
  diubah_at  timestamptz not null default now()
);
comment on table sipintas.tutup_otomatis is 'Aturan tutup & kunci ujian otomatis per jenis tugas akhir (superadmin).';
insert into sipintas.tutup_otomatis (jenis, aktif, jeda, wajib_ba) values ('skripsi', true, interval '24 hours', true)
on conflict (jenis) do nothing;

alter table sipintas.tutup_otomatis enable row level security;
drop policy if exists tutup_baca on sipintas.tutup_otomatis;
create policy tutup_baca on sipintas.tutup_otomatis for select to authenticated using (true);
drop policy if exists tutup_tulis on sipintas.tutup_otomatis;
create policy tutup_tulis on sipintas.tutup_otomatis for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));
grant select, insert, update, delete on sipintas.tutup_otomatis to authenticated;

-- Ujian yang semua penilai wajibnya sudah mengirim nilai final, masih terbuka, dan jenisnya diatur.
create or replace function private.ujian_siap_tutup(p_jenis text default null)
returns table (ujian_id uuid, tugas_akhir_id uuid, jenis text, tahap text, final_at timestamptz,
               tutup_at timestamptz, ba_terisi boolean, wajib_ba boolean)
language sql stable security definer set search_path = '' as $$
  select u.id, u.tugas_akhir_id, t.jenis, u.tahap, f.final_at, f.final_at + c.jeda,
         u.hasil is not null or f.n_v1 = f.n_final,      -- nilai dari sheet v1: BA dibuat di luar sistem
         c.wajib_ba
  from sipintas.ujian u
  join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  join sipintas.tutup_otomatis c on c.jenis = t.jenis and c.aktif
  cross join lateral (
    select count(*) as n_wajib from sipintas.peran_tahap pt
    where pt.jenis = t.jenis and pt.tahap = u.tahap and pt.wajib) w
  cross join lateral (
    select count(*) as n_final, count(*) filter (where p.sumber = 'impor_sheet') as n_v1,
           coalesce(max(p.dikirim_at), max(p.updated_at)) as final_at
    from sipintas.penilaian p
    join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = p.peran and pt.wajib
    where p.ujian_id = u.id and p.dikunci) f
  where u.status = 'dijadwalkan' and not u.dikunci
    and (p_jenis is null or t.jenis = p_jenis)
    and w.n_wajib > 0 and f.n_final = w.n_wajib
$$;

-- Tutup ujian yang sudah lewat jeda (dan BA terisi bila diwajibkan). Hasil: jumlah ujian ditutup.
create or replace function private.tutup_ujian_otomatis(p_jenis text default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  update sipintas.ujian u
     set status = 'selesai', dikunci = true, ditutup_otomatis_at = now()
    from private.ujian_siap_tutup(p_jenis) s
   where u.id = s.ujian_id and s.tutup_at <= now() and (s.ba_terisi or not s.wajib_ba)
     and u.status = 'dijadwalkan' and not u.dikunci;
  get diagnostics n = row_count;
  return n;
end $$;

-- Dipanggil halaman admin/pemantau: jalankan penutupan untuk jenis ini (cadangan bila cron mati),
-- lalu kembalikan aturan + ujian yang sedang menunggu ditutup.
create or replace function sipintas.tutup_otomatis_cek(p_jenis text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_n int := 0; v_cfg jsonb; v_list jsonb;
begin
  if not private.pantau_sipintas(p_jenis) then
    raise exception 'Hanya admin/pemantau SIPINTAS %.', p_jenis using errcode = '42501';
  end if;
  v_n := private.tutup_ujian_otomatis(p_jenis);
  select to_jsonb(c) - 'diubah_at' into v_cfg from sipintas.tutup_otomatis c where c.jenis = p_jenis;
  select coalesce(jsonb_agg(jsonb_build_object('ujian_id', s.ujian_id, 'tugas_akhir_id', s.tugas_akhir_id, 'tahap', s.tahap,
           'final_at', s.final_at, 'tutup_at', s.tutup_at, 'ba_terisi', s.ba_terisi,
           'tertahan', s.wajib_ba and not s.ba_terisi and s.tutup_at <= now()) order by s.tutup_at), '[]')
    into v_list from private.ujian_siap_tutup(p_jenis) s;
  return jsonb_build_object('aturan', v_cfg, 'ditutup', v_n, 'menunggu', v_list);
end $$;

revoke execute on function private.ujian_siap_tutup(text), private.tutup_ujian_otomatis(text) from public, anon, authenticated;
revoke execute on function sipintas.tutup_otomatis_cek(text) from public, anon;
grant execute on function sipintas.tutup_otomatis_cek(text) to authenticated;

-- ---------------------------------------------------------------- Supabase Cron (pg_cron), tiap 15 menit
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron with schema pg_catalog;
    perform cron.schedule('sipintas-tutup-otomatis', '*/15 * * * *', 'select private.tutup_ujian_otomatis()');
    raise notice 'Jadwal cron "sipintas-tutup-otomatis" aktif (tiap 15 menit).';
  else
    raise notice 'pg_cron tidak tersedia: penutupan otomatis hanya berjalan saat admin/pemantau membuka SIPINTAS.';
  end if;
end $$;
