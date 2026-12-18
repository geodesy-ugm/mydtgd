"""Uji UI SIPORTO v2 (Chrome headless) terhadap emulator PostgREST lokal + DB uji (tests/db_siporto.sh + 16_uji_siporto.sql).
Alur: superadmin (beranda departemen + pagination, lihat sebagai dosen, Kelola: semester, impor MK batch, form MK, impor penawaran,
padanan PI) → dosen (beranda sendiri, Buat Portofolio: template, form nilai, unggah nilai, hitung, simpan, DOCX) → dosen lain
(detail tanpa nilai mahasiswa) → Portofolio Prodi (rekap + DOCX) → Portofolio Mahasiswa (cari, lensa, PDF, ekspor CPL) →
Time series prodi & MK → tanpa akses → tautan lama dashboard.html → ponsel.
Jalankan: tests/uji_ui_siporto.sh
"""
import base64, csv, io, json, os, uuid, sys, tempfile
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/siporto/"
OUT = "/home/claude/shots_sp/"; os.makedirs(OUT, exist_ok=True)
TMP = tempfile.mkdtemp(prefix="uji_sp_")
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


def page_as(browser, email, nama, w=1366, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.route("**/*", lambda r: r.continue_() if lokal(r.request.url) else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/siporto/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{email}] {r.status}: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(250)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app > .loading-screen') && !document.querySelector('#app .loading-screen.kecil')", timeout=20000)
    p.wait_for_timeout(300)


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
    p.evaluate("document.getElementById('toastZone').replaceChildren()")


def dlg_ok(p):
    p.locator("#dialog .dlg-foot .btn").last.click(); p.wait_for_timeout(300)


def swal_ok(p):
    p.wait_for_selector(".swal2-confirm", timeout=8000); p.locator(".swal2-confirm").click(); p.wait_for_timeout(300)


def tulis(nama, isi):
    f = os.path.join(TMP, nama)
    with open(f, "w", encoding="utf-8") as h: h.write(isi)
    return f


def unggah(p, tombol, berkas):
    with p.expect_file_chooser() as fc:
        tombol.click()
    fc.value.set_files(berkas)
    p.wait_for_timeout(600)


def unduh(p, tombol, timeout=20000):
    with p.expect_download(timeout=timeout) as d:
        tombol.click()
    path = os.path.join(TMP, d.value.suggested_filename); d.value.save_as(path)
    return d.value.suggested_filename, path


with sync_playwright() as pw:
    br = pw.chromium.launch(args=["--no-sandbox"])

    # ================================================== 1. superadmin: beranda departemen
    p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
    p.goto(BASE); ready(p)
    cek("Selamat datang, Calvin" in p.inner_text("#app"), "beranda: sapaan")
    cek(p.locator("#mainNav a", has_text="Kelola").count() == 1, "menu Kelola tampil untuk superadmin")
    cek(p.locator(".mode-admin").count() == 1 and "Progres departemen" in p.inner_text("#app"), "mode admin: progres departemen")
    cek(p.locator(".progres-grid .donut-card").count() >= 2, "donat progres S1/S2/S3")
    shot(p, "01_beranda_admin")
    # semester 2025-2: Calvin pengampu UJI211101 (sudah, dibuat Trias)
    p.select_option(".filters select", "2025-2"); ready(p)
    teks = p.inner_text("#app")
    cek("UJI211101" in teks and "Sudah dibuat portofolionya" in teks, "beranda 2025-2: MK Calvin & Trias tercatat sudah")
    # lihat sebagai dosen
    p.click("#userTrigger"); p.click("#btnLihatDosen"); ready(p)
    cek(not p.locator("#modeBanner").is_hidden() and p.locator(".mode-admin").count() == 0 and p.locator("#mainNav a", has_text="Kelola").count() == 0,
        "lihat sebagai dosen: banner, tanpa menu Kelola & progres departemen")
    shot(p, "02_beranda_sebagai_dosen")
    p.click("#btnModeKembali"); ready(p)
    cek(p.locator(".mode-admin").count() == 1, "kembali ke tampilan admin")

    # ================================================== 2. Kelola
    go(p, "#/kelola?tab=umum")
    cek("Semester aktif" in p.inner_text("#app"), "Kelola: tab semester")
    p.locator("label.cek-chip", has_text="Genap 2025/2026").click()
    p.locator("#app .card .btn-primary", has_text="Simpan").click(); t = toast(p); cek("tersimpan" in t, "simpan pengaturan: " + t)
    cek(db("select semester_buka from siporto.pengaturan")[0][0] == ["2025-2"], "admin membuka Genap 2025/2026 untuk dosen")
    go(p, "#/kelola?tab=umum")
    p.locator("button", has_text="Tambah semester").click(); p.wait_for_selector("#dialogBesar[open]")
    p.locator("#dialogBesar .field", has_text="Kode semester").locator("input").fill("2026-2")
    p.locator("#dialogBesar .btn-primary", has_text="Simpan").click()
    cek("Semester tersimpan" in toast(p), "tambah semester Genap 2026/2027"); ready(p)
    cek(db("select mulai::text, selesai::text from siporto.semester where kode='2026-2'")[0] == ("2027-01-01", "2027-07-31"), "tanggal bawaan Genap Jan–Jul")
    p.locator("table.data tr", has_text="2026-2").click(); p.wait_for_selector("#dialogBesar[open]")
    p.locator("#dialogBesar .btn-danger").click(); dlg_ok(p)
    cek("Semester dihapus" in toast(p) and db("select count(*) from siporto.semester where kode='2026-2'")[0][0] == 0, "hapus semester tanpa penawaran"); ready(p)
    shot(p, "05b_kelola_semester")
    go(p, "#/kelola?tab=mk")
    p.select_option(".filters select", "S1-2026"); ready(p)
    berkas = tulis("mk_baru.csv", "kode;nama;nama_en;sks;semester;sifat;klasifikasi;jumlah_cpmk;cpl;pemetaan_cpmk_pi;pi_mk;kode_lama;bok;catatan\n"
                   "UJI261201;Uji Batch Satu;Batch One;2;2;W;Rekayasa;2;;\"1:a1; 2:j2\";a1:3, j2:2;UJI211102;\"Survei > GNSS: 60; Kadaster > Basis Data: 40\";\n"
                   "UJI261202;Uji Batch Dua;;2;2;P;;;;1:z9;;;;\n")
    unggah(p, p.locator("button", has_text="Impor batch"), berkas)
    p.wait_for_selector("#dialogBesar[open]")
    teks = p.inner_text("#dialogBesar")
    cek("Perlu diperbaiki" in teks and "z9" in teks, "impor MK: pratinjau menampilkan galat per baris")
    shot(p, "03_impor_mk_pratinjau")
    p.locator("#dialogBesar .btn-primary", has_text="Simpan 1 baris").click()
    cek("1 baris tersimpan" in toast(p), "impor MK: 1 baris valid tersimpan"); ready(p)
    cek(p.locator("table.data tr", has_text="UJI261201").count() == 1, "MK hasil impor tampil di daftar")
    p.locator("table.data tr", has_text="UJI261201").click(); p.wait_for_selector("#dialogBesar[open]")
    nilai_lama = p.locator("#dialogBesar input").nth(9).input_value()
    cek("UJI211102" in [p.locator("#dialogBesar input").nth(i).input_value() for i in range(p.locator("#dialogBesar input").count())], "form MK: padanan kode lama terisi")
    p.locator("#dialogBesar .field", has_text="Catatan").locator("input").fill("diperiksa admin")
    p.locator("#dialogBesar .btn-primary", has_text="Simpan").click()
    cek("tersimpan" in toast(p), "form MK: simpan"); ready(p)
    cek(db("select catatan from siporto.mata_kuliah where kode='UJI261201'")[0][0] == "diperiksa admin", "form MK: catatan tersimpan di DB")
    cek(db("select count(*) from siporto.bok b join siporto.mata_kuliah m on m.id=b.mk_id where m.kode='UJI261201'")[0][0] == 2, "BoK dari CSV tersimpan (2 sub-bidang)")
    with p.expect_download() as d: p.locator("button", has_text="Unduh CSV").click()
    cek(d.value.suggested_filename == "katalog_mk_S1-2026.csv", "unduh katalog MK CSV")
    shot(p, "04_kelola_mk")
    # penawaran
    go(p, "#/kelola?tab=penawaran")
    berkas = tulis("penawaran.csv", "kode_mk;dosen_1;dosen_2;dosen_3;catatan\nUJI261201;TAD;CLV;;kelas A-B\nTIDAKADA;;;;\n")
    unggah(p, p.locator("button", has_text="Impor CSV"), berkas)
    p.wait_for_selector("#dialogBesar[open]")
    cek("tidak ada di katalog" in p.inner_text("#dialogBesar"), "impor penawaran: pratinjau galat kode MK")
    p.locator("#dialogBesar .btn-primary").click(); toast(p); ready(p)
    baris = p.locator("table.data tr", has_text="UJI261201")
    cek(baris.count() == 1 and "Trias" in baris.inner_text() and "Calvin" in baris.inner_text(), "penawaran 2026-1: 2 dosen pengampu berurutan")
    shot(p, "05_kelola_penawaran")
    # kurikulum + padanan
    go(p, "#/kelola?tab=kurikulum")
    cek(p.locator(".kur-card").count() == 5, "Kelola kurikulum: 5 kartu kurikulum")
    p.locator("button", has_text="Atur padanan").click(); p.wait_for_selector("#dialogBesar[open]")
    cek(p.locator("#dialogBesar tbody tr").count() > 30, "dialog padanan PI S1-2021 → S1-2026")
    p.locator("#dialogBesar .btn-primary").click(); cek("padanan tersimpan" in toast(p), "simpan padanan PI")
    shot(p, "06_kelola_kurikulum")
    # nilai > 100
    db("update siporto.nilai_mahasiswa set nilai = 150 where nim = '21/000003/TK/00003' and pi = 'k1'")
    go(p, "#/kelola?tab=nilai")
    cek(p.locator("table.data tbody tr").count() == 1 and "⚠" in p.inner_text("table.data"), "Kelola → Nilai > 100: nilai ditandai")
    shot(p, "06b_nilai_curiga")
    p.locator("table.data tbody tr input").fill("80"); p.locator("table.data tbody tr button", has_text="Simpan").click()
    cek("1 nilai dikoreksi" in toast(p), "koreksi nilai dari tabel"); ready(p)
    cek(db("select count(*) from siporto.koreksi_nilai where nilai_baru = 80")[0][0] == 1 and "Tidak ada nilai" in p.inner_text("#app"), "koreksi tercatat & daftar kosong")
    p.context.close()

    # ================================================== 3. dosen: buat portofolio (template → form nilai → hitung → simpan)
    p = page_as(br, "dosenlain@ugm.ac.id", "Dosen Lain")
    p.goto(BASE); ready(p)
    cek(p.locator(".mode-admin").count() == 0 and p.locator("#mainNav a", has_text="Kelola").count() == 0, "dosen: tanpa menu Kelola")
    cek("UJI211102" in p.inner_text("#app") and "Belum dibuat" in p.inner_text("#app"), "beranda dosen: MK sendiri belum dibuat")
    go(p, "#/buat")
    opsi = [o for o in p.locator("#app select").nth(1).locator("option").all_inner_texts()]
    cek(any("UJI211102" in o for o in opsi) and not any("UJI261101" in o for o in opsi), "Buat: hanya MK yang diampu / tanpa pengampu")
    val = p.evaluate("[...document.querySelectorAll('#app select')[1].options].find(o => o.text.includes('UJI211102')).value")
    p.select_option("#app select >> nth=1", val); p.wait_for_timeout(400)
    cek(p.locator(".info-pemetaan").count() == 1 and "CPMK 1" in p.inner_text(".info-pemetaan"), "info pemetaan CPMK–PI dari katalog")
    tpl = tulis("template.csv", "JENJANG,S1\nMATA_KULIAH,Uji Dua\nJUMLAH_CPMK,1\nCPL,a\nCPMK,TIPE,DESKRIPSI,BOBOT,MAKSIMAL,CPL,PI\n1,TUGAS,Tugas_1,50,100,a,a2\n1,UAS,UAS_1,50,100,a,a2\n")
    unggah(p, p.locator("button", has_text="Muat template"), tpl)
    cek("Template dimuat" in toast(p) and p.locator("table.as-table tbody tr").count() == 2, "muat template: 2 baris asesmen")
    cek("100" in p.inner_text(".total-bobot"), "total bobot 100%")
    p.locator(".field", has_text="Jumlah mahasiswa").locator("input").fill("3")
    nama, path = unduh(p, p.locator("button", has_text="1. Unduh form nilai"))
    with open(path, encoding="utf-8-sig") as h: head = next(csv.reader(h))
    cek(head == ["No", "NIM", "Nama", "Tugas_1/a2", "UAS_1/a2"], "form nilai: kolom Deskripsi/PI")
    nil = tulis("nilai.csv", "No;NIM;Nama;Tugas_1/a2;UAS_1/a2\n1;21/000001/TK/00001;Mhs Satu;80;90\n2;21/000002/TK/00002;Mhs Dua;70;\n3;21/000005/TK/00005;Mhs Lima;;\n")
    unggah(p, p.locator("button", has_text="2. Unggah nilai"), nil)
    cek("3 mahasiswa terbaca" in toast(p), "unggah nilai (pemisah titik koma)")
    p.locator("button", has_text="3. Hitung capaian").click()
    p.wait_for_selector("text=Hasil kalkulasi", timeout=10000); p.wait_for_timeout(400)
    teks = p.inner_text("#app")
    cek("82,50" in teks, "hasil: CPL a = (75 + 90) / 2 = 82,50 (sama dengan rumus lama)")
    shot(p, "07_buat_hasil")
    nama, _ = unduh(p, p.locator(".savebar button", has_text="Unduh DOCX"))
    cek(nama.endswith(".docx"), "DOCX dari formulir")
    p.locator(".field", has_text="A. Evaluasi hasil pembelajaran").locator("textarea").fill("Capaian baik.")
    p.locator(".savebar button", has_text="Simpan portofolio").click()
    dlg_ok(p); swal_ok(p); ready(p)
    cek("/porto/" in p.url and "Capaian baik." in p.evaluate("[...document.querySelectorAll('#app textarea')].map(t => t.value).join(' ')"), "simpan → halaman detail portofolio (evaluasi ikut tersimpan)")
    cek(db("select count(*) from siporto.nilai_mahasiswa nm join siporto.portofolio p on p.id=nm.portofolio_id join siporto.penawaran w on w.id=p.penawaran_id join siporto.mata_kuliah m on m.id=w.mk_id where m.kode='UJI211102' and w.semester='2026-1'")[0][0] == 3,
        "PI 3 mahasiswa tersimpan (tanpa nilai → 0, rumus lama)")
    url_detail = p.url
    shot(p, "08_porto_detail")
    nama, _ = unduh(p, p.locator("button", has_text="Unduh DOCX").first)
    cek(nama.endswith(".docx"), "DOCX dari detail")
    go(p, "#/")
    cek("Sudah dibuat portofolionya" in p.inner_text("#app") and p.locator("table.data tr", has_text="UJI211102").count() >= 1, "beranda: MK pindah ke sudah")
    p.context.close()

    # dosen lain (bukan pengampu): detail tanpa nilai mahasiswa
    p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
    p.goto(url_detail); ready(p)
    cek("hanya dapat melihat portofolio" in p.inner_text("#app"), "bukan pengampu: detail portofolio MK lain ditolak")
    go(p, "#/porto")
    cek(p.locator("table.data tbody tr").count() == 1 and "Uji Tiga" in p.inner_text("table.data"), "Portofolio MK dosen: hanya MK yang ia ampu")

    # ================================================== 4. portofolio prodi
    go(p, "#/prodi")
    p.select_option(".filters select >> nth=1", "2026"); ready(p)
    p.select_option(".filters select >> nth=2", "1"); p.wait_for_timeout(800)
    cek("Gasal 2026/2027" in p.inner_text("#app"), "rekap prodi per semester (Gasal 2026/2027)")
    p.select_option(".filters select >> nth=2", ""); p.wait_for_timeout(800)
    teks = p.inner_text("#app")
    cek("Rekapitulasi capaian CPL" in teks and p.locator("svg.radar").count() == 1, "rekap prodi S1 2026: radar CPL")
    cek("dikonversi" in teks, "rekap 2026: kelas K2021 dikonversi ke lensa K2026")
    shot(p, "09_prodi")
    nama, _ = unduh(p, p.locator("button", has_text="Unduh portofolio prodi"), 30000)
    cek(nama == "Portofolio_Prodi_S1_2026_2027.docx", "DOCX portofolio prodi")

    # ================================================== 5. portofolio mahasiswa
    go(p, "#/mahasiswa")
    p.locator(".cari-wrap input").fill("Mhs Sa"); p.wait_for_timeout(300)
    p.locator(".saran .pilih-item").first.click(); ready(p)
    p.wait_for_selector(".mhs-head", timeout=10000); p.wait_for_timeout(500)
    teks = p.inner_text("#app")
    cek("21/000001/TK/00001" in teks and "Capaian CPL mahasiswa" in teks, "portofolio mahasiswa: kepala & CPL")
    cek(p.locator("svg.bok").count() == 1, "BoK (d3-hierarchy) tergambar")
    shot(p, "10_mahasiswa")
    p.select_option(".mhs-head select", "S1-2026"); p.wait_for_selector(".mhs-head"); p.wait_for_timeout(600)
    cek("lensa S1-2026" in p.inner_text("#app"), "ganti lensa kurikulum K2026")
    nama, _ = unduh(p, p.locator(".mhs-head button", has_text="Unduh PDF"), 30000)
    cek(nama.endswith(".pdf"), "PDF portofolio mahasiswa")
    p.locator("summary", has_text="Ekspor CPL").click()
    p.locator("details.det thead input[type=checkbox]").check()
    nama, path = unduh(p, p.locator("button", has_text="Ekspor terpilih"))
    with open(path, encoding="utf-8-sig") as h: rows = list(csv.reader(h))
    print("   ekspor:", rows[:2])
    cek(rows[0][:3] == ["No", "NIM", "Nama"] and len(rows) >= 4, "ekspor CPL CSV banyak mahasiswa")

    # ================================================== 6. time series
    go(p, "#/tren")
    p.select_option(".filters select >> nth=1", "2025")
    p.select_option(".filters select >> nth=4", "semester")
    p.locator("button", has_text="Tampilkan tren").click(); p.wait_for_selector("svg.radar", timeout=10000)
    cek("Tren CPL S1" in p.inner_text("#app") and "Genap 2025/2026" in p.inner_text("#app"), "time series prodi per semester")
    shot(p, "11_tren_prodi")
    go(p, "#/tren?t=mk")
    val = p.evaluate("[...document.querySelectorAll('.filters select')].pop().querySelector('option[value]:not([value=\"\"])') && [...[...document.querySelectorAll('.filters select')].pop().options].find(o => o.text.includes('UJI261101')).value")
    p.select_option(".filters select >> nth=-1", val)
    p.select_option(".filters select >> nth=1", "2025")
    p.locator("button", has_text="Tampilkan tren").click(); p.wait_for_selector("text=Tren CPL mata kuliah", timeout=10000)
    cek("padanan" in p.inner_text("#app"), "time series MK memuat MK lama padanannya")
    shot(p, "12_tren_mk")
    # portofolio kelas (daftar)
    go(p, "#/porto")
    cek(p.locator("table.data tbody tr").count() >= 1, "daftar portofolio kelas")
    p.context.close()

    # ================================================== 7. tanpa akses, tautan lama, ponsel
    p = page_as(br, "tendik@ugm.ac.id", "Tendik")
    p.goto(BASE); p.wait_for_timeout(1500)
    cek("Tidak memiliki akses" in p.inner_text("#app"), "tendik: halaman tidak punya akses")
    p.context.close()
    p = page_as(br, "triasaditya@ugm.ac.id", "Trias Aditya")
    p.goto(BASE + "dashboard.html?page=rekapporto"); ready(p)
    cek(p.url.endswith("#/prodi"), "tautan lama dashboard.html?page=rekapporto → #/prodi")
    p.context.close()
    p = page_as(br, "triasaditya@ugm.ac.id", "Trias Aditya", 390, 844)
    p.goto(BASE); ready(p)
    lebar = p.evaluate("document.documentElement.scrollWidth")
    cek(lebar <= 392, f"ponsel: tanpa geser horizontal (scrollWidth {lebar})")
    shot(p, "13_ponsel")
    p.context.close()
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("GALAT BROWSER:"); [print(" ", e) for e in errors]; sys.exit(1)
print("SEMUA UJI UI SIPORTO LULUS")
