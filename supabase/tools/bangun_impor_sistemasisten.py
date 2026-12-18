#!/usr/bin/env python3
"""Bangun _impor_lokal/17_impor_sistemasisten.sql + laporan_impor_sistemasisten.md dari CSV unduhan spreadsheet Sistem Asisten lama.

Pakai (dari folder D:\\MyDTGD):
    python supabase/tools/bangun_impor_sistemasisten.py [folder_csv] [folder_keluaran]
    default folder_csv      = supabase/_impor_lokal/sistemasisten
    default folder_keluaran = supabase/_impor_lokal

Unduh SETIAP TAB berikut lewat File → Download → Comma Separated Values (.csv) ke folder_csv. Nama file bebas
(nama bawaan Google sudah cukup): jenis isi dikenali dari baris judul kolomnya, semester dari kolom "Semester".
    Daftar MK dan Kebutuhan Asisten      : Sheet1 (Gasal 26/27) + Genap 25/26
    Daftar Pendaftar Asisten Tutor       : Sheet1 + Genap 25/26
    Daftar Asisten Terpilih              : Sheet1 + Genap 25/26
    Log Book Asisten                     : Sheet1 + Genap 25/26 + Daftar MK (katalog SKS)
    Database Asisten                     : Sheet1 (reviu dosen)
    Log Book THL                         : Sheet1
    Daftar THL Terpilih                  : Sheet1
    Daftar Kebutuhan THL dan Dosen PIC   : Sheet1
    Tracker Desain DTGD                  : Sheet1

Aturan (keputusan 23 Nov 2026):
  * Periode = nilai kolom Semester ("Gasal 26/27", "Genap 25/26"). Semester terbaru → periode AKTIF dengan pendaftaran
    DITUTUP (semester sedang berjalan); setelah impor, aturan "tolak otomatis" dijalankan: semua pendaftar yang masih
    menunggu keputusan pada periode aktif → ditolak (migrasi 20261123000500).
  * Dosen pengampu dicocokkan lewat kode dosen (core.dosen.kode_dosen), cadangan email. Kode tak dikenal dilaporkan.
  * Status pendaftar: Diterima/Ditolak/kosong(=menunggu). Nama di "Daftar Asisten Terpilih" → diterima (menang atas sheet
    pendaftar). Logbook/reviu tanpa pendaftaran → pendaftaran "diterima" dibuat (sumber impor_logbook/impor_reviu).
  * Kelas yang dirujuk pendaftar/logbook tetapi tidak ada di Daftar MK → kelas dibuat dari baris tersebut.
  * Mahasiswa yang belum ada di core.orang → dibuat (orang + mahasiswa bila NIM valid), dilaporkan untuk diperiksa.
  * No. HP dinormalkan ke 08…; tidak valid → kosong. Nilai di luar A…C (atau "-") → kosong.
  * Log-ID lama disimpan (log_lama, unik); waktu input asli dari 13 digit terakhir Log-ID → created_at (bukti kapan diisi).
  * Tracker media: tanggal order D/M/Y (ditulis JS), jadwal publikasi M/D/Y (format tanggal Sheets). Nama desainer/
    copywriter dicocokkan ke THL lewat nama panggilan/nama; yang tidak cocok disimpan di kolom *_lama.
  * Aman dijalankan ulang: semua INSERT memakai ON CONFLICT DO NOTHING (perubahan yang sudah dibuat di aplikasi tidak ditimpa).
"""
import csv
import os
import re
import sys
from collections import Counter, OrderedDict
from datetime import date, datetime, timezone, timedelta

DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.join("supabase", "_impor_lokal", "sistemasisten")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join("supabase", "_impor_lokal")
BULAN = {"januari": 1, "februari": 2, "maret": 3, "april": 4, "mei": 5, "juni": 6, "juli": 7, "agustus": 8,
         "september": 9, "oktober": 10, "november": 11, "desember": 12}
NILAI = {"A", "A-", "A/B", "B+", "B", "B-", "B/C", "C+", "C"}
HARI = {"senin": "Senin", "selasa": "Selasa", "rabu": "Rabu", "kamis": "Kamis", "jumat": "Jumat", "jum'at": "Jumat",
        "sabtu": "Sabtu", "minggu": "Minggu"}
STATUS_MEDIA = {"request": "request", "on process": "desain", "wait copywrite": "tunggu_copy", "copywrite": "copywrite",
                "qc": "qc", "publication": "publikasi", "published": "terbit", "revisi desain": "revisi_desain",
                "revisi caption": "revisi_caption", "revision": "revisi"}
MEDSOS = {"ig": "IG", "instagram": "IG", "yt": "YT", "youtube": "YT", "fb": "FB", "facebook": "FB", "tiktok": "Tiktok",
          "website": "Website", "web": "Website", "cetak": "Cetak", "e-mail": "E-Mail", "email": "E-Mail"}
WIB = timezone(timedelta(hours=7))
lap = []


def peringatan(t):
    lap.append(t)


# ------------------------------------------------------------------ baca & kenali CSV
def baca_csv(p):
    with open(p, encoding="utf-8-sig", newline="") as f:
        return list(csv.reader(f))


def norm(s):
    return re.sub(r"\s+", " ", (s or "").strip()).lower()


def kenali(rows):
    """→ (jenis, indeks_baris_header)."""
    for i, r in enumerate(rows[:4]):
        h = [norm(c) for c in r]
        hs = set(h)
        if "order id" in hs:
            return "media", i
        if "reg-id" in hs:
            return "pendaftar", i
        if "log-id" in hs and "pekerjaan thl" in hs:
            return "thl_log", i
        if "log-id" in hs and "kode mk" in hs:
            return "logbook", i
        if "kebutuhan thl" in hs:
            return "thl_pekerjaan", i
        if "nama panggilan" in hs:
            return "thl_anggota", i
        if "estimasi kuota asisten" in hs:
            return "mk", i
        if "reviu" in hs and "kode mk" in hs:
            return "reviu", i
        if "matakuliah" in hs and "sks" in hs:
            return "katalog", i
        if {"semester", "kode mk", "nama", "nim", "email"} <= hs:
            return "terpilih", i
    return None, None


def sebagai_dict(rows, hi):
    head = [norm(c) for c in rows[hi]]
    out = []
    for r in rows[hi + 1:]:
        if not any((c or "").strip() for c in r[1:] if c is not None):
            continue
        d = {}
        for j, k in enumerate(head):
            if k and k not in d:
                d[k] = (r[j] if j < len(r) else "").strip()
        out.append(d)
    return out


# ------------------------------------------------------------------ normalisasi nilai
def email(s):
    e = (s or "").strip().lower().replace(" ", "")
    return e if re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", e) else None


def hp(s, konteks):
    v = re.sub(r"\D", "", s or "")
    if not v:
        return None
    if v.startswith("62"):
        v = "0" + v[2:]
    elif v.startswith("8"):
        v = "0" + v
    if not re.match(r"^0\d{8,14}$", v):
        peringatan(f"No. HP tidak valid dikosongkan: {s!r} ({konteks})")
        return None
    return v


def nilai(s, konteks):
    v = (s or "").strip().upper()
    if v in ("", "-"):
        return None
    if v not in NILAI:
        peringatan(f"Nilai {s!r} tidak dikenal → kosong ({konteks})")
        return None
    return v


def nim_norm(s):
    v = re.sub(r"\s", "", (s or "").upper())
    m = re.match(r"^(\d{2})/(\d{6})/([A-Z]{2,4})/?(\d{5})$", v)
    return f"{m.group(1)}/{m.group(2)}/{m.group(3)}/{m.group(4)}" if m else None


def jam_rentang(s):
    s = (s or "").replace(".", ":").replace("–", "-").replace("—", "-")
    m = re.match(r"^\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*$", s)
    if not m:
        return None, None
    a, b = f"{int(m.group(1)):02d}:{m.group(2)}", f"{int(m.group(3)):02d}:{m.group(4)}"
    return (a, b) if b > a else (None, None)


def jam1(s):
    s = (s or "").strip().replace(".", ":")
    m = re.match(r"^(\d{1,2}):(\d{2})(?::\d{2})?\s*(AM|PM)?$", s, re.I)
    if not m:
        m2 = re.search(r"T(\d{2}):(\d{2})", s)
        return f"{m2.group(1)}:{m2.group(2)}" if m2 else None
    h = int(m.group(1))
    if m.group(3):
        if m.group(3).upper() == "PM" and h < 12:
            h += 12
        if m.group(3).upper() == "AM" and h == 12:
            h = 0
    return f"{h:02d}:{m.group(2)}" if h < 24 else None


def tgl(s, bulan=None, urutan="dm"):
    """'11 Februari 2026' | '2026-02-11' | 'd/m/Y' / 'm/d/Y' (urutan dicoba dulu; kolom Bulan dipakai menentukan)."""
    s = (s or "").strip()
    if not s:
        return None
    m = re.match(r"^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$", s)
    if m and m.group(2).lower() in BULAN:
        try:
            return date(int(m.group(3)), BULAN[m.group(2).lower()], int(m.group(1)))
        except ValueError:
            return None
    m = re.match(r"^(\d{4})-(\d{2})-(\d{2})", s)
    if m:
        return date(int(m.group(1)), int(m.group(2)), int(m.group(3)))
    m = re.match(r"^(\d{1,2})/(\d{1,2})/(\d{4})$", s)
    if m:
        a, b, y = int(m.group(1)), int(m.group(2)), int(m.group(3))
        calon = []
        for d_, mo in ([(a, b), (b, a)] if urutan == "dm" else [(b, a), (a, b)]):
            try:
                calon.append(date(y, mo, d_))
            except ValueError:
                pass
        if bulan and bulan.lower() in BULAN:
            for c in calon:
                if c.month == BULAN[bulan.lower()]:
                    return c
        return calon[0] if calon else None
    return None


def epoch13(s):
    m = re.search(r"(\d{13})$", s or "")
    if not m:
        return None
    try:
        t = datetime.fromtimestamp(int(m.group(1)) / 1000, tz=WIB)
    except (OverflowError, ValueError, OSError):
        return None
    return t if datetime(2025, 1, 1, tzinfo=WIB) <= t <= datetime(2027, 12, 31, tzinfo=WIB) else None


def hari(s):
    return HARI.get(norm(s))


def kode_mk(s):
    v = re.sub(r"\s", "", (s or "").upper())
    return v if re.match(r"^[A-Z]{2,5}\d{5,7}$", v) else None


def semester(s):
    m = re.match(r"^\s*(gasal|genap)\s*(\d{2})\s*/\s*(\d{2})\s*$", s or "", re.I)
    return f"{m.group(1).capitalize()} {m.group(2)}/{m.group(3)}" if m else None


def urut_sem(s):
    return (2000 + int(s[6:8])) * 2 + (1 if s.startswith("Genap") else 0)


def awal_sem(s):
    """Perkiraan awal semester (cadangan created_at bila Reg-ID bukan cap waktu)."""
    y = 2000 + int(s[6:8])
    return datetime(y + 1, 2, 1, 8, tzinfo=WIB) if s.startswith("Genap") else datetime(y, 8, 1, 8, tzinfo=WIB)


def q(v):
    if v is None:
        return "null"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, (list, tuple)):
        return "array[" + ",".join(q(x) for x in v) + "]::text[]" if v else "'{}'::text[]"
    if isinstance(v, (date, datetime)):
        return "'" + v.isoformat() + "'"
    return "'" + str(v).replace("'", "''") + "'"


def kode_dosen(s):
    v = (s or "").strip().upper()
    return v if re.match(r"^[A-Z]{2,4}$", v) else None


# ------------------------------------------------------------------ kumpulkan
def main():
    if not os.path.isdir(DIR):
        sys.exit(f"Folder CSV tidak ditemukan: {DIR}")
    data = {k: [] for k in ("mk", "pendaftar", "terpilih", "logbook", "katalog", "reviu", "thl_log", "thl_anggota", "thl_pekerjaan", "media")}
    dikenali = []
    for nama in sorted(os.listdir(DIR)):
        if not nama.lower().endswith(".csv"):
            continue
        rows = baca_csv(os.path.join(DIR, nama))
        j, hi = kenali(rows)
        if not j:
            peringatan(f"File {nama} tidak dikenali (dilewati).")
            continue
        isi = sebagai_dict(rows, hi)
        if j == "media":           # dua baris judul: kolom nyata di baris kedua, digabung dengan baris pertama
            h1 = [norm(c) for c in rows[hi]]
            h2 = [norm(c) for c in rows[hi + 1]] if len(rows) > hi + 1 else []
            head = [(h2[i] if i < len(h2) and h2[i] else h1[i]) for i in range(len(h1))]
            # kolom "pic" muncul dua kali (copywriting & QC)
            seen = Counter()
            for i, k in enumerate(head):
                seen[k] += 1
                if seen[k] > 1:
                    head[i] = f"{k}#{seen[k]}"
            isi = []
            for r in rows[hi + 2:]:
                if not any((c or "").strip() for c in r):
                    continue
                isi.append({k: (r[i] if i < len(r) else "").strip() for i, k in enumerate(head) if k})
        data[j].extend(isi)
        dikenali.append((nama, j, len(isi)))

    # ---------------- periode
    sems = set()
    for j in ("mk", "pendaftar", "terpilih", "logbook", "reviu"):
        for r in data[j]:
            s = semester(r.get("semester"))
            if s:
                sems.add(s)
    sems = sorted(sems, key=urut_sem)
    aktif = sems[-1] if sems else None

    # ---------------- katalog MK
    katalog = OrderedDict()
    for r in data["katalog"]:
        k = kode_mk(r.get("kode mata kuliah"))
        if not k:
            continue
        sks = re.sub(r"\D", "", r.get("sks", ""))
        smt = re.sub(r"\D", "", r.get("semester", ""))
        katalog[k] = {"nama": r.get("matakuliah") or k, "sks": int(sks) if sks else None, "semester": int(smt) if smt and int(smt) <= 14 else None}

    # ---------------- kelas
    kelas = OrderedDict()      # (sem, kode, kelas) → dict

    def kelas_dari(sem, kode, nama, kls, keb=None, hari_=None, jam_=None, dosen=(), emails=(), kk=None, ka=None, sumber="impor"):
        key = (sem, kode, kls)
        if key in kelas:
            k = kelas[key]
            if not k["dosen"] and dosen:
                k["dosen"] = list(dosen); k["emails"] = list(emails)
            return k
        jm, js = jam_rentang(jam_)
        if keb not in ("Asisten Praktikum", "Tutor"):
            keb = "Asisten Praktikum" if (nama or "").lower().startswith("praktikum") else "Tutor"
        k = {"sem": sem, "kode": kode, "nama": nama, "kelas": kls, "keb": keb, "hari": hari(hari_), "jm": jm, "js": js,
             "kk": kk, "ka": ka if ka is not None else 2, "dosen": list(dosen), "emails": list(emails), "sumber": sumber}
        kelas[key] = k
        if kode not in katalog:
            katalog[kode] = {"nama": nama, "sks": None, "semester": None}
        return k

    def angka(s, maks):
        v = re.sub(r"\D", "", s or "")
        return int(v) if v and int(v) <= maks else None

    for r in data["mk"]:
        sem, kd = semester(r.get("semester")), kode_mk(r.get("kode mata kuliah"))
        kls = (r.get("kelas") or "").strip().upper()
        if not (sem and kd and kls):
            if any(r.get(x) for x in ("kode mata kuliah", "nama mata kuliah")):
                peringatan(f"Baris Daftar MK dilewati (semester/kode/kelas tidak valid): {r.get('semester')!r} {r.get('kode mata kuliah')!r} {r.get('kelas')!r}")
            continue
        keb = r.get("kebutuhan") or None
        if keb and keb.lower().startswith("asisten"):
            keb = "Asisten Praktikum"
        elif keb and keb.lower().startswith("tutor"):
            keb = "Tutor"
        ds = [kode_dosen(r.get(f"dosen pengampu {i}")) for i in (1, 2, 3)]
        es = [email(r.get(f"email dosen pengampu {i}")) for i in (1, 2, 3)]
        pas = [(d, e) for d, e in zip(ds, es) if d or e]
        kelas_dari(sem, kd, r.get("nama mata kuliah"), kls, keb, r.get("hari"), r.get("jam"), [p[0] for p in pas], [p[1] for p in pas],
                   angka(r.get("estimasi kuota kelas"), 500), angka(r.get("estimasi kuota asisten"), 20))

    # ---------------- orang (mahasiswa) & pendaftaran
    orang = OrderedDict()      # email → {nama, nim}
    daftar = OrderedDict()     # (sem, kode, kelas, email) → dict

    # Satu mahasiswa bisa memakai email non-UGM (mis. Gmail) di formulir lama. Bila NIM yang sama juga muncul dengan email
    # @mail.ugm.ac.id, semua datanya disatukan ke email UGM (akun yang dipakai login SSO) — kasus 25/556803/TK/62811, 2 Des 2026.
    ugm_nim = {}
    for jenis in ("pendaftar", "terpilih", "logbook", "reviu"):
        for r in data[jenis]:
            e0, n0 = email(r.get("email")), nim_norm(r.get("nim"))
            if e0 and n0 and e0.endswith("@mail.ugm.ac.id"):
                ugm_nim.setdefault(n0, e0)

    def kanon(e, nim):
        n0 = nim_norm(nim)
        if e and n0 and not e.endswith("@mail.ugm.ac.id") and n0 in ugm_nim and ugm_nim[n0] != e:
            if (e, n0) not in kanon.sudah:
                kanon.sudah.add((e, n0))
                peringatan(f"Email non-UGM {e} (NIM {n0}) disatukan ke {ugm_nim[n0]}")
            return ugm_nim[n0]
        return e
    kanon.sudah = set()

    def catat_orang(e, nama, nim):
        if e not in orang:
            orang[e] = {"nama": (nama or e.split("@")[0]).strip(), "nim": nim_norm(nim), "nim_asli": nim}
        elif not orang[e]["nim"] and nim_norm(nim):
            orang[e]["nim"] = nim_norm(nim)

    def daftar_dari(sem, kd, kls, e, status=None, sumber="impor", **kw):
        key = (sem, kd, kls, e)
        d = daftar.get(key)
        if d is None:
            d = {"sem": sem, "kode": kd, "kelas": kls, "email": e, "hp": None, "nt": None, "np": None, "status": status or "menunggu",
                 "reg": None, "ts": None, "sumber": sumber, "alasan": None}
            daftar[key] = d
        for k, v in kw.items():
            if v is not None and d.get(k) is None:
                d[k] = v
        return d

    for r in data["pendaftar"]:
        sem, kd, e = semester(r.get("semester")), kode_mk(r.get("kode mk")), kanon(email(r.get("email")), r.get("nim"))
        kls = (r.get("kelas") or "").strip().upper()
        if not (sem and kd and kls and e):
            peringatan(f"Pendaftar dilewati (data tidak lengkap): {r.get('email')!r} {r.get('kode mk')!r} {r.get('kelas')!r}")
            continue
        kelas_dari(sem, kd, r.get("nama mk"), kls, None, r.get("hari"), r.get("jam"), sumber="impor_pendaftar")
        catat_orang(e, r.get("nama"), r.get("nim"))
        st = norm(r.get("status"))
        st = "diterima" if st.startswith("diterima") else "ditolak" if st.startswith("ditolak") else "menunggu"
        ctx = f"{e} {kd} {kls}"
        reg = (r.get("reg-id") or "").strip()
        d = daftar_dari(sem, kd, kls, e, st, hp=hp(r.get("no hp"), ctx), nt=nilai(r.get("nilai sebelumnya teori"), ctx),
                        np=nilai(r.get("nilai sebelumnya praktikum"), ctx), reg=reg or None, ts=epoch13(reg) or awal_sem(sem))
        if d["status"] != st:
            peringatan(f"Pendaftar ganda dengan status berbeda ({d['status']} vs {st}): {ctx} — status pertama dipakai")

    for r in data["terpilih"]:
        sem, kd, e = semester(r.get("semester")), kode_mk(r.get("kode mk")), kanon(email(r.get("email")), r.get("nim"))
        kls = (r.get("kelas") or "").strip().upper()
        if not (sem and kd and kls and e):
            peringatan(f"Asisten terpilih dilewati (data tidak lengkap): {r.get('email')!r} {r.get('kode mk')!r}")
            continue
        kelas_dari(sem, kd, r.get("nama mk"), kls, sumber="impor_terpilih")
        catat_orang(e, r.get("nama"), r.get("nim"))
        d = daftar_dari(sem, kd, kls, e, "diterima", sumber="impor_terpilih", hp=hp(r.get("no hp"), e), ts=awal_sem(sem))
        if d["status"] != "diterima":
            peringatan(f"{e} {kd} {kls} ({sem}): status pendaftar '{d['status']}' tetapi tercantum di Asisten Terpilih → diterima")
            d["status"] = "diterima"

    # ---------------- logbook asisten
    logs, ids = [], Counter()
    for r in data["logbook"]:
        sem, kd, e = semester(r.get("semester")), kode_mk(r.get("kode mk")), kanon(email(r.get("email")), r.get("nim"))
        kls = (r.get("kelas") or "").strip().upper()
        lid = (r.get("log-id") or "").strip()
        t = tgl(r.get("tanggal"), r.get("bulan"))
        jm, js = jam_rentang(r.get("jam"))
        materi = (r.get("materi") or "").strip()
        if not (sem and kd and kls and e and t and materi):
            peringatan(f"Logbook dilewati (data tidak lengkap/tanggal tidak terbaca): {lid or '-'} {r.get('email')!r} {r.get('tanggal')!r}")
            continue
        ds = [kode_dosen(r.get(f"dosen pengampu {i}")) for i in (1, 2, 3)]
        kelas_dari(sem, kd, r.get("nama mk"), kls, None, None, None, [d for d in ds if d], [None] * len([d for d in ds if d]), sumber="impor_logbook")
        catat_orang(e, r.get("nama asisten"), r.get("nim"))
        d = daftar_dari(sem, kd, kls, e, "diterima", sumber="impor_logbook", ts=awal_sem(sem))
        if d["status"] != "diterima":
            peringatan(f"{e} {kd} {kls} ({sem}) punya logbook tetapi status '{d['status']}' → diterima")
            d["status"] = "diterima"
        if not jm:
            peringatan(f"Jam logbook {r.get('jam')!r} tidak terbaca → kosong ({lid})")
        ids[lid] += 1
        if lid and ids[lid] > 1:
            peringatan(f"Log-ID ganda {lid} → disimpan sebagai {lid}#{ids[lid]}")
            lid = f"{lid}#{ids[lid]}"
        link = (r.get("link bukti dokumentasi") or "").strip()
        if not re.match(r"^https?://\S+$", link):
            link = None
        hadir = re.search(r"\d+", r.get("jumlah mahasiswa hadir") or "")
        mg = re.sub(r"\D", "", r.get("minggu ke-") or "")
        jenis = "Tutor" if norm(r.get("praktikum/ tutor")).startswith("tutor") else "Praktikum"
        logs.append({"sem": sem, "kode": kd, "kelas": kls, "email": e, "tgl": t, "mg": int(mg) if mg and 1 <= int(mg) <= 6 else None,
                     "jm": jm, "js": js, "materi": materi[:3000], "jenis": jenis,
                     "hadir": int(hadir.group()) if hadir and int(hadir.group()) <= 1000 else None, "link": link,
                     "catatan": (r.get("catatan dosen") or "").strip() or None, "lid": lid or None, "ts": epoch13(lid)})
        sks = re.sub(r"\D", "", r.get("sks mk") or "")
        if sks and kd in katalog and not katalog[kd]["sks"]:
            katalog[kd]["sks"] = int(sks)

    # ---------------- reviu
    reviu = []
    for r in data["reviu"]:
        sem, kd, e = semester(r.get("semester")), kode_mk(r.get("kode mk")), kanon(email(r.get("email")), r.get("nim"))
        kls = (r.get("kelas") or "").strip().upper()
        isi = (r.get("reviu") or "").strip()
        if not (sem and kd and kls and e and isi):
            continue
        kelas_dari(sem, kd, r.get("nama mk"), kls, sumber="impor_reviu")
        catat_orang(e, r.get("nama"), r.get("nim"))
        d = daftar_dari(sem, kd, kls, e, "diterima", sumber="impor_reviu", hp=hp(r.get("no hp"), e), ts=awal_sem(sem))
        if d["status"] != "diterima":
            peringatan(f"{e} {kd} {kls} ({sem}) punya reviu tetapi status '{d['status']}' → diterima")
            d["status"] = "diterima"
        reviu.append({"sem": sem, "kode": kd, "kelas": kls, "email": e, "isi": isi[:2000]})

    # ---------------- THL
    pekerjaan = OrderedDict()  # (tahun, nama) → dict
    def pek(th, nm):
        nm = re.sub(r"\s+", " ", (nm or "").strip())
        if not nm or not th:
            return None
        key = (th, nm)
        if key not in pekerjaan:
            pekerjaan[key] = {"tahun": th, "nama": nm, "keb": None, "media": "media" in nm.lower(), "dosen": [], "emails": [], "nip": None}
        return pekerjaan[key]

    for r in data["thl_pekerjaan"]:
        th = angka(r.get("tahun"), 2100)
        p = pek(th, r.get("pekerjaan thl"))
        if not p:
            continue
        p["keb"] = angka(r.get("kebutuhan thl"), 50)
        ds = [(kode_dosen(r.get(f"dosen {i}")), email(r.get(f"email dosen {i}"))) for i in range(1, 6)]
        ds = [x for x in ds if x[0] or x[1]]
        p["dosen"] = [x[0] for x in ds]; p["emails"] = [x[1] for x in ds]
        nip = re.sub(r"\D", "", r.get("nip dosen 1") or "")
        p["nip"] = nip if len(nip) == 18 else None

    thl = OrderedDict()        # email → {nama, hp, panggilan, pekerjaan:set}
    for r in data["thl_anggota"]:
        e = email(r.get("email"))
        th = angka(r.get("tahun"), 2100)
        if not e:
            continue
        t = thl.setdefault(e, {"nama": re.sub(r",\s*[A-Z][A-Za-z.]*\.?(\s*[A-Z][A-Za-z.]*\.)*\s*$", "", r.get("nama") or "").strip() or e,
                               "hp": hp(r.get("no hp"), e), "panggilan": (r.get("nama panggilan") or "").strip() or None, "pek": []})
        for nm in re.split(r",\s+", r.get("pekerjaan") or ""):
            p = pek(th, nm)
            if p and (p["tahun"], p["nama"]) not in t["pek"]:
                t["pek"].append((p["tahun"], p["nama"]))

    thl_logs, tids = [], Counter()
    for r in data["thl_log"]:
        e = email(r.get("email"))
        th = angka(r.get("tahun"), 2100)
        p = pek(th, r.get("pekerjaan thl"))
        t = tgl(r.get("tanggal"), r.get("bulan"))
        jm, jp = jam1(r.get("jam masuk")), jam1(r.get("jam pulang"))
        lid = (r.get("log-id") or "").strip()
        akt = (r.get("pekerjaan/ aktivitas") or "").strip()
        if not (e and p and t and jm and jp and akt) or jp <= jm:
            peringatan(f"Logbook THL dilewati (data tidak lengkap/jam tidak valid): {lid or '-'} {r.get('email')!r} {r.get('tanggal')!r} {r.get('jam masuk')!r}-{r.get('jam pulang')!r}")
            continue
        if e not in thl:
            thl[e] = {"nama": (r.get("nama thl") or e).strip(), "hp": hp(r.get("no hp"), e), "panggilan": None, "pek": []}
            peringatan(f"THL {e} ada di logbook tetapi tidak di Daftar THL Terpilih → dibuat tanpa keanggotaan pekerjaan")
        if not p["dosen"]:
            ds = [kode_dosen(r.get(f"dosen{i}")) for i in range(1, 6)]
            p["dosen"] = [d for d in ds if d]; p["emails"] = [None] * len(p["dosen"])
        tids[lid] += 1
        if lid and tids[lid] > 1:
            lid = f"{lid}#{tids[lid]}"
        thl_logs.append({"email": e, "tahun": p["tahun"], "pek": p["nama"], "tgl": t, "jm": jm, "jp": jp, "akt": akt[:3000],
                         "lid": lid or None, "ts": epoch13(lid)})

    # ---------------- media
    def cocok_thl(teks):
        """'Mbak Sita, Natasha' → ([email…], 'sisa tak cocok')."""
        hasil, sisa = [], []
        for nm in re.split(r"\s*,\s*", teks or ""):
            nm0 = re.sub(r"^(mas|mbak|mba|kak|bu|pak)\s+", "", nm.strip(), flags=re.I).strip().lower()
            if not nm0:
                continue
            kandidat = []
            for e, t in thl.items():
                pg = re.sub(r"^(mas|mbak|mba|kak|bu|pak)\s+", "", (t["panggilan"] or ""), flags=re.I).strip().lower()
                tokens = [w.lower() for w in re.findall(r"[A-Za-z]+", t["nama"])]
                if nm0 == pg or nm0 in tokens:
                    kandidat.append(e)
            if len(kandidat) == 1:
                if kandidat[0] not in hasil:
                    hasil.append(kandidat[0])
            else:
                sisa.append(nm.strip())
        return hasil, (", ".join(sisa) or None)

    media = []
    for r in data["media"]:
        kode = (r.get("order id") or "").strip()
        judul = (r.get("judul") or "").strip()
        if not kode or not judul:
            continue
        t = tgl(r.get("tanggal order"), None, "dm")
        if not t:
            peringatan(f"Tanggal order {r.get('tanggal order')!r} tidak terbaca ({kode}) → 1 Jan tahun ini")
            t = date(date.today().year, 1, 1)
        st = STATUS_MEDIA.get(norm(r.get("status")), None)
        if not st:
            peringatan(f"Status media {r.get('status')!r} tidak dikenal ({kode}) → request")
            st = "request"
        de, dl = cocok_thl(r.get("desainer"))
        ce, cl = cocok_thl(r.get("pic"))
        if dl:
            peringatan(f"Desainer tidak cocok dengan THL ({kode}): {dl} → disimpan sebagai teks")
        if cl:
            peringatan(f"Copywriter tidak cocok dengan THL ({kode}): {cl} → disimpan sebagai teks")
        ms = []
        for x in re.split(r"\s*,\s*", r.get("medsos") or ""):
            v = MEDSOS.get(x.strip().lower())
            if v and v not in ms:
                ms.append(v)
        links = [x for x in re.split(r"\s*,\s*", r.get("link post publikasi") or "") if re.match(r"^https?://\S+$", x)]
        url = lambda x: x.strip() if re.match(r"^https?://\S+$", (x or "").strip()) else None
        detail = (r.get("detail konten") or "").strip()
        media.append({"kode": kode, "tgl": t, "pemberi": (r.get("pemberi tugas") or "").strip().upper()[:60] or "LAINNYA",
                      "jenis": (r.get("jenis konten") or "").strip()[:60] or "Lainnya", "judul": judul[:300], "detail": detail[:5000] or None,
                      "dok": url(r.get("link dokum")), "desain": url(r.get("link desain")), "de": de, "dl": dl, "ms": ms,
                      "ce": ce, "cl": cl, "caption": (r.get("caption") or "").strip() or None,
                      "rev": (r.get("pic#2") or "").strip().upper()[:60] or None, "cat": (r.get("catatan") or "").strip() or None,
                      "jadwal": tgl(r.get("jadwal publikasi"), None, "md"), "links": links, "st": st})

    # ================================================================== SQL
    o = []
    w = o.append
    w("-- =====================================================================")
    w("-- Impor data lama Sistem Asisten → schema sistemasisten (dibuat oleh tools/bangun_impor_sistemasisten.py)")
    w(f"-- Dibuat: {datetime.now(WIB).strftime('%d-%m-%Y %H:%M')} WIB · BERISI DATA PRIBADI: hapus file ini setelah dijalankan.")
    w("-- Jalankan SETELAH migrations/20261123000400_sistemasisten.sql. Aman dijalankan ulang (ON CONFLICT DO NOTHING).")
    w("-- =====================================================================")
    w("begin;")
    w("")
    w("-- periode")
    for s in sems:
        w(f"insert into sistemasisten.periode (nama, pendaftaran) values ({q(s)}, 'tutup') on conflict (nama) do nothing;")
    if aktif:
        w(f"update sistemasisten.periode set aktif = true, ditutup_at = coalesce(ditutup_at, now()) where nama = {q(aktif)}"
          f" and not exists (select 1 from sistemasisten.periode x where x.aktif);")
    w("")
    w("-- katalog mata kuliah")
    if katalog:
        vals = ",\n  ".join(f"({q(k)}, {q(v['nama'])}, {q(v['sks'])}, {q(v['semester'])})" for k, v in katalog.items())
        w("insert into sistemasisten.mata_kuliah (kode, nama, sks, semester)\nselect v.kode, v.nama, v.sks::smallint, v.smt::smallint from (values\n  "
          + vals + "\n) v(kode, nama, sks, smt)\non conflict (kode) do update set sks = coalesce(sistemasisten.mata_kuliah.sks, excluded.sks),"
          " semester = coalesce(sistemasisten.mata_kuliah.semester, excluded.semester);")
    w("")
    w("-- kelas")
    if kelas:
        vals = ",\n  ".join(f"({q(k['sem'])}, {q(k['kode'])}, {q(k['nama'] or k['kode'])}, {q(k['keb'])}, {q(k['kelas'])}, {q(k['hari'])},"
                            f" {q(k['jm'])}, {q(k['js'])}, {q(k['kk'])}, {q(k['ka'])}, {q(k['sumber'])})" for k in kelas.values())
        w("insert into sistemasisten.kelas (periode_id, kode_mk, nama_mk, kebutuhan, kelas, hari, jam_mulai, jam_selesai, kuota_kelas, kuota_asisten, status, sumber)\n"
          "select p.id, v.kode, v.nama, v.keb, v.kls, v.hari, v.jm::time, v.js::time, v.kk::smallint, v.ka::smallint, 'ditutup', v.sumber from (values\n  "
          + vals + "\n) v(sem, kode, nama, keb, kls, hari, jm, js, kk, ka, sumber)\njoin sistemasisten.periode p on p.nama = v.sem\n"
          "on conflict (periode_id, kode_mk, kelas) do nothing;")
        w(f"update sistemasisten.kelas k set status = 'dibuka' from sistemasisten.periode p where p.id = k.periode_id and p.nama = {q(aktif)} and k.sumber like 'impor%';")
        kd_rows = []
        for k in kelas.values():
            for i, (d, e) in enumerate(zip(k["dosen"], k["emails"] + [None] * 5), start=1):
                kd_rows.append(f"({q(k['sem'])}, {q(k['kode'])}, {q(k['kelas'])}, {q(d)}, {q(e)}, {i})")
        if kd_rows:
            w("-- dosen pengampu (kode dosen → core.dosen; cadangan email). Hanya untuk kelas yang belum punya pengampu.")
            w("insert into sistemasisten.kelas_dosen (kelas_id, orang_id, urutan)\nselect distinct on (k.id, d.orang_id) k.id, d.orang_id, v.u from (values\n  "
              + ",\n  ".join(kd_rows) + "\n) v(sem, kode, kls, kd, em, u)\n"
              "join sistemasisten.periode p on p.nama = v.sem\n"
              "join sistemasisten.kelas k on k.periode_id = p.id and k.kode_mk = v.kode and k.kelas = v.kls\n"
              "join lateral (select d.orang_id from core.dosen d join core.orang o on o.id = d.orang_id\n"
              "              where d.kode_dosen = v.kd or (v.em is not null and o.email = v.em) order by (d.kode_dosen = v.kd) desc limit 1) d on true\n"
              "where not exists (select 1 from sistemasisten.kelas_dosen x where x.kelas_id = k.id)\n"
              "order by k.id, d.orang_id, v.u\non conflict do nothing;")
    w("")
    w("-- mahasiswa yang belum terdaftar di core (dibuat agar riwayat pendaftaran tidak hilang; periksa laporan)")
    if orang:
        vals = ",\n  ".join(f"({q(e)}, {q(v['nama'])}, {q(v['nim'])})" for e, v in orang.items())
        w("insert into core.orang (email, nama, catatan)\nselect v.email, v.nama, 'Ditambahkan impor Sistem Asisten (pendaftar/asisten lama)' from (values\n  "
          + vals + "\n) v(email, nama, nim)\nwhere not exists (select 1 from core.orang o where o.email = v.email);")
        w("insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)\nselect o.id, v.nim, (2000 + left(v.nim, 2)::int)::smallint,"
          " case when v.nim like '%/TK/%' then 'S1' end from (values\n  " + vals + "\n) v(email, nama, nim)\n"
          "join core.orang o on o.email = v.email and o.catatan = 'Ditambahkan impor Sistem Asisten (pendaftar/asisten lama)'\n"
          "where v.nim is not null and not exists (select 1 from core.mahasiswa m where m.orang_id = o.id)\non conflict do nothing;")
    w("")
    w("-- pendaftaran")
    if daftar:
        vals = ",\n  ".join(f"({q(d['sem'])}, {q(d['kode'])}, {q(d['kelas'])}, {q(d['email'])}, {q(d['hp'])}, {q(d['nt'])}, {q(d['np'])},"
                            f" {q(d['status'])}, {q(d['sumber'])}, {q(d['reg'])}, {q(d['ts'])})" for d in daftar.values())
        w("insert into sistemasisten.pendaftaran (kelas_id, orang_id, no_hp, nilai_teori, nilai_praktikum, status, diputuskan_at, sumber, reg_lama, created_at)\n"
          "select k.id, o.id, v.hp, v.nt, v.np, v.st, case when v.st <> 'menunggu' then coalesce(v.ts::timestamptz, now()) end, v.sumber, v.reg,"
          " coalesce(v.ts::timestamptz, now()) from (values\n  " + vals + "\n) v(sem, kode, kls, email, hp, nt, np, st, sumber, reg, ts)\n"
          "join sistemasisten.periode p on p.nama = v.sem\n"
          "join sistemasisten.kelas k on k.periode_id = p.id and k.kode_mk = v.kode and k.kelas = v.kls\n"
          "join core.orang o on o.email = v.email\non conflict (kelas_id, orang_id) do nothing;")
    w("")
    w("-- logbook asisten")
    for i in range(0, len(logs), 400):
        part = logs[i:i + 400]
        vals = ",\n  ".join(f"({q(l['sem'])}, {q(l['kode'])}, {q(l['kelas'])}, {q(l['email'])}, {q(l['tgl'])}, {q(l['mg'])}, {q(l['jm'])},"
                            f" {q(l['js'])}, {q(l['materi'])}, {q(l['jenis'])}, {q(l['hadir'])}, {q(l['link'])}, {q(l['catatan'])}, {q(l['lid'])}, {q(l['ts'])})"
                            for l in part)
        w("insert into sistemasisten.logbook (pendaftaran_id, tanggal, minggu_ke, jam_mulai, jam_selesai, materi, jenis, jumlah_hadir, link_dokumentasi,"
          " catatan_dosen, sumber, log_lama, created_at)\n"
          "select d.id, v.tgl::date, v.mg::smallint, v.jm::time, v.js::time, v.materi, v.jenis, v.hadir::smallint, v.link, v.cat, 'impor', v.lid,"
          " coalesce(v.ts::timestamptz, v.tgl::date::timestamptz) from (values\n  " + vals + "\n) v(sem, kode, kls, email, tgl, mg, jm, js, materi, jenis, hadir, link, cat, lid, ts)\n"
          "join sistemasisten.periode p on p.nama = v.sem\n"
          "join sistemasisten.kelas k on k.periode_id = p.id and k.kode_mk = v.kode and k.kelas = v.kls\n"
          "join core.orang o on o.email = v.email\n"
          "join sistemasisten.pendaftaran d on d.kelas_id = k.id and d.orang_id = o.id\n"
          "where v.lid is null or not exists (select 1 from sistemasisten.logbook x where x.log_lama = v.lid);")
    w("")
    w("-- reviu dosen (Database Asisten)")
    if reviu:
        vals = ",\n  ".join(f"({q(r['sem'])}, {q(r['kode'])}, {q(r['kelas'])}, {q(r['email'])}, {q(r['isi'])})" for r in reviu)
        w("insert into sistemasisten.reviu (pendaftaran_id, isi, sumber)\nselect d.id, v.isi, 'impor' from (values\n  " + vals
          + "\n) v(sem, kode, kls, email, isi)\njoin sistemasisten.periode p on p.nama = v.sem\n"
          "join sistemasisten.kelas k on k.periode_id = p.id and k.kode_mk = v.kode and k.kelas = v.kls\n"
          "join core.orang o on o.email = v.email\njoin sistemasisten.pendaftaran d on d.kelas_id = k.id and d.orang_id = o.id\n"
          "on conflict (pendaftaran_id) do nothing;")
    w("")
    w("-- THL: pekerjaan, PIC dosen, anggota, profil, logbook")
    if pekerjaan:
        vals = ",\n  ".join(f"({p['tahun']}, {q(p['nama'])}, {q(p['keb'])}, {q(p['media'])})" for p in pekerjaan.values())
        w("insert into sistemasisten.thl_pekerjaan (tahun, nama, kebutuhan, media)\nselect v.th::smallint, v.nm, v.keb::smallint, v.media from (values\n  "
          + vals + "\n) v(th, nm, keb, media)\non conflict (tahun, nama) do nothing;")
        pd = []
        for p in pekerjaan.values():
            for i, (d, e) in enumerate(zip(p["dosen"], p["emails"] + [None] * 5), start=1):
                pd.append(f"({p['tahun']}, {q(p['nama'])}, {q(d)}, {q(e)}, {i})")
        if pd:
            w("insert into sistemasisten.thl_pekerjaan_dosen (pekerjaan_id, orang_id, urutan)\nselect distinct on (pk.id, d.orang_id) pk.id, d.orang_id, v.u from (values\n  "
              + ",\n  ".join(pd) + "\n) v(th, nm, kd, em, u)\njoin sistemasisten.thl_pekerjaan pk on pk.tahun = v.th and pk.nama = v.nm\n"
              "join lateral (select d.orang_id from core.dosen d join core.orang o on o.id = d.orang_id\n"
              "              where d.kode_dosen = v.kd or (v.em is not null and o.email = v.em) order by (d.kode_dosen = v.kd) desc limit 1) d on true\n"
              "order by pk.id, d.orang_id, v.u\non conflict do nothing;")
        nips = [(p["dosen"][0], p["nip"]) for p in pekerjaan.values() if p["dosen"] and p["dosen"][0] and p["nip"]]
        if nips:
            w("-- NIP ketua tim (untuk tanda tangan daftar hadir THL) — hanya mengisi yang masih kosong di core.dosen")
            w("update core.dosen d set nip = v.nip from (values " + ", ".join(f"({q(a)}, {q(b)})" for a, b in dict(nips).items())
              + ") v(kd, nip) where d.kode_dosen = v.kd and coalesce(d.nip, '') = '';")
    if thl:
        vals = ",\n  ".join(f"({q(e)}, {q(t['nama'])}, {q(t['panggilan'])}, {q(t['hp'])})" for e, t in thl.items())
        w("insert into core.orang (email, nama, catatan)\nselect v.email, v.nama, 'Ditambahkan impor Sistem Asisten (THL)' from (values\n  " + vals
          + "\n) v(email, nama, pg, hp)\nwhere not exists (select 1 from core.orang o where o.email = v.email);")
        w("-- tercatat sebagai THL bila bukan dosen/tendik/mahasiswa aktif (tendik media cukup lewat keanggotaan pekerjaan)")
        w("insert into core.thl (orang_id, no_hp, unit, status)\nselect o.id, v.hp, 'Sistem Asisten (THL)', 'Aktif' from (values\n  " + vals
          + "\n) v(email, nama, pg, hp)\njoin core.orang o on o.email = v.email\n"
          "where not exists (select 1 from core.dosen x where x.orang_id = o.id) and not exists (select 1 from core.tendik x where x.orang_id = o.id)\n"
          "  and not exists (select 1 from core.mahasiswa x where x.orang_id = o.id and x.status in ('Aktif',''))\non conflict (orang_id) do nothing;")
        w("insert into sistemasisten.thl_profil (orang_id, nama_panggilan, no_hp)\nselect o.id, v.pg, v.hp from (values\n  " + vals
          + "\n) v(email, nama, pg, hp)\njoin core.orang o on o.email = v.email\non conflict (orang_id) do nothing;")
        ang = [f"({q(e)}, {th}, {q(nm)})" for e, t in thl.items() for (th, nm) in t["pek"]]
        if ang:
            w("insert into sistemasisten.thl_anggota (pekerjaan_id, orang_id)\nselect pk.id, o.id from (values\n  " + ",\n  ".join(ang)
              + "\n) v(email, th, nm)\njoin core.orang o on o.email = v.email\njoin sistemasisten.thl_pekerjaan pk on pk.tahun = v.th and pk.nama = v.nm\n"
              "on conflict do nothing;")
    for i in range(0, len(thl_logs), 400):
        part = thl_logs[i:i + 400]
        vals = ",\n  ".join(f"({q(l['email'])}, {l['tahun']}, {q(l['pek'])}, {q(l['tgl'])}, {q(l['jm'])}, {q(l['jp'])}, {q(l['akt'])}, {q(l['lid'])}, {q(l['ts'])})"
                            for l in part)
        w("insert into sistemasisten.thl_logbook (orang_id, pekerjaan_id, tanggal, jam_masuk, jam_pulang, aktivitas, sumber, log_lama, created_at)\n"
          "select o.id, pk.id, v.tgl::date, v.jm::time, v.jp::time, v.akt, 'impor', v.lid, coalesce(v.ts::timestamptz, v.tgl::date::timestamptz) from (values\n  "
          + vals + "\n) v(email, th, nm, tgl, jm, jp, akt, lid, ts)\njoin core.orang o on o.email = v.email\n"
          "join sistemasisten.thl_pekerjaan pk on pk.tahun = v.th and pk.nama = v.nm\n"
          "where v.lid is null or not exists (select 1 from sistemasisten.thl_logbook x where x.log_lama = v.lid);")
    w("")
    w("-- tracker media")
    if media:
        vals = ",\n  ".join(
            f"({q(m['kode'])}, {q(m['tgl'])}, {q(m['pemberi'])}, {q(m['jenis'])}, {q(m['judul'])}, {q(m['detail'])}, {q(m['dok'])}, {q(m['desain'])},"
            f" {q(m['de'])}, {q(m['dl'])}, {q(m['ms'])}, {q(m['ce'])}, {q(m['cl'])}, {q(m['caption'])}, {q(m['rev'])}, {q(m['cat'])},"
            f" {q(m['jadwal'])}, {q(m['links'])}, {q(m['st'])})" for m in media)
        w("insert into sistemasisten.media_pesanan (kode, tanggal, pemberi, jenis_konten, judul, detail, link_dokumentasi, link_desain, desainer, desainer_lama,"
          " medsos, copywriter, copywriter_lama, caption, reviewer, catatan_qc, jadwal_publikasi, link_post, status, sumber)\n"
          "select v.kode, v.tgl::date, v.pemberi, v.jenis, v.judul, v.detail, v.dok, v.desain,\n"
          "       array(select o.id from unnest(v.de) with ordinality u(e, n) join core.orang o on o.email = u.e order by u.n), v.dl, v.ms,\n"
          "       array(select o.id from unnest(v.ce) with ordinality u(e, n) join core.orang o on o.email = u.e order by u.n), v.cl,\n"
          "       v.caption, v.rev, v.cat, v.jadwal::date, v.links, v.st, 'impor' from (values\n  " + vals
          + "\n) v(kode, tgl, pemberi, jenis, judul, detail, dok, desain, de, dl, ms, ce, cl, caption, rev, cat, jadwal, links, st)\n"
          "on conflict (kode) do nothing;")
    w("")
    w("-- aturan periode ditutup: semua pendaftar yang masih menunggu → ditolak otomatis")
    w("select private.sa_tolak_otomatis(p.id) as ditolak_otomatis from sistemasisten.periode p where p.aktif and p.pendaftaran = 'tutup';")
    w("")
    w("commit;")
    w("")
    w("-- Bila migrasi 20261123001000 (MK dari SIPORTO) sudah dijalankan: hubungkan kelas periode aktif ke penawaran SIPORTO")
    w("do $$ begin")
    w("  if to_regprocedure('private.sa_sinkron_siporto(uuid)') is not null then")
    w("    perform private.sa_sinkron_siporto(p.id) from sistemasisten.periode p where p.aktif;")
    w("  end if;")
    w("end $$;")
    w("")
    w("-- Ringkasan hasil")
    w("select (select count(*) from sistemasisten.periode) periode, (select count(*) from sistemasisten.kelas) kelas,"
      " (select count(*) from sistemasisten.kelas k where not exists (select 1 from sistemasisten.kelas_dosen x where x.kelas_id = k.id)) kelas_tanpa_pengampu,"
      " (select count(*) from sistemasisten.pendaftaran) pendaftaran, (select count(*) from sistemasisten.pendaftaran where status = 'diterima') diterima,"
      " (select count(*) from sistemasisten.logbook) logbook, (select count(*) from sistemasisten.reviu) reviu,"
      " (select count(*) from sistemasisten.thl_logbook) logbook_thl, (select count(*) from sistemasisten.media_pesanan) media;")

    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "17_impor_sistemasisten.sql"), "w", encoding="utf-8") as f:
        f.write("\n".join(o) + "\n")

    # ---------------- laporan
    st = Counter(d["status"] for d in daftar.values())
    kd_tak = Counter()
    for k in kelas.values():
        for d in k["dosen"]:
            if d:
                kd_tak[d] += 1
    nim_salah = ", ".join("%s (%s)" % (e, v["nim_asli"]) for e, v in orang.items() if not v["nim"])
    L = ["# Laporan impor Sistem Asisten", "", f"Dibuat {datetime.now(WIB).strftime('%d-%m-%Y %H:%M')} WIB dari `{DIR}`.", "",
         "## File dikenali", ""]
    L += [f"- {n} → **{j}** ({c} baris)" for n, j, c in dikenali]
    L += ["", "## Ringkasan", "",
          f"- Periode: {', '.join(sems) or '-'} (aktif: **{aktif or '-'}**, pendaftaran ditutup)",
          f"- Katalog MK: {len(katalog)} · kelas: {len(kelas)} (dari Daftar MK: {sum(1 for k in kelas.values() if k['sumber'] == 'impor')},"
          f" dibuat dari pendaftar/terpilih/logbook/reviu: {sum(1 for k in kelas.values() if k['sumber'] != 'impor')})",
          f"- Pendaftaran: {len(daftar)} (diterima {st['diterima']}, menunggu {st['menunggu']}, ditolak {st['ditolak']}) — sebelum tolak otomatis",
          f"- Mahasiswa/asisten unik: {len(orang)} (yang belum ada di core dibuat oleh SQL; NIM tidak valid: "
          f"{nim_salah or '-'})",
          f"- Logbook asisten: {len(logs)} · reviu: {len(reviu)}",
          f"- THL: {len(thl)} orang, {len(pekerjaan)} pekerjaan, {len(thl_logs)} logbook",
          f"- Tracker media: {len(media)} pesanan ({', '.join(f'{k} {v}' for k, v in Counter(m['st'] for m in media).items())})",
          f"- Kode dosen dipakai (harus ada di core.dosen): {', '.join(sorted(kd_tak))}",
          "", "## Catatan & peringatan", ""]
    L += [f"- {x}" for x in lap] or ["- (tidak ada)"]
    L += ["", "Setelah menjalankan SQL, cek hasil query terakhir (kelas_tanpa_pengampu = kelas yang kode dosennya tidak dikenal di core)."]
    with open(os.path.join(OUT, "laporan_impor_sistemasisten.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(L) + "\n")
    print("\n".join(L))


if __name__ == "__main__":
    main()
