"""Uji UI 18 Des — SIPINTAS Tesis: form pendaftaran dengan kolom L-S (Jalur Mahasiswa, Jalur/Status/Nama
Jurnal-Konferensi Publikasi 1 & 2, Judul Artikel Naskah Publikasi 2) -> kotak masuk -> proses -> program, jalur
publikasi MBR (1 jurnal internasional / 2 prosiding konferensi internasional) dan data publikasi 1/2.
Prasyarat: DB uji dengan migrasi 20261218000200, emulator pgrest_mini di :8787 (siapkan_web_uji.sh).
Data form di bawah adalah data rekaan (bukan data mahasiswa sungguhan)."""
import os, subprocess, csv, io
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui.py")).read()
exec(_src.split("with sync_playwright() as pw:")[0])

PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-Atqc"]
sql = lambda s: subprocess.run(PSQL + [s], check=True, capture_output=True, text=True).stdout.strip()
gagal = []
def cek(kond, pesan):
    print(("OK   " if kond else "GAGAL ") + pesan)
    if not kond: gagal.append(pesan)

NIM = {"pros": "25/570201/PTK/17201", "jurnal": "25/570202/PTK/17202", "reg": "25/570203/PTK/17203"}
def bersih():
    for n in NIM.values():
        sql(f"delete from sipintas.tugas_akhir where mahasiswa_id in (select orang_id from core.mahasiswa where nim='{n}')")
        sql(f"delete from sipintas.pendaftaran where nim_asli='{n}'")
        sql(f"with m as (delete from core.mahasiswa where nim='{n}' returning orang_id) delete from core.orang where id in (select orang_id from m)")
bersih()
ta = lambda n: sql(f"select t.id from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='{n}' and t.jenis='tesis'")

# header persis spreadsheet respons form 18 Des (kolom A-S)
HDR = ["Timestamp", "Email Address", "Score", "Email UGM", "Nama", "NIM lengkap", "Pembimbing ", "Daftar Seminar",
       "Judul Proposal Tesis", "Judul Tesis", "Judul Artikel di Naskah Publikasi 1", "Jalur Mahasiswa", "Jalur Publikasi 1",
       "Status Publikasi 1", "Jalur Publikasi 2\n\n*Khusus bagi MBR dengan Jalur Publikasi 1 berupa Konferensi",
       "Nama Jurnal/ Konferensi 1", "Status Publikasi 2", "Nama Jurnal/ Konferensi 2", "Judul Artikel di Naskah Publikasi 2"]
PB = "Ir. Ruli Andaru, S.T., M.Eng., Ph.D. (RAN)"
BARIS = [
    ["17/12/2026 9:00:00", "p@gmail.com", "", "uji.pros@mail.ugm.ac.id", "Uji MBR Prosiding", NIM["pros"], PB, "Tesis", "",
     "Tesis Uji Prosiding", "Artikel Konferensi Satu", "MBR", "Konferensi Internasional", "Accepted", "Konferensi Internasional",
     "ICGG 2026", "Submitted", "ISPRS Geospatial Week 2027", "Artikel Konferensi Dua"],
    ["17/12/2026 10:00:00", "j@gmail.com", "", "uji.jurnal@mail.ugm.ac.id", "Uji MBR Jurnal", NIM["jurnal"], PB, "Tesis", "",
     "Tesis Uji Jurnal", "Artikel Jurnal Internasional", "MBR", "Jurnal Internasional", "Submitted", "", "Remote Sensing", "", "", ""],
    ["17/12/2026 11:00:00", "r@gmail.com", "", "uji.reg@mail.ugm.ac.id", "Uji Reguler Sinta", NIM["reg"], PB, "Tesis", "",
     "Tesis Uji Reguler", "Artikel Sinta Dua", "Reguler", "Jurnal Nasional (Sinta 1 - Sinta 2)", "Accepted", "", "Jurnal Geodesi", "", "", ""],
]
buf = io.StringIO(); csv.writer(buf).writerows([HDR] + BARIS)
CSV_FORM = "/tmp/form_tesis_jalur_uji.csv"; open(CSV_FORM, "w").write(buf.getvalue())

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, "afiat@ugm.ac.id", "Afiat")
    a.goto(BASE + "#/tesis/admin/pendaftaran"); wait_ready(a)
    a.fill("input[aria-label='Hanya respons sejak']", "2026-12-01")
    a.set_input_files("input[aria-label='File CSV']", CSV_FORM)
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(500)
    teks = a.inner_text(".sumber-pendaftaran")
    cek("3 respons siap dimasukkan" in teks, "CSV form kolom A-S: 3 respons seminar tesis")
    cek(all(k in teks for k in ("jalur_mahasiswa", "jalur_publikasi1", "status_publikasi2", "nama_publikasi2", "judul_artikel2")),
        "kolom L-S dikenali (jalur_mahasiswa, jalur/status/nama publikasi 1 & 2, judul_artikel2)")
    a.click("button:has-text('Masukkan ke kotak masuk')"); print("   toast:", toast_text(a)); a.wait_for_timeout(700)
    r = sql(f"select jalur_mahasiswa || '|' || (publikasi_form->'2'->>'nama') || '|' || (publikasi_form->'2'->>'judul') from sipintas.pendaftaran where nim_asli='{NIM['pros']}'")
    cek(r == "MBR|ISPRS Geospatial Week 2027|Artikel Konferensi Dua", "kotak masuk menyimpan kolom L-S → " + r)

    # kotak masuk tab Seminar Tesis: ringkasan jalur & publikasi
    a.goto(BASE + "#/tesis/admin/pendaftaran?tahap=akhir"); a.reload(); wait_ready(a)
    a.wait_for_selector("table.tabel-pendaftaran tbody tr:has-text('Uji MBR Prosiding')")
    baris = a.locator("table.tabel-pendaftaran tbody tr", has_text="Uji MBR Prosiding").inner_text()
    cek("MBR" in baris and "Publikasi 1: Konferensi Internasional (Accepted) – ICGG 2026" in baris and "Publikasi 2: Konferensi Internasional (Submitted)" in baris
        and "Artikel 2: Artikel Konferensi Dua" in baris, "kotak masuk: lencana MBR + publikasi 1 & 2")
    shot(a, "jalur01_kotak_masuk")

    a.click("button:has-text('Pilih semua yang siap')")
    a.locator('.sticky-aksi .btn-primary').click(); a.wait_for_selector("#dialog[open]"); a.click("#dialog .btn-primary")
    a.wait_for_selector("text=Hasil proses", timeout=15000); wait_ready(a); print("   toast:", toast_text(a))
    hasil = a.inner_text("#app")
    cek("program MBR, 2 naskah publikasi (konferensi)" in hasil and "program MBR, 1 naskah publikasi (jurnal)" in hasil,
        "hasil proses: MBR prosiding 2 naskah, MBR jurnal 1 naskah")
    cek(sql(f"select program || jumlah_naskah from sipintas.tugas_akhir where id='{ta(NIM['pros'])}'") == "mbr2"
        and sql(f"select program || jumlah_naskah from sipintas.tugas_akhir where id='{ta(NIM['jurnal'])}'") == "mbr1"
        and sql(f"select program || jumlah_naskah from sipintas.tugas_akhir where id='{ta(NIM['reg'])}'") == "reguler1", "DB: program & jumlah naskah")
    cek(sql(f"select string_agg(ke || ':' || jenis_publikasi || '/' || status_publikasi || '/' || nama_venue || '/' || judul, ' ; ' order by ke) from sipintas.publikasi where tugas_akhir_id='{ta(NIM['pros'])}'")
        == "1:konferensi_internasional/diterima/ICGG 2026/Artikel Konferensi Satu ; 2:konferensi_internasional/submitted/ISPRS Geospatial Week 2027/Artikel Konferensi Dua",
        "DB: data publikasi 1 & 2 dari form")
    cek(sql(f"select jenis_publikasi from sipintas.publikasi where tugas_akhir_id='{ta(NIM['reg'])}' and ke=1") == "jurnal_sinta_1_2", "Reguler: Jurnal Nasional (Sinta 1 - Sinta 2) → jurnal_sinta_1_2")
    shot(a, "jalur02_hasil_proses")

    # detail admin: Program, Jalur, Data publikasi 1 & 2 terisi
    a.goto(BASE + f"#/tesis/admin/ta/{ta(NIM['pros'])}"); wait_ready(a)
    cek(a.locator("label:has-text('Program') + select").input_value() == "mbr"
        and a.locator("label:has-text('Jalur publikasi MBR') + select").input_value() == "2", "detail: Program MBR, jalur 2 prosiding")
    cek(a.locator("h2:text-is('Data publikasi 1')").count() == 1 and a.locator("h2:text-is('Data publikasi 2')").count() == 1,
        "detail: Data publikasi 1 & 2 (sebelum seminar tesis dijadwalkan)")
    shot(a, "jalur03_detail")
    a.goto(BASE + f"#/tesis/admin/ta/{ta(NIM['jurnal'])}"); wait_ready(a)
    cek(a.locator("label:has-text('Jalur publikasi MBR') + select").input_value() == "1" and a.locator("h2:text-is('Data publikasi')").count() == 1,
        "detail MBR jurnal: jalur 1 jurnal, satu Data publikasi")
    a.goto(BASE + "#/tesis/admin"); wait_ready(a); a.wait_for_selector("table.data tbody tr"); a.wait_for_timeout(400)
    a.fill("input[type=search]", "Uji MBR"); a.wait_for_timeout(400)
    daftar = a.inner_text("table.data tbody")
    cek("MBR · 2 prosiding" in daftar and "MBR · jurnal" in daftar, "daftar admin: lencana MBR · 2 prosiding / MBR · jurnal")
    br.close()

bersih()
errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal} {errs[:3]}")
