-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS Skripsi: MUSYAWARAH NILAI SEMINAR AKHIR (8 Des 2026)
--
-- Masukan workshop dosen (Calvin, 8 Des 2026):
--   1) Seminar akhir skripsi: tiap penguji mengirim nilai, tetapi nilai BELUM dikunci; selama itu nilai masih
--      bisa diubah dan dikirim ulang. Setelah ketiga nilai masuk, Ketua Tim Penguji (DPS) membuka previu dan
--      MEMBACAKAN PERNYATAAN: nama, NIM, judul, nilai seminar proposal (tanggal, nilai Ketua/P1/P2, rata-rata),
--      nilai seminar akhir (nilai Ketua/P1/P2, rata-rata), nilai akhir & huruf -> "apakah setuju?". Bila semua
--      setuju, Ketua menekan "Semua setuju - kunci nilai" -> ketiga nilai terkunci sekaligus (bukti musyawarah).
--   2) Pernyataan memuat PERINGATAN bila nilai antarpenguji berselisih jauh (bawaan >= 5 poin "perhatian",
--      >= 10 poin "tinggi"), termasuk bila nilai pembimbing (Ketua) jauh di atas rata-rata kedua penguji.
--      Bila ada peringatan, Ketua wajib mencentang "selisih sudah dibahas" sebelum mengunci.
--
-- Isi:
--   * sipintas.aturan_musyawarah (jenis, tahap): aktif + ambang selisih. Aktif: skripsi / akhir.
--   * sipintas.musyawarah_nilai: satu baris per ujian yang disepakati (ringkasan pernyataan, peringatan, siapa).
--   * kirim_nilai: penguji pada tahap bermusyawarah -> nilai "terkirim" (dikirim_at) tetapi dikunci = false.
--     Input admin atas nama penguji tetap langsung terkunci (seperti sebelumnya).
--     "Terkirim" = dikunci, atau nilai lengkap dan dikirim_at >= updated_at (tidak diubah setelah dikirim).
--   * sipintas.musyawarah_ringkasan(ujian): isi pernyataan + peringatan (dihitung server).
--   * sipintas.musyawarah_sepakati(ujian, versi, selisih_dibahas, catatan): Ketua/admin mengunci semua nilai.
--   * Ujian ditutup (admin "Kunci semua nilai"/status selesai, atau tutup otomatis 24 jam): nilai yang sudah
--     terkirim ikut dikunci dan tercatat di musyawarah_nilai (cara = admin/otomatis).
--   * previu_nilai: + tanggal ujian, status terkirim, info musyawarah. v_penguji & v_kartu_ujian: + kolom.
--
-- Pengaturan (superadmin, SQL):
--   update sipintas.aturan_musyawarah set selisih_perhatian = 7.5, selisih_tinggi = 12.5 where jenis = 'skripsi';
--   update sipintas.aturan_musyawarah set aktif = false where jenis = 'skripsi';          -- kembali kunci per penguji
--   insert into sipintas.aturan_musyawarah (jenis, tahap) values ('skripsi','proposal');  -- juga seminar proposal
-- Jalankan SETELAH 20261202000200_tesis_tutup_otomatis.sql. Aman dijalankan ulang. File ASCII murni.
-- =====================================================================

-- ---------------------------------------------------------------- 1. aturan & catatan musyawarah
create table if not exists sipintas.aturan_musyawarah (
  jenis             text not null references sipintas.aturan_jenis(jenis),
  tahap             text not null,
  aktif             boolean not null default true,
  selisih_perhatian numeric(5,2) not null default 5  check (selisih_perhatian > 0),
  selisih_tinggi    numeric(5,2) not null default 10 check (selisih_tinggi > 0),
  diubah_at         timestamptz not null default now(),
  primary key (jenis, tahap),
  check (selisih_tinggi >= selisih_perhatian)
);
comment on table sipintas.aturan_musyawarah is
  'Tahap yang nilainya dikunci lewat musyawarah (pernyataan Ketua Tim Penguji) + ambang peringatan selisih nilai.';
insert into sipintas.aturan_musyawarah (jenis, tahap) values ('skripsi', 'akhir') on conflict (jenis, tahap) do nothing;

alter table sipintas.aturan_musyawarah enable row level security;
drop policy if exists musy_atur_baca on sipintas.aturan_musyawarah;
create policy musy_atur_baca on sipintas.aturan_musyawarah for select to authenticated using (true);
drop policy if exists musy_atur_tulis on sipintas.aturan_musyawarah;
create policy musy_atur_tulis on sipintas.aturan_musyawarah for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));
grant select, insert, update, delete on sipintas.aturan_musyawarah to authenticated;

create table if not exists sipintas.musyawarah_nilai (
  ujian_id         uuid primary key references sipintas.ujian(id) on delete cascade,
  disepakati_at    timestamptz not null default now(),
  disepakati_oleh  uuid references core.orang(id) on delete set null,
  cara             text not null check (cara in ('ketua','admin','otomatis')),
  ringkasan        jsonb not null,                      -- isi pernyataan saat disepakati (nilai, rata-rata, huruf)
  peringatan       jsonb not null default '[]'::jsonb,
  selisih_dibahas  boolean not null default false,
  catatan          text check (char_length(catatan) <= 2000)
);
comment on table sipintas.musyawarah_nilai is 'Bukti musyawarah: pernyataan Ketua Tim Penguji yang disepakati sebelum nilai dikunci.';
alter table sipintas.musyawarah_nilai enable row level security;
drop policy if exists musy_baca on sipintas.musyawarah_nilai;
create policy musy_baca on sipintas.musyawarah_nilai for select to authenticated
  using (ujian_id in (select private.ujian_terlihat()));
revoke all on sipintas.musyawarah_nilai from public, anon, authenticated;
grant select on sipintas.musyawarah_nilai to authenticated;              -- tulis hanya lewat RPC/trigger
drop trigger if exists trg_audit on sipintas.musyawarah_nilai;
create trigger trg_audit after insert or update or delete on sipintas.musyawarah_nilai
  for each row execute function private.catat_audit('ujian_id');

-- ---------------------------------------------------------------- 2. helper
create or replace function private.aturan_musyawarah_ujian(p_ujian uuid)
returns sipintas.aturan_musyawarah language sql stable security definer set search_path = '' as $$
  select a.* from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  join sipintas.aturan_musyawarah a on a.jenis = t.jenis and a.tahap = u.tahap and a.aktif
  where u.id = p_ujian
$$;
create or replace function private.perlu_musyawarah(p_ujian uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select (private.aturan_musyawarah_ujian(p_ujian)).jenis is not null
$$;
-- Nilai terkirim: sudah dikunci, atau lengkap dan tidak diubah sejak dikirim
create or replace function private.penilaian_terkirim(p_dikunci boolean, p_nilai numeric, p_dikirim timestamptz, p_upd timestamptz)
returns boolean language sql immutable set search_path = '' as $$
  select p_nilai is not null and (coalesce(p_dikunci, false) or (p_dikirim is not null and p_dikirim >= p_upd))
$$;
revoke execute on function private.aturan_musyawarah_ujian(uuid), private.perlu_musyawarah(uuid) from public, anon;
grant execute on function private.perlu_musyawarah(uuid), private.penilaian_terkirim(boolean, numeric, timestamptz, timestamptz) to authenticated;

-- ---------------------------------------------------------------- 3. kirim_nilai: tunda kunci pada tahap bermusyawarah
-- Sama dengan versi 20261125000100 + v_tunda (penguji sendiri, tahap bermusyawarah: kirim = terkirim, belum dikunci)
create or replace function sipintas.kirim_nilai(
  p_ujian_id uuid, p_skor jsonb, p_final boolean default true, p_peran text default null, p_catatan jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_saya    uuid := private.orang_saya();
  v_u       record;
  v_peran   text;
  v_penilai uuid;
  v_pen     record;
  v_id      uuid;
  v_nilai   numeric;
  v_salah   text;
  v_rek     text;
  v_n_butir int; v_n_isi int;
  v_tunda   boolean;
begin
  if v_saya is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;

  select u.id, u.tahap, u.status, u.dikunci, t.jenis into v_u
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  where u.id = p_ujian_id
  for update of u;
  if not found then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if v_u.status <> 'dijadwalkan' or v_u.dikunci then
    raise exception 'Ujian sudah ditutup; nilai tidak dapat diubah.' using errcode = '42501';
  end if;

  if p_peran is not null then
    if not private.admin_sipintas(v_u.jenis) then
      raise exception 'Hanya admin SIPINTAS yang dapat menginput atas nama penguji.' using errcode = '42501';
    end if;
    v_peran := p_peran;
    select g.orang_id into v_penilai from sipintas.penguji g where g.ujian_id = p_ujian_id and g.peran = v_peran;
    if v_penilai is null then raise exception 'Penguji untuk peran % belum ditetapkan.', v_peran using errcode = 'P0002'; end if;
  else
    v_penilai := v_saya;
    select g.peran into v_peran from sipintas.penguji g where g.ujian_id = p_ujian_id and g.orang_id = v_saya;
    if v_peran is null then raise exception 'Anda bukan penguji pada ujian ini.' using errcode = '42501'; end if;
  end if;
  v_tunda := p_final and p_peran is null and private.perlu_musyawarah(p_ujian_id);

  select * into v_pen from sipintas.penilaian where ujian_id = p_ujian_id and peran = v_peran for update;
  if found and v_pen.dikunci then
    raise exception 'Nilai untuk peran ini sudah terkunci. Minta admin membuka kunci bila perlu koreksi.' using errcode = '42501';
  end if;

  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;
  if p_final then
    select string_agg(coalesce(r.no::text, s.key), ', ' order by coalesce(r.no, 999), s.key) into v_salah
    from (select key, value from jsonb_each(p_skor)) s
    full join (select no from sipintas.rubrik where jenis = v_u.jenis and tahap = v_u.tahap and aktif) r
      on s.key = r.no::text
    where r.no is null or s.key is null
       or case when jsonb_typeof(s.value) = 'number' then (s.value)::numeric not between 0 and 100 else true end;
    if v_salah is not null then
      raise exception 'Skor belum lengkap atau di luar rentang 0-100 pada butir: %', v_salah using errcode = '22023';
    end if;
  else
    select string_agg(s.key, ', ' order by s.key) into v_salah
    from jsonb_each(p_skor) s
    left join sipintas.rubrik r on r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif and r.no::text = s.key
    where jsonb_typeof(s.value) <> 'null'
      and (r.no is null or jsonb_typeof(s.value) <> 'number' or (s.value)::numeric not between 0 and 100);
    if v_salah is not null then
      raise exception 'Skor di luar rentang 0-100 pada butir: %', v_salah using errcode = '22023';
    end if;
  end if;

  if p_catatan is not null and jsonb_typeof(p_catatan) <> 'object' then
    raise exception 'Format catatan tidak valid.' using errcode = '22023';
  end if;
  v_rek := nullif(btrim(p_catatan ->> 'rekomendasi_hasil'), '');
  if v_rek is not null and not exists (select 1 from sipintas.opsi_hasil o
                                       where o.jenis = v_u.jenis and o.tahap = v_u.tahap and o.kode = v_rek) then
    raise exception 'Rekomendasi hasil "%" tidak berlaku untuk tahap ini.', v_rek using errcode = '22023';
  end if;

  if v_pen.id is null then
    insert into sipintas.penilaian (ujian_id, peran, penilai_id, diisi_oleh, sumber)
    values (p_ujian_id, v_peran, v_penilai, v_saya, case when p_peran is null then 'sipintas' else 'admin' end)
    returning id into v_id;
  else
    v_id := v_pen.id;
    delete from sipintas.penilaian_item where penilaian_id = v_id;
  end if;

  insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor)
  select v_id, r.id, (p_skor ->> r.no::text)::numeric
  from sipintas.rubrik r where r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif
    and jsonb_typeof(p_skor -> r.no::text) = 'number';

  select count(*) into v_n_butir from sipintas.rubrik r where r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif;
  select count(*) into v_n_isi from sipintas.penilaian_item i where i.penilaian_id = v_id and i.skor is not null;
  v_nilai := case when v_n_isi = v_n_butir and v_n_butir > 0 then private.hitung_penilaian(v_id) end;
  update sipintas.penilaian
     set nilai = v_nilai, dikunci = p_final and not v_tunda, diisi_oleh = v_saya,
         sumber = case when p_peran is null then 'sipintas' else 'admin' end,
         dikirim_at = case when p_final then now() else dikirim_at end,
         komentar          = case when p_catatan ? 'komentar'          then nullif(btrim(p_catatan ->> 'komentar'), '')          else komentar end,
         saran             = case when p_catatan ? 'saran'             then nullif(btrim(p_catatan ->> 'saran'), '')             else saran end,
         alasan_penolakan  = case when p_catatan ? 'alasan_penolakan'  then nullif(btrim(p_catatan ->> 'alasan_penolakan'), '')  else alasan_penolakan end,
         rekomendasi_hasil = case when p_catatan ? 'rekomendasi_hasil' then v_rek else rekomendasi_hasil end
   where id = v_id;

  return jsonb_build_object('penilaian_id', v_id, 'peran', v_peran, 'nilai', v_nilai, 'final', p_final and not v_tunda,
                            'menunggu_musyawarah', v_tunda,
                            'butir_terisi', v_n_isi, 'butir_total', v_n_butir, 'disimpan_at', now());
end $$;

-- ---------------------------------------------------------------- 4. isi pernyataan (dihitung server)
-- angka gaya Indonesia untuk teks peringatan (80,50)
create or replace function private.angka_id(p numeric)
returns text language sql immutable set search_path = '' as $$
  select replace(to_char(round(p, 2), 'FM9990.00'), '.', ',')
$$;
-- Untuk ujian bermusyawarah (mis. seminar akhir skripsi): data mahasiswa, tahap sebelumnya (proposal) dari
-- percobaan terakhir, tahap ini, nilai akhir & huruf, peringatan selisih, dan 'versi' (sidik nilai) agar
-- kunci ditolak bila ada nilai yang berubah setelah pernyataan dibuka.
create or replace function private.musyawarah_isi(p_ujian uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  u record; a sipintas.aturan_musyawarah; v_tahap jsonb := '[]'::jsonb; v_per jsonb := '[]'::jsonb;
  tp record; v_u record; v_na numeric; v_lengkap boolean; v_nilai jsonb; v_vals numeric[]; v_k numeric; v_p numeric;
  v_sum numeric; v_w numeric; v_nta numeric; v_ok_semua boolean := true; v_ini_lengkap boolean := false; v_versi text := '';
  v_s numeric; x record; y record;
begin
  select u0.id, u0.tahap, u0.tanggal, u0.status, u0.dikunci, u0.tugas_akhir_id, t.jenis, o.nama, m.nim,
         coalesce(t.judul_akhir, t.judul_proposal) as judul
    into u
  from sipintas.ujian u0 join sipintas.tugas_akhir t on t.id = u0.tugas_akhir_id
  join core.orang o on o.id = t.mahasiswa_id left join core.mahasiswa m on m.orang_id = t.mahasiswa_id
  where u0.id = p_ujian;
  if u.id is null then return null; end if;
  select * into a from sipintas.aturan_musyawarah where jenis = u.jenis and tahap = u.tahap;
  if a.jenis is null then a.selisih_perhatian := 5; a.selisih_tinggi := 10; end if;

  -- tahap yang dihitung: semua tahap ber-bobot jenis ini sampai tahap ujian ini (urut tahap_jenis)
  for tp in
    select bt.tahap, bt.bobot, coalesce(tj.label, bt.tahap) as label, coalesce(tj.urutan, 0) as urutan
    from sipintas.bobot_tahap bt left join sipintas.tahap_jenis tj on tj.jenis = bt.jenis and tj.tahap = bt.tahap
    where bt.jenis = u.jenis
      and coalesce(tj.urutan, 0) <= coalesce((select tj2.urutan from sipintas.tahap_jenis tj2 where tj2.jenis = u.jenis and tj2.tahap = u.tahap), 999)
    order by coalesce(tj.urutan, 0)
  loop
    if tp.tahap = u.tahap then
      select u2.id, u2.tanggal, u2.percobaan into v_u from sipintas.ujian u2 where u2.id = u.id;
    else
      select u2.id, u2.tanggal, u2.percobaan into v_u from sipintas.ujian u2
      where u2.tugas_akhir_id = u.tugas_akhir_id and u2.tahap = tp.tahap and u2.status <> 'dibatalkan'
      order by u2.percobaan desc limit 1;
    end if;
    v_nilai := '[]'::jsonb; v_sum := 0; v_w := 0; v_lengkap := v_u.id is not null; v_vals := '{}'; v_k := null;
    for x in
      select bp.peran, bp.bobot, regexp_replace(coalesce(pt.label, bp.peran), '\s*\(Pembimbing[^)]*\)', '') as label, coalesce(pt.urutan, 0) as urutan,
             p.nilai, p.dikunci, p.dikirim_at, p.updated_at,
             private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at) as terkirim,
             coalesce(d.nama_gelar, o.nama) as nama
      from sipintas.bobot_peran bp
      left join sipintas.peran_tahap pt on pt.jenis = bp.jenis and pt.tahap = bp.tahap and pt.peran = bp.peran
      left join sipintas.penilaian p on p.ujian_id = v_u.id and p.peran = bp.peran
      left join sipintas.penguji g on g.ujian_id = v_u.id and g.peran = bp.peran
      left join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = g.orang_id
      where bp.jenis = u.jenis and bp.tahap = tp.tahap
      order by coalesce(pt.urutan, 0), bp.peran
    loop
      v_nilai := v_nilai || jsonb_build_object('peran', x.peran, 'label', x.label, 'penguji', x.nama,
        'nilai', case when x.terkirim then round(x.nilai, 2) end, 'terkirim', coalesce(x.terkirim, false),
        'dikunci', coalesce(x.dikunci, false), 'ada', x.nilai is not null or x.dikirim_at is not null);
      if coalesce(x.terkirim, false) then
        v_sum := v_sum + x.bobot * x.nilai; v_w := v_w + x.bobot; v_vals := v_vals || x.nilai;
        if x.peran = 'ketua' then v_k := x.nilai; end if;
        v_versi := v_versi || tp.tahap || ':' || x.peran || '=' || round(x.nilai, 2)::text || ';';
      else
        v_lengkap := false;
        v_versi := v_versi || tp.tahap || ':' || x.peran || '=-;';
      end if;
    end loop;
    v_na := case when v_lengkap and v_w > 0 then round(v_sum / v_w, 4) end;
    if tp.tahap = u.tahap then v_ini_lengkap := v_lengkap; end if;
    if v_na is null then v_ok_semua := false; end if;

    -- peringatan selisih (semua pasangan penguji pada tahap ini) + pembimbing vs rata-rata penguji
    for x in select n ->> 'peran' as peran, n ->> 'label' as label, (n ->> 'nilai')::numeric as nilai
             from jsonb_array_elements(v_nilai) n where n ->> 'nilai' is not null loop
      for y in select n ->> 'peran' as peran, n ->> 'label' as label, (n ->> 'nilai')::numeric as nilai
               from jsonb_array_elements(v_nilai) n where n ->> 'nilai' is not null loop
        if x.peran < y.peran then
          v_s := abs(x.nilai - y.nilai);
          if v_s >= a.selisih_perhatian then
            v_per := v_per || jsonb_build_object('tahap', tp.tahap, 'jenis', 'selisih',
              'tingkat', case when v_s >= a.selisih_tinggi then 'tinggi' else 'perhatian' end, 'selisih', round(v_s, 2),
              'teks', format('%s: selisih nilai %s (%s) dan %s (%s) = %s poin.', tp.label, x.label, private.angka_id(x.nilai),
                             y.label, private.angka_id(y.nilai), private.angka_id(v_s)));
          end if;
        end if;
      end loop;
    end loop;
    select avg((n ->> 'nilai')::numeric) into v_p from jsonb_array_elements(v_nilai) n
      where n ->> 'peran' <> 'ketua' and n ->> 'nilai' is not null;
    if v_k is not null and v_p is not null and v_k - v_p >= a.selisih_perhatian then
      v_per := v_per || jsonb_build_object('tahap', tp.tahap, 'jenis', 'pembimbing',
        'tingkat', case when v_k - v_p >= a.selisih_tinggi then 'tinggi' else 'perhatian' end, 'selisih', round(v_k - v_p, 2),
        'teks', format('%s: nilai Ketua Sidang/pembimbing (%s) lebih tinggi %s poin dari rata-rata penguji (%s).', tp.label,
                       private.angka_id(v_k), private.angka_id(v_k - v_p), private.angka_id(v_p)));
    end if;

    v_tahap := v_tahap || jsonb_build_object('tahap', tp.tahap, 'label', tp.label, 'bobot', tp.bobot, 'ini', tp.tahap = u.tahap,
      'ujian_id', v_u.id, 'tanggal', v_u.tanggal, 'percobaan', v_u.percobaan, 'nilai', v_nilai, 'lengkap', v_lengkap,
      'na', case when v_na is not null then round(v_na, 2) end, 'na_raw', v_na);
  end loop;

  if v_ok_semua and jsonb_array_length(v_tahap) > 0 then
    select round(sum((e ->> 'bobot')::numeric * (e ->> 'na_raw')::numeric) / sum((e ->> 'bobot')::numeric), 2) into v_nta
    from jsonb_array_elements(v_tahap) e;
  end if;
  if v_ini_lengkap and not v_ok_semua then
    v_per := v_per || jsonb_build_object('tahap', null, 'jenis', 'tidak_lengkap', 'tingkat', 'tinggi', 'selisih', null,
      'teks', 'Nilai tahap sebelumnya belum lengkap, sehingga nilai akhir dan huruf belum dapat ditetapkan.');
  end if;

  return jsonb_build_object(
    'ujian_id', u.id, 'jenis', u.jenis, 'tahap', u.tahap, 'nama', u.nama, 'nim', u.nim, 'judul', u.judul,
    'tanggal', u.tanggal, 'tahapan', v_tahap, 'lengkap', v_ini_lengkap,
    'nilai_akhir', v_nta, 'huruf', case when v_nta is not null then sipintas.huruf(v_nta, u.jenis) end,
    'peringatan', v_per, 'ambang', jsonb_build_object('perhatian', a.selisih_perhatian, 'tinggi', a.selisih_tinggi),
    'versi', md5(v_versi),
    'ujian_terbuka', u.status = 'dijadwalkan' and not u.dikunci,
    'musyawarah', (select jsonb_build_object('disepakati_at', mn.disepakati_at, 'cara', mn.cara, 'selisih_dibahas', mn.selisih_dibahas,
                     'oleh', coalesce(d.nama_gelar, o.nama), 'catatan', mn.catatan, 'ringkasan', mn.ringkasan)
                   from sipintas.musyawarah_nilai mn left join core.orang o on o.id = mn.disepakati_oleh
                   left join core.dosen d on d.orang_id = mn.disepakati_oleh where mn.ujian_id = u.id));
end $$;
revoke execute on function private.musyawarah_isi(uuid) from public, anon, authenticated;

create or replace function sipintas.musyawarah_ringkasan(p_ujian_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_jenis text; v jsonb;
begin
  select t.jenis into v_jenis from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id;
  if v_jenis is null then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.orang_saya() is null or not (private.pantau_sipintas(v_jenis)
       or exists (select 1 from sipintas.penguji g where g.ujian_id = p_ujian_id and g.orang_id = private.orang_saya())) then
    raise exception 'Pernyataan musyawarah hanya untuk penguji ujian ini, admin, atau pemantau.' using errcode = '42501';
  end if;
  v := private.musyawarah_isi(p_ujian_id);
  return v || jsonb_build_object('perlu_musyawarah', private.perlu_musyawarah(p_ujian_id),
    'boleh_sepakati', private.peran_saya_di_ujian(p_ujian_id) = 'ketua' or private.admin_sipintas(v_jenis));
end $$;

-- ---------------------------------------------------------------- 5. Ketua menyepakati -> semua nilai dikunci
create or replace function sipintas.musyawarah_sepakati(p_ujian_id uuid, p_versi text, p_selisih_dibahas boolean default false,
                                                        p_catatan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_u record; v jsonb; v_cara text; n int;
begin
  select u.id, u.status, u.dikunci, t.jenis into v_u
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id for update of u;
  if not found then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.peran_saya_di_ujian(p_ujian_id) = 'ketua' then v_cara := 'ketua';
  elsif private.admin_sipintas(v_u.jenis) then v_cara := 'admin';
  else raise exception 'Hanya Ketua Tim Penguji (atau admin) yang dapat mengunci nilai hasil musyawarah.' using errcode = '42501';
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
  values (p_ujian_id, now(), private.orang_saya(), v_cara, v - 'peringatan' - 'musyawarah', v -> 'peringatan',
          coalesce(p_selisih_dibahas, false), nullif(btrim(coalesce(p_catatan, '')), ''))
  on conflict (ujian_id) do update set disepakati_at = excluded.disepakati_at, disepakati_oleh = excluded.disepakati_oleh,
    cara = excluded.cara, ringkasan = excluded.ringkasan, peringatan = excluded.peringatan,
    selisih_dibahas = excluded.selisih_dibahas, catatan = excluded.catatan;
  return jsonb_build_object('dikunci', n, 'disepakati_at', now(), 'nilai_akhir', v -> 'nilai_akhir', 'huruf', v ->> 'huruf');
end $$;

-- ---------------------------------------------------------------- 6. ujian ditutup -> nilai terkirim ikut dikunci
create or replace function private.ujian_tutup_kunci_terkirim()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v jsonb;
begin
  if (new.dikunci and not old.dikunci) or (new.status = 'selesai' and old.status is distinct from 'selesai') then
    if private.perlu_musyawarah(new.id)
       and exists (select 1 from sipintas.penilaian p where p.ujian_id = new.id and not p.dikunci
                   and private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at)) then
      v := private.musyawarah_isi(new.id);
      update sipintas.penilaian p set dikunci = true
       where p.ujian_id = new.id and not p.dikunci and private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at);
      insert into sipintas.musyawarah_nilai (ujian_id, disepakati_at, disepakati_oleh, cara, ringkasan, peringatan, catatan)
      values (new.id, now(), private.orang_saya(),
              case when new.ditutup_otomatis_at is not null and old.ditutup_otomatis_at is null then 'otomatis' else 'admin' end,
              v - 'peringatan' - 'musyawarah', coalesce(v -> 'peringatan', '[]'::jsonb),
              'Dikunci saat ujian ditutup, tanpa pernyataan Ketua di sistem.')
      on conflict (ujian_id) do nothing;
    end if;
  end if;
  return new;
end $$;
revoke execute on function private.ujian_tutup_kunci_terkirim() from public, anon, authenticated;
drop trigger if exists trg_tutup_kunci_terkirim on sipintas.ujian;
create trigger trg_tutup_kunci_terkirim after update of dikunci, status on sipintas.ujian
  for each row execute function private.ujian_tutup_kunci_terkirim();

-- tutup otomatis 24 jam: pada tahap bermusyawarah, nilai "terkirim" dihitung siap (sama dengan versi tesis + itu)
create or replace function private.ujian_siap_tutup(p_jenis text default null)
returns table (ujian_id uuid, tugas_akhir_id uuid, jenis text, tahap text, final_at timestamptz,
               tutup_at timestamptz, ba_terisi boolean, wajib_ba boolean)
language sql stable security definer set search_path = '' as $$
  select u.id, u.tugas_akhir_id, t.jenis, u.tahap, f.final_at, f.final_at + c.jeda,
         u.hasil is not null
           or f.n_v1 = f.n_final
           or not exists (select 1 from sipintas.opsi_hasil o where o.jenis = t.jenis and o.tahap = u.tahap),
         c.wajib_ba
  from sipintas.ujian u
  join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  join sipintas.tutup_otomatis c on c.jenis = t.jenis and c.aktif
  left join sipintas.aturan_musyawarah am on am.jenis = t.jenis and am.tahap = u.tahap and am.aktif
  cross join lateral (
    select count(*) as n_wajib from sipintas.peran_tahap pt
    where pt.jenis = t.jenis and pt.tahap = u.tahap and pt.wajib) w
  cross join lateral (
    select count(*) as n_final, count(*) filter (where p.sumber = 'impor_sheet') as n_v1,
           coalesce(max(p.dikirim_at), max(p.updated_at)) as final_at
    from sipintas.penilaian p
    join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = p.peran and pt.wajib
    where p.ujian_id = u.id
      and (p.dikunci or (am.jenis is not null and p.nilai is not null and p.dikirim_at is not null and p.dikirim_at >= p.updated_at))) f
  where u.status = 'dijadwalkan' and not u.dikunci
    and (p_jenis is null or t.jenis = p_jenis)
    and w.n_wajib > 0 and f.n_final = w.n_wajib
$$;
revoke execute on function private.ujian_siap_tutup(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- 7. previu_nilai: + tanggal, terkirim, musyawarah
create or replace function sipintas.previu_nilai(p_ujian_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
      select distinct on (u.tahap) u.id, u.tahap, u.percobaan, u.status, u.dikunci, u.tanggal
      from sipintas.ujian u where u.tugas_akhir_id = v_ta and u.status <> 'dibatalkan'
      order by u.tahap, u.percobaan desc)
    select jsonb_build_object('jenis', v_jenis, 'ujian', coalesce(jsonb_agg(jsonb_build_object(
      'ujian_id', a.id, 'tahap', a.tahap, 'percobaan', a.percobaan, 'status', a.status, 'dikunci', a.dikunci, 'tanggal', a.tanggal,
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
end $$;

-- ---------------------------------------------------------------- 8. view: + terkirim / musyawarah (kolom baru di akhir)
create or replace view sipintas.v_penguji with (security_invoker = true) as
select g.ujian_id, g.peran, g.orang_id, o.nama,
       coalesce(d.nama_gelar, private.gelar_tamu(g.orang_id), o.nama) as nama_gelar, d.kode_dosen, o.email,
       p.id as penilaian_id, p.nilai, p.dikunci, p.dikirim_at, p.sumber, p.catatan,
       pt.label as label_peran, pt.urutan as urutan_peran, pt.penulis_ba,
       private.is_tamu(g.orang_id) as tamu, private.instansi_tamu(g.orang_id) as instansi,
       p.komentar, p.saran, p.alasan_penolakan, p.rekomendasi_hasil,
       coalesce(private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at), false) as terkirim
from sipintas.penguji g
join core.orang o on o.id = g.orang_id
join sipintas.ujian u on u.id = g.ujian_id
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
left join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = g.peran
left join core.dosen d on d.orang_id = g.orang_id
left join sipintas.penilaian p on p.ujian_id = g.ujian_id and p.peran = g.peran;

create or replace view sipintas.v_kartu_ujian with (security_invoker = true) as
select u.id as ujian_id, u.tahap, u.percobaan, u.tanggal, u.jam_mulai, u.ruang, u.status as status_ujian, u.dikunci,
       t.id as tugas_akhir_id, t.jenis, t.status as status_ta,
       o.nama, m.nim,
       case when u.tahap = 'publikasi' and t.jenis = 'disertasi'
              then coalesce((select p.judul from sipintas.publikasi p where p.tugas_akhir_id = t.id and p.ke = u.ke),
                            coalesce(t.judul_akhir, t.judul_proposal))
            when u.tahap in ('proposal','komprehensif') then t.judul_proposal
            else coalesce(t.judul_akhir, t.judul_proposal) end as judul,
       case when u.tahap in ('proposal','komprehensif') then t.link_proposal
            when u.tahap = 'publikasi' then (select p.link_naskah from sipintas.publikasi p
                                             where p.tugas_akhir_id = t.id and p.ke = u.ke)
            else t.link_naskah end as link_naskah,
       (select string_agg(coalesce(d.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama), '; ' order by pb.urutan)
          from sipintas.pembimbing pb join core.orang po on po.id = pb.orang_id
          left join core.dosen d on d.orang_id = pb.orang_id
         where pb.tugas_akhir_id = t.id) as pembimbing,
       private.peran_saya_di_ujian(u.id) as peran_saya,
       (select p.dikunci from sipintas.penilaian p
         where p.ujian_id = u.id and p.peran = private.peran_saya_di_ujian(u.id)) as penilaian_saya_final,
       (select count(*) from sipintas.penilaian p where p.ujian_id = u.id and p.dikunci) as jumlah_final,
       u.ke,
       tj.label as label_tahap,
       tj.urutan as urutan_tahap,
       (select pt.label from sipintas.peran_tahap pt
         where pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = private.peran_saya_di_ujian(u.id)) as label_peran_saya,
       private.penulis_ba_saya(u.id) as penulis_ba_saya,
       (select count(*) from sipintas.penguji g where g.ujian_id = u.id) as jumlah_penguji,
       (select private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at) from sipintas.penilaian p
         where p.ujian_id = u.id and p.peran = private.peran_saya_di_ujian(u.id)) as penilaian_saya_terkirim,
       (select count(*) from sipintas.penilaian p where p.ujian_id = u.id
           and private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at)) as jumlah_terkirim,
       (select mn.disepakati_at from sipintas.musyawarah_nilai mn where mn.ujian_id = u.id) as disepakati_at
from sipintas.ujian u
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o     on o.id = t.mahasiswa_id
left join sipintas.tahap_jenis tj on tj.jenis = t.jenis and tj.tahap = u.tahap;

-- ---------------------------------------------------------------- 9. hak eksekusi
revoke execute on function sipintas.musyawarah_ringkasan(uuid), sipintas.musyawarah_sepakati(uuid, text, boolean, text) from public, anon;
grant execute on function sipintas.musyawarah_ringkasan(uuid), sipintas.musyawarah_sepakati(uuid, text, boolean, text),
  sipintas.kirim_nilai(uuid, jsonb, boolean, text, jsonb), sipintas.previu_nilai(uuid) to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
