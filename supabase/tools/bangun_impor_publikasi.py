#!/usr/bin/env python3
"""Bangun migrasi impor "Database Publikasi Geodesi" (spreadsheet lama) → sirisma.pub_* (7 Des 2026).

Pakai:  python3 supabase/tools/bangun_impor_publikasi.py <ekspor spreadsheet (## Sheet name: …)> supabase/migrations/20261207000200_impor_publikasi.sql

Isi:
  * sirisma.pub_dosen: ID SINTA (DataSinta), Scopus (daftar GAS lama "Publikasi Fetcher Geodesi UGM"; Ressy Fitria 2 ID),
    Google Scholar (DataScholar) untuk 25 dosen, dicocokkan ke core.dosen lewat kode dosen.
  * sirisma.pub_karya + pub_karya_dosen lewat private.pub_gabung (aturan gabung yang sama dengan GAS):
      - DataScopus  → sumber impor_scopus (kuartil Q1–Q4 → jurnal internasional; Unranked/N/A → prosiding bila nama venue
                      prosiding/konferensi, selain itu jurnal internasional non-Q).
      - DataScholar → sumber impor_scholar (jenis ditebak dari nama venue; skripsi/tesis mahasiswa yang menempel di profil
                      Scholar — venue hanya nama universitas — dan baris tanpa venue dilewati).
  * sirisma.pub_metrik bulan April 2026 (tanggal scraping spreadsheet): skor SINTA, h-index Scopus, h/i10 Scholar.
  * sirisma.sinta_prodi diperbarui dari DataSintaProdi (upsert universitas+prodi+jenjang).
  * sirisma.pub_log satu baris pemicu 'impor'.
"""
import base64, csv, io, json, re, sys
from collections import Counter, defaultdict

SRC, OUT = sys.argv[1], sys.argv[2]

# Penanda nama di spreadsheet → kode dosen core.dosen
KODE = [
    ("Nurrohmat", "NRW"), ("Yulaikhah", "YLK"), ("Leni Sophia", "LSH"), ("Bilal", "BLM"), ("Abdul Basith", "ABS"),
    ("Dwi Lestari", "DWL"), ("Bambang Kun", "BKC"), ("Andi Arsana", "IMA"), ("Dedi Atunggal", "DAT"), ("Cecep Pratama", "CPT"),
    ("Maritsa", "MFN"), ("Hilmiyati", "HIL"), ("Bagas Setiawan", "MBS"), ("Harintaka", "HRT"), ("Catur Aries", "CAR"),
    ("Trias Aditya", "TAD"), ("Rochmad", "RMY"), ("Diyono", "DYN"), ("Heri Sutanta", "HST"), ("Purnama Budi", "PBS"),
    ("Ruli Andaru", "RAN"), ("Dany Puguh", "DPL"), ("Febrian", "FFS"), ("Ressy", "RSF"), ("Calvin Wijaya", "CLV"),
]
# ID Scopus dari GAS lama (fetchScopusAdvanced)
SCOPUS = {
    "NRW": ["57205094937"], "YLK": ["57195484685"], "LSH": ["8575162400"], "BLM": ["15080781300"], "ABS": ["60542622300"],
    "DWL": ["57215874880"], "BKC": ["57200170135"], "IMA": ["55780985900"], "DAT": ["57205099568"], "CPT": ["57191245269"],
    "MFN": ["57205095328"], "HIL": ["57215873211"], "MBS": ["59557941100"], "HRT": ["57193573277"], "CAR": ["16639785600"],
    "TAD": ["55962650800"], "RMY": ["58872830800"], "DYN": ["59929061600"], "HST": ["55764793400"], "PBS": ["57217856477"],
    "RAN": ["57193578387"], "DPL": ["57200993419"], "FFS": ["57204567551"], "CLV": ["58730229200"], "RSF": ["59840378600", "57212504813"],
}
# OpenAlex — terverifikasi 6 Des 2026 (sisanya ditemukan otomatis oleh GAS lewat DOI)
OPENALEX = {"TAD": ["A5086120087"]}


def kode(nama):
    for k, v in KODE:
        if k.lower() in nama.lower():
            return v
    raise SystemExit(f"Nama tidak dikenal: {nama}")


def baca(path):
    t = open(path, encoding="utf-8").read()
    parts = re.split(r"^## Sheet name: (.+)$", t, flags=re.M)
    return {parts[i].strip(): list(csv.reader(io.StringIO(parts[i + 1].strip("\n")))) for i in range(1, len(parts), 2)}


RE_PROS = re.compile(r"proceeding|prosiding|conference|konferensi|seminar|symposium|simposium|workshop|forum ilmiah|congress|kongres|"
                     r"\biop conf|\baip conf|\be3s\b|isprs|annals|archives of|\bspie\b|\bfig\b|\bfit\b|lecture notes|\bicst\b|agers|igarss|"
                     r"pertemuan ilmiah|\bsnast\b|olimpiade", re.I)
RE_BUKU = re.compile(r"\bpress\b|penerbit|publishing|publisher|gramedia|deepublish|andi offset|\bbook\b|\bbuku\b|\bisbn\b", re.I)
RE_TESIS = re.compile(r"^(universitas|university|universiti|institut|sekolah tinggi|politeknik|text|documentation|paper for|no\.)[^0-9]*(,\s*\d{4})?$", re.I)
RE_NAS = re.compile(r"\b(jurnal|prosiding|nasional|seminar|majalah|forum ilmiah|konferensi|pertemuan|ilmiah|geoid|geomatika|bhumi|"
                    r"media teknik|jgise|widya|teknik|indonesia|isi)\b", re.I)


def venue_bersih(v):
    v = re.sub(r",\s*\d{4}\s*$", "", v or "").strip()
    v = re.sub(r"\s+\d+\s*(\(\d+\))?(,\s*[\d\-–A-Za-z]+(-[\d–]+)?)?$", "", v).strip()   # "Land 9 (3), 79" → "Land"
    return v.rstrip(" ,…").strip() or None


def tebak_scholar(venue):
    v = venue or ""
    if not v or v == "N/A" or RE_TESIS.match(v.strip()):
        return None
    if RE_PROS.search(v):
        jenis = "prosiding"
    elif RE_BUKU.search(v) and not re.search(r"\d+\s*\(\d+\)", v):
        jenis = "buku"
    else:
        jenis = "jurnal"
    skala = "nasional" if (RE_NAS.search(v) and not re.search(r"international|internasional", v, re.I)) else "internasional"
    return jenis, skala


def sql_str(s):
    return "'" + s.replace("'", "''") + "'"


def main():
    S = baca(SRC)
    out = ["-- =====================================================================",
           "-- MyDTGD v2.0 - Impor spreadsheet Database Publikasi Geodesi ke sirisma.pub_* (7 Des 2026)",
           "-- Dibangun oleh supabase/tools/bangun_impor_publikasi.py. Jalankan SETELAH 20261207000100_sirisma_publikasi.sql.",
           "-- Aman dijalankan ulang (gabung lewat DOI, EID, judul. Metrik dan ID di-upsert).",
           "-- Data spreadsheet terakhir di-scrape 17 April 2026. Jalankan GAS baru untuk data Mei sampai Desember 2026.",
           "-- Isi data dikodekan base64 (ASCII murni) agar aman di SQL Editor Supabase.",
           "-- =====================================================================", "begin;", ""]
    lap = Counter()

    # ---------------- ID dosen
    sinta = {kode(r[2]): r for r in S["DataSinta"][1:] if r and r[1].strip()}
    scholar_id = {}
    for r in S["DataScholar"][1:]:
        scholar_id.setdefault(kode(r[1]), r[0].strip())
    out.append("-- ID peneliti per dosen")
    for _, kd in KODE:
        sid = sinta.get(kd, [None, None])[1]
        sid = sid.strip() if sid else None
        out.append(
            "insert into sirisma.pub_dosen as t (orang_id, id_sinta, id_scopus, id_scholar, id_openalex)\n"
            f"select d.orang_id, {sql_str(sid) if sid else 'null'}, array[{', '.join(sql_str(x) for x in SCOPUS[kd])}]::text[], "
            f"{sql_str(scholar_id[kd]) if kd in scholar_id else 'null'}, array[{', '.join(sql_str(x) for x in OPENALEX.get(kd, []))}]::text[]\n"
            f"from core.dosen d where d.kode_dosen = {sql_str(kd)}\n"
            "on conflict (orang_id) do update set id_sinta = coalesce(t.id_sinta, excluded.id_sinta),\n"
            "  id_scopus = case when t.id_scopus = '{}' then excluded.id_scopus else t.id_scopus end,\n"
            "  id_scholar = coalesce(t.id_scholar, excluded.id_scholar),\n"
            "  id_openalex = (select coalesce(array_agg(distinct e order by e), '{}') from unnest(t.id_openalex || excluded.id_openalex) e);")
        lap["dosen"] += 1
    out.append("")

    # ---------------- karya
    def blok(judul, baris):
        # Data dikirim sebagai base64 (ASCII murni): judul/venue bebas (kutip, titik koma, huruf Arab, zero-width space)
        # tidak pernah muncul sebagai teks SQL, sehingga aman ditempel di SQL Editor Supabase.
        out.append(f"-- {judul}: {len(baris)} baris")
        for i in range(0, len(baris), 100):
            raw = json.dumps([[kd, j] for kd, j in baris[i:i + 100]], ensure_ascii=False).encode("utf-8")
            b64 = base64.b64encode(raw).decode("ascii")
            b64 = "\n".join(b64[k:k + 100] for k in range(0, len(b64), 100))
            out.append("select count(*) from jsonb_array_elements(convert_from(decode('\n" + b64 + "', 'base64'), 'UTF8')::jsonb) e\n"
                       "cross join lateral private.pub_gabung(e->1, (select orang_id from core.dosen where kode_dosen = e->>0));")
        out.append("")

    scopus_rows, metrik = [], defaultdict(dict)
    for r in S["DataScopus"][1:]:
        eid, nama, _, _, hidx, judul, tgl, venue, q, top10, sitasi, doi = r[:12]
        kd = kode(nama)
        if hidx.strip().isdigit():
            metrik[kd]["scopus_h"] = int(hidx)
        q = (q or "").strip().upper()
        j = {"judul": judul, "tanggal": tgl if re.match(r"^\d{4}-\d{2}-\d{2}$", tgl or "") else None, "venue": venue,
             "scopus_eid": eid.strip(), "doi": None if doi in ("", "N/A") else doi, "sumber": "impor_scopus",
             "sitasi": int(sitasi) if sitasi.strip().isdigit() else None, "top10": top10.strip().lower() == "ya", "skala": "internasional"}
        if tgl and tgl[:4].isdigit():
            j["tahun"] = int(tgl[:4])
        if q in ("Q1", "Q2", "Q3", "Q4"):
            j["jenis"], j["peringkat"] = "jurnal", q.lower()
        elif RE_PROS.search(venue or ""):
            j["jenis"] = "prosiding"
        else:
            j["jenis"], j["peringkat"] = "jurnal", "non_q"
        lap["scopus_" + j["jenis"]] += 1
        scopus_rows.append((kd, j))
    blok("DataScopus", scopus_rows)

    scholar_rows = []
    for r in S["DataScholar"][1:]:
        _, nama, _, _, hidx, i10, judul, venue, tahun, sitasi = r[:10]
        kd = kode(nama)
        if hidx.strip().isdigit():
            metrik[kd]["scholar_h"] = int(hidx)
        if i10.strip().isdigit():
            metrik[kd]["scholar_i10"] = int(i10)
        t = tebak_scholar(venue)
        if not t or not judul.strip() or judul.strip() == "Tanpa Judul":
            lap["scholar_dilewati"] += 1
            continue
        jenis, skala = t
        j = {"judul": judul, "venue": venue_bersih(venue), "jenis": jenis, "skala": skala, "sumber": "impor_scholar",
             "sitasi": int(sitasi) if sitasi.strip().isdigit() else None}
        if tahun[:4].isdigit():
            j["tahun"] = int(tahun[:4])
        lap["scholar_" + jenis] += 1
        scholar_rows.append((kd, j))
    blok("DataScholar", scholar_rows)

    # ---------------- metrik April 2026
    out.append("-- Metrik per dosen (spreadsheet, scraping April 2026)")
    for kd, r in sinta.items():
        for f, idx in (("sinta_overall", 5), ("sinta_3yr", 6), ("affil_overall", 7), ("affil_3yr", 8)):
            if r[idx].strip().isdigit():
                metrik[kd][f] = int(r[idx])
    for kd, m in sorted(metrik.items()):
        out.append(f"select private.pub_simpan_metrik((select orang_id from core.dosen where kode_dosen = {sql_str(kd)}), "
                   f"{sql_str(json.dumps(m))}::jsonb, 'impor_sheet', date '2026-04-01');")
    out.append("")

    # ---------------- SINTA prodi
    out.append("-- Skor SINTA prodi (DataSintaProdi)")
    for r in S["DataSintaProdi"][1:]:
        if len(r) < 8 or not r[0].strip():
            continue
        u, pr, jj, so, s3, po, p3, url = [x.strip() for x in r[:8]]
        num = lambda x: x if x.isdigit() else "null"
        out.append("insert into sirisma.sinta_prodi as t (universitas, prodi, jenjang, skor_overall, skor_3yr, produktivitas, produktivitas_3yr, url, per_tanggal)\n"
                   f"values ({sql_str(u)}, {sql_str(pr)}, {sql_str(jj)}, {num(so) if so.isdigit() else 0}, {num(s3) if s3.isdigit() else 0}, {num(po)}, {num(p3)}, "
                   f"{sql_str(url) if url.startswith('https://') else 'null'}, date '2026-04-17')\n"
                   "on conflict (universitas, prodi, jenjang) do update set url = coalesce(t.url, excluded.url),\n"
                   "  produktivitas = coalesce(t.produktivitas, excluded.produktivitas), produktivitas_3yr = coalesce(t.produktivitas_3yr, excluded.produktivitas_3yr);")
        lap["prodi"] += 1
    out.append("")
    out.append("insert into sirisma.pub_log (pemicu, status, selesai, versi, dosen_total, dosen_selesai, karya_baru, catatan)\n"
               "select 'impor', 'selesai', now(), 'impor-sheet-2026-04-17', 25, 25, (select count(*) from sirisma.pub_karya),\n"
               "  'Impor spreadsheet Database Publikasi Geodesi (DataScopus, DataScholar, DataSinta, DataSintaProdi), scraping terakhir 17 Apr 2026.'\n"
               "where not exists (select 1 from sirisma.pub_log where pemicu = 'impor');")
    out.append("commit;")
    open(OUT, "w", encoding="utf-8").write("\n".join(out) + "\n")
    print(json.dumps(lap, indent=1))


if __name__ == "__main__":
    main()
