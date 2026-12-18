-- =====================================================================
-- SIPINTAS · Kemah Kerja — kartu dosen untuk periode baru
--
-- Masalah: v_kk_kartu hanya menampilkan penugasan pada komponen yang
-- sudah "dibuka". kk_buat_periode menyalin komponen dalam keadaan
-- tertutup, sehingga periode baru tidak punya kartu sama sekali dan
-- "Penilaian Saya" tetap menampilkan periode lama.
--
-- Perbaikan (selaras dengan v_kp_kartu): kartu tampil untuk semua
-- penugasan penilai; kolom `dibuka` tetap ada sehingga frontend dapat
-- menandai kartu "Belum dibuka". Pengisian nilai tetap dijaga di server
-- (sipintas.kk_kirim_nilai menolak komponen yang belum dibuka).
-- =====================================================================

drop view if exists sipintas.v_kk_kartu;
create view sipintas.v_kk_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status)
                         order by a.urutan nulls last, o.nama)
          from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota
from sipintas.v_kk_penilaian v
join sipintas.kk_periode per on per.id = v.periode_id
where v.penilai_id = private.orang_saya() and v.pengisi = 'penilai';

grant select on sipintas.v_kk_kartu to authenticated;
