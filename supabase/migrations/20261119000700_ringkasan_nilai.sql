-- =====================================================================
-- MyDTGD v2.0 — 07 · Ringkasan nilai untuk Riwayat Ujian ("Lihat Catatan")
-- Fitur lama "History Ujian Skripsi": setiap penguji dapat melihat rekap nilai
-- (proposal, seminar akhir, nilai akhir, huruf) + catatan revisi mahasiswa yang
-- pernah ia uji. Nilai per butir milik penguji lain tetap tersembunyi.
-- Mahasiswa TIDAK mendapat akses (keputusan 19 Nov 2026).
-- Aman dijalankan ulang.
-- =====================================================================
create or replace function sipintas.ringkasan_nilai(p_tugas_akhir_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_saya uuid := private.orang_saya();
  r      record;
begin
  if v_saya is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;
  if not (
       private.pantau_sipintas(private.jenis_ta(p_tugas_akhir_id))
    or exists (select 1 from sipintas.pembimbing p where p.tugas_akhir_id = p_tugas_akhir_id and p.orang_id = v_saya)
    or exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
               where u.tugas_akhir_id = p_tugas_akhir_id and g.orang_id = v_saya)
  ) then
    raise exception 'Hanya pembimbing, penguji, admin, atau pemantau yang dapat melihat ringkasan nilai.' using errcode = '42501';
  end if;

  select v.nilai_proposal, v.nilai_akhir, v.nilai_ta, v.huruf into r
  from sipintas.v_rekap v where v.tugas_akhir_id = p_tugas_akhir_id;

  return jsonb_build_object(
    'nilai_proposal', round(r.nilai_proposal, 2),
    'nilai_akhir',    round(r.nilai_akhir, 2),
    'nilai_ta',       r.nilai_ta,
    'huruf',          r.huruf);
end $$;

revoke execute on function sipintas.ringkasan_nilai(uuid) from public, anon;
grant  execute on function sipintas.ringkasan_nilai(uuid) to authenticated;
