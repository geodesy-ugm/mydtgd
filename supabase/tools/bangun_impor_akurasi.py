#!/usr/bin/env python3
"""Bangun SQL impor AKURASI dari 3 spreadsheet lama (folder Drive AKURASI).

Masukan (tools/data/):
  akurasi_database.xlsx   ← "Database Akurasi" diunduh sebagai .xlsx (File → Download → Microsoft Excel).
                            Format .xlsx dipakai karena menyimpan RUMUS (kolom O Bobot) sekaligus nilainya.
  akurasi_status.json     ← "Status Akreditasi" Sheet1, array-of-rows (baris pertama = header)
  akurasi_transaksi.csv   ← "Transaksi AKURASI" Sheet1 (File → Download → CSV)
Keluaran: migrations/20261122000900_impor_akurasi.sql (+ ringkasan & pemeriksaan di stdout)

Aturan & kehati-hatian:
  * Kolom O (Bobot) berisi rumus, mis. "=2.05/3+0.2" atau "=7.78/counta($D$5:$D$15)*2". Tampilan sheet membulatkan
    ke 2 desimal (0.88), padahal GAS lama mengirim nilai penuh (0.8833…). Bobot dihitung ulang dari rumusnya
    (COUNTA = jumlah sel tidak kosong pada rentang kolom D sheet yang sama) dengan presisi penuh, dibandingkan dengan
    nilai tersimpan di file (selisih > 1e-6 → gagal), lalu disimpan bersama teks rumusnya (bobot_rumus).
  * Kolom P (Var_Kuantitatif) → array (dipisah koma, spasi dibuang). Kolom Q (Rumus_Indikator, kode JS) dan
    R (Rumus_Kriteria) disimpan PERSIS byte demi byte (newline, <, >, &&, kutip). Rumus JS diuji sintaksnya dengan
    Node bila tersedia (tests/uji_rumus_akurasi.js).
  * Kolom J / G (referensi "label|url, …") disimpan apa adanya.
  * Teks lain disimpan apa adanya (termasuk spasi di ujung); sel kosong → NULL.
  * Master: ON CONFLICT (id) DO UPDATE semua kolom KECUALI prioritas / bobot_perhatian (diubah admin di aplikasi).
  * Relasi (IABEExLAMTEK): hanya diisi bila tabel akurasi.relasi masih kosong (tidak menimpa suntingan admin).
  * Status akreditasi: ON CONFLICT (prodi, lembaga) DO NOTHING. Simulasi: ON CONFLICT (kode) DO NOTHING.
  * Timestamp transaksi berformat M/D/YYYY H:MM:SS (locale spreadsheet AS), waktu WIB.
"""
import csv, json, os, re, sys
from datetime import datetime

import openpyxl

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
OUT = os.path.join(HERE, "..", "migrations", "20261122000900_impor_akurasi.sql")
SHEETS = {"LAMTEK_Sarjana": "S1", "LAMTEK_Magister": "S2", "LAMTEK_Doktor": "S3"}
LAMTEK_COLS = ["ID_Indikator", "ID_Kriteria", "No", "Kelompok", "Bagian", "Sub_Bagian", "Kriteria", "Indikator", "Simbol",
               "No_Tabel_LKPS", "Deskripsi_Skor_4", "Syarat_Unggul", "Prioritas", "Tipe", "Bobot", "Var_Kuantitatif",
               "Rumus_Indikator", "Rumus_Kriteria"]
IABEE_COLS = ["ID_Kriteria", "No_Item", "Kriteria", "Sub_Kriteria", "Sub_Sub_Kriteria", "Kriteria_Evaluasi",
              "Referensi_Tabel_Suplemen", "Bobot_Perhatian"]
MAP_COLS = ["Topik_Universal", "ID_IABEE", "ID_LAMTEK_S1", "ID_LAMTEK_S2", "ID_LAMTEK_S3", "Tipe_Dukungan", "Keterangan_Mapping"]


def q(v):
    if v is None: return "null"
    if isinstance(v, bool): return "true" if v else "false"
    if isinstance(v, (int, float)): return repr(v)
    return "'" + str(v).replace("'", "''") + "'"


def arr(items):
    return "array[" + ", ".join(q(x) for x in items) + "]::text[]" if items else "'{}'::text[]"


def teks(v):
    """Teks apa adanya; kosong → None. Angka bulat dari xlsx (1.0) → '1'."""
    if v is None: return None
    if isinstance(v, float) and v.is_integer(): v = int(v)
    s = str(v)
    return s if s.strip() != "" else None


def daftar_id(v):
    return [x.strip() for x in re.split(r"[,;\n]", v or "") if x.strip()]


def header(ws, harus):
    head = [c.value for c in ws[1]]
    for h in harus:
        if h not in head: sys.exit(f"Sheet {ws.title}: kolom {h} tidak ada")
    return {h: head.index(h) for h in harus}


def counta(ws, kol, a, b):
    n = 0
    for r in range(a, b + 1):
        v = ws[f"{kol}{r}"].value
        if v is not None and str(v).strip() != "": n += 1
    return n


def hitung_bobot(rumus, ws_nilai):
    """Evaluasi rumus kolom O: angka, + - * / ( ) dan COUNTA($D$a:$D$b)."""
    ex = rumus.lstrip("=")
    ex = re.sub(r"(?i)counta\(\s*\$?([A-Z])\$?(\d+)\s*:\s*\$?([A-Z])\$?(\d+)\s*\)",
                lambda m: str(counta(ws_nilai, m[1], int(m[2]), int(m[4]))), ex)
    if not re.fullmatch(r"[0-9.+\-*/() ]+", ex): raise ValueError("rumus bobot tak dikenal: " + rumus)
    return eval(ex, {"__builtins__": {}}, {})   # aman: hanya angka & operator (diperiksa regex di atas)


def tgl_dmy(s):
    m = re.match(r"^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$", (s or "").strip())
    return f"{m[3]}-{int(m[2]):02d}-{int(m[1]):02d}" if m else None


def drive_id(u):
    m = re.search(r"/d/([A-Za-z0-9_-]{25,200})", u or "") or re.search(r"[?&]id=([A-Za-z0-9_-]{25,200})", u or "")
    return m[1] if m else None


def main():
    path = os.path.join(DATA, "akurasi_database.xlsx")
    wb_val = openpyxl.load_workbook(path, data_only=True)
    wb_fx = openpyxl.load_workbook(path, data_only=False)
    out, cek = [], []
    out.append("-- =====================================================================")
    out.append("-- MyDTGD v2.0 — impor AKURASI dari spreadsheet lama (dibuat otomatis oleh tools/bangun_impor_akurasi.py)")
    out.append("-- Jalankan SETELAH 20261122000800_akurasi.sql. Aman dijalankan ulang (lihat docstring skrip).")
    out.append("-- Tidak berisi data pribadi selain email pembuat simulasi (calvin.wijaya@).")
    out.append("-- =====================================================================")
    out.append("begin;")

    # ------------------------------------------------------------ LAMTEK
    total = {}
    for sheet, jen in SHEETS.items():
        wv, wf = wb_val[sheet], wb_fx[sheet]
        ix = header(wv, LAMTEK_COLS)
        kolO = openpyxl.utils.get_column_letter(ix["Bobot"] + 1)
        rows, urut, prev_k = [], 0, None
        for r in range(2, wv.max_row + 1):
            val = lambda h: wv.cell(r, ix[h] + 1).value
            if not teks(val("ID_Indikator")): continue
            urut += 1
            fx = wf[f"{kolO}{r}"].value
            bobot, rumus_b = None, None
            if isinstance(fx, str) and fx.startswith("="):
                rumus_b = fx
                bobot = hitung_bobot(fx, wv)
                tersimpan = val("Bobot")
                if tersimpan is None or abs(float(tersimpan) - bobot) > 1e-6:
                    sys.exit(f"{sheet}!{kolO}{r}: rumus {fx} = {bobot} ≠ nilai tersimpan {tersimpan}")
            elif fx not in (None, ""):
                bobot = float(fx)
            idk = teks(val("ID_Kriteria"))
            if idk != prev_k and bobot is None:
                cek.append(f"PERINGATAN {sheet} baris {r}: baris pertama kriteria {idk} tanpa bobot")
            if idk == prev_k and bobot is not None:
                cek.append(f"PERINGATAN {sheet} baris {r}: bobot ganda dalam kriteria {idk}")
            prev_k = idk
            tipe = teks(val("Tipe"))
            varr = [x.strip() for x in (teks(val("Var_Kuantitatif")) or "").split(",") if x.strip()]
            simbol = teks(val("Simbol"))
            rows.append([
                teks(val("ID_Indikator")).strip(), jen, urut, idk.strip(), int(val("No")), teks(val("Kelompok")),
                teks(val("Bagian")), teks(val("Sub_Bagian")), teks(val("Kriteria")), teks(val("Indikator")),
                simbol.strip() if simbol else None, teks(val("No_Tabel_LKPS")), teks(val("Deskripsi_Skor_4")),
                teks(val("Syarat_Unggul")) == "Ya", teks(val("Prioritas")) == "Ya", tipe,
                bobot, rumus_b, varr, teks(val("Rumus_Indikator")), teks(val("Rumus_Kriteria")),
            ])
        total[jen] = (len(rows), sum(x[16] or 0 for x in rows), len({x[3] for x in rows}))
        out.append(f"\n-- {sheet} → akurasi.lamtek jenjang {jen}: {len(rows)} indikator")
        out.append("insert into akurasi.lamtek (id, jenjang, urutan, id_kriteria, no, kelompok, bagian, sub_bagian, kriteria, indikator,"
                   " simbol, referensi, deskripsi_skor_4, syarat_unggul, prioritas, tipe, bobot, bobot_rumus, var_kuantitatif,"
                   " rumus_indikator, rumus_kriteria) values")
        vals = []
        for x in rows:
            vals.append("  (" + ", ".join([q(v) for v in x[:18]] + [arr(x[18]), q(x[19]), q(x[20])]) + ")")
        out.append(",\n".join(vals))
        out.append("on conflict (id) do update set jenjang = excluded.jenjang, urutan = excluded.urutan, id_kriteria = excluded.id_kriteria,"
                   " no = excluded.no, kelompok = excluded.kelompok, bagian = excluded.bagian, sub_bagian = excluded.sub_bagian,"
                   " kriteria = excluded.kriteria, indikator = excluded.indikator, simbol = excluded.simbol, referensi = excluded.referensi,"
                   " deskripsi_skor_4 = excluded.deskripsi_skor_4, syarat_unggul = excluded.syarat_unggul, tipe = excluded.tipe,"
                   " bobot = excluded.bobot, bobot_rumus = excluded.bobot_rumus, var_kuantitatif = excluded.var_kuantitatif,"
                   " rumus_indikator = excluded.rumus_indikator, rumus_kriteria = excluded.rumus_kriteria;")

    # ------------------------------------------------------------ koreksi rumus yang rusak di spreadsheet
    # LAMTEK_S3_0055 (kolom Q): kurung tutup kurang satu → SyntaxError di browser; sistem lama menampilkan "Error" dan
    # menyimpan nilai 0. Diperbaiki sesuai maksud rumus (sama dengan indikator S1 setara: 2 + 2·NLP/3, maks 4).
    # Hanya diterapkan bila teks di database masih persis teks rusak tsb. (tidak menimpa perbaikan lain).
    rusak = "return NLP >= 3 ? 4 : ( 2 + (( 2 * NLP) / 3);"
    out.append("\n-- KOREKSI rumus rusak di spreadsheet (lihat docstring): LAMTEK_S3_0055 kurung tutup kurang satu")
    out.append("update akurasi.lamtek set rumus_indikator = replace(rumus_indikator, " + q(rusak) + ", "
               + q("return NLP >= 3 ? 4 : (2 + ((2 * NLP) / 3));") + ")\n where id = 'LAMTEK_S3_0055' and strpos(rumus_indikator, "
               + q(rusak) + ") > 0;")
    cek.append("KOREKSI LAMTEK_S3_0055: rumus kolom Q tidak valid di spreadsheet (kurung kurang) → diperbaiki di impor")

    # ------------------------------------------------------------ IABEE
    wv = wb_val["IABEE"]; ix = header(wv, IABEE_COLS)
    iabee = []
    for r in range(2, wv.max_row + 1):
        val = lambda h: wv.cell(r, ix[h] + 1).value
        if not teks(val("ID_Kriteria")): continue
        bp = teks(val("Bobot_Perhatian"))
        iabee.append([teks(val("ID_Kriteria")).strip(), int(val("No_Item")), teks(val("Kriteria")), teks(val("Sub_Kriteria")),
                      teks(val("Sub_Sub_Kriteria")), teks(val("Kriteria_Evaluasi")), teks(val("Referensi_Tabel_Suplemen")),
                      bp.strip() if bp else None])
    out.append(f"\n-- IABEE → akurasi.iabee: {len(iabee)} item")
    out.append("insert into akurasi.iabee (id, no_item, kriteria, sub_kriteria, sub_sub_kriteria, kriteria_evaluasi, referensi, bobot_perhatian) values")
    out.append(",\n".join("  (" + ", ".join(q(v) for v in x) + ")" for x in iabee))
    out.append("on conflict (id) do update set no_item = excluded.no_item, kriteria = excluded.kriteria, sub_kriteria = excluded.sub_kriteria,"
               " sub_sub_kriteria = excluded.sub_sub_kriteria, kriteria_evaluasi = excluded.kriteria_evaluasi, referensi = excluded.referensi;")

    # ------------------------------------------------------------ IABEExLAMTEK
    wv = wb_val["IABEExLAMTEK"]; ix = header(wv, MAP_COLS)
    grup = []
    for r in range(2, wv.max_row + 1):
        val = lambda h: wv.cell(r, ix[h] + 1).value
        if not teks(val("Topik_Universal")): continue
        tipe = (teks(val("Tipe_Dukungan")) or "Kuantitatif").strip()
        grup.append([teks(val("Topik_Universal")).strip(), daftar_id(teks(val("ID_IABEE"))), daftar_id(teks(val("ID_LAMTEK_S1"))),
                     daftar_id(teks(val("ID_LAMTEK_S2"))), daftar_id(teks(val("ID_LAMTEK_S3"))), tipe, teks(val("Keterangan_Mapping"))])
    out.append(f"\n-- IABEExLAMTEK → akurasi.relasi: {len(grup)} grup (hanya bila tabel masih kosong)")
    out.append("do $$\nbegin\n  if exists (select 1 from akurasi.relasi) then\n    raise notice 'akurasi.relasi sudah berisi data — impor relasi dilewati.';\n    return;\n  end if;")
    out.append("  insert into akurasi.relasi (urutan, topik, iabee, lamtek_s1, lamtek_s2, lamtek_s3, tipe_dukungan, keterangan) values")
    out.append(",\n".join(f"    ({i + 1}, {q(g[0])}, {arr(g[1])}, {arr(g[2])}, {arr(g[3])}, {arr(g[4])}, {q(g[5])}, {q(g[6])})" for i, g in enumerate(grup)) + ";")
    out.append("end $$;")

    # ------------------------------------------------------------ Link_Prioritas
    wv = wb_val["Link_Prioritas"]
    links = [(teks(r[0]), teks(r[1])) for r in wv.iter_rows(min_row=2, values_only=True) if teks(r[0]) and teks(r[1])]
    out.append(f"\n-- Link_Prioritas → akurasi.tautan_bukti: {len(links)} tautan")
    if links:
        out.append("insert into akurasi.tautan_bukti (komponen_id, url) values")
        out.append(",\n".join(f"  ({q(k.strip())}, {q(u.strip())})" for k, u in links))
        out.append("on conflict (komponen_id) do nothing;")

    # ------------------------------------------------------------ Status Akreditasi
    with open(os.path.join(DATA, "akurasi_status.json"), encoding="utf-8") as f:
        st = json.load(f)
    head = st[0]; st = [dict(zip(head, r)) for r in st[1:] if any(str(c).strip() for c in r)]
    out.append(f"\n-- Status Akreditasi → akurasi.status_akreditasi: {len(st)} baris")
    out.append("insert into akurasi.status_akreditasi (urutan, prodi, lembaga, level, status, tanggal_diperoleh, tanggal_berakhir, sertifikat_drive_id) values")
    vals = []
    for s in st:
        intl = s["Level"].strip().lower().startswith("internasional")
        vals.append("  (" + ", ".join([q(int(s["No"])), q(s["Program Studi"].strip()), q("IABEE" if intl else "LAM Teknik"),
                                       q("Internasional" if intl else "Nasional"), q(s["Status Akreditasi"].strip()),
                                       q(tgl_dmy(s["Tanggal Diperoleh"])), q(tgl_dmy(s["Tanggal Berakhir"])),
                                       q(drive_id(s["Link Google Drive Sertifikat"]))]) + ")")
    out.append(",\n".join(vals))
    out.append("on conflict (prodi, lembaga) do nothing;")

    # ------------------------------------------------------------ Transaksi
    with open(os.path.join(DATA, "akurasi_transaksi.csv"), encoding="utf-8-sig") as f:
        tr = list(csv.DictReader(f))
    tr = [t for t in tr if (t.get("ID_Simulasi") or "").strip()]
    out.append(f"\n-- Transaksi AKURASI → akurasi.simulasi: {len(tr)} simulasi")
    if tr:
        out.append("insert into akurasi.simulasi (kode, nama, instrumen, jenjang, total_skor, hasil, parameter, detail, dibuat_oleh, email_pembuat, created_at)")
        vals = []
        for t in tr:
            jen_raw = (t["Jenjang"] or "").strip()
            jen = "S1" if "Sarjana" in jen_raw or jen_raw == "S1" else "S2" if "Magister" in jen_raw or jen_raw == "S2" else "S3" if "Doktor" in jen_raw or jen_raw == "S3" else None
            if t["Jenis_Akreditasi"].strip() == "IABEE": jen = "S1"
            if not jen: sys.exit("Jenjang tak dikenal: " + jen_raw)
            det = json.loads(t["Data_Detail"])
            par = {}
            for v in det.values():
                for k in ("NDTPS", "NM"):
                    x = (v.get("vars") or {}).get(k)
                    if isinstance(x, (int, float)): par[k] = x
            waktu = datetime.strptime(t["Timestamp"].strip(), "%m/%d/%Y %H:%M:%S").strftime("%Y-%m-%d %H:%M:%S")
            email = t["Email_User"].strip().lower()
            skor = float(t["Total_Skor"]) if t["Total_Skor"].strip() else None
            vals.append("select " + ", ".join([q(t["ID_Simulasi"].strip()), q(t["Nama_Simulasi"].strip()), q(t["Jenis_Akreditasi"].strip()),
                                               q(jen), q(skor) + "::numeric", q(t["Hasil_Akreditasi"].strip() or None),
                                               q(json.dumps(par)) + "::jsonb", q(json.dumps(det, ensure_ascii=False)) + "::jsonb",
                                               f"(select id from core.orang where email = {q(email)})", q(email),
                                               f"timestamp {q(waktu)} at time zone 'Asia/Jakarta'"]))
        out.append("\nunion all ".join(vals))
        out.append("on conflict (kode) do nothing;")
        out.append("-- pembuat yang baru terdaftar di core.orang setelah impor pertama")
        out.append("update akurasi.simulasi s set dibuat_oleh = o.id from core.orang o where s.dibuat_oleh is null and o.email = s.email_pembuat;")

    out.append("\ncommit;")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")

    print("Ditulis:", os.path.relpath(OUT))
    for j, (n, b, k) in total.items():
        print(f"  LAMTEK {j}: {n} indikator, {k} kriteria, jumlah bobot {b:.6f} (skor maks {4 * b:.2f})")
    print(f"  IABEE: {len(iabee)} item · relasi: {len(grup)} grup · tautan: {len(links)} · status: {len(st)} · simulasi: {len(tr)}")
    for c in cek: print(" ", c)


if __name__ == "__main__":
    main()
