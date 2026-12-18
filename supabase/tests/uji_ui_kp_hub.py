"""Uji UI Hub Pendaftaran KP (tab KP di Hub Mahasiswa sipintas/hub.html#/kp, dulu kp.html; DRAF superadmin) + tab Pendaftaran di Admin KP + logbook di formulir dosen.
Alur: mahasiswa tanpa akses → ketua membuat pengajuan & mengundang → anggota menerima/menolak → rencana (peta) → ajukan →
superadmin: tab Pendaftaran (admin KP biasa tidak melihatnya), arahkan ke dosen lain & setujui → kelompok masuk penilaian →
ketua ubah tanggal (tersinkron) → siap berangkat → logbook anggota → dosen pembimbing memeriksa dari formulir SIPINTAS →
mahasiswa melihat catatan → laporan akhir & poster → ekspor CSV format Google Form.
Jalankan: tests/uji_ui_kp_hub.sh (DB uji db_kp_hub.sh + emulator PostgREST + Chrome headless). Data mahasiswa uji fiktif.
"""
import os
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui_kp.py"), encoding="utf-8").read()
exec(_src[:_src.index("with sync_playwright")])
OUT = "/home/claude/shots_kp_hub/"; os.makedirs(OUT, exist_ok=True)
HUB = BASE + "hub.html#/kp"   # sejak 8 Des 2026 (PRGG) Pendaftaran KP = tab di Hub Mahasiswa; kp.html mengalihkan ke sini
SUPER = ("calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
M = {i: (f"hubui{i}@mail.ugm.ac.id", f"Hub UI Mahasiswa {i}", f"25/99940{i}/TK/9940{i}") for i in range(1, 5)}

# mahasiswa uji fiktif: 1–3 diberi akses kpdaftar, 4 tidak
for i, (email, nama, nim) in M.items():
    db("insert into core.orang (email, nama, catatan) values (%s, %s, 'uji UI hub KP') on conflict do nothing", email, nama)
    db("insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, %s, 2025, 'S1' from core.orang where email = %s on conflict do nothing", nim, email)
    if i <= 3:
        db("insert into core.akses (orang_id, aplikasi_id, level) select id, 'kpdaftar', 'pengguna' from core.orang where email = %s on conflict do nothing", email)
# periode KP terbuka untuk tujuan persetujuan (dibuat lewat RPC sebagai superadmin agar komponen & rubrik tersalin)
db("select set_config('request.jwt.claims', '{\"email\":\"calvin.wijaya@mail.ugm.ac.id\"}', true); "
   "select sipintas.kp_buat_periode('2031/2032', 'KP 2031/2032 (uji hub)', null, null, null, null, null)")
PER = db("select id from sipintas.kp_periode where kode = '2031/2032'")[0][0]



def buka_tab(p, nama):
    """Klik tab; bila tab dipindah ke menu "Lainnya" (layar sempit), buka lewat menu itu."""
    t = p.locator(f".tabs button:has-text('{nama}'):not(.tabs-lain-item)").first
    if t.is_visible():
        t.click()
    else:
        p.click(".tabs-lain-btn"); p.click(f".tabs-lain-menu .tabs-lain-item:has-text('{nama}')")

def buka_hub(br, i):
    p = page_as(br, M[i][0], M[i][1]) if isinstance(i, int) else page_as(br, *i)
    p.goto(HUB); ready(p)
    return p


with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 0. akses
    p = buka_hub(br, 4)
    cek("Belum dibuka untuk akun Anda" in p.locator("#app").inner_text() and "Google Form Kaprodi" in p.locator("#app").inner_text(),
        "mahasiswa tanpa akses kpdaftar: halaman 'belum dibuka' (draf)")
    p.context.close()
    p = buka_hub(br, SUPER)
    cek("tidak terdaftar sebagai mahasiswa" in p.locator("#app").inner_text() and p.locator("a:has-text('Buka Admin Kerja Praktik')").count() == 1
        and "Verifikator" in p.locator("#userRoles").inner_text(), "superadmin (bukan mahasiswa): info + tautan ke Admin KP")
    p.context.close()

    # ---------- 1. ketua membuat pengajuan & mengundang
    k = buka_hub(br, 1)
    cek(k.locator(".brand strong").inner_text() == "Hub Mahasiswa" and "Uji coba" in k.locator(".kph-draf").inner_text()
        and "Pendaftaran KP" in k.locator("#app h1").inner_text(), "hub: judul Hub Mahasiswa, tab KP & catatan uji coba")
    cek(k.locator("#mainNav a").evaluate_all("els => els.map(e => e.getAttribute('href'))") == ["#/kp"],
        "mahasiswa uji coba KP saja: tab Kerja Praktik saja (Skripsi butuh akses skripsilog sejak 8 Des)")
    k.goto(BASE + "kp.html"); k.wait_for_url("**/hub.html#/kp"); ready(k)
    cek("Pendaftaran KP" in k.locator("#app h1").inner_text(), "tautan lama kp.html dialihkan ke Hub Mahasiswa tab KP")
    k.click("button:has-text('Buat pengajuan KP')"); konfirmasi(k)
    cek("Pengajuan dibuat" in toast(k), "ketua membuat pengajuan"); ready(k)
    cek(k.locator(".kph-tahap li.kini").inner_text() == "Pembentukan kelompok" or k.locator(".kph-tahap li.kini").inner_text() == "Rencana KP",
        "tahap tampil")
    for i in (2, 3):
        k.fill("input[aria-label='NIM anggota yang diundang']", M[i][2])
        k.click(".kph-undang button")
        t = toast(k); cek("Undangan dikirim" in t, f"undang mahasiswa {i}: {t}"); ready(k)
    k.fill("input[aria-label='NIM anggota yang diundang']", "25/888888/TK/88888"); k.click(".kph-undang button")
    cek("belum terdaftar" in toast(k), "undang NIM tak terdaftar ditolak dengan pesan jelas")
    cek(k.locator(".kph-anggota li").count() == 3 and k.locator(".kph-anggota .badge", has_text="Menunggu jawaban").count() == 2, "2 undangan menunggu jawaban")
    shot(k, "1_ketua_undang")

    # ---------- 2. anggota menerima / menolak
    a2 = buka_hub(br, 2)
    cek(a2.locator(".kph-undangan").count() == 1 and M[1][1] in a2.locator(".kph-undangan h2").inner_text(), "anggota 2 melihat undangan dari ketua")
    shot(a2, "2_undangan", full=False)
    a2.click("button:has-text('Terima & bergabung')")
    cek("bergabung" in toast(a2), "anggota 2 menerima"); ready(a2)
    cek(a2.locator("button:has-text('Simpan rencana')").count() == 0 and a2.locator("input[placeholder='mis. Badan Informasi Geospasial']").is_disabled(),
        "anggota (bukan ketua): rencana hanya-baca")
    a3 = buka_hub(br, 3)
    a3.click(".kph-undangan button:has-text('Tolak')"); konfirmasi(a3)
    cek("ditolak" in toast(a3), "anggota 3 menolak"); ready(a3)
    cek("Belum ada pengajuan" in a3.locator("#app").inner_text(), "anggota 3 kembali tanpa pengajuan")

    # ---------- 3. ketua mengisi rencana & mengajukan
    k.reload(); ready(k)
    k.locator(".kph-anggota li", has_text=M[3][1]).locator("button:has-text('Hapus')").click()
    cek("dihapus" in toast(k), "ketua menghapus undangan yang ditolak"); ready(k)
    k.click("button:has-text('Ajukan ke Kaprodi/admin')"); konfirmasi(k)
    t = toast(k); cek("lengkapi" in t, f"ajukan sebelum rencana lengkap ditolak: {t}"); ready(k)
    k.fill("input[placeholder='mis. Badan Informasi Geospasial']", "Badan Uji Pemetaan")
    k.locator(".field", has_text="Alamat instansi").locator("input").fill("Jl. Uji No. 2, Bogor")
    k.locator(".field", has_text="Kontak instansi").locator("input").fill("Pak Uji (0811-0000-000)")
    k.locator(".field", has_text="Tanggal mulai").locator("input").fill("2031-07-07")
    k.locator(".field", has_text="Tanggal selesai").locator("input").fill("2031-08-15")
    k.locator(".field", has_text="Judul / tema").locator("textarea").fill("Pemetaan Batas Bidang Uji")
    k.wait_for_function("document.querySelectorAll('select[aria-label=\"Calon dosen pembimbing\"] option').length > 5")
    sel = k.locator("select[aria-label='Calon dosen pembimbing']")
    sel.select_option(label=sel.locator("option", has_text="DYN ·").inner_text())
    k.locator(".field", has_text="Tautan proposal").locator("input").fill("drive.google.com/proposal")
    k.click("button:has-text('Simpan rencana')")
    cek("http" in toast(k), "tautan tanpa http(s) ditolak di browser")
    k.locator(".field", has_text="Tautan proposal").locator("input").fill("https://drive.google.com/proposal-ui")
    k.wait_for_function("!!document.querySelector('.kph-peta.leaflet-container')")
    k.locator(".kph-peta").click(position={"x": 200, "y": 120})
    cek("Titik lokasi:" in k.locator(".kph-peta + .kph-aksi").inner_text(), "klik peta menandai titik lokasi")
    k.click("button:has-text('Simpan rencana')")
    cek("tersimpan" in toast(k), "rencana tersimpan"); ready(k)
    d = db("select instansi, kontak_instansi, tanggal_mulai::text, lat is not null, link_proposal from sipintas.kp_daftar d join core.orang o on o.id = d.ketua_id where o.email = %s", M[1][0])[0]
    cek(d == ("Badan Uji Pemetaan", "Pak Uji (0811-0000-000)", "2031-07-07", True, "https://drive.google.com/proposal-ui"), "DB: rencana + koordinat tersimpan")
    k.click("button:has-text('Ajukan ke Kaprodi/admin')"); konfirmasi(k)
    cek("dikirim" in toast(k), "ketua mengajukan"); ready(k)
    cek(k.locator(".kph-tahap li.kini").inner_text() == "Diajukan" and "Menunggu keputusan" in k.locator("#app").inner_text(), "status: diajukan, menunggu keputusan")
    shot(k, "3_diajukan")

    # ---------- 4. verifikator (superadmin) di SIPINTAS → Admin KP → Pendaftaran
    sg = page_as(br, "sigitm@ugm.ac.id", "Sigit")
    sg.goto(BASE + "#/kp/admin"); ready(sg); sg.wait_for_selector(".tabs button")
    cek(sg.locator(".tabs button", has_text="Pendaftaran").count() == 0, "admin KP biasa (sigitm@) tidak melihat tab Pendaftaran selama draf")
    sg.context.close()
    s = page_as(br, *SUPER)
    s.goto(BASE + "#/kp/admin"); ready(s); s.wait_for_selector(".tabs button")
    buka_tab(s, "Pendaftaran (draf)")
    s.wait_for_selector("table.data .kph-baris")
    cek(s.locator(".stats .stat", has_text="Menunggu persetujuan").locator("b").inner_text() == "1", "superadmin: 1 pengajuan menunggu persetujuan")
    s.locator("button[aria-label^='Periksa pengajuan']").first.click()
    s.wait_for_selector("#dialog[open] select[aria-label='Dosen pembimbing yang ditetapkan']")
    dlg = s.locator("#dialog[open]")
    cek("Badan Uji Pemetaan" in dlg.inner_text() and "(calon)" in dlg.locator("select[aria-label='Dosen pembimbing yang ditetapkan'] option:checked").inner_text(),
        "dialog periksa: data pengajuan + calon terpilih dengan beban dosen")
    dlg.locator("button:has-text('Minta revisi')").click()
    cek("catatan" in toast(s).lower(), "minta revisi tanpa catatan ditolak")
    sp = dlg.locator("select[aria-label='Dosen pembimbing yang ditetapkan']")
    sp.select_option(label=sp.locator("option", has_text="HST ·").inner_text())
    pr = dlg.locator("select[aria-label='Periode penilaian KP']")
    pr.select_option(label=pr.locator("option", has_text="2031/2032").inner_text())
    dlg.locator("textarea[aria-label='Catatan verifikator']").fill("Diarahkan ke HST")
    shot(s, "4_periksa", full=False)
    dlg.locator("button:has-text('Setujui & masukkan ke penilaian')").click()
    s.wait_for_selector(".toast"); s.wait_for_timeout(400)
    t = " | ".join(s.locator(".toast").all_inner_texts()); s.evaluate("document.getElementById('toastZone').replaceChildren()")
    cek("diarahkan ke dosen lain" in t, "peringatan: pembimbing diarahkan ke dosen lain")
    cek("Disetujui → kelompok 1 2031/2032" in t and "HST" in t, f"disetujui → kelompok 1 periode 2031/2032, pembimbing HST: {t}")
    kel = db("select v.id, v.pembimbing_kode, v.instansi, v.jumlah_anggota from sipintas.v_kp_kelompok v where v.periode_id = %s and v.no = 1", PER)[0]
    cek(kel[1:] == ("HST", "Badan Uji Pemetaan", 2), "DB: kelompok penilaian dibuat (HST, instansi, 2 anggota)")
    s.wait_for_selector("table.data .kph-baris")
    cek(s.locator(".kph-baris").first.locator(".badge").first.inner_text() == "Disetujui", "daftar pendaftaran: status Disetujui")

    # ---------- 5. ketua: ubah tanggal (tersinkron) → siap berangkat
    k.reload(); ready(k)
    cek("Disetujui." in k.locator(".notice.ok").inner_text() and "Diarahkan ke HST" in k.locator(".notice.ok").inner_text(), "mahasiswa melihat persetujuan + catatan")
    cek(k.locator("select[aria-label='Calon dosen pembimbing']").is_disabled(), "calon pembimbing terkunci setelah disetujui")
    k.locator(".field", has_text="Tanggal mulai").locator("input").fill("2031-07-14")
    k.click("button:has-text('Simpan rencana')")
    cek("Data penilaian KP ikut diperbarui" in toast(k), "ubah tanggal setelah disetujui"); ready(k)
    cek(db("select tanggal_mulai::text from sipintas.kp_kelompok where id = %s", kel[0])[0][0] == "2031-07-14", "DB: tanggal tersinkron ke penilaian")
    k.click("button:has-text('Siap berangkat')"); konfirmasi(k)
    cek("berangkat" in toast(k).lower(), "ketua menekan siap berangkat"); ready(k)
    cek(k.locator("input[placeholder='mis. Badan Informasi Geospasial']").is_disabled() and not k.locator(".field", has_text="Tautan proposal").locator("input").is_disabled(),
        "setelah berangkat: lokasi terkunci, tautan proposal masih bisa diubah")

    # ---------- 6. logbook anggota → dosen pembimbing memeriksa
    a2.reload(); ready(a2); a2.wait_for_selector("textarea[aria-label='Uraian kegiatan']")
    a2.fill("textarea[aria-label='Uraian kegiatan']", "Orientasi instansi dan pengenalan alat GNSS")
    a2.fill("input[aria-label='Tanggal awal minggu']", "2031-07-14")
    a2.click("button:has-text('+ Tambah logbook')")
    cek("Logbook tersimpan" in toast(a2), "anggota mengisi logbook minggu 1")
    a2.wait_for_selector(".kph-log li")
    cek(a2.locator("input[aria-label='Minggu ke-']").input_value() == "2", "minggu berikutnya otomatis = 2")
    shot(a2, "6_logbook")
    db("update sipintas.kp_komponen set dibuka = true where periode_id = %s", PER)
    pen = db("select p.id from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = %s and k.kode = 'pembimbing'", kel[0])[0][0]
    email_hst = db("select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'HST'")[0][0]
    hs = page_as(br, email_hst, "Dosen HST")
    hs.goto(BASE + f"#/kp/nilai/{pen}"); ready(hs)
    hs.wait_for_selector("h2:has-text('Logbook mingguan mahasiswa')")
    cek("1 belum diperiksa" in hs.locator(".card", has_text="Logbook mingguan mahasiswa").inner_text(), "dosen pembimbing melihat logbook di formulir penilaian")
    hs.locator("button[aria-label^='Periksa logbook minggu ke-1']").click()
    hs.wait_for_selector("#dialog[open] textarea")
    hs.fill("#dialog[open] textarea", "Lengkapi foto kegiatan")
    hs.click("#dialog[open] .dlg-foot .btn-primary")
    cek("diperiksa" in toast(hs), "dosen menandai logbook diperiksa + catatan")
    shot(hs, "6b_dosen_logbook")
    a2.reload(); ready(a2); a2.wait_for_selector(".kph-log li")
    cek("Lengkapi foto kegiatan" in a2.locator(".kph-log li").first.inner_text() and a2.locator(".kph-log li button:has-text('Ubah')").count() == 0,
        "mahasiswa melihat catatan dosen; entri diperiksa tidak bisa diubah")

    # ---------- 7. laporan akhir & poster → selesai
    k.reload(); ready(k)
    k.fill("input[aria-label='Tautan laporan akhir']", "https://drive.google.com/laporan-ui")
    k.click("button:has-text('Kirim & selesaikan KP')")
    cek("wajib" in toast(k), "selesai tanpa poster ditolak")
    k.fill("input[aria-label='Tautan poster']", "https://drive.google.com/poster-ui")
    k.click("button:has-text('Kirim & selesaikan KP')")
    cek("terkirim" in toast(k), "laporan & poster terkirim"); ready(k)
    cek(db("select link_laporan, link_poster from sipintas.kp_kelompok where id = %s", kel[0])[0] == ("https://drive.google.com/laporan-ui", "https://drive.google.com/poster-ui"),
        "DB: tautan laporan & poster tersalin ke kelompok penilaian")
    cek(k.locator(".kph-tahap li.selesai").count() == 6, "semua tahap selesai")
    shot(k, "7_selesai")

    # ---------- 8. ekspor CSV format Google Form
    s.reload(); ready(s); s.wait_for_selector(".tabs button")
    buka_tab(s, "Pendaftaran (draf)"); s.wait_for_selector("select[aria-label='Saring status pendaftaran']")
    s.wait_for_timeout(500)
    cek(s.locator(".kph-baris").count() == 0 and s.locator("td", has_text="Tidak ada pengajuan").count() == 1, "saringan bawaan 'yang berjalan' menyembunyikan KP yang sudah selesai")
    s.select_option("select[aria-label='Saring status pendaftaran']", "selesai"); s.wait_for_selector("table.data .kph-baris")
    cek(s.locator(".kph-baris").count() == 1 and "Selesai" in s.locator(".kph-baris").first.inner_text(), "saring status Selesai")
    with s.expect_download() as dl:
        s.click("button:has-text('Unduh CSV (format Google Form)')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read()
    cek(isi.startswith('"Timestamp","NAMA MHS 1","NIM 1","EMAIL"') and M[1][2] in isi and M[2][2] in isi and "Badan Uji Pemetaan" in isi,
        "CSV format Google Form (bisa diimpor ulang lewat Upload kelompok)")
    shot(s, "8_admin_pendaftaran")

    # ---------- 9. ponsel
    pm = page_as(br, M[2][0], M[2][1], 390, 844); pm.goto(HUB); ready(pm)
    cek(pm.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel: tanpa gulir horizontal")
    shot(pm, "9_ponsel")
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("ERROR KONSOL:"); [print(" ", e) for e in errors]; raise SystemExit(1)
print("Tanpa error konsol.")
