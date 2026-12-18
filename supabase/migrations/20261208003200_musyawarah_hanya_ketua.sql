-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS Skripsi: pernyataan musyawarah HANYA untuk Ketua Sidang (8 Des 2026, malam)
--
-- Koreksi Calvin atas 20261208003000_skripsi_musyawarah.sql: membacakan pernyataan nilai dan mengunci nilai
-- hasil musyawarah adalah tugas Ketua Sidang (DPS) saja. Penguji 1 dan Penguji 2 tidak melihat tombolnya
-- (UI) dan tidak dapat membuka pernyataan lewat API. Admin juga tidak lagi dapat mengunci lewat pernyataan
-- (admin tetap punya "Kunci semua nilai" di detail ujian -> nilai terkirim ikut dikunci, tercatat cara 'admin').
-- Admin/pemantau skripsi masih dapat MEMBACA pernyataan/bukti musyawarah lewat API untuk audit (tanpa tombol).
-- Jalankan SETELAH 20261208003000_skripsi_musyawarah.sql. Aman dijalankan ulang. File ASCII murni.
-- =====================================================================

create or replace function sipintas.musyawarah_ringkasan(p_ujian_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_jenis text; v jsonb; v_ketua boolean;
begin
  select t.jenis into v_jenis from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id;
  if v_jenis is null then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  v_ketua := coalesce(private.peran_saya_di_ujian(p_ujian_id) = 'ketua', false);
  if private.orang_saya() is null or not (v_ketua or private.pantau_sipintas(v_jenis)) then
    raise exception 'Pernyataan musyawarah hanya untuk Ketua Sidang ujian ini.' using errcode = '42501';
  end if;
  v := private.musyawarah_isi(p_ujian_id);
  return v || jsonb_build_object('perlu_musyawarah', private.perlu_musyawarah(p_ujian_id), 'boleh_sepakati', v_ketua);
end $$;

create or replace function sipintas.musyawarah_sepakati(p_ujian_id uuid, p_versi text, p_selisih_dibahas boolean default false,
                                                        p_catatan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_u record; v jsonb; n int;
begin
  select u.id, u.status, u.dikunci, t.jenis into v_u
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id for update of u;
  if not found then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.peran_saya_di_ujian(p_ujian_id) is distinct from 'ketua' then
    raise exception 'Hanya Ketua Sidang yang dapat membacakan pernyataan dan mengunci nilai hasil musyawarah.' using errcode = '42501';
  end if;
  if not private.perlu_musyawarah(p_ujian_id) then
    raise exception 'Tahap ini tidak memakai musyawarah nilai.' using errcode = '55000';
  end if;
  if v_u.status <> 'dijadwalkan' or v_u.dikunci then
    raise exception 'Ujian sudah ditutup.' using errcode = '55000';
  end if;
  if char_length(p_catatan) > 2000 then raise exception 'Catatan maksimal 2000 karakter.' using errcode = '22023'; end if;
  perform 1 from sipintas.penilaian where ujian_id = p_ujian_id for update;
  v := private.musyawarah_isi(p_ujian_id);
  if not (v ->> 'lengkap')::boolean then
    raise exception 'Belum semua penguji mengirim nilai (atau ada nilai yang diubah tetapi belum dikirim ulang).' using errcode = '55000';
  end if;
  if p_versi is distinct from v ->> 'versi' then
    raise exception 'Ada nilai yang berubah setelah pernyataan dibuka. Muat ulang pernyataan, bacakan ulang, lalu kunci.' using errcode = '40001';
  end if;
  if jsonb_array_length(v -> 'peringatan') > 0 and not coalesce(p_selisih_dibahas, false) then
    raise exception 'Ada peringatan selisih nilai. Centang bahwa selisih sudah dibahas dalam musyawarah.' using errcode = '22023';
  end if;

  update sipintas.penilaian set dikunci = true, dikirim_at = coalesce(dikirim_at, now())
   where ujian_id = p_ujian_id and not dikunci and nilai is not null;
  get diagnostics n = row_count;
  insert into sipintas.musyawarah_nilai (ujian_id, disepakati_at, disepakati_oleh, cara, ringkasan, peringatan, selisih_dibahas, catatan)
  values (p_ujian_id, now(), private.orang_saya(), 'ketua', v - 'peringatan' - 'musyawarah', v -> 'peringatan',
          coalesce(p_selisih_dibahas, false), nullif(btrim(coalesce(p_catatan, '')), ''))
  on conflict (ujian_id) do update set disepakati_at = excluded.disepakati_at, disepakati_oleh = excluded.disepakati_oleh,
    cara = excluded.cara, ringkasan = excluded.ringkasan, peringatan = excluded.peringatan,
    selisih_dibahas = excluded.selisih_dibahas, catatan = excluded.catatan;
  return jsonb_build_object('dikunci', n, 'disepakati_at', now(), 'nilai_akhir', v -> 'nilai_akhir', 'huruf', v ->> 'huruf');
end $$;

revoke execute on function sipintas.musyawarah_ringkasan(uuid), sipintas.musyawarah_sepakati(uuid, text, boolean, text) from public, anon;
grant execute on function sipintas.musyawarah_ringkasan(uuid), sipintas.musyawarah_sepakati(uuid, text, boolean, text) to authenticated;
