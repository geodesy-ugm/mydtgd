#!/usr/bin/env python3
"""Bangun _impor_lokal/18_impor_siporto_*.sql + laporan_impor_siporto.md dari data SIPORTO lama (Google Sheets).

Pakai (dari folder D:\\MyDTGD):
    python supabase/tools/bangun_impor_siporto.py [sumber] [folder_keluaran]
    default sumber          = supabase/_impor_lokal/siporto        (folder CSV)
    default folder_keluaran = supabase/_impor_lokal

`sumber` boleh berupa:
  * FOLDER berisi CSV — unduh SETIAP TAB lewat File → Download → Comma Separated Values (.csv). Nama file bawaan Google
    sudah cukup (jenis dikenali dari nama spreadsheet + tab):
        Portofolio Prodi - S1.csv / - S2.csv / - S3.csv
        Portofolio Mahasiswa - S1.csv / - S2.csv / - S3.csv
        List MK DTGD - S1.csv / - S2.csv / - S3.csv
        Daftar Mata Kuliah dan Dosen Pengampu - S1.csv / - S2.csv / - S3.csv
        Pemetaan MK ke BoK - Sheet1.csv
  * FILE .json hasil unduhan Sheets API: {"prodi_S1": [[...]], "mhs_S1": ..., "listmk_S1": ..., "pengampu_S1": ..., "bok": ...}

Aturan (keputusan & temuan 23 Nov 2026):
  * Katalog MK kurikulum 2021 (S1-2021, S2-2021, S3-2021) = List MK DTGD (kode, nama, SKS, jumlah CPMK, CPL, pemetaan
    CPMK–PI) + Pemetaan MK ke BoK. Pemetaan CPMK–PI ditulis bebas di sheet ("1:b4, 2:g3", "3:e3;k2", "4;g1") → diurai
    sebagai urutan token angka (CPMK) dan kode PI. PI yang tidak ada di kurikulum dibuang (dilaporkan). CPL MK = kolom CPL
    ∪ CPL dari PI pemetaan.
  * Kode MK ganda di List MK diperbaiki memakai kode di sheet Dosen Pengampu untuk nama yang sama (mis. Survei Deformasi
    TKD214708 → TKD213623; S2 Sistem Informasi Pertanahan TKD227206 → TKD227106). MK tanpa kode → kode sementara TANPAKODE-…
  * Nama MK di sheet pengampu/portofolio dicocokkan ke katalog: nama (dinormalkan: huruf kecil, "&"→"dan",
    "Sistem Informasi Geografis"→"SIG", "Basisdata"→"Basis Data", "Multi Disiplin"→"Multidisiplin") → kode bila nama
    mirip → nama paling mirip (≥ 0,9). Tidak cocok → MK baru di katalog (dilaporkan). Kode di sheet pengampu SERING
    salah (mis. Hukum Laut TKD214715 = kode Praktikum SIG Terapan), jadi nama didahulukan.
  * Penawaran semester = sheet Dosen Pengampu ("2024 Gasal" → 2024-1, "2024 Genap" → 2024-2) + semua (MK, semester) yang
    punya portofolio. Dosen dicocokkan lewat kode dosen (core.dosen.kode_dosen), cadangan email.
  * Portofolio kelas = baris Portofolio Prodi (Tahun, Kelas, CPL, PI). Baris ganda (MK, tahun, kelas sama) → baris
    TERAKHIR (kiriman ulang).
  * Nilai PI mahasiswa = Portofolio Mahasiswa. Kolom "Tahun" baru terisi sejak 2025-2; tahun baris lama DISIMPULKAN:
      - kandidat = tahun portofolio prodi untuk (MK, kelas), dikurangi tahun yang sudah dipakai baris bertahun;
      - satu kandidat → langsung; beberapa kandidat → baris dibagi per blok kiriman (baris berdekatan ≤ 50 baris) lalu tiap blok
        (potongan ≤ 2 baris diserap ke blok terdekat; blok berdekatan berangkatan sama digabung) dipasangkan ke satu tahun sehingga "semester ke-" mahasiswa saat mengambil MK (dari angkatan NIM) paling konsisten
        antar-kiriman (acuan: median); satu NIM tidak boleh dua kali di kelas & tahun
        yang sama; tiap tahun kandidat harus terpakai; seri → blok yang lebih awal mendapat tahun lebih awal;
      - tanpa kandidat (Skripsi/Tesis dari SIPINTAS, dll.) → tahun baris sebelumnya di sheet.
    Baris mahasiswa tanpa portofolio prodi (mis. Pendidikan Agama 2025-2) → portofolio "impor_mhs" dengan capaian kelas =
    rerata nilai mahasiswa (dilaporkan).
  * Skripsi (S1) & Tesis (S2) ditandai sumber_sipintas: bila SIPINTAS punya nilai terkunci, portofolio mahasiswa memakai
    data SIPINTAS (lihat private.sp_baris_mhs); baris impor tetap disimpan sebagai cadangan.
  * NIM dinormalkan (spasi dibuang, "TK55301" → "TK/55301"); NIM tidak valid → baris dilewati (dilaporkan).
  * Aman dijalankan ulang: semua INSERT memakai ON CONFLICT DO NOTHING / kunci alami.
  * File nilai dipecah ±900 KB per file agar muat di SQL Editor Supabase; jalankan berurutan.
"""
import csv
import difflib
import itertools
import json
import os
import re
import sys
from collections import Counter, OrderedDict, defaultdict
from datetime import datetime

SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join("supabase", "_impor_lokal", "siporto")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join("supabase", "_impor_lokal")
JENJANG = ("S1", "S2", "S3")
KUR = {"S1": "S1-2021", "S2": "S2-2021", "S3": "S3-2021"}
PI = {
    "S1": {"a": 3, "b": 4, "c": 5, "d": 3, "e": 4, "f": 2, "g": 5, "h": 2, "i": 2, "j": 2, "k": 4},
    "S2": {"a": 3, "b": 4, "c": 3, "d": 5, "e": 2, "f": 4, "g": 5, "h": 4},
    "S3": {"a": 2, "b": 2, "c": 3, "d": 4, "e": 4, "f": 3, "g": 3, "h": 4},
}
PI_SET = {j: {f"{c}{n}" for c, k in m.items() for n in range(1, k + 1)} for j, m in PI.items()}
SIPINTAS = {("S1", "skripsi"): "skripsi", ("S2", "tesis"): "tesis"}
lap = []
stat = Counter()


def catat(t):
    lap.append(t)


# ------------------------------------------------------------------ baca sumber
def baca_sumber(src):
    if os.path.isfile(src) and src.lower().endswith(".json"):
        with open(src, encoding="utf-8") as f:
            return json.load(f)
    if not os.path.isdir(src):
        sys.exit(f"Sumber tidak ditemukan: {src}")
    out = {}
    pola = [("portofolio prodi", "prodi"), ("portofolio mahasiswa", "mhs"), ("list mk", "listmk"),
            ("dosen pengampu", "pengampu"), ("bok", "bok")]
    for fn in sorted(os.listdir(src)):
        if not fn.lower().endswith(".csv"):
            continue
        low = fn.lower()
        jenis = next((k for p, k in pola if p in low), None)
        if not jenis:
            print("  (dilewati) " + fn)
            continue
        with open(os.path.join(src, fn), encoding="utf-8-sig", newline="") as f:
            rows = list(csv.reader(f))
        if jenis == "bok":
            out["bok"] = rows
            continue
        m = re.search(r"-\s*(S[123])\b", fn, re.I)
        if not m:
            print("  (tab tak dikenal) " + fn)
            continue
        out[f"{jenis}_{m.group(1).upper()}"] = rows
    return out


# ------------------------------------------------------------------ normalisasi
def bersih(s):
    return re.sub(r"\s+", " ", str(s or "")).strip()


def norm(s):
    s = bersih(s).lower().replace("&", " dan ")
    s = re.sub(r"[‐-―\-]", " ", s)
    s = re.sub(r"[^a-z0-9 ]", " ", s)
    s = re.sub(r"\bsistem informasi geografis\b", "sig", s)
    s = re.sub(r"\bbasisdata\b", "basis data", s)
    s = re.sub(r"\bmulti disiplin\b", "multidisiplin", s)
    s = re.sub(r"\bsain\b", "sains", s)
    return re.sub(r"\s+", " ", s).strip()


def mirip(a, b):
    ta, tb = set(norm(a).split()), set(norm(b).split())
    jac = len(ta & tb) / max(1, len(ta | tb))
    return max(difflib.SequenceMatcher(None, norm(a), norm(b)).ratio(), jac)


def norm_kode(k):
    return re.sub(r"\s", "", str(k or "")).upper()


def norm_nim(n):
    n = re.sub(r"\s", "", str(n or "")).upper()
    m = re.fullmatch(r"(\d{2})/(\d{4,7})/([A-Z]{2,4})/?(\d{3,6})", n)
    if not m:
        return None
    return f"{m.group(1)}/{m.group(2)}/{m.group(3)}/{m.group(4)}"


def angka(v):
    v = str(v or "").strip().replace(",", ".")
    if v == "":
        return None
    try:
        x = float(v)
    except ValueError:
        return None
    return round(x, 2)


def semester_dari_label(t):
    m = re.match(r"^\s*(\d{4})\s*(Gasal|Ganjil|Genap)", str(t or ""), re.I)
    if not m:
        return None
    return f"{m.group(1)}-{1 if m.group(2).lower() in ('gasal', 'ganjil') else 2}"


def sem_ok(t):
    t = bersih(t)
    return t if re.fullmatch(r"(19|20)\d{2}-[12]", t) else None


def q(v):
    if v is None:
        return "null"
    return "'" + str(v).replace("'", "''") + "'"


def jlit(o):
    s = json.dumps(o, ensure_ascii=False, separators=(",", ":"))
    tag = "$j$"
    assert tag not in s
    return f"{tag}{s}{tag}::jsonb"


# ------------------------------------------------------------------ pemetaan CPMK–PI
def urai_pemetaan(teks, jen, kode):
    hasil = OrderedDict()
    cur = None
    buang = []
    for tok in re.findall(r"\d+|[a-z]\d+", str(teks or "").lower()):
        if tok.isdigit():
            cur = int(tok)
            hasil.setdefault(cur, [])
        elif cur is not None:
            if tok in PI_SET[jen]:
                if tok not in hasil[cur]:
                    hasil[cur].append(tok)
            else:
                buang.append(tok)
    if buang:
        catat(f"Pemetaan {jen} {kode}: PI tidak dikenal dibuang: {', '.join(buang)} (teks asli: \"{bersih(teks)}\")")
    return hasil


# ------------------------------------------------------------------ katalog
class Katalog:
    def __init__(self):
        self.mk = {j: [] for j in JENJANG}          # list dict

    def cari_nama(self, jen, nama):
        n = norm(nama)
        for m in self.mk[jen]:
            if norm(m["nama"]) == n:
                return m
        return None

    def cocokkan(self, jen, kode, nama, sumber):
        """nama → kode (bila nama mirip) → nama paling mirip ≥ 0,9 → MK baru."""
        m = self.cari_nama(jen, nama)
        if m:
            return m
        kode = norm_kode(kode)
        for m in self.mk[jen]:
            if kode and m["kode"] == kode and mirip(m["nama"], nama) >= 0.5:
                catat(f"Cocok lewat kode ({sumber}): \"{bersih(nama)}\" [{kode}] → \"{m['nama']}\"")
                m.setdefault("alias", set()).add(bersih(nama))
                return m
        best = max(self.mk[jen], key=lambda m: difflib.SequenceMatcher(None, norm(m["nama"]), norm(nama)).ratio(), default=None)
        if best and difflib.SequenceMatcher(None, norm(best["nama"]), norm(nama)).ratio() >= 0.9:
            catat(f"Cocok lewat kemiripan nama ({sumber}): \"{bersih(nama)}\" → \"{best['nama']}\" [{best['kode']}]")
            return best
        # MK baru
        kd = kode if kode and re.fullmatch(r"[A-Z0-9][A-Z0-9_.-]{2,23}", kode) and not any(x["kode"] == kode for x in self.mk[jen]) \
            else f"TANPAKODE-{jen}-{len(self.mk[jen]) + 1:02d}"
        m = dict(kode=kd, nama=bersih(nama), sks=None, jumlah_cpmk=None, cpl=[], cpmk={}, bok=[], baru=True,
                 catatan=f"Dibuat saat impor: tidak ada di List MK DTGD ({sumber}).")
        self.mk[jen].append(m)
        catat(f"**MK baru** di katalog {KUR[jen]}: {kd} \"{bersih(nama)}\" (dari {sumber}{', kode sheet ' + kode if kode and kd != kode else ''})")
        stat["mk_baru"] += 1
        return m


def bangun_katalog(d):
    K = Katalog()
    # kode dari sheet pengampu per nama (untuk memperbaiki kode ganda di List MK)
    kode_pengampu = defaultdict(Counter)
    for jen in JENJANG:
        for r in d.get(f"pengampu_{jen}", [])[2:]:
            if len(r) >= 4 and semester_dari_label(r[1]):
                kode_pengampu[(jen, norm(r[3]))][norm_kode(r[2])] += 1
    for jen in JENJANG:
        rows = d.get(f"listmk_{jen}", [])
        if not rows:
            continue
        h = [bersih(x).lower() for x in rows[0]]
        ix = {k: h.index(k) for k in ("kode mk", "nama mk", "sks", "jumlah cpmk", "cpl", "pemetaan cpmk-pi") if k in h}
        for r in rows[1:]:
            r = r + [""] * (len(h) - len(r))
            nama = bersih(r[ix["nama mk"]])
            if not nama:
                continue
            kode = norm_kode(r[ix["kode mk"]])
            pem = urai_pemetaan(r[ix["pemetaan cpmk-pi"]], jen, kode or nama)
            cpl = sorted({c.strip().lower() for c in re.split(r"[,;\s]+", r[ix["cpl"]]) if c.strip().lower() in PI[jen]})
            cpl_pem = sorted({p[0] for v in pem.values() for p in v})
            if set(cpl_pem) - set(cpl):
                catat(f"CPL {jen} {kode} {nama}: kolom CPL \"{bersih(r[ix['cpl']])}\" tidak memuat CPL dari pemetaan ({', '.join(sorted(set(cpl_pem) - set(cpl)))}) → digabung.")
            jml = angka(r[ix["jumlah cpmk"]])
            if pem and jml and int(jml) != max(pem):
                catat(f"Jumlah CPMK {jen} {kode} {nama}: kolom = {int(jml)}, pemetaan sampai CPMK {max(pem)} → dipakai {max(int(jml), max(pem))}.")
                jml = max(int(jml), max(pem))
            K.mk[jen].append(dict(kode=kode, nama=nama, sks=int(angka(r[ix["sks"]])) if angka(r[ix["sks"]]) is not None else None,
                                  jumlah_cpmk=int(jml) if jml else (max(pem) if pem else None),
                                  cpl=sorted(set(cpl) | set(cpl_pem)), cpmk=pem, bok=[], baru=False, catatan=None))
        # Kode resmi: kode yang dipakai sheet Dosen Pengampu untuk nama MK itu (sheet pengampu & peta kurikulum 2026
        # konsisten; List MK DTGD bergeser satu angka untuk beberapa MK, mis. Survei GNSS TKD213506 → TKD213505).
        # Satu kode hanya diberikan ke nama yang paling sering memakainya (seri → tidak dipakai).
        pemilik = defaultdict(Counter)
        for (j2, nm), cnt in kode_pengampu.items():
            if j2 == jen:
                for kd, c in cnt.items():
                    pemilik[kd][nm] += c
        menang = {}
        for kd, cnt in pemilik.items():
            top = cnt.most_common(2)
            if kd and (len(top) == 1 or top[0][1] > top[1][1]):
                menang.setdefault(top[0][0], []).append((top[0][1], kd))
        dipakai = Counter(m["kode"] for m in K.mk[jen])
        for m in K.mk[jen]:
            pil = sorted(menang.get(norm(m["nama"]), []), reverse=True)
            if pil and pil[0][1] != m["kode"]:
                baru = pil[0][1]
                lain = [x for x in K.mk[jen] if x is not m and x["kode"] == baru and norm(x["nama"]) in menang and any(k == baru for _, k in menang[norm(x["nama"])])]
                if not lain:
                    catat(f"**Kode diperbaiki** {jen} \"{m['nama']}\": {m['kode'] or '(kosong)'} → {baru} (kode di sheet Dosen Pengampu; List MK DTGD berbeda).")
                    stat["kode_diperbaiki"] += 1
                    dipakai[m["kode"]] -= 1
                    m["kode_list"] = m["kode"]
                    m["kode"] = baru
                    dipakai[baru] += 1
        # sisa bentrok: MK yang kodenya kini dipakai MK lain → kembali ke kode List bila bebas, selain itu akhiran -2
        for m in K.mk[jen]:
            sama = [x for x in K.mk[jen] if x["kode"] == m["kode"]]
            if m["kode"] and len(sama) == 1:
                continue
            if m["kode"] and sama[0] is m and not any(x.get("kode_list") for x in sama[1:]):
                pass
            asal = m["kode"]
            if not asal:
                m["kode"] = f"TANPAKODE-{jen}-{K.mk[jen].index(m) + 1:02d}"
                m["catatan"] = "Kode MK kosong di List MK DTGD — isi kode resmi di Kelola → Mata Kuliah."
                catat(f"**Tanpa kode** {jen} \"{m['nama']}\" → {m['kode']}.")
                continue
            if m.get("kode_list"):
                continue      # pemenang kode resmi
            if sama[0] is m and not any(x.get("kode_list") == asal or x.get("kode_list") is None and x is not m for x in sama if x is not m):
                continue
            m["kode"] = f"{asal}-2"
            while any(x["kode"] == m["kode"] for x in K.mk[jen] if x is not m):
                m["kode"] += "X"
            m["catatan"] = f"Kode {asal} di List MK DTGD dipakai MK lain — periksa kode resmi."
            catat(f"**Kode ganda** {jen} \"{m['nama']}\": {asal} dipakai MK lain → sementara {m['kode']} (perbaiki di Kelola → Mata Kuliah).")
        for m in K.mk[jen]:
            sp = SIPINTAS.get((jen, norm(m["nama"])))
            if sp:
                m["sumber_sipintas"] = sp
    # BoK (S1)
    rows = d.get("bok", [])
    if rows:
        h = rows[0]
        for r in rows[1:]:
            r = r + [""] * (len(h) - len(r))
            if not bersih(r[1]):
                continue
            m = K.cocokkan("S1", r[0], r[1], "Pemetaan MK ke BoK")
            for ci in range(3, len(h)):
                bid = re.sub(r"^BoK:\s*", "", bersih(h[ci]))
                for part in re.split(r";", r[ci] or ""):
                    mm = re.match(r"^\s*(.+?)\s*:\s*([\d.,]+)\s*$", part)
                    if mm:
                        m["bok"].append(dict(bidang=bid, sub=bersih(mm.group(1)), bobot=angka(mm.group(2))))
            if m.get("baru") is False and angka(r[2]) is not None and m.get("sks") is None:
                m["sks"] = int(angka(r[2]))
    return K


# ------------------------------------------------------------------ penawaran (sheet pengampu)
def bangun_penawaran(d, K):
    pen = OrderedDict()   # (jen, semester, kode) → dict(mk, dosen[list kode/email])
    for jen in JENJANG:
        for r in d.get(f"pengampu_{jen}", [])[2:]:
            if len(r) < 4 or not semester_dari_label(r[1]) or not bersih(r[3]):
                continue
            sem = semester_dari_label(r[1])
            m = K.cocokkan(jen, r[2], r[3], f"Dosen Pengampu {jen} {r[1]}")
            r = r + [""] * (10 - len(r))
            dosen = []
            for i in range(3):
                kd = bersih(r[4 + i]).upper()
                em = bersih(r[7 + i]).lower()
                if kd:
                    dosen.append(kd)
                elif "@" in em:
                    dosen.append(em)
            key = (jen, sem, m["kode"])
            if key in pen:
                catat(f"Penawaran ganda {jen} {sem} {m['kode']} {m['nama']} di sheet pengampu → digabung.")
                for x in dosen:
                    if x not in pen[key]["dosen"]:
                        pen[key]["dosen"].append(x)
            else:
                pen[key] = dict(jen=jen, sem=sem, mk=m, dosen=dosen)
    return pen


# ------------------------------------------------------------------ portofolio prodi
def bangun_prodi(d, K):
    porto = OrderedDict()   # (jen, sem, kode, kelas) → dict(cpl{}, pi{}, sumber)
    for jen in JENJANG:
        rows = d.get(f"prodi_{jen}", [])
        if not rows:
            continue
        h = [bersih(x) for x in rows[0]]
        cpl_cols = [i for i, x in enumerate(h) if re.fullmatch(r"[a-k]", x)]
        pi_cols = [i for i, x in enumerate(h) if re.fullmatch(r"[a-k]\d", x)]
        for n, r in enumerate(rows[1:], start=2):
            r = r + [""] * (len(h) - len(r))
            nama, sem, kelas = bersih(r[1]), sem_ok(r[2]), bersih(r[3]).upper()
            if not nama:
                continue
            if not sem or not re.fullmatch(r"[A-Z0-9]{1,5}", kelas or ""):
                catat(f"Portofolio Prodi {jen} baris {n}: tahun/kelas tidak valid ({r[2]!r}, {r[3]!r}) → dilewati.")
                continue
            m = K.cocokkan(jen, r[0], nama, f"Portofolio Prodi {jen}")
            key = (jen, sem, m["kode"], kelas)
            if key in porto:
                catat(f"Portofolio Prodi {jen} ganda: {m['nama']} {sem} kelas {kelas} → baris {n} (terakhir) dipakai.")
                stat["prodi_ganda"] += 1
            cpl = {h[i]: angka(r[i]) for i in cpl_cols if angka(r[i]) is not None}
            pi = {h[i]: angka(r[i]) for i in pi_cols if angka(r[i]) is not None and h[i] in PI_SET[jen]}
            porto[key] = dict(jen=jen, sem=sem, mk=m, kelas=kelas, cpl=cpl, pi=pi, sumber="impor", baris=n)
    return porto


# ------------------------------------------------------------------ penyimpulan tahun baris mahasiswa
def sem_index(sem, ang):
    y, s = int(sem[:4]), int(sem[5])
    return (y - ang) * 2 + s


def simpulkan_tahun(rows_key, kand, kode, jen):
    """rows_key: list (idx, nim, ang). Kembalikan {idx: semester}."""
    if len(kand) == 1:
        return {r[0]: kand[0] for r in rows_key}
    # blok kiriman: baris berurutan; potongan ≤ 2 baris (kelas lain berselang-seling / mengulang) diserap ke blok
    # terdekat (≤ 50 baris); blok bersebelahan (≤ 50 baris) dengan angkatan dominan sama digabung.
    runs = []
    for r in rows_key:
        if runs and r[0] - runs[-1][-1][0] == 1:
            runs[-1].append(r)
        else:
            runs.append([r])

    def dom(run):
        return Counter(x[2] for x in run).most_common(1)[0][0]

    def jarak(i):
        return runs[i + 1][0][0] - runs[i][-1][0]
    ubah = True
    while ubah and len(runs) > 1:
        ubah = False
        for i in range(len(runs)):
            if len(runs[i]) <= 2:
                kiri = jarak(i - 1) if i > 0 else 10 ** 9
                kanan = jarak(i) if i < len(runs) - 1 else 10 ** 9
                if min(kiri, kanan) <= 50:
                    j = i - 1 if kiri <= kanan else i
                    runs[j:j + 2] = [runs[j] + runs[j + 1]]
                    ubah = True
                    break
        if ubah:
            continue
        for i in range(len(runs) - 1):
            if jarak(i) <= 50 and dom(runs[i]) == dom(runs[i + 1]):
                runs[i:i + 2] = [runs[i] + runs[i + 1]]
                ubah = True
                break
    while len(runs) > 7:
        best = min(range(len(runs) - 1), key=jarak)
        runs[best:best + 2] = [runs[best] + runs[best + 1]]
    kand = sorted(kand)
    terbaik = None
    for pilih in itertools.product(range(len(kand)), repeat=len(runs)):
        sems = [kand[p] for p in pilih]
        nilai_s = [(sem_index(sems[i], x[2]), x) for i, run in enumerate(runs) for x in run]
        # semester-ke mahasiswa saat mengambil MK harus konsisten antar-angkatan (median sebagai acuan)
        vs = sorted(v for v, _ in nilai_s)
        t = vs[len(vs) // 2]
        biaya = sum(min(abs(v - t), 2) for v, _ in nilai_s)
        if len(runs) >= len(kand):
            biaya += 1000 * (len(kand) - len(set(pilih)))
        # NIM sama tidak boleh dua kali pada kelas & tahun yang sama
        seen = set()
        for i, run in enumerate(runs):
            for x in run:
                k = (sems[i], x[1])
                if k in seen:
                    biaya += 10 ** 6
                seen.add(k)
        inversi = sum(1 for i in range(len(runs)) for j in range(i + 1, len(runs)) if pilih[i] > pilih[j])
        biaya += 0.001 * inversi
        if terbaik is None or biaya < terbaik[0]:
            terbaik = (biaya, sems)
    out = {}
    for i, run in enumerate(runs):
        for x in run:
            out[x[0]] = terbaik[1][i]
    return out


def bangun_mahasiswa(d, K, porto):
    nilai = OrderedDict()   # (jen, sem, kode, kelas) → {nim: {pi: v}}
    mhs = {}                # nim → (nama, jen)
    for jen in JENJANG:
        rows = d.get(f"mhs_{jen}", [])
        if not rows:
            continue
        h = [bersih(x) for x in rows[0]]
        hl = [x.lower() for x in h]
        iT = hl.index("tahun") if "tahun" in hl else None
        pi_cols = [i for i, x in enumerate(h) if re.fullmatch(r"[a-k]\d", x)]
        cand = defaultdict(set)
        for (j, sem, kode, kelas) in porto:
            if j == jen:
                cand[(kode, kelas)].add(sem)
        data = []     # (idx, mk, kelas, nim, nama, sem|None, pi{})
        for n, r in enumerate(rows[1:], start=2):
            r = r + [""] * (len(h) - len(r))
            nama_mk, kelas = bersih(r[1]), bersih(r[2]).upper()
            if not nama_mk:
                continue
            nim = norm_nim(r[3])
            if not nim:
                catat(f"Portofolio Mahasiswa {jen} baris {n}: NIM \"{r[3]}\" tidak valid → dilewati.")
                stat["nim_invalid"] += 1
                continue
            if nim != re.sub(r"\s", "", r[3]).upper():
                catat(f"NIM dinormalkan: \"{r[3]}\" → {nim}")
            m = K.cocokkan(jen, r[0], nama_mk, f"Portofolio Mahasiswa {jen}")
            pi = {h[i]: angka(r[i]) for i in pi_cols if angka(r[i]) is not None and h[i] in PI_SET[jen]}
            aneh = {k: v for k, v in pi.items() if v < 0 or v > 100}
            if aneh:
                stat["nilai_di_luar_0_100"] += len(aneh)
                catat(f"Nilai di luar 0–100 (disimpan apa adanya) {jen} baris {n} {nim} {nama_mk}: " + ", ".join(f"{k}={v}" for k, v in aneh.items()))
            sem = sem_ok(r[iT]) if iT is not None else None
            data.append([n, m, kelas or "A", nim, bersih(r[4]), sem, pi])
            mhs[nim] = (bersih(r[4]) or mhs.get(nim, ("", ""))[0], jen)
        # kelompok per (MK, kelas)
        grup = defaultdict(list)
        for x in data:
            grup[(x[1]["kode"], x[2])].append(x)
        for (kode, kelas), xs in grup.items():
            eksplisit = {x[5] for x in xs if x[5]}
            kand = sorted(cand.get((kode, kelas), set()) - eksplisit) or sorted(cand.get((kode, kelas), set()))
            tanpa = [x for x in xs if not x[5]]
            if not tanpa:
                continue
            if not kand:
                continue     # diisi belakangan dari baris sebelumnya
            hasil = simpulkan_tahun([(x[0], x[3], 2000 + int(x[3][:2])) for x in tanpa], kand, kode, jen)
            for x in tanpa:
                x[5] = hasil[x[0]]
            if len(kand) > 1:
                ring = Counter(x[5] for x in tanpa)
                catat(f"Tahun disimpulkan {jen} {xs[0][1]['nama']} kelas {kelas}: " + ", ".join(f"{s} ({c} baris)" for s, c in sorted(ring.items())))
                stat["tahun_disimpulkan_ambigu"] += len(tanpa)
            else:
                stat["tahun_disimpulkan_unik"] += len(tanpa)
        # tanpa kandidat → tahun baris sebelumnya
        data.sort(key=lambda x: x[0])
        prev = None
        for x in data:
            if x[5]:
                prev = x[5]
            else:
                x[5] = prev
                stat["tahun_dari_baris_sebelumnya"] += 1
                catat(f"Tahun {jen} baris {x[0]} ({x[1]['nama']} {x[2]}, {x[3]}) tanpa portofolio prodi → {prev} (baris sebelumnya).")
        for x in data:
            if not x[5]:
                stat["tanpa_tahun"] += 1
                continue
            key = (jen, x[5], x[1]["kode"], x[2])
            if x[3] in nilai.setdefault(key, {}):
                stat["mhs_ganda"] += 1
            nilai[key][x[3]] = x[6]
            if key not in porto:
                porto[key] = dict(jen=jen, sem=x[5], mk=x[1], kelas=x[2], cpl={}, pi={}, sumber="impor_mhs", baris=None)
    # capaian kelas untuk portofolio impor_mhs = rerata nilai mahasiswa
    for key, p in porto.items():
        if p["sumber"] != "impor_mhs":
            continue
        isi = nilai.get(key, {})
        tot = defaultdict(list)
        for v in isi.values():
            for k, x in v.items():
                tot[k].append(x)
        p["pi"] = {k: round(sum(v) / len(v), 2) for k, v in tot.items()}
        cp = defaultdict(list)
        for k, v in p["pi"].items():
            cp[k[0]].append(v)
        p["cpl"] = {k: round(sum(v) / len(v), 2) for k, v in cp.items()}
        catat(f"Portofolio kelas dibuat dari nilai mahasiswa (tidak ada di Portofolio Prodi): {p['jen']} {p['mk']['nama']} {p['sem']} kelas {p['kelas']} ({len(isi)} mahasiswa).")
        stat["porto_impor_mhs"] += 1
    return nilai, mhs


# ------------------------------------------------------------------ tulis SQL
def tulis(d):
    K = bangun_katalog(d)
    pen = bangun_penawaran(d, K)
    porto = bangun_prodi(d, K)
    nilai, mhs = bangun_mahasiswa(d, K, porto)
    os.makedirs(OUT, exist_ok=True)
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
    kepala = ("-- =====================================================================\n"
              f"-- MyDTGD v2.0 — IMPOR DATA SIPORTO {{bag}} (dibuat {stamp} oleh supabase/tools/bangun_impor_siporto.py)\n"
              "-- BERISI DATA PRIBADI (NIM, nama & nilai mahasiswa). Jangan di-commit/upload; hapus setelah dijalankan.\n"
              "-- Jalankan SETELAH migrations/20261123000600_siporto.sql, BERURUTAN 18_…_1 → 18_…_N (SQL Editor → tempel → Run).\n"
              "-- Aman dijalankan ulang (ON CONFLICT DO NOTHING).\n"
              "-- =====================================================================\n")
    files = []

    # ---------- 1: katalog + penawaran + pengampu
    mk_rows = []
    for jen in JENJANG:
        for m in K.mk[jen]:
            mk_rows.append(dict(k=KUR[jen], kode=m["kode"], nama=m["nama"], sks=m["sks"], jml=m["jumlah_cpmk"], cpl=m["cpl"],
                                sp=m.get("sumber_sipintas"), cat=m.get("catatan"), alias=sorted(m.get("alias", []))))
    cpmk_rows = [dict(k=KUR[j], kode=m["kode"], no=no, pi=pis) for j in JENJANG for m in K.mk[j] for no, pis in m["cpmk"].items()]
    bok_rows = [dict(k=KUR[j], kode=m["kode"], b=b["bidang"], s=b["sub"], w=b["bobot"]) for j in JENJANG for m in K.mk[j] for b in m["bok"] if b["bobot"]]
    pen_set = OrderedDict()
    for (jen, sem, kode), p in pen.items():
        pen_set[(jen, sem, kode)] = p["dosen"]
    for (jen, sem, kode, kelas), p in porto.items():
        pen_set.setdefault((jen, sem, kode), [])
    pen_rows = [dict(k=KUR[j], kode=kd, s=s, d=ds) for (j, s, kd), ds in pen_set.items()]
    sql = [kepala.replace("{bag}", "1/N: KATALOG MK, PENAWARAN, PENGAMPU"), "begin;\n"]
    sql.append(f"""-- {len(mk_rows)} mata kuliah kurikulum 2021 (S1/S2/S3)
insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks, jumlah_cpmk, cpl, sumber_sipintas, catatan, sumber)
select x.k, x.kode, x.nama, x.sks, x.jml, array(select jsonb_array_elements_text(x.cpl)), x.sp,
       nullif(concat_ws(' ', x.cat, case when jsonb_array_length(x.alias) > 0 then 'Nama lain di sheet: ' || (select string_agg(a, '; ') from jsonb_array_elements_text(x.alias) a) end), ''),
       'impor'
from jsonb_to_recordset({jlit(mk_rows)}) as x(k text, kode text, nama text, sks int, jml int, cpl jsonb, sp text, cat text, alias jsonb)
on conflict (kurikulum_id, kode) do nothing;

-- pemetaan CPMK → PI
insert into siporto.mk_cpmk (mk_id, nomor, pi)
select m.id, x.no, array(select jsonb_array_elements_text(x.pi))
from jsonb_to_recordset({jlit(cpmk_rows)}) as x(k text, kode text, no int, pi jsonb)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
on conflict (mk_id, nomor) do nothing;

-- PI MK (gabungan pemetaan CPMK)
insert into siporto.mk_pi (mk_id, pi)
select distinct c.mk_id, unnest(c.pi) from siporto.mk_cpmk c join siporto.mata_kuliah m on m.id = c.mk_id and m.sumber = 'impor'
on conflict do nothing;

-- Body of Knowledge
insert into siporto.bok (mk_id, bidang, sub, bobot)
select m.id, x.b, x.s, x.w
from jsonb_to_recordset({jlit(bok_rows)}) as x(k text, kode text, b text, s text, w numeric)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
on conflict do nothing;

-- {len(pen_rows)} penawaran semester (sheet Dosen Pengampu + semua MK×semester yang punya portofolio)
insert into siporto.penawaran (semester, mk_id, sumber)
select x.s, m.id, 'impor'
from jsonb_to_recordset({jlit(pen_rows)}) as x(k text, kode text, s text, d jsonb)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
on conflict (semester, mk_id) do nothing;

insert into siporto.pengampu (penawaran_id, orang_id, urutan)
select w.id, dd.orang_id, row_number() over (partition by w.id order by u.n)
from jsonb_to_recordset({jlit(pen_rows)}) as x(k text, kode text, s text, d jsonb)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
join siporto.penawaran w on w.semester = x.s and w.mk_id = m.id
cross join lateral jsonb_array_elements_text(x.d) with ordinality u(v, n)
join lateral (select d.orang_id from core.dosen d join core.orang o on o.id = d.orang_id
              where d.kode_dosen = upper(u.v) or o.email = lower(u.v) limit 1) dd on true
where not exists (select 1 from siporto.pengampu g where g.penawaran_id = w.id)
on conflict do nothing;

-- kode/email dosen pengampu yang tidak dikenal (periksa hasil ini setelah Run)
select x.s as semester, x.kode, u.v as dosen_tidak_dikenal
from jsonb_to_recordset({jlit(pen_rows)}) as x(k text, kode text, s text, d jsonb)
cross join lateral jsonb_array_elements_text(x.d) u(v)
where not exists (select 1 from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = upper(u.v) or o.email = lower(u.v));
""")
    sql.append("commit;\n")
    files.append(("18_impor_siporto_1_katalog.sql", "".join(sql)))

    # ---------- 2: portofolio kelas + capaian + register mahasiswa
    po_rows = [dict(k=KUR[p["jen"]], kode=p["mk"]["kode"], s=p["sem"], c=p["kelas"], src=p["sumber"],
                    n=len(nilai.get(key, {})) or None, cpl=p["cpl"], pi=p["pi"]) for key, p in porto.items()]
    mh_rows = [dict(n=nim, a=v[0] or "(tanpa nama)", j=v[1]) for nim, v in sorted(mhs.items())]
    sql = [kepala.replace("{bag}", "2/N: PORTOFOLIO KELAS & MAHASISWA"), "begin;\n"]
    sql.append(f"""-- {len(po_rows)} portofolio kelas (capaian CPL & PI dari Portofolio Prodi lama)
insert into siporto.portofolio (penawaran_id, kelas, cpl, jumlah_mahasiswa, sumber, created_at)
select w.id, x.c, array(select jsonb_object_keys(x.cpl) order by 1), x.n, x.src,
       make_timestamptz(left(x.s, 4)::int + case when right(x.s, 1) = '1' then 0 else 1 end, case when right(x.s, 1) = '1' then 12 else 6 end, 28, 12, 0, 0, 'Asia/Jakarta')
from jsonb_to_recordset({jlit(po_rows)}) as x(k text, kode text, s text, c text, src text, n int, cpl jsonb, pi jsonb)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
join siporto.penawaran w on w.semester = x.s and w.mk_id = m.id
on conflict (penawaran_id, kelas) do nothing;

insert into siporto.capaian_kelas (portofolio_id, jenis, kode, nilai)
select p.id, e.jenis, e.kode, e.nilai
from jsonb_to_recordset({jlit(po_rows)}) as x(k text, kode text, s text, c text, src text, n int, cpl jsonb, pi jsonb)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
join siporto.penawaran w on w.semester = x.s and w.mk_id = m.id
join siporto.portofolio p on p.penawaran_id = w.id and p.kelas = x.c and p.sumber in ('impor','impor_mhs')
cross join lateral (select 'cpl' jenis, key kode, value::numeric nilai from jsonb_each_text(x.cpl)
                    union all select 'pi', key, value::numeric from jsonb_each_text(x.pi)) e
on conflict do nothing;

-- {len(mh_rows)} mahasiswa (register SIPORTO; termasuk alumni)
insert into siporto.mahasiswa (nim, nama, jenjang)
select x.n, x.a, x.j from jsonb_to_recordset({jlit(mh_rows)}) as x(n text, a text, j text)
on conflict (nim) do nothing;
""")
    sql.append("commit;\n")
    files.append(("18_impor_siporto_2_portofolio.sql", "".join(sql)))

    # ---------- 3..N: nilai PI mahasiswa (dipecah)
    blok, ukuran, bagian = [], 0, []
    for key, isi in nilai.items():
        jen, sem, kode, kelas = key
        r = dict(k=KUR[jen], kode=kode, s=sem, c=kelas, m=[[nim, v] for nim, v in isi.items()])
        s = len(json.dumps(r, ensure_ascii=False))
        if ukuran + s > 880_000 and blok:
            bagian.append(blok)
            blok, ukuran = [], 0
        blok.append(r)
        ukuran += s
    if blok:
        bagian.append(blok)
    total_nilai = sum(len(v) for isi in nilai.values() for v in isi.values())
    for i, b in enumerate(bagian, start=3):
        n = sum(len(v) for r in b for _, v in r["m"])
        sql = [kepala.replace("{bag}", f"{i}/N: NILAI PI MAHASISWA ({n} nilai)"), "begin;\n"]
        sql.append(f"""insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
select p.id, e.value ->> 0, v.key, v.value::numeric
from jsonb_to_recordset({jlit(b)}) as x(k text, kode text, s text, c text, m jsonb)
join siporto.mata_kuliah m on m.kurikulum_id = x.k and m.kode = x.kode
join siporto.penawaran w on w.semester = x.s and w.mk_id = m.id
join siporto.portofolio p on p.penawaran_id = w.id and p.kelas = x.c and p.sumber in ('impor','impor_mhs')
cross join lateral jsonb_array_elements(x.m) e
cross join lateral jsonb_each_text(e.value -> 1) v
on conflict do nothing;
""")
        sql.append("commit;\n")
        files.append((f"18_impor_siporto_{i}_nilai.sql", "".join(sql)))
    akhir = len(files) + 1
    files.append((f"18_impor_siporto_{akhir}_cek.sql", kepala.replace("{bag}", f"{akhir}/N: RINGKASAN (cek angka)") + f"""
select 'mata_kuliah' as tabel, count(*) as jumlah, {len(mk_rows)} as harapan from siporto.mata_kuliah where sumber = 'impor'
union all select 'penawaran', count(*), {len(pen_rows)} from siporto.penawaran where sumber = 'impor'
union all select 'pengampu', count(*), null from siporto.pengampu g join siporto.penawaran w on w.id = g.penawaran_id where w.sumber = 'impor'
union all select 'portofolio', count(*), {len(po_rows)} from siporto.portofolio where sumber in ('impor','impor_mhs')
union all select 'capaian_kelas', count(*), {sum(len(p['cpl']) + len(p['pi']) for p in porto.values())} from siporto.capaian_kelas c join siporto.portofolio p on p.id = c.portofolio_id and p.sumber in ('impor','impor_mhs')
union all select 'mahasiswa', count(*), {len(mh_rows)} from siporto.mahasiswa
union all select 'nilai_mahasiswa', count(*), {total_nilai} from siporto.nilai_mahasiswa nm join siporto.portofolio p on p.id = nm.portofolio_id and p.sumber in ('impor','impor_mhs');
"""))
    for nama, isi in files:
        with open(os.path.join(OUT, nama), "w", encoding="utf-8") as f:
            f.write(isi)
    # laporan
    rek = Counter((p["jen"], p["sem"]) for p in porto.values())
    with open(os.path.join(OUT, "laporan_impor_siporto.md"), "w", encoding="utf-8") as f:
        f.write(f"# Laporan impor SIPORTO ({stamp})\n\n")
        f.write("## Ringkasan\n\n")
        f.write(f"- Mata kuliah katalog kurikulum 2021: " + ", ".join(f"{j} {len(K.mk[j])}" for j in JENJANG) + f" (baru dari sheet lain: {stat['mk_baru']}, kode diperbaiki: {stat['kode_diperbaiki']})\n")
        f.write(f"- Penawaran semester: {len(pen_rows)} · portofolio kelas: {len(po_rows)} (dari nilai mahasiswa saja: {stat['porto_impor_mhs']}; baris prodi ganda: {stat['prodi_ganda']})\n")
        f.write(f"- Mahasiswa: {len(mh_rows)} · nilai PI mahasiswa: {total_nilai}\n")
        f.write(f"- Tahun baris mahasiswa disimpulkan: unik {stat['tahun_disimpulkan_unik']}, dari beberapa kandidat {stat['tahun_disimpulkan_ambigu']}, "
                f"dari baris sebelumnya {stat['tahun_dari_baris_sebelumnya']}; tanpa tahun (dilewati) {stat['tanpa_tahun']}; baris ganda {stat['mhs_ganda']}; NIM tidak valid {stat['nim_invalid']}; nilai di luar 0–100 {stat['nilai_di_luar_0_100']}\n")
        f.write(f"- File SQL: {', '.join(n for n, _ in files)}\n\n")
        f.write("## Portofolio kelas per jenjang & semester\n\n| Jenjang | Semester | Kelas |\n|---|---|---|\n")
        for (j, s), c in sorted(rek.items()):
            f.write(f"| {j} | {s} | {c} |\n")
        f.write("\n## Catatan pemrosesan\n\n")
        for t in lap:
            f.write(f"- {t}\n")
    return files, stat, len(mk_rows), len(pen_rows), len(po_rows), len(mh_rows), total_nilai


if __name__ == "__main__":
    data = baca_sumber(SRC)
    if not any(k.startswith("mhs_") for k in data):
        sys.exit("Data Portofolio Mahasiswa tidak ditemukan di sumber.")
    files, st, a, b, c, d_, e = tulis(data)
    print(f"Selesai: {a} MK, {b} penawaran, {c} portofolio kelas, {d_} mahasiswa, {e} nilai PI.")
    for n, s in files:
        print(f"  {n}  ({len(s) / 1024:.0f} KB)")
    print(f"Laporan: {os.path.join(OUT, 'laporan_impor_siporto.md')}")
