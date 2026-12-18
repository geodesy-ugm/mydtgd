-- =====================================================================
-- MyDTGD v2.0 — Dokumen Geodesi · level pemantau (22 Nov 2026)
--
-- Keputusan Calvin: cecep.pratama@ = PEMANTAU Dokumen Geodesi (bukan admin); tiga THL di daftar ADMIN lama
-- tidak lagi menjadi admin. Pemantau: melihat semua kategori (termasuk yang nonaktif) dan halaman daftar
-- (tabel + CSV), tanpa hak menambah/mengubah/menghapus. Tulis tetap hanya admin/superadmin (RPC tidak berubah).
-- Jalankan SETELAH 20261122000600_impor_dokumen.sql. Aman dijalankan ulang.
-- =====================================================================

-- Level Dokumen Geodesi: superadmin | admin | pemantau | pengguna | null
create or replace function private.level_dokumen()
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null then return null; end if;
  v_lvl := private.level_akses('dokumengeodesi');          -- superadmin/admin/pengguna (akses dasar + core.akses)
  if v_lvl in ('superadmin','admin') then return v_lvl; end if;
  if exists (select 1 from core.akses a
             where a.orang_id = v_id and a.aplikasi_id = 'dokumengeodesi' and a.level = 'pemantau'
               and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date)) then
    return 'pemantau';
  end if;
  return v_lvl;
end $$;
revoke all on function private.level_dokumen() from public, anon;
grant execute on function private.level_dokumen() to authenticated;

create or replace function private.dok_kategori_terlihat()
returns setof text language sql stable security definer set search_path = '' as $$
  with me as (
    select private.level_dokumen() as lvl, private.jenis_saya() as jenis
  )
  select k.kode from dokumen.kategori k, me
  where me.lvl is not null
    and (me.lvl in ('admin','superadmin','pemantau')
         or (k.aktif and (k.untuk_mahasiswa or not (me.jenis <@ array['mahasiswa']::text[]))))
$$;

create or replace function dokumen.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
  v_jen text[];
begin
  if v_id is null then return null; end if;
  v_lvl := private.level_dokumen();
  if v_lvl is null then return null; end if;
  v_jen := private.jenis_saya();
  return (
    select jsonb_build_object(
      'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'jenis', to_jsonb(v_jen), 'level', v_lvl,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin', 'pemantau', v_lvl = 'pemantau',
      'mahasiswa_saja', v_jen <@ array['mahasiswa']::text[] and v_lvl not in ('admin','superadmin','pemantau'))
    from core.orang o left join core.dosen d on d.orang_id = o.id
    where o.id = v_id);
end $$;
revoke all on function dokumen.saya() from public, anon;
grant execute on function dokumen.saya() to authenticated;

-- cecep.pratama@: admin → pemantau (tambah baris bila belum ada)
insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'dokumengeodesi', 'pemantau', 'Pemantau Dokumen Geodesi (keputusan 22 Nov 2026)'
from core.orang o where o.email = 'cecep.pratama@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update set level = 'pemantau', catatan = excluded.catatan
  where core.akses.level = 'admin';
