"""Uji UI SIPORTO v2 (Chrome headless) terhadap emulator PostgREST lokal + DB uji (tests/db_siporto.sh + 16_uji_siporto.sql).
Alur: superadmin (beranda departemen + pagination, lihat sebagai dosen, Kelola: semester, impor MK batch, form MK, impor penawaran,
padanan PI) → dosen (beranda sendiri, Buat Portofolio: template, form nilai, unggah nilai, hitung, simpan, DOCX) → dosen lain
(detail tanpa nilai mahasiswa) → Portofolio Prodi (rekap + DOCX) → Portofolio Mahasiswa (cari, lensa, PDF, ekspor CPL) →
Time series prodi & MK → tanpa akses → tautan lama dashboard.html → ponsel → isi, ukuran & nama berkas PDF portofolio mahasiswa → PDF banyak mahasiswa (ZIP) →
unggah nilai dengan NIM yang mirip mahasiswa tercatat atau namanya berbeda dari yang tercatat.
Jalankan: tests/uji_ui_siporto.sh (butuh poppler-utils: pdftotext, pdfimages, pdfinfo)
"""
import base64, csv, datetime, io, json, os, re, subprocess, uuid, sys, tempfile, zipfile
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


class Pdf:
    """Isi berkas PDF lewat poppler (pdftotext, pdfimages): teks per halaman, kotak kata, dan gambar raster."""
    def __init__(self, path):
        jalan = lambda *a: subprocess.run(a, capture_output=True, text=True, check=True).stdout
        self.ukuran = os.path.getsize(path)
        self.hal = [re.sub(r"[ \t]+", " ", x) for x in jalan("pdftotext", "-layout", path, "-").split("\f")[:-1]]
        self.teks = "\n".join(self.hal)
        self.rapat = re.sub(r"\s+", " ", " ".join(jalan("pdftotext", path, "-").split()))   # satu baris, untuk mencari kalimat
        self.raster = jalan("pdfimages", "-list", path).strip().splitlines()[2:]
        self.info = jalan("pdfinfo", path)
        self.kata = [tuple(map(float, m)) for m in re.findall(r'<word xMin="([\d.-]+)" yMin="([\d.-]+)" xMax="([\d.-]+)" yMax="([\d.-]+)"', jalan("pdftotext", "-bbox", path, "-"))]

    def tabel_cpl(self):
        """Baris Tabel 1: {huruf: (no, capaian, standar)} — hanya baris yang nomor, SO, capaian & standarnya sebaris."""
        out = {}
        for no, so, cap, std in re.findall(r"^ ?(\d+) SO-([a-z]) .*? (\d+\.\d\d|–) (\d+) ?$", self.teks, re.M):
            assert so not in out, f"SO-{so} muncul dua kali"
            out[so] = (int(no), cap, std)
        return out


def cpl_server(nim, lensa):
    """CPL menurut RPC ekspor_cpl (rumus di server) — pembanding independen dari hitungan di browser."""
    klaim = json.dumps({"email": "calvin.wijaya@mail.ugm.ac.id", "role": "authenticated"})
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute("select set_config('request.jwt.claims', %s, true)", (klaim,)); k.execute("set local role authenticated")
        k.execute("select siporto.ekspor_cpl(array[%s], %s)", (nim, lensa))
        return {a: f"{float(v):.2f}" for a, v in k.fetchone()[0][0]["cpl"].items()}


def buka_mhs(p, nim, lensa=None):
    go(p, "#/mahasiswa?nim=" + nim.replace("/", "%2F")); p.wait_for_selector(".mhs-head"); p.wait_for_timeout(400)
    if lensa:
        p.select_option(".mhs-head select", lensa); p.wait_for_timeout(200); p.wait_for_selector(".mhs-head"); p.wait_for_timeout(700)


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
    cek(nama == "Portofolio_Mahasiswa_000001.pdf", f"nama berkas PDF = Portofolio_Mahasiswa_NIU.pdf ({nama})")
    if not p.locator("details.det").evaluate("e => e.open"): p.locator("summary", has_text="Unduh banyak mahasiswa").click()
    p.locator("details.det thead input[type=checkbox]").check()
    nama, path = unduh(p, p.locator("button", has_text="CPL (CSV)"))
    with open(path, encoding="utf-8-sig") as h: rows = list(csv.reader(h))
    print("   ekspor:", rows[:2])
    cek(rows[0][:3] == ["No", "NIM", "Nama"] and len(rows) >= 4, "ekspor CPL CSV banyak mahasiswa")
    cek(rows[0][-1] == "CPL j" and nama == "CPL_mahasiswa_S1_S1-2026.csv", "ekspor CSV memakai kurikulum bawaan yang sama dengan halaman mahasiswa (K2026)")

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
    # ================================================== 8. PDF portofolio mahasiswa: format lama, ringan, tajam
    with open(os.path.join(os.path.dirname(__file__), "data_siporto", "mahasiswa_pdf_uji.sql"), encoding="utf-8") as fh: db(fh.read().replace("%", "%%"))
    p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
    p.goto(BASE); ready(p)
    TAHUN = str(datetime.date.today().year)
    LENGKAP, S2, SEDIKIT = "22/111111/TK/11111", "23/222222/PTK/22222", "22/333333/TK/33333"

    buka_mhs(p, LENGKAP, "S1-2021")
    p.context.route("**/js/pdf-mahasiswa.js", lambda r: r.abort())   # jaringan terputus saat pustaka PDF dimuat
    p.locator(".mhs-head button", has_text="Unduh PDF").click()
    cek("Gagal memuat" in toast(p), "PDF: pustaka gagal dimuat → pesan jelas")
    p.context.unroute("**/js/pdf-mahasiswa.js")
    nama, path = unduh(p, p.locator(".mhs-head button", has_text="Unduh PDF"), 30000); a = Pdf(path)
    print(f"   {nama}: {a.ukuran/1024:.0f} KB, {len(a.hal)} halaman, {len(a.raster)} gambar raster")
    cek(nama == "Portofolio_Mahasiswa_111111.pdf", "PDF: klik ulang setelah jaringan pulih berhasil; nama berkas memakai NIU saja")
    cek(a.ukuran < 120 * 1024, f"PDF: ukuran di bawah 120 KB ({a.ukuran/1024:.0f} KB)")
    cek(not a.raster, "PDF: logo & grafik vektor — tidak ada gambar raster yang bisa pecah")
    cek(len(a.hal) <= 5, f"PDF: paling banyak 5 halaman seperti versi lama ({len(a.hal)})")
    cek([x.strip() for x in a.hal[0].splitlines() if x.strip()] == ["PORTOFOLIO MAHASISWA", "MF. UJI 'AZZAM AL-LENGKAP", LENGKAP,
        "Program Sarjana Program Studi TEKNIK GEODESI", "Departemen TEKNIK GEODESI", "Fakultas TEKNIK", "UNIVERSITAS GADJAH MADA", TAHUN], "PDF: sampul sesuai template")
    cek("A. Deskripsi" in a.hal[1] and "atas nama MF. Uji 'Azzam Al-Lengkap." in a.rapat and "Program Sarjana Program Studi Teknik Geodesi (PSPSTGD)" in a.rapat
        and "PSPSTGD memiliki Sebelas (11) SO" in a.rapat, "PDF: paragraf A. Deskripsi sesuai template (K2021: Sebelas (11) SO)")
    cek("Tabel 1. Ketercapaian skor mahasiswa untuk masing-masing CPL/SO" in a.rapat and "No SO Deskripsi Capaian Standar" in a.hal[1], "PDF: judul & kepala Tabel 1")
    server = cpl_server(LENGKAP, "S1-2021")
    cek(a.tabel_cpl() == {k: (i + 1, v, "70") for i, (k, v) in enumerate(sorted(server.items()))} and len(server) == 11, "PDF: Tabel 1 memuat 11 CPL, angkanya sama dengan server")
    cek("B. Hasil Asesmen" in a.teks and "terhadap Sebelas (11) CPL/ SO PSPSTGD ditunjukkan pada Gambar 1, Gambar 2 dan Gambar 3 berikut:" in a.rapat, "PDF: paragraf B. Hasil Asesmen")
    cek(all(x in a.rapat for x in ("Gambar 1. Radarchart ketercapaian Mahasiswa terhadap CPL/SO PSPSTGD", "Gambar 2. Barchart ketercapaian Mahasiswa terhadap PI PSPSTGD",
        "Gambar 3. Body of Knowledge kemampuan dan profil mahasiswa")), "PDF: keterangan Gambar 1–3")
    tanpa_spasi = re.sub(r"\s+", "", a.rapat)   # tabel lama begitu sempit sampai nama MK terpotong per suku kata
    cek("UjiPDFHidrografi" not in tanpa_spasi and "Matakuliah" not in tanpa_spasi, "PDF: tanpa tabel PI per mata kuliah yang berantakan")
    cek(all(f"CPL {x}" in a.rapat for x in "abcdefghijk") and all(re.search(rf"\b{x}\b", a.rapat) for x in ("a1", "e4", "g5", "k3")), "PDF: label radar (CPL a–k) & batang (a1–k…) terbaca sebagai teks")
    cek(all(x in a.rapat for x in ("Survei Hidrografi", "Penentuan Posisi Satelit", "Rekayasa Lepas Pantai", "Web GIS")) and "…" not in a.teks, "PDF: nama bidang & sub-bidang BoK utuh (tidak dipotong)")
    cek(all(71.5 <= x0 and x1 <= 525 and 70 <= y0 and y1 <= 772 for x0, y0, x1, y1 in a.kata), "PDF: semua teks di dalam margin 2,54 cm")
    cek("S1-2021" in a.info and "SIPORTO" in a.info, "PDF: kurikulum acuan tercatat di properti berkas")

    buka_mhs(p, LENGKAP, "S1-2026")
    _, path = unduh(p, p.locator(".mhs-head button", has_text="Unduh PDF"), 30000); a = satuan = Pdf(path)
    server = cpl_server(LENGKAP, "S1-2026")
    cek(a.tabel_cpl() == {k: (i + 1, v, "70") for i, (k, v) in enumerate(sorted(server.items()))} and len(server) == 10 and "Sepuluh (10) SO" in a.rapat, "PDF K2026: 10 CPL, angkanya sama dengan server")

    p.select_option(".filters select >> nth=0", "S2"); ready(p)
    buka_mhs(p, S2)
    cek(p.input_value(".mhs-head select") == "S2-2021", "ganti jenjang/mahasiswa: lensa kembali ke bawaan (S2-2021), bukan sisa pilihan S1")
    nama, path = unduh(p, p.locator(".mhs-head button", has_text="Unduh PDF"), 30000); a = Pdf(path)
    cek("Program Magister Program Studi TEKNIK GEOMATIKA" in a.hal[0] and "Departemen TEKNIK GEODESI" in a.hal[0] and "PMPSTGM memiliki Delapan (8) SO" in a.rapat, "PDF S2: sampul & paragraf Magister Teknik Geomatika (PMPSTGM)")
    cek(len(a.tabel_cpl()) == 8 and "undefined" not in a.teks and "null" not in a.teks, "PDF S2: 8 CPL tanpa deskripsi tetap rapi")
    cek("ditunjukkan pada Gambar 1 dan Gambar 2 berikut:" in a.rapat and "Gambar 3" not in a.rapat, "PDF S2: tanpa data BoK → tanpa Gambar 3")

    p.select_option(".filters select >> nth=0", "S1"); ready(p)
    buka_mhs(p, SEDIKIT, "S1-2026")
    nama, path = unduh(p, p.locator(".mhs-head button", has_text="Unduh PDF"), 30000); a = Pdf(path)
    t1 = a.tabel_cpl()
    cek(len(t1) == 10 and t1["a"][1] == "72.88" and all(v[1] == "–" for k, v in t1.items() if k not in "ac"), "PDF: CPL yang belum terukur ditulis –, bukan 0")
    kaki = p.locator("table.data tfoot").first.inner_text()
    cek(t1["c"][1] == cpl_server(SEDIKIT, "S1-2026")["c"] == "91.42" and "91,42" in kaki, f"pembulatan sama di PDF, layar & server (rerata 91,415 → 91,42; PDF {t1['c'][1]}, layar {kaki.split()[-10:]})")
    cek("KUSUMANINGRAT" in a.hal[0] and all(71.5 <= x0 and x1 <= 525 for x0, _, x1, _ in a.kata), "PDF: nama sangat panjang dibungkus di sampul")
    p.context.close()

    # ================================================== 9. PDF banyak mahasiswa dalam satu ZIP
    def buka_zip(path):
        z = zipfile.ZipFile(path); rusak = z.testzip()
        isi = {}
        for n in z.namelist():
            q = os.path.join(TMP, "zip_" + n.replace("/", "__")); open(q, "wb").write(z.read(n)); isi[n] = Pdf(q)
        return isi, rusak
    panel = lambda: p.locator("details.det")
    tblzip = lambda: panel().locator("button", has_text="Unduh PDF (ZIP)")
    saring = lambda label, nilai: panel().locator(".field", has_text=label).locator("select").select_option(nilai)
    p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")     # dosen biasa, sama seperti ekspor CSV
    p.goto(BASE + "#/mahasiswa"); ready(p)
    cek(panel().evaluate("e => e.open") and "Unduh banyak mahasiswa" in panel().inner_text(), "ZIP: panel unduh banyak terbuka saat belum ada mahasiswa yang dibuka")
    tblzip().click(); cek("Pilih mahasiswa" in toast(p), "ZIP: tanpa pilihan → diminta memilih dulu")
    saring("Angkatan", "2022"); p.wait_for_timeout(200)
    panel().locator("button", has_text="Pilih semua hasil saringan (3)").click()
    cek("3 mahasiswa terpilih" in panel().inner_text(), "ZIP: pilih semua hasil saringan (3 mahasiswa angkatan 2022)")
    shot(p, "14_zip_panel")
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path)
    print("  ", nama, f"{os.path.getsize(path)/1024:.0f} KB", list(isi))
    cek(nama == "Portofolio_Mahasiswa_S1_Angkatan_2022_K2026.zip" and rusak is None, "ZIP: nama memuat jenjang, angkatan & kurikulum; isi utuh (CRC cocok)")
    GANDA = "Portofolio_Mahasiswa_111111_NIM_22-111111-TL-11111.pdf"
    cek(sorted(isi) == sorted(["Portofolio_Mahasiswa_111111.pdf", GANDA, "Portofolio_Mahasiswa_333333.pdf"]), "ZIP: satu PDF per mahasiswa, dinamai NIU; NIU ganda tidak saling menimpa")
    cek(LENGKAP in isi["Portofolio_Mahasiswa_111111.pdf"].hal[0] and "22/111111/TL/11111" in isi[GANDA].hal[0], "ZIP: nama tanpa tambahan dipakai NIM dengan kelas terbanyak")
    cek(isi["Portofolio_Mahasiswa_111111.pdf"].teks == satuan.teks and not isi["Portofolio_Mahasiswa_111111.pdf"].raster, "ZIP: isi PDF sama persis dengan yang diunduh satuan")
    ringkas = p.locator(".swal2-popup").inner_text()
    cek("3 PDF" in ringkas and "NIU ganda" in ringkas and "22/111111/TL/11111" in ringkas, "ZIP: ringkasan menyebut jumlah PDF & NIU ganda")
    shot(p, "15_zip_ringkasan", False); swal_ok(p)

    N = db("select count(*) from siporto.mahasiswa s where jenjang = 'S1' and exists (select 1 from siporto.nilai_mahasiswa n where n.nim = s.nim)")[0][0]
    panel().locator("button", has_text="Kosongkan").click()
    saring("Angkatan", ""); p.wait_for_timeout(200)
    panel().locator("button", has_text="Pilih semua hasil saringan").click()
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path); swal_ok(p)
    cek(nama == "Portofolio_Mahasiswa_S1_K2026.zip" and len(isi) == N and {n.split("/")[0] for n in isi} == {"Angkatan_2021", "Angkatan_2022"}, "ZIP: beberapa angkatan → satu folder per angkatan")
    saring("Lensa kurikulum", "S1-2021")
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path); swal_ok(p)
    x = isi["Angkatan_2022/Portofolio_Mahasiswa_111111.pdf"]
    cek(nama == "Portofolio_Mahasiswa_S1_K2021.zip" and len(x.tabel_cpl()) == 11 and "Sebelas (11) SO" in x.rapat, "ZIP: lensa yang dipilih dipakai untuk semua PDF (K2021)")

    # S2: kurikulum bawaan berbeda per angkatan, dan mahasiswa tanpa nilai pada lensa terpilih
    p.select_option(".filters select >> nth=0", "S2"); ready(p)
    cek("0 mahasiswa terpilih" in panel().inner_text(), "ZIP: ganti jenjang mengosongkan pilihan")
    panel().locator("button", has_text="Pilih semua hasil saringan (3)").click()
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path)
    cpl = {n[-10:-4]: len(v.tabel_cpl()) for n, v in isi.items()}
    cek(nama == "Portofolio_Mahasiswa_S2.zip" and cpl == {"222222": 8, "444444": 8, "555555": 2}, f"ZIP otomatis: tiap mahasiswa memakai kurikulum bawaan angkatannya ({cpl})")
    cek(p.locator(".swal2-popup").count() == 0 and "3 PDF" in toast(p), "ZIP tanpa catatan: cukup pemberitahuan singkat")
    panel().locator("button", has_text="CPL (CSV)").click()
    cek("kurikulum bawaan" in toast(p), "CSV otomatis dengan kurikulum bawaan berbeda → diminta memilih lensa")
    saring("Lensa kurikulum", "S2-2026")
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path)
    ringkas = p.locator(".swal2-popup").inner_text(); swal_ok(p)
    cek(nama == "Portofolio_Mahasiswa_S2_K2026.zip" and len(isi) == 2 and "2 PDF" in ringkas and "Magister Kosong" in ringkas, "ZIP: mahasiswa tanpa nilai pada lensa itu dilewati & disebutkan")

    # galat jaringan pada satu mahasiswa → sisanya tetap jadi, yang gagal tetap terpilih untuk dicoba lagi
    p.select_option(".filters select >> nth=0", "S1"); ready(p)
    saring("Angkatan", "2022"); p.wait_for_timeout(200)
    panel().locator("button", has_text="Pilih semua hasil saringan (3)").click()
    putus = lambda r: r.abort() if "333333" in (r.request.post_data or "") else r.continue_()
    p.context.route("**/rpc/portofolio_mahasiswa", putus)
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path)
    ringkas = p.locator(".swal2-popup").inner_text(); swal_ok(p)
    cek(len(isi) == 2 and "1 gagal" in ringkas and "22/333333/TK/33333" in ringkas and "1 mahasiswa terpilih" in panel().inner_text(), "ZIP: yang gagal disebutkan dan tetap terpilih")
    p.context.unroute("**/rpc/portofolio_mahasiswa", putus)
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path)
    cek(list(isi) == ["Portofolio_Mahasiswa_333333.pdf"], "ZIP: coba lagi hanya untuk yang gagal")
    p.context.close()

    # "Mulai angkatan" diisi untuk semua kurikulum: angkatan yang lebih tua dari semuanya memakai kurikulum tertua, halaman tidak rusak
    db("update siporto.kurikulum set angkatan_mulai = case id when 'S1-2021' then 2022 else 2026 end where jenjang = 'S1'")
    p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
    p.goto(BASE + "#/mahasiswa"); ready(p)
    cek("Bawaan · Kurikulum 2021" in panel().locator(".field", has_text="Lensa kurikulum").inner_text(), "Mulai angkatan diatur per kurikulum: pilihan Bawaan mengikuti (Kurikulum 2021 untuk angkatan 2021–2022)")
    panel().locator("button", has_text="Pilih semua hasil saringan").click()
    nama, path = unduh(p, tblzip(), 60000); isi, rusak = buka_zip(path); swal_ok(p)
    cek(nama == "Portofolio_Mahasiswa_S1_K2021.zip" and len(isi) == N, "ZIP: angkatan tanpa kurikulum bawaan tetap mendapat PDF (kurikulum tertua)")
    buka_mhs(p, "21/000001/TK/00001")
    cek(p.input_value(".mhs-head select") == "S1-2021", "halaman mahasiswa: angkatan tanpa kurikulum bawaan → kurikulum tertua")
    p.context.close()
    db("update siporto.kurikulum set angkatan_mulai = null where jenjang = 'S1'")

    # kemajuan & batal (jaringan diperlambat)
    p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
    p.add_init_script("""const f = window.fetch; window.fetch = (...a) => String((a[0] && a[0].url) || a[0]).includes('/rpc/portofolio_mahasiswa') ? new Promise((r) => setTimeout(r, 1200)).then(() => f(...a)) : f(...a);""")
    unduhan = []; p.on("download", lambda d: unduhan.append(d.suggested_filename))
    p.goto(BASE + "#/mahasiswa"); ready(p)
    panel().locator("button", has_text="Pilih semua hasil saringan").click(); tblzip().click()
    p.wait_for_selector("#dialog[open] progress", timeout=5000)
    teks = p.locator("#dialog").inner_text()
    cek(f"0 dari {N} mahasiswa" in teks and "Batalkan" in teks, f"ZIP: jendela kemajuan (0 dari {N}) dengan tombol Batalkan")
    p.wait_for_function("document.querySelector('#dialog progress').value >= 1", timeout=8000); shot(p, "16_zip_kemajuan", False)
    p.locator("#dialog button", has_text="Batalkan").click()
    p.wait_for_function("!document.querySelector('#dialog').open", timeout=5000)
    cek("dibatalkan" in toast(p).lower() and not unduhan and f"{N} mahasiswa terpilih" in panel().inner_text(), "ZIP: dibatalkan → tidak ada berkas yang diunduh, pilihan tetap")
    p.context.close()
    p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta", 390, 844)
    p.goto(BASE + "#/mahasiswa"); ready(p)
    lebar = p.evaluate("document.documentElement.scrollWidth")
    cek(lebar <= 392, f"ZIP: panel muat di ponsel (scrollWidth {lebar})"); shot(p, "17_zip_ponsel")
    p.context.close()
    # ================================================== 10. unggah nilai: NIM belum dikenal tetapi mirip mahasiswa tercatat
    p = page_as(br, "dosenlain@ugm.ac.id", "Dosen Lain")
    dlg = p.locator("#dialogBesar"); baris_nim = p.locator("#dialogBesar fieldset"); terapkan = p.locator("#dialogBesar .dlg-foot .btn-primary")
    kartu = p.locator("#app .card", has=p.locator("h2", has_text="Nilai mahasiswa"))
    mhs_mk = lambda nim: db("select count(distinct portofolio_id) from siporto.nilai_mahasiswa where nim = %s", nim)[0][0]
    nim_kelas = lambda kelas: [x[0] for x in db("select distinct nm.nim from siporto.nilai_mahasiswa nm join siporto.portofolio x on x.id = nm.portofolio_id join siporto.penawaran w on w.id = x.penawaran_id "
        "join siporto.mata_kuliah m on m.id = w.mk_id where m.kode = 'UJI211102' and w.semester = '2026-1' and x.kelas = %s order by 1", kelas)]

    def buat_kelas(kelas):
        go(p, "#/buat")
        p.select_option("#app select >> nth=1", p.evaluate("[...document.querySelectorAll('#app select')[1].options].find(o => o.text.includes('UJI211102')).value")); p.wait_for_timeout(300)
        p.select_option("#app select >> nth=2", kelas)
        unggah(p, p.locator("button", has_text="Muat template"), tpl); toast(p)

    def unggah_nilai(*rows):
        isi = "No;NIM;Nama;Tugas_1/a2;UAS_1/a2\n" + "".join(f"{i};{r}\n" for i, r in enumerate(rows, 1))
        unggah(p, p.locator("button", has_text="2. Unggah nilai"), tulis("nilai_nim.csv", isi))
        z = p.inner_text("#toastZone"); p.evaluate("document.getElementById('toastZone').replaceChildren()"); return z

    p.goto(BASE); ready(p); buat_kelas("B")
    z = unggah_nilai("21/000001/TK/00001;Mhs Satu;80;90", "22/000002/tk/00002;Mhs Dua;70;75", "21/000055/TK/00005;Mhs Lima Saja;60;65",
                     "26/700001/TK/70001;Orang Baru;50;55", "21/000077/TK/00003;Bukan Siapa;40;45")
    cek("5 mahasiswa terbaca" in z and dlg.evaluate("d => d.open") and baris_nim.count() == 3, "NIM mirip: setelah unggah muncul dialog dengan 3 NIM yang perlu diperiksa")
    teks = dlg.inner_text(); satu = baris_nim.nth(0).inner_text()
    cek("Orang Baru" not in teks and "Mhs Satu" not in teks, "NIM mirip: mahasiswa baru yang tidak mirip siapa pun & NIM yang dikenal tidak ditanyakan")
    cek(all(x in satu for x in ("22/000002/TK/00002", "Mhs Dua", "21/000002/TK/00002", f"{mhs_mk('21/000002/TK/00002')} mata kuliah")), "NIM mirip: NIM di file, NIM tercatat, dan jumlah MK-nya ditampilkan")
    cek(baris_nim.nth(0).locator("mark").all_inner_texts() == ["21"] and baris_nim.nth(1).locator("mark").all_inner_texts() == ["000005"], "NIM mirip: bagian NIM yang berbeda disorot")
    cek("nama berbeda" in baris_nim.nth(2).inner_text() and "nama berbeda" not in satu, "NIM mirip: ditandai bila nama yang tercatat berbeda")
    cek(terapkan.is_disabled() and dlg.locator("input:checked").count() == 0, "NIM mirip: tidak ada pilihan bawaan; Terapkan menunggu semua dipilih")
    shot(p, "18_nim_mirip", False)
    p.keyboard.press("Escape"); p.wait_for_timeout(200)
    cek(not dlg.evaluate("d => d.open") and "3 NIM perlu diperiksa" in kartu.inner_text() and "5 mahasiswa" in kartu.inner_text(), "NIM mirip: dialog ditutup → nilai tetap terbaca, peringatan tertinggal di kartu")
    p.wait_for_timeout(500); p.reload(); ready(p)
    cek("3 NIM perlu diperiksa" in kartu.inner_text(), "NIM mirip: peringatan tetap ada setelah halaman dimuat ulang (ikut draf)"); p.evaluate("document.getElementById('toastZone').replaceChildren()")
    simpan_btn = p.locator(".savebar .btn-primary")
    simpan_btn.click(); p.wait_for_selector("#dialogBesar[open]", timeout=5000)
    cek(not p.locator("#dialog").evaluate("d => d.open"), "NIM mirip: menyimpan → ditanya lagi sebelum konfirmasi simpan")
    dlg.locator(".dlg-foot button", has_text="Batal simpan").click()
    cek("Belum disimpan" in toast(p) and nim_kelas("B") == [], "NIM mirip: batal → portofolio belum tersimpan")
    kartu.locator("button", has_text="Periksa NIM").click(); p.wait_for_selector("#dialogBesar[open]", timeout=5000)
    dlg.locator("button", has_text="yang namanya sama").click()
    cek(dlg.locator("input:checked").count() == 2 and terapkan.is_disabled(), "NIM mirip: pilih sekaligus hanya untuk yang namanya sama")
    baris_nim.nth(2).locator("label", has_text="Tetap pakai").click()
    terapkan.click(); z = toast(p)
    cek("2 NIM diganti" in z and "perlu diperiksa" not in kartu.inner_text(), "NIM mirip: Terapkan → " + z)
    kartu.locator("button", has_text="Lihat nilai").click(); p.wait_for_selector("#dialogBesar[open]")
    cek(dlg.locator("tbody tr").all_inner_texts()[1:3] == ["21/000002/TK/00002\tMhs Dua\t70\t75", "21/000005/TK/00005\tMhs Lima\t60\t65"], "NIM mirip: NIM & nama mengikuti yang tercatat, nilainya tidak berubah")
    dlg.locator(".dlg-x").click(); p.wait_for_timeout(600)
    p.reload(); ready(p)
    simpan_btn.click(); p.wait_for_selector("#dialog[open]", timeout=5000)
    cek(not dlg.evaluate("d => d.open"), "NIM mirip: pilihan \"Tetap pakai\" diingat bersama draf (tidak ditanya lagi)")
    dlg_ok(p); swal_ok(p); ready(p)
    cek(nim_kelas("B") == ["21/000001/TK/00001", "21/000002/TK/00002", "21/000005/TK/00005", "21/000077/TK/00003", "26/700001/TK/70001"], "NIM mirip: tersimpan dengan NIM yang dipilih")
    cek(db("select count(*) from siporto.mahasiswa where nim in ('22/000002/TK/00002','21/000055/TK/00005')")[0][0] == 0, "NIM mirip: NIM salah ketik tidak tercatat sebagai mahasiswa baru")

    # NIM tercatat sudah ada di file yang sama; dua baris memilih NIM yang sama; nilai melebihi maksimal lebih dulu
    buat_kelas("C")
    unggah_nilai("21/000001/TK/00001;Mhs Satu;120;90", "22/000001/TK/00001;Mhs Satu;70;75", "22/000003/TK/00003;Mhs Tiga;60;65", "21/000003/TL/00003;Mhs Tiga;50;55")
    cek("melebihi maksimal" in p.locator(".swal2-popup").inner_text() and not dlg.evaluate("d => d.open"), "NIM mirip: peringatan nilai melebihi maksimal tampil lebih dulu, tidak bertumpuk")
    swal_ok(p); p.wait_for_selector("#dialogBesar[open]", timeout=5000)
    cek(baris_nim.nth(0).locator("input").first.is_disabled() and "sudah ada di baris lain" in baris_nim.nth(0).inner_text(), "NIM mirip: NIM tercatat yang sudah ada di file tidak bisa dipilih")
    baris_nim.nth(0).locator("label", has_text="Tetap pakai").click()
    dlg.locator("button", has_text="yang namanya sama").click(); terapkan.click(); p.wait_for_timeout(200)
    cek(dlg.evaluate("d => d.open") and "21/000003/TK/00003 dipakai untuk 2 baris" in dlg.inner_text(), "NIM mirip: satu NIM tidak bisa dipakai dua baris")
    baris_nim.nth(2).locator("label", has_text="Tetap pakai").click(); terapkan.click()
    cek("1 NIM diganti" in toast(p) and not dlg.evaluate("d => d.open"), "NIM mirip: setelah diperbaiki bisa diterapkan")
    unggah_nilai("22/000002/TK/00002;Mhs Dua;70;75"); p.keyboard.press("Escape")
    kartu.locator("button", has_text="Periksa NIM").click(); p.wait_for_selector("#dialogBesar[open]", timeout=5000)
    baris_nim.nth(0).locator("label", has_text="Ganti dengan").click(); terapkan.click(); p.wait_for_timeout(300)
    cek(p.locator(".toast").all_inner_texts() == ["1 NIM diganti dengan yang sudah tercatat."], "NIM mirip: diterapkan dari kartu → satu pemberitahuan saja"); toast(p)
    unggah_nilai("22/000002/TK/00002;Mhs Dua;70;75"); p.keyboard.press("Escape")
    db("insert into siporto.mahasiswa (nim, nama, jenjang) values ('22/000002/TK/00002', 'Mhs Dua', 'S1'); insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai) select id, '22/000002/TK/00002', 'a1', 70 from siporto.portofolio limit 1")
    kartu.locator("button", has_text="Periksa NIM").click()
    cek("Semua NIM sudah sesuai" in toast(p) and "perlu diperiksa" not in kartu.inner_text() and not dlg.evaluate("d => d.open"), "NIM mirip: NIM-nya sudah tercatat sementara itu → peringatan hilang")
    db("delete from siporto.nilai_mahasiswa where nim = '22/000002/TK/00002'; delete from siporto.mahasiswa where nim = '22/000002/TK/00002'")

    # dua orang seangkatan bernama hampir sama: pilih sekaligus tidak menebak, dosen memilih sendiri
    db("insert into siporto.mahasiswa (nim, nama, jenjang) values ('23/111222/TK/33344', 'Rangga Uji Pratama Wijaya', 'S1'), ('23/111333/TK/33355', 'Rangga Uji Pratama', 'S1'); "
       "insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai) select x.id, v.nim, 'a1', 70 from (select id from siporto.portofolio limit 1) x cross join (values ('23/111222/TK/33344'), ('23/111333/TK/33355')) v(nim)")
    unggah_nilai("23/111999/TK/33999;Rangga Uji Pratama;70;75", "22/000001/TK/00001;Mhs Satu;60;65", "22/000002/TK/00002;Mhs Dua;60;65")
    cek(baris_nim.nth(0).locator("input").count() == 3 and "untuk 2 mahasiswa" in dlg.locator("button", has_text="yang namanya sama").inner_text(), "NIM mirip: dua calon bernama sama ditampilkan keduanya")
    dlg.locator("button", has_text="yang namanya sama").click()
    cek(baris_nim.nth(0).locator("input:checked").count() == 0 and dlg.locator("input:checked").count() == 2 and terapkan.is_disabled(), "NIM mirip: pilih sekaligus melewati baris yang calonnya lebih dari satu")
    p.keyboard.press("Escape")
    db("delete from siporto.nilai_mahasiswa where nim like '23/111%%'; delete from siporto.mahasiswa where nim like '23/111%%'")

    # pemeriksaan tidak berjalan (jaringan putus / migrasi belum dijalankan): unggah & simpan tetap bisa
    p.route("**/rpc/cek_nim", lambda r: r.abort())
    z = unggah_nilai("22/000002/TK/00002;Mhs Dua;70;75")
    cek("1 mahasiswa terbaca" in z and "NIM belum bisa diperiksa" in z and not dlg.evaluate("d => d.open"), "NIM mirip: pemeriksaan gagal → diberi tahu, unggahan tetap diterima")
    simpan_btn.click(); p.wait_for_selector("#dialog[open]", timeout=5000)
    cek("Simpan portofolio?" in p.inner_text("#dialog"), "NIM mirip: pemeriksaan gagal tidak menghalangi menyimpan")
    p.locator("#dialog .btn-outline").click(); p.unroute("**/rpc/cek_nim")
    p.set_viewport_size({"width": 390, "height": 844})
    unggah_nilai("22/999989/TK/99999;Mahasiswa Satu;70;75", "21/000055/TK/00003;Raden Mas Mahasiswa Dengan Nama Yang Sangat Panjang Sekali;60;65")
    cek("Belum punya nilai di SIPORTO · terdaftar di data mahasiswa MyDTGD" in baris_nim.nth(0).inner_text(), "NIM mirip: mahasiswa yang baru ada di data induk juga dikenali")
    cek(dlg.evaluate("d => d.open && d.querySelector('.dlg-body').scrollWidth <= d.clientWidth") and p.evaluate("document.documentElement.scrollWidth") <= 392, "NIM mirip: dialog muat di ponsel")
    shot(p, "19_nim_mirip_ponsel", False)
    p.keyboard.press("Escape"); p.set_viewport_size({"width": 1366, "height": 900})

    # ================================================== 11. unggah nilai: NIM sudah dikenal tetapi namanya di file berbeda
    nama_db = lambda nim: db("select nama from siporto.mahasiswa where nim = %s", nim)[0][0]
    pilih = lambda i, teks: baris_nim.nth(i).locator("label", has_text=teks).click()

    def lihat_nilai():
        kartu.locator("button", has_text="Lihat nilai").click(); p.wait_for_selector("#dialogBesar[open]")
        isi = [x.replace("\t", " | ") for x in dlg.locator("tbody tr").all_inner_texts()]; dlg.locator(".dlg-x").click(); p.wait_for_timeout(200); return isi

    buat_kelas("D")
    unggah_nilai("21/000001/TK/00001;Mhs Dua;80;90", "21/000002/TK/00002;Mhs Satu;70;75", "21/000003/TK/00003;Nama Tak Dikenal;60;65",
                 "22/000005/TK/00005;Mhs Lima;50;55", "26/700001/TK/70001;Orang B.;40;45")
    teks = dlg.inner_text(); satu = baris_nim.nth(0).inner_text()
    cek(dlg.evaluate("d => d.open") and baris_nim.count() == 4 and dlg.locator("h3").all_inner_texts() == ["Nama di file berbeda dari pemilik NIM", "NIM belum dikenal, tetapi mirip"], "nama berbeda: satu dialog, dua bagian; nama berbeda lebih dulu")
    cek("tercatat atas nama Mhs Satu" in satu and "Ganti NIM dengan 21/000002/TK/00002 Mhs Dua" in satu and "Pakai nama tercatat Mhs Satu" in satu and "Perbarui nama tercatat jadi Mhs Dua" in satu
        and f"Nama di file sudah benar, NIM-nya yang keliru. Tercatat di {mhs_mk('21/000002/TK/00002')} mata kuliah" in satu, "nama berbeda: nama tercatat dan tiga pilihan ditampilkan")
    cek("Ganti NIM" not in baris_nim.nth(2).inner_text() and "Orang B" not in teks, "nama berbeda: tanpa saran NIM bila namanya tidak dikenal; nama yang hanya disingkat tidak ditanyakan")
    cek("3 dari 5 nama tidak cocok" in teks and "bergeser" in teks, "nama berbeda: banyak yang tidak cocok → kemungkinan kolom bergeser disebutkan")
    cek(dlg.locator("input:disabled").count() == 0 and terapkan.is_disabled() and dlg.locator("input:checked").count() == 0, "nama berbeda: NIM baris lain yang juga ditanyakan boleh dipilih; tanpa pilihan bawaan")
    shot(p, "20_nama_berbeda", False)
    pilih(0, "Ganti NIM"); pilih(1, "Pakai nama tercatat"); pilih(2, "Pakai nama tercatat"); pilih(3, "Ganti dengan"); terapkan.click(); p.wait_for_timeout(200)
    cek(dlg.evaluate("d => d.open") and "21/000002/TK/00002 dipakai untuk 2 baris" in dlg.inner_text() and dlg.locator("[role=alert]").is_visible(), "nama berbeda: pilihan yang membuat NIM ganda ditolak")
    pilih(1, "Ganti NIM"); terapkan.click(); z = toast(p)
    cek(z == "3 NIM diganti dengan yang sudah tercatat, 1 nama mengikuti yang tercatat.", "nama berbeda: Terapkan → " + z)
    cek(lihat_nilai() == ["21/000002/TK/00002 | Mhs Dua | 80 | 90", "21/000001/TK/00001 | Mhs Satu | 70 | 75", "21/000003/TK/00003 | Mhs Tiga | 60 | 65", "21/000005/TK/00005 | Mhs Lima | 50 | 55", "26/700001/TK/70001 | Orang B. | 40 | 45"],
        "nama berbeda: dua baris yang tertukar bisa dibetulkan di dialog; nilai tetap di barisnya")
    simpan_btn.click(); p.wait_for_selector("#dialog[open]", timeout=5000); dlg_ok(p); swal_ok(p); ready(p)
    cek(len(nim_kelas("D")) == 5 and [nama_db(x) for x in ("21/000001/TK/00001", "21/000002/TK/00002", "21/000003/TK/00003", "26/700001/TK/70001")] == ["Mhs Satu", "Mhs Dua", "Mhs Tiga", "Orang Baru"],
        "nama berbeda: tersimpan; nama tercatat tidak berubah, juga tidak dipendekkan nama yang disingkat")

    buat_kelas("C")
    unggah_nilai("21/000003/TK/00003;Nama Tak Dikenal;60;65"); p.keyboard.press("Escape"); p.wait_for_timeout(150)
    cek("1 NIM perlu diperiksa. Sudah tercatat atas nama lain." in kartu.inner_text(), "nama berbeda: ditutup dulu → peringatan di kartu")
    p.route("**/rpc/cek_n*", lambda r: r.abort()); kartu.locator("button", has_text="Periksa NIM").click(); p.wait_for_timeout(400)
    cek("NIM belum bisa diperiksa" in p.inner_text("#toastZone") and dlg.evaluate("d => d.open") and baris_nim.count() == 1, "nama berbeda: pemeriksaan ulang gagal → daftar terakhir tetap ditanyakan, tidak hilang")
    p.unroute("**/rpc/cek_n*"); toast(p)
    pilih(0, "Perbarui nama tercatat"); terapkan.click()
    cek("1 nama tercatat diperbarui saat disimpan" in toast(p) and nama_db("21/000003/TK/00003") == "Mhs Tiga", "nama berbeda: memilih memperbarui nama tercatat (belum berubah sebelum disimpan)")
    p.wait_for_timeout(500); p.reload(); ready(p)
    simpan_btn.click(); p.wait_for_selector("#dialog[open]", timeout=5000)
    cek(not dlg.evaluate("d => d.open"), "nama berbeda: pilihan itu diingat bersama draf"); dlg_ok(p); swal_ok(p); ready(p)
    cek(nama_db("21/000003/TK/00003") == "Nama Tak Dikenal", "nama berbeda: nama tercatat diperbarui sesuai pilihan dosen")
    db("update siporto.mahasiswa set nama = 'Mhs Tiga' where nim = '21/000003/TK/00003'")

    # kolom nama bergeser satu baris; pilih sekaligus
    buat_kelas("IUP")
    geser = ("21/000001/TK/00001;Mhs Dua;10;11", "21/000002/TK/00002;Mhs Tiga;20;21", "21/000003/TK/00003;Mhs Lima;30;31", "21/000005/TK/00005;Mhs Satu;40;41", "26/700001/TK/70001;Orang Baru;50;51")
    unggah_nilai(*geser)
    terpilih = lambda: [x.split("\n")[0] for x in dlg.locator("label", has=p.locator("input:checked")).all_inner_texts()]
    dlg.locator("button", has_text="Pakai nama tercatat (4)").click()
    cek(terpilih() == [f"Pakai nama tercatat {x}" for x in ("Mhs Satu", "Mhs Dua", "Mhs Tiga", "Mhs Lima")] and terapkan.is_enabled(), "kolom bergeser: pakai nama tercatat untuk semua")
    dlg.locator("button", has_text="Perbarui nama tercatat (4)").click(); terapkan.click(); p.wait_for_selector("#dialog[open]", timeout=5000)
    cek("4 nama tercatat" in p.inner_text("#dialog") and "SIMASTER" in p.inner_text("#dialog"), "kolom bergeser: memperbarui banyak nama sekaligus diminta konfirmasi")
    p.locator("#dialog .btn-outline").click(); p.wait_for_timeout(200)
    cek(dlg.evaluate("d => d.open"), "kolom bergeser: konfirmasi dibatalkan → kembali ke dialog")
    dlg.locator("button", has_text="Ganti NIM sesuai nama (4)").click(); terapkan.click()
    cek("4 NIM diganti" in toast(p) and lihat_nilai() == ["21/000002/TK/00002 | Mhs Dua | 10 | 11", "21/000003/TK/00003 | Mhs Tiga | 20 | 21", "21/000005/TK/00005 | Mhs Lima | 30 | 31", "21/000001/TK/00001 | Mhs Satu | 40 | 41", "26/700001/TK/70001 | Orang Baru | 50 | 51"],
        "kolom bergeser: NIM dipasangkan ulang menurut nama")
    unggah_nilai("21/000001/TK/00001;Mhs Satu;10;11", "21/000002/TK/00002;Mhs Satu;20;21")
    cek(baris_nim.count() == 1 and baris_nim.nth(0).locator("input").first.is_disabled() and "sudah ada di baris lain" in baris_nim.nth(0).inner_text() and "dari 2 nama" not in dlg.inner_text(), "nama berbeda: NIM di baris yang sudah benar tidak bisa dipakai lagi; satu-dua baris tidak dianggap kolom bergeser")
    p.keyboard.press("Escape"); p.set_viewport_size({"width": 390, "height": 844}); unggah_nilai(*geser)
    cek(dlg.evaluate("d => d.open && d.querySelector('.dlg-body').scrollWidth <= d.clientWidth") and p.evaluate("document.documentElement.scrollWidth") <= 392, "nama berbeda: dialog muat di ponsel")
    shot(p, "21_nama_berbeda_ponsel", False)
    p.context.close()
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("GALAT BROWSER:"); [print(" ", e) for e in errors]; sys.exit(1)
print("SEMUA UJI UI SIPORTO LULUS")
