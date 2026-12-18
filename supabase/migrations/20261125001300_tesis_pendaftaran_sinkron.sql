-- =====================================================================
-- MyDTGD v2.0 — SIPINTAS Tesis · Pendaftaran Google Form & sinkron sheet "Penilaian Tesis" v1 (25 Nov 2026)
--
-- 1) Form pendaftaran tesis = SATU Google Form untuk dua tahap: kolom "Daftar Seminar" berisi
--    "Proposal Tesis" (→ tahap proposal, judul dari "Judul Proposal Tesis") atau "Tesis" (→ tahap akhir,
--    judul dari "Judul Tesis" + "Judul Artikel di Naskah Publikasi"). Pemilahan tahap dilakukan di browser
--    (unggah CSV/tempel) dan di Apps Script (TAHAP = otomatis). Database tetap memakai kotak masuk generik
--    sipintas.pendaftaran (20261125000100) + kolom baru judul_artikel.
-- 2) private.dosen_dari_teks mengenali kode dosen di dalam kurung pada pilihan dropdown form
--    ("… Rokhamana, S.T., M.T., IPU. (CAR)") — nama di form bisa salah ketik.
-- 3) ta_proses_pendaftaran: (a) tesis tahap akhir → judul artikel masuk ke data publikasi (ke-1);
--    (b) peringatan "seminar proposal belum tercatat selesai" kini memeriksa ujian proposal yang selesai,
--    bukan status (status tesis lama tetap "seminar_proposal" setelah proposal selesai).
-- 4) private.sinkron_sheet_tesis: sinkron dari sheet "Penilaian Tesis" v1 selama dosen masih menilai di v1
--    (pasangan supabase/tools/sinkron_tesis.py). Hanya SQL Editor (pemilik database).
-- Jalankan SETELAH 20261125000100_skripsi_pendaftaran.sql (dan 000200). Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 1. dosen dari teks form (kode dalam kurung)
create or replace function private.dosen_dari_teks(p text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare t text := btrim(coalesce(p, '')); v_tok text[]; v uuid; n int;
begin
  if t = '' then return null; end if;
  -- pilihan dropdown form: "Dr. Ir. Catur Aries Rokhmana, S.T., M.T., IPU. (CAR)" → kode di dalam kurung (nama bisa salah ketik)
  if t ~ '\(\s*[A-Za-z]{3}\s*\)[\s.]*$' then
    v := (select d.orang_id from core.dosen d
          where d.kode_dosen = upper(substring(t from '\(\s*([A-Za-z]{3})\s*\)[\s.]*$')));
    if v is not null then return v; end if;
  end if;
  if t ~ '^[A-Za-z]{3}$' then
    return (select d.orang_id from core.dosen d where d.kode_dosen = upper(t));
  end if;
  if t ~ '^[^@\s]+@[^@\s]+$' then
    return (select d.orang_id from core.dosen d join core.orang o on o.id = d.orang_id where o.email = lower(t));
  end if;
  v_tok := private.token_nama(t);
  if cardinality(v_tok) = 0 then return null; end if;
  -- semua kata nama dosen ada di teks; bila lebih dari satu, ambil yang paling banyak katanya (harus tunggal)
  select x.id, count(*) over () into v, n from (
    select d.orang_id as id, cardinality(private.token_nama(o.nama)) as k,
           max(cardinality(private.token_nama(o.nama))) over () as kmax
    from core.dosen d join core.orang o on o.id = d.orang_id
    where cardinality(private.token_nama(o.nama)) > 0 and private.token_nama(o.nama) <@ v_tok) x
  where x.k = x.kmax limit 1;
  if n = 1 then return v; end if;
  if n is null and cardinality(v_tok) = 1 then        -- satu kata ("Waljiyanto", "Bilal")
    select x.id, count(*) over () into v, n from (
      select d.orang_id as id from core.dosen d join core.orang o on o.id = d.orang_id
      where v_tok[1] = any (private.token_nama(o.nama))) x limit 1;
    if n = 1 then return v; end if;
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------- 2. judul artikel naskah publikasi (tesis)
alter table sipintas.pendaftaran add column if not exists judul_artikel text check (length(judul_artikel) <= 1000);
comment on column sipintas.pendaftaran.judul_artikel is 'Tesis: "Judul Artikel di Naskah Publikasi" dari form seminar tesis → sipintas.publikasi.judul (ke 1) saat diproses.';

create or replace function private.ta_simpan_pendaftaran(p_jenis text, p_tahap text, x jsonb, p_sumber text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_waktu timestamptz; v_nim text; v_id uuid; v_link text; v_link2 text;
  v_pb text := nullif(left(btrim(coalesce(x ->> 'pembimbing', '')), 300), '');
  v_pb2 text := nullif(left(btrim(coalesce(x ->> 'pembimbing2', '')), 300), '');
begin
  if p_tahap not in ('proposal','akhir') then return jsonb_build_object('status', 'galat', 'pesan', 'Tahap tidak dikenal.'); end if;
  begin
    v_waktu := date_trunc('second', (x ->> 'waktu')::timestamptz);
  exception when others then v_waktu := null;
  end;
  if v_waktu is null or v_waktu < timestamptz '2010-01-01' or v_waktu > now() + interval '1 day' then
    return jsonb_build_object('status', 'galat', 'pesan', format('Timestamp "%s" tidak terbaca.', left(coalesce(x ->> 'waktu', ''), 40)));
  end if;
  v_nim := left(btrim(coalesce(x ->> 'nim', '')), 60);
  if v_nim = '' or v_nim = '-' then return jsonb_build_object('status', 'galat', 'pesan', 'NIM kosong.'); end if;
  v_link := nullif(btrim(coalesce(x ->> 'link_berkas', '')), '');
  if v_link !~ '^https://' or length(v_link) > 500 then v_link := null; end if;
  v_link2 := nullif(btrim(coalesce(x ->> 'link_berkas2', '')), '');
  if v_link2 !~ '^https://' or length(v_link2) > 500 then v_link2 := null; end if;

  insert into sipintas.pendaftaran (jenis, tahap, waktu, nim_asli, nim, nama, email, judul, judul_en,
      pembimbing_teks, pembimbing2_teks, pembimbing_id, pembimbing2_id, link_berkas, link_berkas2, keterangan, sumber, judul_artikel)
  values (p_jenis, p_tahap, v_waktu, v_nim, private.nim_baku(v_nim),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'nama', ''), '\s+', ' ', 'g')), 200), ''),
      nullif(lower(left(btrim(coalesce(x ->> 'email', '')), 200)), ''),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul', ''), '\s+', ' ', 'g')), 1000), ''),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul_en', ''), '\s+', ' ', 'g')), 1000), ''),
      v_pb, v_pb2, private.dosen_dari_teks(v_pb), private.dosen_dari_teks(v_pb2), v_link, v_link2,
      nullif(left(btrim(coalesce(x ->> 'keterangan', '')), 2000), ''), p_sumber,
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul_artikel', ''), '\s+', ' ', 'g')), 1000), ''))
  on conflict (jenis, tahap, kunci_nim, waktu) do nothing
  returning id into v_id;
  return jsonb_build_object('status', case when v_id is null then 'ganda' else 'baru' end, 'id', v_id);
end $$;

-- ---------------------------------------------------------------- 3. daftar kotak masuk (+ judul artikel)
create or replace view sipintas.v_pendaftaran with (security_invoker = true) as
select p.id, p.jenis, p.tahap, p.waktu, p.nim_asli, p.nim, p.nama, p.email, p.judul, p.judul_en,
       p.pembimbing_teks, p.pembimbing2_teks, p.pembimbing_id, p.pembimbing2_id,
       coalesce(d1.nama_gelar, o1.nama) as pembimbing_nama, d1.kode_dosen as pembimbing_kode,
       coalesce(d2.nama_gelar, o2.nama) as pembimbing2_nama, d2.kode_dosen as pembimbing2_kode,
       p.link_berkas, p.link_berkas2, p.keterangan, p.sumber, p.status, p.hasil, p.diproses_at, p.diproses_oleh,
       p.created_at, p.kunci_nim,
       m.orang_id as mahasiswa_id, m.nim as nim_terdaftar, om.nama as nama_terdaftar,
       t.id as ta_id, t.status as ta_status, t.judul_proposal as ta_judul_proposal, t.judul_akhir as ta_judul_akhir,
       tpb.orang_id as ta_pembimbing_id, coalesce(tpd.nama_gelar, tpo.nama) as ta_pembimbing,
       (select count(*) from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = p.tahap and u.status <> 'dibatalkan') as ta_ujian_tahap,
       (select count(*) from sipintas.pendaftaran q where q.jenis = p.jenis and q.tahap = p.tahap and q.kunci_nim = p.kunci_nim) as jumlah_daftar,
       coalesce(p.tugas_akhir_id, t.id) as tugas_akhir_id,
       p.judul_artikel,
       (select pu.judul from sipintas.publikasi pu where pu.tugas_akhir_id = t.id and pu.ke = 1) as ta_judul_artikel
from sipintas.pendaftaran p
left join core.mahasiswa m on m.nim = p.nim
  or (p.nim is null and p.kunci_nim ~ '^\d{6}$' and m.niu = p.kunci_nim)
left join core.orang om on om.id = m.orang_id
left join sipintas.tugas_akhir t on t.mahasiswa_id = m.orang_id and t.jenis = p.jenis
left join sipintas.pembimbing tpb on tpb.tugas_akhir_id = t.id and tpb.urutan = 1
left join core.orang tpo on tpo.id = tpb.orang_id
left join core.dosen tpd on tpd.orang_id = tpb.orang_id
left join core.orang o1 on o1.id = p.pembimbing_id
left join core.dosen d1 on d1.orang_id = p.pembimbing_id
left join core.orang o2 on o2.id = p.pembimbing2_id
left join core.dosen d2 on d2.orang_id = p.pembimbing2_id;

-- ---------------------------------------------------------------- 4. proses pendaftaran (tesis: judul artikel → publikasi)
create or replace function sipintas.ta_proses_pendaftaran(p_ids uuid[], p_ubah jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r record; c jsonb; v_hasil jsonb := '[]';
  v_nim text; v_nama text; v_email text; v_judul text; v_pb uuid; v_pb2 uuid;
  v_mhs uuid; v_ta record; v_ta_id uuid; v_aksi text; v_pesan text; v_warn text[];
  v_jenjang text; v_last record; v_tpb uuid; v_email_ada uuid;
begin
  if p_ids is null or cardinality(p_ids) = 0 then raise exception 'Pilih pendaftaran yang akan diproses.' using errcode = '22023'; end if;
  if cardinality(p_ids) > 500 then raise exception 'Maksimal 500 pendaftaran sekali proses.' using errcode = '22023'; end if;
  if exists (select 1 from sipintas.pendaftaran p where p.id = any (p_ids) and not private.admin_sipintas(p.jenis)) then
    raise exception 'Hanya admin SIPINTAS jenis tersebut.' using errcode = '42501';
  end if;

  -- per NIM hanya respons TERBARU yang diproses; respons lama (terpilih maupun tidak) ditandai digantikan
  for r in
    select distinct on (p.jenis, p.tahap, p.kunci_nim) p.*
    from sipintas.pendaftaran p
    where p.id = any (p_ids) and p.status = 'baru'
    order by p.jenis, p.tahap, p.kunci_nim, p.waktu desc
  loop
    c := coalesce(p_ubah -> r.id::text, '{}');
    v_warn := '{}'; v_ta_id := null;
    v_jenjang := case r.jenis when 'skripsi' then 'S1' when 'tesis' then 'S2' else 'S3' end;
    begin
      v_nim := coalesce(private.nim_baku(c ->> 'nim'), r.nim);
      v_nama := coalesce(nullif(btrim(c ->> 'nama'), ''), r.nama);
      v_email := r.email;
      v_judul := coalesce(nullif(btrim(c ->> 'judul'), ''), r.judul);
      v_pb := coalesce(nullif(c ->> 'pembimbing_id', '')::uuid, r.pembimbing_id);
      v_pb2 := coalesce(nullif(c ->> 'pembimbing2_id', '')::uuid, r.pembimbing2_id);
      if v_pb is not null and not exists (select 1 from core.dosen d where d.orang_id = v_pb)
         and not (r.jenis = 'disertasi' and exists (select 1 from core.tamu g where g.orang_id = v_pb)) then
        raise exception 'Pembimbing yang dipilih bukan dosen terdaftar.';
      end if;
      if v_pb2 = v_pb then v_pb2 := null; end if;

      -- mahasiswa: NIM lengkap, atau cocok NIU dengan mahasiswa terdaftar
      v_mhs := null;
      if v_nim is not null then
        select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
      elsif r.kunci_nim ~ '^\d{6}$' then
        select m.orang_id, m.nim into v_mhs, v_nim from core.mahasiswa m where m.niu = r.kunci_nim limit 1;
      end if;
      if v_nim is null then
        raise exception 'NIM "%" tidak lengkap. Isi NIM lengkap (mis. 22/493187/TK/54013) lalu proses lagi.', r.nim_asli;
      end if;
      if v_mhs is null then
        if v_nama is null then raise exception 'Nama mahasiswa kosong.'; end if;
        if exists (select 1 from core.mahasiswa m where m.niu = split_part(v_nim, '/', 2)) then
          raise exception 'NIM % mirip NIM terdaftar (NIU sama) — periksa salah ketik.', v_nim;
        end if;
        if v_email is not null then
          select o.id into v_email_ada from core.orang o where o.email = v_email;
          if v_email_ada is not null then v_email := null; v_warn := v_warn || text 'email form sudah dipakai akun lain, tidak disimpan'; end if;
        end if;
        insert into core.orang (email, nama) values (v_email, v_nama) returning id into v_mhs;
        insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
        values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, v_jenjang);
        v_warn := v_warn || text 'mahasiswa baru ditambahkan ke MyDTGD';
      end if;

      select t.* into v_ta from sipintas.tugas_akhir t where t.mahasiswa_id = v_mhs and t.jenis = r.jenis;
      select pb.orang_id into v_tpb from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta.id and pb.urutan = 1;

      if r.tahap = 'proposal' then
        select u.* into v_last from sipintas.ujian u where u.tugas_akhir_id = v_ta.id and u.tahap = 'proposal'
          and u.status <> 'dibatalkan' order by u.percobaan desc limit 1;
        if v_ta.id is null then
          if v_pb is null then raise exception 'Pembimbing "%" belum dikenali — pilih pembimbing lalu proses lagi.', coalesce(r.pembimbing_teks, '-'); end if;
          insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, link_proposal, tanggal_mulai)
          values (r.jenis, v_mhs, 'seminar_proposal', v_judul, r.link_berkas, r.waktu::date)
          returning id into v_ta_id;
          insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          if v_pb2 is not null then insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 2, v_pb2); end if;
          v_aksi := 'dibuat'; v_pesan := 'Data baru, menunggu jadwal seminar proposal';
        elsif v_ta.status = 'bimbingan' or (v_ta.status = 'seminar_proposal' and v_last.id is null)
              or (v_ta.status in ('seminar_proposal','revisi_proposal') and v_last.hasil = 'tidak_diterima') then
          v_ta_id := v_ta.id;
          update sipintas.tugas_akhir set status = 'seminar_proposal',
                 judul_proposal = coalesce(v_judul, judul_proposal), link_proposal = coalesce(r.link_berkas, link_proposal)
           where id = v_ta_id;
          if v_tpb is null and v_pb is not null then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          elsif v_pb is not null and v_tpb <> v_pb then
            v_warn := v_warn || text 'pembimbing di form berbeda dengan data SIPINTAS (data SIPINTAS dipertahankan)';
          end if;
          v_aksi := 'diperbarui';
          v_pesan := case when v_last.hasil = 'tidak_diterima' then 'Daftar ulang seminar proposal (percobaan berikutnya)'
                          when v_ta.status = 'bimbingan' then 'Status bimbingan → seminar proposal'
                          else 'Judul/berkas proposal diperbarui' end;
        else
          v_ta_id := v_ta.id; v_aksi := 'sudah';
          v_pesan := format('Sudah tercatat (status %s) — tidak diubah', v_ta.status);
        end if;

      else  -- tahap akhir: memperbarui tugas akhir yang sama (proposal → seminar akhir)
        select u.* into v_last from sipintas.ujian u where u.tugas_akhir_id = v_ta.id and u.tahap = 'akhir'
          and u.status <> 'dibatalkan' order by u.percobaan desc limit 1;
        if v_ta.id is null then
          if v_pb is null then raise exception 'Pembimbing "%" belum dikenali — pilih pembimbing lalu proses lagi.', coalesce(r.pembimbing_teks, '-'); end if;
          insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_akhir, link_naskah, tanggal_mulai, catatan_admin)
          values (r.jenis, v_mhs, 'seminar_akhir', v_judul, r.link_berkas, r.waktu::date,
                  'Dibuat dari pendaftaran seminar akhir; data seminar proposal tidak ada di SIPINTAS.')
          returning id into v_ta_id;
          insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          if v_pb2 is not null then insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 2, v_pb2); end if;
          v_aksi := 'dibuat'; v_pesan := 'Data baru tanpa riwayat proposal, menunggu jadwal seminar akhir';
          v_warn := v_warn || text 'seminar proposal tidak tercatat di SIPINTAS';
        elsif v_ta.status in ('bimbingan','seminar_proposal','revisi_proposal')
              or (v_ta.status = 'seminar_akhir' and (v_last.id is null or v_last.status = 'dijadwalkan'))
              or (v_ta.status in ('seminar_akhir','revisi_akhir') and v_last.hasil in ('ujian_ulang','tidak_lulus')) then
          v_ta_id := v_ta.id;
          if not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = v_ta_id and u.tahap = 'proposal' and u.status = 'selesai') then
            v_warn := v_warn || text 'seminar proposal belum tercatat selesai';
          end if;
          update sipintas.tugas_akhir set status = 'seminar_akhir',
                 judul_akhir = coalesce(v_judul, judul_akhir), link_naskah = coalesce(r.link_berkas, link_naskah)
           where id = v_ta_id;
          if v_tpb is null and v_pb is not null then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          elsif v_pb is not null and v_tpb <> v_pb then
            v_warn := v_warn || text 'pembimbing utama di form berbeda dengan data SIPINTAS (data SIPINTAS dipertahankan)';
          end if;
          if v_pb2 is not null and v_pb2 is distinct from coalesce(v_tpb, v_pb)
             and not exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta_id and pb.urutan = 2) then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 2, v_pb2);
            v_warn := v_warn || text 'pembimbing pendamping ditambahkan';
          end if;
          v_aksi := 'diperbarui';
          v_pesan := case when v_last.hasil in ('ujian_ulang','tidak_lulus') then 'Daftar ulang seminar akhir (percobaan berikutnya)'
                          else format('%s → seminar %s; judul%s diperbarui',
                                      initcap(replace(v_ta.status, '_', ' ')), case r.jenis when 'tesis' then 'tesis' else 'akhir' end,
                                      case when r.link_berkas is not null then ' & naskah' else '' end) end;
        else
          v_ta_id := v_ta.id; v_aksi := 'sudah';
          v_pesan := format('Sudah tercatat (status %s) — tidak diubah', v_ta.status);
        end if;
      end if;

      -- tesis: judul artikel naskah publikasi dari form seminar akhir → data publikasi (selama ujian publikasi belum dikunci)
      if r.tahap = 'akhir' and r.jenis = 'tesis' and v_aksi in ('dibuat','diperbarui')
         and nullif(btrim(coalesce(c ->> 'judul_artikel', r.judul_artikel, '')), '') is not null
         and not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = v_ta_id and u.tahap = 'publikasi'
                         and (u.dikunci or u.status = 'selesai')) then
        insert into sipintas.publikasi (tugas_akhir_id, ke, judul)
        values (v_ta_id, 1, btrim(coalesce(c ->> 'judul_artikel', r.judul_artikel)))
        on conflict (tugas_akhir_id, ke) do update set judul = excluded.judul;
        v_warn := v_warn || text 'judul artikel naskah publikasi dicatat';
      end if;

      update sipintas.pendaftaran set status = 'diproses', tugas_akhir_id = v_ta_id, nim = v_nim,
             pembimbing_id = coalesce(v_pb, pembimbing_id), pembimbing2_id = coalesce(v_pb2, pembimbing2_id),
             hasil = left(v_pesan || case when cardinality(v_warn) > 0 then ' · ' || array_to_string(v_warn, '; ') else '' end, 1000),
             diproses_at = now(), diproses_oleh = private.email_saya()
       where id = r.id;
      update sipintas.pendaftaran set status = 'diabaikan', tugas_akhir_id = v_ta_id,
             hasil = 'Digantikan pendaftaran yang lebih baru (' || to_char(r.waktu at time zone 'Asia/Jakarta', 'DD/MM/YYYY HH24:MI') || ')',
             diproses_at = now(), diproses_oleh = private.email_saya()
       where jenis = r.jenis and tahap = r.tahap and kunci_nim = r.kunci_nim and status = 'baru' and id <> r.id and waktu < r.waktu;
      v_hasil := v_hasil || jsonb_build_object('id', r.id, 'nim', v_nim, 'nama', coalesce(v_nama, r.nim_asli), 'aksi', v_aksi,
                                               'pesan', v_pesan, 'catatan', to_jsonb(v_warn), 'ta', v_ta_id);
    exception when others then
      v_hasil := v_hasil || jsonb_build_object('id', r.id, 'nim', coalesce(r.nim, r.nim_asli), 'nama', r.nama, 'aksi', 'galat', 'pesan', sqlerrm);
    end;
  end loop;
  return v_hasil;
end $$;

revoke execute on function private.dosen_dari_teks(text), private.ta_simpan_pendaftaran(text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function sipintas.ta_proses_pendaftaran(uuid[], jsonb) from public, anon;
grant execute on function sipintas.ta_proses_pendaftaran(uuid[], jsonb) to authenticated;
grant select on sipintas.v_pendaftaran to authenticated;

-- ---------------------------------------------------------------- 5. sinkron dari sheet "Penilaian Tesis" v1
-- Pola sama dengan private.sinkron_sheet_skripsi (20261125000200): bandingkan isi sheet (JSON dari
-- supabase/tools/sinkron_tesis.py) dengan database; p_terapkan = true → tambah/perbarui yang berbeda.
--  * Tidak ada yang dihapus. Tesis yang hanya ada di SIPINTAS dilaporkan saja.
--  * Data yang sudah disentuh lewat SIPINTAS v2 (nilai dari form v2/admin, pendaftaran diproses, data publikasi
--    diubah di v2) TIDAK ditimpa — dilaporkan sebagai "konflik".
--  * Penilaian dari sheet disimpan terkunci, sumber 'impor_sheet' (sama dengan impor awal 09).
--  * Ujian publikasi mengikuti sheet (trigger pembuat/penyinkron panel publikasi dimatikan selama penerapan,
--    sama seperti impor awal).
create or replace function private.sinkron_sheet_tesis(p_data jsonb, p_terapkan boolean default false)
returns table (nim text, nama text, aksi text, rincian text)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare
  t jsonb; u jsonb; pr text; v_nim text; v_nama text; v_lbl text; v_no text;
  v_mhs uuid; v_ta sipintas.tugas_akhir%rowtype; v_ta_id uuid; v_u sipintas.ujian%rowtype; v_uid uuid; v_v2 boolean; v_det text[];
  v_pb_sheet uuid; v_pb_db uuid; v_dosen uuid; v_pen sipintas.penilaian%rowtype; v_beda boolean;
  v_pub sipintas.publikasi%rowtype; sp jsonb; v_nims text[] := '{}';
begin
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Data harus array JSON.'; end if;
  if p_terapkan then
    alter table sipintas.penguji disable trigger trg_cek_pembimbing;          -- data lama: susunan panel sheet dipertahankan
    alter table sipintas.penguji disable trigger trg_sinkron_panel_publikasi;
    alter table sipintas.ujian   disable trigger trg_isi_pembimbing;
    alter table sipintas.ujian   disable trigger trg_buat_publikasi;
  end if;

  for t in select * from jsonb_array_elements(p_data) loop
    v_nim := t ->> 'nim'; v_nama := t ->> 'nama'; v_det := '{}'; v_no := null;
    v_nims := v_nims || v_nim;
    begin
      select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
      v_ta := null; v_pb_db := null; v_pub := null;
      if v_mhs is not null then
        select tt.* into v_ta from sipintas.tugas_akhir tt where tt.mahasiswa_id = v_mhs and tt.jenis = 'tesis';
      end if;
      v_pb_sheet := (select d.orang_id from core.dosen d where d.kode_dosen = t ->> 'pembimbing');
      sp := case when jsonb_typeof(t -> 'publikasi') = 'object' then t -> 'publikasi' end;

      -- ------------------------------------------------ tesis belum ada → tambah lengkap
      if v_ta.id is null then
        nim := v_nim; nama := v_nama; aksi := 'baru';
        rincian := format('status %s; %s ujian; %s penilaian%s', t ->> 'status', jsonb_array_length(t -> 'ujian'),
          (select coalesce(sum((select count(*) from jsonb_object_keys(x -> 'nilai'))), 0) from jsonb_array_elements(t -> 'ujian') x),
          case when v_mhs is null then '; mahasiswa baru' else '' end);
        return next;
        if p_terapkan then
          if v_mhs is null then
            insert into core.orang (email, nama) values (nullif(t ->> 'email', ''), v_nama)
              on conflict (email) do update set nama = excluded.nama returning id into v_mhs;
            insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi)
              values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, 'S2', 'Magister Teknik Geomatika');
          end if;
          insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, judul_akhir, link_proposal, link_naskah,
                                            no_urut, sumber, catatan_admin)
          values ('tesis', v_mhs, t ->> 'status', t ->> 'judul_proposal', t ->> 'judul_akhir', t ->> 'link_proposal', t ->> 'link_naskah',
                  (t ->> 'no_urut')::int, 'impor_sheet', t ->> 'catatan_admin')
          returning id into v_ta_id;
          if v_pb_sheet is not null then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb_sheet);
          end if;
          if sp is not null then
            insert into sipintas.publikasi (tugas_akhir_id, ke, jenis_publikasi, status_publikasi, nama_venue, link_naskah)
            values (v_ta_id, 1, sp ->> 'jenis', sp ->> 'status', sp ->> 'venue', sp ->> 'link');
          end if;
          for u in select * from jsonb_array_elements(t -> 'ujian') loop
            perform private.sinkron_sheet_ujian_baru_tesis(v_ta_id, u);
          end loop;
        end if;
        continue;
      end if;

      -- ------------------------------------------------ tesis sudah ada → bandingkan
      v_ta_id := v_ta.id;
      select x.* into v_pub from sipintas.publikasi x where x.tugas_akhir_id = v_ta_id and x.ke = 1;
      v_v2 := exists (select 1 from sipintas.penilaian p join sipintas.ujian uu on uu.id = p.ujian_id
                      where uu.tugas_akhir_id = v_ta_id and p.sumber <> 'impor_sheet')
           or exists (select 1 from sipintas.pendaftaran q where q.tugas_akhir_id = v_ta_id and q.status = 'diproses');

      if (t ->> 'no_urut') is not null and v_ta.no_urut is distinct from (t ->> 'no_urut')::int then
        v_no := format('No %s → %s', coalesce(v_ta.no_urut::text, '-'), t ->> 'no_urut');
        if p_terapkan then update sipintas.tugas_akhir set no_urut = (t ->> 'no_urut')::int where id = v_ta_id; end if;
      end if;
      if v_ta.status is distinct from t ->> 'status' then
        if v_v2 then v_det := v_det || format('konflik status: SIPINTAS %s, sheet %s', v_ta.status, t ->> 'status');
        else
          v_det := v_det || format('status %s → %s', v_ta.status, t ->> 'status');
          if p_terapkan then update sipintas.tugas_akhir set status = t ->> 'status' where id = v_ta_id; end if;
        end if;
      end if;
      if coalesce(t ->> 'judul_proposal', '') <> '' and v_ta.judul_proposal is distinct from t ->> 'judul_proposal' and (not v_v2 or v_ta.judul_proposal is null) then
        v_det := v_det || 'judul proposal';
        if p_terapkan then update sipintas.tugas_akhir set judul_proposal = t ->> 'judul_proposal' where id = v_ta_id; end if;
      end if;
      if coalesce(t ->> 'judul_akhir', '') <> '' and v_ta.judul_akhir is distinct from t ->> 'judul_akhir' and (not v_v2 or v_ta.judul_akhir is null) then
        v_det := v_det || 'judul tesis';
        if p_terapkan then update sipintas.tugas_akhir set judul_akhir = t ->> 'judul_akhir' where id = v_ta_id; end if;
      end if;
      if coalesce(t ->> 'link_proposal', '') <> '' and v_ta.link_proposal is null then
        v_det := v_det || 'tautan proposal';
        if p_terapkan then update sipintas.tugas_akhir set link_proposal = t ->> 'link_proposal' where id = v_ta_id; end if;
      end if;
      if coalesce(t ->> 'link_naskah', '') <> '' and v_ta.link_naskah is null then
        v_det := v_det || 'tautan naskah';
        if p_terapkan then update sipintas.tugas_akhir set link_naskah = t ->> 'link_naskah' where id = v_ta_id; end if;
      end if;
      select pb.orang_id into v_pb_db from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta_id and pb.urutan = 1;
      if v_pb_sheet is not null and v_pb_db is distinct from v_pb_sheet then
        if v_pb_db is null then
          v_det := v_det || 'pembimbing diisi';
          if p_terapkan then insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb_sheet); end if;
        else
          v_det := v_det || format('konflik pembimbing: SIPINTAS %s, sheet %s',
            (select d.kode_dosen from core.dosen d where d.orang_id = v_pb_db), t ->> 'pembimbing');
        end if;
      end if;

      -- data publikasi (jenis, status, nama jurnal, tautan naskah)
      if sp is not null then
        if v_pub.tugas_akhir_id is null then
          v_det := v_det || 'data publikasi';
          if p_terapkan then
            insert into sipintas.publikasi (tugas_akhir_id, ke, jenis_publikasi, status_publikasi, nama_venue, link_naskah)
            values (v_ta_id, 1, sp ->> 'jenis', sp ->> 'status', sp ->> 'venue', sp ->> 'link');
          end if;
        elsif (coalesce(sp ->> 'jenis', '') <> '' and v_pub.jenis_publikasi is distinct from sp ->> 'jenis')
           or (coalesce(sp ->> 'status', '') <> '' and v_pub.status_publikasi is distinct from sp ->> 'status')
           or (coalesce(sp ->> 'venue', '') <> '' and v_pub.nama_venue is distinct from sp ->> 'venue')
           or (coalesce(sp ->> 'link', '') <> '' and v_pub.link_naskah is distinct from sp ->> 'link') then
          if v_pub.diubah_oleh is not null then
            v_det := v_det || 'konflik data publikasi: sudah diubah di SIPINTAS v2';
          else
            v_det := v_det || 'data publikasi diperbarui';
            if p_terapkan then
              update sipintas.publikasi set
                jenis_publikasi  = coalesce(nullif(sp ->> 'jenis', ''), jenis_publikasi),
                status_publikasi = coalesce(nullif(sp ->> 'status', ''), status_publikasi),
                nama_venue       = coalesce(nullif(sp ->> 'venue', ''), nama_venue),
                link_naskah      = coalesce(nullif(sp ->> 'link', ''), link_naskah)
              where tugas_akhir_id = v_ta_id and ke = 1;
            end if;
          end if;
        end if;
      end if;

      for u in select * from jsonb_array_elements(t -> 'ujian') loop
        v_lbl := case u ->> 'tahap' when 'akhir' then 'seminar' else u ->> 'tahap' end;
        select uu.* into v_u from sipintas.ujian uu where uu.tugas_akhir_id = v_ta_id and uu.tahap = u ->> 'tahap'
          and uu.status <> 'dibatalkan' order by uu.percobaan desc limit 1;
        if v_u.id is null then
          v_det := v_det || format('%s: ujian baru (%s penilaian)', v_lbl, (select count(*) from jsonb_object_keys(u -> 'nilai')));
          if p_terapkan then perform private.sinkron_sheet_ujian_baru_tesis(v_ta_id, u); end if;
          continue;
        end if;
        v_uid := v_u.id;
        if coalesce(u ->> 'tanggal', '') <> '' and v_u.tanggal is distinct from (u ->> 'tanggal')::date then
          if v_v2 and v_u.tanggal is not null then
            v_det := v_det || format('konflik %s: tanggal SIPINTAS %s, sheet %s', v_lbl, v_u.tanggal, u ->> 'tanggal');
          else
            v_det := v_det || format('%s: tanggal %s → %s', v_lbl, coalesce(v_u.tanggal::text, '-'), u ->> 'tanggal');
            if p_terapkan then update sipintas.ujian set tanggal = (u ->> 'tanggal')::date where id = v_uid; end if;
          end if;
        end if;
        -- penguji
        for pr in select jsonb_object_keys(u -> 'penguji') loop
          v_dosen := (select d.orang_id from core.dosen d where d.kode_dosen = u -> 'penguji' ->> pr);
          continue when v_dosen is null;
          if not exists (select 1 from sipintas.penguji g where g.ujian_id = v_uid and g.peran = pr) then
            v_det := v_det || format('%s: %s = %s', v_lbl, pr, u -> 'penguji' ->> pr);
            if p_terapkan then
              delete from sipintas.penguji g where g.ujian_id = v_uid and g.orang_id = v_dosen
                and not exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = g.peran);
              insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_uid, pr, v_dosen) on conflict do nothing;
            end if;
          elsif not exists (select 1 from sipintas.penguji g where g.ujian_id = v_uid and g.peran = pr and g.orang_id = v_dosen) then
            if exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = pr) or v_v2 then
              v_det := v_det || format('konflik %s/%s: penguji berbeda (sheet %s)', v_lbl, pr, u -> 'penguji' ->> pr);
            else
              v_det := v_det || format('%s: %s → %s', v_lbl, pr, u -> 'penguji' ->> pr);
              if p_terapkan then
                delete from sipintas.penguji g where g.ujian_id = v_uid and (g.peran = pr or g.orang_id = v_dosen)
                  and not exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = g.peran);
                insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_uid, pr, v_dosen) on conflict do nothing;
              end if;
            end if;
          end if;
        end loop;
        -- nilai
        for pr in select jsonb_object_keys(u -> 'nilai') loop
          v_pen := null;
          select p.* into v_pen from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = pr;
          if v_pen.id is null then
            v_det := v_det || format('%s/%s: nilai baru', v_lbl, pr);
            if p_terapkan then perform private.sinkron_sheet_nilai_tesis(v_uid, pr, u, null); end if;
            continue;
          end if;
          if jsonb_typeof(u -> 'nilai' -> pr -> 'skor') = 'array' then
            select exists (
              select 1 from sipintas.rubrik r
              left join sipintas.penilaian_item i on i.penilaian_id = v_pen.id and i.rubrik_id = r.id
              where r.jenis = 'tesis' and r.tahap = u ->> 'tahap' and r.aktif
                and i.skor is distinct from round((u -> 'nilai' -> pr -> 'skor' ->> (r.no - 1))::numeric, 2)) into v_beda;
          else
            v_beda := v_pen.nilai is distinct from round((u -> 'nilai' -> pr ->> 'lama')::numeric, 2)
                      and v_pen.nilai is distinct from (u -> 'nilai' -> pr ->> 'lama')::numeric;
          end if;
          if v_beda or not v_pen.dikunci then
            if v_pen.sumber = 'impor_sheet' then
              v_det := v_det || format('%s/%s: nilai diperbarui', v_lbl, pr);
              if p_terapkan then perform private.sinkron_sheet_nilai_tesis(v_uid, pr, u, v_pen.id); end if;
            else
              v_det := v_det || format('konflik %s/%s: nilai di SIPINTAS v2 (%s%s) ≠ sheet', v_lbl, pr,
                coalesce(v_pen.nilai::text, 'draf'), case when v_pen.dikunci then ', final' else ', draf' end);
            end if;
          end if;
        end loop;
        -- status ujian
        if u ->> 'status' = 'selesai' and v_u.status = 'dijadwalkan' then
          if exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.sumber <> 'impor_sheet') then
            v_det := v_det || format('konflik %s: sheet sudah selesai, SIPINTAS v2 masih menilai', v_lbl);
          else
            v_det := v_det || format('%s: ujian selesai', v_lbl);
            if p_terapkan then update sipintas.ujian set status = 'selesai', dikunci = true where id = v_uid; end if;
          end if;
        end if;
        if u ? 'catatan' and not exists (select 1 from sipintas.catatan_revisi c where c.ujian_id = v_uid) then
          v_det := v_det || format('%s: catatan revisi', v_lbl);
          if p_terapkan then
            insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran)
            values (v_uid, u -> 'catatan' ->> 'judul', u -> 'catatan' ->> 'metode', u -> 'catatan' ->> 'penulisan', u -> 'catatan' ->> 'saran');
          end if;
        end if;
      end loop;

      if cardinality(v_det) > 0 or v_no is not null then
        nim := v_nim; nama := v_nama;
        aksi := case when array_to_string(v_det, ' ') like '%konflik%' then 'konflik'
                     when cardinality(v_det) = 0 then 'no_urut' else 'ubah' end;
        rincian := array_to_string(v_det || case when v_no is null then '{}'::text[] else array[v_no] end, '; ');
        return next;
      end if;
    exception when others then
      nim := v_nim; nama := v_nama; aksi := 'galat'; rincian := sqlerrm;
      return next;
    end;
  end loop;

  -- tesis bersumber sheet yang tidak ada lagi di sheet (tidak dihapus)
  for nim, nama in
    select m.nim, o.nama from sipintas.tugas_akhir tt join core.mahasiswa m on m.orang_id = tt.mahasiswa_id join core.orang o on o.id = tt.mahasiswa_id
    where tt.jenis = 'tesis' and tt.sumber = 'impor_sheet' and not (m.nim = any (v_nims)) order by m.nim
  loop
    aksi := 'hanya_di_sipintas'; rincian := 'Tidak ditemukan di sheet (tidak dihapus)';
    return next;
  end loop;

  if p_terapkan then
    alter table sipintas.penguji enable trigger trg_cek_pembimbing;
    alter table sipintas.penguji enable trigger trg_sinkron_panel_publikasi;
    alter table sipintas.ujian   enable trigger trg_isi_pembimbing;
    alter table sipintas.ujian   enable trigger trg_buat_publikasi;
  end if;
end $$;

-- Tambah satu ujian lengkap dari sheet (penguji + nilai + catatan)
create or replace function private.sinkron_sheet_ujian_baru_tesis(p_ta uuid, u jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid; pr text; v_next smallint;
begin
  select coalesce(max(x.percobaan), 0) + 1 into v_next from sipintas.ujian x where x.tugas_akhir_id = p_ta and x.tahap = u ->> 'tahap';
  insert into sipintas.ujian (tugas_akhir_id, tahap, percobaan, tanggal, status, dikunci)
  values (p_ta, u ->> 'tahap', v_next, nullif(u ->> 'tanggal', '')::date, u ->> 'status', u ->> 'status' = 'selesai')
  returning id into v_uid;
  for pr in select jsonb_object_keys(u -> 'penguji') loop
    insert into sipintas.penguji (ujian_id, peran, orang_id)
    values (v_uid, pr, (select d.orang_id from core.dosen d where d.kode_dosen = u -> 'penguji' ->> pr))
    on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
  end loop;
  for pr in select jsonb_object_keys(u -> 'nilai') loop
    perform private.sinkron_sheet_nilai_tesis(v_uid, pr, u, null);
  end loop;
  if u ? 'catatan' then
    insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran)
    values (v_uid, u -> 'catatan' ->> 'judul', u -> 'catatan' ->> 'metode', u -> 'catatan' ->> 'penulisan', u -> 'catatan' ->> 'saran')
    on conflict (ujian_id) do nothing;
  end if;
  return v_uid;
end $$;

-- Simpan/ganti satu penilaian dari sheet (terkunci, sumber impor_sheet). Tanpa rincian butir → nilai lama apa adanya.
create or replace function private.sinkron_sheet_nilai_tesis(p_ujian uuid, p_peran text, u jsonb, p_pen uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_p uuid := p_pen; v_penilai uuid; v_butir boolean := jsonb_typeof(u -> 'nilai' -> p_peran -> 'skor') = 'array';
begin
  select g.orang_id into v_penilai from sipintas.penguji g where g.ujian_id = p_ujian and g.peran = p_peran;
  if v_penilai is null then raise exception 'Penguji % belum ada untuk nilai dari sheet.', p_peran; end if;
  if v_p is null then
    insert into sipintas.penilaian (ujian_id, peran, penilai_id, dikunci, dikirim_at, sumber)
    values (p_ujian, p_peran, v_penilai, true, coalesce(nullif(u ->> 'tanggal', '')::timestamptz, now()), 'impor_sheet')
    returning id into v_p;
  else
    delete from sipintas.penilaian_item where penilaian_id = v_p;
    update sipintas.penilaian set penilai_id = v_penilai, dikunci = true, sumber = 'impor_sheet',
           dikirim_at = coalesce(dikirim_at, nullif(u ->> 'tanggal', '')::timestamptz, now()) where id = v_p;
  end if;
  if v_butir then
    insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor)
    select v_p, r.id, (u -> 'nilai' -> p_peran -> 'skor' ->> (r.no - 1))::numeric
    from sipintas.rubrik r where r.jenis = 'tesis' and r.tahap = u ->> 'tahap' and r.aktif;
    update sipintas.penilaian set nilai = private.hitung_penilaian(v_p), catatan = null where id = v_p;
  else
    update sipintas.penilaian set nilai = (u -> 'nilai' -> p_peran ->> 'lama')::numeric,
           catatan = 'Nilai lama dari sheet tanpa rincian butir.' where id = v_p;
  end if;
end $$;

revoke execute on function private.sinkron_sheet_tesis(jsonb, boolean), private.sinkron_sheet_ujian_baru_tesis(uuid, jsonb),
  private.sinkron_sheet_nilai_tesis(uuid, text, jsonb, uuid) from public, anon, authenticated;
