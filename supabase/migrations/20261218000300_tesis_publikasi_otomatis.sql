-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS Tesis - nilai otomatis naskah publikasi & Sinta 5-6 (18 Des 2026)
--
-- 1. Jenis publikasi baru jurnal_sinta_5_6 (Jurnal nasional terakreditasi Sinta 5 dan 6), dipisah dari Sinta 3-4
--    karena bobot usahanya berbeda. Saran skor butir tempat publikasi (tesis): diterima 80, dipublikasikan 85
--    (sama dengan "jurnal nasional" di sheet lama). Sinta 3-4 tetap 85 / 90.
-- 2. skor_tempat_publikasi.isi_otomatis: bila diisi, form penilaian naskah publikasi mengisi otomatis butir-butir
--    lain dengan nilai ini (penguji tetap boleh mengubah). Peraturan magister: publikasi diterima (accepted) minimal
--    di jurnal nasional terakreditasi Sinta 1-2 mendapat nilai A -> tesis: jurnal internasional bereputasi &
--    Sinta 1-2, status diterima/dipublikasikan -> 85 (A).
-- 3. Pemetaan pilihan Google Form: "Sinta 3 - Sinta 4" -> sinta_3_4, "Sinta 5 - Sinta 6" -> sinta_5_6;
--    pilihan gabungan "Sinta 3 - Sinta 6" tidak ditebak (jenis dikosongkan + peringatan "periksa" saat diproses).
-- Jalankan SETELAH 20261218000200_tesis_mbr_jalur.sql. Aman dijalankan ulang.
-- =====================================================================

-- 1. Sinta 5-6
insert into sipintas.jenis_publikasi (kode, label, urutan)
values ('jurnal_sinta_5_6', 'Jurnal nasional terakreditasi Sinta 5 dan 6', 35)
on conflict (kode) do nothing;
insert into sipintas.skor_tempat_publikasi (jenis_ta, jenis_publikasi, status_publikasi, skor) values
  ('tesis', 'jurnal_sinta_5_6', 'diterima', 80), ('tesis', 'jurnal_sinta_5_6', 'dipublikasikan', 85)
on conflict (jenis_ta, jenis_publikasi, status_publikasi) do nothing;

-- 2. nilai otomatis butir lain (boleh diubah penguji)
alter table sipintas.skor_tempat_publikasi add column if not exists isi_otomatis numeric(5,2)
  check (isi_otomatis between 0 and 100);
comment on column sipintas.skor_tempat_publikasi.isi_otomatis is
  'Nilai yang diisikan otomatis ke butir penilaian naskah publikasi selain butir tempat publikasi (penguji tetap boleh mengubah). Tesis: jurnal internasional bereputasi & Sinta 1-2 yang diterima/dipublikasikan = 85 (A).';
update sipintas.skor_tempat_publikasi set isi_otomatis = 85
 where jenis_ta = 'tesis' and jenis_publikasi in ('jurnal_internasional', 'jurnal_sinta_1_2')
   and status_publikasi in ('diterima', 'dipublikasikan') and isi_otomatis is distinct from 85;

-- 3. pilihan form -> jenis publikasi
create or replace function private.tesis_jenis_publikasi_form(p text)
returns text language sql stable set search_path = '' as $$
  select case
    when x = '' then null
    when exists (select 1 from sipintas.jenis_publikasi j where j.kode = x) then x
    when x ~ 'konferensi|seminar|prosiding|conference|proceeding' then
      case when x ~ 'internasional|international' then 'konferensi_internasional' else 'konferensi_nasional' end
    when x ~ 'jurnal|journal' then
      case when x ~ 'internasional|international' then 'jurnal_internasional'
           when x ~ 'sinta\s*[12]\M' then 'jurnal_sinta_1_2'
           when x ~ 'sinta\s*[34]\M[^a-z0-9]*(sinta\s*)?[56]\M' then null      -- "Sinta 3 - Sinta 6": belum jelas
           when x ~ 'sinta\s*[34]\M' then 'jurnal_sinta_3_4'
           when x ~ 'sinta\s*[56]\M' then 'jurnal_sinta_5_6'
           else 'jurnal_nasional' end
  end
  from (select lower(btrim(coalesce(p, ''))) as x) s
$$;
revoke execute on function private.tesis_jenis_publikasi_form(text) from public, anon, authenticated;

-- proses pendaftaran: + peringatan pilihan jenis publikasi yang belum dapat dipetakan
create or replace function sipintas.ta_proses_pendaftaran(p_ids uuid[], p_ubah jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r record; c jsonb; v_hasil jsonb := '[]';
  v_nim text; v_nama text; v_email text; v_judul text; v_pb uuid; v_pb2 uuid;
  v_mhs uuid; v_ta record; v_ta_id uuid; v_aksi text; v_pesan text; v_warn text[];
  v_jenjang text; v_last record; v_tpb uuid; v_email_ada uuid;
  v_tx sipintas.tugas_akhir%rowtype; v_prog text; v_n smallint; v_p jsonb; v_jp text; v_j1 text; v_j2 text; v_ke smallint;
  v_judul_pub text; v_st text;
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

      -- tesis: jalur mahasiswa (Reguler/MBR), jumlah naskah publikasi, dan data publikasi 1 & 2 dari form
      --   MBR: 1 jurnal internasional bereputasi ATAU 2 prosiding konferensi internasional bereputasi
      --   (jalur publikasi 1 = konferensi -> 2 naskah; jurnal -> 1 naskah). Reguler: 1 naskah.
      if r.jenis = 'tesis' and v_aksi in ('dibuat','diperbarui') then
        select t.* into v_tx from sipintas.tugas_akhir t where t.id = v_ta_id;
        v_prog := coalesce(nullif(c ->> 'program', ''), private.tesis_program_form(r.jalur_mahasiswa), v_tx.program);
        v_j1 := private.tesis_jenis_publikasi_form(r.publikasi_form -> '1' ->> 'jalur');
        v_j2 := private.tesis_jenis_publikasi_form(r.publikasi_form -> '2' ->> 'jalur');
        v_n := case when v_prog <> 'mbr' then 1
                    when nullif(c ->> 'jumlah_naskah', '') is not null then (c ->> 'jumlah_naskah')::smallint
                    when v_j1 like 'konferensi%' then 2
                    when v_j1 like 'jurnal%' then 1
                    when v_j2 is not null then 2
                    when v_tx.program = 'mbr' then v_tx.jumlah_naskah
                    else 1 end;
        if (v_prog, v_n) is distinct from (v_tx.program, v_tx.jumlah_naskah) then
          update sipintas.tugas_akhir set program = v_prog, jumlah_naskah = v_n where id = v_ta_id;
          v_warn := v_warn || case when v_prog = 'mbr' and v_n = 2 then text 'program MBR, 2 naskah publikasi (konferensi)'
                                   when v_prog = 'mbr' and v_j1 is null then text 'program MBR (jalur publikasi belum diisi: sementara 1 naskah)'
                                   when v_prog = 'mbr' then text 'program MBR, 1 naskah publikasi (jurnal)'
                                   else text 'program Reguler' end;
        end if;
        if v_prog = 'mbr' then
          if v_j1 like 'jurnal%' and v_j1 <> 'jurnal_internasional' then
            v_warn := v_warn || text 'periksa: MBR jalur jurnal mensyaratkan jurnal internasional bereputasi';
          end if;
          if v_n = 2 and 'konferensi_nasional' in (v_j1, v_j2) then
            v_warn := v_warn || text 'periksa: MBR jalur prosiding mensyaratkan konferensi internasional bereputasi';
          end if;
          if v_n = 2 and r.tahap = 'akhir' and r.publikasi_form -> '2' is null then
            v_warn := v_warn || text 'data publikasi 2 belum diisi';
          end if;
        elsif r.publikasi_form -> '2' is not null then
          v_warn := v_warn || text 'Reguler: data publikasi 2 di form diabaikan';
        end if;
        -- pilihan form yang belum bisa dipetakan (mis. "Jurnal Nasional (Sinta 3 - Sinta 6)") -> admin/penguji memilih
        for v_ke in 1 .. v_n loop
          if nullif(r.publikasi_form -> v_ke::text ->> 'jalur', '') is not null
             and private.tesis_jenis_publikasi_form(r.publikasi_form -> v_ke::text ->> 'jalur') is null then
            v_warn := v_warn || format('periksa: jenis publikasi %s "%s" belum dapat ditentukan, pilih di Data publikasi (Sinta 3-4 atau Sinta 5-6)',
                                       v_ke, r.publikasi_form -> v_ke::text ->> 'jalur');
          end if;
        end loop;
        -- data publikasi per naskah (selama ujian naskah itu belum dikunci/selesai); isian kosong tidak menghapus data lama
        for v_ke in 1 .. v_n loop
          v_p := coalesce(r.publikasi_form -> v_ke::text, '{}'::jsonb);
          v_jp := case v_ke when 1 then v_j1 else v_j2 end;
          v_st := private.tesis_status_publikasi_form(v_p ->> 'status');
          v_judul_pub := case v_ke when 1 then nullif(btrim(coalesce(c ->> 'judul_artikel', r.judul_artikel, '')), '')
                                   else nullif(btrim(coalesce(c ->> 'judul_artikel2', v_p ->> 'judul', '')), '') end;
          if coalesce(v_judul_pub, v_jp, v_st, v_p ->> 'nama') is not null
             and not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = v_ta_id and u.tahap = 'publikasi'
                             and u.ke = v_ke and (u.dikunci or u.status = 'selesai')) then
            insert into sipintas.publikasi (tugas_akhir_id, ke, judul, jenis_publikasi, status_publikasi, nama_venue)
            values (v_ta_id, v_ke, v_judul_pub, v_jp, v_st, v_p ->> 'nama')
            on conflict (tugas_akhir_id, ke) do update
              set judul = coalesce(excluded.judul, sipintas.publikasi.judul),
                  jenis_publikasi = coalesce(excluded.jenis_publikasi, sipintas.publikasi.jenis_publikasi),
                  status_publikasi = coalesce(excluded.status_publikasi, sipintas.publikasi.status_publikasi),
                  nama_venue = coalesce(excluded.nama_venue, sipintas.publikasi.nama_venue);
            v_warn := v_warn || format('data publikasi %s dicatat', v_ke);
          end if;
        end loop;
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


revoke execute on function sipintas.ta_proses_pendaftaran(uuid[], jsonb) from public, anon;
grant execute on function sipintas.ta_proses_pendaftaran(uuid[], jsonb) to authenticated;
