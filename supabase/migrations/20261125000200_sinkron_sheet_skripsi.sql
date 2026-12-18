-- =====================================================================
-- MyDTGD v2.0 — SIPINTAS Skripsi · Sinkron dari spreadsheet "Penilaian Skripsi" v1 (25 Nov 2026)
--
-- Selama MyDTGD v1 masih dipakai (dosen menilai di sheet lama), data baru di sheet perlu ikut
-- masuk ke Supabase. Fungsi ini membandingkan isi sheet (JSON dari supabase/tools/sinkron_skripsi.py)
-- dengan database lalu — bila p_terapkan = true — menambahkan/memperbarui yang berbeda.
--
-- Aturan aman:
--  * Tidak ada yang dihapus. Skripsi yang hanya ada di SIPINTAS dilaporkan saja.
--  * Data yang sudah disentuh lewat SIPINTAS v2 (penilaian bersumber 'sipintas'/'admin', atau
--    pendaftaran/jadwal dari v2) TIDAK ditimpa: perbedaannya dilaporkan sebagai "konflik".
--  * Penilaian dari sheet disimpan terkunci, sumber 'impor_sheet' (sama dengan impor awal).
-- Hanya bisa dijalankan dari SQL Editor (pemilik database); tidak diberikan ke pengguna aplikasi.
-- Jalankan SETELAH 20261125000100_skripsi_pendaftaran.sql. Aman dijalankan ulang.
-- =====================================================================

create or replace function private.sinkron_sheet_skripsi(p_data jsonb, p_terapkan boolean default false)
returns table (nim text, nama text, aksi text, rincian text)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare
  t jsonb; u jsonb; pr text; v_nim text; v_nama text;
  v_mhs uuid; v_ta sipintas.tugas_akhir%rowtype; v_ta_id uuid; v_u sipintas.ujian%rowtype; v_uid uuid; v_v2 boolean; v_det text[];
  v_pb_sheet uuid; v_pb_db uuid; v_dosen uuid; v_pen sipintas.penilaian%rowtype; v_pid uuid; v_beda boolean; v_kunci boolean;
  v_nims text[] := '{}'; n_rubrik int;
begin
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Data harus array JSON.'; end if;
  if p_terapkan then
    alter table sipintas.penguji disable trigger trg_cek_pembimbing;   -- data lama: ketua ≠ pembimbing dibiarkan apa adanya
  end if;

  for t in select * from jsonb_array_elements(p_data) loop
    v_nim := t ->> 'nim'; v_nama := t ->> 'nama'; v_det := '{}';
    v_nims := v_nims || v_nim;
    begin
      select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
      v_ta := null; v_pb_db := null;
      if v_mhs is not null then
        select tt.* into v_ta from sipintas.tugas_akhir tt where tt.mahasiswa_id = v_mhs and tt.jenis = 'skripsi';
      end if;
      v_pb_sheet := (select d.orang_id from core.dosen d where d.kode_dosen = t ->> 'pembimbing');

      -- ------------------------------------------------ skripsi belum ada → tambah lengkap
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
            insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
              values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, 'S1');
          end if;
          insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, judul_akhir, link_proposal, link_naskah,
                                            no_urut, sumber, catatan_admin)
          values ('skripsi', v_mhs, t ->> 'status', t ->> 'judul_proposal', t ->> 'judul_akhir', t ->> 'link_proposal', t ->> 'link_naskah',
                  (t ->> 'no_urut')::int, 'impor_sheet', t ->> 'catatan_admin')
          returning id into v_ta_id;
          if v_pb_sheet is not null then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb_sheet);
          end if;
          for u in select * from jsonb_array_elements(t -> 'ujian') loop
            perform private.sinkron_sheet_ujian_baru(v_ta_id, u);
          end loop;
        end if;
        continue;
      end if;

      -- ------------------------------------------------ skripsi sudah ada → bandingkan
      v_ta_id := v_ta.id;
      v_v2 := exists (select 1 from sipintas.penilaian p join sipintas.ujian uu on uu.id = p.ujian_id
                      where uu.tugas_akhir_id = v_ta_id and p.sumber <> 'impor_sheet')
           or exists (select 1 from sipintas.pendaftaran q where q.tugas_akhir_id = v_ta_id and q.status = 'diproses');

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
        v_det := v_det || 'judul skripsi';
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

      for u in select * from jsonb_array_elements(t -> 'ujian') loop
        select uu.* into v_u from sipintas.ujian uu where uu.tugas_akhir_id = v_ta_id and uu.tahap = u ->> 'tahap'
          and uu.status <> 'dibatalkan' order by uu.percobaan desc limit 1;
        if v_u.id is null then
          v_det := v_det || format('%s: ujian baru (%s penilaian)', u ->> 'tahap', (select count(*) from jsonb_object_keys(u -> 'nilai')));
          if p_terapkan then perform private.sinkron_sheet_ujian_baru(v_ta_id, u); end if;
          continue;
        end if;
        v_uid := v_u.id;
        if coalesce(u ->> 'tanggal', '') <> '' and v_u.tanggal is distinct from (u ->> 'tanggal')::date then
          v_det := v_det || format('%s: tanggal %s → %s', u ->> 'tahap', coalesce(v_u.tanggal::text, '-'), u ->> 'tanggal');
          if p_terapkan then update sipintas.ujian set tanggal = (u ->> 'tanggal')::date where id = v_uid; end if;
        end if;
        -- penguji
        for pr in select jsonb_object_keys(u -> 'penguji') loop
          v_dosen := (select d.orang_id from core.dosen d where d.kode_dosen = u -> 'penguji' ->> pr);
          continue when v_dosen is null;
          if not exists (select 1 from sipintas.penguji g where g.ujian_id = v_uid and g.peran = pr) then
            v_det := v_det || format('%s: %s = %s', u ->> 'tahap', pr, u -> 'penguji' ->> pr);
            if p_terapkan then
              delete from sipintas.penguji g where g.ujian_id = v_uid and g.orang_id = v_dosen
                and not exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = g.peran);
              insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_uid, pr, v_dosen) on conflict do nothing;
            end if;
          elsif not exists (select 1 from sipintas.penguji g where g.ujian_id = v_uid and g.peran = pr and g.orang_id = v_dosen) then
            if exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = pr) or v_v2 then
              v_det := v_det || format('konflik %s/%s: penguji berbeda (sheet %s)', u ->> 'tahap', pr, u -> 'penguji' ->> pr);
            else
              v_det := v_det || format('%s: %s → %s', u ->> 'tahap', pr, u -> 'penguji' ->> pr);
              if p_terapkan then
                delete from sipintas.penguji g where g.ujian_id = v_uid and (g.peran = pr or g.orang_id = v_dosen)
                  and not exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = g.peran);
                insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_uid, pr, v_dosen) on conflict do nothing;
              end if;
            end if;
          end if;
        end loop;
        -- nilai
        select count(*) into n_rubrik from sipintas.rubrik r where r.jenis = 'skripsi' and r.tahap = u ->> 'tahap' and r.aktif;
        for pr in select jsonb_object_keys(u -> 'nilai') loop
          select p.* into v_pen from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = pr;
          if v_pen.id is null then
            v_det := v_det || format('%s/%s: nilai baru', u ->> 'tahap', pr);
            if p_terapkan then perform private.sinkron_sheet_nilai(v_uid, pr, u, null); end if;
            continue;
          end if;
          select exists (
            select 1 from sipintas.rubrik r
            left join sipintas.penilaian_item i on i.penilaian_id = v_pen.id and i.rubrik_id = r.id
            where r.jenis = 'skripsi' and r.tahap = u ->> 'tahap' and r.aktif
              and i.skor is distinct from round((u -> 'nilai' -> pr -> 'skor' ->> (r.no - 1))::numeric, 2)) into v_beda;
          if v_beda or not v_pen.dikunci then
            if v_pen.sumber = 'impor_sheet' then
              v_det := v_det || format('%s/%s: nilai diperbarui', u ->> 'tahap', pr);
              if p_terapkan then perform private.sinkron_sheet_nilai(v_uid, pr, u, v_pen.id); end if;
            else
              v_det := v_det || format('konflik %s/%s: nilai di SIPINTAS v2 (%s%s) ≠ sheet', u ->> 'tahap', pr,
                coalesce(v_pen.nilai::text, 'draf'), case when v_pen.dikunci then ', final' else ', draf' end);
            end if;
          end if;
        end loop;
        -- status ujian
        if u ->> 'status' = 'selesai' and v_u.status = 'dijadwalkan' then
          v_det := v_det || format('%s: ujian selesai', u ->> 'tahap');
          if p_terapkan then update sipintas.ujian set status = 'selesai', dikunci = true where id = v_uid; end if;
        end if;
        if u ? 'catatan' and not exists (select 1 from sipintas.catatan_revisi c where c.ujian_id = v_uid) then
          v_det := v_det || format('%s: catatan revisi', u ->> 'tahap');
          if p_terapkan then
            insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran)
            values (v_uid, u -> 'catatan' ->> 'judul', u -> 'catatan' ->> 'metode', u -> 'catatan' ->> 'penulisan', u -> 'catatan' ->> 'saran');
          end if;
        end if;
      end loop;

      if cardinality(v_det) > 0 then
        nim := v_nim; nama := v_nama;
        aksi := case when array_to_string(v_det, ' ') like '%konflik%' then 'konflik' else 'ubah' end;
        rincian := array_to_string(v_det, '; ');
        return next;
      end if;
    exception when others then
      nim := v_nim; nama := v_nama; aksi := 'galat'; rincian := sqlerrm;
      return next;
    end;
  end loop;

  -- skripsi bersumber sheet yang tidak ada lagi di sheet (tidak dihapus)
  for nim, nama in
    select m.nim, o.nama from sipintas.tugas_akhir tt join core.mahasiswa m on m.orang_id = tt.mahasiswa_id join core.orang o on o.id = tt.mahasiswa_id
    where tt.jenis = 'skripsi' and tt.sumber = 'impor_sheet' and not (m.nim = any (v_nims)) order by m.nim
  loop
    aksi := 'hanya_di_sipintas'; rincian := 'Tidak ditemukan di sheet (tidak dihapus)';
    return next;
  end loop;

  if p_terapkan then
    alter table sipintas.penguji enable trigger trg_cek_pembimbing;
  end if;
end $$;

-- Tambah satu ujian lengkap dari sheet (penguji + nilai + catatan)
create or replace function private.sinkron_sheet_ujian_baru(p_ta uuid, u jsonb)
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
    perform private.sinkron_sheet_nilai(v_uid, pr, u, null);
  end loop;
  if u ? 'catatan' then
    insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran)
    values (v_uid, u -> 'catatan' ->> 'judul', u -> 'catatan' ->> 'metode', u -> 'catatan' ->> 'penulisan', u -> 'catatan' ->> 'saran')
    on conflict (ujian_id) do nothing;
  end if;
  return v_uid;
end $$;

-- Simpan/ganti satu penilaian dari sheet (terkunci, sumber impor_sheet)
create or replace function private.sinkron_sheet_nilai(p_ujian uuid, p_peran text, u jsonb, p_pen uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_p uuid := p_pen; v_penilai uuid;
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
  insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor)
  select v_p, r.id, (u -> 'nilai' -> p_peran -> 'skor' ->> (r.no - 1))::numeric
  from sipintas.rubrik r where r.jenis = 'skripsi' and r.tahap = u ->> 'tahap' and r.aktif;
  update sipintas.penilaian set nilai = private.hitung_penilaian(v_p) where id = v_p;
end $$;

revoke execute on function private.sinkron_sheet_skripsi(jsonb, boolean), private.sinkron_sheet_ujian_baru(uuid, jsonb),
  private.sinkron_sheet_nilai(uuid, text, jsonb, uuid) from public, anon, authenticated;
