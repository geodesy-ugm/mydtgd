"""Uji UI 18 Des — TESIS Magister by Research (MBR): admin mengubah Program menjadi MBR (jalur jurnal = 1 naskah,
lalu jalur 2 prosiding konferensi = Naskah Publikasi 1 & 2)
(kartu data publikasi + kartu ujian masing-masing, jadwal & tim boleh diubah terpisah), form dosen untuk naskah 2,
Previu Nilai Tesis empat komponen (naskah 1 & 2 masing-masing bobot 0,5 = rata-rata x 1), catatan skala, BA,
daftar admin & rekap (lencana MBR, nilai naskah 1 | 2, CSV), lalu kembali ke Reguler.
Prasyarat: DB uji (migrasi s.d. 20261218000100), emulator :8787.
Data: bagian persiapan 19_uji_tutup_otomatis_tesis.sql (Ketua TAD, Anggota HST, Pembimbing RAN; tanpa nilai)."""
import os, subprocess, csv, io, re
_dir = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(_dir, "uji_ui.py")).read().split("with sync_playwright() as pw:")[0])
PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t"]
sql = lambda s: subprocess.run(PSQL + ["-Atqc", s], check=True, capture_output=True, text=True).stdout.strip()
gagal = []
def cek(k, m):
    print(("OK   " if k else "GAGAL ") + m)
    if not k: gagal.append(m)

siap = open(os.path.join(_dir, "19_uji_tutup_otomatis_tesis.sql")).read().split("-- ---------- kirim nilai final")[0]
open("/tmp/siap_tesis_mbr.sql", "w").write(siap)
r = subprocess.run(PSQL + ["-v", "ON_ERROR_STOP=1", "-q", "-f", "/tmp/siap_tesis_mbr.sql"], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
email = lambda k: sql(f"select o.email from core.dosen d join core.orang o on o.id=d.orang_id where d.kode_dosen='{k}'")
TA = "c0000000-0000-0000-0000-000000000001"
PROP, SEM = "d0000000-0000-0000-0000-000000000001", "e0000000-0000-0000-0000-000000000001"
pub = lambda ke: sql(f"select id from sipintas.ujian where tugas_akhir_id='{TA}' and tahap='publikasi' and ke={ke} order by percobaan desc limit 1")
ADMIN = f"#/tesis/admin/ta/{TA}"

def kirim_sql(nilai):
    """nilai: [(kode_dosen, ujian_id, jumlah_butir, skor)] dikirim final lewat RPC sebagai dosen tsb."""
    baris = ["\\set ON_ERROR_STOP 1", "set role authenticated;"]
    for kode, uid, n, v in nilai:
        baris.append(f"select set_config('request.jwt.claims', json_build_object('email', '{email(kode)}')::text, false);")
        baris.append(f"select sipintas.kirim_nilai('{uid}', (select jsonb_object_agg(i::text, {v}) from generate_series(1, {n}) i), true);")
    open("/tmp/kirim_mbr.sql", "w").write("\n".join(baris) + "\n")
    r = subprocess.run(PSQL + ["-q", "-f", "/tmp/kirim_mbr.sql"], capture_output=True, text=True)
    assert r.returncode == 0 and "ERROR" not in r.stderr, r.stderr

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, "afiat@ugm.ac.id", "Afiat")
    # ---------- 1. Reguler: satu naskah, hanya baca (tidak berubah)
    a.goto(BASE + ADMIN); wait_ready(a)
    prog = a.locator("label:has-text('Program') + select")
    cek(prog.count() == 1 and prog.input_value() == "reguler", "detail admin tesis: field Program, default Reguler")
    cek(a.locator("h2", has_text="Naskah Publikasi 2").count() == 0 and a.locator("h2:text-is('Naskah Publikasi')").count() == 1
        and a.locator("h2:text-is('Data publikasi')").count() == 1, "Reguler: satu kartu Naskah Publikasi + Data publikasi (tanpa nomor)")
    cek(a.locator(".notice", has_text="Jadwal dan tim penguji mengikuti seminar tesis").count() == 1, "Reguler: jadwal naskah publikasi tetap mengikuti seminar tesis (hanya baca)")
    jalur = a.locator("label:has-text('Jalur publikasi MBR') + select")
    cek(jalur.count() == 1 and not jalur.is_visible(), "Reguler: field Jalur publikasi MBR tersembunyi")

    # ---------- 2a. ubah ke MBR jalur jurnal internasional: tetap satu naskah
    prog.select_option("mbr")
    cek(jalur.is_visible() and jalur.input_value() == "1", "MBR: field Jalur publikasi MBR tampil (bawaan 1 jurnal internasional)")
    a.click("button:has-text('Simpan data tesis')")
    a.wait_for_selector("dialog >> text=jalur 1 jurnal internasional bereputasi")
    a.click("dialog >> button:text-is('Ubah')"); print("   toast:", toast_text(a)); a.wait_for_timeout(1200); wait_ready(a)
    cek(sql(f"select program || '|' || jumlah_naskah from sipintas.tugas_akhir where id='{TA}'") == "mbr|1" and not pub(2)
        and a.locator("h2", has_text="Naskah Publikasi 2").count() == 0, "MBR jalur jurnal: satu naskah publikasi (tanpa Naskah Publikasi 2)")

    # ---------- 2b. jalur 2 prosiding konferensi internasional: dua naskah
    a.locator("label:has-text('Jalur publikasi MBR') + select").select_option("2")
    a.click("button:has-text('Simpan data tesis')")
    a.wait_for_selector("dialog >> text=2 prosiding konferensi internasional bereputasi")
    dlg = a.inner_text("dialog")
    cek("rata-rata Naskah Publikasi 1 & 2" in dlg and "/ 8" in dlg, "dialog konfirmasi menjelaskan rumus MBR jalur prosiding")
    a.click("dialog >> button:text-is('Ubah')"); print("   toast:", toast_text(a))
    a.wait_for_selector("h2:text-is('Naskah Publikasi 2')", timeout=10000)
    cek(sql(f"select program || '|' || jumlah_naskah from sipintas.tugas_akhir where id='{TA}'") == "mbr|2", "DB: program = mbr, 2 naskah")
    P1, P2 = pub(1), pub(2)
    cek(bool(P2) and sql(f"select count(*) from sipintas.penguji where ujian_id='{P2}'") == "3"
        and sql(f"select tanggal = (select tanggal from sipintas.ujian where id='{SEM}') from sipintas.ujian where id='{P2}'") == "t",
        "DB: Naskah Publikasi 2 dibuat dengan jadwal & tim seminar tesis")
    cek(a.locator(".pub-group").count() == 2 and a.locator("h2:text-is('Data publikasi 1')").count() == 1
        and a.locator("h2:text-is('Data publikasi 2')").count() == 1 and a.locator("h2:text-is('Naskah Publikasi 1')").count() == 1,
        "MBR: dua grup (Data publikasi 1/2 + kartu Naskah Publikasi 1/2)")
    g2 = a.locator(".pub-group").nth(1)
    cek(g2.locator("input[type=date]").get_attribute("readonly") is None and g2.locator("select:disabled").count() <= 1
        and g2.locator("button:has-text('Simpan ujian & penguji')").count() == 1, "MBR: jadwal & panel naskah 2 dapat diubah")
    shot(a, "mbr01_admin_detail")

    # ---------- 3. jadwal & tim naskah 2 diubah terpisah
    g2.locator("input[type=date]").fill("2027-01-15")
    g2.locator("input[list^=ruang]").fill("Ruang Sidang MBR")
    ket2 = g2.locator("tr", has_text="Ketua").locator("select")
    pilihan = [o for o in ket2.locator("option").evaluate_all("os => os.map(o => o.value)") if o]
    hst, ran, tad = (sql(f"select orang_id from core.dosen where kode_dosen='{k}'") for k in ("HST", "RAN", "TAD"))
    baru = next(o for o in pilihan if o not in (hst, ran, tad))
    ket2.select_option(baru)
    g2.locator("button:has-text('Simpan ujian & penguji')").click(); print("   toast:", toast_text(a))
    a.wait_for_selector("h2:text-is('Naskah Publikasi 2')")
    cek(sql(f"select tanggal::text || '|' || ruang from sipintas.ujian where id='{P2}'") == "2027-01-15|Ruang Sidang MBR"
        and sql(f"select orang_id from sipintas.penguji where ujian_id='{P2}' and peran='ketua'") == baru,
        "naskah 2: jadwal, ruang & Ketua tersimpan terpisah")
    cek(sql(f"select tanggal = (select tanggal from sipintas.ujian where id='{SEM}') from sipintas.ujian where id='{P1}'") == "t"
        and sql(f"select orang_id from sipintas.penguji where ujian_id='{P1}' and peran='ketua'") == tad,
        "naskah 1 tidak ikut berubah")
    # Ketua naskah 2 kembali TAD (agar form dosen di bawah memakai panel yang sama)
    a.locator(".pub-group").nth(1).locator("tr", has_text="Ketua").locator("select").select_option(tad)
    a.locator(".pub-group").nth(1).locator("button:has-text('Simpan ujian & penguji')").click(); toast_text(a)
    a.wait_for_selector("h2:text-is('Naskah Publikasi 2')"); a.wait_for_timeout(1500)
    cek(sql(f"select orang_id from sipintas.penguji where ujian_id='{P2}' and peran='ketua'") == tad, "Ketua naskah 2 dikembalikan")

    # ---------- 4. daftar admin: lencana MBR + naskah 1 & 2
    a.goto(BASE + "#/tesis/admin"); wait_ready(a); a.wait_for_selector("table.data tbody tr"); a.wait_for_timeout(500)
    a.fill("input[type=search]", "Uji Tutup Tesis 1"); a.wait_for_timeout(300)
    row = a.locator("table.data tbody tr").first.inner_text()
    cek("MBR · 2 prosiding" in row and "Naskah 1" in row and "Naskah 2" in row, "daftar admin: lencana MBR · 2 prosiding, kolom publikasi Naskah 1 & 2")
    shot(a, "mbr02_admin_daftar")

    # ---------- 5. dosen: form naskah 2 & previu seminar tesis empat komponen
    pb = page_as(br, email("RAN"), "Ruli Andaru")
    pb.goto(BASE + "#/tesis"); wait_ready(pb)
    tab = pb.locator(".tabs button, [role=tab]", has_text="Naskah Publikasi")
    n_tab = int((re.findall(r"\d+", tab.inner_text()) or ["0"])[-1]) if tab.count() == 1 else 0
    cek(n_tab >= 2, f"beranda Pembimbing: tab Naskah Publikasi memuat kartu naskah 1 & 2 ({n_tab} kartu)")
    tab.click(); pb.wait_for_timeout(300)
    meta = " ".join(pb.locator(".meta").all_inner_texts())
    cek("Tahap: Naskah Publikasi 1" in meta and "Tahap: Naskah Publikasi 2" in meta, "kartu beranda: Naskah Publikasi 1 & 2")
    pb.goto(BASE + f"#/tesis/nilai/{P2}"); wait_ready(pb)
    try: pb.wait_for_selector("h2:has-text('Previu Nilai Naskah Publikasi 2 Tesis')", timeout=8000); ok = True
    except Exception: ok = False
    cek(ok and pb.locator("h2:text-is('Data publikasi 2')").count() == 1, "form naskah 2: Data publikasi 2 + Previu Nilai Naskah Publikasi 2 Tesis")
    cek("naskah publikasi 2" in pb.locator(".page-head .eyebrow").inner_text().lower(), "judul form: Tesis · Naskah Publikasi 2")
    for i in range(1, 11): pb.fill(f"#skor-{i}", "74")
    pb.click("button:has-text('Lihat previu nilai')"); pb.wait_for_selector(".previu-tabel")
    hp = pb.inner_text(".previu-tabel thead")
    cek("Naskah Publikasi 2" in hp and "Naskah Publikasi 1" not in hp and "Seminar Tesis" not in hp, "previu naskah 2: hanya kolom Naskah Publikasi 2")
    cek("rata-rata Naskah Publikasi 1 & 2 ×1" in pb.inner_text(".skala-huruf"), "catatan skala: rata-rata Naskah Publikasi 1 & 2 ×1")
    shot(pb, "mbr03_form_naskah2")

    kirim_sql([("HST", PROP, 10, 80), ("TAD", PROP, 10, 80), ("RAN", PROP, 10, 82),
               ("TAD", P1, 10, 84), ("HST", P1, 10, 84), ("RAN", P1, 10, 84),
               ("TAD", P2, 10, 72), ("HST", P2, 10, 72),
               ("TAD", SEM, 9, 82), ("HST", SEM, 9, 84)])
    s = page_as(br, email("RAN"), "Ruli Andaru"); s.goto(BASE + f"#/tesis/nilai/{SEM}"); wait_ready(s)
    for i in range(1, 10): s.fill(f"#skor-{i}", "83")
    s.click("button:has-text('Lihat previu nilai')"); s.wait_for_selector(".previu-tabel")
    hs = s.inner_text(".previu-tabel thead"); bs = s.inner_text(".previu-tabel tbody"); ks = s.inner_text(".previu-isi p")
    print("   head:", hs.replace("\n", " | ")); print("   body:", bs.replace("\n", " ").replace("\t", " | ")); print("   ket:", ks)
    cek(-1 < hs.find("Seminar Proposal") < hs.find("Naskah Publikasi 1") < hs.find("Naskah Publikasi 2") < hs.find("Seminar Tesis")
        and "Nilai Akhir Tesis" in hs, "previu seminar tesis MBR: 4 komponen urut Proposal, NP1, NP2, Seminar Tesis")
    # proposal 0.25*80+0.25*80+0.5*82 = 81; NP1 84; NP2 0.25*72*2+0.5*74 = 73; seminar 0.25*82+0.25*84+0.5*83 = 83
    # NA = (2*81 + 0.5*84 + 0.5*73 + 5*83) / 8 = 81.9375 -> 81.94
    cek("81.94" in bs and "73.00" in bs and "84.00" in bs, "previu: NA 81.94 (naskah 1 & 2 dirata-rata), isian naskah 2 Pembimbing ikut dihitung")
    cek("0,5 × NA Naskah Publikasi 1 + 0,5 × NA Naskah Publikasi 2" in ks and "/ 8" in ks and "dirata-rata" in ks, "rumus di previu menyebut rata-rata naskah 1 & 2")
    s.locator(".previu").scroll_into_view_if_needed(); shot(s, "mbr04_previu_tesis")
    s.context.close()

    # Pembimbing mengirim naskah 2 & seminar tesis -> rekap lengkap
    kirim_sql([("RAN", P2, 10, 74), ("RAN", SEM, 9, 83)])
    cek(sql(f"select concat_ws('|', round(nilai_publikasi1,2), round(nilai_publikasi2,2), round(nilai_publikasi,2), round(nilai_ta,2), huruf) from sipintas.v_rekap where tugas_akhir_id='{TA}'")
        == "84.00|73.00|78.50|81.94|A-", "DB v_rekap: NP1 84, NP2 73, rata-rata 78.50, NA 81.94 A-")

    # ---------- 6. BA naskah 2
    k = page_as(br, email("TAD"), "Trias Aditya"); k.goto(BASE + f"#/tesis/ba/{P2}"); wait_ready(k)
    txt = k.inner_text("#app")
    cek("berita acara · naskah publikasi 2" in txt.lower() and "Magister by Research" in txt, "BA naskah 2: judul bernomor + catatan MBR")
    k.context.close()

    # ---------- 7. rekap admin + CSV + rincian
    a.goto(BASE + "#/tesis/rekap"); wait_ready(a)
    a.fill("input[type=search]", "Uji Tutup Tesis 1"); a.wait_for_timeout(300)
    row = a.locator("table.data tbody tr").first
    rt = row.inner_text()
    print("   rekap:", rt.replace("\n", " ").replace("\t", " | "))
    cek("MBR" in rt and "78.50" in rt and "84.00 | 73.00" in rt and "81.94" in rt, "rekap: lencana MBR, publikasi 78.50 (84.00 | 73.00), NA 81.94")
    cek("Magister by Research (MBR)" in a.inner_text("#app"), "rekap: keterangan rumus MBR")
    with a.expect_download() as dl: a.click("button:has-text('Unduh CSV')")
    isi_csv = open(dl.value.path(), encoding="utf-8-sig").read()
    rows = list(csv.reader(io.StringIO(isi_csv)))
    hd = rows[0]; rr = next(x for x in rows if x[1] == "Uji Tutup Tesis 1")
    cek("Program" in hd and "Nilai Naskah Publikasi 1" in hd and "Nilai Naskah Publikasi 2" in hd
        and rr[hd.index("Program")] == "MBR" and rr[hd.index("Nilai Naskah Publikasi 1")] == "84.00" and rr[hd.index("Nilai Naskah Publikasi 2")] == "73.00",
        "CSV rekap: kolom Program + Nilai Naskah Publikasi 1/2")
    row.click(); a.wait_for_selector("dialog table")
    dt = a.inner_text("dialog")
    cek("Naskah Publikasi 1" in dt and "Naskah Publikasi 2" in dt and "Magister by Research" in dt, "rincian rekap: baris Naskah Publikasi 1 & 2")
    shot(a, "mbr05_rekap_rincian"); a.click("dialog >> button:has-text('Tutup')")

    n_err = len(errors)          # setelah ini penolakan DB (400) memang diharapkan
    # ---------- 8. kembali ke Reguler ditolak karena naskah 2 sudah dinilai
    a.goto(BASE + ADMIN); wait_ready(a)
    a.locator("label:has-text('Program') + select").select_option("reguler")
    a.click("button:has-text('Simpan data tesis')"); a.click("dialog >> button:text-is('Ubah')")
    t = toast_text(a); print("   toast:", t)
    cek(sql(f"select program from sipintas.tugas_akhir where id='{TA}'") == "mbr", "MBR -> Reguler ditolak bila naskah 2 sudah dinilai")
    br.close()

subprocess.run(PSQL + ["-q", "-c", "delete from sipintas.tugas_akhir where id::text like 'c0000000%'; delete from core.mahasiswa where nim like '25/59920_/PTK/1792_'; delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id'"])
errs = [e for e in errors[:n_err] if "404" not in e] + [e for e in errors[n_err:] if "404" not in e and "400" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal} {errs[:3]}")
