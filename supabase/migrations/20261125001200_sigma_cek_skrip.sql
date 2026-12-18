-- =====================================================================
-- MyDTGD v2.0 — SIGMA · perbaikan cek skrip newsletter (25 Nov 2026)
-- Gejala: simpan newsletter ditolak "Newsletter memuat skrip yang tidak diizinkan." (HTTP 400) padahal tidak ada skrip.
-- Sebab: pola lama '<script|javascript:|\son[a-z]+\s*=' juga cocok dengan TEKS biasa, mis. "Kuliah online = gratis",
--        "Kelas JavaScript: dasar". Sekarang hanya kode yang bisa berjalan yang ditolak: tag <script>, atribut on…=
--        di dalam tag, atau href/src javascript:/vbscript:/data:text/html — dan pesan galat menyebut potongan yang ditolak.
-- (Browser SIGMA sudah membersihkan isi paragraf dengan daftar putih; cek ini lapis kedua di database.)
-- Aman dijalankan ulang. Jalankan setelah 20261123000100_sigma.sql.
-- =====================================================================

create or replace function sigma.simpan_newsletter(p_id uuid, p jsonb, p_versi timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sg_cek_boleh();
  v_n   sigma.newsletter;
  v_html text := coalesce(p ->> 'html', '');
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

-- Impor draf lama dari Drive: pola yang sama (draf lama boleh menyebut "JavaScript:" sebagai teks).
create or replace function gerbang.sigma_impor_draf(p_token text, p_daftar jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare x jsonb; v_n int := 0; v_lewat int := 0; v_t text; v_tgl timestamptz;
begin
  perform private.sg_cek_token(p_token);
  if p_daftar is null or jsonb_typeof(p_daftar) <> 'array' or jsonb_array_length(p_daftar) > 200 then
    raise exception 'Daftar tidak valid (maks. 200).' using errcode = '22023';
  end if;
  for x in select * from jsonb_array_elements(p_daftar) loop
    if coalesce(x ->> 'drive_file_id', '') !~ '^[A-Za-z0-9_-]{10,100}$' or length(coalesce(x ->> 'html', '')) not between 50 and 300000
       or (x ->> 'html') ~* '<script[\s>/]|<[a-z][^>]*\son[a-z]+\s*=|(href|src|action|formaction)\s*=\s*["'']?\s*(javascript|vbscript|data:text/html)' then
      v_lewat := v_lewat + 1; continue;
    end if;
    v_t := coalesce(x -> 'isian' ->> 'templateType', 'lama');
    if v_t not in ('pengumuman','informasi','survei','undangan','profil','promosi') then v_t := 'lama'; end if;
    begin v_tgl := (x ->> 'dibuat')::timestamptz; exception when others then v_tgl := now(); end;
    insert into sigma.newsletter (judul, template, isian, html, personalisasi, sumber, drive_file_id, created_at, updated_at)
    values (coalesce(private.sg_teks(x ->> 'judul', 200), 'Draf lama'), v_t,
            case when jsonb_typeof(x -> 'isian') = 'object' then x -> 'isian' else '{}'::jsonb end,
            -- gambar template dari github.io pribadi → server departemen; tautan Google Form unsubscribe → halaman berhenti SIGMA
            replace(replace(x ->> 'html', 'https://calvinwijaya.github.io/sigma/template/', (select g.url_publik from sigma.pengaturan g where g.id) || 'template/'),
                    'http://ugm.id/UnsubscribeGeodesi', '{{TAUTAN_BERHENTI}}'), coalesce((x -> 'isian' ->> 'usePersonalisasi')::boolean, false), 'impor_drive', x ->> 'drive_file_id',
            coalesce(v_tgl, now()), coalesce(v_tgl, now()))
    on conflict (drive_file_id) do nothing;
    if found then v_n := v_n + 1; else v_lewat := v_lewat + 1; end if;
  end loop;
  return jsonb_build_object('diimpor', v_n, 'dilewati', v_lewat);
end $$;

notify pgrst, 'reload schema';
