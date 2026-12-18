"""Uji UI Dokumen Geodesi v2 (Chrome headless) terhadap emulator PostgREST lokal.
Alur: dosen (katalog, cari, tag, detail, riwayat, batas admin) → mahasiswa (hanya Panduan & Tautan) → admin cecep.pratama@
(tambah, ubah, versi baru, hapus riwayat, kelola + CSV, tautan eksternal, hapus dengan konfirmasi kode) → email tak terdaftar →
tanpa sesi (dialihkan ke portal) → home.html lama → ponsel.
Jalankan: tests/uji_ui_dokumen.sh
"""
import base64, json, os, uuid, sys
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/dokumengeodesi/"
OUT = "/home/claude/shots_dok/"; os.makedirs(OUT, exist_ok=True)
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


def lokal(url): return url.startswith("http://localhost")


def page_as(browser, email, nama, w=1280, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    # Google Drive/Fonts tidak dapat dijangkau di lingkungan uji → blokir agar cepat (sampul memakai cadangan)
    ctx.route("**/*", lambda r: r.continue_() if lokal(r.request.url) else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/dokumengeodesi/" in r.url and "geodesi.jpg" not in r.url and errors.append(f"[{email}] 404: {r.url}"))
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


with sync_playwright() as pw:
    br = pw.chromium.launch()
    try:
        # ---------------- 1. Dosen biasa
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE); ready(p)
        cek(p.locator(".hero h1").inner_text() == "Dokumen Geodesi", "dosen: katalog tampil tanpa login ulang (SSO)")
        cek(p.locator(".doc-card").count() == 14 and p.locator(".kat-section").count() == 4, "dosen: 14 kartu dalam 4 kategori")
        cek(p.locator(".stats .stat b").first.inner_text() == "14", "dosen: statistik total 14")
        cek(p.locator("#mainNav a").count() == 5 and "Kelola" not in p.locator("#mainNav").inner_text(), "dosen: nav 5 item, tanpa Kelola")
        cek(p.locator(".hero .btn-gold").count() == 0, "dosen: tanpa tombol Tambah")
        cek(p.locator(".doc-card .cover-fallback").count() == 14, "sampul cadangan saat thumbnail Drive tidak termuat")
        shot(p, "01_dosen_katalog")
        p.fill(".hero-search input", "lamtek"); p.wait_for_timeout(400)
        cek(p.locator(".doc-card").count() == 3, "cari 'lamtek' → 3 dokumen")
        p.fill(".hero-search input", ""); p.wait_for_timeout(400)
        cek(p.locator(".tagbar .chip").count() == 12, "tag: 12 tag terpopuler")
        p.locator("#btnSemuaTag").click()
        cek(p.locator(".tagbar .chip").count() == 22, "tag: Semua tag → 22")
        p.locator(".tagbar .chip", has_text="#skripsi").click(); p.wait_for_timeout(200)
        cek(p.locator(".doc-card").count() == 1, "filter tag #skripsi → 1 dokumen")
        p.locator("#btnHapusTag").click(); p.wait_for_timeout(200)
        cek(p.locator(".doc-card").count() == 14, "hapus filter tag → 14")
        p.locator(".stats a.stat", has_text="Jaminan Mutu").click(); ready(p)
        cek(p.locator(".hero h1").inner_text() == "Jaminan Mutu" and p.locator(".doc-card").count() == 5, "kategori Jaminan Mutu: 5 dokumen")
        cek(p.locator("#mainNav a.active").inner_text().startswith("Jaminan Mutu"), "nav aktif = Jaminan Mutu")
        go(p, "#/k/panduan")
        p.locator(".doc-card", has_text="Panduan Skripsi").click(); ready(p)
        cek(p.locator(".detail h1").inner_text() == "Panduan Skripsi", "detail Panduan Skripsi")
        cek(p.locator(".versions li").count() == 2 and "v2.2a" in p.locator(".versions").inner_text(), "riwayat: versi terkini + v2.2a (dari baris tanpa ID)")
        href_unduh = p.locator(".detail a.btn-primary").first.get_attribute("href")
        cek(href_unduh == "https://drive.google.com/uc?export=download&id=1_TRkAQqPpqynoblc9Vknb4qteuWffPqy", "tombol Unduh → Drive uc?export=download")
        cek(p.locator(".preview iframe").get_attribute("src").endswith("/1_TRkAQqPpqynoblc9Vknb4qteuWffPqy/preview"), "pratinjau iframe Drive /preview")
        cek(p.locator(".admin-bar").count() == 0, "dosen: tanpa bilah admin")
        shot(p, "02_dosen_detail")
        go(p, "#/d/" + "JAMINAN%20MUTU-002")
        cek(p.locator(".detail h1").inner_text() == "Sertifikat LAMTEK Teknik Geodesi", "kode berspasi (JAMINAN MUTU-002) terbuka")
        p.locator(".kv .chip", has_text="#lamtek").click(); ready(p)
        cek(p.locator(".doc-card").count() == 3 and p.locator(".tagbar .chip.active").count() == 1, "klik tag di detail → katalog terfilter #lamtek")
        go(p, "#/d/LINK-001")
        cek(p.locator(".preview").count() == 0 and p.locator(".detail a.btn-primary").first.get_attribute("href") == "https://geodesi-ugm.github.io/co-authorship/", "tautan eksternal: tombol Kunjungi, tanpa iframe")
        go(p, "#/kelola")
        cek("Khusus admin" in p.locator("#app").inner_text(), "dosen: #/kelola ditolak")
        go(p, "#/tambah")
        cek("Khusus admin" in p.locator("#app").inner_text(), "dosen: #/tambah ditolak")
        p.context.close()

        # ---------------- 2. Mahasiswa
        p = page_as(br, "mhs.satu@mail.ugm.ac.id", "Mahasiswa Satu")
        p.goto(BASE); ready(p)
        cek(p.locator(".doc-card").count() == 7 and p.locator(".kat-section").count() == 2, "mahasiswa: 7 dokumen (Panduan + Tautan)")
        nav = p.locator("#mainNav").inner_text()
        cek("Jaminan Mutu" not in nav and "Peraturan" not in nav, "mahasiswa: nav tanpa Jaminan Mutu/Peraturan")
        go(p, "#/k/peraturan")
        cek("Kategori tidak ditemukan" in p.locator("#app").inner_text(), "mahasiswa: #/k/peraturan tidak tersedia")
        go(p, "#/d/PERATURAN-001")
        cek("Dokumen tidak ditemukan" in p.locator("#app").inner_text(), "mahasiswa: PERATURAN-001 tidak bisa dibuka lewat URL")
        shot(p, "03_mahasiswa")
        p.context.close()

        # ---------------- 2b. Pemantau (cecep.pratama@): semua dokumen, daftar read-only
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
        p.goto(BASE); ready(p)
        cek(p.locator(".doc-card").count() == 14 and p.locator(".hero .btn-gold").count() == 0, "pemantau: 14 dokumen, tanpa tombol Tambah")
        cek("Daftar" in p.locator("#mainNav").inner_text() and "Pemantau" in p.locator("#mainNav").inner_text(), "pemantau: nav Daftar (Pemantau)")
        go(p, "#/kelola")
        cek(p.locator("h1").inner_text() == "Daftar dokumen" and p.locator("table.data th", has_text="Aksi").count() == 0, "pemantau: daftar tanpa kolom Aksi")
        cek(p.locator("#app a.btn-primary", has_text="Tambah").count() == 0 and p.locator("button", has_text="Unduh CSV").count() == 1, "pemantau: CSV ada, Tambah tidak")
        go(p, "#/d/PANDUAN-006")
        cek(p.locator(".admin-bar").count() == 0, "pemantau: detail tanpa bilah admin")
        go(p, "#/tambah")
        cek("Khusus admin" in p.locator("#app").inner_text(), "pemantau: #/tambah ditolak")
        p.locator("#userTrigger").click()
        cek(p.locator("#btnLihatMhs").is_visible() and "Pemantau Dokumen" in p.locator("#userRoles").inner_text(), "pemantau: bisa pratinjau + lencana Pemantau")
        p.context.close()

        # ---------------- 3. Admin (dosen.admin@)
        p = page_as(br, "dosen.admin@ugm.ac.id", "Dosen Admin")
        p.goto(BASE); ready(p)
        cek("Kelola" in p.locator("#mainNav").inner_text() and p.locator(".hero .btn-gold").count() == 1, "admin: nav Kelola + tombol Tambah")
        p.locator("#userTrigger").click()
        cek("Admin Dokumen" in p.locator("#userRoles").inner_text(), "admin: lencana Admin Dokumen")
        p.locator("#userTrigger").click()
        go(p, "#/k/panduan")
        p.locator(".hero .btn-gold").click(); ready(p)
        cek(p.locator("#fKategori").input_value() == "panduan" and "PANDUAN-010" in p.locator("#fKode").input_value(), "tambah dari kategori: kategori terisi, kode PANDUAN-010")
        p.locator("button[type=submit]").click()
        cek("Judul minimal" in toast(p), "validasi: judul kosong")
        p.fill("#fJudul", "Panduan Uji Coba Sistem")
        p.fill("#fDeskripsi", "Dokumen untuk uji UI.")
        p.fill("#fVersi", "v1.0")
        p.fill("#fSumber", "contoh-salah")
        p.wait_for_timeout(100)
        cek("Harus tautan" in p.locator(".src-preview").first.inner_text(), "pratinjau sumber: tidak valid")
        p.fill("#fSumber", "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456/view?usp=sharing")
        cek("Berkas Google Drive" in p.locator(".src-preview").first.inner_text(), "pratinjau sumber: ID Drive terdeteksi")
        p.fill("#fTag", "#Akademik, s1 uji")
        cek(p.locator(".tag-preview .chip").count() == 3, "pratinjau tag: 3 chip")
        p.fill("#fCatatan", "Rilis pertama")
        shot(p, "04_admin_tambah")
        p.locator("button[type=submit]").click(); ready(p)
        t = toast(p); print("TOAST:", t); cek("PANDUAN-010 ditambahkan" in t, "tambah: PANDUAN-010 tersimpan")
        cek(p.url.endswith("#/d/PANDUAN-010") and p.locator(".detail h1").inner_text() == "Panduan Uji Coba Sistem", "tambah → halaman detail")
        r = db("select drive_id, tag, catatan_versi, dibuat_oleh is not null from dokumen.dokumen where kode='PANDUAN-010'")[0]
        cek(r[0] == "1AbCdEfGhIjKlMnOpQrStUvWxYz0123456" and r[1] == ["akademik", "s1", "uji"] and r[2] == "Rilis pertama" and r[3], "DB: ID Drive, tag, catatan, pembuat")
        # ubah (koreksi)
        p.locator(".admin-bar a", has_text="Ubah data").click(); ready(p)
        cek(p.locator("#fVersiBaru").is_checked() is False and p.locator("#fVersi").input_value() == "v1.0", "ubah: form terisi, versi baru tidak dicentang")
        p.fill("#fJudul", "Panduan Uji Coba Sistem (rev)")
        p.locator("button[type=submit]").click(); ready(p)
        cek("Perubahan tersimpan" in toast(p) and p.locator(".versions li").count() == 1, "koreksi: tersimpan tanpa riwayat")
        # versi baru
        p.locator(".admin-bar a", has_text="Unggah versi baru").click(); ready(p)
        cek(p.locator("#fVersiBaru").is_checked() and p.locator("#fVersi").input_value() == "" and p.locator("#fSumber").input_value() == "", "versi baru: versi & tautan dikosongkan")
        cek("akan dipindah ke riwayat" in p.locator(".notice.warn").inner_text(), "versi baru: pemberitahuan riwayat")
        p.fill("#fVersi", "v2.0")
        p.fill("#fSumber", "https://drive.google.com/open?id=1ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543")
        p.fill("#fCatatan", "Bab 2 diperbarui")
        p.locator("button[type=submit]").click(); ready(p)
        cek("Versi baru v2.0 tersimpan" in toast(p), "versi baru tersimpan")
        cek(p.locator(".versions li").count() == 2 and "v1.0" in p.locator(".versions li").nth(1).inner_text(), "riwayat: v1.0 tercatat")
        shot(p, "05_admin_detail_versi")
        # navigasi keluar form yang belum disimpan → konfirmasi
        p.locator(".admin-bar a", has_text="Ubah data").click(); ready(p)
        p.fill("#fJudul", "Belum disimpan")
        p.evaluate("location.hash = '#/'"); p.wait_for_selector("#dialog[open]")
        p.locator("#dialog .btn-outline", has_text="Batal").click(); p.wait_for_timeout(300)
        cek(p.locator("#fJudul").input_value() == "Belum disimpan" and "/edit" in p.url, "form kotor: batal meninggalkan halaman")
        p.evaluate("location.hash = '#/'"); p.wait_for_selector("#dialog[open]")
        p.locator("#dialog .btn-danger").click(); ready(p)
        cek(p.locator(".hero").count() == 1, "form kotor: tinggalkan halaman → katalog")
        # hapus riwayat
        go(p, "#/d/PANDUAN-010")
        p.locator(".versions li").nth(1).locator("button", has_text="Hapus").click()
        p.locator("#dialog .btn-danger").click(); ready(p)
        cek("Riwayat versi dihapus" in toast(p) and p.locator(".versions li").count() == 1, "hapus riwayat versi")
        # tautan eksternal
        go(p, "#/tambah")
        p.select_option("#fKategori", "link")
        p.fill("#fJudul", "Situs Departemen")
        p.fill("#fSumber", "https://geodesi.ugm.ac.id/")
        cek("Tautan eksternal" in p.locator(".src-preview").first.inner_text(), "pratinjau: tautan eksternal")
        p.fill("#fThumb", "https://drive.google.com/file/d/1BFQepI9m9s_WwgNKXEWJKDmo_bSAazb0/view")
        p.locator("button[type=submit]").click(); ready(p)
        cek("LINK-003 ditambahkan" in toast(p), "tautan LINK-003 tersimpan")
        cek(db("select url, thumbnail_id from dokumen.dokumen where kode='LINK-003'")[0] == ("https://geodesi.ugm.ac.id/", "1BFQepI9m9s_WwgNKXEWJKDmo_bSAazb0"), "DB: URL + sampul LINK-003")
        # kelola
        go(p, "#/kelola")
        cek(p.locator("table.data tbody tr").count() == 10 and "1–10 dari 16" in p.locator("#pagerKelola").inner_text(), "kelola: halaman 1 berisi 10 dari 16")
        p.locator("#pagerKelola button", has_text="2").click(); p.wait_for_timeout(200)
        cek(p.locator("table.data tbody tr").count() == 6 and "11–16 dari 16" in p.locator("#pagerKelola").inner_text(), "kelola: halaman 2 berisi 6")
        p.select_option("#pagerKelola select", "25"); p.wait_for_timeout(200)
        cek(p.locator("table.data tbody tr").count() == 16 and p.locator("#pagerKelola .pages").count() == 0, "kelola: 25 per halaman → 16 baris, tanpa nomor halaman")
        p.fill(".toolbar input[type=search]", "lamtek"); p.wait_for_timeout(400)
        cek(p.locator("table.data tbody tr").count() == 3, "kelola: cari lamtek → 3")
        p.fill(".toolbar input[type=search]", ""); p.wait_for_timeout(400)
        p.locator("table.data th", has_text="Riwayat").click(); p.locator("table.data th", has_text="Riwayat").click()
        cek(p.locator("table.data tbody tr").first.locator("td.num").inner_text() == "1", "kelola: urut riwayat menurun")
        with p.expect_download() as dl:
            p.locator("button", has_text="Unduh CSV").click()
        path = OUT + dl.value.suggested_filename; dl.value.save_as(path)
        isi = open(path, encoding="utf-8-sig").read().splitlines()
        cek(len(isi) == 17 and isi[0].startswith("kode,judul,kategori"), "kelola: CSV 16 dokumen + header")
        shot(p, "06_admin_kelola")
        # hapus dokumen dengan konfirmasi kode
        p.locator("table.data tbody tr", has_text="PANDUAN-010").locator("button", has_text="Hapus").click()
        p.wait_for_selector("#dialog[open]")
        cek(p.locator("#dialog .btn-danger").is_disabled(), "hapus: tombol nonaktif sebelum kode diketik")
        p.fill("#dialog input", "PANDUAN-01")
        cek(p.locator("#dialog .btn-danger").is_disabled(), "hapus: kode salah tetap nonaktif")
        p.fill("#dialog input", "panduan-010")
        p.locator("#dialog .btn-danger").click(); ready(p)
        cek("PANDUAN-010 dihapus" in toast(p) and db("select count(*) from dokumen.dokumen where kode='PANDUAN-010'")[0][0] == 0, "hapus PANDUAN-010")
        cek(db("select count(*) from core.audit_log where skema='dokumen' and aksi='DELETE' and data_lama->>'kode'='PANDUAN-010'")[0][0] == 1, "hapus tercatat di audit_log")
        p.context.close()

        # ---------------- 3b. Superadmin: pratinjau sebagai mahasiswa / dosen (15 dokumen: 14 + LINK-003)
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        p.goto(BASE + "#/kelola"); ready(p)
        cek(p.locator("#modeBanner").is_hidden() and "Superadmin" in p.locator("#userRoles").inner_text(), "superadmin: tanpa banner pratinjau")
        p.locator("#userTrigger").click(); p.locator("#btnLihatMhs").click(); ready(p)
        cek(p.url.endswith("#/") and p.locator("#modeBanner").is_visible() and "mahasiswa" in p.locator("#modeText").inner_text(), "pratinjau mahasiswa: banner + pindah dari Kelola ke katalog")
        cek(p.locator(".doc-card").count() == 8 and "Kelola" not in p.locator("#mainNav").inner_text() and p.locator(".hero .btn-gold").count() == 0, "pratinjau mahasiswa: 8 dokumen, tanpa menu admin")
        go(p, "#/d/PERATURAN-001")
        cek("Dokumen tidak ditemukan" in p.locator("#app").inner_text(), "pratinjau mahasiswa: peraturan tidak terlihat")
        shot(p, "09_pratinjau_mahasiswa")
        p.reload(); ready(p)
        cek(p.locator("#modeBanner").is_visible(), "pratinjau bertahan setelah muat ulang (sessionStorage)")
        p.locator("#userTrigger").click(); p.locator("#btnLihatDosen").click(); ready(p)
        cek(p.locator(".detail h1").inner_text().startswith("Peraturan Rektor"), "ganti ke pratinjau dosen di halaman yang sama → dokumen peraturan tampil")
        go(p, "#/")
        cek(p.locator(".doc-card").count() == 15 and "dosen" in p.locator("#modeText").inner_text() and p.locator(".admin-bar").count() == 0, "pratinjau dosen: 15 dokumen, tanpa bilah admin")
        go(p, "#/d/PERATURAN-001")
        cek(p.locator(".admin-bar").count() == 0 and p.locator(".detail h1").count() == 1, "pratinjau dosen: detail tanpa bilah admin")
        p.locator("#btnModeKembali").click(); ready(p)
        cek(p.locator("#modeBanner").is_hidden() and p.locator(".admin-bar").count() == 1 and "Kelola" in p.locator("#mainNav").inner_text(), "kembali ke tampilan admin")
        p.context.close()

        # ---------------- 4. Email tidak terdaftar / tanpa akses
        p = page_as(br, "helmy@ugm.ac.id", "Helmy")
        p.goto(BASE); ready(p)
        cek("Tidak memiliki akses" in p.locator("#app").inner_text(), "tendik tanpa akses: pesan tidak memiliki akses")
        p.context.close()

        # ---------------- 5. Tanpa sesi → portal dengan ?next=
        p = page_as(br, None, None)
        p.goto(BASE + "#/k/panduan"); p.wait_for_timeout(1500)
        cek("/?next=" in p.url and "dokumengeodesi" in p.url, "tanpa sesi: dialihkan ke portal dengan ?next=")
        p.context.close()

        # ---------------- 6. home.html lama → aplikasi baru; ponsel
        p = page_as(br, "mhs.satu@mail.ugm.ac.id", "Mahasiswa Satu", 390, 844)
        p.goto(BASE + "home.html"); ready(p)
        cek(p.url.rstrip("/").endswith("/dokumengeodesi") or p.url.endswith("/dokumengeodesi/") or p.url.endswith("#/"), "home.html lama dialihkan")
        cek(p.locator(".doc-card").count() == 8, "ponsel: katalog mahasiswa (+ LINK-003 baru)")
        overflow = p.evaluate("document.documentElement.scrollWidth > window.innerWidth + 1")
        cek(not overflow, "ponsel: tanpa geser horizontal")
        shot(p, "07_ponsel_katalog")
        p.locator(".doc-card").first.click(); ready(p)
        shot(p, "08_ponsel_detail")
        p.context.close()
    finally:
        br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("GALAT KONSOL/JARINGAN:"); [print("  ", e) for e in errors]; sys.exit(1)
print("Tanpa galat konsol.")
