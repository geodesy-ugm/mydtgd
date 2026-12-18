-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS Tesis: Magister by Research (MBR) (18 Des 2026)
--
-- Arahan Kaprodi S2: mahasiswa MBR punya DUA naskah publikasi; rubrik kedua naskah sama.
--   Reguler : Seminar Proposal - Naskah Publikasi - Seminar Tesis (3 komponen, tidak berubah)
--   MBR     : Seminar Proposal - Naskah Publikasi 1 - Naskah Publikasi 2 - Seminar Tesis (4 komponen)
-- Keputusan Calvin (18 Des):
--   * Nilai Akhir MBR = (2 x Proposal + 5 x Seminar Tesis + 1 x rata-rata(Publikasi 1, Publikasi 2)) / 8
--     (porsi publikasi tetap 1/8 seperti Reguler; nilai akhir baru ada bila kedua naskah lengkap).
--   * Naskah Publikasi 1 & 2 dibuat otomatis saat Seminar Tesis dijadwalkan (jadwal & tim ikut Seminar
--     Tesis), tetapi admin boleh mengubah jadwal/penilai masing-masing. Perubahan Seminar Tesis hanya
--     diteruskan ke naskah yang nilainya masih sama dengan Seminar Tesis (belum diubah terpisah).
--   * Program diisi admin (Admin Tesis -> Data tesis -> Program), bawaan Reguler; data lama = Reguler.
-- Isi: kolom tugas_akhir.program; private.tesis_mbr(); trigger pembuat & penyinkron naskah publikasi;
-- trigger ganti program; v_rekap (+program, nilai_publikasi1/2); v_ta & v_kartu_ujian (+program, ...);
-- previu_nilai per naskah; ringkasan_nilai; simpan_publikasi (naskah ke-2 untuk MBR).
-- Jalankan setelah semua migrasi sebelumnya. Aman dijalankan ulang. Murni ASCII.
-- =====================================================================

-- 1. program studi tesis
alter table sipintas.tugas_akhir add column if not exists program text not null default 'reguler';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'tugas_akhir_program_check') then
    alter table sipintas.tugas_akhir add constraint tugas_akhir_program_check
      check (program in ('reguler', 'mbr') and (program = 'reguler' or jenis = 'tesis'));
  end if;
end $$;
comment on column sipintas.tugas_akhir.program is
  'Tesis: reguler (1 naskah publikasi) atau mbr = Magister by Research (2 naskah publikasi; NA memakai rata-rata keduanya).';

create or replace function private.tesis_mbr(p_ta uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select t.jenis = 'tesis' and t.program = 'mbr' from sipintas.tugas_akhir t where t.id = p_ta), false)
$$;
revoke execute on function private.tesis_mbr(uuid) from public, anon;
grant execute on function private.tesis_mbr(uuid) to authenticated;

-- 2. pembuat ujian naskah publikasi: Reguler ke-1; MBR ke-1 dan ke-2
create or replace function private.tesis_buat_publikasi()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_ak uuid; v_ke smallint; v_n smallint;
begin
  if private.jenis_ta(new.tugas_akhir_id) <> 'tesis' then return new; end if;
  if new.tahap = 'akhir' then
    v_n := case when private.tesis_mbr(new.tugas_akhir_id) then 2 else 1 end;
    for v_ke in 1 .. v_n loop
      if not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = new.tugas_akhir_id
                     and u.tahap = 'publikasi' and u.ke = v_ke and u.status <> 'dibatalkan') then
        insert into sipintas.ujian (tugas_akhir_id, tahap, ke, percobaan, tanggal, jam_mulai, jam_selesai, ruang)
        select new.tugas_akhir_id, 'publikasi', v_ke, coalesce(max(u.percobaan), 0) + 1,
               new.tanggal, new.jam_mulai, new.jam_selesai, new.ruang
        from sipintas.ujian u where u.tugas_akhir_id = new.tugas_akhir_id and u.tahap = 'publikasi' and u.ke = v_ke;
      end if;
    end loop;
  elsif new.tahap = 'publikasi' then
    -- tim penilai naskah = tim seminar tesis (bisa diubah admin sesudahnya)
    select u.id into v_ak from sipintas.ujian u
     where u.tugas_akhir_id = new.tugas_akhir_id and u.tahap = 'akhir' and u.status <> 'dibatalkan'
     order by u.percobaan desc limit 1;
    if v_ak is not null then
      insert into sipintas.penguji (ujian_id, peran, orang_id)
      select new.id, g.peran, g.orang_id from sipintas.penguji g where g.ujian_id = v_ak
      on conflict (ujian_id, peran) do nothing;
    end if;
  end if;
  return new;
end $$;

-- 3. jadwal seminar tesis berubah -> teruskan ke naskah publikasi yang masih mengikuti (per kolom)
create or replace function private.tesis_sinkron_jadwal()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.tahap <> 'akhir' or private.jenis_ta(new.tugas_akhir_id) <> 'tesis' then return new; end if;
  update sipintas.ujian p
     set tanggal     = case when p.tanggal     is not distinct from old.tanggal     then new.tanggal     else p.tanggal end,
         jam_mulai   = case when p.jam_mulai   is not distinct from old.jam_mulai   then new.jam_mulai   else p.jam_mulai end,
         jam_selesai = case when p.jam_selesai is not distinct from old.jam_selesai then new.jam_selesai else p.jam_selesai end,
         ruang       = case when p.ruang       is not distinct from old.ruang       then new.ruang       else p.ruang end
   where p.tugas_akhir_id = new.tugas_akhir_id and p.tahap = 'publikasi'
     and p.status = 'dijadwalkan' and not p.dikunci
     and (p.tanggal is not distinct from old.tanggal or p.jam_mulai is not distinct from old.jam_mulai
          or p.jam_selesai is not distinct from old.jam_selesai or p.ruang is not distinct from old.ruang);
  return new;
end $$;

-- 4. tim seminar tesis berubah -> teruskan ke naskah publikasi yang slotnya masih sama (belum diubah terpisah)
create or replace function private.tesis_sinkron_panel()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_ujian uuid := coalesce(new.ujian_id, old.ujian_id); v_ta uuid; v_tahap text; v_pub uuid; v_ikut boolean;
begin
  select u.tugas_akhir_id, u.tahap into v_ta, v_tahap from sipintas.ujian u where u.id = v_ujian;
  if v_tahap is distinct from 'akhir' or private.jenis_ta(v_ta) <> 'tesis' then return null; end if;
  for v_pub in
    select u.id from sipintas.ujian u
    where u.tugas_akhir_id = v_ta and u.tahap = 'publikasi' and u.status = 'dijadwalkan' and not u.dikunci
  loop
    if tg_op in ('DELETE', 'UPDATE') then
      v_ikut := exists (select 1 from sipintas.penguji g where g.ujian_id = v_pub and g.peran = old.peran and g.orang_id = old.orang_id);
      if tg_op = 'DELETE' then
        if v_ikut then delete from sipintas.penguji where ujian_id = v_pub and peran = old.peran and orang_id = old.orang_id; end if;
        continue;
      end if;
      -- slot naskah ini sudah diubah admin (berbeda dari tim lama) -> biarkan
      if not v_ikut and exists (select 1 from sipintas.penguji g where g.ujian_id = v_pub and g.peran = new.peran) then continue; end if;
      if v_ikut and old.peran <> new.peran then
        delete from sipintas.penguji where ujian_id = v_pub and peran = old.peran and orang_id = old.orang_id;
      end if;
    else
      if exists (select 1 from sipintas.penguji g where g.ujian_id = v_pub and g.peran = new.peran and g.orang_id <> new.orang_id) then
        continue;
      end if;
    end if;
    -- jangan menimpa penilai yang sudah mengisi nilai di naskah ini
    if exists (select 1 from sipintas.penilaian p where p.ujian_id = v_pub and p.peran = new.peran) then continue; end if;
    delete from sipintas.penguji g where g.ujian_id = v_pub and g.orang_id = new.orang_id and g.peran <> new.peran
      and not exists (select 1 from sipintas.penilaian p where p.ujian_id = v_pub and p.peran = g.peran);
    insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_pub, new.peran, new.orang_id)
    on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
  end loop;
  return null;
exception when unique_violation then
  return null;   -- orang yang sama sudah memegang peran lain yang dinilai di naskah itu; biarkan admin mengatur
end $$;

-- 5. ganti program: Reguler -> MBR membuat Naskah Publikasi 2 (bila seminar tesis sudah dijadwalkan);
--    MBR -> Reguler menghapus Naskah Publikasi 2 yang belum dinilai (ditolak bila sudah ada nilai).
create or replace function private.tesis_ganti_program()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_ak sipintas.ujian%rowtype;
begin
  if new.jenis <> 'tesis' or new.program is not distinct from old.program then return null; end if;
  if new.program = 'mbr' then
    select u.* into v_ak from sipintas.ujian u
     where u.tugas_akhir_id = new.id and u.tahap = 'akhir' and u.status <> 'dibatalkan' order by u.percobaan desc limit 1;
    if v_ak.id is not null and not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = new.id
                                           and u.tahap = 'publikasi' and u.ke = 2 and u.status <> 'dibatalkan') then
      insert into sipintas.ujian (tugas_akhir_id, tahap, ke, percobaan, tanggal, jam_mulai, jam_selesai, ruang)
      select new.id, 'publikasi', 2, coalesce(max(u.percobaan), 0) + 1, v_ak.tanggal, v_ak.jam_mulai, v_ak.jam_selesai, v_ak.ruang
      from sipintas.ujian u where u.tugas_akhir_id = new.id and u.tahap = 'publikasi' and u.ke = 2;
    end if;
  else
    if exists (select 1 from sipintas.penilaian p join sipintas.ujian u on u.id = p.ujian_id
               where u.tugas_akhir_id = new.id and u.tahap = 'publikasi' and u.ke = 2) then
      raise exception 'Naskah Publikasi 2 sudah dinilai; program tidak dapat diubah ke Reguler.' using errcode = '23514';
    end if;
    delete from sipintas.ujian u where u.tugas_akhir_id = new.id and u.tahap = 'publikasi' and u.ke = 2;
  end if;
  return null;
end $$;
drop trigger if exists trg_ganti_program on sipintas.tugas_akhir;
create trigger trg_ganti_program after update of program on sipintas.tugas_akhir
  for each row execute function private.tesis_ganti_program();

-- 6. rekap: nilai per naskah (percobaan terbaru per ke); tesis MBR memakai rata-rata naskah 1 & 2
create or replace view sipintas.v_rekap with (security_invoker = true) as
 WITH per_ke AS (
         SELECT DISTINCT ON (v.tugas_akhir_id, v.tahap, v.ke) v.tugas_akhir_id, v.tahap, v.ke, v.nilai_ujian
           FROM sipintas.v_nilai_ujian v
          ORDER BY v.tugas_akhir_id, v.tahap, v.ke, v.percobaan DESC
        ), pub AS (
         SELECT k.tugas_akhir_id,
            max(k.nilai_ujian) FILTER (WHERE k.ke = 1) AS n1,
            max(k.nilai_ujian) FILTER (WHERE k.ke = 2) AS n2
           FROM per_ke k
          WHERE k.tahap = 'publikasi'::text
          GROUP BY k.tugas_akhir_id
        ), tahap_ta AS (
         SELECT t_1.id, bt.tahap, bt.bobot,
                CASE
                    WHEN bt.tahap = 'publikasi'::text AND t_1.program = 'mbr'::text THEN
                    CASE WHEN p.n1 IS NOT NULL AND p.n2 IS NOT NULL THEN (p.n1 + p.n2) / 2::numeric ELSE NULL::numeric END
                    WHEN bt.tahap = 'publikasi'::text THEN p.n1
                    ELSE k.nilai_ujian
                END AS nilai
           FROM sipintas.tugas_akhir t_1
             JOIN sipintas.bobot_tahap bt ON bt.jenis = t_1.jenis
             LEFT JOIN per_ke k ON k.tugas_akhir_id = t_1.id AND k.tahap = bt.tahap AND k.ke = 1
             LEFT JOIN pub p ON p.tugas_akhir_id = t_1.id
        ), na AS (
         SELECT x.id,
                CASE
                    WHEN count(*) FILTER (WHERE x.nilai IS NULL) = 0 THEN round(sum(x.bobot * x.nilai) / sum(x.bobot), 2)
                    ELSE NULL::numeric
                END AS nilai_ta
           FROM tahap_ta x
          GROUP BY x.id
        )
 SELECT t.id AS tugas_akhir_id,
    t.jenis,
    t.status,
    t.mahasiswa_id,
    m.nim,
    o.nama,
    t.judul_proposal,
    t.judul_akhir,
    pr.nilai_ujian AS nilai_proposal,
    ak.nilai_ujian AS nilai_akhir,
    na.nilai_ta,
    sipintas.huruf(na.nilai_ta, t.jenis) AS huruf,
        CASE
            WHEN t.program = 'mbr'::text THEN
            CASE WHEN pub.n1 IS NOT NULL AND pub.n2 IS NOT NULL THEN (pub.n1 + pub.n2) / 2::numeric ELSE NULL::numeric END
            ELSE pub.n1
        END AS nilai_publikasi,
    t.program,
    pub.n1 AS nilai_publikasi1,
    pub.n2 AS nilai_publikasi2
   FROM sipintas.tugas_akhir t
     JOIN core.mahasiswa m ON m.orang_id = t.mahasiswa_id
     JOIN core.orang o ON o.id = t.mahasiswa_id
     LEFT JOIN na ON na.id = t.id
     LEFT JOIN per_ke pr ON pr.tugas_akhir_id = t.id AND pr.tahap = 'proposal'::text AND pr.ke = 1
     LEFT JOIN per_ke ak ON ak.tugas_akhir_id = t.id AND ak.tahap = 'akhir'::text AND ak.ke = 1
     LEFT JOIN pub ON pub.tugas_akhir_id = t.id;
grant select on sipintas.v_rekap to authenticated;

-- 7. v_ta: + program, ujian naskah publikasi ke-2
create or replace view sipintas.v_ta with (security_invoker = true) as
SELECT t.id,
    t.jenis,
    t.status,
    t.judul_proposal,
    t.judul_akhir,
    t.link_proposal,
    t.link_naskah,
    t.catatan_admin,
    t.sumber,
    t.created_at,
    t.updated_at,
    t.mahasiswa_id,
    m.nim,
    o.nama,
    o.email,
    m.angkatan,
    pb.orang_id AS pembimbing_id,
    COALESCE(pd.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama) AS pembimbing,
    pd.kode_dosen AS pembimbing_kode,
    pr.id AS proposal_id,
    pr.tanggal AS proposal_tanggal,
    pr.status AS proposal_status,
    pr.dikunci AS proposal_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = pr.id AND x.dikunci) AS proposal_final,
    ak.id AS akhir_id,
    ak.tanggal AS akhir_tanggal,
    ak.status AS akhir_status,
    ak.dikunci AS akhir_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = ak.id AND x.dikunci) AS akhir_final,
    pu.id AS publikasi_id,
    pu.status AS publikasi_status,
    pu.dikunci AS publikasi_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = pu.id AND x.dikunci) AS publikasi_final,
    pub.jenis_publikasi,
    pub.status_publikasi,
    pub.nama_venue,
    pub.link_naskah AS link_publikasi,
    pb2.orang_id AS pembimbing2_id,
    COALESCE(pd2.nama_gelar, private.gelar_tamu(pb2.orang_id), po2.nama) AS pembimbing2,
    pb3.orang_id AS pembimbing3_id,
    COALESCE(pd3.nama_gelar, private.gelar_tamu(pb3.orang_id), po3.nama) AS pembimbing3,
    m.jenjang,
    t.tanggal_mulai,
    t.tanggal_selesai,
    t.program,
    pu2.id AS publikasi2_id,
    pu2.status AS publikasi2_status,
    pu2.dikunci AS publikasi2_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = pu2.id AND x.dikunci) AS publikasi2_final
   FROM sipintas.tugas_akhir t
     JOIN core.mahasiswa m ON m.orang_id = t.mahasiswa_id
     JOIN core.orang o ON o.id = t.mahasiswa_id
     LEFT JOIN sipintas.pembimbing pb ON pb.tugas_akhir_id = t.id AND pb.urutan = 1
     LEFT JOIN core.orang po ON po.id = pb.orang_id
     LEFT JOIN core.dosen pd ON pd.orang_id = pb.orang_id
     LEFT JOIN sipintas.pembimbing pb2 ON pb2.tugas_akhir_id = t.id AND pb2.urutan = 2
     LEFT JOIN core.orang po2 ON po2.id = pb2.orang_id
     LEFT JOIN core.dosen pd2 ON pd2.orang_id = pb2.orang_id
     LEFT JOIN sipintas.pembimbing pb3 ON pb3.tugas_akhir_id = t.id AND pb3.urutan = 3
     LEFT JOIN core.orang po3 ON po3.id = pb3.orang_id
     LEFT JOIN core.dosen pd3 ON pd3.orang_id = pb3.orang_id
     LEFT JOIN sipintas.publikasi pub ON pub.tugas_akhir_id = t.id AND pub.ke = 1
     LEFT JOIN LATERAL ( SELECT u.id,
            u.tugas_akhir_id,
            u.tahap,
            u.percobaan,
            u.tanggal,
            u.jam_mulai,
            u.jam_selesai,
            u.ruang,
            u.hasil,
            u.status,
            u.dikunci,
            u.created_at,
            u.updated_at,
            u.ke,
            u.hasil_teks,
            u.catatan_ba
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'proposal'::text AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) pr ON true
     LEFT JOIN LATERAL ( SELECT u.id,
            u.tugas_akhir_id,
            u.tahap,
            u.percobaan,
            u.tanggal,
            u.jam_mulai,
            u.jam_selesai,
            u.ruang,
            u.hasil,
            u.status,
            u.dikunci,
            u.created_at,
            u.updated_at,
            u.ke,
            u.hasil_teks,
            u.catatan_ba
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'akhir'::text AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) ak ON true
     LEFT JOIN LATERAL ( SELECT u.id,
            u.tugas_akhir_id,
            u.tahap,
            u.percobaan,
            u.tanggal,
            u.jam_mulai,
            u.jam_selesai,
            u.ruang,
            u.hasil,
            u.status,
            u.dikunci,
            u.created_at,
            u.updated_at,
            u.ke,
            u.hasil_teks,
            u.catatan_ba
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'publikasi'::text AND u.ke = 1 AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) pu ON true
     LEFT JOIN LATERAL ( SELECT u.id, u.status, u.dikunci
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'publikasi'::text AND u.ke = 2 AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) pu2 ON true;

-- 8. v_kartu_ujian: + program (label "Naskah Publikasi 1/2")
create or replace view sipintas.v_kartu_ujian with (security_invoker = true) as
SELECT u.id AS ujian_id,
    u.tahap,
    u.percobaan,
    u.tanggal,
    u.jam_mulai,
    u.ruang,
    u.status AS status_ujian,
    u.dikunci,
    t.id AS tugas_akhir_id,
    t.jenis,
    t.status AS status_ta,
    o.nama,
    m.nim,
        CASE
            WHEN u.tahap = 'publikasi'::text AND t.jenis = 'disertasi'::text THEN COALESCE(( SELECT p.judul
               FROM sipintas.publikasi p
              WHERE p.tugas_akhir_id = t.id AND p.ke = u.ke), COALESCE(t.judul_akhir, t.judul_proposal))
            WHEN u.tahap = ANY (ARRAY['proposal'::text, 'komprehensif'::text]) THEN t.judul_proposal
            ELSE COALESCE(t.judul_akhir, t.judul_proposal)
        END AS judul,
        CASE
            WHEN u.tahap = ANY (ARRAY['proposal'::text, 'komprehensif'::text]) THEN t.link_proposal
            WHEN u.tahap = 'publikasi'::text THEN ( SELECT p.link_naskah
               FROM sipintas.publikasi p
              WHERE p.tugas_akhir_id = t.id AND p.ke = u.ke)
            ELSE t.link_naskah
        END AS link_naskah,
    ( SELECT string_agg(COALESCE(d.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama), '; '::text ORDER BY pb.urutan) AS string_agg
           FROM sipintas.pembimbing pb
             JOIN core.orang po ON po.id = pb.orang_id
             LEFT JOIN core.dosen d ON d.orang_id = pb.orang_id
          WHERE pb.tugas_akhir_id = t.id) AS pembimbing,
    private.peran_saya_di_ujian(u.id) AS peran_saya,
    ( SELECT p.dikunci
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND p.peran = private.peran_saya_di_ujian(u.id)) AS penilaian_saya_final,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND p.dikunci) AS jumlah_final,
    u.ke,
    tj.label AS label_tahap,
    tj.urutan AS urutan_tahap,
    ( SELECT pt.label
           FROM sipintas.peran_tahap pt
          WHERE pt.jenis = t.jenis AND pt.tahap = u.tahap AND pt.peran = private.peran_saya_di_ujian(u.id)) AS label_peran_saya,
    private.penulis_ba_saya(u.id) AS penulis_ba_saya,
    ( SELECT count(*) AS count
           FROM sipintas.penguji g
          WHERE g.ujian_id = u.id) AS jumlah_penguji,
    ( SELECT private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at) AS penilaian_terkirim
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND p.peran = private.peran_saya_di_ujian(u.id)) AS penilaian_saya_terkirim,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at)) AS jumlah_terkirim,
    ( SELECT mn.disepakati_at
           FROM sipintas.musyawarah_nilai mn
          WHERE mn.ujian_id = u.id) AS disepakati_at,
    t.program
   FROM sipintas.ujian u
     JOIN sipintas.tugas_akhir t ON t.id = u.tugas_akhir_id
     JOIN core.mahasiswa m ON m.orang_id = t.mahasiswa_id
     JOIN core.orang o ON o.id = t.mahasiswa_id
     LEFT JOIN sipintas.tahap_jenis tj ON tj.jenis = t.jenis AND tj.tahap = u.tahap;

-- 9. previu_nilai: per tahap DAN per naskah (ke) + program
CREATE OR REPLACE FUNCTION sipintas.previu_nilai(p_ujian_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_saya uuid := private.orang_saya();
  v_ta uuid; v_jenis text;
begin
  select u.tugas_akhir_id, t.jenis into v_ta, v_jenis
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id;
  if v_ta is null then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if v_saya is null or not (private.pantau_sipintas(v_jenis)
       or exists (select 1 from sipintas.penguji g where g.ujian_id = p_ujian_id and g.orang_id = v_saya)) then
    raise exception 'Previu nilai hanya untuk penguji ujian ini, admin, atau pemantau.' using errcode = '42501';
  end if;
  return (
    with akhir as (
      select distinct on (u.tahap, u.ke) u.id, u.tahap, u.ke, u.percobaan, u.status, u.dikunci, u.tanggal
      from sipintas.ujian u where u.tugas_akhir_id = v_ta and u.status <> 'dibatalkan'
      order by u.tahap, u.ke, u.percobaan desc)
    select jsonb_build_object('jenis', v_jenis, 'program', (select t.program from sipintas.tugas_akhir t where t.id = v_ta),
      'ujian', coalesce(jsonb_agg(jsonb_build_object(
      'ujian_id', a.id, 'tahap', a.tahap, 'ke', a.ke, 'percobaan', a.percobaan, 'status', a.status, 'dikunci', a.dikunci, 'tanggal', a.tanggal,
      'perlu_musyawarah', private.perlu_musyawarah(a.id),
      'musyawarah', (select jsonb_build_object('disepakati_at', mn.disepakati_at, 'cara', mn.cara)
                     from sipintas.musyawarah_nilai mn where mn.ujian_id = a.id),
      'nilai', (select coalesce(jsonb_agg(jsonb_build_object('peran', g.peran, 'nilai', p.nilai, 'dikunci', coalesce(p.dikunci, false),
                                                             'ada', p.id is not null, 'saya', g.orang_id = v_saya,
                                                             'terkirim', coalesce(private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at), false),
                                                             'dikirim_at', p.dikirim_at)), '[]'::jsonb)
                from sipintas.penguji g left join sipintas.penilaian p on p.ujian_id = g.ujian_id and p.peran = g.peran
                where g.ujian_id = a.id))), '[]'::jsonb))
    from akhir a);
end $function$;

-- 10. ringkasan_nilai: + program, nilai publikasi 1 & 2
CREATE OR REPLACE FUNCTION sipintas.ringkasan_nilai(p_tugas_akhir_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  if private.jenis_ta(p_tugas_akhir_id) = 'disertasi' then
    select * into r from sipintas.v_rekap_disertasi v where v.tugas_akhir_id = p_tugas_akhir_id;
    return jsonb_build_object(
      'nilai_komprehensif', r.nilai_komprehensif, 'huruf_komprehensif', r.huruf_komprehensif,
      'nilai_seminar1',     r.nilai_seminar1,     'huruf_seminar1',     r.huruf_seminar1,
      'nilai_seminar2',     r.nilai_seminar2,     'huruf_seminar2',     r.huruf_seminar2,
      'nilai_kelayakan',    r.nilai_kelayakan,    'huruf_kelayakan',    r.huruf_kelayakan,
      'nilai_publikasi',    r.nilai_publikasi,    'huruf_publikasi',    r.huruf_publikasi,
      'nilai_tertutup',     r.nilai_tertutup,     'huruf_tertutup',     r.huruf_tertutup,
      'nilai_naskah_akhir', r.nilai_naskah_akhir, 'huruf_naskah_akhir', r.huruf_naskah_akhir,
      'nilai_kinerja',      r.nilai_kinerja,      'huruf_kinerja',      r.huruf_kinerja,
      'jumlah_publikasi',   r.jumlah_publikasi);
  end if;

  select v.nilai_proposal, v.nilai_akhir, v.nilai_publikasi, v.nilai_ta, v.huruf,
         v.program, v.nilai_publikasi1, v.nilai_publikasi2 into r
  from sipintas.v_rekap v where v.tugas_akhir_id = p_tugas_akhir_id;
  return jsonb_build_object(
    'nilai_proposal',  round(r.nilai_proposal, 2),
    'nilai_akhir',     round(r.nilai_akhir, 2),
    'nilai_publikasi', round(r.nilai_publikasi, 2),
    'nilai_ta',        r.nilai_ta,
    'huruf',           r.huruf,
    'program',         r.program,
    'nilai_publikasi1', round(r.nilai_publikasi1, 2),
    'nilai_publikasi2', round(r.nilai_publikasi2, 2));
end $function$;

-- 11. simpan_publikasi: tesis MBR boleh naskah ke-2
CREATE OR REPLACE FUNCTION sipintas.simpan_publikasi(p_tugas_akhir_id uuid, p_jenis text, p_status text, p_nama_venue text, p_link_naskah text DEFAULT NULL::text, p_link_bukti text DEFAULT NULL::text, p_ke smallint DEFAULT 1, p_judul text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_saya  uuid := private.orang_saya();
  v_jenis text := private.jenis_ta(p_tugas_akhir_id);
begin
  if v_saya is null then raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501'; end if;
  if coalesce(p_ke, 1) not between 1 and 3 or (coalesce(p_ke, 1) > 1 and v_jenis <> 'disertasi'
       and not (v_jenis = 'tesis' and p_ke = 2 and private.tesis_mbr(p_tugas_akhir_id))) then
    raise exception 'Nomor publikasi tidak valid.' using errcode = '22023';
  end if;
  if not (private.admin_sipintas(v_jenis)
          or exists (select 1 from sipintas.penguji g
                     where g.ujian_id = private.ujian_publikasi_aktif(p_tugas_akhir_id, coalesce(p_ke, 1)::smallint)
                       and g.orang_id = v_saya)) then
    raise exception 'Hanya admin atau penilai naskah publikasi (sebelum dikunci) yang dapat mengubah data publikasi.'
      using errcode = '42501';
  end if;
  if nullif(p_jenis, '') is not null and not exists (
       select 1 from sipintas.skor_tempat_publikasi s where s.jenis_ta = v_jenis and s.jenis_publikasi = p_jenis) then
    raise exception 'Jenis publikasi "%" tidak berlaku untuk %.', p_jenis, v_jenis using errcode = '22023';
  end if;
  insert into sipintas.publikasi (tugas_akhir_id, ke, judul, jenis_publikasi, status_publikasi, nama_venue,
                                  link_naskah, link_bukti, diubah_oleh)
  values (p_tugas_akhir_id, coalesce(p_ke, 1), nullif(btrim(p_judul), ''), nullif(p_jenis, ''), nullif(p_status, ''),
          nullif(btrim(p_nama_venue), ''), nullif(btrim(p_link_naskah), ''), nullif(btrim(p_link_bukti), ''), v_saya)
  on conflict (tugas_akhir_id, ke) do update
    set jenis_publikasi = excluded.jenis_publikasi, status_publikasi = excluded.status_publikasi,
        nama_venue  = excluded.nama_venue,
        judul       = coalesce(excluded.judul, sipintas.publikasi.judul),
        link_naskah = coalesce(excluded.link_naskah, sipintas.publikasi.link_naskah),
        link_bukti  = coalesce(excluded.link_bukti,  sipintas.publikasi.link_bukti),
        diubah_oleh = excluded.diubah_oleh;
end $function$;

grant select on sipintas.v_ta, sipintas.v_kartu_ujian to authenticated;
