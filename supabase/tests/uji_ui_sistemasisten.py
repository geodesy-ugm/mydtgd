"""Uji UI Sistem Asisten v2 (Chrome headless) terhadap emulator PostgREST lokal + DB uji (tests/db_sistemasisten.sh).
Alur: superadmin (beranda, menu, buka pendaftaran) → dosen (ajukan kelas) → mahasiswa (daftar, status, aturan maks MK)
→ dosen pengampu (terima) → asisten (logbook hari ini, tolak backdate, laporan .docx) → dosen (catatan + reviu)
→ admin nuri (tutup periode, tolak otomatis) → mahasiswa tertolak (SweetAlert + kembali ke portal)
→ THL (presensi datang/pulang dengan GPS tiruan: ditolak izin/luar area/kurang akurat, diterima di area; laporan)
→ pemantau (Monitor THL: presensi harian, koreksi, catat manual, area, CSV; Tracker Media: catat pesanan) → tim media (ambil & unggah desain, pagination rincian) → tanpa akses
→ tautan lama dashboard.html → ponsel → Dashboard Eksekutif (pejabat, data rekaan data_sistemasisten/eksekutif_uji.sql).
Jalankan: tests/uji_ui_sistemasisten.sh
"""
import base64, json, os, uuid, sys
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sistemasisten/"
OUT = "/home/claude/shots_sa/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a); return k.fetchall() if k.description else None


def jwt(email):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    return b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "email": email,
        "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"


def sesi(email, nama):
    return {"access_token": jwt(email), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "aud": "authenticated", "role": "authenticated", "email": email,
                     "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


def lokal(url): return url.startswith("http://localhost") or url.startswith("data:") or url.startswith("blob:")


TITIK = (-7.7640957, 110.3726583)   # titik presensi bawaan


def lok(utara_m, akurasi=15):
    """GPS tiruan: sekian meter di utara titik presensi."""
    return {"latitude": TITIK[0] + utara_m / 111195.08, "longitude": TITIK[1], "accuracy": akurasi}


def page_as(browser, email, nama, w=1366, h=900, gps=None):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True,
                              **({"geolocation": gps, "permissions": ["geolocation"]} if gps else {}))
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.route("**/*", lambda r: r.continue_() if lokal(r.request.url) else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/sistemasisten/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{email}] {r.status}: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(250)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000)
    p.wait_for_timeout(250)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def go(p, hash_):
    p.evaluate(f"location.hash = {json.dumps(hash_)}"); ready(p)


def dlg_ok(p):
    p.locator("#dialog .dlg-foot .btn").last.click(); p.wait_for_timeout(300)


def swal_ok(p):
    p.wait_for_selector(".swal2-confirm", timeout=8000); p.locator(".swal2-confirm").click(); p.wait_for_timeout(300)


def isi_besar(p, label, nilai, tag="input"):
    fld = p.locator("#dialogBesar .field", has=p.locator(f"label:text-is('{label}')")).first
    el = fld.locator(tag).first
    if tag == "select": el.select_option(nilai)
    else: el.fill(nilai)


def nav(p): return p.locator("#mainNav a").all_inner_texts()


with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    try:
        hari_ini = db("select (now() at time zone 'Asia/Jakarta')::date")[0][0].isoformat()

        # ------------------------------------------------ superadmin
        p = page_as(browser, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        p.goto(BASE); ready(p)
        n = nav(p)
        cek(all(x in " ".join(n) for x in ["Daftar MK", "Pendaftar", "Monitor Asisten", "Monitor THL", "Tracker Media", "Kelola"]), f"superadmin: menu lengkap {n}")
        cek(p.locator(".hero h1").inner_text().startswith("Selamat datang"), "beranda: hero sapaan")
        cek(p.locator(".stats .stat").count() == 4, "beranda admin: 4 statistik")
        cek("ditutup" in p.locator(".hero-meta").inner_text(), "beranda: badge periode aktif (ditutup)")
        shot(p, "01_beranda_superadmin")
        go(p, "#/kelola")
        p.get_by_role("button", name="Buka pendaftaran").click(); dlg_ok(p)
        cek("diperbarui" in toast(p), "kelola: buka pendaftaran")
        ready(p)
        cek("DIBUKA" in p.locator(".periode-aktif").inner_text(), "kelola: status pendaftaran DIBUKA")
        shot(p, "02_kelola")
        # kelola: sinkron MK dari SIPORTO
        p.get_by_role("button", name="Sinkron MK dari SIPORTO").click()
        p.wait_for_selector("#dialog[open]")
        tx = p.locator("#dialog").inner_text()
        cek("7 dari 8 kelas terhubung" in tx and "TKGD262999" in tx, "kelola: sinkron SIPORTO melaporkan kelas yang tidak ada di penawaran")
        shot(p, "02b_sinkron_siporto", full=False)
        dlg_ok(p); ready(p)
        go(p, "#/mk")
        cek(p.locator("table.data tbody tr").count() == 8, "Daftar MK admin: 8 kelas periode aktif")
        cek(p.locator("table.data tbody tr", has_text="Belum terhubung SIPORTO").count() == 1, "Daftar MK: kelas di luar penawaran SIPORTO ditandai")
        cek(p.locator("table.data tbody tr", has_text="Praktikum Survei Hidrografi I").count() == 1, "Daftar MK: nama MK mengikuti SIPORTO")
        shot(p, "03_daftar_mk_admin")
        # pratinjau dosen
        p.locator("#userTrigger").click(); p.locator("#btnLihatDosen").click(); ready(p)
        cek("Kelola" not in " ".join(nav(p)) and not p.locator("#modeBanner").is_hidden(), "pratinjau dosen: Kelola disembunyikan + banner")
        go(p, "#/pendaftar")
        cek(p.locator(".kelas-det").count() == 2, "pratinjau dosen: Pendaftar hanya 2 kelas yang diampu (Terestris I A & B)")
        go(p, "#/monitor")
        cek(p.locator("article.card").count() == 2, "pratinjau dosen: Monitor hanya kelas yang diampu")
        with p.expect_download() as dl:
            p.get_by_role("button", name="Unduh CSV Data Asisten").click()
        isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
        cek(isi[0] == '"NIM","Nama","Kode MK","Mata kuliah","Jenis","Kelas","Jumlah logbook","Target pertemuan","Status rekap logbook"'
            and all("Praktikum Survei Terestris I" in r for r in isi[1:]) and len(isi) > 1, f"CSV Data Asisten (pratinjau dosen): hanya kelas yang diampu, {len(isi) - 1} baris")
        p.locator("#btnModeKembali").click(); ready(p)
        cek(p.locator(".hero h1").inner_text() == "Selamat datang, Calvin", "sapaan seragam: 'Selamat datang, Calvin'")
        # pratinjau mahasiswa/asisten
        p.locator("#userTrigger").click(); p.locator("#btnLihatAsisten").click(); ready(p)
        n = nav(p)
        cek("Daftar Asisten" in n and "Logbook Asisten" in n and "Daftar MK" not in n, f"pratinjau asisten: menu mahasiswa {n}")
        go(p, "#/logbook")
        cek(p.locator("h3", has_text="Praktikum Contoh").count() == 1 and p.locator("table.data tbody tr").count() == 3, "pratinjau asisten: logbook contoh")
        shot(p, "03b_pratinjau_asisten")
        p.locator(".ibtn.danger").first.click(); dlg_ok(p)
        cek("pratinjau" in toast(p).lower(), "pratinjau asisten: aksi tulis tidak dikirim")
        # pratinjau THL
        p.locator("#userTrigger").click(); p.locator("#btnLihatThl").click(); ready(p)
        cek(nav(p) == ["Beranda", "Presensi THL"], f"pratinjau THL: menu {nav(p)}")
        go(p, "#/thl")
        cek(p.locator("h3", has_text="Pekerjaan Contoh").count() == 1, "pratinjau THL: pekerjaan & logbook contoh")
        cek("Sedang hadir" in p.locator(".presensi").inner_text() and "2 jam 12 menit" in p.locator(".presensi").inner_text(), "pratinjau THL: contoh sesi hadir")
        p.locator("#preAktivitas").fill("Mencoba tombol pratinjau"); p.get_by_role("button", name="Presensi pulang").click()
        cek("pratinjau" in toast(p).lower(), "pratinjau THL: presensi tidak dikirim")
        shot(p, "03c_pratinjau_thl")
        p.locator("#btnModeKembali").click(); ready(p)
        cek("Kelola" in " ".join(nav(p)), "kembali ke tampilan admin")
        p.context.close()

        # ------------------------------------------------ dosen ajukan kelas
        p = page_as(browser, "dwilestari@ugm.ac.id", "Dwi Lestari")
        p.goto(BASE + "#/mk"); ready(p)
        cek(p.locator("table.data tbody tr").count() == 4, "dosen DWL: filter 'kelas saya' aktif (4 kelas)")
        p.get_by_role("button", name="Ajukan kebutuhan asisten").click()
        p.wait_for_selector("#dialogBesar[open]")
        sm = p.locator("#dialogBesar select[aria-label='Mata kuliah (SIPORTO)']")
        grup = sm.locator("optgroup").evaluate_all("gs => gs.map(g => [g.label, g.children.length])")
        cek(grup and grup[0] == ["Mata kuliah yang Anda ampu (SIPORTO)", 3], f"form kelas: MK yang diampu (SIPORTO) di atas {grup}")
        cek(sm.locator("option", has_text="Kartografi").get_attribute("disabled") is not None, "form kelas: MK yang diampu dosen lain tidak bisa dipilih")
        mk_uji = db("select id::text from siporto.mata_kuliah where kurikulum_id = 'S1-2026' and kode = 'TKGD262199'")[0][0]
        sm.select_option(mk_uji)
        cek("pengampu SIPORTO: DWL" in p.locator("#dialogBesar .field", has=p.locator("select[aria-label='Mata kuliah (SIPORTO)']")).inner_text(), "form kelas: info SKS & pengampu dari SIPORTO")
        cek(p.locator("#dialogBesar label:text-is('Nama mata kuliah')").count() == 0, "form kelas: nama MK tidak diketik bebas")
        isi_besar(p, "Kelas", "A")
        isi_besar(p, "Hari", "Jumat", "select")
        isi_besar(p, "Jam mulai", "13:00"); isi_besar(p, "Jam selesai", "15:30")
        isi_besar(p, "Kuota asisten/tutor", "1")
        shot(p, "04_form_kelas")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p), "dosen mengajukan kelas baru")
        ready(p)
        cek(p.locator("table.data tbody tr", has_text="MK Uji SIPORTO").count() == 1, "kelas baru tampil (nama dari SIPORTO)")
        p.context.close()

        # ------------------------------------------------ mahasiswa daftar
        p = page_as(browser, "mhs.tiga@mail.ugm.ac.id", "Mahasiswa Tiga")
        p.goto(BASE); ready(p)
        n = nav(p)
        cek("Daftar Asisten" in n and "Status Pendaftaran" in n and "Logbook Asisten" not in n, f"mahasiswa: menu {n}")
        go(p, "#/lowongan")
        shot(p, "05_lowongan")
        kartu = p.locator(".mk-card", has_text="Praktikum Survei Hidrografi")
        kartu.get_by_role("button", name="Daftar").click()
        isi_besar(p, "No. HP (WhatsApp)", "081234567890")
        isi_besar(p, "Nilai mata kuliah teori sebelumnya", "A", "select")
        isi_besar(p, "Nilai praktikum sebelumnya", "A-", "select")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        swal_ok(p)
        cek("terkirim" in toast(p), "mahasiswa mendaftar (konfirmasi SweetAlert)")
        ready(p)
        cek("terdaftar di 1 dari maks. 2" in p.locator(".page-head").inner_text(), "pendaftaran ditolak tidak dihitung: terdaftar 1 dari maks. 2 MK")
        go(p, "#/status")
        p.wait_for_timeout(500)
        if p.locator(".swal2-popup").count(): swal_ok(p)
        cek(p.locator(".status-card").count() == 3, "status: 3 pendaftaran (1 menunggu + 2 ditolak otomatis saat impor)")
        shot(p, "06_status")
        p.context.close()

        # ------------------------------------------------ dosen pengampu menerima
        p = page_as(browser, "abd_basith@ugm.ac.id", "Abdul Basith")
        p.goto(BASE + "#/pendaftar"); ready(p)
        baris = p.locator("table.pendaftar tbody tr", has_text="Mahasiswa Tiga")
        baris.get_by_role("button", name="Terima").click(); dlg_ok(p)
        cek("diterima" in toast(p), "pengampu menerima pendaftar")
        ready(p)
        shot(p, "07_pendaftar")
        p.context.close()

        # ------------------------------------------------ asisten: logbook
        p = page_as(browser, "mhs.tiga@mail.ugm.ac.id", "Mahasiswa Tiga")
        p.goto(BASE + "#/logbook"); ready(p)
        cek("Logbook Asisten" in nav(p), "asisten: menu Logbook Asisten muncul")
        p.get_by_role("button", name="Logbook baru").click()
        cek(p.locator("#dialogBesar input[type=date]").get_attribute("min") == hari_ini, "form logbook: tanggal min = hari ini")
        isi_besar(p, "Materi yang diberikan / aktivitas", "Pengenalan echosounder", "textarea")
        isi_besar(p, "Jumlah mahasiswa hadir", "58")
        isi_besar(p, "Link dokumentasi (Google Drive)", "https://drive.google.com/drive/folders/uji")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p), "logbook hari ini tersimpan")
        ready(p)
        # backdate dicoba (paksa nilai input)
        p.get_by_role("button", name="Logbook baru").click()
        p.evaluate("(() => { const i = document.querySelector('#dialogBesar input[type=date]'); i.removeAttribute('min'); })()")
        isi_besar(p, "Tanggal pertemuan", "2026-09-01")
        isi_besar(p, "Materi yang diberikan / aktivitas", "Diisi belakangan", "textarea")
        isi_besar(p, "Link dokumentasi (Google Drive)", "https://drive.google.com/x")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        p.wait_for_selector(".swal2-popup", timeout=8000)
        cek("backdate" in p.locator(".swal2-title").inner_text().lower(), "backdate ditolak dengan SweetAlert")
        shot(p, "08_backdate_swal", False)
        swal_ok(p)
        p.locator("#dialogBesar .dlg-x").click()
        shot(p, "09_logbook_asisten")
        with p.expect_download() as dl:
            p.get_by_role("button", name="Laporan (.docx)").first.click()
            p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek(dl.value.suggested_filename.endswith(".docx"), f"laporan asisten .docx diunduh ({dl.value.suggested_filename})")
        p.context.close()
        p = page_as(browser, "mhs.satu@mail.ugm.ac.id", "Mahasiswa Satu")
        p.goto(BASE + "#/logbook"); ready(p)
        cek(p.locator("table.data tbody tr .ibtn").count() == 0 and p.locator("td.row-actions span", has_text="terkunci").count() == 2, "logbook tanggal lewat terkunci (tanpa tombol ubah/hapus)")
        p.context.close()

        # ------------------------------------------------ dosen: catatan & reviu
        p = page_as(browser, "abd_basith@ugm.ac.id", "Abdul Basith")
        p.goto(BASE + "#/monitor"); ready(p)
        with p.expect_download() as dl:
            p.get_by_role("button", name="Unduh CSV Data Asisten").click()
        isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
        exp = db("select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id join sistemasisten.periode p on p.id = k.periode_id and p.aktif "
                 "join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id join core.dosen x on x.orang_id = kd.orang_id and x.kode_dosen = 'ABS' where d.status = 'diterima'")[0][0]
        cek(dl.value.suggested_filename.startswith("Data_Asisten_") and len(isi) - 1 == exp, f"dosen: CSV Data Asisten {len(isi) - 1} baris = asisten kelasnya ({exp})")
        cek(any(('"Mahasiswa Tiga"' in r) and ('Belum lengkap (' in r or 'Belum mengisi (' in r or 'Lengkap (' in r) for r in isi[1:]), "CSV: status rekap logbook terisi")
        row = p.locator(".asisten-row", has_text="Mahasiswa Tiga")
        row.get_by_role("button", name="Logbook").click()
        p.wait_for_selector("#dialogBesar table.data")
        p.locator("#dialogBesar .inline-form input").first.fill("Bagus, lanjutkan")
        p.locator("#dialogBesar .inline-form button").first.click()
        cek("Catatan" in toast(p), "dosen memberi catatan logbook")
        shot(p, "10_monitor_logbook", False)
        p.locator("#dialogBesar .dlg-x").click()
        row.get_by_role("button", name="Reviu").click()
        p.locator("#dialogBesar .seg button", has_text="Sangat baik").click()
        p.locator("#dialogBesar textarea").fill("Disiplin dan komunikatif")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("Reviu" in toast(p), "dosen menyimpan reviu")
        ready(p)
        cek("Sangat baik" in p.locator(".asisten-row", has_text="Mahasiswa Tiga").inner_text(), "reviu tampil di monitor")
        shot(p, "11_monitor")
        p.context.close()

        # ------------------------------------------------ admin tutup periode
        p = page_as(browser, "nuri_ana@ugm.ac.id", "Nuri Ana")
        p.goto(BASE); ready(p)
        cek("Kelola" in " ".join(nav(p)) and "Monitor THL" in nav(p), "nuri_ana: admin (Kelola) + Monitor THL")
        go(p, "#/kelola")
        p.get_by_role("button", name="Tutup pendaftaran").click(); dlg_ok(p)
        t = toast(p)
        cek("otomatis ditolak" in t, f"tutup pendaftaran: {t}")
        p.context.close()

        # ------------------------------------------------ mahasiswa tertolak setelah tutup
        p = page_as(browser, "baru.mhs@mail.ugm.ac.id", "Mahasiswa Baru")
        p.goto(BASE)
        p.wait_for_selector(".swal2-popup", timeout=15000)
        cek("ditutup" in p.locator(".swal2-title").inner_text(), "mahasiswa tertolak: SweetAlert periode ditutup")
        shot(p, "12_tertolak_swal", False)
        p.locator(".swal2-confirm").click()
        p.wait_for_url("http://localhost:8787/", timeout=8000)
        cek(True, "mahasiswa tertolak diarahkan ke portal")
        p.context.close()

        # ------------------------------------------------ THL
        # izin lokasi ditolak browser → petunjuk, tidak ada yang tercatat
        duta = "krishna.dut2002@mail.ugm.ac.id"
        p = page_as(browser, duta, "Krishna Duta Wibisono")
        p.goto(BASE); ready(p)
        cek(p.locator(".hero .btn-gold").inner_text().strip() == "Presensi THL", "beranda THL: tombol utama Presensi THL")
        go(p, "#/thl")
        cek("Presensi THL" in nav(p) and "Tracker Media" not in nav(p), "THL non-media: menu Presensi THL saja")
        pre = p.locator(".presensi")
        jam_db = db("select to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI'), to_char((now() - interval '20 seconds') at time zone 'Asia/Jakarta', 'HH24:MI')")[0]
        cek("Belum presensi" in pre.inner_text() and any(j in pre.locator(".pre-jam").inner_text() for j in jam_db), "kartu presensi: belum presensi + jam server WIB")
        cek("radius 150 m" in pre.inner_text() and "yang disimpan hanya jaraknya" in pre.inner_text(), "THL diberi tahu syarat & penggunaan lokasi")
        cek(p.locator("input[type=time], input[type=date]").count() == 0 and p.get_by_role("button", name="Logbook", exact=True).count() == 0, "THL tidak punya isian tanggal/jam manual")
        pre.get_by_role("button", name="Presensi datang").click()
        p.wait_for_selector(".swal2-popup", timeout=15000)
        cek("Izinkan akses lokasi" in p.locator(".swal2-title").inner_text() and "izinkan Lokasi" in p.locator(".swal2-html-container").inner_text(), "izin lokasi ditolak: petunjuk mengizinkan")
        shot(p, "13a_izin_ditolak", False); swal_ok(p)
        cek(db("select count(*) from sistemasisten.thl_presensi")[0][0] == 0, "izin ditolak: tidak ada presensi tercatat")
        p.context.close()

        # GPS tiruan: di luar area → kurang akurat → di area
        p = page_as(browser, duta, "Krishna Duta Wibisono", gps=lok(3200))
        p.goto(BASE + "#/thl"); ready(p)
        pre = p.locator(".presensi")
        cek(pre.locator("#prePekerjaan option").count() == 2, "THL dengan 2 pekerjaan memilih pekerjaannya")
        pre.locator("#prePekerjaan").select_option(label="Jaminan Mutu DTGD")
        pre.get_by_role("button", name="Presensi datang").click()
        p.wait_for_selector(".swal2-popup", timeout=15000)
        cek("di luar area" in p.locator(".swal2-title").inner_text() and "3,2 km dari Departemen Teknik Geodesi" in p.locator(".swal2-html-container").inner_text(), "di luar kampus: ditolak + jaraknya")
        shot(p, "13b_luar_area", False); swal_ok(p)
        p.context.set_geolocation(lok(10, 1400))
        pre.get_by_role("button", name="Presensi datang").click()
        p.wait_for_selector(".swal2-popup", timeout=20000)
        cek("kurang akurat" in p.locator(".swal2-title").inner_text() and "1,4 km" in p.locator(".swal2-html-container").inner_text(), "akurasi buruk: ditolak + petunjuk")
        swal_ok(p)
        cek(db("select count(*) from sistemasisten.thl_presensi")[0][0] == 0, "percobaan yang ditolak tidak tersimpan")
        p.context.set_geolocation(lok(40))
        pre.get_by_role("button", name="Presensi datang").click()
        t = toast(p); jam = db("select to_char(masuk_at at time zone 'Asia/Jakarta', 'HH24:MI'), masuk_jarak, masuk_area from sistemasisten.thl_presensi")
        cek(len(jam) == 1 and f"pukul {jam[0][0]}" in t and jam[0][1] == 40 and jam[0][2] == "di_area", f"di area: {t} (jarak 40 m)")
        ready(p)
        cek("Sedang hadir" in pre.inner_text() and "baru saja" in pre.inner_text(), "kartu berubah menjadi sedang hadir")
        pre.get_by_role("button", name="Presensi pulang").click()
        cek("aktivitas" in toast(p), "pulang tanpa aktivitas: diminta mengisi dulu")
        p.locator("#preAktivitas").fill("Menyusun laporan akreditasi\nRapat koordinasi")
        shot(p, "13c_sedang_hadir")
        db("""update sistemasisten.thl_presensi set masuk_at = greatest(masuk_at - interval '3 hours 5 minutes', tanggal::timestamp at time zone 'Asia/Jakarta')""")
        p.reload(); ready(p)
        cek(p.locator("#preAktivitas").input_value() == "Menyusun laporan akreditasi\nRapat koordinasi", "isian aktivitas tidak hilang saat halaman dimuat ulang")
        cek("jam" in pre.locator(".pre-status").inner_text(), "lama hadir dihitung dari jam server")
        p.context.set_geolocation(lok(900))
        pre.get_by_role("button", name="Presensi pulang").click(); p.wait_for_selector(".swal2-popup", timeout=15000)
        cek("900 m" in p.locator(".swal2-html-container").inner_text(), "presensi pulang di luar area: ditolak"); swal_ok(p)
        cek(p.locator("#preAktivitas").input_value() != "", "isian tetap ada setelah ditolak")
        p.context.set_geolocation(lok(-25))
        pre.get_by_role("button", name="Presensi pulang").click()
        t = toast(p); log = db("select to_char(jam_pulang, 'HH24:MI'), jumlah_jam, sumber, aktivitas from sistemasisten.thl_logbook where sumber = 'presensi'")
        cek(len(log) == 1 and f"pukul {log[0][0]}" in t and log[0][3] == "Menyusun laporan akreditasi\nRapat koordinasi", f"pulang: {t}")
        ready(p)
        cek("Selesai hari ini" in pre.inner_text() and p.get_by_role("button", name="Presensi datang lagi").count() == 1, "kartu: selesai hari ini, bisa datang lagi")
        cek(p.evaluate("localStorage.getItem('sa-thl-draf')") is None, "draf aktivitas dibersihkan setelah pulang")
        kartu = p.locator("article.card", has_text="Jaminan Mutu DTGD")
        kartu.get_by_role("button", name="Perbaiki aktivitas").click()
        isi_besar(p, "Aktivitas", "Menyusun laporan akreditasi (final)", "textarea")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p) and db("select aktivitas from sistemasisten.thl_logbook where sumber = 'presensi'")[0][0].endswith("(final)"), "THL memperbaiki aktivitas hari ini")
        ready(p)
        # lupa presensi pulang kemarin
        db("""insert into sistemasisten.thl_presensi (orang_id, pekerjaan_id, tanggal, masuk_at, masuk_area, masuk_jarak, masuk_akurasi)
              select o.id, pk.id, h.d, (h.d + time '08:02') at time zone 'Asia/Jakarta', 'di_area', 22, 14 from core.orang o, sistemasisten.thl_pekerjaan pk,
              (select (now() at time zone 'Asia/Jakarta')::date - 1 d) h where o.email = %s and pk.nama = 'Jaminan Mutu DTGD'""", duta)
        p.reload(); ready(p)
        cek("Presensi pulang terlewat" in p.locator("#app .notice.warn").inner_text() and "datang 08:02" in p.locator("#app .notice.warn").inner_text(), "THL diberi tahu presensi pulang yang terlewat")
        shot(p, "13d_selesai")
        go(p, "#/thl?b=2026-02")
        cek(p.locator("article.card .row-actions button").count() == 0, "logbook lampau: tanpa tombol ubah/hapus")
        cek(p.locator("article.card", has_text="Jaminan Mutu DTGD").locator("tbody tr").count() == 2, "THL: logbook Februari (impor) tampil")
        shot(p, "13_thl")
        with p.expect_download() as dl:
            p.locator("article.card", has_text="Jaminan Mutu DTGD").get_by_role("button", name="Laporan bulan ini").click()
            p.locator("#dialogBesar .dlg-foot .btn", has_text="Word").click()
        cek(dl.value.suggested_filename.endswith(".docx"), "laporan THL .docx diunduh")
        p.wait_for_timeout(600)
        box = p.locator("#dialogBesar canvas.ttd-pad").bounding_box()
        p.mouse.move(box["x"] + 40, box["y"] + 60); p.mouse.down(); p.mouse.move(box["x"] + 200, box["y"] + 120, steps=8); p.mouse.up()
        with p.expect_download() as dl:
            p.locator("#dialogBesar .dlg-foot .btn-primary", has_text="PDF").click()
        cek(dl.value.suggested_filename.endswith(".pdf"), "daftar hadir THL PDF + tanda tangan diunduh")
        p.context.close()

        # ------------------------------------------------ pemantau THL + media
        p = page_as(browser, "cecep.pratama@ugm.ac.id", "Cecep Pratama", gps=lok(12, 9))
        kemarin = db("select ((now() at time zone 'Asia/Jakarta')::date - 1)::text")[0][0]
        p.goto(BASE + "#/monitor-thl"); ready(p)
        tb = p.locator("table.presensi-tabel tbody")
        cek(p.locator(".tabs a.active").inner_text().startswith("Presensi") and tb.locator("tr", has_text="Krishna Duta").count() == 1, "Monitor THL: tab Presensi hari ini")
        cek("40 m / 25 m" in tb.locator("tr", has_text="Krishna Duta").inner_text(), "monitor: jarak datang / pulang")
        cek(tb.locator("tr", has_text="Belum presensi").count() == db("""select count(distinct a.orang_id) from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan pk on pk.id = a.pekerjaan_id and pk.aktif
            where a.orang_id not in (select orang_id from core.tendik) and a.orang_id not in (select orang_id from core.dosen)""")[0][0] - 1 and tb.locator("tr", has_text="Fadila").count() == 0, "monitor: THL yang belum presensi (tanpa tendik media)")
        shot(p, "14a_monitor_presensi")
        # koreksi sesi kemarin yang lupa pulang
        go(p, f"#/monitor-thl?h={kemarin}")
        cek("Tanpa presensi pulang" in p.locator("table.presensi-tabel").inner_text(), "monitor kemarin: tanpa presensi pulang")
        p.locator("table.presensi-tabel").get_by_role("button", name="Koreksi presensi").click()
        isi_besar(p, "Aktivitas", "Menyusun dokumen mutu", "textarea"); p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("jam pulang" in toast(p), "koreksi: jam pulang wajib")
        isi_besar(p, "Jam pulang", "16:00"); p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("alasan" in toast(p), "koreksi: alasan wajib")
        isi_besar(p, "Alasan koreksi", "Lupa presensi pulang"); shot(p, "14b_koreksi", False)
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p) and db("select jam_masuk::text, jam_pulang::text, sumber from sistemasisten.thl_logbook where tanggal = %s and sumber = 'koreksi'", kemarin) == [("08:02:00", "16:00:00", "koreksi")], "koreksi tersimpan dengan jam datang asli")
        ready(p)
        cek("Dikoreksi Cecep Pratama: Lupa presensi pulang" in p.locator("table.presensi-tabel").inner_text(), "monitor: siapa & alasan koreksi")
        # catat manual (tugas luar kampus)
        p.get_by_role("button", name="Catat manual").click()
        isi_besar(p, "THL", db("select id::text from core.orang where email = 'davinamarsya@mail.ugm.ac.id'")[0][0], "select")
        isi_besar(p, "Aktivitas", "Liputan wisuda di Grha Sabha Pramana", "textarea"); isi_besar(p, "Alasan koreksi", "Bertugas di luar kampus")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p), "pemantau mencatat kehadiran manual"); ready(p)
        cek("Dicatat Cecep Pratama: Bertugas di luar kampus" in p.locator("table.presensi-tabel tr", has_text="Davina").inner_text(), "catatan manual tampil beserta alasannya")
        with p.expect_download() as dl:
            p.get_by_role("button", name="CSV").click()
        csvt = open(dl.value.path(), encoding="utf-8-sig").read().split("\r\n")
        cek(dl.value.suggested_filename == f"Presensi_THL_{kemarin[:7]}.csv" and any("Krishna Duta Wibisono" in x and '"08:02","16:00"' in x and "Lupa presensi pulang" in x for x in csvt), "CSV presensi bulanan")
        # area presensi
        go(p, "#/monitor-thl")
        p.get_by_role("button", name="Atur area").click()
        p.get_by_role("button", name="Pakai posisi saya").click(); p.wait_for_timeout(800)
        ttk = p.locator("#dialogBesar .field", has_text="Koordinat titik")
        cek("akurasi ±9 m, 12 m dari titik" in ttk.inner_text() and ttk.locator("input").input_value().startswith("-7.76398"), "pakai posisi saya: koordinat + jarak dari titik lama")
        shot(p, "14c_area", False)
        p.get_by_role("button", name="Titik Departemen").click()
        cek(ttk.locator("input").input_value() == "-7.7640957, 110.3726583", "kembalikan titik Departemen")
        ttk.locator("input").fill("abc"); p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("Koordinat belum benar" in toast(p), "koordinat salah ditolak di formulir")
        ttk.locator("input").fill("-7.7641, 110.3727"); isi_besar(p, "Radius (meter)", "200")
        p.locator("#dialogBesar .switch-line").click(); p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p) and db("select presensi_radius, presensi_wajib, presensi_lat from sistemasisten.pengaturan") == [(200, False, -7.7641)], "area, radius & kewajiban lokasi tersimpan"); ready(p)
        cek("Lokasi tidak diwajibkan" in p.locator(".area-presensi").inner_text(), "monitor menandai lokasi tidak diwajibkan")
        # lokasi tidak diwajibkan: tetap tercatat tanpa GPS, diberi tanda
        p2 = page_as(browser, "davinamarsya@mail.ugm.ac.id", "Davina Marsya")
        p2.goto(BASE + "#/thl"); ready(p2)
        p2.get_by_role("button", name="Presensi datang").click()
        cek("tanpa lokasi" in toast(p2), "lokasi tidak wajib: presensi tetap tercatat tanpa GPS"); p2.context.close()
        go(p, "#/"); go(p, "#/monitor-thl")
        cek("Tanpa lokasi" in p.locator("table.presensi-tabel tr", has_text="Davina").inner_text() and "Sedang hadir" in p.locator("table.presensi-tabel tr", has_text="Davina").inner_text(), "monitor: THL hadir dengan tanda tanpa lokasi")
        p.locator("table.presensi-tabel tr", has_text="Davina").get_by_role("button", name="Hapus presensi").click(); dlg_ok(p)
        cek("dihapus" in toast(p), "pemantau menghapus presensi"); ready(p)
        db("update sistemasisten.pengaturan set presensi_wajib = true, presensi_radius = 150, presensi_lat = %s, presensi_lng = %s", *TITIK)
        go(p, "#/monitor-thl?tab=logbook&b=2026-02")
        cek(p.locator("details.kelas-det").count() >= 5, "Monitor THL: semua THL tampil")
        shot(p, "14_monitor_thl")
        go(p, "#/monitor-thl?tab=rekap&b=2026-02")
        cek(p.locator("table.rekap tbody tr").count() >= 5, "Monitor THL: rekap tahunan")
        go(p, "#/media?t=2026")
        shot(p, "15_media_pemantau")
        cek(p.locator("table.media tbody tr").count() == 3, "Tracker: 3 pesanan berjalan (impor)")
        p.get_by_role("button", name="Catat pesanan").click()
        isi_besar(p, "Judul konten", "Poster Dies Natalis")
        p.locator("#dialogBesar label.cek-chip", has_text="Instagram").click()
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("tersimpan" in toast(p), "pemantau mencatat pesanan")
        ready(p)
        cek(p.locator("table.media tbody tr", has_text="Poster Dies Natalis").count() == 1, "pesanan baru tampil (Request)")
        cek(p.locator("h2", has_text="Beban kerja tim media").count() == 1, "pemantau melihat beban kerja")
        p.context.close()

        p = page_as(browser, "davinamarsya@mail.ugm.ac.id", "Davina Marsya")
        p.goto(BASE + "#/media?t=2026"); ready(p)
        cek("Tracker Media" in nav(p) and "Presensi THL" in nav(p), "tim media: Tracker Media + Presensi THL")
        r = p.locator("table.media tbody tr", has_text="Poster Dies Natalis")
        r.get_by_role("button", name="Ambil desain").click()
        cek("desainer" in toast(p), "tim media mengambil tugas desain")
        ready(p)
        p.locator("table.media tbody tr", has_text="Poster Dies Natalis").get_by_role("button", name="Unggah desain").click()
        p.locator("#dialogBesar input[type=url]").fill("https://canva.com/design/uji")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        cek("copywriting" in toast(p), "desain diunggah → copywriting")
        ready(p)
        cek(p.locator("h2", has_text="Beban kerja").count() == 0, "THL tidak melihat beban kerja")
        shot(p, "16_media_thl")
        p.context.close()

        # ------------------------------------------------ tanpa akses, tautan lama, ponsel
        p = page_as(browser, "tendik.lain@ugm.ac.id", "Tendik Lain")
        p.goto(BASE); ready(p)
        cek("Tidak memiliki akses" in p.locator("#app").inner_text(), "tendik lain: tidak memiliki akses")
        p.context.close()
        p = page_as(browser, "mhs.tiga@mail.ugm.ac.id", "Mahasiswa Tiga")
        p.goto(BASE + "dashboard.html?page=asistensi"); p.wait_for_url("**/sistemasisten/#/logbook", timeout=8000); ready(p)
        cek(p.locator("h1", has_text="Logbook asisten").count() == 1, "tautan lama dashboard.html?page=asistensi → #/logbook")
        p.context.close()
        p = page_as(browser, "abd_basith@ugm.ac.id", "Abdul Basith", 390, 844)
        p.goto(BASE + "#/pendaftar"); ready(p)
        shot(p, "17_ponsel_pendaftar")
        for em, nm, hs, nf in ((duta, "Krishna Duta Wibisono", "#/thl", "17a_ponsel_thl"), ("cecep.pratama@ugm.ac.id", "Cecep Pratama", f"#/monitor-thl?h={kemarin}", "17b_ponsel_monitor")):
            q = page_as(browser, em, nm, 390, 844, gps=lok(5))
            q.goto(BASE + hs); ready(q); shot(q, nf)
            cek(q.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), f"ponsel 390 px: {hs.split('?')[0]} tanpa geser horizontal")
            q.context.close()
        cek(p.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), "ponsel 390 px: tanpa geser horizontal halaman")
        p.context.close()

        # ------------------------------------------------ Dashboard Eksekutif (pejabat & superadmin)
        with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
            k.execute(open(os.path.join(os.path.dirname(__file__), "data_sistemasisten", "eksekutif_uji.sql")).read())
        n_asisten = db("select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id "
                       "join sistemasisten.periode p on p.id = k.periode_id and p.aktif where d.status = 'diterima'")[0][0]
        n_curiga = 3   # Kumpul Sehari, Isi Di Muka, Sistem Lama (data rekaan)
        p = page_as(browser, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE + "#/monitor"); ready(p)
        cek(p.locator(".tabs a", has_text="Dashboard Eksekutif").count() == 0, "dosen biasa: tanpa tab Dashboard Eksekutif")
        go(p, "#/monitor?tab=eksekutif")
        cek(p.locator(".hero h1", has_text="Dashboard Eksekutif").count() == 0, "dosen biasa: rute dashboard dialihkan")
        p.context.close()

        p = page_as(browser, "dwilestari@ugm.ac.id", "Dwi Lestari")
        p.goto(BASE); ready(p)
        cek(p.locator(".hero a", has_text="Dashboard Eksekutif").count() == 1, "pejabat: tombol Dashboard Eksekutif di beranda")
        go(p, "#/monitor")
        p.locator(".tabs a", has_text="Dashboard Eksekutif").click(); ready(p)
        cek(p.locator(".hero h1", has_text="Dashboard Eksekutif Asisten").count() == 1, "pejabat: tab Dashboard Eksekutif di Monitor Asisten")
        teks = p.locator("#app").inner_text()
        cek(all(x in teks for x in ["Kebutuhan & serapan asisten", "Pendaftaran & seleksi", "Kedisiplinan logbook asisten", "Minggu ke-15 dari 16"]), "dashboard: tiga bagian + minggu berjalan")
        cek(p.locator("#eks-kebutuhan .blist").count() == 2 and p.locator("#eks-disiplin svg.vbar").count() == 2, "dashboard: grafik tergambar")
        cek("Agama" in p.locator("#eks-kebutuhan").inner_text() and "Tidak ada pendaftar" in p.locator("#eks-pendaftaran").inner_text(), "MK tanpa asisten & tanpa pendaftar terdaftar")
        shot(p, "18_dashboard_eksekutif")
        lt = p.locator(".eks-card", has_text="Tertib tiap pekan (").inner_text()
        cek("Asisten Rajin" in lt and "Asisten Tumpuk Tengah" in lt and "Kumpul Sehari" not in lt, "daftar tertib tiap pekan (tumpuk tengah tetap tertib)")
        la = p.locator(".eks-card", has_text="Menumpuk di akhir semester (").inner_text()
        cek("Asisten Kumpul Sehari" in la and "Asisten Sistem Lama" in la and "Tumpuk Tengah" not in la, "daftar menumpuk di akhir semester")
        cek(p.locator("#eks-disiplin svg.vbar text", has_text="UTS").count() == 2, "grafik mingguan: minggu 8–9 berlabel UTS")
        rows = p.locator("#eks-tabel tbody tr")
        cek(rows.count() == min(20, n_asisten), f"tabel: {n_asisten} asisten")
        p.locator("#eks-tabel select").first.select_option("mencurigakan"); p.wait_for_timeout(200)
        cek(rows.count() == n_curiga, f"filter Mencurigakan: {rows.count()} asisten")
        p.locator("#eks-tabel select").first.select_option(""); p.locator("#eks-tabel select").nth(1).select_option("tertib"); p.wait_for_timeout(200)
        n_tertib = db("select count(*) from core.orang where email in ('eks.a1@mail.ugm.ac.id','eks.a5@mail.ugm.ac.id','eks.a11@mail.ugm.ac.id')")[0][0]
        cek(rows.count() == n_tertib, f"filter tertib tiap pekan: {rows.count()} asisten")
        p.locator("#eks-tabel select").nth(1).select_option(""); p.locator("#eks-tabel select").first.select_option("mencurigakan"); p.wait_for_timeout(200)
        cek(p.locator("#eks-tabel .badge.bad", has_text="Menumpuk di akhir semester").count() == 2, "tabel: lencana menumpuk di akhir semester")
        with p.expect_download() as dl:
            p.locator("#eks-tabel button", has_text="CSV").click()
        cek(dl.value.suggested_filename.startswith("Kedisiplinan_logbook_"), "unduh CSV daftar asisten")
        with p.expect_download() as dl:
            p.get_by_role("button", name="Unduh CSV Data Asisten").click()
        isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
        cek(len(isi) - 1 == n_asisten and any('"Tutor Fleksibel"' in r and "Lengkap (18/14)" in r for r in isi) and any('"Asisten Rajin"' in r and "Belum lengkap (12/14)" in r for r in isi)
            and any('"Asisten Belum Mengisi"' in r and "Belum mengisi (0/14)" in r for r in isi), f"dashboard eksekutif: CSV Data Asisten {len(isi) - 1} baris + status")
        with p.expect_download() as dl:
            p.locator("#eks-disiplin .eks-card", has_text="Log per minggu perkuliahan").get_by_role("button", name="PNG").click()
        cek(dl.value.suggested_filename.endswith(".png"), "unduh PNG grafik log per minggu")
        p.locator("#eks-tabel tbody tr", has_text="Asisten Kumpul Sehari").click()
        p.wait_for_selector("#dialogBesar[open] table.data")
        cek(p.locator("#dialogBesar tr.eks-bertanda").count() == 4, "rincian: 4 log susulan di akhir semester ditandai")
        cek("Temuan pemeriksa" in p.locator("#dialogBesar").inner_text(), "rincian: daftar temuan")
        p.locator("#dialogBesar .seg button", has_text="Dikonfirmasi tidak disiplin").click()
        p.locator("#dialogBesar textarea").fill("Sudah dipanggil, mengaku mengisi di akhir semester.")
        shot(p, "19_rincian_asisten", full=False)
        p.locator("#dialogBesar button", has_text="Simpan catatan").click()
        cek("tersimpan" in toast(p), "catatan tindak lanjut tersimpan")
        p.locator("#dialogBesar .dlg-x").click()
        cek(p.locator("#eks-tabel tbody tr", has_text="Asisten Kumpul Sehari").locator(".badge", has_text="Dikonfirmasi").count() == 1, "tabel: status tindak lanjut")
        cek(db("select c.status from sistemasisten.catatan_disiplin c join sistemasisten.pendaftaran d on d.id = c.pendaftaran_id join core.orang o on o.id = d.orang_id "
               "where o.email = 'eks.a2@mail.ugm.ac.id'")[0][0] == "dikonfirmasi", "catatan tersimpan di database")
        p.get_by_role("button", name="Atur masa kuliah").click()
        cek(p.locator("#dialogBesar input[type=date]").count() == 2, "dialog masa kuliah")
        p.locator("#dialogBesar .dlg-x").click()
        p.context.close()

        p = page_as(browser, "tendik.lain@ugm.ac.id", "Tendik Lain")
        p.goto(BASE); ready(p)
        cek(nav(p) == ["Beranda", "Monitor Asisten"], f"pejabat non-dosen: menu {nav(p)}")
        go(p, "#/monitor")
        cek(p.locator(".hero h1", has_text="Dashboard Eksekutif").count() == 1 and p.locator(".tabs a", has_text="Monitor kelas").count() == 0,
            "pejabat non-dosen: Monitor langsung ke dashboard")
        p.context.close()

        p = page_as(browser, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        p.goto(BASE + "#/monitor?tab=eksekutif"); ready(p)
        cek(p.locator(".hero h1", has_text="Dashboard Eksekutif").count() == 1, "superadmin: dashboard")
        p.locator("#userTrigger").click(); p.locator("#btnLihatDosen").click(); ready(p)
        go(p, "#/monitor")
        cek(p.locator(".tabs a", has_text="Dashboard Eksekutif").count() == 0, "pratinjau dosen: tab dashboard disembunyikan")
        p.context.close()

        p = page_as(browser, "dwilestari@ugm.ac.id", "Dwi Lestari", 390, 844)
        p.goto(BASE + "#/monitor?tab=eksekutif"); ready(p)
        shot(p, "20_ponsel_dashboard")
        cek(p.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), "ponsel 390 px: dashboard tanpa geser horizontal")
        p.context.close()
    except Exception as e:
        errors.append(f"GAGAL: {e}")
        try: shot(p, "zz_gagal")
        except Exception: pass
    finally:
        browser.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("\n".join(errors)); sys.exit(1)
