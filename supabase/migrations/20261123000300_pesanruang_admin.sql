-- =====================================================================
-- MyDTGD v2.0 — Pesan Ruang: admin kedua (23 Nov 2026)
-- Keputusan Calvin: hanifahdwi@ugm.ac.id (Bu Hanifah, tendik) tetap admin Pesan Ruang bersama dwi.sapto@ugm.ac.id.
-- Kontak admin di panduan & pesan galat ikut diperbarui (hanya bila masih nilai bawaan).
-- + agenda(): identitas pengguna dihitung sekali per permintaan (data impor ±3.200 agenda; ±270 per bulan) — ±125 ms → < 10 ms.
-- Jalankan SETELAH 20261123000200_pesanruang.sql. Aman dijalankan ulang.
-- =====================================================================
insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'pesanruang', 'admin', 'Admin Pesan Ruang (keputusan 23 Nov 2026)'
from core.orang o where o.email in ('hanifahdwi@ugm.ac.id', 'dwi.sapto@ugm.ac.id')
on conflict (orang_id, aplikasi_id) do update set level = 'admin';

update pesanruang.pengaturan
set kontak_admin = 'Admin Pesan Ruang (Pak Dwi Sapto / Bu Hanifah)', diubah_oleh = 'migrasi 20261123000300', updated_at = now()
where id and kontak_admin = 'Admin Pesan Ruang (Pak Dwi Sapto)';

create or replace function pesanruang.agenda(p_dari date, p_sampai date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_admin boolean := private.pr_admin();
  v_id    uuid    := private.orang_saya();
  v_email text    := private.email_saya();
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
            'saya', x.saya, 'ubah', v_admin or x.saya, 'bentrok_lama', x.bentrok_lama)
          order by x.tanggal, x.mulai, x.ruang_kode), '[]')
    from (select p.*, (v_email is not null and case when p.pemilik_id is not null then p.pemilik_id = v_id
                                                  else p.email_pemilik = v_email end) as saya
          from pesanruang.pesanan p where p.tanggal between p_dari and p_sampai) x);
end $$;
revoke all on function pesanruang.agenda(date, date) from public;
grant execute on function pesanruang.agenda(date, date) to anon, authenticated, service_role;

select o.email, a.level from core.akses a join core.orang o on o.id = a.orang_id where a.aplikasi_id = 'pesanruang' order by 1;
