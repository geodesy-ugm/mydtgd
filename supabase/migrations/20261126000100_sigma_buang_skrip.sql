-- =====================================================================
-- MyDTGD v2.0 — SIGMA · buang skrip analitik sisipan server (26 Nov 2026)
-- Gejala: dari 34 draf HTML di folder "Arsip Draf Lama", imporDrafLama() hanya memasukkan 17 (sisanya "dilewati").
-- Sebab: server web UGM menyisipkan skrip Google Analytics (gtag.js, "GTAG 4 UGM-wide") ke setiap file HTML yang
--        dikirimnya. SIGMA lama mengambil template dari server, sehingga draf sejak ±Mei 2026 ikut memuat <script>,
--        dan gerbang.sigma_impor_draf menolak HTML yang memuat <script>. Hal yang sama bisa menimpa penyusun newsletter
--        baru (template diambil dari server) → simpan_newsletter ditolak "kode yang tidak diizinkan: <script …".
-- Perbaikan: blok <script>…</script> (dan komentar gtag) DIBUANG sebelum diperiksa/disimpan — skrip tidak pernah
--        berjalan di email. Atribut on…= dan tautan javascript: tetap ditolak. Browser (sigma/js/sigma.js) juga
--        membuang skrip dari template yang diambil dari server.
-- Setelah dijalankan: jalankan ulang imporDrafLama() di GAS SIGMA Pengirim — draf yang sudah masuk tidak dobel
--        (drive_file_id unik), 17 draf yang terlewat ikut masuk.
-- Aman dijalankan ulang. Jalankan setelah 20261125001200_sigma_cek_skrip.sql.
-- =====================================================================

-- Buang semua blok <script …>…</script> (tidak peka huruf; tag tanpa penutup → buang sampai akhir) + komentar gtag.
create or replace function private.sg_buang_skrip(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare
  v text := coalesce(p, '');
  l text; i int; j int; k int;
begin
  loop
    l := lower(v);
    i := strpos(l, '<script');
    exit when i = 0;
    j := strpos(substr(l, i), '</script');
    if j = 0 then v := left(v, i - 1); exit; end if;
    j := i + j - 1;                                   -- posisi "</script"
    k := strpos(substr(l, j), '>');
    v := left(v, i - 1) || case when k = 0 then '' else substr(v, j + k) end;
  end loop;
  return regexp_replace(v, '<!--\s*(Global site tag|Google tag)[^>]*-->[ \t]*\n?', '', 'gi');
end $$;
revoke all on function private.sg_buang_skrip(text) from public, anon;

create or replace function sigma.simpan_newsletter(p_id uuid, p jsonb, p_versi timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sg_cek_boleh();
  v_n   sigma.newsletter;
  v_html text := private.sg_buang_skrip(p ->> 'html');   -- skrip analitik sisipan server dibuang, bukan ditolak
  v_cocok text;
begin
  if private.sg_teks(p ->> 'judul', 200) is null then raise exception 'Judul (subjek email) wajib diisi.'; end if;
  if length(v_html) < 50 then raise exception 'Isi newsletter kosong.'; end if;
  if length(v_html) > 300000 then raise exception 'Newsletter terlalu besar (> 300 KB). Kurangi gambar tersisip/teks tempelan.'; end if;
  -- Hanya kode yang benar-benar bisa berjalan: tag <script>, atribut on…= DI DALAM tag, atau tautan javascript:/vbscript:.
  -- (Versi lama juga menolak teks biasa seperti "online = gratis" atau "Kelas JavaScript: dasar".)
  v_cocok := substring(v_html from '(?i)(<script[\s>/][^<]{0,40}|<[a-z][^>]*\son[a-z]+\s*=[^>]{0,30}|(href|src|action|formaction)\s*=\s*["'']?\s*(javascript|vbscript|data:text/html)[^"''>]{0,30})');
  if v_cocok is not null then
    raise exception 'Newsletter memuat kode yang tidak diizinkan: %', left(v_cocok, 80);
  end if;
  if coalesce(p ->> 'template', '') not in ('pengumuman','informasi','survei','undangan','profil','promosi','lama') then
    raise exception 'Template tidak dikenal.';
  end if;
  if p_id is null then
    insert into sigma.newsletter (judul, template, isian, html, personalisasi, dibuat_oleh, diubah_oleh)
    values (private.sg_teks(p ->> 'judul', 200), p ->> 'template', coalesce(p -> 'isian', '{}'), v_html,
            coalesce((p ->> 'personalisasi')::boolean, false), v_me, v_me)
    returning * into v_n;
  else
    select * into v_n from sigma.newsletter where id = p_id for update;
    if not found then raise exception 'Newsletter tidak ditemukan (mungkin sudah dihapus).'; end if;
    if p_versi is not null and v_n.updated_at > p_versi + interval '1 second' then
      raise exception 'Newsletter ini baru saja diubah orang lain. Simpan sebagai salinan atau muat ulang.' using errcode = '40001';
    end if;
    update sigma.newsletter set judul = private.sg_teks(p ->> 'judul', 200), template = p ->> 'template',
      isian = coalesce(p -> 'isian', '{}'), html = v_html, personalisasi = coalesce((p ->> 'personalisasi')::boolean, false), diubah_oleh = v_me
    where id = p_id returning * into v_n;
  end if;
  return jsonb_build_object('id', v_n.id, 'updated_at', v_n.updated_at);
end $$;

create or replace function gerbang.sigma_impor_draf(p_token text, p_daftar jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare x jsonb; v_n int := 0; v_lewat int := 0; v_t text; v_tgl timestamptz; v_html text;
begin
  perform private.sg_cek_token(p_token);
  if p_daftar is null or jsonb_typeof(p_daftar) <> 'array' or jsonb_array_length(p_daftar) > 200 then
    raise exception 'Daftar tidak valid (maks. 200).' using errcode = '22023';
  end if;
  for x in select * from jsonb_array_elements(p_daftar) loop
    v_html := private.sg_buang_skrip(x ->> 'html');
    if coalesce(x ->> 'drive_file_id', '') !~ '^[A-Za-z0-9_-]{10,100}$' or length(v_html) not between 50 and 300000
       or v_html ~* '<script[\s>/]|<[a-z][^>]*\son[a-z]+\s*=|(href|src|action|formaction)\s*=\s*["'']?\s*(javascript|vbscript|data:text/html)' then
      v_lewat := v_lewat + 1; continue;
    end if;
    v_t := coalesce(x -> 'isian' ->> 'templateType', 'lama');
    if v_t not in ('pengumuman','informasi','survei','undangan','profil','promosi') then v_t := 'lama'; end if;
    begin v_tgl := (x ->> 'dibuat')::timestamptz; exception when others then v_tgl := now(); end;
    insert into sigma.newsletter (judul, template, isian, html, personalisasi, sumber, drive_file_id, created_at, updated_at)
    values (coalesce(private.sg_teks(x ->> 'judul', 200), 'Draf lama'), v_t,
            case when jsonb_typeof(x -> 'isian') = 'object' then x -> 'isian' else '{}'::jsonb end,
            -- gambar template dari github.io pribadi → server departemen; tautan Google Form unsubscribe → halaman berhenti SIGMA
            replace(replace(v_html, 'https://calvinwijaya.github.io/sigma/template/', (select g.url_publik from sigma.pengaturan g where g.id) || 'template/'),
                    'http://ugm.id/UnsubscribeGeodesi', '{{TAUTAN_BERHENTI}}'), coalesce((x -> 'isian' ->> 'usePersonalisasi')::boolean, false), 'impor_drive', x ->> 'drive_file_id',
            coalesce(v_tgl, now()), coalesce(v_tgl, now()))
    on conflict (drive_file_id) do nothing;
    if found then v_n := v_n + 1; else v_lewat := v_lewat + 1; end if;
  end loop;
  return jsonb_build_object('diimpor', v_n, 'dilewati', v_lewat);
end $$;

notify pgrst, 'reload schema';
