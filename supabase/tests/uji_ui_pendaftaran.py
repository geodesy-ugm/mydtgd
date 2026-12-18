"""Uji UI 25 Nov: kotak masuk pendaftaran (CSV Google Form proposal & akhir), proses, jadwal massal,
dan draf otomatis (tanpa tombol Simpan draf untuk dosen skripsi).
Prasyarat: DB uji dengan migrasi 20261125000100, emulator pgrest_mini di :8787 (web uji: siapkan_web_uji.sh),
file CSV respons di /tmp/gt/proposal.csv dan /tmp/gt/akhir.csv (data pribadi — tidak di-commit)."""
import os, subprocess, re
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui.py")).read()
exec(_src.split("with sync_playwright() as pw:")[0])

PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-Atqc"]
sql = lambda s: subprocess.run(PSQL + [s], check=True, capture_output=True, text=True).stdout.strip()
OUT = "/home/claude/sip/test/shots/"
os.makedirs(OUT, exist_ok=True)
gagal = []
def cek(kond, pesan):
    print(("OK   " if kond else "GAGAL ") + pesan)
    if not kond: gagal.append(pesan)

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, "helmy@ugm.ac.id", "Helmy Noor Ardian")
    a.goto(BASE + "#/skripsi/admin"); wait_ready(a)
    cek(a.locator("a:has-text('Pendaftaran seminar')").count() == 1, "tombol Pendaftaran seminar di daftar admin")
    a.click("a:has-text('Pendaftaran seminar')"); wait_ready(a)
    cek("Pendaftaran Seminar" in a.inner_text("h1"), "halaman pendaftaran terbuka")

    # --- 1. unggah CSV form proposal (sejak 1 Nov 2026)
    a.fill("input[aria-label='Hanya respons sejak']", "2026-11-01")
    a.set_input_files("input[aria-label='File CSV']", "/tmp/gt/proposal.csv")
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(600)
    teks = a.inner_text(".sumber-pendaftaran")
    m = re.search(r"(\d+) respons siap dimasukkan", teks)
    print("   ", teks.split("\n")[-3:])
    cek(m and int(m.group(1)) >= 20, f"respons proposal sejak 1 Nov terbaca ({m and m.group(1)})")
    a.click("button:has-text('Masukkan ke kotak masuk')")
    print("   toast:", toast_text(a)); a.wait_for_timeout(800)
    n_inbox = int(sql("select count(*) from sipintas.pendaftaran where tahap='proposal' and status='baru'"))
    cek(n_inbox == int(m.group(1)), f"kotak masuk proposal berisi {n_inbox}")
    # unggah ulang → tidak ganda
    a.set_input_files("input[aria-label='File CSV']", "/tmp/gt/proposal.csv")
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(400)
    a.click("button:has-text('Masukkan ke kotak masuk')"); t2 = toast_text(a)
    cek(t2.startswith("0 respons baru"), "unggah ulang tidak menggandakan: " + t2)
    shot(a, "p01_kotak_masuk")
    tbl = a.inner_text("table.tabel-pendaftaran tbody")
    cek("daftar 2×" in tbl, "pendaftar ganda ditandai")
    cek("Pilih pembimbing" in tbl or "Buat data baru" in tbl, "rencana tindakan tampil")

    # --- 2. proses semua yang siap
    a.click("button:has-text('Pilih semua yang siap')")
    btn = a.locator('.sticky-aksi .btn-primary')
    print("   ", btn.inner_text())
    btn.click(); a.wait_for_selector("#dialog[open]"); a.click("#dialog .btn-primary")
    a.wait_for_selector("text=Hasil proses", timeout=15000); wait_ready(a)
    print("   toast:", toast_text(a))
    shot(a, "p02_hasil_proses")
    n_ta = int(sql("select count(*) from sipintas.pendaftaran p where p.tahap='proposal' and p.status='diproses'"))
    n_abaikan = int(sql("select count(*) from sipintas.pendaftaran p where p.tahap='proposal' and p.status='diabaikan'"))
    cek(n_ta >= 15, f"pendaftaran diproses: {n_ta}, digantikan: {n_abaikan}")
    st = sql("select t.status||'|'||coalesce(d.kode_dosen,'-') from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id "
             "left join sipintas.pembimbing pb on pb.tugas_akhir_id=t.id and pb.urutan=1 left join core.dosen d on d.orang_id=pb.orang_id "
             "where m.nim='23/521238/TK/57495'")
    cek(st == "seminar_proposal|YLK", "skripsi baru: status seminar_proposal, pembimbing YLK (" + st + ")")
    sisa = int(sql("select count(*) from sipintas.pendaftaran where tahap='proposal' and status='baru'"))
    print("    sisa di kotak masuk (perlu koreksi):", sisa)

    # --- 3. jadwal massal seminar proposal
    a.click("a:has-text('Atur jadwal seminar proposal')"); wait_ready(a)
    cek("Jadwal Seminar" in a.inner_text("h1"), "halaman jadwal massal")
    a.fill("input[aria-label='Tanggal']", "2026-12-03")
    a.fill("input[aria-label='Ruang']", "Ruang Sidang 1")
    rows = a.locator("table.data tbody tr")
    cek(rows.count() >= 6, f"kandidat belum terjadwal: {rows.count()}")
    # pilih 6 pertama dengan pembimbing bukan RAN/DAT
    dipilih = 0
    for i in range(rows.count()):
        if dipilih == 6: break
        pb = rows.nth(i).locator("td").nth(3).inner_text()
        if "Ruli" in pb or "Atunggal" in pb: continue
        rows.nth(i).locator("input[type=checkbox]").check(); dipilih += 1
    a.select_option("select[aria-label='Penguji 1 (semua)']", label="Ir. Ruli Andaru, S.T., M.Eng., Ph.D. (RAN)")
    a.select_option("select[aria-label='Penguji 2 (semua)']", label="Dr. Dedi Atunggal S.P., S.T., M.Sc. (DAT)")
    a.click("button:has-text('Isi penguji ke semua yang dipilih')")
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(800)
    print("   periksa:", a.inner_text(".card:last-of-type .notice").split("\n")[0] if a.locator(".card .notice").count() else "-")
    a.click("button:has-text('Simpan jadwal 6')"); a.wait_for_selector("#dialog[open]"); a.click("#dialog .btn-primary")
    print("   toast:", toast_text(a)); wait_ready(a)
    n_uj = int(sql("select count(*) from sipintas.ujian u where u.tahap='proposal' and u.tanggal='2026-12-03' and u.ruang='Ruang Sidang 1'"))
    n_pg = int(sql("select count(*) from sipintas.penguji g join sipintas.ujian u on u.id=g.ujian_id where u.tanggal='2026-12-03'"))
    cek(n_uj == 6 and n_pg == 18, f"6 ujian dibuat dengan 18 penguji (ujian {n_uj}, penguji {n_pg})")
    shot(a, "p03_jadwal")

    # --- 4. form seminar akhir: memperbarui skripsi yang sama
    a.goto(BASE + "#/skripsi/admin/pendaftaran?tahap=akhir"); wait_ready(a)
    a.fill("input[aria-label='Hanya respons sejak']", "2026-10-20")
    a.set_input_files("input[aria-label='File CSV']", "/tmp/gt/akhir.csv")
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(400)
    a.click("button:has-text('Masukkan ke kotak masuk')"); print("   toast:", toast_text(a)); a.wait_for_timeout(600)
    tbl = a.inner_text("table.tabel-pendaftaran tbody")
    cek("Revisi Proposal → seminar akhir" in tbl, "rencana: revisi proposal → seminar akhir")
    a.click("button:has-text('Pilih semua yang siap')")
    a.locator('.sticky-aksi .btn-primary').click(); a.wait_for_selector("#dialog[open]"); a.click("#dialog .btn-primary")
    a.wait_for_selector("text=Hasil proses", timeout=15000); wait_ready(a)
    st = sql("select t.status||'|'||coalesce(t.judul_akhir,'')||'|'||(t.link_naskah is not null) from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='22/504138/TK/55123'")
    cek(st.startswith("seminar_akhir|Evaluasi Akurasi Posisi GNSS") and st.endswith("|true"), "skripsi yang sama → seminar akhir + judul + naskah")
    n_ta_abil = sql("select count(*) from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='22/504138/TK/55123'")
    cek(n_ta_abil == "1", "tidak ada data skripsi ganda")
    shot(a, "p04_akhir")

    # --- 5. draf otomatis (dosen penguji pada jadwal baru)
    uid, email = sql("select u.id||'|'||o.email from sipintas.ujian u join sipintas.penguji g on g.ujian_id=u.id and g.peran='penguji1' "
                     "join core.orang o on o.id=g.orang_id where u.tanggal='2026-12-03' limit 1").split("|")
    d = page_as(br, email, "Penguji")
    d.goto(BASE + f"#/skripsi/nilai/{uid}"); wait_ready(d)
    cek(d.locator("button:has-text('Simpan draf')").count() == 0, "tidak ada tombol Simpan draf untuk dosen")
    inp = d.locator(".rubric-row input")
    for i in range(3): inp.nth(i).fill(str(80 + i))
    d.wait_for_timeout(2600)
    info = d.inner_text(".autosave")
    cek("Tersimpan otomatis" in info, "indikator: " + info)
    r = sql(f"select p.dikunci||'|'||coalesce(p.nilai::text,'null')||'|'||(select count(*) from sipintas.penilaian_item i where i.penilaian_id=p.id) "
            f"from sipintas.penilaian p where p.ujian_id='{uid}' and p.peran='penguji1'")
    cek(r == "false|null|3", "draf sebagian tersimpan (belum terkunci, nilai kosong, 3 butir): " + r)
    d.reload(); wait_ready(d)
    cek(d.locator(".rubric-row input").nth(1).input_value() == "81", "isian pulih setelah muat ulang")
    for i in range(inp.count()): inp.nth(i).fill("85")
    d.wait_for_timeout(2600)
    r = sql(f"select p.dikunci||'|'||coalesce(p.nilai::text,'null') from sipintas.penilaian p where p.ujian_id='{uid}' and p.peran='penguji1'")
    cek(r == "false|85.00", "draf lengkap: nilai terhitung, belum terkunci: " + r)
    shot(d, "p05_autosave")
    # admin membuka input atas nama penguji → nilai dipulihkan
    a.goto(BASE + f"#/skripsi/nilai/{uid}?peran=penguji1"); wait_ready(a)
    cek(a.locator(".rubric-row input").first.input_value() == "85", "admin melihat isian draf penguji")
    br.close()

errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal}")
