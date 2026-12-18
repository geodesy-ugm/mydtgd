-- =====================================================================
-- MyDTGD v2.0 — SIPINTAS Tesis · Tutup ujian otomatis (2 Des 2026)
--
-- Aturan yang sama dengan skripsi (20261202000100_skripsi_tutup_otomatis.sql) kini juga untuk TESIS,
-- di ketiga tahap: Seminar Proposal, Seminar Tesis, dan Penilaian Naskah Publikasi.
--   Bila Ketua Tim Penguji, Anggota, dan Pembimbing (Anggota) sudah mengirim nilai final dan admin
--   belum menutup ujian dalam 24 jam sejak nilai terakhir masuk → ujian otomatis:
--   status = selesai, dikunci = true (= "Kunci semua nilai (ujian final)"), ditutup_otomatis_at diisi.
--   Seminar Proposal & Seminar Tesis: menunggu hasil Berita Acara terisi (wajib_ba), sama seperti skripsi.
--   Naskah Publikasi: BA-nya tidak punya isian hasil → tidak ada yang ditunggu; ditutup 24 jam setelah
--   ketiga nilai masuk. Aturan umum: tahap yang tidak punya opsi hasil (sipintas.opsi_hasil) tidak
--   menunggu BA. Skripsi tidak berubah (kedua tahapnya punya opsi hasil).
-- Penjalan: job pg_cron "sipintas-tutup-otomatis" yang sudah dibuat migrasi skripsi memanggil
-- private.tutup_ujian_otomatis() untuk SEMUA jenis yang ada di sipintas.tutup_otomatis → tidak perlu
-- job baru. Cadangan: saat afiat@/pemantau membuka daftar/detail Admin Tesis.
-- Pengaturan (superadmin, SQL): update sipintas.tutup_otomatis set jeda = interval '48 hours'
--   | wajib_ba = false | aktif = false where jenis = 'tesis';
-- Pratinjau sebelum/ sesudah menjalankan: select * from private.ujian_siap_tutup('tesis');
-- Jalankan SETELAH 20261202000100_skripsi_tutup_otomatis.sql. Aman dijalankan ulang.
-- =====================================================================

-- ujian_siap_tutup: sama dengan versi skripsi + tahap tanpa opsi hasil BA tidak menunggu BA
create or replace function private.ujian_siap_tutup(p_jenis text default null)
returns table (ujian_id uuid, tugas_akhir_id uuid, jenis text, tahap text, final_at timestamptz,
               tutup_at timestamptz, ba_terisi boolean, wajib_ba boolean)
language sql stable security definer set search_path = '' as $$
  select u.id, u.tugas_akhir_id, t.jenis, u.tahap, f.final_at, f.final_at + c.jeda,
         u.hasil is not null
           or f.n_v1 = f.n_final                                   -- nilai dari sheet v1: BA dibuat di luar sistem
           or not exists (select 1 from sipintas.opsi_hasil o      -- tahap tanpa isian hasil BA (mis. naskah publikasi tesis)
                          where o.jenis = t.jenis and o.tahap = u.tahap),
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
revoke execute on function private.ujian_siap_tutup(text) from public, anon, authenticated;

insert into sipintas.tutup_otomatis (jenis, aktif, jeda, wajib_ba) values ('tesis', true, interval '24 hours', true)
on conflict (jenis) do nothing;
