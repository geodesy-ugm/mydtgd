#!/usr/bin/env python3
"""
Penyamaan SEKALI JALAN spreadsheet "Autentifikasi MyDTGD" → Supabase core (26 Nov 2026), sebelum GAS MyDTGD Auth dimatikan.

Masukan : ekspor spreadsheet berformat
            ## Sheet name: Dosen
            email,nama,...            (CSV per tab: Dosen, Tendik, Mahasiswa, THL, Tamu, Aplikasi, Akses)
Keluaran: supabase/_impor_lokal/21_penyamaan_autentifikasi.sql   (BERISI DATA PRIBADI — jangan di-commit, hapus setelah dijalankan)

Aturan (keputusan Calvin 26 Nov 2026):
  * Dosen/Tendik/THL/Mahasiswa di sheet → ditambahkan bila belum ada; isian profil yang berbeda diperbarui (sheet = sumber).
  * Mahasiswa yang ADA di database (punya email, login aktif) tetapi TIDAK ADA lagi di tab Mahasiswa → login dinonaktifkan
    (sama dengan perilaku GAS sekarang: mereka sudah tidak bisa masuk portal). Status & datanya tidak diubah; luluskan
    lewat halaman Pengguna & Akses bila memang sudah lulus. Pengecualian: yang juga dosen/tendik/THL/tamu/punya akses khusus.
  * THL & Tamu yang hanya ada di database (mis. THL SIGMA, penguji eksternal SIPINTAS) TIDAK disentuh.
  * Tab Akses: baris aplikasi tertentu ditambahkan bila belum ada di core.akses (baris database yang sudah ada dipertahankan
    karena lebih rinci: level pemantau, cakupan modul). Superadmin "*" hanya untuk email yang dikonfirmasi (KONFIRMASI_SUPER).
  * Pejabat = baris aplikasi "eksekutif" + Sekprodi S1 (cecep.pratama@, dari baris superadmin-nya) + Kaprodi S3 (purnamabs@).
  * Tab Aplikasi TIDAK ditimpa (core.aplikasi sudah memuat keputusan per aplikasi, mis. AKURASI untuk semua dosen); bedanya dilaporkan.
Semua perubahan tercatat di core.audit_log atas nama superadmin AKTOR.
"""
import csv, io, json, re, sys
from pathlib import Path

AKTOR = "calvin.wijaya@mail.ugm.ac.id"
KONFIRMASI_SUPER = {"calvin.wijaya@mail.ugm.ac.id", "cecep.pratama@ugm.ac.id"}
PEJABAT_TAMBAHAN = [
    ("cecep.pratama@ugm.ac.id", "Sekretaris Program Studi S1"),
    ("purnamabs@ugm.ac.id", "Ketua Program Studi S3"),
]


def baca(path):
    raw = Path(path).read_text(encoding="utf-8-sig")
    parts = re.split(r"^## Sheet name: (.+)$", raw, flags=re.M)
    tabs = {}
    for i in range(1, len(parts), 2):
        teks = parts[i + 1].strip()
        tabs[parts[i].strip()] = [
            {k.strip().lower(): (v or "").strip() for k, v in r.items() if k}
            for r in csv.DictReader(io.StringIO(teks))
        ] if teks else []
    return tabs


def q(v):
    """Literal SQL aman (dollar-quote tidak dipakai agar mudah dibaca)."""
    if v is None or v == "":
        return "null"
    return "'" + str(v).replace("'", "''") + "'"


def jq(obj):
    return q(json.dumps(obj, ensure_ascii=False))


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "Autentifikasi_MyDTGD.txt"
    out = Path(sys.argv[2] if len(sys.argv) > 2 else Path(__file__).resolve().parents[1] / "_impor_lokal" / "21_penyamaan_autentifikasi.sql")
    t = baca(src)
    for wajib in ("Dosen", "Tendik", "Mahasiswa", "Akses"):
        if wajib not in t:
            sys.exit(f"Tab {wajib} tidak ditemukan di {src}")

    dosen = [r for r in t["Dosen"] if r.get("email")]
    tendik = [r for r in t["Tendik"] if r.get("email")]
    thl = [r for r in t.get("THL", []) if r.get("email")]
    mhs = [r for r in t["Mahasiswa"] if r.get("email")]
    akses = [r for r in t["Akses"] if r.get("email")]
    apl = [r for r in t.get("Aplikasi", []) if r.get("id")]

    mhs_json = [{"email": r["email"].lower(), "nim": r.get("nim", ""), "nama": r.get("nama", ""), "angkatan": r.get("angkatan", ""),
                 "jenjang": r.get("jenjang", ""), "status": r.get("status", "") or "Aktif"} for r in mhs]
    super_rows, app_rows, eks_rows = [], [], []
    for r in akses:
        app = r.get("aplikasi", "").strip().lower()
        lvl = r.get("level", "").strip().lower()
        if app in ("*", "semua", "all") and lvl == "superadmin":
            super_rows.append(r)
        elif app == "eksekutif":
            eks_rows.append((r["email"].lower(), r.get("peran_khusus", ""), r.get("berlaku_sampai", "")))
        elif app:
            app_rows.append(r)
    eks = {e: (j, b) for e, j, b in eks_rows}
    for e, j in PEJABAT_TAMBAHAN:
        eks.setdefault(e, (j, ""))

    # ---------- data sebagai JSON (disisipkan ke SATU blok DO → atomik & tidak bergantung pada sesi/transaksi editor)
    J = lambda rows, keys: [{k: (r.get(k) or "").strip() for k in keys} | {"email": r["email"].strip().lower()} for r in rows]
    d_json = J(dosen, ["nama", "nama_gelar", "kode_dosen", "nip", "kbk", "lab", "prodi_homebase", "status"])
    for r in d_json:
        r["kode_dosen"] = r["kode_dosen"].upper(); r["status"] = r["status"] or "Aktif"
    t_json = J(tendik, ["nama", "nip", "jabatan", "status"])
    h_json = J(thl, ["nama", "no_hp", "unit", "periode_kontrak", "status"])
    for r in t_json + h_json:
        r["status"] = r["status"] or "Aktif"
    akses_json = [{"email": r["email"].strip().lower(), "aplikasi": r["aplikasi"].strip().lower(), "level": r["level"].strip().lower(),
                   "peran_khusus": (r.get("peran_khusus") or "").strip(),
                   "berlaku_sampai": r.get("berlaku_sampai") if re.fullmatch(r"\d{4}-\d{2}-\d{2}", r.get("berlaku_sampai") or "") else ""}
                  for r in app_rows]
    super_json = [{"email": r["email"].strip().lower(), "peran_khusus": (r.get("peran_khusus") or "").strip(),
                   "konfirmasi": r["email"].strip().lower() in KONFIRMASI_SUPER} for r in super_rows]
    eks_json = [{"email": e, "jabatan": j, "berlaku_sampai": b if re.fullmatch(r"\d{4}-\d{2}-\d{2}", b or "") else ""} for e, (j, b) in eks.items()]
    apl_json = [{"id": r["id"].strip().lower(), "dasar": [j for j in ("dosen", "tendik", "mahasiswa", "thl", "tamu")
                 if (r.get(j) or "").strip().lower() in ("pengguna", "admin")]} for r in apl]

    def dq(obj):
        """Literal jsonb dengan dollar-quote ber-tag (aman untuk tanda kutip di nama/gelar)."""
        teks = json.dumps(obj, ensure_ascii=False)
        assert "$dat$" not in teks
        return "$dat$" + teks + "$dat$::jsonb"

    L = []
    w = L.append
    w("-- =====================================================================")
    w("-- 21 · PENYAMAAN spreadsheet Autentifikasi MyDTGD → core (dibuat otomatis oleh tools/bangun_penyamaan_autentifikasi.py)")
    w("-- BERISI DATA PRIBADI. Jalankan SEKALI di SQL Editor SETELAH migrasi 20261126000200_pengguna_akses.sql, lalu HAPUS berkas ini.")
    w("-- Seluruh penyamaan ada dalam SATU blok DO: berhasil semua atau tidak ada yang berubah sama sekali.")
    w("-- Aman dijalankan ulang (hasil kedua: hampir semua 'sama'). Hasil akhir = tabel laporan (private.penyamaan_laporan).")
    w(f"-- Sumber: {Path(src).name} · Dosen {len(dosen)} · Tendik {len(tendik)} · THL {len(thl)} · Mahasiswa {len(mhs)} · Akses {len(akses)}")
    w("-- =====================================================================")
    w("create table if not exists private.penyamaan_laporan (urut bigint generated always as identity, waktu timestamptz not null default now(),")
    w("  bagian text, email text, keterangan text);")
    w("revoke all on private.penyamaan_laporan from public, anon, authenticated;")
    w("")
    w("do $penyamaan$")
    w("declare")
    w(f"  v_aktor   text  := {q(AKTOR)};")
    w(f"  v_dosen   jsonb := {dq(d_json)};")
    w(f"  v_tendik  jsonb := {dq(t_json)};")
    w(f"  v_thl     jsonb := {dq(h_json)};")
    w(f"  v_mhs     jsonb := {dq(mhs_json)};")
    w(f"  v_akses   jsonb := {dq(akses_json)};")
    w(f"  v_super   jsonb := {dq(super_json)};")
    w(f"  v_pejabat jsonb := {dq(eks_json)};")
    w(f"  v_apl     jsonb := {dq(apl_json)};")
    w("""  r record; v_id uuid; v_beda text[]; v_lvl text; v_hasil jsonb; v_tgl date;
begin
  truncate private.penyamaan_laporan;
  -- semua perubahan tercatat di core.audit_log atas nama superadmin ini
  perform set_config('request.jwt.claims', json_build_object('email', v_aktor, 'role', 'authenticated')::text, true);
  if not private.is_superadmin() then
    raise exception 'Akun aktor % bukan superadmin aktif di core.akses.', v_aktor;
  end if;

  -- ---------- Dosen
  for r in select * from jsonb_to_recordset(v_dosen) as t(email text, nama text, nama_gelar text, kode_dosen text, nip text, kbk text,
                                                          lab text, prodi_homebase text, status text) loop
    r.nama_gelar := nullif(r.nama_gelar, ''); r.kode_dosen := nullif(r.kode_dosen, ''); r.nip := nullif(r.nip, '');
    r.kbk := nullif(r.kbk, ''); r.lab := nullif(r.lab, ''); r.prodi_homebase := nullif(r.prodi_homebase, '');
    select id into v_id from core.orang where email = r.email;
    if v_id is null then
      insert into core.orang (email, nama) values (r.email, r.nama) returning id into v_id;
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Dosen baru', r.email, r.nama);
    end if;
    select array_remove(array[
      case when o.nama is distinct from r.nama then 'nama' end,
      case when d.orang_id is null then 'profil dosen' end,
      case when d.nama_gelar is distinct from r.nama_gelar then 'nama_gelar' end,
      case when d.kode_dosen is distinct from r.kode_dosen then 'kode_dosen' end,
      case when d.nip is distinct from r.nip then 'nip' end,
      case when d.kbk is distinct from r.kbk then 'kbk' end,
      case when d.lab is distinct from r.lab then 'lab' end,
      case when d.prodi_homebase is distinct from r.prodi_homebase then 'prodi_homebase' end,
      case when d.status is distinct from r.status then 'status' end], null)
      into v_beda
    from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = v_id;
    if cardinality(v_beda) > 0 then
      update core.orang set nama = r.nama where id = v_id and nama is distinct from r.nama;
      insert into core.dosen (orang_id, kode_dosen, nama_gelar, nip, kbk, lab, prodi_homebase, status)
      values (v_id, r.kode_dosen, r.nama_gelar, r.nip, r.kbk, r.lab, r.prodi_homebase, r.status)
      on conflict (orang_id) do update set kode_dosen = excluded.kode_dosen, nama_gelar = excluded.nama_gelar, nip = excluded.nip,
        kbk = excluded.kbk, lab = excluded.lab, prodi_homebase = excluded.prodi_homebase, status = excluded.status;
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Dosen diperbarui', r.email, array_to_string(v_beda, ', '));
    end if;
  end loop;

  -- ---------- Tendik
  for r in select * from jsonb_to_recordset(v_tendik) as t(email text, nama text, nip text, jabatan text, status text) loop
    r.nip := nullif(r.nip, ''); r.jabatan := nullif(r.jabatan, '');
    select id into v_id from core.orang where email = r.email;
    if v_id is null then
      insert into core.orang (email, nama) values (r.email, r.nama) returning id into v_id;
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Tendik baru', r.email, r.nama);
    end if;
    select array_remove(array[
      case when o.nama is distinct from r.nama then 'nama' end,
      case when t.orang_id is null then 'profil tendik' end,
      case when t.nip is distinct from r.nip then 'nip' end,
      case when t.jabatan is distinct from r.jabatan then 'jabatan' end,
      case when t.status is distinct from r.status then 'status' end], null)
      into v_beda
    from core.orang o left join core.tendik t on t.orang_id = o.id where o.id = v_id;
    if cardinality(v_beda) > 0 then
      update core.orang set nama = r.nama where id = v_id and nama is distinct from r.nama;
      insert into core.tendik (orang_id, nip, jabatan, status) values (v_id, r.nip, r.jabatan, r.status)
      on conflict (orang_id) do update set nip = excluded.nip, jabatan = excluded.jabatan, status = excluded.status;
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Tendik diperbarui', r.email, array_to_string(v_beda, ', '));
    end if;
  end loop;

  -- ---------- THL (hanya yang ada di sheet; THL lain di database tidak disentuh)
  for r in select * from jsonb_to_recordset(v_thl) as t(email text, nama text, no_hp text, unit text, periode_kontrak text, status text) loop
    select id into v_id from core.orang where email = r.email;
    if v_id is null then
      insert into core.orang (email, nama) values (r.email, r.nama) returning id into v_id;
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('THL baru', r.email, r.nama);
    end if;
    insert into core.thl (orang_id, no_hp, unit, periode_kontrak, status)
    values (v_id, nullif(r.no_hp, ''), nullif(r.unit, ''), nullif(r.periode_kontrak, ''), r.status)
    on conflict (orang_id) do update set no_hp = excluded.no_hp, unit = excluded.unit, periode_kontrak = excluded.periode_kontrak, status = excluded.status
    where (core.thl.no_hp, core.thl.unit, core.thl.periode_kontrak, core.thl.status)
          is distinct from (excluded.no_hp, excluded.unit, excluded.periode_kontrak, excluded.status);
  end loop;

  -- ---------- Mahasiswa (aturan sama dengan Impor CSV di halaman Pengguna & Akses)
  v_hasil := core.pa_impor_mahasiswa(v_mhs, true);
  insert into private.penyamaan_laporan (bagian, email, keterangan)
  select case x ->> 'hasil' when 'baru' then 'Mahasiswa baru' when 'ubah' then 'Mahasiswa diperbarui' else 'Mahasiswa DITOLAK (perbaiki di halaman)' end,
         x ->> 'email',
         coalesce(x ->> 'alasan', (select string_agg(p, '; ') from jsonb_array_elements_text(x -> 'perubahan') p), '') || ' · ' || coalesce(x ->> 'nim', '')
  from jsonb_array_elements(v_hasil -> 'baris') x where x ->> 'hasil' in ('baru','ubah','tolak');
  insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Mahasiswa (ringkasan impor)', null, (v_hasil -> 'ringkasan')::text);

  -- Mahasiswa yang tidak ada lagi di sheet → login dinonaktifkan (status & data tetap; luluskan di halaman bila sudah lulus)
  for r in
    select o.id, o.email, m.nim, m.angkatan, private.pa_alasan_tetap_login(o.id) as tetap
    from core.mahasiswa m join core.orang o on o.id = m.orang_id
    where o.email is not null and o.aktif and m.status in ('Aktif','')
      and not exists (select 1 from jsonb_array_elements(v_mhs) s where lower(s ->> 'email') = o.email)
    order by m.angkatan nulls first, m.nim
  loop
    if r.tetap is null then
      update core.orang set aktif = false,
             catatan = left(concat_ws(' · ', nullif(catatan, ''), 'Login dinonaktifkan 26 Nov 2026: tidak ada lagi di tab Mahasiswa spreadsheet Autentifikasi'), 1000)
      where id = r.id;
    end if;
    insert into private.penyamaan_laporan (bagian, email, keterangan)
    values (case when r.tetap is null then 'Mahasiswa tidak ada di sheet → login nonaktif'
                 else 'Mahasiswa tidak ada di sheet → login TETAP (' || r.tetap || ')' end,
            r.email, r.nim || ' · angkatan ' || coalesce(r.angkatan::text, '—'));
  end loop;

  -- ---------- Akses aplikasi (tab Akses; baris database yang sudah ada dipertahankan karena lebih rinci)
  for r in select * from jsonb_to_recordset(v_akses) as t(email text, aplikasi text, level text, peran_khusus text, berlaku_sampai text) loop
    if r.level not in ('pengguna','pemantau','admin','cabut') then
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Akses DILEWATI', r.email, 'level tidak dikenal: ' || r.level || ' (' || r.aplikasi || ')');
      continue;
    end if;
    select id into v_id from core.orang where email = r.email;
    if v_id is null then
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Akses DILEWATI', r.email, 'email belum terdaftar (' || r.aplikasi || ')');
      continue;
    end if;
    if not exists (select 1 from core.aplikasi where id = r.aplikasi) then
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Akses DILEWATI', r.email, 'aplikasi tidak dikenal: ' || r.aplikasi);
      continue;
    end if;
    v_lvl := null;
    select level into v_lvl from core.akses where orang_id = v_id and aplikasi_id = r.aplikasi;
    if v_lvl is null then
      perform core.pa_simpan_akses(v_id, r.aplikasi, r.level, null, nullif(r.peran_khusus, ''), nullif(r.berlaku_sampai, '')::date,
                                   'Dari tab Akses spreadsheet (penyamaan 26 Nov 2026)');
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Akses ditambahkan', r.email, r.aplikasi || ': ' || r.level);
    elsif v_lvl <> r.level then
      insert into private.penyamaan_laporan (bagian, email, keterangan)
      values ('Akses beda (database dipertahankan)', r.email, r.aplikasi || ': sheet ' || r.level || ', database ' || v_lvl);
    end if;
  end loop;

  -- ---------- Superadmin (hanya yang dikonfirmasi)
  for r in select * from jsonb_to_recordset(v_super) as t(email text, peran_khusus text, konfirmasi boolean) loop
    if not r.konfirmasi then
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Superadmin TIDAK diterapkan', r.email,
        'Di sheet tertulis superadmin "*", tetapi belum dikonfirmasi. Di database tetap dengan akses yang ada; ubah di Pengguna & Akses bila perlu.');
      continue;
    end if;
    select id into v_id from core.orang where email = r.email;
    if v_id is null then
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Superadmin DILEWATI', r.email, 'email belum terdaftar');
    elsif not private.pa_superadmin_orang(v_id) then
      perform core.pa_simpan_akses(v_id, '*', 'superadmin', null, nullif(r.peran_khusus, ''), null,
                                   'Superadmin semua aplikasi (dikonfirmasi Calvin 26 Nov 2026)');
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Superadmin ditambahkan', r.email, 'semua aplikasi');
    end if;
  end loop;

  -- ---------- Pejabat
  for r in select * from jsonb_to_recordset(v_pejabat) as t(email text, jabatan text, berlaku_sampai text) loop
    v_tgl := nullif(r.berlaku_sampai, '')::date;
    if not exists (select 1 from core.eksekutif e where e.email = r.email and e.jabatan is not distinct from r.jabatan
                   and e.berlaku_sampai is not distinct from v_tgl and e.sumber = 'manual') then
      perform core.pa_simpan_pejabat(r.email, r.jabatan, v_tgl, null);
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Pejabat disimpan', r.email, r.jabatan);
    end if;
    if not exists (select 1 from core.orang where email = r.email and aktif) then
      insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Pejabat BELUM bisa masuk', r.email, 'email belum terdaftar/aktif');
    end if;
  end loop;

  -- ---------- Tab Aplikasi: TIDAK diterapkan, hanya dilaporkan bila berbeda
  insert into private.penyamaan_laporan (bagian, email, keterangan)
  select 'Aplikasi beda (database dipertahankan)', null,
         a.id || ': sheet {' || array_to_string(a.dasar, ',') || '}, database {' || array_to_string(ap.akses_dasar, ',') || '}'
  from (select x ->> 'id' as id, array(select jsonb_array_elements_text(x -> 'dasar')) as dasar from jsonb_array_elements(v_apl) x) a
  join core.aplikasi ap on ap.id = a.id
  where not (a.dasar @> ap.akses_dasar and a.dasar <@ ap.akses_dasar);

  insert into private.penyamaan_laporan (bagian, email, keterangan) values ('Ringkasan akhir', null, core.pa_ringkasan()::text);
end
$penyamaan$;

-- Laporan (hasil yang tampil di SQL Editor). Setelah dibaca, tabel ini boleh dihapus: drop table private.penyamaan_laporan;
select bagian, email, keterangan from private.penyamaan_laporan order by urut;
""")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(L), encoding="utf-8")
    print(f"{out} · dosen {len(dosen)} · tendik {len(tendik)} · thl {len(thl)} · mahasiswa {len(mhs)} · akses {len(app_rows)} + super {len(super_rows)} · pejabat {len(eks)}")


if __name__ == "__main__":
    main()
