"""Uji UI SIPINTAS v2 — modul Disertasi, end-to-end (Chrome headless) terhadap emulator PostgREST lokal.
Alur: admin disertasi (afiat@) → tambah mahasiswa S3 + tim promotor → penguji eksternal (tamu) →
Ujian Komprehensif (4 penilai + komentar) → BA → Kelayakan (BA rapat) → Publikasi ke-1 (saran nilai tempat) →
Ujian Tertutup dengan penguji eksternal (tamu login) → input atas nama → rekap 8 komponen → batas akses.
Jalankan: DB "t" = migrasi 01–09 + impor (tests/uji_lokal_db.sh), emulator: python3 tests/pgrest_mini.py web 8787.
"""
import base64, json, os, re, uuid, zipfile
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_disertasi/"; os.makedirs(OUT, exist_ok=True)
DL = "/home/claude/sip/unduhan/"; os.makedirs(DL, exist_ok=True)
NIM = "24/999111/STK/01999"; NAMA = "Mahasiswa Uji Doktor"
TAMU = "walter.uji@tum.de"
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

def page_as(browser, email, nama, w=1280):
    ctx = browser.new_context(viewport={"width": w, "height": 900}, accept_downloads=True)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    return p

def shot(p, name):
    p.wait_for_timeout(300); p.screenshot(path=OUT + name + ".png", full_page=True)

def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=15000)

def bersih(p):
    p.evaluate("document.getElementById('toastZone') && document.getElementById('toastZone').replaceChildren()")

def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t

def cek(cond, pesan):
    (ok if cond else errors).append(("OK  " if cond else "GAGAL ") + pesan)

def oid(kode): return db("select orang_id from core.dosen where kode_dosen=%s", kode)[0][0]
def mail(kode): return db("select o.email from core.dosen d join core.orang o on o.id=d.orang_id where kode_dosen=%s", kode)[0][0]

def isi_nilai(p, skor, catatan=None, rekom=None, final=True):
    bersih(p)
    for i, v in enumerate(skor, 1): p.fill(f"#skor-{i}", str(v))
    for ph, teks in (catatan or {}).items(): p.fill(f"textarea[placeholder^='{ph}']", teks)
    if rekom: p.check(f"input[name=rekomendasi][value={rekom}]")
    if final:
        p.click("button:has-text('Kirim & kunci nilai')"); p.click("button:has-text('Ya, kirim nilai')")
    else:
        p.click("button:has-text('Simpan draf')")
    t = toast(p)
    if final: p.wait_for_url(re.compile(r".*#/disertasi(/admin/ta/.*)?$"), timeout=10000); ready(p)
    return t

def unduh(p, tombol, nth=0):
    with p.expect_download(timeout=15000) as d:
        p.locator(f"button:has-text('{tombol}')").nth(nth).click()
    f = DL + d.value.suggested_filename; d.value.save_as(f)
    teks = "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", zipfile.ZipFile(f).read("word/document.xml").decode()))
    return os.path.basename(f), teks

def pilih(p, sel, orang):
    p.locator(sel).select_option(value=str(orang))

# bersihkan data uji sebelumnya
db("delete from sipintas.tugas_akhir where mahasiswa_id in (select orang_id from core.mahasiswa where nim = %s)", NIM)
_m = db("select orang_id from core.mahasiswa where nim = %s", NIM)
if _m: db("delete from core.mahasiswa where orang_id = %s", _m[0][0]); db("delete from core.orang where id = %s", _m[0][0])
_t = db("select id from core.orang where email = %s", TAMU)
if _t: db("delete from core.tamu where orang_id = %s", _t[0][0]); db("delete from core.orang where id = %s", _t[0][0])

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Admin disertasi: daftar
    a = page_as(br, "afiat@ugm.ac.id", "Afiat")
    a.goto(BASE + "#/"); ready(a)
    cek("Versi baru" in a.locator("article.module", has_text="Disertasi").inner_text(), "beranda: modul Disertasi bertanda Versi baru")
    a.goto(BASE + "#/disertasi"); ready(a)
    cek("#/disertasi/admin" in a.url, "afiat@ (admin disertasi) diarahkan ke Admin Disertasi")
    teks = a.inner_text("#app")
    cek("Miranty" in teks and "1/8" in teks, "daftar memuat Miranty (impor) dengan 1/8 komponen")
    shot(a, "01_admin_disertasi_daftar")

    # ---------- 2. Tambah disertasi + tim promotor
    a.click("text=+ Tambah disertasi"); ready(a)
    a.fill("input[placeholder^='mis. 23']", NIM.replace("/", ""))
    a.click("button:has-text('Cek')"); a.wait_for_selector(".notice.info")
    a.fill("input[placeholder='Nama lengkap mahasiswa']", NAMA)
    pilih(a, "select[aria-label='Promotor']", oid("TAD"))
    pilih(a, "select[aria-label='Ko-Promotor 1']", oid("PBS"))
    a.fill("textarea[placeholder='Judul proposal disertasi']", "Uji Model Kadaster 3D Terintegrasi")
    a.locator("input[type=date]").last.fill("2026-11-28")  # isian terakhir = jadwal (yang pertama = mulai bimbingan)
    shot(a, "02_admin_tambah_disertasi")
    a.click("button:has-text('Simpan')"); a.wait_for_url("**/#/disertasi/admin/ta/*", timeout=10000); ready(a)
    ta_id = a.url.rsplit("/", 1)[1]
    cek(db("select jenjang from core.mahasiswa where nim=%s", NIM)[0][0] == "S3", "mahasiswa baru tersimpan sebagai S3")
    cek(db("select status from sipintas.tugas_akhir where id=%s", ta_id)[0][0] == "komprehensif", "status awal = Ujian Komprehensif")
    kom = a.locator("#tahap-komprehensif-1")
    cek("Trias" in kom.inner_text() and "Purnama" in kom.inner_text(), "Promotor & Ko-Promotor 1 otomatis di Ujian Komprehensif")

    # penguji eksternal lewat dialog
    a.click("button:has-text('+ Penguji/promotor eksternal')")
    a.fill("dialog input[type=email]", TAMU); a.fill("dialog input[placeholder='Nama tanpa gelar']", "Walter Uji")
    a.fill("dialog input[placeholder^='mis. Prof.']", "Prof. Dr. Walter Uji"); a.fill("dialog input[placeholder^='Instansi']", "TU München")
    bersih(a); a.click("dialog button:has-text('Simpan')"); print("tamu:", toast(a)); ready(a)
    tamu_id = db("select id from core.orang where email=%s", TAMU)[0][0]
    cek(db("select count(*) from core.tamu where orang_id=%s", tamu_id)[0][0] == 1, "penguji eksternal tersimpan di core.tamu")

    pilih(a, "#tahap-komprehensif-1 select[aria-label='Ketua Sidang']", oid("NRW"))
    pilih(a, "#tahap-komprehensif-1 select[aria-label='Pembahas 1']", oid("HST"))
    bersih(a); a.locator("#tahap-komprehensif-1 button:has-text('Simpan ujian & penilai')").click(); print("komprehensif:", toast(a)); ready(a)
    uj_k = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='komprehensif'", ta_id)[0][0]
    cek(db("select count(*) from sipintas.penguji where ujian_id=%s", uj_k)[0][0] == 4, "panel komprehensif 4 penilai")
    shot(a, "03_admin_detail_disertasi")

    # ---------- 3. Penilaian komprehensif
    skor = {"NRW": ([80, 80], "lulus_perbaikan"), "TAD": ([80, 78], None), "PBS": ([81, 80], None), "HST": ([82, 79], None)}
    for kode, (sk, rek) in skor.items():
        p = page_as(br, mail(kode), kode)
        p.goto(BASE + "#/disertasi"); ready(p)
        cek(NAMA in p.inner_text("#app"), f"{kode}: kartu Ujian Komprehensif tampil")
        if kode == "NRW":
            cek("Ketua Sidang" in p.inner_text("#app") and "Miranty" in p.inner_text("#app"), "Ketua Sidang melihat kartu (termasuk Miranty hasil impor)")
            shot(p, "04_dosen_kartu_disertasi")
        p.goto(BASE + f"#/disertasi/nilai/{uj_k}"); ready(p)
        if kode == "NRW":
            cek("CPMK 1/CPL a, b" in p.inner_text("#app") and p.locator("input[name=rekomendasi]").count() == 4, "form komprehensif: 2 butir + CPMK/CPL + 4 opsi rekomendasi")
            shot(p, "05_form_komprehensif")
        t = isi_nilai(p, sk, {"Komentar atas": f"Komentar {kode}", "Saran perbaikan": f"Saran {kode}"}, rek)
        print(kode, t)
    cek(float(db("select nilai_ujian from sipintas.v_nilai_ujian where ujian_id=%s", uj_k)[0][0]) == 80.0, "nilai komprehensif = (80+79+80,5+80,5)/4 = 80,00")
    cek(db("select komentar from sipintas.penilaian where ujian_id=%s and peran='pembahas1'", uj_k)[0][0] == "Komentar HST", "komentar penilai tersimpan")

    # ---------- 4. Berita acara komprehensif (Ketua Sidang)
    k = page_as(br, mail("NRW"), "NRW")
    k.goto(BASE + f"#/disertasi/ba/{uj_k}"); ready(k)
    cek("Komentar HST" in k.inner_text("#app") and "rekomendasi" in k.inner_text("#app"), "BA menampilkan komentar & rekomendasi semua penilai")
    k.locator("select").nth(0).select_option("09:00"); k.locator("select").nth(1).select_option("11:00")
    k.check("input[name=hasil][value=lulus_perbaikan]")
    k.fill("textarea[placeholder^='Catatan lain']", "Perbaiki bab metodologi")
    bersih(k); k.click("button:has-text('Simpan')"); print("BA:", toast(k))
    cek(db("select hasil, catatan_ba from sipintas.ujian where id=%s", uj_k)[0] == ("lulus_perbaikan", "Perbaiki bab metodologi"), "BA komprehensif tersimpan (hasil + catatan)")
    f, teks = unduh(k, "Unduh berita acara")
    cek(NAMA in teks and "2 jam 0 menit" in teks and "Heri Sutanta" in teks and "tanpa sidang lagi" in teks, f"BA .docx terisi ({f})")
    shot(k, "06_ba_komprehensif")
    pb = page_as(br, mail("HST"), "HST")
    pb.goto(BASE + f"#/disertasi/ba/{uj_k}"); ready(pb)
    cek("Tidak diizinkan" in pb.inner_text("#app"), "pembahas tidak bisa membuka BA")
    pb.goto(BASE + f"#/disertasi/nilai/{uj_k}"); ready(pb)
    f, teks = unduh(pb, "Unduh form")
    cek("Komentar HST" in teks and "80.50" in teks, f"form penilaian .docx pembahas terisi ({f})")

    # ---------- 5. Kelayakan + BA rapat
    a.goto(BASE + f"#/disertasi/admin/ta/{ta_id}"); ready(a)
    kl = "#tahap-kelayakan-1"
    a.fill(f"{kl} input[type=date]", "2027-03-01"); bersih(a); a.locator(f"{kl} button:has-text('Jadwalkan')").click(); toast(a); ready(a)
    for lab, kode in [("Ketua Tim Penilai", "LSH"), ("Anggota Tim Penilai 1", "HRT"), ("Anggota Tim Penilai 2", "YLK")]:
        pilih(a, f"{kl} select[aria-label='{lab}']", oid(kode))
    bersih(a); a.locator(f"{kl} button:has-text('Simpan ujian & penilai')").click(); toast(a); ready(a)
    uj_l = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='kelayakan'", ta_id)[0][0]
    l = page_as(br, mail("LSH"), "LSH")
    l.goto(BASE + f"#/disertasi/ba/{uj_l}"); ready(l)
    cek(l.locator("h2", has_text="Rapat Pendahuluan").count() == 1 and l.locator("h2", has_text="Rapat Pleno").count() == 1, "BA kelayakan: 2 kartu rapat")
    l.fill("textarea[placeholder='Hasil rapat pendahuluan']", "Naskah dapat dinilai")
    bersih(l); l.locator("button:has-text('Simpan BA rapat')").first.click(); print("rapat:", toast(l))
    cek(db("select hasil from sipintas.rapat where ujian_id=%s and jenis='pendahuluan'", uj_l)[0][0] == "Naskah dapat dinilai", "BA rapat pendahuluan tersimpan")
    f, teks = unduh(l, "Unduh BA", 0)
    cek("Naskah dapat dinilai" in teks and "Trias" in teks and "Harintaka" in teks, f"BA rapat .docx memuat tim promotor & tim penilai ({f})")
    shot(l, "07_ba_rapat_kelayakan")
    l.goto(BASE + f"#/disertasi/nilai/{uj_l}"); ready(l)
    isi_nilai(l, [80, 86, 87, 88, 78])

    # ---------- 6. Publikasi ke-1 (tim berbeda) + saran nilai tempat
    a.goto(BASE + f"#/disertasi/admin/ta/{ta_id}"); ready(a)
    cek(a.locator("h2", has_text="Data publikasi ke-1").count() == 1, "kartu Data publikasi ke-1 di admin")
    a.fill("input[placeholder='Judul naskah publikasi']", "Kadaster 3D untuk Indonesia")
    a.locator("select").filter(has_text="pilih jenis publikasi").select_option("jurnal_nasional")
    a.locator("select").filter(has_text="pilih status").select_option("diterima")
    bersih(a); a.locator("button:has-text('Simpan data publikasi')").first.click(); toast(a)
    pb1 = "#tahap-publikasi-1"
    bersih(a); a.locator(f"{pb1} button:has-text('Jadwalkan')").click(); toast(a); ready(a)
    for lab, kode in [("Ketua Tim Penilai", "HRT"), ("Anggota Tim Penilai 1", "RAN"), ("Anggota Tim Penilai 2", "YLK")]:
        pilih(a, f"{pb1} select[aria-label='{lab}']", oid(kode))
    bersih(a); a.locator(f"{pb1} button:has-text('Simpan ujian & penilai')").click(); toast(a); ready(a)
    a.click("button:has-text('+ Tambah publikasi ke-2')"); ready(a)
    cek(a.locator("h2", has_text="Data publikasi ke-2").count() == 1, "tombol tambah publikasi ke-2 berfungsi")
    shot(a, "08_admin_publikasi")
    uj_p = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='publikasi' and ke=1", ta_id)[0][0]
    r = page_as(br, mail("RAN"), "RAN")
    r.goto(BASE + "#/disertasi"); ready(r)
    cek("Publikasi ke-1" in r.inner_text("#app") and "Kadaster 3D untuk Indonesia" in r.inner_text("#app"), "kartu penilai publikasi: tahap & judul naskah")
    r.goto(BASE + f"#/disertasi/nilai/{uj_p}"); ready(r)
    cek(r.input_value("#skor-2") == "85", "saran butir 2 (jurnal nasional, diterima) = 85 untuk disertasi")
    shot(r, "09_form_publikasi")
    isi_nilai(r, [80, 85, 80, 79], final=False)

    # ---------- 7. Ujian Tertutup dengan penguji eksternal
    a.goto(BASE + f"#/disertasi/admin/ta/{ta_id}"); ready(a)
    tt = "#tahap-tertutup-1"
    a.fill(f"{tt} input[type=date]", "2027-06-01"); bersih(a); a.locator(f"{tt} button:has-text('Jadwalkan')").click(); toast(a); ready(a)
    for lab, org in [("Ketua Sidang", oid("NRW")), ("Pembahas 1", oid("HST")), ("Penguji Eksternal 1", tamu_id)]:
        pilih(a, f"{tt} select[aria-label='{lab}']", org)
    bersih(a); a.locator(f"{tt} button:has-text('Simpan ujian & penilai')").click(); print("tertutup:", toast(a)); ready(a)
    uj_t = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='tertutup'", ta_id)[0][0]
    cek(str(db("select berlaku_sampai from core.tamu where orang_id=%s", tamu_id)[0][0]) == "2027-07-01", "akses tamu diperpanjang s.d. tanggal ujian + 30 hari")
    w = page_as(br, TAMU, "Walter Uji")
    w.goto(BASE + "#/"); ready(w)
    nav = w.inner_text("#mainNav")
    cek("Disertasi" in nav and "Skripsi" not in nav and "Kemah" not in nav, "tamu: navigasi hanya modul Disertasi")
    cek("penguji eksternal" in w.inner_text("#app"), "tamu: beranda menyebut penguji eksternal")
    shot(w, "10_tamu_beranda")
    w.goto(BASE + "#/disertasi"); ready(w)
    cek(w.locator("article.exam").count() == 1 and "Penguji Eksternal 1" in w.inner_text("#app"), "tamu: tepat 1 kartu (Ujian Tertutup)")
    w.goto(BASE + f"#/disertasi/nilai/{uj_k}"); ready(w)
    cek("bukan penguji" in w.inner_text("#app").lower() or "tidak ditemukan" in w.inner_text("#app").lower(), "tamu tidak bisa membuka penilaian ujian lain")
    w.goto(BASE + f"#/disertasi/nilai/{uj_t}"); ready(w)
    cek(w.locator("textarea[placeholder^='Diisi bila']").count() == 1, "form ujian tertutup: kolom alasan penolakan")
    print("tamu:", isi_nilai(w, [85, 86, 84, 85], {"Komentar atas": "Very good"}, "lulus"))
    shot(w, "11_tamu_setelah_kirim")

    # input atas nama (admin) untuk Ko-Promotor 1
    a.goto(BASE + f"#/disertasi/nilai/{uj_t}?peran=kopromotor1"); ready(a)
    cek("Mode admin" in a.inner_text("#app"), "admin: input atas nama Ko-Promotor 1")
    isi_nilai(a, [82, 82, 82, 82])
    cek(db("select sumber from sipintas.penilaian where ujian_id=%s and peran='kopromotor1'", uj_t)[0][0] == "admin", "nilai atas nama tercatat sumber admin")

    # ---------- 8. Rekap
    a.goto(BASE + "#/disertasi/rekap"); ready(a)
    teks = a.inner_text("#app")
    cek("Rekap Nilai Disertasi" in teks and NAMA in teks and "Miranty" in teks, "rekap disertasi memuat kedua mahasiswa")
    baris = a.locator("tr", has_text=NAMA).inner_text()
    cek("80.00" in baris and "83.80" not in baris and "1/8" in baris, "rekap: komprehensif 80,00 (A); kelayakan belum tampil karena 2 penilai belum mengirim; 1/8 komponen")
    shot(a, "12_rekap_disertasi")
    a.locator("tr", has_text=NAMA).click(); a.wait_for_selector("dialog[open] table")
    cek("Penguji Eksternal 1" in a.inner_text("dialog"), "rincian rekap menampilkan penilai per komponen")
    a.click("dialog button:has-text('Tutup')")

    # ---------- 9. Batas akses
    m = page_as(br, "madeandi@ugm.ac.id", "Andi")
    m.goto(BASE + "#/disertasi/admin"); ready(m)
    cek("Tidak diizinkan" in m.inner_text("#app"), "pemantau tesis tidak bisa membuka admin disertasi")
    hl = page_as(br, "helmy@ugm.ac.id", "Helmy")
    hl.goto(BASE + "#/disertasi/rekap"); ready(hl)
    cek("Tidak diizinkan" in hl.inner_text("#app") or "Belum ada akses" in hl.inner_text("#app"), "admin skripsi tidak bisa membuka rekap disertasi")
    hl.goto(BASE + "#/skripsi/admin"); ready(hl)
    cek("Kelola Data Skripsi" in hl.inner_text("#app"), "admin skripsi tetap berjalan")
    db("update core.tamu set berlaku_sampai = current_date - 1 where orang_id=%s", tamu_id)
    w2 = page_as(br, TAMU, "Walter Uji")
    w2.goto(BASE + "#/"); ready(w2)
    cek("belum terdaftar" in w2.inner_text("#app").lower(), "tamu kedaluwarsa ditolak")
    db("update core.tamu set berlaku_sampai = '2027-07-01' where orang_id=%s", tamu_id)
    br.close()

for x in ok: print(x)
for x in errors: print(x)
print(f"{len(ok)} lulus, {len([e for e in errors if e.startswith('GAGAL')])} gagal, {len([e for e in errors if not e.startswith('GAGAL')])} error konsol")
