"""Uji UI Lapor Geodesi v2 (Chrome headless) terhadap emulator PostgREST lokal (tests/uji_ui_laporgeodesi.sh).
Alur: admin Nuri (beranda statistik, rentang & perbandingan ujian, data, input batch + tempel NIU) → mahasiswa B (beranda bersih,
aduan, aspirasi anonim, transparansi tertutup) → Nuri (verifikasi aduan: terima; tanggapi aspirasi) → superadmin (buka masa,
semua transparansi, kelola MK) → mahasiswa C (ajukan transparansi ke CLV + TAD) → TAD (melihat) → CLV (tanggapi + gambar)
→ TAD (terkunci) → mahasiswa C (hasil tanpa nama penanggap, gambar) → tendik biasa, dosen, pejabat → pratinjau mahasiswa
→ tanpa sesi → home.html lama → ponsel.
"""
import base64, json, os, struct, uuid, zlib
import psycopg2
from playwright.sync_api import sync_playwright

ROOT = "http://localhost:8787/"
BASE = ROOT + "laporgeodesi/"
OUT = "/home/claude/shots_lapor/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []
MA, MB, MC = "arifmuhammadibadurahman2004@mail.ugm.ac.id", "narayanlazuwardaidan@mail.ugm.ac.id", "fadhillahhartanto@mail.ugm.ac.id"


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


def page_as(browser, email, nama, w=1366, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.route("**/*", lambda r: r.continue_() if r.request.url.startswith("http://localhost") else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/laporgeodesi/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{email}] {r.status}: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(250); p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000); p.wait_for_timeout(300)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    p.wait_for_timeout(900)
    return t


def go(p, hash_):
    p.evaluate(f"location.hash = {json.dumps(hash_)}"); ready(p)


def buka(p, hash_="#/"):
    p.goto(BASE + hash_); ready(p)


def pilih_mhs(scope, p, ketik, teks):
    inp = scope.locator(".sug-wrap input[type=search]").last
    inp.fill(ketik)
    p.wait_for_selector(".sug:not([hidden]) button", timeout=8000)
    p.locator(".sug:not([hidden]) button", has_text=teks).first.dispatch_event("mousedown")
    p.wait_for_timeout(300)


def png_file(path):
    w, hgt = 320, 200
    rows = b"".join(b"\x00" + b"".join(bytes([(x * 7) % 256, (y * 3) % 256, 150]) for x in range(w)) for y in range(hgt))
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, hgt, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


with sync_playwright() as pw:
    br = pw.chromium.launch()
    try:
        # ------------------------------------------------------------ 1. admin Nuri
        p = page_as(br, "nuri_ana@ugm.ac.id", "Nuri Ana")
        buka(p)
        nav = p.locator("#mainNav").inner_text()
        cek(all(x in nav for x in ["Beranda", "Data Pelanggaran", "Pelanggaran Ujian", "Aduan", "Aspirasi"]) and "Transparansi" not in nav and "Kelola" not in nav,
            "admin tendik: menu Data, Pelanggaran Ujian, Aduan, Aspirasi (tanpa Transparansi & Kelola)")
        cek(p.locator(".hero h1").inner_text().startswith("Selamat datang"), "beranda: hero")
        p.locator(".seg button", has_text="Semua").first.click(); ready(p)
        cek(p.locator(".stat b").first.inner_text().replace(".", "") == "537", "rentang Semua: total 537 pelanggaran")
        cek(p.locator("svg.vbar").count() >= 2 and p.locator(".donut").count() == 1, "grafik per bulan, tren sesi ujian, donut jenis tampil")
        cek(p.locator("table.banding-tab").count() == 1 and "UTS Genap 2025/2026" in p.locator(".card", has_text="Bandingkan dua sesi").text_content()
            and "UAS Genap 2025/2026" in p.locator(".card", has_text="Bandingkan dua sesi").text_content(), "perbandingan bawaan: UTS vs UAS Genap 2025/2026")
        txt = p.locator("table.banding-tab tbody tr").first.inner_text()
        cek("131" in txt and "83" in txt and "-48" in txt, "UTS 131 vs UAS 83 → selisih −48")
        # grafik interaktif: tooltip + sorotan
        p.locator("svg.vbar g.kol").nth(-1).hover(); p.wait_for_timeout(200)
        tip = p.locator("#tip")
        cek(tip.is_visible() and "Semester Genap 2025/2026" in tip.inner_text() and "131" in tip.inner_text() and "83" in tip.inner_text()
            and p.locator("svg.vbar.fokus g.kol.on").count() == 1, "hover tren sesi: tooltip Genap 2025/2026 (UTS 131, UAS 83) + kolom tersorot")
        p.locator(".donut svg").scroll_into_view_if_needed(); p.wait_for_timeout(200); bx = p.locator(".donut svg").bounding_box(); import math
        rr = bx["width"] * 15.9155 / 42; cx, cy = bx["x"] + bx["width"] / 2, bx["y"] + bx["height"] / 2
        p.mouse.move(cx + rr * math.sin(2 * math.pi * 0.93), cy - rr * math.cos(2 * math.pi * 0.93)); p.wait_for_timeout(250)
        cek(p.locator(".donut .pusat b").inner_text() == "73" and "Tidak membawa kartu ujian" in tip.inner_text() and p.locator(".donut svg.fokus").count() == 1,
            "hover cincin donut: pusat = 73, tooltip jenis, segmen tersorot")
        p.locator(".legend .lg").first.hover(); p.wait_for_timeout(200)
        cek(p.locator(".donut .pusat b").inner_text() == "464", "hover legenda: segmen Terlambat (464) tersorot")
        p.locator(".blist.interaktif .brow").first.hover(); p.wait_for_timeout(200)
        cek("Angkatan" in tip.inner_text() and p.locator(".blist.fokus .brow.on").count() == 1, "hover per angkatan: tooltip + baris tersorot")
        p.locator("svg.vbar g.kol", has_text="Jun 25").first.hover(); p.wait_for_timeout(200)
        cek("Juni 2025" in tip.inner_text() and "Total" in tip.inner_text(), "hover per bulan: tooltip Juni 2025 dengan rincian jenis & total")
        shot(p, "01b_tooltip", full=False)
        p.mouse.move(5, 5); p.wait_for_timeout(200)
        cek(not tip.is_visible() and p.locator("svg.vbar.fokus").count() == 0, "kursor keluar: tooltip & sorotan hilang")
        shot(p, "01_beranda_admin")
        p.locator("input[type=month]").first.fill("2025-06"); p.locator("input[type=month]").first.dispatch_event("change"); ready(p)
        p.locator("input[type=month]").nth(1).fill("2025-06"); p.locator("input[type=month]").nth(1).dispatch_event("change"); ready(p)
        cek(p.locator(".stat b").first.inner_text() == "112", "rentang kustom Juni 2025 = 112 pelanggaran")
        p.locator(".chip", has_text="UAS: tahun lalu vs terbaru").click(); ready(p)
        cek("UAS Genap 2024/2025" in p.locator(".card", has_text="Bandingkan dua sesi").text_content(), "preset UAS tahun lalu vs terbaru")
        # data pelanggaran
        go(p, "#/data")
        p.locator(".filters input[type=search]").fill("505441"); p.wait_for_timeout(500)
        cek(p.locator("table.data tbody tr").count() == 16, "data: cari NIU 505441 → 16 baris")
        p.locator("table.data tbody tr a", has_text="Arif").first.click(); p.wait_for_selector("#dialogBesar[open]")
        cek("16 pelanggaran" in p.locator("#dialogBesar").inner_text(), "riwayat mahasiswa (16)")
        cek("null" not in p.locator("#dialogBesar").inner_text(), "dialog tanpa teks 'null'")
        p.locator("#dialogBesar .dlg-x").click()
        shot(p, "02_data")
        # input batch
        go(p, "#/ujian")
        p.locator(".seg button", has_text="UAS").click(); ready(p)
        p.locator(".sesi-card select").nth(0).select_option("Gasal"); ready(p)
        p.locator(".sesi-card select").nth(1).select_option("2026"); ready(p)
        cek("UAS Gasal 2026/2027" in p.locator(".sesi-label").inner_text(), "sesi UAS Gasal 2026/2027")
        p.locator("table.batch .sug-wrap input").first.fill("570004"); p.wait_for_selector(".sug:not([hidden]) button")
        terlihat = p.evaluate("""(() => { const b = document.querySelector('.sug:not([hidden]) button'); const r = b.getBoundingClientRect();
          const el = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return !!el && b.contains(el); })()""")
        cek(terlihat, "saran mahasiswa di tabel batch tampil di atas konten (tidak terpotong panel)")
        shot(p, "03a_ujian_saran", full=False)
        pilih_mhs(p.locator("table.batch"), p, "570004", "")
        cek(p.locator("table.batch tbody tr").count() == 2, "pilih mahasiswa → baris kosong baru otomatis")
        p.locator("table.batch tbody tr").first.locator("input").nth(2).fill("terlambat 10 menit")
        p.locator("button", has_text="Tempel daftar NIU/NIM").click(); p.wait_for_selector("#dialogBesar[open]")
        p.locator("#dialogBesar textarea").fill("505334\n999999")
        p.locator("#dialogBesar button", has_text="Cocokkan").click(); p.wait_for_timeout(1200)
        cek("Tidak dikenali (1): 999999" in p.locator("#dialogBesar").inner_text(), "tempel: 1 cocok, 999999 tidak dikenali")
        p.locator("#dialogBesar button", has_text="Tutup").click()
        p.locator("table.batch tbody tr").nth(1).locator("select").select_option("tanpa_kartu")
        cek("2 baris siap" in p.locator(".savebar").inner_text(), "2 baris siap disimpan")
        shot(p, "03_ujian_batch")
        p.locator(".savebar button", has_text="Simpan semua").click(); p.wait_for_selector("#dialog[open]")
        p.locator("#dialog .btn-primary").click()
        cek("2 pelanggaran tersimpan" in toast(p), "batch tersimpan")
        cek(db("select count(*) from laporgeodesi.pelanggaran where ujian='UAS' and semester='Gasal' and tahun_akademik=2026")[0][0] == 2, "DB: 2 baris sesi UAS Gasal 2026")
        cek("2 catatan" in p.locator(".card", has_text="Tercatat di").inner_text(), "daftar 'Tercatat di sesi ini' = 2")
        p.close()

        # ------------------------------------------------------------ 2. mahasiswa B
        p = page_as(br, MB, "Narayan")
        buka(p)
        nav = p.locator("#mainNav").inner_text()
        cek("Data Pelanggaran" not in nav and "Transparansi Nilai" in nav, "mahasiswa: tanpa Data Pelanggaran; ada Transparansi")
        cek("1" == p.locator(".stat b").first.inner_text(), "mahasiswa B melihat 1 catatan miliknya (batch tadi)")
        go(p, "#/aduan")
        cek("Identitas Anda dirahasiakan" in p.locator(".privasi").inner_text(), "aduan: pemberitahuan privasi")
        pilih_mhs(p.locator("form"), p, "505441", "Arif")
        p.locator("form select").first.select_option("mencontek"); p.wait_for_timeout(200)
        cek(p.locator("form input[type=checkbox]").first.is_checked(), "jenis ujian → 'terjadi saat ujian' tercentang otomatis")
        p.locator("form textarea").fill("Membawa catatan kecil saat UAS.")
        p.locator("form input[type=url]").fill("https://drive.google.com/file/d/bukti")
        shot(p, "04_aduan_form")
        p.locator("form button[type=submit]").click(); p.wait_for_selector("#dialog[open]"); p.locator("#dialog .btn-primary").click()
        cek("Aduan terkirim" in toast(p), "aduan terkirim"); ready(p)
        cek("Menunggu verifikasi" in p.locator("article.item").first.inner_text(), "Aduan saya: menunggu verifikasi")
        go(p, "#/aspirasi")
        p.locator(".radio-row label", has_text="Sarana").click()
        p.locator("form textarea").fill("Mohon perbaikan AC di ruang kuliah lantai 2.")
        p.locator("form .cek input").check()
        p.locator("form button[type=submit]").click()
        cek("Aspirasi terkirim" in toast(p), "aspirasi terkirim"); ready(p)
        cek("disembunyikan" in p.locator("article.item").first.inner_text(), "aspirasi saya: nama disembunyikan")
        go(p, "#/transparansi")
        cek("ditutup" in p.locator(".notice").first.inner_text() and p.locator("form").count() == 0, "transparansi: masa tutup → tanpa formulir")
        p.close()

        # ------------------------------------------------------------ 3. Nuri: verifikasi aduan & tanggapi aspirasi
        p = page_as(br, "nuri_ana@ugm.ac.id", "Nuri Ana")
        buka(p, "#/aduan/verifikasi")
        kartu = p.locator("article.item").first
        cek("Arif" in kartu.inner_text() and "narayan" not in p.locator("#app").inner_text().lower(), "verifikasi: terlapor tampil, pelapor tidak")
        shot(p, "05_verifikasi")
        kartu.locator("button", has_text="Terima").click(); p.wait_for_selector("#dialogBesar[open]")
        p.locator("#dialogBesar button", has_text="Terima & catat").click()
        cek("dicatat sebagai pelanggaran" in toast(p), "aduan diterima → pelanggaran")
        go(p, "#/aspirasi/semua")
        cek("Nama disembunyikan pengirim" in p.locator("article.item").first.inner_text(), "pembaca: nama pengirim disembunyikan")
        p.locator("article.item button", has_text="Tanggapi").first.click(); p.wait_for_selector("#dialogBesar[open]")
        p.locator("#dialogBesar textarea").fill("Sudah diteruskan ke bagian sarana prasarana.")
        p.locator("#dialogBesar button", has_text="Simpan tanggapan").click()
        cek("Tanggapan disimpan" in toast(p), "aspirasi ditanggapi")
        p.close()

        # ------------------------------------------------------------ 4. superadmin: masa, semua, kelola
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        buka(p)
        nav = p.locator("#mainNav").inner_text()
        cek("Transparansi Nilai" in nav and "Kelola" in nav, "superadmin: Transparansi & Kelola")
        go(p, "#/transparansi/semua")
        cek("57" in p.locator(".stats .stat b").first.inner_text(), "semua transparansi: 57 pengajuan lama")
        p.locator(".switch input").check()
        p.locator(".card", has_text="Masa pengajuan").locator("button", has_text="Simpan masa").click()
        cek("dibuka" in toast(p), "masa transparansi dibuka")
        cek(db("select buka from laporgeodesi.masa_transparansi")[0][0] is True, "DB: masa buka")
        p.wait_for_selector(".card .notice:has-text('MK ditawarkan di SIPORTO')")
        cek("6 MK ditawarkan di SIPORTO untuk Gasal 2026/2027" in p.locator(".card", has_text="Masa pengajuan").inner_text()
            and "1 MK belum punya pengampu" in p.locator(".card", has_text="Masa pengajuan").inner_text(), "kartu masa: 6 MK dari SIPORTO (1 tanpa pengampu)")
        p.locator("table.data tbody tr").first.click(); p.wait_for_selector("#dialogBesar[open]")
        cek("null" not in p.locator("#dialogBesar").inner_text(), "detail transparansi tanpa teks 'null'")
        p.locator("#dialogBesar .dlg-x").click()
        shot(p, "06_transparansi_semua")
        go(p, "#/kelola")
        cek("Dari SIPORTO: 6 MK ditawarkan pada Gasal 2026/2027" in p.locator("#app").inner_text() and p.locator("button", has_text="Tambah MK").count() == 0, "kelola: info MK dari SIPORTO, tanpa tambah/ubah")
        p.close()

        # ------------------------------------------------------------ 5. mahasiswa C mengajukan
        p = page_as(br, MC, "Fadhillah")
        buka(p, "#/transparansi/ajukan")
        f = p.locator("form")
        cek("ditawarkan Gasal 2026/2027" in f.text_content() and f.locator(".sug-wrap input").nth(1).is_hidden(), "formulir: MK dari penawaran SIPORTO; pilih dosen tersembunyi sebelum MK dipilih")
        f.locator(".sug-wrap input").first.fill("Komputasi Geo"); p.wait_for_selector(".sug:not([hidden])")
        cek("tidak ditemukan" in p.locator(".sug:not([hidden])").inner_text(), "MK S2 tidak muncul untuk mahasiswa S1")
        f.locator(".sug-wrap input").first.fill("Praktikum Sistem B"); p.wait_for_selector(".sug:not([hidden]) button")
        p.locator(".sug:not([hidden]) button", has_text="Praktikum Sistem Basisdata").first.dispatch_event("mousedown"); p.wait_for_timeout(200)
        cek(f.locator(".sug-wrap input").nth(1).is_visible() and "belum tercatat di SIPORTO" in f.text_content(), "MK tanpa pengampu: mahasiswa memilih dosen")
        f.locator(".sug-wrap input").first.fill("Sistem Koor"); p.wait_for_selector(".sug:not([hidden]) button")
        p.locator(".sug:not([hidden]) button", has_text="Sistem Koordinat").first.dispatch_event("mousedown")
        f.locator("select").nth(0).select_option("A"); f.locator("select").nth(1).select_option("C+")
        p.wait_for_timeout(200)
        chips = f.locator(".chip.dsn").all_inner_texts()
        cek(len(chips) == 2 and "Calvin" in chips[0] and "Trias" in chips[1] and f.locator(".sug-wrap input").nth(1).is_hidden()
            and "otomatis dari SIPORTO" in f.text_content(), "pengampu otomatis dari SIPORTO (Calvin, Trias), tidak bisa diubah")
        f.locator("textarea").nth(0).fill("Nilai UAS"); f.locator("textarea").nth(1).fill("Mohon rincian komponen nilai.")
        f.locator(".cek input").check()
        shot(p, "07_ajukan")
        f.locator("button[type=submit]").click()
        cek("terkirim" in toast(p), "pengajuan terkirim"); ready(p)
        cek("Sistem Koordinat" in p.locator("article.item").first.inner_text(), "pantau: pengajuan tampil")
        p.close()

        # ------------------------------------------------------------ 6. TAD melihat; CLV menanggapi; TAD terkunci
        p = page_as(br, "triasaditya@ugm.ac.id", "Trias Aditya")
        buka(p, "#/transparansi/masuk")
        cek(p.locator("article.item", has_text="Sistem Koordinat").locator("button", has_text="Tanggapi").count() == 1, "TAD: pengajuan masuk, bisa menanggapi")
        p.close()
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        buka(p, "#/transparansi/masuk")
        p.locator("article.item", has_text="Sistem Koordinat").locator("button", has_text="Tanggapi").click(); p.wait_for_selector("#dialogBesar[open]")
        cek("juga ditujukan ke" in p.locator("#dialogBesar").inner_text(), "dialog: peringatan dosen lain")
        p.locator("#dialogBesar select").select_option("B")
        p.locator("#dialogBesar textarea").fill("Nilai UAS dikoreksi setelah pengecekan ulang.")
        png_file("/tmp/uji_lampiran.png")
        p.locator("#dialogBesar input[type=file]").set_input_files("/tmp/uji_lampiran.png"); p.wait_for_selector("#dialogBesar .lampiran img")
        shot(p, "08_tanggapi")
        p.locator("#dialogBesar button", has_text="Kirim tanggapan").click()
        cek("Tanggapan tersimpan" in toast(p), "CLV menanggapi dengan gambar")
        cek(db("select length(data_url) from laporgeodesi.transparansi_lampiran l join laporgeodesi.transparansi t on t.id = l.transparansi_id where t.mk_nama = 'Sistem Koordinat' and t.no_lama is null")[0][0] <= 60000, "gambar dikompres ≤ 60 KB")
        p.close()
        p = page_as(br, "triasaditya@ugm.ac.id", "Trias Aditya")
        buka(p, "#/transparansi/masuk")
        p.locator(".seg button", has_text="Sudah ditanggapi").click()
        k = p.locator("article.item", has_text="Sistem Koordinat")
        cek("Sudah ditanggapi oleh Calvin" in k.inner_text() and k.locator("button", has_text="Tanggapi").count() == 0, "TAD: terkunci, 'sudah ditanggapi oleh Calvin'")
        shot(p, "09_tad_terkunci")
        p.close()

        # ------------------------------------------------------------ 7. mahasiswa C: hasil tanpa nama penanggap
        p = page_as(br, MC, "Fadhillah")
        buka(p, "#/transparansi/hasil")
        k = p.locator("article.item", has_text="Sistem Koordinat")
        teks = k.text_content()
        cek("B" in k.locator(".n.hasil").inner_text() and "Tanggapan dosen pengampu" in teks, "hasil: nilai B + tanggapan")
        cek("Calvin Wijaya, S.T." not in teks.split("Dosen:")[0] + teks.split("Tanggapan dosen pengampu")[1], "hasil: nama penanggap tidak ditampilkan")
        k.locator("button", has_text="Lihat gambar").click(); p.wait_for_selector("article.item .lampiran img")
        cek(True, "mahasiswa membuka gambar tanggapan")
        shot(p, "10_hasil_mhs")
        p.close()

        # ------------------------------------------------------------ 8. mahasiswa A, tendik biasa, dosen, pejabat
        p = page_as(br, MA, "Arif")
        buka(p)
        cek(p.locator(".stat b").first.inner_text() == "17", "mahasiswa A: 17 catatan (16 + aduan diterima)")
        shot(p, "11_beranda_mhs")
        p.close()
        p = page_as(br, "helmy@ugm.ac.id", "Helmy")
        buka(p)
        nav = p.locator("#mainNav").inner_text()
        cek("Data Pelanggaran" in nav and "Pelanggaran Ujian" not in nav and "Transparansi" not in nav, "tendik biasa: Data ya, input/transparansi tidak")
        go(p, "#/data")
        cek(p.locator("table.data th", has_text="Bukti").count() == 1 and p.locator("button[title=Hapus]").count() == 0, "tendik: tabel tanpa tombol ubah/hapus")
        p.close()
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
        buka(p, "#/aspirasi")
        cek(p.locator(".tabs a", has_text="Semua aspirasi").count() == 0, "dosen biasa: tidak ada tab Semua aspirasi")
        p.close()
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        buka(p, "#/aspirasi/semua")
        cek(p.locator("article.item").count() >= 1 and p.locator("article.item button", has_text="Tanggapi").count() == 0, "pejabat: membaca aspirasi tanpa tombol tanggapi")
        p.close()

        # ------------------------------------------------------------ 9. pratinjau mahasiswa (superadmin), tanpa sesi, tautan lama, ponsel
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        buka(p)
        p.locator("#userTrigger").click(); p.locator("#btnLihatMahasiswa").click(); ready(p)
        nav = p.locator("#mainNav").inner_text()
        cek(not p.locator("#modeBanner").is_hidden() and "Data Pelanggaran" not in nav and "Kelola" not in nav, "pratinjau mahasiswa: banner, menu mahasiswa")
        p.locator("#btnModeKembali").click(); ready(p)
        cek("Kelola" in p.locator("#mainNav").inner_text(), "kembali ke tampilan admin")
        p.close()
        p = page_as(br, None, None)
        p.goto(BASE); p.wait_for_timeout(1500)
        cek("next=" in p.url and "/laporgeodesi/" not in p.url.split("?")[0], "tanpa sesi → portal (?next=)")
        p.close()
        p = page_as(br, MB, "Narayan")
        p.goto(BASE + "home.html?page=buataduan"); ready(p)
        cek(p.url.endswith("#/aduan") and p.locator(".privasi").count() == 1, "home.html?page=buataduan → #/aduan")
        p.close()
        p = page_as(br, "nuri_ana@ugm.ac.id", "Nuri Ana", w=390, h=844)
        buka(p)
        lebar = p.evaluate("document.documentElement.scrollWidth")
        cek(lebar <= 392, f"ponsel 390 px: tanpa geser horizontal ({lebar})")
        shot(p, "12_ponsel")
        go(p, "#/ujian"); shot(p, "13_ponsel_ujian")
        p.close()
    except Exception as e:
        errors.append("GAGAL: " + str(e))
        import traceback; traceback.print_exc()
    finally:
        br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("MASALAH:"); [print(" -", e) for e in errors]; raise SystemExit(1)
print("SEMUA UJI UI LAPOR GEODESI LULUS")
