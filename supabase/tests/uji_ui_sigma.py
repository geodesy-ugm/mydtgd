"""Uji UI SIGMA v2 (Chrome headless) terhadap emulator PostgREST lokal (tests/uji_ui_sigma.sh).
Alur: superadmin (beranda, database + filter + ubah + tambah + impor CSV, kategori Kolega Luar Negeri [impor, pindah, formulir,
kelompok kirim terpisah], jarak tata letak, berhenti berlangganan, penyusun newsletter + pembersih HTML, kirim broadcast + hitung penerima, riwayat berhalaman + rincian, kelola token & pengaturan) → THL krishna (hanya-baca data,
membuat & mengirim newsletter, tanpa Kelola/CSV) → dosen tanpa akses → tanpa sesi → tautan lama dashboard.html → halaman publik
berhenti berlangganan (formulir & token) → ponsel 390 px → pratinjau "Lihat sebagai pengirim".
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

ROOT = "http://localhost:8787/"
BASE = ROOT + "sigma/"
OUT = "/home/claude/shots_sigma/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []
SU, THL = "calvin.wijaya@mail.ugm.ac.id", "krishna.dut2002@mail.ugm.ac.id"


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
    p.on("response", lambda r: r.status == 404 and "/sigma/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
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
    p.wait_for_selector(".toast", timeout=10000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    p.wait_for_timeout(500)
    return t


def go(p, hash_):
    p.evaluate(f"location.hash = {json.dumps(hash_)}"); ready(p)


def buka(p, hash_="#/"):
    p.goto(BASE + hash_); ready(p)


def jarak_paging(p):
    """Jarak (px) dari tombol/pilihan paging ke tepi bawah kartu tabel. Dulu 0 (menempel)."""
    return p.evaluate("""() => { const k = document.querySelector('#app .kartu-tabel'), g = k && k.querySelector('.pager'); if (!g) return -1;
      const bawah = Math.max(...[...g.querySelectorAll('button, select')].map((e) => e.getBoundingClientRect().bottom));
      return Math.round(k.getBoundingClientRect().bottom - bawah); }""")


def melebar(p, sel):
    """Isi elemen lebih lebar daripada elemennya (terpotong / bergulir mendatar)?"""
    return p.evaluate("(s) => { const e = document.querySelector(s); return e.scrollWidth > e.clientWidth + 1; }", sel)


def setuju(p, teks=None):
    d = p.locator("#dialog")
    d.wait_for(state="visible")
    if teks: cek(teks in d.inner_text(), f"dialog memuat “{teks}”")
    d.locator(".dlg-foot .btn").last.click(); p.wait_for_timeout(400)


with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ================================================================== superadmin
    p = page_as(br, SU, "Calvin Wijaya")
    buka(p)
    t = p.locator("#app").inner_text()
    cek("3.242" in t and "1.401" in t and "282" in t and "265" in t, "beranda: total alumni 3.242, bisa dikirimi 1.401, mitra 282, pengguna 265")
    cek("Kelola" in p.locator("#mainNav").inner_text(), "superadmin melihat menu Kelola")
    cek(p.locator(".peta").count() == 1 and "lokasi terisi 32" in t, "peta sebaran + jumlah alumni berlokasi")
    p.wait_for_selector(".peta svg.choro path.prov", timeout=10000)
    cek(p.locator(".choro path.prov").count() == 33 and p.locator(".choro path.prov:not(.kosong)").count() >= 9, "choropleth: 33 provinsi, provinsi beralumni berwarna")
    jkt = p.evaluate("""() => [...document.querySelectorAll('.choro path.prov')].map(e => e.getAttribute('fill'))""")
    cek(len(set(jkt)) >= 3, "choropleth: beberapa kelas warna (makin gelap makin banyak)")
    p.locator(".choro path.prov:not(.kosong)").first.hover(); p.wait_for_timeout(200)
    cek(p.locator("#tip").is_visible() and "Alumni" in p.locator("#tip").inner_text(), "tooltip provinsi pada peta")
    p.mouse.move(5, 5); p.wait_for_timeout(150)
    cek(p.locator(".brand small").is_visible() and "Teknik Geodesi" in p.locator(".brand small").inner_text(), "subjudul di bawah SIGMA tampil")
    cek("Pengirim GAS belum dihubungkan" in t, "status GAS: belum dihubungkan")
    cek(p.locator(".donut .seg").count() >= 2, "donut kualitas data")
    p.locator(".donut-box .lg").first.hover(); p.wait_for_timeout(200)
    cek(p.locator("#tip").is_visible(), "tooltip grafik interaktif")
    shot(p, "01_beranda")

    # ---- database alumni
    go(p, "#/data/alumni")
    cek("dari 3242" in p.locator("#app .pager").inner_text(), "database alumni: 3242 baris (paging .range() tanpa duplikat)")
    cek(jarak_paging(p) >= 12, f"tata letak: paging berjarak {jarak_paging(p)} px dari tepi bawah kartu")
    p.locator(".tagbar .chip", has_text="Email bermasalah").click(); p.wait_for_timeout(200)
    cek(p.locator("#app table.data tbody tr").count() == 3, "filter Email bermasalah → 3 baris")
    p.locator(".tagbar .chip", has_text="Semua").click()
    p.locator("input[type=search]").fill("Hasjimy"); p.wait_for_timeout(600)
    cek(p.locator("#app table.data tbody tr").count() == 1, "cari nama")
    p.locator("#app table.data tbody tr").first.click()
    dlg = p.locator("#dialogBesar"); dlg.wait_for(state="visible")
    dlg.locator("input[list=dlProv]").fill("diy")
    dlg.locator("input[type=email]").fill("hasjimy.uji@gmail.com")
    dlg.locator(".dlg-foot .btn-primary").click()
    cek("Tersimpan" in toast(p), "admin mengubah alumni (email + lokasi)")
    cek(db("select lokasi, email from sigma.alumni where nama = 'Hasjimy Masidin'")[0] == ("Daerah Istimewa Yogyakarta", "hasjimy.uji@gmail.com"), "lokasi 'diy' → provinsi baku")
    p.locator(".page-head .btn-primary", has_text="Tambah").click()
    dlg.wait_for(state="visible")
    dlg.locator(".field", has_text="Nama lengkap").locator("input").fill("Alumni Baru UI")
    dlg.locator("input[type=email]").fill("salah@gmail,com")
    dlg.locator(".dlg-foot .btn-primary").click()
    cek("tidak valid" in toast(p), "email salah ditolak di formulir")
    dlg.locator("input[type=email]").fill("alumni.baru@ugm.ac.id")
    dlg.locator(".dlg-foot .btn-primary").click()
    cek("Tersimpan" in toast(p), "tambah alumni")
    # impor CSV
    csv = "/tmp/impor_sigma.csv"
    open(csv, "w").write("NIU;Nama;Tahun Masuk;Tahun Lulus;Email;Lokasi\n900001;Impor Satu;2015;2019;impor.satu@gmail.com;Jawa Timur\n900002;Impor Dua;2016;2020;dua@gmail,com;\n")
    p.locator(".page-head .btn", has_text="Impor CSV").click()
    dlg.wait_for(state="visible")
    dlg.locator("input[type=file]").set_input_files(csv); p.wait_for_timeout(500)
    cek("2 baris terbaca" in dlg.inner_text() and "1 email formatnya salah" in dlg.inner_text(), "pratinjau impor CSV (pemisah ;) + peringatan email")
    cek("1 baru" not in dlg.inner_text() and "2 baru, 0 sudah ada" in dlg.inner_text(), "pratinjau impor: jumlah baris baru / sudah ada")
    f = p.evaluate("""() => { const e = document.querySelector('#dialogBesar input[type=file]'), s = getComputedStyle(e), b = getComputedStyle(e, '::file-selector-button');
      return [parseFloat(s.paddingTop), parseFloat(s.paddingBottom), parseFloat(b.height), e.getBoundingClientRect().height]; }""")
    cek(f[0] == f[1] >= 6 and f[2] >= 30 and f[3] >= f[2] + 12, f"tata letak: tombol pilih berkas tidak menempel tepi kotak {f}")
    cek(not melebar(p, "#dialogBesar .dlg-body"), "tata letak: isi dialog impor tidak melebar/terpotong")
    shot(p, "02_impor_csv", full=False)
    dlg.locator(".dlg-foot .btn-primary").click()
    setuju(p, "2 ditambah")
    cek(db("select count(*) from sigma.alumni where niu in ('900001','900002')")[0][0] == 2, "impor CSV tersimpan")
    shot(p, "03_data_alumni")
    with p.expect_download() as d:
        p.locator(".toolbar .btn", has_text="CSV").click()
    cek(d.value.suggested_filename.startswith("SIGMA_alumni_"), "admin mengunduh CSV")

    go(p, "#/data/pengguna")
    cek(p.locator("th", has_text="Kelompok survei").count() == 1 and "S1 - Tracer Study" in p.locator("#app").inner_text(), "pengguna lulusan: kolom kelompok survei")
    go(p, "#/data/mitra")
    cek("dari 282" in p.locator("#app .pager").inner_text(), "mitra 282")

    # ---- kategori Kolega Luar Negeri: CSV "Umum" tercampur → dipindah lewat impor ulang → terpisah saat kirim
    kolega = "/tmp/impor_kolega.csv"
    open(kolega, "w", encoding="utf-8-sig", newline="").write("Kategori;Nama;Email;Lingkup Wilayah;Lokasi Spesifik;Rekomendasi Program;Nama PIC;Jabatan PIC\r\n"
        "Umum;Prof. Uji Jürgen;juergen@uni-uji.example.de;Luar Negeri;Uji Universität;;;\r\nUmum;Dr. Uji Dua;dua@uji.example.edu.au;Luar Negeri;Uji University;;;\r\n"
        "Umum;Prof. Uji Tiga;tiga@uji.example.jp;;Uji Daigaku;;;\r\n")
    pil = lambda label: p.locator("#app .toolbar .field", has_text=label).locator("select")
    def impor_mitra(berkas, kategori=None, timpa=False):
        p.locator(".page-head .btn", has_text="Impor CSV").click(); dlg.wait_for(state="visible")
        dlg.locator("input[type=file]").set_input_files(berkas); p.wait_for_timeout(400)
        if kategori: dlg.locator("select").select_option(kategori)
        if timpa: dlg.locator("input[type=checkbox]").check()
        p.wait_for_timeout(150)
        return dlg.inner_text()
    t = impor_mitra(kolega)
    cek("3 baru, 0 sudah ada" in t and not melebar(p, "#dialogBesar .dlg-body"), "impor mitra: 3 baru; tabel pratinjau lebar bergulir di bingkainya sendiri")
    dlg.locator(".dlg-foot .btn-primary").click(); setuju(p, "3 ditambah"); ready(p)
    pil("Lingkup").select_option("Luar Negeri"); p.wait_for_timeout(250)
    cek("dari 3" in p.locator("#app .pager").inner_text() and p.locator("#app table.data tbody tr", has_text="Kolega").count() == 0,
        "sebelum dipisah: baris CSV tercampur dengan kontak lain di Luar Negeri")
    t = impor_mitra(kolega, "Kolega Luar Negeri")
    cek("0 baru, 3 sudah ada" in t and "akan dilewati" in t, "impor ulang tanpa centang: diperingatkan akan dilewati")
    dlg.locator("input[type=checkbox]").check(); p.wait_for_timeout(150)
    cek("masuk kategori Kolega Luar Negeri" in dlg.inner_text(), "impor ulang + centang: diberi tahu akan pindah kategori")
    dlg.locator(".dlg-foot .btn-primary").click(); setuju(p, "3 diperbarui"); ready(p)
    cek(db("select count(*) from sigma.mitra where kategori = 'Kolega Luar Negeri'")[0][0] == 3 and db("select count(*) from sigma.mitra")[0][0] == 285, "3 baris pindah ke Kolega Luar Negeri, tidak dobel")
    cek(db("select nama from sigma.mitra where email = 'juergen@uni-uji.example.de'")[0][0] == "Prof. Uji Jürgen", "nama beraksen (UTF-8) utuh")
    pil("Lingkup").select_option(""); pil("Kategori").select_option("Kolega Luar Negeri"); p.wait_for_timeout(250)
    cek("dari 3" in p.locator("#app .pager").inner_text() and "Kolega Luar Negeri (3)" in pil("Kategori").inner_text(), "filter Kategori: Kolega Luar Negeri (3)")
    cek(jarak_paging(p) >= 12, "tata letak: paging mitra berjarak dari tepi kartu")
    shot(p, "03b_kolega")
    # berkas Excel "CSV (Comma delimited)" = Windows-1252; penulisan kategori beda huruf besar/kecil → disamakan; lingkup kosong → Luar Negeri
    open("/tmp/kolega1252.csv", "w", encoding="cp1252", newline="").write("Kategori;Nama;Email;Lokasi Spesifik\r\nkolega luar  negeri;Dr. Uji Müller;mueller@uji.example.at;Universität Uji\r\n")
    impor_mitra("/tmp/kolega1252.csv")
    dlg.locator(".dlg-foot .btn-primary").click(); setuju(p, "1 ditambah"); ready(p)
    cek(db("select nama, kategori, lingkup, lokasi from sigma.mitra where email = 'mueller@uji.example.at'")[0] == ("Dr. Uji Müller", "Kolega Luar Negeri", "Luar Negeri", "Universität Uji"),
        "CSV Windows-1252: huruf beraksen utuh; kategori disamakan; lingkup kosong → Luar Negeri")
    # formulir: baris baru mengikuti kategori yang difilter; kategori baru; memilih Kolega mengubah lingkup
    p.locator(".page-head .btn-primary", has_text="Tambah").click(); dlg.wait_for(state="visible")
    fsel = lambda label: dlg.locator(".field", has_text=label).locator("select")
    cek(fsel("Kategori").input_value() == "Kolega Luar Negeri" and fsel("Lingkup").input_value() == "Luar Negeri", "Tambah saat difilter Kolega: kategori & lingkup terisi")
    fsel("Kategori").select_option("Sekolah"); fsel("Lingkup").select_option("Dalam Negeri"); fsel("Kategori").select_option("Kolega Luar Negeri")
    cek(fsel("Lingkup").input_value() == "Luar Negeri", "memilih Kolega Luar Negeri → lingkup Luar Negeri")
    dlg.locator(".field", has_text="Nama (orang").locator("input").fill("Prof. Uji Lima"); dlg.locator("input[type=email]").fill("lima@uji.example.sg")
    dlg.locator(".dlg-foot .btn-primary").click(); cek("Tersimpan" in toast(p), "tambah kolega lewat formulir"); ready(p)
    p.locator(".page-head .btn-primary", has_text="Tambah").click(); dlg.wait_for(state="visible")
    fsel("Kategori").select_option("__baru"); fsel("Lingkup").select_option("Dalam Negeri"); dlg.locator("input[aria-label='Nama kategori baru']").fill("Pemerintah Daerah")
    dlg.locator(".field", has_text="Nama (orang").locator("input").fill("Dinas Uji"); dlg.locator("input[type=email]").fill("dinas@uji.example.go.id")
    dlg.locator(".dlg-foot .btn-primary").click(); toast(p); ready(p)
    cek(db("select kategori from sigma.mitra where nama = 'Dinas Uji'")[0][0] == "Pemerintah Daerah", "kategori baru tetap bisa dibuat")
    go(p, "#/data/berhenti")
    p.locator(".toolbar .btn-primary", has_text="Tambah email").click()
    p.locator("#dialog input[type=email]").fill("impor.satu@gmail.com")
    p.locator("#dialog .dlg-foot .btn-primary").click()
    cek("Tersimpan" in toast(p), "admin menandai berhenti berlangganan")
    ready(p); cek(jarak_paging(p) >= 12, "tata letak: paging Berhenti berlangganan berjarak dari tepi kartu")
    cek(db("select aktif from sigma.alumni where niu = '900001'")[0][0] is False, "alumni terkait otomatis tidak aktif")

    # ---- newsletter
    go(p, "#/newsletter/baru")
    p.locator(".field", has_text="Judul (juga subjek").locator("input").fill("Undangan Reuni Akbar Geodesi")
    p.locator(".field", has_text="Sub-judul").locator("input").fill("Temu kangen lintas angkatan")
    p.locator(".penyusun-form select").first.select_option("undangan"); p.wait_for_timeout(300)
    p.locator(".field", has_text="Waktu acara").locator("input").fill("Sabtu, 13 Desember 2026")
    p.locator(".switch-line", has_text="Sapaan nama").locator("input").check()
    ed = p.locator(".rte-isi")
    ed.click()
    # tempel HTML berbahaya → dibersihkan
    p.evaluate("""() => { const dt = new DataTransfer(); dt.setData('text/html', '<p onclick="x()">Mari hadir <b>bersama</b><script>alert(1)</script><img src=x onerror=alert(2)><a href="javascript:alert(3)">klik</a></p>');
      document.querySelector('.rte-isi').dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true })); }""")
    p.wait_for_timeout(500)
    frame = p.frame_locator(".penyusun-pratinjau iframe")
    cek("Undangan Reuni Akbar Geodesi" in frame.locator("body").inner_text() and "Budi Santoso (contoh)" in frame.locator("body").inner_text()
        and "Sabtu, 13 Desember 2026" in frame.locator("body").inner_text(), "pratinjau langsung: judul, sapaan contoh, waktu acara")
    atas = p.evaluate("() => { scrollTo({ top: 0, behavior: 'instant' }); return [...document.querySelectorAll('.penyusun > .card')].map((e) => Math.round(e.getBoundingClientRect().top)); }")
    cek(atas[0] == atas[1], "tata letak: kartu formulir & pratinjau sejajar")
    shot(p, "04_penyusun")
    p.locator(".penyusun-form .btn-primary", has_text="Simpan draf").click()
    cek("tersimpan" in toast(p), "newsletter disimpan")
    html, isian = db("select html, isian from sigma.newsletter where judul = 'Undangan Reuni Akbar Geodesi'")[0]
    cek("<script" not in html and "onerror" not in html and "javascript:" not in html and "onclick" not in html and "<b>bersama</b>" in html,
        "HTML tempelan dibersihkan (script/onerror/javascript:/onclick dibuang, format tebal tetap)")
    cek("{{NAMA_PENERIMA}}" in html and "{{TAUTAN_BERHENTI}}" in html and "Budi Santoso" not in html and "sms.ft.ugm.ac.id/dtgd/sigma/template/cover_newsletter.png" in html,
        "HTML tersimpan: placeholder nama & tautan berhenti, gambar dari URL publik")
    cek(isian["templateType"] == "undangan" and isian["waktu"] == "Sabtu, 13 Desember 2026", "isian formulir tersimpan (bisa diedit ulang)")
    cek("#/newsletter/" in p.url and "baru" not in p.url, "URL berganti ke id newsletter setelah disimpan")
    go(p, "#/newsletter")
    cek(p.locator(".nl-card").count() == 1, "daftar newsletter")
    p.locator(".nl-card .btn", has_text="Pratinjau").click()
    p.locator("#dialogBesar iframe").wait_for()
    cek("Reuni" in p.locator("#dialogBesar h2").inner_text(), "pratinjau newsletter (iframe sandbox)")
    p.locator("#dialogBesar .dlg-x").click()

    # ---- kirim
    p.locator(".nl-card .btn-primary", has_text="Kirim").click(); ready(p)
    p.wait_for_selector(".hitung-angka", timeout=10000)
    cek(p.locator(".hitung-angka b").inner_text() == "1.403", "kirim: semua alumni = 1.403 (+Hasjimy, +alumni baru; impor berhenti & email salah tidak dihitung)")
    p.locator(".tagbar .chip", has_text="Produktif").click(); p.wait_for_timeout(1200)
    exp = db("select count(*) from sigma.alumni a where angkatan between 1990 and 2010 and private.sg_email_ok(email) and aktif and not exists (select 1 from sigma.berhenti b where b.email = a.email)")[0][0]
    cek(p.locator(".hitung-angka b").inner_text().replace(".", "") == str(exp), f"preset Produktif 1990–2010 = {exp}")
    cek("email bermasalah" in p.locator(".hitung").inner_text(), "rincian yang dilewati (email bermasalah)")
    j = p.evaluate("() => { const s = document.querySelector('.tagbar.cepat').getBoundingClientRect(), a = document.querySelector('.tagbar.cepat').previousElementSibling.getBoundingClientRect(); return Math.round(s.top - a.bottom); }")
    cek(j >= 12, f"tata letak: pilihan Cepat berjarak {j} px dari Kelompok penerima")
    shot(p, "05_kirim")
    # Non-alumni & kolega luar negeri terpisah
    kel = lambda k: (p.locator(".field", has_text="Kelompok penerima").locator("select").select_option(k), p.wait_for_timeout(1300))
    n = lambda: int(p.locator(".hitung-angka b").inner_text().replace(".", ""))
    ok_mail = "private.sg_email_ok(email) and aktif and not exists (select 1 from sigma.berhenti b where b.email = m.email)"
    kel("kolega")
    cek(n() == 5 == db(f"select count(distinct email) from sigma.mitra m where kategori = 'Kolega Luar Negeri' and {ok_mail}")[0][0], "kirim: kelompok Kolega luar negeri = 5 kolega saja")
    p.locator(".multi summary", has_text="Institusi").click(); p.locator(".multi .cek", has_text="Uji University").locator("input").check(); p.wait_for_timeout(1300)
    cek(n() == 1, "kirim: kolega bisa disaring per institusi")
    shot(p, "05b_kirim_kolega")
    kel("mitra")
    cek(n() == db(f"select count(distinct email) from sigma.mitra m where kategori <> 'Kolega Luar Negeri' and {ok_mail}")[0][0], f"kirim: Non-alumni = {n()} tanpa kolega luar negeri (kategori baru ikut)")
    p.locator(".multi summary", has_text="Lingkup").click(); p.locator(".multi .cek", has_text="Luar Negeri").locator("input").check(); p.wait_for_timeout(1300)
    cek(n() == 1 and "Kolega" not in p.locator(".multi", has_text="Kategori").inner_text(), "kirim: Non-alumni + Luar Negeri = 1 kontak lama, tidak lagi tercampur kolega")
    kel("alumni"); p.locator(".tagbar .chip", has_text="Produktif").click(); p.wait_for_timeout(1200)
    p.locator(".mode-opsi", has_text="BCC massal").click(); p.wait_for_timeout(900)
    p.locator(".kirim-ringkas .btn-gold").click()
    setuju(p, "BCC massal")
    t = toast(p)
    cek("masuk antrean" in t, "broadcast BCC dibuat")
    ready(p); p.wait_for_selector("#dialogBesar[open]", timeout=8000)
    cek("Alumni · angkatan 1990–2010" in p.locator("#dialogBesar").inner_text(), "riwayat membuka rincian broadcast baru (ringkasan sasaran)")
    cek(p.locator("#dialogBesar table.data tbody tr").count() == 50, "rincian penerima berhalaman (50)")
    shot(p, "06_rincian", full=False)
    p.locator("#dialogBesar .dlg-foot .btn", has_text="Batalkan").click()
    setuju(p)
    cek("dibatalkan" in toast(p), "batalkan sisa antrean")
    # milis
    go(p, "#/kirim")
    p.locator(".mode-opsi", has_text="Milis").click(); p.wait_for_timeout(300)
    p.locator(".cek", has_text="Alumni").first.locator("input").check(); p.wait_for_timeout(900)
    cek(p.locator(".hitung-angka").inner_text().startswith("1"), "mode milis: 1 milis tujuan")

    # ---- riwayat
    go(p, "#/riwayat")
    cek("dari 48" in p.locator("#app .pager").inner_text(), "riwayat berhalaman di server (48 = 46 log + antrean lama + baru)")
    p.locator("#app .toolbar select").first.select_option("arsip"); ready(p)
    cek("dari 46" in p.locator("#app .pager").inner_text(), "filter Log lama = 46")
    p.locator("#app .pager select").select_option("10"); ready(p)
    cek(p.locator("#app table.data tbody tr").count() == 10 and "1–10 dari 46" in p.locator("#app .pager").inner_text(), "ukuran halaman 10")
    p.locator("#app .pager .pages button", has_text="2").first.click(); ready(p)
    cek("11–20 dari 46" in p.locator("#app .pager").inner_text(), "halaman 2")
    cek(jarak_paging(p) >= 12, "tata letak: paging Riwayat berjarak dari tepi kartu")
    p.locator("#app .toolbar input[type=search]").fill("Idul Fitri"); p.locator("#app .toolbar input[type=search]").press("Enter"); ready(p)
    p.locator("#app table.data tbody tr", has_text="GAGAL").first.click()
    p.wait_for_selector("#gagalLama:not(:empty)", timeout=8000)
    cek("ali.ridlo" in p.locator("#gagalLama").inner_text(), "log lama: daftar email gagal ditampilkan")
    shot(p, "07_riwayat_lama", full=False)
    p.locator("#dialogBesar .dlg-x").click()

    # ---- kelola
    go(p, "#/kelola")
    p.locator(".btn", has_text="Buat token GAS").click()
    p.locator("#dialog input.mono").wait_for()
    tok = p.locator("#dialog input.mono").input_value()
    cek(tok.startswith("sgm_") and len(tok) > 60, "token GAS ditampilkan sekali")
    p.locator("#dialog .dlg-foot .btn-primary").click(); ready(p)
    p.locator(".field", has_text="URL web app GAS").locator("input").fill("https://script.google.com/macros/s/AKfycbUJI_123/exec")
    p.locator(".btn", has_text="Simpan pengaturan").click()
    cek("tersimpan" in toast(p), "pengaturan GAS disimpan")
    cek(db("select gas_url from sigma.pengaturan")[0][0].endswith("AKfycbUJI_123/exec"), "gas_url tersimpan")
    shot(p, "08_kelola")
    # pratinjau tampilan pengirim
    p.locator("#userTrigger").click(); p.locator("#btnLihatPengguna").click(); ready(p)
    cek("Kelola" not in p.locator("#mainNav").inner_text() and p.locator("#modeBanner").is_visible(), "pratinjau tampilan pengirim: Kelola tersembunyi + banner")
    p.locator("#btnModeKembali").click(); ready(p)
    p.context.close()

    # ================================================================== THL
    p = page_as(br, THL, "Krishna Duta Wibisono")
    buka(p, "#/data/alumni")
    t = p.locator("#app").inner_text()
    cek("Kelola" not in p.locator("#mainNav").inner_text(), "THL: tanpa menu Kelola")
    cek(p.locator(".page-head .btn", has_text="Tambah").count() == 0 and p.locator(".toolbar .btn", has_text="CSV").count() == 0 and "dilakukan admin" in t,
        "THL: data hanya-baca (tanpa Tambah/Impor/CSV)")
    p.locator("#app table.data tbody tr").first.click()
    cek(p.locator("#dialogBesar input[readonly]").count() >= 4 and p.locator("#dialogBesar .dlg-foot").count() == 0, "THL: rincian alumni hanya-baca")
    p.locator("#dialogBesar .dlg-x").click()
    go(p, "#/newsletter")
    cek(p.locator(".nl-card .btn.danger-text").count() == 0, "THL tidak bisa menghapus newsletter buatan orang lain")
    p.locator(".nl-card .btn", has_text="Duplikat").click(); ready(p)
    cek(p.locator(".field", has_text="Judul (juga subjek").locator("input").input_value().startswith("Salinan — "), "duplikat newsletter")
    p.locator(".penyusun-form .btn-outline", has_text="Kirim uji").click()
    t = toast(p)
    cek("Email uji diantrekan" in t, "kirim uji ke email sendiri")
    cek(db("select count(*) from sigma.kirim where email = %s", THL)[0][0] == 1, "kirim uji: 1 penerima (email THL)")
    go(p, "#/riwayat")
    cek("Kirim uji ke krishna" in p.locator("#app").inner_text(), "riwayat memuat kirim uji")
    # THL mengirim ke kolega: penerima tersimpan hanya kategori Kolega Luar Negeri
    go(p, "#/kirim")
    p.locator(".kirim-grid select").first.select_option(index=1)
    p.locator(".field", has_text="Kelompok penerima").locator("select").select_option("kolega"); p.wait_for_timeout(1300)
    p.locator(".kirim-ringkas .btn-gold").click(); setuju(p, "5 — Kolega luar negeri")
    cek("masuk antrean" in toast(p), "THL mengirim broadcast ke kolega luar negeri")
    penerima = {r[0] for r in db("select k.email from sigma.kirim k join sigma.broadcast b on b.id = k.broadcast_id where b.ringkasan = 'Kolega luar negeri'")}
    cek(penerima == {r[0] for r in db("select email from sigma.mitra where kategori = 'Kolega Luar Negeri'")} and len(penerima) == 5, "antrean kirim berisi tepat 5 kolega, tanpa kontak lain")
    p.context.close()

    # ================================================================== tanpa akses / tanpa sesi / tautan lama
    dsn = db("select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'TAD'")[0][0]
    p = page_as(br, dsn, "Dosen")
    buka(p)
    cek("Tidak memiliki akses" in p.locator("#app").inner_text(), "dosen tanpa akses ditolak")
    p.context.close()
    p = page_as(br, None, None)
    p.goto(BASE + "#/kirim"); p.wait_for_timeout(1500)
    cek("next=" in p.url and "sigma" in p.url, "tanpa sesi → portal dengan next=")
    p.goto(BASE + "dashboard.html?page=kirimBroadcast"); p.wait_for_timeout(800)
    cek("kirim" in p.url and "dashboard" not in p.url, "dashboard.html?page=kirimBroadcast → #/kirim (lalu ke portal karena tanpa sesi)")
    # halaman publik berhenti berlangganan
    p.goto(BASE + "berhenti.html"); p.wait_for_timeout(800)
    p.locator("#email").fill("Pengguna.Baru@Contoh.ac.id"); p.locator("#alasan").select_option(index=1)
    p.locator("#btn").click(); p.wait_for_selector("#hasil:not([hidden])")
    cek("pe•••@contoh.ac.id" in p.locator("#hasil").inner_text(), "berhenti lewat formulir publik (email disamarkan)")
    shot(p, "09_berhenti")
    tk = db("select token::text from sigma.kirim where email = %s", THL)[0][0]
    p.goto(BASE + "berhenti.html?t=" + tk); p.wait_for_timeout(800)
    cek(p.locator("#fieldEmail").is_hidden(), "tautan bertoken: tanpa isian email")
    p.locator("#btn").click(); p.wait_for_selector("#hasil:not([hidden])")
    cek(db("select sumber from sigma.berhenti where email = %s", THL)[0][0] == "tautan", "berhenti lewat tautan bertoken")
    p.context.close()

    # ================================================================== ponsel
    p = page_as(br, SU, "Calvin Wijaya", w=390, h=844)
    for hs, nm in [("#/", "10_ponsel_beranda"), ("#/kirim", "11_ponsel_kirim"), ("#/riwayat", "12_ponsel_riwayat")]:
        buka(p, hs)
        lebar = p.evaluate("document.documentElement.scrollWidth")
        cek(lebar <= 392, f"ponsel {hs}: tanpa gulir horizontal ({lebar}px)")
        shot(p, nm)
    p.context.close()
    br.close()

if errors:
    print("\n".join(errors)); raise SystemExit(1)
print(f"SEMUA UJI UI SIGMA LULUS ({len(ok)} pemeriksaan)")
