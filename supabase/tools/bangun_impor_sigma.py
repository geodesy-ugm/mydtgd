#!/usr/bin/env python3
"""Bangun _impor_lokal/15_impor_sigma.sql + laporan_impor_sigma.md dari CSV unduhan spreadsheet SIGMA lama.

Pakai (dari folder D:\\MyDTGD):
    python supabase/tools/bangun_impor_sigma.py [folder_csv] [folder_keluaran]
    default folder_csv      = supabase/_impor_lokal/sigma
    default folder_keluaran = supabase/_impor_lokal

CSV yang dibaca (File → Download → CSV, satu per tab):
    alumni.csv        00_Database SIGMA / Alumni      (No, NIU, Nama, Tahun Masuk, Tahun Lulus, Email, Lokasi, Status)
    non_alumni.csv    00_Database SIGMA / Non-Alumni  (No, Kategori, Nama, Email, Lingkup Wilayah, Lokasi Spesifik, Rekomendasi Program, Status, Nama PIC/ Kontak, Jabatan PIC)
    user.csv          00_Database SIGMA / User        (No, Nama, Angkatan, Email, Instansi, Lokasi)
    dosentendik.csv   00_Database SIGMA / DosenTendik (No, Nama, Email, Status) — hanya dicocokkan ke core, tidak diimpor
    antrean.csv       00_Database SIGMA / Antrean     (Timestamp, ID File Draft, Nama Draft, Nama Target, Email Target, Jadwal Kirim)
    log_broadcast.csv Log Broadcast / Sheet1          (No, Tanggal, Log Broadcast, Status, Daftar Email Gagal)

Aturan pembersihan (keputusan 23 Nov 2026):
  * Email: huruf kecil, spasi dibuang. Tanpa "@" (mis. nama orang di kolom email) → kosong + catatan. Format salah
    (gmail,com / tanpa .com) tetap disimpan agar admin memperbaiki; database tidak akan mengirimi alamat itu.
  * Sel berisi beberapa email ("a/b", "a atau b", "a dan b") → email pertama dipakai, sisanya ke catatan.
  * NIU ganda (10 pasang) tetap diimpor dua-duanya (orang berbeda).
  * Baris "Untuk Testing" di kolom Lokasi: lokasi dikosongkan + catatan. Baris uji palsu NIU 10001 (Cecep Pratama) dilewati.
  * Sheet User kolom Lokasi berisi segmen survei ("S1 - Kepuasan User", "S2 - Tracer Study", …) → kolom kelompok.
  * Log Broadcast → sigma.broadcast status "arsip" (mode ditebak dari teks status, email gagal disimpan).
  * Antrean (903 penerima "For our alumni: let's stay connected!" macet sejak 30 Jul 2026) → broadcast "dibatalkan"
    dengan daftar penerima berstatus dibatalkan (tidak dikirim otomatis).
"""
import csv
import json
import os
import re
import sys
import unicodedata
from collections import Counter
from datetime import datetime

DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.join("supabase", "_impor_lokal", "sigma")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join("supabase", "_impor_lokal")
EMAIL_RE = re.compile(r"^[a-z0-9!#$%&'*+/=?^_`{|}~-]+(\.[a-z0-9!#$%&'*+/=?^_`{|}~-]+)*@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,24}$")
BULAN = {"jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "mei": 5, "jun": 6, "jul": 7, "aug": 8, "agu": 8, "ags": 8,
         "sep": 9, "oct": 10, "okt": 10, "nov": 11, "dec": 12, "des": 12}
PROV_ALIAS = {"nangroe aceh darussalam": "Aceh", "nanggroe aceh darussalam": "Aceh", "bangka belitung": "Kepulauan Bangka Belitung"}
lap = []          # baris laporan


def baca(nama):
    p = os.path.join(DIR, nama)
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8-sig", newline="") as f:
        rows = list(csv.reader(f))
    return [r for r in rows[1:] if any(c.strip() for c in r)]


def kol(r, i):
    return r[i].strip() if i < len(r) else ""


def ok(e):
    return bool(e) and len(e) <= 254 and bool(EMAIL_RE.match(e))


def email(raw, catatan):
    """→ (email | None, catatan_tambahan). Sel dengan beberapa email: ambil yang pertama."""
    v = (raw or "").strip()
    if not v:
        return None, None
    bagian = [b for b in re.split(r"\s*(?:/|;|,(?=\s*\S+@)|\satau\s|\sdan\s|\s+or\s)\s*", v) if b.strip()]
    if len(bagian) > 1 and all("@" in b for b in bagian):
        utama = re.sub(r"\s+", "", bagian[0].lower())
        return utama, f"Email lain: {', '.join(b.strip() for b in bagian[1:])}"
    e = re.sub(r"\s+", "", v.lower())
    if "@" not in e:
        return None, f"Kolom email lama berisi \"{v}\" (bukan alamat email)"
    return e, None


def tahun(v):
    v = (v or "").strip()
    return int(v) if re.fullmatch(r"\d{4}", v) and 1940 <= int(v) <= 2100 else None


def lokasi(v):
    v = (v or "").strip()
    if not v or v == "-":
        return None
    return PROV_ALIAS.get(v.lower(), v)


def tgl_log(v):
    # "20 Mar 2026 14:41:14" (WIB)
    m = re.match(r"(\d{1,2})\s+([A-Za-z]{3})\w*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?", v or "")
    if not m:
        return None
    d, b, y, hh, mm, ss = m.groups()
    return datetime(int(y), BULAN[b.lower()[:3]], int(d), int(hh), int(mm), int(ss or 0)).strftime("%Y-%m-%dT%H:%M:%S+07:00")


def tgl_antre(v):
    m = re.match(r"(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::(\d{2}))?", v or "")
    return f"{m.group(1)}-{m.group(2)}-{m.group(3)}T{m.group(4)}:{m.group(5)}:{m.group(6) or '00'}+07:00" if m else None


def jsql(obj):
    s = json.dumps(obj, ensure_ascii=False)
    assert "$json$" not in s
    return "$json$" + s + "$json$"


# ------------------------------------------------------------------ alumni
alumni, lewat, gagal_al, catat_al = [], [], [], 0
rows = baca("alumni.csv") or []
for r in rows:
    no, niu, nama = kol(r, 0), re.sub(r"\D", "", kol(r, 1)), kol(r, 2)
    lok_raw = kol(r, 6)
    if not nama:
        continue
    if lok_raw == "Untuk Testing" and niu == "10001":
        lewat.append(f"No {no} NIU {niu} {nama} — baris uji palsu (Lokasi \"Untuk Testing\")")
        continue
    cat = []
    e, c = email(kol(r, 5), cat)
    if c:
        cat.append(c)
    lok = lokasi(lok_raw)
    if lok_raw == "Untuk Testing":
        lok = None
        cat.append("Baris uji SIGMA lama (Lokasi \"Untuk Testing\") — periksa email")
    if e and not ok(e):
        gagal_al.append(f"No {no} {nama}: `{e}`")
    st = kol(r, 7).lower()
    alumni.append({"no_lama": int(no) if no.isdigit() else None, "niu": niu or None, "nama": re.sub(r"\s+", " ", nama),
                   "angkatan": tahun(kol(r, 3)), "tahun_lulus": tahun(kol(r, 4)), "email": e, "lokasi": lok,
                   "aktif": st not in ("tidak aktif", "nonaktif", "unsubscribed"), "catatan": " · ".join(cat) or None})
    catat_al += 1 if cat else 0
niu_c = Counter(a["niu"] for a in alumni if a["niu"])
niu_dup = sorted(k for k, v in niu_c.items() if v > 1)
em_c = Counter(a["email"] for a in alumni if a["email"])

# ------------------------------------------------------------------ non-alumni (mitra)
mitra, gagal_m = [], []
for r in baca("non_alumni.csv") or []:
    no, nama = kol(r, 0), kol(r, 2)
    if not nama:
        continue
    cat = []
    e, c = email(kol(r, 3), cat)
    if c:
        cat.append(c)
    if e and not ok(e):
        gagal_m.append(f"No {no} {nama}: `{e}`")
    st = kol(r, 7).lower()
    mitra.append({"no_lama": int(no) if no.isdigit() else None, "kategori": kol(r, 1) or "Lainnya", "nama": re.sub(r"\s+", " ", nama),
                  "email": e, "lingkup": "Luar Negeri" if kol(r, 4).lower().startswith("luar") else "Dalam Negeri",
                  "lokasi": lokasi(kol(r, 5)), "program": kol(r, 6) or None, "pic_nama": kol(r, 8) or None, "pic_jabatan": kol(r, 9) or None,
                  "aktif": st not in ("tidak aktif", "nonaktif", "unsubscribed"), "catatan": " · ".join(cat) or None})
mitra_em = Counter(m["email"] for m in mitra if m["email"])

# ------------------------------------------------------------------ pengguna lulusan (User)
pengguna, gagal_p, multi_p = [], [], []
for r in baca("user.csv") or []:
    no, nama = kol(r, 0), kol(r, 1)
    if not nama:
        continue
    cat = []
    e, c = email(kol(r, 3), cat)
    if c:
        cat.append(c)
        if c.startswith("Email lain"):
            multi_p.append(f"No {no} {nama}: `{kol(r, 3)}` → `{e}`")
    if e and not ok(e):
        gagal_p.append(f"No {no} {nama}: `{e}`")
    lk = kol(r, 5)
    kel = lk if re.match(r"^S[123]\s*-\s*\S", lk) else None
    pengguna.append({"no_lama": int(no) if no.isdigit() else None, "nama": re.sub(r"\s+", " ", nama), "angkatan": tahun(kol(r, 2)),
                     "email": e, "instansi": kol(r, 4) or None, "lokasi": None if kel else lokasi(lk), "kelompok": kel,
                     "catatan": " · ".join(cat) or None})
peng_em = Counter(p["email"] for p in pengguna if p["email"])

# ------------------------------------------------------------------ dosen/tendik (hanya dicocokkan)
dt = [{"email": kol(r, 2).lower(), "nama": kol(r, 1), "status": kol(r, 3)} for r in (baca("dosentendik.csv") or []) if kol(r, 2)]

# ------------------------------------------------------------------ log broadcast
log = []
for r in baca("log_broadcast.csv") or []:
    no, tg, akt, st, gg = kol(r, 0), kol(r, 1), kol(r, 2), kol(r, 3), kol(r, 4)
    if not no.isdigit():
        continue
    subj = re.sub(r"^(\[AUTO\]\s*)?(Broadcast:\s*)?(Draft:\s*)?", "", akt).strip() or akt
    stl = st.lower()
    mode = "milis" if "milis" in stl else ("personal" if re.search(r"personal|looping|terjadwal", stl) else "bcc")
    m = re.search(r"(?:Terkirim|DIJADWALKAN)\s*\((\d+)", st, re.I)
    gagal = [x.strip().lower() for x in re.split(r"[,;]\s*(?=\S+@)|\s*,\s+", gg) if "@" in x] if gg and gg != "-" else []
    log.append({"no_lama": int(no), "subjek": subj[:200], "mode": mode, "jumlah": int(m.group(1)) if m else 0,
                "created_at": tgl_log(tg), "status_lama": st[:300], "gagal_lama": gagal,
                "ringkasan": "Log lama (spreadsheet Log Broadcast)" + (" · dijadwalkan" if "dijadwalkan" in stl else "")})

# ------------------------------------------------------------------ antrean
antre_rows = baca("antrean.csv") or []
antre = {}
for r in antre_rows:
    key = (kol(r, 1), kol(r, 2))
    e = re.sub(r"\s+", "", kol(r, 4).lower())
    if not e:
        continue
    g = antre.setdefault(key, {"drive_file_id": kol(r, 1), "nama_draft": kol(r, 2), "dibuat": tgl_antre(kol(r, 0)), "jadwal": kol(r, 5), "penerima": {}})
    g["penerima"].setdefault(e, kol(r, 3) or None)
antre_list = [{"drive_file_id": g["drive_file_id"],
               "subjek": re.sub(r"\s*\d{8}\s\d{6}$", "", re.sub(r"^(Draft:\s*)+", "", g["nama_draft"]).replace("Draft ", "", 1))[:200],
               "dibuat": g["dibuat"], "penerima": [{"email": k, "nama": v} for k, v in g["penerima"].items()]} for g in antre.values()]

# ------------------------------------------------------------------ SQL
sql = [f"""-- =====================================================================
-- MyDTGD v2.0 — IMPOR DATA SIGMA (dibuat {datetime.now():%Y-%m-%d %H:%M} oleh supabase/tools/bangun_impor_sigma.py)
-- BERISI DATA PRIBADI (email alumni). Jangan di-commit/upload; hapus setelah dijalankan.
-- Jalankan SETELAH migrations/20261123000100_sigma.sql (SQL Editor → tempel → Run). Satu transaksi.
-- Hanya bisa dijalankan sekali: dibatalkan bila sigma.alumni sudah berisi data.
--   {len(alumni)} alumni · {len(mitra)} non-alumni · {len(pengguna)} pengguna lulusan · {len(log)} log broadcast
--   · {sum(len(a['penerima']) for a in antre_list)} antrean lama (dibatalkan)
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from sigma.alumni) or exists (select 1 from sigma.broadcast where no_lama is not null) then
    raise exception 'Data SIGMA sudah ada — impor dibatalkan agar tidak dobel. Untuk mengulang: truncate sigma.alumni, sigma.mitra, sigma.pengguna_lulusan, sigma.broadcast cascade;';
  end if;
end $$;
""",
       f"""insert into sigma.alumni (no_lama, niu, nama, angkatan, tahun_lulus, email, lokasi, aktif, catatan)
select d.no_lama, d.niu, d.nama, d.angkatan, d.tahun_lulus, d.email, private.sg_lokasi(d.lokasi), d.aktif, d.catatan
from jsonb_to_recordset({jsql(alumni)}::jsonb)
  as d(no_lama int, niu text, nama text, angkatan smallint, tahun_lulus smallint, email text, lokasi text, aktif boolean, catatan text);
""",
       f"""insert into sigma.mitra (no_lama, kategori, nama, email, lingkup, lokasi, program, pic_nama, pic_jabatan, aktif, catatan)
select d.no_lama, d.kategori, d.nama, d.email, d.lingkup, private.sg_lokasi(d.lokasi), d.program, d.pic_nama, d.pic_jabatan, d.aktif, d.catatan
from jsonb_to_recordset({jsql(mitra)}::jsonb)
  as d(no_lama int, kategori text, nama text, email text, lingkup text, lokasi text, program text, pic_nama text, pic_jabatan text, aktif boolean, catatan text);
""",
       f"""insert into sigma.pengguna_lulusan (no_lama, nama, angkatan, email, instansi, lokasi, kelompok, catatan)
select d.no_lama, d.nama, d.angkatan, d.email, d.instansi, private.sg_lokasi(d.lokasi), d.kelompok, d.catatan
from jsonb_to_recordset({jsql(pengguna)}::jsonb)
  as d(no_lama int, nama text, angkatan smallint, email text, instansi text, lokasi text, kelompok text, catatan text);
""",
       f"""insert into sigma.broadcast (no_lama, subjek, mode, ringkasan, jumlah, jadwal, status, status_lama, gagal_lama, created_at, mulai_at, selesai_at)
select d.no_lama, d.subjek, d.mode, d.ringkasan, d.jumlah, coalesce(d.created_at, now()), 'arsip', d.status_lama,
       (select coalesce(array_agg(x), '{{}}') from jsonb_array_elements_text(d.gagal_lama) x), coalesce(d.created_at, now()), d.created_at, d.created_at
from jsonb_to_recordset({jsql(log)}::jsonb)
  as d(no_lama int, subjek text, mode text, ringkasan text, jumlah int, created_at timestamptz, status_lama text, gagal_lama jsonb);
"""]
for i, a in enumerate(antre_list):
    sql.append(f"""with b as (
  insert into sigma.broadcast (subjek, mode, ringkasan, jumlah, jadwal, status, status_lama, created_at, selesai_at)
  values ({jsql(a['subjek'])}, 'personal', 'Antrean lama (sheet Antrean) — tidak pernah terkirim, dibatalkan saat migrasi',
          {len(a['penerima'])}, {('$t$' + a['dibuat'] + '$t$') if a['dibuat'] else 'now()'}, 'dibatalkan',
          'DIANTREKAN di sistem lama (file draf Drive {a['drive_file_id']}) — macet, dibatalkan saat migrasi 23 Nov 2026',
          {('$t$' + a['dibuat'] + '$t$') if a['dibuat'] else 'now()'}, now())
  returning id)
insert into sigma.kirim (broadcast_id, email, nama, sumber, status, galat)
select b.id, d.email, d.nama, 'antrean lama', 'dibatalkan', 'Antrean lama tidak terkirim (dibatalkan saat migrasi)'
from b, jsonb_to_recordset({jsql(a['penerima'])}::jsonb) as d(email text, nama text);
""")
sql.append(f"""-- Pemeriksaan: DosenTendik lama yang tidak ditemukan sebagai dosen/tendik aktif di core (target "Internal DTGD" kini dari core)
select d.email, d.nama, d.status as status_sheet_lama
from jsonb_to_recordset({jsql(dt)}::jsonb) as d(email text, nama text, status text)
where not exists (select 1 from core.orang o
                  left join core.dosen x on x.orang_id = o.id left join core.tendik t on t.orang_id = o.id
                  where o.email = d.email and o.aktif and (x.orang_id is not null or t.orang_id is not null));
""")
sql.append("""select (select count(*) from sigma.alumni) alumni, (select count(*) from sigma.mitra) mitra,
       (select count(*) from sigma.pengguna_lulusan) pengguna, (select count(*) from sigma.broadcast) broadcast,
       (select count(*) from sigma.kirim) antrean_lama;
commit;
""")
with open(os.path.join(OUT, "15_impor_sigma.sql"), "w", encoding="utf-8") as f:
    f.write("\n".join(sql))

# ------------------------------------------------------------------ laporan
al_email = sum(1 for a in alumni if a["email"])
al_ok = sum(1 for a in alumni if ok(a["email"] or ""))
lap = [f"# Laporan impor SIGMA ({datetime.now():%d %b %Y %H:%M})", "",
       "Berisi data pribadi — simpan lokal, jangan diunggah.", "",
       "## Ringkasan", "",
       f"| Data | Baris diimpor | Email terisi | Email valid (bisa dikirimi) |", "|---|---|---|---|",
       f"| Alumni | {len(alumni)} | {al_email} | {al_ok} |",
       f"| Non-alumni (mitra) | {len(mitra)} | {sum(1 for m in mitra if m['email'])} | {sum(1 for m in mitra if ok(m['email'] or ''))} |",
       f"| Pengguna lulusan | {len(pengguna)} | {sum(1 for p in pengguna if p['email'])} | {sum(1 for p in pengguna if ok(p['email'] or ''))} |",
       f"| Log broadcast | {len(log)} | – | – |",
       f"| Antrean lama | {sum(len(a['penerima']) for a in antre_list)} penerima | – | dibatalkan |", "",
       f"Alumni tanpa email: **{len(alumni) - al_email}** ({(len(alumni) - al_email) * 100 // max(1, len(alumni))}%). "
       f"Alumni dengan lokasi: **{sum(1 for a in alumni if a['lokasi'])}**.", "",
       "## Alumni", "",
       "Kategori angkatan (tahun masuk): " + ", ".join(f"{k}-an: {v}" for k, v in sorted(Counter((a['angkatan'] // 10) * 10 for a in alumni if a['angkatan']).items())), "",
       f"**NIU dipakai dua orang ({len(niu_dup)})** — keduanya diimpor; periksa ke data akademik:", ""]
lap += [f"- {k}: " + " · ".join(f"No {a['no_lama']} {a['nama']} ({a['angkatan']}–{a['tahun_lulus']})" for a in alumni if a["niu"] == k) for k in niu_dup]
lap += ["", f"Tanpa NIU: {sum(1 for a in alumni if not a['niu'])} — " + ", ".join(f"No {a['no_lama']} {a['nama']}" for a in alumni if not a["niu"]), "",
        "**Email formatnya salah (disimpan, tidak dikirimi sampai diperbaiki):**", ""] + [f"- {x}" for x in gagal_al] + [""]
lap += ["**Catatan baris:**", ""] + [f"- No {a['no_lama']} {a['nama']}: {a['catatan']}" for a in alumni if a["catatan"]] + [""]
lap += ["**Dilewati:**", ""] + [f"- {x}" for x in lewat] + [""]
lap += [f"Email ganda antar-alumni: {sum(1 for v in em_c.values() if v > 1)}.", "",
        "## Non-alumni (mitra)", "",
        "Kategori: " + ", ".join(f"{k} {v}" for k, v in Counter(m['kategori'] for m in mitra).most_common()) + ".", "",
        "Email salah: " + (", ".join(gagal_m) or "—"), "",
        "Tanpa email: " + (", ".join(f"No {m['no_lama']} {m['nama']}" for m in mitra if not m['email']) or "—"), "",
        "Email dipakai > 1 baris (penerima tetap dikirimi sekali): " + (", ".join(f"`{k}` ×{v}" for k, v in mitra_em.items() if v > 1) or "—"), "",
        "## Pengguna lulusan", "",
        "Kolom Lokasi sheet User ternyata berisi **segmen survei** → disimpan di kolom *kelompok*: " +
        ", ".join(f"{k} ({v})" for k, v in sorted(Counter(p['kelompok'] for p in pengguna if p['kelompok']).items())) + ".", "",
        "Sel berisi beberapa email (dipakai yang pertama, sisanya di catatan):", ""] + [f"- {x}" for x in multi_p] + [""]
lap += ["Email salah: " + (", ".join(gagal_p) or "—"), "",
        "Email dipakai > 1 baris: " + (", ".join(f"`{k}` ×{v}" for k, v in peng_em.items() if v > 1) or "—"), "",
        "## Log & antrean", "",
        f"{len(log)} log lama → Riwayat (status *Log lama*), mode: " + ", ".join(f"{k} {v}" for k, v in Counter(l['mode'] for l in log).items()) + ".",
        f"Log dengan email gagal: {sum(1 for l in log if l['gagal_lama'])} (selalu 50 = satu batch BCC gagal karena satu alamat salah, mis. `cristagael@gmail,com`).", ""]
for a in antre_list:
    lap.append(f"Antrean macet: **{len(a['penerima'])} penerima** “{a['subjek']}” (diantrekan {a['dibuat']}) — tidak pernah terkirim; diimpor sebagai broadcast *dibatalkan*.")
lap += ["", "## DosenTendik", "", f"{len(dt)} baris di sheet lama. Target Internal kini dari core (dosen/tendik aktif). "
        "Email yang tidak ada di core ditampilkan oleh query pemeriksaan di akhir 15_impor_sigma.sql."]
with open(os.path.join(OUT, "laporan_impor_sigma.md"), "w", encoding="utf-8") as f:
    f.write("\n".join(lap) + "\n")
print(f"alumni {len(alumni)} (email {al_email}, valid {al_ok}) | mitra {len(mitra)} | pengguna {len(pengguna)} | log {len(log)} | "
      f"antrean {sum(len(a['penerima']) for a in antre_list)} | niu ganda {len(niu_dup)} | dilewati {len(lewat)}")
