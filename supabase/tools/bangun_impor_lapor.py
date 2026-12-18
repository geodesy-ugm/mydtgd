#!/usr/bin/env python3
"""Bangun _impor_lokal/14_impor_laporgeodesi.sql dari spreadsheet Lapor Geodesi lama.

Sumber (tools/data/, diambil dengan Google Sheets API — values, bukan rumus):
  lapor_pelanggaran.json        — "Laporan Pelanggaran DTGD" Sheet1!A1:K (No, Tanggal, Jenis, NIM, NIU, Nama, Keterangan,
                                  Link Bukti, Status, Laporan oleh, Tanggal Pemutihan) — 537 baris (No 1–540; 12, 492, 494
                                  sudah dihapus di sheet), semuanya "Pelanggaran" / "Input Sistem", tanpa pemutihan.
  lapor_transparansi_AU.json    — "Transparansi Geodesi" Sheet1!A2:U (57 pengajuan)
  lapor_transparansi_V.json     — kolom V "Link Bukti" (data URL gambar base64 / "-")
  lapor_mk_s1.tsv               — "List MK DTGD" sheet S1 (kode, nama, SKS) — 101 MK
  lapor_dosen_core.json         — dosen di core (email, nama, gelar) untuk mencocokkan email/nama dosen pengampu
                                  (psql: select json_agg(...) from core.dosen join core.orang …)

Aturan:
  * Keterangan "UTS Genap 25/26 - terlambat" → ujian UTS, semester Genap, tahun_akademik 2025, keterangan "terlambat".
  * Jenis: "Terlambat mengikuti ujian" → terlambat_ujian, "Tidak membawa kartu ujian" → tanpa_kartu.
  * Mahasiswa dicocokkan lewat NIM ke core.mahasiswa (197/197 cocok per 22 Nov 2026); baris tanpa kecocokan → GAGAL impor.
  * Transparansi: semester dari tanggal pengajuan (Feb–Jul = Genap, Agu–Jan = Gasal). Dosen dicocokkan lewat email
    (varian @ugm.ac.id ↔ @mail.ugm.ac.id), lalu nama; bila tidak dikenal → nama_lama (mis. Sekar Nugraheni).
    Nilai awal "-"/kosong → null. Status Dikonfirmasi → direspon_oleh = null (sheet lama tidak mencatat dosen mana yang
    menanggapi; UI menampilkan "penanggap tidak tercatat", hanya superadmin yang bisa merevisi). Gambar → transparansi_lampiran.
Keluaran: ../_impor_lokal/14_impor_laporgeodesi.sql (+ ringkasan di stdout). Aman dijalankan ulang (hanya data impor).
"""
import json, os, re, sys, unicodedata
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(HERE, "data")
OUT = os.path.join(HERE, "..", "_impor_lokal", "14_impor_laporgeodesi.sql")

JENIS = {"Terlambat mengikuti ujian": "terlambat_ujian", "Tidak membawa kartu ujian": "tanpa_kartu",
         "Titip absen": "titip_absen", "Pemalsuan (dokumen/ TTD)": "pemalsuan", "Mencontek": "mencontek",
         "Melakukan kekerasan (verbal/non-verbal)": "kekerasan", "Lain lain": "lain"}
SESI = re.compile(r"^\s*(UTS|UAS)\s+(Gasal|Genap)\s+(\d{2})/(\d{2})\s*-\s*(.*)$", re.I | re.S)
NILAI = {"A", "A-", "A/B", "B+", "B", "B-", "B/C", "C+", "C", "C-", "C/D", "D+", "D", "E", "T"}


def tgl(s):
    d, m, y = s.strip().split("/")
    return date(int(y), int(m), int(d))


def norm(s):
    s = unicodedata.normalize("NFKD", s or "").encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z]", "", s)


def main():
    P = json.load(open(os.path.join(D, "lapor_pelanggaran.json"), encoding="utf-8"))["values"]
    T = json.load(open(os.path.join(D, "lapor_transparansi_AU.json"), encoding="utf-8"))["values"]
    V = json.load(open(os.path.join(D, "lapor_transparansi_V.json"), encoding="utf-8"))["values"][1:]
    MK = [l.split("\t") for l in open(os.path.join(D, "lapor_mk_s1.tsv"), encoding="utf-8").read().splitlines() if l.strip()]
    DOS = json.load(open(os.path.join(D, "lapor_dosen_core.json"), encoding="utf-8"))
    emails = {d["email"] for d in DOS}
    by_name = {}
    for d in DOS:
        for k in (d["nama"], d["gelar"] or ""):
            if k:
                by_name[norm(k)] = d["email"]
    core_nama = {norm(d["nama"]): d["email"] for d in DOS}

    def cari_dosen(nama, email):
        e = (email or "").strip().lower()
        if e in emails:
            return e
        for alt in (e.replace("@mail.ugm.ac.id", "@ugm.ac.id"), e.replace("@ugm.ac.id", "@mail.ugm.ac.id")):
            if alt in emails:
                return alt
        n = norm(nama)
        if n in by_name:
            return by_name[n]
        for k, v in core_nama.items():       # nama inti (tanpa gelar) terkandung di nama bergelar
            if k and k in n:
                return v
        return None

    # ---------------------------------------------------------------- pelanggaran
    hdr, rows = P[0], [r + [""] * (11 - len(r)) for r in P[1:] if any(c.strip() for c in r)]
    assert hdr[0] == "No" and hdr[6].startswith("Keterangan"), hdr
    pel, sesi_n = [], {}
    for r in rows:
        if r[8].strip() != "Pelanggaran" or r[10].strip():
            sys.exit(f"Baris No {r[0]} bukan pelanggaran aktif ({r[8]!r}, pemutihan {r[10]!r}) — tinjau dulu.")
        m = SESI.match(r[6])
        u = s = ta = None
        ket = r[6].strip()
        if m:
            u, s = m.group(1).upper(), m.group(2).capitalize()
            ta = 2000 + int(m.group(3))
            assert int(m.group(4)) == (ta + 1) % 100, r
            ket = m.group(5).strip()
            sesi_n[f"{u} {s} {ta}/{ta + 1}"] = sesi_n.get(f"{u} {s} {ta}/{ta + 1}", 0) + 1
        if r[2] not in JENIS:
            sys.exit(f"Jenis tidak dikenal No {r[0]}: {r[2]!r}")
        pel.append({"no": int(r[0]), "nim": r[3].strip(), "tanggal": tgl(r[1]).isoformat(), "jenis": JENIS[r[2]],
                    "ujian": u, "semester": s, "tahun_akademik": ta, "keterangan": ket or None,
                    "bukti_url": r[7].strip() if r[7].strip().startswith("http") else None})

    # ---------------------------------------------------------------- transparansi
    mk_by = {(k, n): (k, n) for k, n, _ in MK}
    tr, belum_dikenal, lampiran = [], [], 0
    for i, r in enumerate(T):
        r = r + [""] * (21 - len(r))
        v = (V[i][0] if i < len(V) and V[i] else "").strip()
        d0 = tgl(r[1])
        sem, ta = ("Genap", d0.year - 1) if 2 <= d0.month <= 7 else ("Gasal", d0.year if d0.month >= 8 else d0.year - 1)
        kode, _, nama_mk = r[7].partition(" - ")
        dosen = []
        for j, (ni, ei) in enumerate(((9, 10), (11, 12), (13, 14))):
            nama, email = r[ni].strip(), r[ei].strip()
            if nama in ("", "-") and email in ("", "-"):
                continue
            e = cari_dosen(nama, email)
            if not e:
                belum_dikenal.append(f"No {r[0]}: {nama} <{email}>")
            dosen.append({"email": e, "nama_lama": None if e else nama})
        status = {"Diajukan": "diajukan", "Dikonfirmasi": "dikonfirmasi"}[r[20].strip()]
        na = r[17].strip() if r[17].strip() in NILAI else None
        nh = r[18].strip() if r[18].strip() in NILAI else None
        img = v if v.startswith("data:image/") else None
        lampiran += bool(img)
        tr.append({"no": int(r[0]), "nim": r[3].strip(), "nama": r[5].strip(), "mk_kode": kode.strip() or None,
                   "mk_nama": (nama_mk or r[7]).strip(), "kelas": r[8].strip(), "semester": sem, "tahun_akademik": ta,
                   "nilai_awal": na, "hal": r[15].strip(), "alasan": r[16].strip(), "status": status,
                   "nilai_hasil": nh if status == "dikonfirmasi" else None,
                   "tanggapan": r[19].strip() if status == "dikonfirmasi" else None,
                   "diajukan": d0.isoformat(),
                   "direspon": tgl(r[2]).isoformat() if status == "dikonfirmasi" and r[2].strip() not in ("", "-") else None,
                   "dosen": dosen, "lampiran": img})
        assert status == "diajukan" or (nh and r[19].strip()), r[0]

    data = {"pelanggaran": pel, "transparansi": tr, "mk": [{"kode": k, "nama": n, "sks": int(s)} for k, n, s in MK]}
    payload = json.dumps(data, ensure_ascii=False)
    assert "$lapor$" not in payload
    sql = f"""-- 14 · Impor Lapor Geodesi dari spreadsheet lama (dibuat otomatis oleh tools/bangun_impor_lapor.py)
-- BERISI DATA PRIBADI (pelanggaran & nilai mahasiswa): jangan di-commit / di-upload ke server. Hapus setelah dijalankan.
-- Jalankan SETELAH migrations/20261122001500_laporgeodesi.sql. Aman dijalankan ulang (menghapus & menulis ulang data impor).
begin;
do $imp$
declare
  d    jsonb := $lapor${payload}$lapor$::jsonb;
  r    jsonb;
  x    jsonb;
  v_id uuid;
  v_m  uuid;
  i    int;
  hilang text[] := '{{}}';
begin
  -- MK (List MK DTGD sheet S1)
  insert into laporgeodesi.mata_kuliah (kode, nama, sks, jenjang)
  select e ->> 'kode', e ->> 'nama', (e ->> 'sks')::smallint, 'S1' from jsonb_array_elements(d -> 'mk') e
  on conflict (kode, nama) do update set sks = excluded.sks;

  -- pelanggaran
  delete from laporgeodesi.pelanggaran where sumber = 'impor';
  for r in select value from jsonb_array_elements(d -> 'pelanggaran') loop
    select m.orang_id into v_m from core.mahasiswa m where m.nim = r ->> 'nim';
    if v_m is null then hilang := hilang || (r ->> 'nim'); continue; end if;
    insert into laporgeodesi.pelanggaran (no_lama, mahasiswa_id, tanggal, jenis, ujian, semester, tahun_akademik, keterangan,
                                          bukti_url, sumber, created_at, updated_at)
    values ((r ->> 'no')::int, v_m, (r ->> 'tanggal')::date, r ->> 'jenis', r ->> 'ujian', r ->> 'semester',
            (r ->> 'tahun_akademik')::smallint, r ->> 'keterangan', r ->> 'bukti_url', 'impor',
            ((r ->> 'tanggal') || ' 12:00+07')::timestamptz, ((r ->> 'tanggal') || ' 12:00+07')::timestamptz);
  end loop;
  if array_length(hilang, 1) > 0 then
    raise exception 'NIM tidak ada di core.mahasiswa (impor dibatalkan): %', array_to_string(hilang, ', ');
  end if;

  -- transparansi
  delete from laporgeodesi.transparansi where no_lama is not null;
  for r in select value from jsonb_array_elements(d -> 'transparansi') loop
    insert into laporgeodesi.transparansi (no_lama, mahasiswa_id, nim, nama, mk_kode, mk_nama, kelas, semester, tahun_akademik,
      nilai_awal, hal, alasan, status, nilai_hasil, tanggapan, diajukan_at, direspon_at, created_at)
    values ((r ->> 'no')::int, (select m.orang_id from core.mahasiswa m where m.nim = r ->> 'nim'), r ->> 'nim', r ->> 'nama',
      r ->> 'mk_kode', r ->> 'mk_nama', r ->> 'kelas', r ->> 'semester', (r ->> 'tahun_akademik')::smallint,
      r ->> 'nilai_awal', r ->> 'hal', r ->> 'alasan', r ->> 'status', r ->> 'nilai_hasil', r ->> 'tanggapan',
      ((r ->> 'diajukan') || ' 12:00+07')::timestamptz, ((r ->> 'direspon') || ' 12:00+07')::timestamptz,
      ((r ->> 'diajukan') || ' 12:00+07')::timestamptz)
    returning id into v_id;
    i := 0;
    for x in select value from jsonb_array_elements(r -> 'dosen') loop
      i := i + 1;
      insert into laporgeodesi.transparansi_dosen (transparansi_id, urutan, dosen_id, nama_lama)
      values (v_id, i, (select o.id from core.orang o where o.email = x ->> 'email'), x ->> 'nama_lama')
      on conflict do nothing;
    end loop;
    if r ->> 'lampiran' is not null then
      insert into laporgeodesi.transparansi_lampiran (transparansi_id, data_url) values (v_id, r ->> 'lampiran');
    end if;
  end loop;
end $imp$;
select (select count(*) from laporgeodesi.pelanggaran where sumber = 'impor') pelanggaran,
       (select count(*) from laporgeodesi.transparansi where no_lama is not null) transparansi,
       (select count(*) from laporgeodesi.transparansi_lampiran) lampiran,
       (select count(*) from laporgeodesi.mata_kuliah) mk;
commit;
"""
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, "w", encoding="utf-8").write(sql)
    print(f"pelanggaran {len(pel)} · sesi ujian: " + ", ".join(f"{k} {v}" for k, v in sorted(sesi_n.items(), key=lambda kv: (kv[0][-9:], kv[0][4:9], kv[0][:3]))))
    print(f"transparansi {len(tr)} ({sum(t['status'] == 'diajukan' for t in tr)} diajukan) · lampiran gambar {lampiran} · MK {len(MK)}")
    print("dosen tidak dikenal (disimpan sebagai nama):", belum_dikenal or "-")
    print("tulis", os.path.relpath(OUT), f"{len(sql) // 1024} KB")


if __name__ == "__main__":
    main()
