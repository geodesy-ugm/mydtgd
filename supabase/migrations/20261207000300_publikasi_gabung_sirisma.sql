-- =====================================================================
-- MyDTGD v2.0 - SIRISMA Kinerja Publikasi: perbaikan penggabungan artikel SIRISMA (7 Des 2026)
--
-- Kasus: dosen menerbitkan prosiding di SIRISMA, tetapi di "Karya per dosen" tidak terhitung.
-- Penyebab: bila judul/DOI artikel SIRISMA cocok dengan karya hasil fetch,
--   (1) dosen penulisnya hanya diambil dari atribusi fetch (mis. Scholar dosen lain) - dosen SIRISMA tidak ikut, dan
--   (2) karya yang hanya ditemukan Google Scholar disembunyikan dari hitungan bawaan - walau sudah dikonfirmasi SIRISMA.
-- Perbaikan pub_data: dosen = atribusi fetch + dosen penulis artikel SIRISMA, karya yang cocok dengan SIRISMA selalu
-- dikirim (beserta tipe/indeksasi SIRISMA) - UI memakai klasifikasi SIRISMA bila sumber lain hanya Scholar.
-- Jalankan SETELAH 20261207000200_impor_publikasi.sql. Aman dijalankan ulang.
-- =====================================================================
create or replace function sirisma.pub_data(p_dari smallint default null, p_sampai smallint default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_sampai smallint := coalesce(p_sampai, extract(year from (now() at time zone 'Asia/Jakarta'))::smallint);
  v_dari   smallint := coalesce(p_dari, v_sampai - 4);
  v_sup    boolean := private.is_superadmin();
  g        private.pub_gerbang%rowtype;
begin
  perform private.pub_cek_lihat();
  if v_dari > v_sampai then v_dari := v_sampai; end if;
  if v_sampai - v_dari > 30 then v_dari := v_sampai - 30; end if;
  select * into g from private.pub_gerbang where id = 1;
  return jsonb_build_object(
    'dari', v_dari, 'sampai', v_sampai, 'superadmin', v_sup,
    'hari_ini', (now() at time zone 'Asia/Jakarta')::date,
    'dosen', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id, 'kode', d.kode_dosen, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
        'kbk', d.kbk, 'homebase', nullif(btrim(d.prodi_homebase), ''), 'aktif', coalesce(pd.aktif, false),
        'id_sinta', pd.id_sinta, 'id_scopus', to_jsonb(coalesce(pd.id_scopus, '{}')), 'id_scholar', pd.id_scholar,
        'id_openalex', to_jsonb(coalesce(pd.id_openalex, '{}')), 'openalex_tolak', to_jsonb(coalesce(pd.openalex_tolak, '{}')),
        'orcid', pd.orcid, 'catatan', pd.catatan,
        'metrik', (select jsonb_agg(to_jsonb(m) - 'orang_id' - 'diperbarui_at' order by m.bulan)
                   from sirisma.pub_metrik m where m.orang_id = o.id and m.bulan >= make_date(v_dari - 1, 1, 1)))
        order by o.nama)
      from core.dosen d join core.orang o on o.id = d.orang_id
      left join sirisma.pub_dosen pd on pd.orang_id = o.id
      where pd.orang_id is not null or (o.aktif and d.status in ('Aktif','','Tugas Belajar'))), '[]'::jsonb),
    'karya', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', k.id, 'judul', k.judul,
        'tahun', coalesce((k.koreksi->>'tahun')::smallint, k.tahun), 'tanggal', k.tanggal,
        'jenis', coalesce(k.koreksi->>'jenis', k.jenis), 'skala', coalesce(k.koreksi->>'skala', k.skala),
        'peringkat', coalesce(k.koreksi->>'peringkat', k.peringkat), 'kategori_buku', coalesce(k.koreksi->>'kategori_buku', k.kategori_buku),
        'venue', k.venue, 'penerbit', k.penerbit, 'isbn', k.isbn, 'doi', k.doi, 'url', k.url, 'scopus', k.terindeks_scopus,
        'top10', k.top10, 'sitasi', k.sitasi, 'sumber', to_jsonb(k.sumber),
        'dikoreksi', k.koreksi <> '{}'::jsonb, 'disembunyikan', k.disembunyikan, 'alasan', k.alasan_sembunyi,
        -- dosen = atribusi fetch (tidak ditolak) + dosen penulis artikel SIRISMA yang sama
        'dosen', (select coalesce(jsonb_agg(distinct x.orang_id), '[]'::jsonb) from (
                    select kd.orang_id from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and not kd.ditolak
                    union
                    select p.orang_id from sirisma.penulis p join core.dosen dd on dd.orang_id = p.orang_id
                    where p.artikel_id = sa.id
                      and not exists (select 1 from sirisma.pub_karya_dosen kd2 where kd2.karya_id = k.id and kd2.orang_id = p.orang_id and kd2.ditolak)) x),
        'dosen_ditolak', case when v_sup then (select jsonb_agg(kd.orang_id) from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and kd.ditolak) end,
        'sirisma_id', sa.id, 'sirisma_tipe', sa.tipe, 'sirisma_indeksasi', sa.indeksasi, 'sirisma_kategori', sa.kategori)
        order by coalesce((k.koreksi->>'tahun')::smallint, k.tahun) desc, k.tanggal desc nulls last, k.id desc)
      from sirisma.pub_karya k
      left join lateral (
        select a.id, a.tipe, a.indeksasi, i.kategori from sirisma.artikel a join sirisma.indeksasi i on i.kode = a.indeksasi
        where a.terbit and ((private.pub_doi_dari_url(a.url_publikasi) is not null and private.pub_doi_dari_url(a.url_publikasi) = k.doi)
                            or private.pub_norm(a.judul) = k.judul_norm)
        order by a.tanggal_terbit nulls last limit 1) sa on true
      where coalesce((k.koreksi->>'tahun')::smallint, k.tahun) between v_dari and v_sampai
        and (v_sup or not k.disembunyikan)
        and (sa.id is not null or exists (select 1 from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and not kd.ditolak))), '[]'::jsonb),
    -- Artikel SIRISMA Published yang TIDAK ditemukan di hasil fetch (tambahan dari SIRISMA)
    'sirisma', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id, 'judul', a.judul, 'tahun', a.tahun, 'tanggal', a.tanggal_terbit, 'tipe', a.tipe, 'indeksasi', a.indeksasi,
        'kategori', i.kategori, 'grup', i.grup, 'venue', a.venue, 'url', a.url_publikasi, 'sumber_ta', a.sumber,
        'dosen', (select coalesce(jsonb_agg(distinct p.orang_id), '[]'::jsonb) from sirisma.penulis p
                  join core.dosen dd on dd.orang_id = p.orang_id where p.artikel_id = a.id))
        order by a.tanggal_terbit desc nulls last)
      from sirisma.artikel a join sirisma.indeksasi i on i.kode = a.indeksasi
      where a.terbit and a.tahun between v_dari and v_sampai
        and not exists (
          select 1 from sirisma.pub_karya k
          where not k.disembunyikan
            and ((private.pub_doi_dari_url(a.url_publikasi) is not null and k.doi = private.pub_doi_dari_url(a.url_publikasi))
                 or k.judul_norm = private.pub_norm(a.judul)))), '[]'::jsonb),
    'prodi', coalesce((select jsonb_agg(jsonb_build_object('universitas', sp.universitas, 'prodi', sp.prodi, 'jenjang', sp.jenjang,
                         'skor_overall', sp.skor_overall, 'skor_3yr', sp.skor_3yr, 'produktivitas', sp.produktivitas,
                         'produktivitas_3yr', sp.produktivitas_3yr, 'ugm', sp.ugm, 'per_tanggal', sp.per_tanggal, 'url', sp.url)
                         order by sp.jenjang, sp.skor_overall desc)
                       from sirisma.sinta_prodi sp), '[]'::jsonb),
    'sinkron', jsonb_build_object(
      'tahun_mulai', private.pub_tahun_mulai(),
      'tahun_mulai_atur', g.tahun_mulai,
      'diminta_at', g.diminta_at, 'diminta_oleh', case when v_sup then g.diminta_oleh end,
      'kontak_terakhir_at', g.kontak_terakhir_at, 'versi_gas', g.versi_gas,
      'token_ada', g.token_hash is not null, 'token_dibuat_at', g.token_dibuat_at,
      'jumlah_karya', (select count(*) from sirisma.pub_karya where not disembunyikan),
      'log', coalesce((select jsonb_agg(to_jsonb(l) - case when v_sup then 'x' else 'galat' end order by l.id desc)
                       from (select * from sirisma.pub_log order by id desc limit 12) l), '[]'::jsonb)));
end $$;

notify pgrst, 'reload schema';
