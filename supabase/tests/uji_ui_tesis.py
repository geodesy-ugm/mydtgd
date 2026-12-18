"""Uji UI SIPINTAS v2 — modul Tesis, end-to-end (Chrome headless) terhadap emulator PostgREST lokal.
Alur: admin tesis (afiat@) → tambah mahasiswa S2 → jadwal proposal & penguji → 3 penguji menilai →
BA proposal → seminar tesis (ujian publikasi otomatis) → nilai seminar & publikasi (saran butir 10) →
BA + form nilai akhir → rekap pemantau (madeandi@) → batas akses (helmy@ admin skripsi) → skripsi tetap jalan.
"""
import base64, json, os, sys, uuid, zipfile, re
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_tesis/"; os.makedirs(OUT, exist_ok=True)
DL = "/home/claude/sip/unduhan/"; os.makedirs(DL, exist_ok=True)
NIM = "25/570099/PTK/17001"; NAMA = "Mahasiswa Uji Tesis"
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

def isi_nilai(p, skor, final=True):
    bersih(p)
    for i, v in enumerate(skor, 1): p.fill(f"#skor-{i}", str(v))
    if final:
        p.click("button:has-text('Kirim & kunci nilai')"); p.click("button:has-text('Ya, kirim nilai')")
    else:   # tanpa tombol "Simpan draf": tunggu simpan otomatis
        p.wait_for_function("document.querySelector('.autosave') && /Tersimpan otomatis/.test(document.querySelector('.autosave').textContent)", timeout=10000)
        return p.inner_text(".autosave")
    t = toast(p)
    if final: p.wait_for_url(re.compile(r".*#/tesis$"), timeout=10000); ready(p)
    return t

def unduh(p, tombol):
    with p.expect_download(timeout=15000) as d:
        p.click(f"button:has-text('{tombol}')")
    f = DL + d.value.suggested_filename; d.value.save_as(f)
    teks = "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", zipfile.ZipFile(f).read("word/document.xml").decode()))
    return os.path.basename(f), teks

db("delete from sipintas.tugas_akhir where mahasiswa_id in (select orang_id from core.mahasiswa where nim = %s)", NIM)
_m = db("select orang_id from core.mahasiswa where nim = %s", NIM)
if _m:
    db("delete from core.mahasiswa where orang_id = %s", _m[0][0]); db("delete from core.orang where id = %s", _m[0][0])

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Admin tesis: daftar & tambah
    a = page_as(br, "afiat@ugm.ac.id", "Afiat")
    a.goto(BASE + "#/tesis"); ready(a)
    cek("#/tesis/admin" in a.url, "afiat@ (tendik admin tesis) diarahkan ke Admin Tesis")
    cek(a.locator("table.data tbody tr").count() > 0 and "seminar tesis" in a.inner_text("thead").lower(), "daftar tesis tampil dengan kolom 3 tahap")
    shot(a, "01_admin_tesis_daftar")
    a.click("text=+ Tambah tesis"); ready(a)
    a.fill("input[placeholder^='mis. 24']", NIM.replace("/", ""))
    a.click("button:has-text('Cek')"); a.wait_for_selector(".notice.info")
    a.fill("input[placeholder='Nama lengkap mahasiswa']", NAMA)
    a.locator("select").first.select_option(label="Ir. Ruli Andaru, S.T., M.Eng., Ph.D. (RAN)")
    a.fill("textarea[placeholder='Judul proposal tesis']", "Uji Coba Digital Twin Hutan dengan Point Cloud")
    a.locator("input[type=date]").last.fill("2026-11-26")  # isian terakhir = jadwal (yang pertama = mulai bimbingan)
    shot(a, "02_admin_tambah_tesis")
    a.click("button:has-text('Simpan')"); a.wait_for_url("**/#/tesis/admin/ta/*", timeout=10000); ready(a)
    ta_id = a.url.rsplit("/", 1)[1]
    cek(db("select jenjang from core.mahasiswa where nim=%s", NIM)[0][0] == "S2", "mahasiswa baru tersimpan sebagai S2")
    baris = a.locator("table.data tbody tr")
    cek("Pembimbing (Anggota)" in baris.nth(2).inner_text() and "Ruli" in baris.nth(2).inner_text(), "slot Pembimbing (Penguji 2) terisi otomatis")
    a.locator("table.data select").nth(0).select_option(label="Dr. Ir. Yulaikhah, S.T., M.T., IPU. (YLK)")
    a.locator("table.data select").nth(1).select_option(label="Prof. Dr. Ir. Harintaka, S.T., M.T., IPU., ASEAN Eng. (HRT)")
    bersih(a); a.click("button:has-text('Simpan ujian & penguji')"); print("simpan proposal:", toast(a)); ready(a)
    shot(a, "03_admin_detail_proposal")
    cek(a.locator("h2", has_text="Data publikasi").count() == 1, "kartu Data publikasi tampil di detail admin tesis")
    cek("dibuat otomatis" in a.inner_text("#app"), "blok Naskah Publikasi menjelaskan dibuat otomatis")
    uj_prop = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='proposal'", ta_id)[0][0]

    # ---------- 2. Penilaian proposal oleh 3 penguji
    skor_prop = {"yulaikhah@ugm.ac.id": [80, 81, 81, 81, 81, 80, 81, 81, 79, 82], "harintaka@ugm.ac.id": [80, 80, 80, 80, 85, 80, 85, 80, 80, 82],
                 "ruliandaru@ugm.ac.id": [80, 82, 82, 80, 81, 81, 82, 81, 82, 82]}
    for email, skor in skor_prop.items():
        p = page_as(br, email, email)
        p.goto(BASE + "#/tesis"); ready(p)
        cek(NAMA in p.inner_text("#app"), f"{email}: kartu proposal tesis tampil")
        if email.startswith("harintaka"): shot(p, "04_dosen_kartu_tesis")
        p.goto(BASE + f"#/tesis/nilai/{uj_prop}"); ready(p)
        if email.startswith("harintaka"):
            cek("Nilai = rata-rata 10 butir" in p.inner_text("#app"), "form proposal tesis 10 butir")
            cek(p.locator("button:has-text('Simpan draf')").count() == 0, "tesis: dosen tidak punya tombol Simpan draf")
            print("draf:", isi_nilai(p, skor[:6], final=False))
            p.reload(); ready(p)
            cek(p.input_value("#skor-6") == str(skor[5]) and p.input_value("#skor-7") == "" and "dipulihkan" in p.inner_text("#app"),
                "isian sebagian tersimpan otomatis & pulih setelah muat ulang")
            ad = page_as(br, "afiat@ugm.ac.id", "Afiat")
            ad.goto(BASE + f"#/tesis/nilai/{uj_prop}?peran=penguji1"); ready(ad)
            cek(ad.input_value("#skor-1") == str(skor[0]) and ad.locator("button:has-text('Simpan draf')").count() == 1,
                "admin (input atas nama) melihat draf dosen; admin tetap punya Simpan draf")
            ad.context.close()
            shot(p, "05_form_proposal_draf")
        print(email, "→", isi_nilai(p, skor))
        p.context.close()
    nilai = db("select nilai_ujian from sipintas.v_nilai_ujian where ujian_id=%s", uj_prop)[0][0]
    cek(float(nilai) == 81.125, f"NA proposal = 0,25·80,7 + 0,25·81,2 + 0,5·81,3 = 81,125 (dapat {nilai})")

    # ---------- 3. BA proposal oleh ketua tim penguji
    k = page_as(br, "yulaikhah@ugm.ac.id", "Yulaikhah")
    k.goto(BASE + f"#/tesis/ba/{uj_prop}"); ready(k)
    cek("0,25 × Ketua + 0,25 × Anggota + 0,50 × Pembimbing" in k.inner_text("#app"), "BA menampilkan rumus tesis")
    k.check("input[value=diterima_perbaikan]"); k.locator("select").nth(0).select_option("09:00"); k.locator("select").nth(1).select_option("11:00")
    k.fill("input[list=daftarRuang]", "Ruang Sidang 1"); k.fill("textarea[placeholder^='Catatan metode']", "Perjelas metode segmentasi.")
    bersih(k); k.click("button:has-text('Simpan')"); print("BA:", toast(k))
    f, teks = unduh(k, "Unduh berita acara (.docx)")
    cek("81.13" in teks and "Penguji 3 (Pembimbing/Anggota)" in teks and "0,50 x P3" in teks and "Diterima dengan perbaikan" in teks,
        f"BA proposal tesis .docx terisi (P3 = Pembimbing, 0,50): {f}")
    shot(k, "06_ba_proposal")

    # ---------- 4. Admin menjadwalkan seminar tesis → ujian publikasi otomatis
    a.goto(BASE + f"#/tesis/admin/ta/{ta_id}"); ready(a)
    a.locator("select").first.select_option("seminar_akhir")
    bersih(a); a.click("button:has-text('Simpan data tesis')"); toast(a); ready(a)
    blok = a.locator(".card", has=a.locator("h2", has_text="Seminar Tesis"))
    blok.locator("input[type=date]").fill("2026-12-10"); bersih(a)
    blok.locator("button:has-text('Jadwalkan seminar tesis')").click(); print("jadwal seminar:", toast(a)); ready(a)
    blok = a.locator(".card", has=a.locator("h2", has_text="Seminar Tesis"))
    blok.locator("table.data select").nth(0).select_option(label="Dr. Ir. Yulaikhah, S.T., M.T., IPU. (YLK)")
    blok.locator("table.data select").nth(1).select_option(label="Dr. Ir. Catur Aries Rokhmana, S.T., M.T., IPU. (CAR)")
    blok.locator("input[type=time]").nth(0).fill("13:00"); blok.locator("input[list^=ruang]").fill("Ruang Sidang 2")
    bersih(a); blok.locator("button:has-text('Simpan ujian & penguji')").click(); print("simpan seminar:", toast(a)); ready(a)
    pub = a.locator(".card", has=a.locator("h2", has_text="Naskah Publikasi"))
    teks_pub = pub.inner_text()
    cek("Yulaikhah" in pub.locator("table.data").inner_text() and "Catur" in pub.locator("table.data").inner_text() and "Ruli" in teks_pub,
        "ujian publikasi otomatis: panel sama dengan seminar tesis")
    cek(pub.locator("input[type=date]").input_value() == "2026-12-10" and pub.locator("input[list^=ruang]").input_value() == "Ruang Sidang 2",
        "jadwal & ruang publikasi mengikuti seminar tesis")
    shot(a, "07_admin_seminar_publikasi")
    uj_ak = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='akhir'", ta_id)[0][0]
    uj_pub = db("select id from sipintas.ujian where tugas_akhir_id=%s and tahap='publikasi'", ta_id)[0][0]

    # ---------- 5. Penilaian seminar (9 butir A–D) & publikasi (saran butir 10)
    skor_ak = {"yulaikhah@ugm.ac.id": [82, 84, 82, 84, 80, 82, 80, 84, 84], "caris@ugm.ac.id": [75, 77.5, 75, 77.5, 77.5, 80, 80, 77.5, 77.5],
               "ruliandaru@ugm.ac.id": [83, 83, 78, 84, 80, 79, 79, 82, 80]}
    skor_pub = {"yulaikhah@ugm.ac.id": [80, 82, 82, 80, 84, 82, 82, 82, 84], "caris@ugm.ac.id": [75, 75, 75, 75, 77.5, 75, 77.5, 72.5, 80],
                "ruliandaru@ugm.ac.id": [78, 82, 81, 80, 78, 78, 81, 81, 80]}
    for email in skor_ak:
        p = page_as(br, email, email)
        p.goto(BASE + "#/tesis"); ready(p)
        tabs = p.inner_text(".tabs")
        cek("Seminar Tesis" in tabs and "Naskah Publikasi" in tabs, f"{email}: tab Seminar Tesis & Naskah Publikasi")
        # --- naskah publikasi lebih dulu
        p.goto(BASE + f"#/tesis/nilai/{uj_pub}"); ready(p)
        cek(p.locator("h2", has_text="Previu Nilai Naskah Publikasi Tesis").count() == 1, f"{email}: form publikasi dengan Previu Nilai Naskah Publikasi Tesis (3 Des)")
        if email.startswith("yulaikhah"):
            p.locator(".card", has_text="Data publikasi").locator("select").nth(0).select_option("jurnal_sinta_3_4")
            p.locator(".card", has_text="Data publikasi").locator("select").nth(1).select_option("diterima")
            p.fill("input[placeholder='Nama jurnal / konferensi']", "Jurnal Geoid")
            cek(p.input_value("#skor-10") == "85" and "Saran dari tabel" in p.inner_text("#app"), "butir 10 terisi saran 85 (Sinta 3–4, diterima)")
            shot(p, "09_form_publikasi_saran")
        else:
            cek(p.input_value("#skor-10") == "85", f"{email}: butir 10 publikasi otomatis 85")
        for i, v in enumerate(skor_pub[email], 1): p.fill(f"#skor-{i}", str(v))
        if email.startswith("caris"):
            p.fill("#skor-10", "90")       # penguji boleh mengubah saran
            f, teks = unduh(p, "Unduh form (.docx)")
            cek("Jurnal Geoid" in teks and "Diterima" in teks and "Catur" in teks, f"form penilaian publikasi .docx terisi: {f}")
        bersih(p); p.click("button:has-text('Kirim & kunci nilai')")
        cek("afiat@ugm.ac.id" in p.inner_text("#dialog"), f"{email}: dialog kirim menyebut admin tesis afiat@")
        p.click("button:has-text('Ya, kirim nilai')")
        print(email, "publikasi →", toast(p)); p.wait_for_url(re.compile(r".*#/tesis$"), timeout=10000); ready(p)
        # --- seminar tesis
        p.goto(BASE + f"#/tesis/nilai/{uj_ak}"); ready(p)
        cek(p.locator("h2", has_text="Previu Nilai Tesis").count() == 1, f"{email}: panel Previu Nilai Tesis di form seminar tesis")
        if email.startswith("caris"):
            cek("Nilai = (3A + 3B + 2C + 2D) / 10." in p.inner_text("#app"), "form seminar tesis: rumus (3A+3B+2C+2D)/10")
            shot(p, "08_form_seminar_tesis")
        if email.startswith("ruliandaru"):
            # penguji terakhir: isi skor dulu, lalu previu → musyawarah huruf sebelum mengirim
            for i, v in enumerate(skor_ak[email], 1): p.fill(f"#skor-{i}", str(v))
            p.click("button:has-text('Lihat previu nilai')"); p.wait_for_selector(".previu-tabel")
            th = p.inner_text(".previu-tabel thead")
            i_pro, i_pub, i_sem = th.find("Seminar Proposal"), th.find("Naskah Publikasi"), th.find("Seminar Tesis")
            cek(-1 < i_pro < i_pub < i_sem, "previu: urutan Seminar Proposal → Naskah Publikasi → Seminar Tesis")
            cek("Nilai Akhir Tesis" in th and "Pembimbing" in th and "Anggota" in th, "previu: kolom Ketua/Anggota/Pembimbing + Nilai Akhir Tesis")
            tb = p.inner_text(".previu-tabel tbody")
            print("   previu tesis:", tb.replace("\n", " | "))
            cek("81.13" in tb and "80.09" in tb and "80.48" in tb and "80.59" in tb and "isian Anda" in tb,
                "previu: NA proposal 81,13 · publikasi 80,09 · seminar 80,48 (isian) → NA 80,59")
            huruf = p.inner_text(".previu-tabel td.huruf")
            cek(huruf.strip() == "A/B", f"previu memakai skala tesis: 80,59 → A/B (skala skripsi akan A); dapat {huruf}")
            ket = p.inner_text(".previu")
            cek("2 × NA Seminar Proposal + 1 × NA Naskah Publikasi + 5 × NA Seminar Tesis" in ket and "A ≥ 85" in ket and "Masih sementara" in ket,
                "previu: rumus NA tesis, skala huruf tesis, tanda 'masih sementara'")
            shot(p, "08b_previu_nilai_tesis")
            p.fill("#skor-1", "95"); p.wait_for_timeout(200)
            cek(p.inner_text(".previu-tabel tbody") != tb, "previu ikut berubah saat skor diubah (belum terkirim)")
            p.fill("#skor-1", str(skor_ak[email][0]))
        print(email, "seminar →", isi_nilai(p, skor_ak[email]))
        p.goto(BASE + f"#/tesis/nilai/{uj_ak}"); ready(p)
        cek("afiat@ugm.ac.id" in p.inner_text(".notice.ok"), f"{email}: nilai terkunci, arahan hubungi admin tesis (afiat@)")
        cek(p.locator("button:has-text('Kirim & kunci nilai')").count() == 0, f"{email}: tombol kirim hilang setelah terkunci")
        p.context.close()
    r = db("select nilai_proposal, nilai_akhir, nilai_publikasi, nilai_ta, huruf from sipintas.v_rekap where tugas_akhir_id=%s", ta_id)[0]
    print("rekap:", r)
    cek(float(r[1]) == 80.475, f"nilai seminar tesis = 80,475 (dapat {r[1]})")
    cek(r[3] is not None and float(r[3]) == round((2 * float(r[0]) + 5 * float(r[1]) + float(r[2])) / 8, 2), "NA tesis = (2P + 5S + 1Pub)/8")
    cek(db("select jenis_publikasi, status_publikasi, nama_venue from sipintas.publikasi where tugas_akhir_id=%s", ta_id)[0] == ("jurnal_sinta_3_4", "diterima", "Jurnal Geoid"),
        "data publikasi tersimpan dari form penguji")

    # ---------- 6. BA seminar + form nilai akhir tesis
    k.goto(BASE + f"#/tesis/ba/{uj_ak}"); ready(k)
    bersih(k); k.check("input[value=lulus_perbaikan]"); k.click("button:has-text('Simpan')"); toast(k)
    f, teks = unduh(k, "Unduh berita acara (.docx)")
    cek("Lulus dengan perbaikan" in teks and "80.48" in teks, f"BA seminar tesis .docx terisi: {f}")
    f, teks = unduh(k, "Form nilai akhir (.docx)")
    cek(f"{float(r[3]):.2f}" in teks and str(r[4]) in teks, f"form nilai akhir tesis .docx berisi NA {r[3]} ({r[4]}): {f}")
    k.goto(BASE + f"#/tesis/ba/{uj_pub}"); ready(k)
    cek(k.locator("input[name=hasil]").count() == 0 and "Catatan revisi" not in k.inner_text("#app"), "BA publikasi tanpa hasil & catatan revisi")
    f, teks = unduh(k, "Unduh berita acara (.docx)")
    cek("NASKAH PUBLIKASI" in teks.upper(), f"BA naskah publikasi .docx: {f}")
    shot(k, "10_ba_publikasi")
    k.goto(BASE + "#/tesis"); ready(k)
    k.click("button[role=tab]:has-text('Riwayat')")
    cek(k.locator("table.data tbody tr").count() > 0, "riwayat ujian tesis (data impor) tampil untuk dosen")
    k.locator("button:has-text('Lihat catatan')").first.click(); k.wait_for_selector(".score-grid")
    cek("Naskah Publikasi (×1)" in k.inner_text("#dialog"), "Lihat catatan menampilkan 3 komponen nilai tesis")
    shot(k, "11_riwayat_catatan_tesis")

    # ---------- 6b. Rekap untuk dosen biasa (caris@ bukan pemantau tesis)
    d = page_as(br, "caris@ugm.ac.id", "Catur Aries Rokhmana")
    d.goto(BASE + "#/tesis"); ready(d)
    cek("Rekap Nilai" in d.inner_text("#subNav"), "dosen biasa: menu Rekap Nilai tesis tampil")
    d.goto(BASE + "#/tesis/rekap"); ready(d)
    cek("peran saya" in d.inner_text("table thead").lower(), "rekap dosen tesis: kolom Peran saya")
    n_saya = db("""select count(distinct t.id) from sipintas.tugas_akhir t where t.jenis='tesis' and (
                   exists (select 1 from sipintas.pembimbing p join core.dosen d on d.orang_id=p.orang_id where p.tugas_akhir_id=t.id and d.kode_dosen='CAR')
                or exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id=u.id join core.dosen d on d.orang_id=g.orang_id
                           where u.tugas_akhir_id=t.id and d.kode_dosen='CAR'))""")[0][0]
    total = db("select count(*) from sipintas.tugas_akhir where jenis='tesis'")[0][0]
    cek(f"dari {n_saya}" in d.inner_text("#app") and n_saya < total, f"rekap dosen hanya mahasiswa bimbingan/ujian CAR: {n_saya} dari {total} tesis")
    d.fill("input[type=search]", NAMA); d.wait_for_timeout(300); d.locator("tbody tr").first.click(); d.wait_for_selector("#dialog h2")
    dl = d.inner_text("#dialog")
    cek("Buka di admin" not in dl and "SIPORTO" not in dl and "naskah publikasi" in dl.lower(), "rincian rekap dosen: 3 tahap, tanpa tombol admin/SIPORTO")
    shot(d, "11b_rekap_dosen_tesis")
    d.keyboard.press("Escape")
    # antrean rute: klik Rekap lalu cepat Penilaian Saya → tidak memantul ke Rekap
    d.goto(BASE + "#/tesis"); ready(d)
    d.evaluate("location.hash = '#/tesis/rekap'"); d.wait_for_timeout(30)
    d.evaluate("location.hash = '#/tesis'"); d.wait_for_timeout(2500); ready(d)
    cek(d.url.endswith("#/tesis") and "Rekap" not in d.inner_text("h1"), "tesis: Rekap → Penilaian Saya tidak memantul balik")
    d.context.close()

    # ---------- 7. Pemantau tesis (madeandi@) — rekap
    m = page_as(br, "madeandi@ugm.ac.id", "I Made Andi Arsana")
    m.goto(BASE + "#/"); ready(m)
    cek(m.locator(".module", has_text="Tesis").locator("text=Rekap Nilai").count() == 1, "beranda: modul Tesis v2 dengan Rekap untuk pemantau")
    shot(m, "12_hub")
    m.goto(BASE + "#/tesis/rekap"); ready(m)
    cek("naskah publikasi" in m.inner_text("thead").lower() and "62 mahasiswa" in m.inner_text("#app"), "rekap tesis: kolom publikasi, 62 mahasiswa (61 impor + 1 uji)")
    shot(m, "13_rekap_tesis")
    m.fill("input[type=search]", NAMA); m.locator("tbody tr").first.click(); m.wait_for_selector("#dialog h2")
    cek("pemb." in m.inner_text("#dialog").lower() and "naskah publikasi" in m.inner_text("#dialog").lower(), "rincian rekap per tahap")
    cek(m.locator("#dialog >> text=Kirim PI").count() == 0, "pemantau tidak bisa kirim PI")
    m.click("#dialog >> text=Tutup")
    m.goto(BASE + "#/tesis/admin"); ready(m)
    cek("Tidak diizinkan" in m.inner_text("#app"), "pemantau tesis tidak bisa membuka admin")

    # ---------- 8. Batas akses & regresi skripsi
    hm = page_as(br, "helmy@ugm.ac.id", "Helmy")
    hm.goto(BASE + "#/tesis/admin"); ready(hm)
    cek("Tidak diizinkan" in hm.inner_text("#app"), "admin skripsi (helmy@) tidak bisa membuka admin tesis")
    hm.goto(BASE + "#/skripsi"); ready(hm)
    cek("#/skripsi/admin" in hm.url and hm.locator("table.data tbody tr").count() > 0 and "seminar akhir" in hm.inner_text("thead").lower(),
        "admin skripsi tetap berjalan (kolom Seminar Proposal/Akhir)")
    shot(hm, "14_skripsi_admin_regresi")
    ab = db("select t.id from sipintas.tugas_akhir t where jenis='skripsi' limit 1")[0][0]
    hm.goto(BASE + f"#/skripsi/admin/ta/{ab}"); ready(hm)
    cek("Ketua Sidang (Pembimbing)" in hm.inner_text("#app") and "Naskah Publikasi" not in hm.inner_text("#app"), "detail skripsi: ketua = pembimbing, tanpa publikasi")
    a.goto(BASE + "#/tesis/admin"); ready(a)
    a.click("button.stat:has-text('Perlu dicek')")
    cek(a.locator("tbody tr").count() > 0, "filter Perlu dicek tesis berfungsi")

    # ---------- 9. Tampilan seluler
    mo = page_as(br, "ruliandaru@ugm.ac.id", "Ruli", w=390)
    mo.goto(BASE + f"#/tesis/nilai/{uj_pub}"); ready(mo); shot(mo, "15_mobile_publikasi")
    br.close()

print("\n".join(ok))
print("\n".join(str(e) for e in errors) if errors else "TIDAK ADA GALAT / ERROR KONSOL")
print(f"{len(ok)} lulus, {len([e for e in errors if str(e).startswith('GAGAL')])} gagal, {len([e for e in errors if not str(e).startswith('GAGAL')])} error konsol")
