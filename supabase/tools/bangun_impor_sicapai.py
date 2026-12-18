#!/usr/bin/env python3
"""Bangun SQL impor SICAPAI dari spreadsheet "Database TCK DTGD" (folder Drive SICAPAI).

Masukan:  tools/data/Database TCK DTGD.xlsx  (File → Download → Microsoft Excel; .xlsx dipakai karena menyimpan RUMUS
          kolom L — =SUM / =MAX — sekaligus nilai tersimpan kolom L–N untuk pemeriksaan).
Keluaran: migrations/20261122001100_impor_sicapai.sql (+ ringkasan, koreksi, dan pemeriksaan di stdout / JSON).

Aturan:
  * Sheet Master → periode 'master' (templat, tanpa capaian). Sheet 2025 / 2026 → periode tahun.
  * Kolom A No, B Bidang, C Program Renstra, D Indikator, E PIC (nama dipisah koma → email, PETA_PIC = PIC_OPTIONS
    sicapai/js/config.js lama), F Keterangan, G Target, H–K Capaian TW1–TW4, O Bukti, P (2026) "Tidak Mungkin Tercapai",
    Q (2026) Sumber UGM.
  * Kolom L–N TIDAK diimpor: dihitung database. Cara hitung per baris dibaca dari rumus kolom L (=SUM → 'jumlah',
    =MAX → 'maks'); nilai hasil database dibandingkan dengan nilai tersimpan L/M/N (selisih → gagal).
  * Kolom B & C kosong = sel gabung (sama dengan baris di atasnya) → diisi dari baris sebelumnya (dicatat).
  * Definisi (sheet Definisi) dicocokkan per NAMA indikator (bukan No: penomoran 2025 berbeda dengan 2026).
  * Satuan: 'rupiah' untuk "creative funding", 'persen' bila nama diawali "Persentase", selain itu 'jumlah'
    (format "Rp" pada 1b 2026 adalah salah format: nilainya jumlah luaran 8/10/8, target 23).
  * Sel Master H–K kosong → NULL. Di 2025/2026 angka 0 tetap 0 (tersimpan apa adanya).
  * Aman dijalankan ulang (juga setelah run terputus; tiap pernyataan berdiri sendiri, tanpa tabel sementara):
    periode/indikator ON CONFLICT DO NOTHING (tidak menimpa suntingan di aplikasi); PIC hasil impor hanya ditambahkan
    pada indikator yang PIC-nya belum pernah diatur admin di aplikasi (tidak ada baris pic dengan ditugaskan_oleh).
"""
import json, os, re, sys
from decimal import Decimal

import openpyxl

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "data", "Database TCK DTGD.xlsx")
OUT = os.path.join(HERE, "..", "migrations", "20261122001100_impor_sicapai.sql")
DUMP = os.environ.get("SICAPAI_DUMP", "/tmp/sicapai_sheet.json")

PETA_PIC = {
    "Sapto": "dwi.sapto@ugm.ac.id", "Sita": "fadilasobasita@mail.ugm.ac.id", "Sigit": "sigitm@ugm.ac.id",
    "Maryoto": "myt@ugm.ac.id", "Andris": "andris.tgd@ugm.ac.id", "Wagiyo": "wagiyo.tgd@ugm.ac.id",
    "Afiat": "afiat@ugm.ac.id", "Mustiyar": "mustiyar.tgd@ugm.ac.id", "Amat": "amat@ugm.ac.id",
    "Sumarno": "sumarno.tgd@ugm.ac.id", "Helmy": "helmy@ugm.ac.id", "Susan": "susan@ugm.ac.id",
    "Nuriana": "nuri_ana@ugm.ac.id", "Hanun": "i.hanun.azizi@mail.ugm.ac.id", "Hani": "hanifahdwi@ugm.ac.id",
    "Fian": "zulfian.isnaini.cahya@mail.ugm.ac.id", "Calvin": "calvin.wijaya@mail.ugm.ac.id",
}
BIDANG = {
    "Bidang Pendidikan dan Kemahasiswaan": "pendidikan",
    "Bidang Keuangan, Aset, dan SDM": "keuangan",
    "Bidang Penelitian, Pengabdian kepada Masyarakat, dan Kerjasama": "penelitian",
}
PERIODE = [("Master", "master", False), ("2025", "2025", True), ("2026", "2026", False)]


def teks(v):
    if v is None:
        return None
    s = str(v)
    return s if s.strip() else None


def norm(s):
    return re.sub(r"\s+", " ", str(s or "")).strip().lower()


def angka(v):
    if v is None or (isinstance(v, str) and not v.strip()):
        return None
    if isinstance(v, str):
        v = v.replace("Rp", "").replace(",", "").strip()
    d = Decimal(str(v))
    return d.normalize() if d == d.to_integral() else d


def q(v):
    if v is None:
        return "null"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, Decimal):
        return format(v, "f")
    return "'" + str(v).replace("'", "''") + "'"


def hitung(cara, tw, target):
    nilai = [x for x in tw if x is not None]
    if cara == "maks":
        cap = max(nilai) if nilai else Decimal(0)
    else:
        cap = sum(nilai, Decimal(0))
    persen = (cap / target) if target and target > 0 else Decimal(1)
    return cap, persen, persen >= 1


def main():
    wbf = openpyxl.load_workbook(SRC)                   # rumus
    wbv = openpyxl.load_workbook(SRC, data_only=True)   # nilai tersimpan
    definisi = {}
    for r in wbv["Definisi"].iter_rows(min_row=2, values_only=True):
        if r[0] and r[1] and r[2]:
            definisi[norm(r[1])] = str(r[2]).strip()

    koreksi, gagal, periode_out = [], [], []
    dump = {}
    for sheet, pid, kunci in PERIODE:
        wf, wv = wbf[sheet], wbv[sheet]
        hdr = [c.value for c in wv[1]]
        assert hdr[:15] == ["No", "Bidang", "Program Renstra", "Indikator Kinerja Program", "PIC", "Keterangan", "Target",
                            "Capaian Triwulan 1", "Capaian Triwulan 2", "Capaian Triwulan 3", "Capaian Triwulan 4",
                            "Capaian TCK", "Persentase Capaian TCK", "Keterangan Capaian", "Bukti"], (sheet, hdr)
        punya_pq = len(hdr) >= 17 and hdr[15] == "Keterangan" and hdr[16] == "Sumber UGM"
        rows, prev_b, prev_c, urut = [], None, None, 0
        for i in range(2, wv.max_row + 1):
            v = [c.value for c in wv[i]]
            f = [c.value for c in wf[i]]
            no = v[0]
            if isinstance(no, float) and no.is_integer():
                no = int(no)
            no = teks(no)
            if not no:
                continue
            urut += 1
            no = str(no).strip().lower()
            b = teks(v[1])
            if b is None:
                b = prev_b
                koreksi.append(f"{sheet} {no}: Bidang kosong → diisi '{b}' dari baris sebelumnya")
            c = teks(v[2])
            if c is None and prev_c is not None:
                c = prev_c   # sel gabung Program Renstra (tidak dicatat per baris: pola umum)
            prev_b, prev_c = b, c
            if b not in BIDANG:
                gagal.append(f"{sheet} {no}: bidang tidak dikenal {b!r}")
                continue
            nama = str(v[3]).strip()
            pics = [p.strip() for p in str(v[4] or "").split(",") if p.strip()]
            emails = []
            for p in pics:
                if p not in PETA_PIC:
                    gagal.append(f"{sheet} {no}: PIC {p!r} tidak ada di peta")
                else:
                    emails.append(PETA_PIC[p])
            rumus = str(f[11] or "").strip().lower()
            if rumus.startswith("=sum("):
                cara = "jumlah"
            elif rumus.startswith("=max("):
                cara = "maks"
            else:
                gagal.append(f"{sheet} {no}: rumus kolom L tak dikenal {f[11]!r}")
                continue
            target = angka(v[6]) or Decimal(0)
            tw = [angka(x) for x in v[7:11]]
            if pid == "master" and any(x is not None for x in tw):
                gagal.append(f"{sheet} {no}: Master berisi capaian")
            cap, persen, ok = hitung(cara, tw, target)
            l_s, m_s, n_s = angka(v[11]) or Decimal(0), angka(v[12]), str(v[13] or "").strip()
            if abs(cap - l_s) > Decimal("0.0001"):
                gagal.append(f"{sheet} {no}: capaian DB {cap} ≠ sheet {l_s}")
            if m_s is not None and abs(persen - m_s) > Decimal("0.00001"):
                gagal.append(f"{sheet} {no}: persen DB {persen} ≠ sheet {m_s}")
            if n_s and (n_s == "Tercapai") != ok:
                gagal.append(f"{sheet} {no}: status DB {ok} ≠ sheet {n_s}")
            if str(f[12] or "").strip() not in (f"=L{i}/G{i}",):
                koreksi.append(f"{sheet} {no}: kolom M bukan rumus =L/G (isi {f[12]!r}); DB memakai aturan target 0 → 100 %")
            low = nama.lower()
            satuan = "rupiah" if "creative funding" in low else ("persen" if low.startswith("persentase") else "jumlah")
            fmt = wv.cell(i, 8).number_format or ""
            if "Rp" in fmt and satuan != "rupiah":
                koreksi.append(f"{sheet} {no}: format Rupiah di sheet diabaikan (nilai berupa jumlah, target {target})")
            ket_p = teks(v[15]) if punya_pq and len(v) > 15 else None
            if ket_p and ket_p.strip() != "Tidak Mungkin Tercapai":
                gagal.append(f"{sheet} {no}: kolom P tidak dikenal {ket_p!r}")
            sumber = teks(v[16]) if punya_pq and len(v) > 16 else None
            dfn = definisi.get(norm(nama))
            rows.append(dict(no=no, urutan=urut, bidang=BIDANG[b], program=c.strip() if c else None, nama=nama,
                             definisi=dfn, keterangan=(teks(v[5]) or "").strip() or None, sumber=(sumber or "").strip() or None,
                             satuan=satuan, cara=cara, target=target, tw=tw, tidak_mungkin=bool(ket_p),
                             bukti=(teks(v[14]) or "").strip() or None, pic=emails, cap=cap, persen=persen, ok=ok))
        nos = [r["no"] for r in rows]
        if len(nos) != len(set(nos)):
            gagal.append(f"{sheet}: No ganda")
        periode_out.append((pid, kunci, rows))
        dump[pid] = [{**r, "target": str(r["target"]), "tw": [None if x is None else str(x) for x in r["tw"]],
                      "cap": str(r["cap"]), "persen": str(r["persen"])} for r in rows]

    for g in gagal:
        print("GAGAL:", g)
    if gagal:
        sys.exit(1)

    L = ["-- MyDTGD v2.0 — SICAPAI · impor dari spreadsheet \"Database TCK DTGD\" (dibuat otomatis oleh tools/bangun_impor_sicapai.py)",
         "-- Jalankan SETELAH 20261122001000_sicapai.sql. Aman dijalankan ulang — juga bila run sebelumnya terputus di tengah jalan:",
         "-- setiap pernyataan berdiri sendiri (tanpa tabel sementara), indikator yang sudah ada tidak ditimpa, dan PIC hasil impor",
         "-- hanya ditambahkan pada indikator yang PIC-nya belum pernah diatur admin di aplikasi (ditugaskan_oleh kosong).",
         "-- TCK 2025 diimpor dalam keadaan TERKUNCI (PIC tidak bisa mengubah; admin bisa membuka kunci di aplikasi).",
         "begin;", ""]
    for pid, kunci, rows in periode_out:
        L.append(f"-- ===== {pid}: {len(rows)} indikator")
        L.append(f"insert into sicapai.periode (id, terkunci, catatan) values ({q(pid)}, {q(kunci)}, "
                 f"{q('Diimpor dari sheet ' + ('Master' if pid == 'master' else pid) + ' (Database TCK DTGD), 22 Nov 2026')}) on conflict (id) do nothing;")
        for r in rows:
            cols = "periode, no, urutan, bidang, program, nama, definisi, keterangan, sumber, satuan, cara_hitung, target, tw1, tw2, tw3, tw4, tidak_mungkin, bukti_url"
            vals = ", ".join(q(x) for x in [pid, r["no"], r["urutan"], r["bidang"], r["program"], r["nama"], r["definisi"],
                                             r["keterangan"], r["sumber"], r["satuan"], r["cara"], r["target"], *r["tw"],
                                             r["tidak_mungkin"], r["bukti"]])
            L.append(f"insert into sicapai.indikator ({cols}) values ({vals}) on conflict (periode, no) do nothing;")
            for e in r["pic"]:
                L.append(f"insert into sicapai.pic (indikator_id, orang_id) select i.id, o.id from sicapai.indikator i join core.orang o on o.email = {q(e)} "
                         f"where i.periode = {q(pid)} and i.no = {q(r['no'])} "
                         f"and not exists (select 1 from sicapai.pic x where x.indikator_id = i.id and x.ditugaskan_oleh is not null) on conflict do nothing;")
        L.append("")
    emails = sorted({e for _, _, rows in periode_out for r in rows for e in r["pic"]})
    L.append("-- PIC yang belum ada di core.orang (penugasannya terlewat) → NOTICE")
    L.append("do $$ declare e text; begin foreach e in array array[" + ", ".join(q(e) for e in emails) + "] loop "
             "if not exists (select 1 from core.orang where email = e) then raise notice 'SICAPAI: PIC % belum ada di core.orang — penugasan dilewati.', e; end if; "
             "end loop; end $$;")
    L.append("")
    L.append("commit;")
    with open(OUT, "w", encoding="utf-8") as fh:
        fh.write("\n".join(L) + "\n")
    with open(DUMP, "w", encoding="utf-8") as fh:
        json.dump(dump, fh, ensure_ascii=False, indent=1)

    print("Ditulis:", os.path.relpath(OUT))
    for pid, kunci, rows in periode_out:
        print(f"  {pid}: {len(rows)} indikator · maks {sum(r['cara'] == 'maks' for r in rows)} · definisi {sum(bool(r['definisi']) for r in rows)} · "
              f"tercapai {sum(r['ok'] for r in rows)} · PIC {sum(len(r['pic']) for r in rows)} · terkunci {kunci}")
    print("Koreksi/catatan:")
    for k in koreksi:
        print("  -", k)
    tanpa_def = [(pid, r["no"]) for pid, _, rows in periode_out for r in rows if not r["definisi"]]
    print("Tanpa definisi:", tanpa_def)


if __name__ == "__main__":
    main()
