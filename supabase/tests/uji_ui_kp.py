"""Uji UI SIPINTAS v2 — modul Kerja Praktik, end-to-end (Chrome headless) terhadap emulator PostgREST lokal.
Alur: hub (KP versi baru) → DYN (pembimbing 2025/2026: 3 kelompok, kel. 40 belum dinilai) menilai Dosen (Samakan, draf, kirim)
dan Instansi manual (nama wajib) → CLV (2026/2027) memuat respons Google Form, mengubah data KP, mengirim → admin KP (sigitm@):
matriks, periode baru + tautan form, unggah CSV 4 kolom (galat → simpan), atur pembimbing (isi massal), dialog “perubahan belum
disimpan”, data KP lewat dialog kelompok, buka komponen, respons form (tautkan, unggah CSV, token webhook), hapus kelompok &
hapus periode 2026/2027 → pemantau (cecep.pratama@): rekap 60/40 (tanpa nilai lama), rincian, CSV, CPMK, progres → ponsel →
batas akses (helmy@, mahasiswa, DYN di admin).
Jalankan: tests/uji_ui_kp.sh (DB uji + KP), emulator: python3 tests/pgrest_mini.py <web> 8787.
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/shots_kp/"; os.makedirs(OUT, exist_ok=True)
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


def page_as(browser, email, nama, w=1280, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    p = ctx.new_page()
    # 404 dicatat lewat "response" (dengan URL); foto latar kartu hub opsional (dipasang hanya bila berkasnya ada)
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/assets/kartu-" not in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("dialog", lambda d: d.accept())
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(300)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=15000)
    p.wait_for_timeout(300)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def isi_semua(p, nilai_fn):
    n = p.locator(".kk-matrix tbody tr").count()
    for i in range(n):
        row = p.locator(".kk-matrix tbody tr").nth(i)
        row.locator("input").first.fill(str(nilai_fn(i)))
        if row.locator("button:has-text('Samakan')").count(): row.locator("button:has-text('Samakan')").click()
    return n


def konfirmasi(p):
    p.wait_for_selector("#dialog[open] .dlg-foot .btn-primary, #dialog[open] .dlg-foot .btn-danger")
    p.locator("#dialog[open] .dlg-foot button").last.click()


CSV = '''﻿kelompok;nim;nama;email
1;25/997301/TK/97301;Uji Satu;
1;25/997302/TK/97302;Uji Dua;uji.dua.kp@mail.ugm.ac.id
2;25/997303/TK/97303;"Uji; Tiga";
'''
# format pendaftaran Google Form (tab, seperti disalin dari spreadsheet respons; data fiktif)
CSV_DAFTAR = "\t".join(["Timestamp", "NAMA MHS 1", "NIM 1", "EMAIL", "NO HP", "NAMA MHS 2", "NIM 2", "NAMA MHS 3", "NIM 3", "NAMA MHS 4", "NIM 4",
    "INSTANSI TUJUAN", "ALAMAT INSTANSI", "NO TELP INSTANSI/CONTACT PERSON", "PERIODE KRS KP (*contoh : Genap 2019/2020)", "JUDUL/TEMA KP",
    "CALON DOSEN PEMBIMBING", "TANGGAL MULAI", "TANGGAL SELESAI", "KRS", "Surat Kesediaan Membimbing dari Calon Dosen Pembimbing",
    "Proposal KP (diketahui pembimbing KP dan Kaprodi)", "Permohonan Penerbitan Ijin KP (diketahui pembimbing KP dan Kaprodi)"]) + "\n" + \
    "\t".join(["26/03/2026 15:40", "Daftar Satu", "25/997401/TK/97401", "daftar.satu.kp@mail.ugm.ac.id", "81200000000", "Daftar Dua", "25/997402/TK/97402",
    "Daftar Tiga", "25/997403/TK/97403", "", "", "PT Contoh Survei Nusantara", "Jl. Contoh No. 1, Sleman", "Ibu Contoh (0812-0000-0000)", "",
    "Pemetaan Bidang Tanah untuk Pengadaan Tanah", "Prof. Ir. Nurrohmat Widjajanti, M.T., Ph.D., IPU., ASEAN Eng., APEC-ER", "5 Oktober 2026", "4 Desember 2026",
    "https://drive.google.com/open?id=contoh1", "", "https://drive.google.com/open?id=contoh2", "https://drive.google.com/open?id=contoh3", ""]) + "\n" + \
    "\t".join(["27/03/2026 09:10", "Daftar Empat", "25/997404/TK/97404", "", "", "", "", "", "", "", "", "Badan Contoh Geospasial", "", "", "", "",
    "Pak Siapa", "", "", "", "", "", ""]) + "\n"
CSV_SALAH = CSV.replace("25/997303/TK/97303", "25-997303") + "3;22/503360/TK/55010;Firsty;\n"
CSV_RESPON = '''Timestamp,Email Address,Nama Mahasiswa,NIM,Pelaksanaan Kerja Praktik,Nama Pembimbing Instansi,Judul Laporan Kerja Praktik,"Materi Penilaian: Kerajinan, kedisiplinan",Materi Penilaian: Daya tangkap terhadap pekerjaan,Materi Penilaian: Kemampuan menyelesaikan pekerjaan ,Materi Penilaian: Tanggung jawab terhadap pekerjaan ,Materi Penilaian: Hubungan terhadap masyarakat,Materi Penilaian: Akhlak/Perilaku,Materi Penilaian: Kepercayaan diri,Materi Penilaian: Keterampilan,Keterampilan khusus/kajian,Saran untuk mahasiswa
1/20/2027 10:00:00,mentor@big.go.id,Uji Satu,25/997301/TK/97301,Jan-Feb 2027,Mentor BIG,Laporan,9,9,8,8,9,9,8,9,Teliti,Pertahankan
1/20/2027 10:05:00,mentor@big.go.id,Uji Dua,997302,Jan-Feb 2027,Mentor BIG,Laporan,8,8,8,8,8,8,8,8,,
1/20/2027 10:09:00,x@y.z,Salah NIM,24/000000/TK/00000,,Orang,,7,7,7,7,7,7,7,7,,
'''

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Hub & dosen DYN (2025/2026)
    d = page_as(br, "diyono@ugm.ac.id", "Diyono")
    d.goto(BASE + "#/"); ready(d)
    kartu = d.locator("article.module", has_text="Kerja Praktik")
    cek("Versi baru" in kartu.inner_text() and "Penilaian Saya" in kartu.inner_text(), "hub: modul Kerja Praktik versi baru")
    cek(d.locator("#mainNav a:has-text('Kerja Praktik') .tag").count() == 0, "menu atas: Kerja Praktik tanpa tanda “lama”")
    cek("versi lama" not in d.locator("#app").inner_text(), "hub: tidak ada lagi modul versi lama")
    cek("menunggu penilaian Anda" in kartu.inner_text(), "hub: jumlah KP menunggu tampil")
    shot(d, "01_hub")
    d.goto(BASE + "#/kp"); ready(d)
    cek(d.locator("article.kp-card").count() == 3, "DYN: 3 kartu kelompok bimbingan 2025/2026")
    k40 = d.locator("article.kp-card", has_text="Kelompok 40")
    cek("PT KAI DAOP 6" in k40.inner_text() and "Belum dinilai" in k40.inner_text(), "kartu kel. 40: instansi & status belum dinilai")
    d.select_option("select[aria-label='Saring kelompok']", "perlu")
    cek(d.locator("article.kp-card").count() == 1, "saring “Perlu penilaian”: 1 kelompok")
    shot(d, "02_kp_penilaian_saya")
    d.locator("article.kp-card a.btn:has-text('Nilai Dosen')").click(); ready(d)
    cek(d.locator(".kk-matrix tbody tr").count() == 6 and d.locator(".kk-matrix thead .kk-mhs").count() == 2, "formulir dosen: 6 CPMK × 2 mahasiswa")
    cek(d.locator(".tabs a").count() == 2 and "Pembimbing Instansi" in d.locator(".tabs a").nth(1).inner_text(), "tab Dosen / Instansi di formulir")
    d.locator(".kk-matrix tbody tr").first.locator("input").first.fill("80")
    url_form = d.url
    d.evaluate("location.hash = '#/kp/rekap'")
    d.wait_for_selector("#dialog.dlg-alert[open]")
    dl_txt = d.locator("#dialog[open]").inner_text()
    cek("Perubahan belum disimpan" in dl_txt and d.locator("#dialog[open] .dlg-ikon.warn").count() == 1,
        "dialog bergaya “Perubahan belum disimpan” (bukan window.confirm) saat pindah halaman")
    shot(d, "02b_dialog_belum_disimpan", full=False)
    d.click("#dialog[open] button:has-text('Tetap di halaman ini')"); d.wait_for_timeout(400)
    cek(d.url == url_form and d.locator(".kk-matrix tbody tr").first.locator("input").first.input_value() == "80",
        "“Tetap di halaman ini”: URL kembali & isian tidak hilang")
    d.click("button:has-text('Simpan draf')")
    cek("Draf tersimpan" in toast(d), "draf dosen tersimpan"); ready(d)
    d.click("button:has-text('Kirim & kunci nilai')")
    cek("skor kosong" in toast(d), "kirim dengan skor kosong ditolak di browser")
    isi_semua(d, lambda i: 75 + i)
    cek(d.locator(".kk-foot").first.inner_text().count("77.50") == 2, "nilai dosen (rerata 75..80) = 77,50 untuk kedua mahasiswa")
    d.click("button:has-text('Kirim & kunci nilai')"); konfirmasi(d)
    cek("terkirim" in toast(d), "nilai dosen kel. 40 terkirim & terkunci"); ready(d)
    cek("#/kp" in d.url and d.locator("article.kp-card", has_text="Kelompok 40").locator(".kp-komp-item").first.locator(".badge.ok").count() == 1,
        "kembali ke kartu: komponen dosen kel. 40 = final")
    d.locator("article.kp-card", has_text="Kelompok 40").locator("a.btn:has-text('Nilai Instansi')").click(); ready(d)
    cek(d.locator(".kk-matrix tbody tr").count() == 8 and d.locator("table.kp-ins tbody tr").count() == 2, "formulir instansi: 8 CPMK + tabel pembimbing instansi")
    cek(d.locator("button:has-text('Muat dari Google Form')").is_disabled(), "tanpa respons form: tombol muat nonaktif")
    isi_semua(d, lambda i: 90)
    d.click("button:has-text('Kirim & kunci nilai')")
    cek("Nama pembimbing instansi" in toast(d), "nama pembimbing instansi wajib sebelum kirim")
    d.locator("table.kp-ins tbody tr").first.locator("input").first.fill("Ir. Mentor KAI")
    d.locator("table.kp-ins tbody tr").first.locator("input[type=url]").fill("https://drive.google.com/bukti-kai")
    d.click("button:has-text('Samakan dengan baris pertama')"); toast(d)
    cek(d.locator("table.kp-ins tbody tr").nth(1).locator("input").first.input_value() == "Ir. Mentor KAI", "samakan data pembimbing instansi ke baris kosong")
    shot(d, "03_form_instansi_manual")
    d.click("button:has-text('Kirim & kunci nilai')"); konfirmasi(d)
    cek("terkirim" in toast(d), "nilai instansi kel. 40 terkirim"); ready(d)
    r = db("select nilai_akhir, huruf from sipintas.v_kp_rekap r join sipintas.kp_periode p on p.id = r.periode_id where p.kode = '2025/2026' and r.kelompok_no = 40")
    cek(len(r) == 2 and all(float(x[0]) == 82.5 and x[1] == "A" for x in r), "rekap DB kel. 40: 0,6×77,5 + 0,4×90 = 82,50 (A)")
    cek(db("select count(*) from sipintas.kp_penilai_instansi pi join sipintas.kp_penilaian p on p.id = pi.penilaian_id join sipintas.kp_kelompok k on k.id = p.kelompok_id "
           "where k.no = 40 and pi.nama = 'Ir. Mentor KAI' and pi.link_bukti = 'https://drive.google.com/bukti-kai'")[0][0] == 2,
        "pembimbing instansi & tautan bukti tersimpan per mahasiswa")

    # ---------- 2. CLV (2026/2027): muat dari Google Form, ubah data KP
    c = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin")
    c.goto(BASE + "#/kp"); ready(c)
    cek(c.locator("article.kp-card").count() == 1 and c.locator("article.kp-card .kp-form-ok").count() == 2, "CLV: kel. 1 2026/2027, 2 respons form ✓")
    c.locator("article.kp-card a.btn:has-text('Nilai Instansi')").click(); ready(c)
    cek("2 dari 2 mahasiswa" in c.locator(".kp-formbox").inner_text(), "panel respons form: 2/2")
    c.click("button:has-text('Muat dari Google Form')")
    cek("dimuat dari Google Form" in toast(c), "muat dari Google Form")
    cek(c.locator(".kk-cell input.kp-dari-form").count() == 16 and c.locator("table.kp-ins tbody tr").first.locator("input").first.input_value() == "Raditya Putra",
        "16 skor (×10) & nama pembimbing instansi terisi dari form")
    cek("87.50" in c.locator(".kk-foot").first.inner_text() and "83.75" in c.locator(".kk-foot").first.inner_text(), "nilai instansi 87,50 & 83,75 (rerata form ×10)")
    c.locator("details.kp-respon summary").click()
    cek("Proaktif" in c.locator("details.kp-respon").inner_text(), "isi respons (keterampilan khusus & saran) dapat dibaca")
    shot(c, "04_form_instansi_gform")
    c.click("button:has-text('Kirim & kunci nilai')"); konfirmasi(c)
    cek("terkirim" in toast(c), "nilai instansi dari form terkirim"); ready(c)
    cek(db("select count(*) from sipintas.kp_penilai_instansi where respon_id is not null")[0][0] == 2, "respons form tercatat dipakai (respon_id)")
    c.locator("article.kp-card a.btn:has-text('Nilai Dosen')").click(); ready(c)
    c.click("button:has-text('Ubah data KP')")
    c.wait_for_selector("#dialog[open]")
    dl = c.locator("#dialog[open]")
    dl.locator("input").nth(0).fill("Balai Penyelidikan dan Pengembangan Teknologi Kebencanaan Geologi (BPPTKG)")
    dl.locator("input[type=date]").nth(0).fill("2026-10-01"); dl.locator("input[type=date]").nth(1).fill("2026-10-31")
    dl.locator("input[type=url]").nth(1).fill("drive.google.com/salah")
    dl.locator(".dlg-foot .btn-primary").click()
    cek("http" in toast(c), "tautan tanpa https ditolak di dialog")
    dl.locator("input[type=url]").nth(1).fill("https://drive.google.com/laporan-1")
    dl.locator(".dlg-foot .btn-primary").click()
    cek("disimpan" in toast(c), "pembimbing menyimpan instansi, tanggal, tautan laporan"); ready(c)
    cek("31 hari" in c.locator(".kv").inner_text() and "BPPTKG" in c.locator("h1, .page-head h1, #app h1").first.inner_text(), "durasi 31 hari & instansi tampil di judul")
    shot(c, "05_form_dosen_clv")

    # ---------- 3. Admin KP
    a = page_as(br, "sigitm@ugm.ac.id", "Sigit M")
    a.goto(BASE + "#/kp"); ready(a)
    cek("#/kp/admin" in a.url, "admin KP (bukan dosen) diarahkan ke halaman admin")
    a.select_option("select[aria-label='Periode KP']", label="Kerja Praktik 2025/2026 · berjalan"); ready(a)
    cek("54 kelompok" in a.locator(".toolbar .muted.small").first.inner_text() and a.locator("table.kk-progres tbody tr").count() == 20,
        "matriks 54 kelompok (20 per halaman)")
    a.select_option("select[aria-label='Saring kelompok']", "belum")
    cek("12 dari 54" in a.locator(".toolbar .muted.small").first.inner_text(), "saring: 12 kelompok masih ada penilaian belum final")
    shot(a, "06_admin_matriks")
    a.locator("table.kk-progres tbody tr", has_text="Kel 11").locator(".kk-selbtn").first.click()
    a.wait_for_selector("#dialog[open] .dlg-body h2")
    cek("Draf tersimpan" in a.locator("#dialog[open]").inner_text() and "5/6" in a.locator("#dialog[open]").inner_text(),
        "kel. 11 (keputusan No 28): dosen draf, 5/6 skor — butir 5 belum diisi")
    a.locator("#dialog[open] .dlg-foot button:has-text('Tutup')").click()
    a.click("button:has-text('+ Periode baru')")
    a.wait_for_selector("#dialog[open]")
    a.locator("#dialog[open] input").nth(0).fill("2027/2028")
    a.locator("#dialog[open] input[type=url]").fill("https://forms.gle/ujiKP")
    a.locator("#dialog[open] .dlg-foot .btn-primary").click()
    cek("dibuat" in toast(a), "periode 2027/2028 dibuat (komponen & rubrik disalin)"); ready(a)
    cek("forms.gle/ujiKP" in a.locator(".kk-periode").inner_text() and a.locator(".notice.warn", has_text="tertutup").count() == 1,
        "tautan form tersimpan; komponen tertutup")
    a.click(".tabs button:has-text('Upload kelompok (CSV)')")
    a.locator("textarea[aria-label='Isi CSV']").fill(CSV_SALAH)
    a.click("button:has-text('Periksa')"); a.wait_for_selector(".kk-laporan")
    lap = a.locator(".kk-laporan").inner_text()
    cek("Ditemukan 2 galat" in lap and "25-997303" in lap and "mirip dengan 22/503460" in lap,
        "pratinjau CSV 4 kolom: 2 galat (format NIM, NIM salah ketik)")
    a.locator("textarea[aria-label='Isi CSV']").fill(CSV)
    a.click("button:has-text('Periksa')"); a.wait_for_selector(".kk-laporan .notice.info")
    cek(a.locator("button:has-text('Simpan ke database')").is_enabled(), "CSV valid → tombol simpan aktif")
    a.click("button:has-text('Simpan ke database')"); konfirmasi(a)
    cek("Tersimpan" in toast(a), "CSV kelompok tersimpan"); a.wait_for_timeout(1600); ready(a)
    cek(db("select count(*), count(v.pembimbing_id) from sipintas.v_kp_kelompok v join sipintas.kp_periode p on p.id = v.periode_id where p.kode = '2027/2028'")[0] == (2, 0),
        "kelompok dari CSV: 2 kelompok, pembimbing belum ditentukan")
    # atur pembimbing (seperti KK)
    a.wait_for_selector("table.kk-penilai select[aria-label='Pembimbing kelompok 1']")
    cek(a.locator(".tabs button.active").inner_text() == "Atur pembimbing", "setelah upload langsung ke tab Atur pembimbing")
    a.check("input[aria-label='Pilih semua kelompok']")
    a.select_option("select[aria-label='Dosen untuk isi massal']", label=a.locator("select[aria-label='Dosen untuk isi massal'] option", has_text="DYN ·").inner_text())
    a.click("button:has-text('Terapkan ke kelompok tercentang')"); toast(a)
    a.select_option("select[aria-label='Pembimbing kelompok 2']", label=a.locator("select[aria-label='Pembimbing kelompok 2'] option", has_text="BKC ·").inner_text())
    cek("2 perubahan belum disimpan" in a.locator(".scorebar").inner_text() and a.locator("select.kk-ubah").count() == 2, "isi massal + ubah satu: 2 perubahan tersorot")
    cek("DYN" in a.locator("details.kk-beban").text_content() and "2 dosen" in a.locator("details.kk-beban summary").inner_text(), "ringkasan beban dosen (2 dosen)")
    shot(a, "06b_atur_pembimbing")
    # perubahan belum disimpan → dialog saat pindah tab hash
    a.evaluate("location.hash = '#/kp/rekap'")
    a.wait_for_selector("#dialog.dlg-alert[open]")
    a.click("#dialog[open] button:has-text('Tetap di halaman ini')"); a.wait_for_timeout(400)
    cek("#/kp/admin" in a.url and a.locator("select.kk-ubah").count() == 2, "admin: dialog muncul, tetap di halaman, pilihan tidak hilang")
    a.click(".scorebar button:has-text('Simpan perubahan')")
    cek("2 kelompok diperbarui" in toast(a), "pembimbing tersimpan (kp_atur_pembimbing)"); ready(a)
    cek(db("select string_agg(v.pembimbing_kode, ',' order by v.no) from sipintas.v_kp_kelompok v join sipintas.kp_periode p on p.id = v.periode_id where p.kode = '2027/2028'")[0][0] == "DYN,BKC",
        "DB: kel. 1 DYN, kel. 2 BKC")
    # data KP diisi interaktif lewat dialog kelompok
    a.click(".tabs button:has-text('Kelompok & progres')")
    a.wait_for_selector("table.kk-progres button.kk-kel")
    def isi_kelompok(no, inst, mulai, selesai, proposal=None, pemb=None, ket=None):
        a.locator("table.kk-progres button.kk-kel", has_text=f"Kel {no}").first.click()
        a.wait_for_selector("#dialog[open] .dlg-body h2")
        dl = a.locator("#dialog[open]")
        if pemb: dl.locator("select").first.select_option(label=dl.locator("select").first.locator("option", has_text=pemb + " ·").inner_text())
        dl.locator(".field", has_text="Instansi tempat KP").locator("input").fill(inst)
        dl.locator("input[type=date]").nth(0).fill(mulai); dl.locator("input[type=date]").nth(1).fill(selesai)
        if proposal: dl.locator("input[type=url]").first.fill(proposal)
        dl.locator("button:has-text('Simpan data KP')").click()
        cek(f"Data KP kelompok {no} diperbarui" in toast(a), f"admin mengisi data KP kel. {no} lewat dialog kelompok")
        if ket:
            dl.locator(f"button[aria-label='Ubah {ket[0]}']").click()
            dl.locator(f"input[aria-label='Keterangan {ket[0]}']").fill(ket[1])
            dl.locator("button:has-text('Simpan keterangan')").click()
            cek("diperbarui" in toast(a), "keterangan anggota disimpan dari dialog kelompok")
        dl.locator(".dlg-foot button:has-text('Tutup')").click(); ready(a)
        a.wait_for_selector("table.kk-progres button.kk-kel")
    isi_kelompok(1, "Badan Informasi Geospasial", "2027-01-04", "2027-02-12", "https://drive.google.com/proposal-1", pemb="HST", ket=("25/997302/TK/97302", "izin sakit 3 hari"))
    isi_kelompok(2, 'PT "Contoh" Survei', "2027-02-01", "2027-03-15")
    k = db("select v.no, v.instansi, v.tanggal_mulai::text, v.tanggal_selesai::text, v.pembimbing_kode, v.link_proposal from sipintas.v_kp_kelompok v join sipintas.kp_periode p on p.id = v.periode_id where p.kode = '2027/2028' order by v.no")
    cek(k == [(1, "Badan Informasi Geospasial", "2027-01-04", "2027-02-12", "HST", "https://drive.google.com/proposal-1"),
              (2, 'PT "Contoh" Survei', "2027-02-01", "2027-03-15", "BKC", None)]
        and db("select keterangan from sipintas.v_kp_anggota where nim = '25/997302/TK/97302'")[0][0] == "izin sakit 3 hari",
        "DB: instansi (dengan kutip), tanggal, tautan, pembimbing diganti HST, keterangan anggota")
    # kelola anggota tanpa unggah ulang: tambah → pindah (kelompok baru) → tukar → kembalikan
    a.locator("table.kk-progres button.kk-kel", has_text="Kel 2").first.click()
    a.wait_for_selector("#dialog[open] table.prgg-anggota tbody tr td:nth-child(2)")
    dl = a.locator("#dialog[open]")
    baris_nim = lambda: [t.strip() for t in dl.locator("table.prgg-anggota tbody tr:not(.prgg-edit) td:nth-child(2)").all_inner_texts()]
    dl.locator("input[aria-label='NIM anggota baru']").fill("25/997304/tk/97304")
    dl.locator("input[aria-label='Nama anggota baru']").fill("Uji Empat")
    dl.locator("button:has-text('+ Tambah')").click()
    cek("Mahasiswa baru 25/997304/TK/97304" in toast(a), "tambah anggota baru dari dialog kelompok")
    a.wait_for_function("document.querySelectorAll('#dialog[open] table.prgg-anggota tbody tr').length === 2")
    shot(a, "06c_kelola_anggota", full=False)
    dl.locator("button[aria-label='Ubah 25/997304/TK/97304']").click()
    dl.locator("input[aria-label='Pindah ke kelompok']").fill("3")
    dl.locator("button:has-text('Pindahkan')").click()
    cek("dipindah ke kelompok 3" in toast(a) and "Kelompok 3 belum ada" in dl.locator(".notice.warn").inner_text(),
        "pindah ke kelompok 3 (belum ada → dibuat, ada peringatan atur pembimbing)")
    a.wait_for_function("document.querySelectorAll('#dialog[open] table.prgg-anggota tbody tr').length === 1")
    dl.locator("button[aria-label='Ubah 25/997303/TK/97303']").click()
    sel_t = dl.locator("select[aria-label='Tukar dengan']")
    sel_t.select_option(label=sel_t.locator("option", has_text="25/997304").inner_text())
    shot(a, "06d_tukar_anggota", full=False)
    dl.locator("button:has-text('Tukar')").click()
    cek("ditukar dengan" in toast(a), "tukar anggota kel. 2 ⇄ kel. 3")
    a.wait_for_timeout(500)
    cek(baris_nim() == ["25/997304/TK/97304"]
        and db("select v.no from sipintas.v_kp_anggota a join sipintas.v_kp_kelompok v on v.id = a.kelompok_id where a.nim = '25/997303/TK/97303'")[0][0] == 3,
        "DB: 997304 di kel. 2, 997303 di kel. 3")
    dl.locator("input[aria-label='NIM anggota baru']").fill("25/997303/TK/97303")
    dl.locator("button:has-text('+ Tambah')").click()
    cek("dipindah dari kelompok 3 ke kelompok 2" in toast(a), "tambah NIM anggota kelompok lain = memindahkan")
    a.wait_for_function("document.querySelectorAll('#dialog[open] table.prgg-anggota tbody tr').length === 2")
    keluar = dl.locator("table.prgg-anggota tbody tr", has_text="25/997304").locator("button:has-text('Keluarkan')")
    keluar.click(); dl.locator("button:has-text('Yakin keluarkan?')").click()
    cek("dikeluarkan dari kelompok 2" in toast(a), "keluarkan anggota (konfirmasi dua klik)")
    a.wait_for_function("document.querySelectorAll('#dialog[open] table.prgg-anggota tbody tr').length === 1")
    cek(baris_nim() == ["25/997303/TK/97303"] and db("select count(*) from core.mahasiswa where nim = '25/997304/TK/97304'")[0][0] == 1,
        "kel. 2 kembali berisi 997303; data mahasiswa yang dikeluarkan tetap ada")
    dl.locator(".dlg-foot button:has-text('Tutup')").click(); ready(a)
    a.wait_for_selector("table.kk-progres button.kk-kel")
    cek(a.locator("table.kk-progres button.kk-kel", has_text="Kel 3").count() == 1, "matriks disegarkan setelah dialog ditutup (kel. 3 tampil)")
    a.click(".tabs button:has-text('Komponen & rubrik')"); a.wait_for_selector(".kk-switch input")
    for sw in a.locator(".kk-switch input").all(): sw.check(); toast(a)
    cek(db("select bool_and(dibuka) from sipintas.kp_komponen k join sipintas.kp_periode p on p.id = k.periode_id where p.kode = '2027/2028'")[0][0], "kedua komponen dibuka")
    cek(a.locator("table.data tbody tr:visible").count() == 14, "rubrik 6 + 8 CPMK tampil")
    # respons Google Form
    a.click(".tabs button:has-text('Respons Google Form')")
    a.wait_for_selector("text=Respons tersimpan")
    cek(a.locator(".stats:visible .stat").first.locator("b").inner_text() == "2", "tab respons: 2 respons (impor)")
    a.locator("textarea[aria-label='Isi CSV']").fill(CSV_RESPON)
    a.click("button:has-text('Periksa')"); a.wait_for_selector(".kk-laporan")
    lap = a.locator(".kk-laporan").inner_text()
    cek("3\nRespons baru" in lap and "2\nNIM cocok" in lap, "pratinjau CSV respons: 3 baru, 2 cocok (termasuk NIU saja)")
    a.click("button:has-text('Simpan ke database')"); konfirmasi(a)
    cek("Tersimpan" in toast(a), "respons CSV tersimpan"); a.wait_for_timeout(1600)
    a.wait_for_selector("text=Respons tersimpan")
    a.select_option("select[aria-label='Saring respons']", "tidak")
    a.locator("button:has-text('Tautkan')").first.click()
    a.wait_for_selector("#dialog[open] textarea"); a.locator("#dialog[open] textarea").fill("25/997303/TK/97303")
    a.locator("#dialog[open] .dlg-foot .btn-primary").click()
    cek("disimpan" in toast(a), "respons NIM salah ditautkan manual"); a.wait_for_timeout(500)
    cek(db("select count(*) from sipintas.kp_respon_instansi where mahasiswa_id is null")[0][0] == 0, "semua respons kini cocok")
    a.click("button:has-text('Buat token')"); konfirmasi(a)
    a.wait_for_selector("#dialog[open] code")
    tok = a.locator("#dialog[open] code").first.inner_text()
    cek(tok.startswith("kp_") and len(tok) > 60, "token webhook ditampilkan sekali")
    shot(a, "07_admin_token", full=False)
    a.locator("#dialog[open] .dlg-foot .btn-primary").click(); a.wait_for_timeout(800)
    cek("Token aktif" in a.locator("#app").inner_text(), "status token aktif")
    shot(a, "08_admin_respon")
    # dosen HST melihat kelompok baru & respons form
    hs = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
    hs.goto(BASE + "#/kp"); ready(hs)
    hs.select_option("select[aria-label='Periode KP']", label=hs.locator("select[aria-label='Periode KP'] option", has_text="2027/2028").inner_text()); ready(hs)
    kk = hs.locator("article.kp-card", has_text="Badan Informasi Geospasial")
    cek(kk.count() == 1 and kk.locator(".kp-form-ok").count() == 2, "HST (pembimbing baru) melihat kel. 1 2027/2028 + 2 respons form")
    # hapus kelompok (tanpa nilai) & hapus periode 2026/2027 (data tes, sudah bernilai)
    a.goto(BASE + "#/kp/admin"); ready(a)
    a.select_option("select[aria-label='Periode KP']", label=a.locator("select[aria-label='Periode KP'] option", has_text="2027/2028").inner_text()); ready(a)
    a.click(".tabs button:has-text('Kelompok & progres')")
    a.wait_for_selector("table.kk-progres button.kk-kel")
    a.locator("table.kk-progres button.kk-kel", has_text="Kel 2").first.click()
    a.wait_for_selector("#dialog[open] .dlg-body h2")
    a.click("#dialog[open] button:has-text('Hapus kelompok')")
    a.wait_for_selector("#dialog[open] .dlg-foot .btn-danger")
    cek("Belum ada nilai" in a.locator("#dialog[open]").inner_text() and a.locator("#dialog[open] input[aria-label='Ketik HAPUS']").count() == 0,
        "hapus kelompok tanpa nilai: konfirmasi sederhana")
    a.click("#dialog[open] .dlg-foot .btn-danger")
    cek("dihapus" in toast(a), "kelompok 2 dihapus"); ready(a)
    cek(db("select count(*) from sipintas.kp_kelompok k join sipintas.kp_periode p on p.id = k.periode_id where p.kode = '2027/2028'")[0][0] == 2
        and db("select count(*) from core.mahasiswa where nim = '25/997303/TK/97303'")[0][0] == 1, "DB: kel. 1 & 3 tersisa; data mahasiswa tetap ada")
    a.select_option("select[aria-label='Periode KP']", label=a.locator("select[aria-label='Periode KP'] option", has_text="2026/2027").inner_text()); ready(a)
    a.click("button:has-text('Hapus periode')")
    a.wait_for_selector("#dialog[open] input[aria-label='Ketik kode periode']")
    cek("1 kelompok" in a.locator("#dialog[open]").inner_text(), "dialog hapus periode menyebut jumlah kelompok")
    shot(a, "08b_hapus_periode", full=False)
    a.fill("#dialog[open] input[aria-label='Ketik kode periode']", "2026")
    a.click("#dialog[open] .dlg-foot .btn-danger")
    cek("2026/2027" in toast(a) and a.locator("#dialog[open]").count() == 1, "kode konfirmasi salah ditolak")
    a.fill("#dialog[open] input[aria-label='Ketik kode periode']", "2026/2027")
    a.click("#dialog[open] .dlg-foot .btn-danger")
    cek("dihapus" in toast(a), "periode 2026/2027 dihapus"); ready(a)
    cek(db("select count(*) from sipintas.kp_periode where kode = '2026/2027'")[0][0] == 0
        and db("select count(*) from sipintas.kp_respon_instansi where nim_teks in ('23/521212/TK/57490','23/522347/TK/57651')")[0][0] >= 2
        and a.locator("select[aria-label='Periode KP'] option", has_text="2026/2027").count() == 0,
        "DB: periode 2026/2027 hilang dari daftar; respons Google Form tetap tersimpan")
    # format pendaftaran Google Form (1 baris = 1 kelompok, tanpa nomor) + atribut opsional, di periode baru 2028/2029
    a.click("button:has-text('+ Periode baru')"); a.wait_for_selector("#dialog[open]")
    a.locator("#dialog[open] input").nth(0).fill("2028/2029")
    a.locator("#dialog[open] .dlg-foot .btn-primary").click()
    cek("dibuat" in toast(a), "periode 2028/2029 dibuat"); ready(a)
    a.click(".tabs button:has-text('Upload kelompok (CSV)')")
    a.locator("textarea[aria-label='Isi CSV']").fill(CSV_DAFTAR)
    a.click("button:has-text('Periksa')"); a.wait_for_selector(".kk-laporan")
    lap = a.locator(".kk-laporan").inner_text(); hasil = a.locator(".kk-laporan").locator("xpath=..").inner_text()
    cek("Format pendaftaran terdeteksi" in hasil and "nomor kelompok diberikan otomatis" in hasil and "Timestamp" in hasil and "KRS" in hasil,
        "format pendaftaran dikenali; kolom Timestamp/KRS/… disebut diabaikan")
    prat = a.locator(".kk-laporan .card", has_text="Pratinjau kelompok")
    cek(prat.locator("tbody tr").count() == 2 and "25/997401/TK/97401 · Daftar Satu" in prat.inner_text() and "25/997403/TK/97403" in prat.inner_text()
        and "NRW · Prof. Ir. Nurrohmat Widjajanti" in prat.inner_text() and "PT Contoh Survei Nusantara" in prat.inner_text()
        and "Ibu Contoh (0812-0000-0000)" in prat.inner_text() and "Pak Siapa (tidak dikenali)" in prat.inner_text(),
        "pratinjau: 2 kelompok (3 + 1 mahasiswa), pembimbing dari nama bergelar, kontak, yang tak dikenal ditandai")
    shot(a, "06e_pratinjau_pendaftaran")
    a.click("button:has-text('Simpan ke database')"); konfirmasi(a)
    cek("Tersimpan" in toast(a), "CSV pendaftaran tersimpan"); a.wait_for_timeout(1600); ready(a)
    k = db("select v.no, v.jumlah_anggota, v.instansi, v.alamat_instansi, v.kontak_instansi, v.judul_usulan, v.pembimbing_kode, v.tanggal_mulai::text, v.tanggal_selesai::text "
           "from sipintas.v_kp_kelompok v join sipintas.kp_periode p on p.id = v.periode_id where p.kode = '2028/2029' order by v.no")
    cek(k == [(1, 3, "PT Contoh Survei Nusantara", "Jl. Contoh No. 1, Sleman", "Ibu Contoh (0812-0000-0000)", "Pemetaan Bidang Tanah untuk Pengadaan Tanah", "NRW", "2026-10-05", "2026-12-04"),
              (2, 1, "Badan Contoh Geospasial", None, None, None, None, None, None)]
        and db("select email from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '25/997401/TK/97401'")[0][0] == "daftar.satu.kp@mail.ugm.ac.id",
        "DB: kel. 1 lengkap (3 anggota, instansi, alamat, kontak, judul, NRW, 5 Okt–4 Des), kel. 2 tanpa pembimbing; email mhs 1 tersimpan")
    a.click(".tabs button:has-text('Kelompok & progres')")
    a.wait_for_selector("table.kk-progres button.kk-kel")
    a.locator("table.kk-progres button.kk-kel", has_text="Kel 1").first.click()
    a.wait_for_selector("#dialog[open] .dlg-body h2")
    cek(a.locator("#dialog[open] .field", has_text="Kontak instansi").locator("input").input_value() == "Ibu Contoh (0812-0000-0000)",
        "dialog kelompok menampilkan kontak instansi")
    a.locator("#dialog[open] .dlg-foot button:has-text('Tutup')").click(); ready(a)
    a.click("button:has-text('Hapus periode')")
    a.wait_for_selector("#dialog[open] input[aria-label='Ketik kode periode']")
    a.fill("#dialog[open] input[aria-label='Ketik kode periode']", "2028/2029")
    a.click("#dialog[open] .dlg-foot .btn-danger")
    cek("dihapus" in toast(a), "periode uji 2028/2029 dihapus"); ready(a)

    # ---------- 4. Pemantau
    pm = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
    pm.goto(BASE + "#/kp/rekap"); ready(pm)
    pm.select_option("select[aria-label='Periode KP']", label=pm.locator("select[aria-label='Periode KP'] option", has_text="2025/2026").inner_text()); ready(pm)
    cek("128 dari 128" in pm.locator(".toolbar .muted.small").first.inner_text(), "rekap 2025/2026: 128 mahasiswa")
    cek(pm.locator(".stat", has_text="Nilai akhir lengkap").locator("b").inner_text() == "97", "97 nilai akhir lengkap (95 impor + 2 kel. 40)")
    pm.select_option("select[aria-label='Dosen pembimbing']", "DYN")
    cek("5 dari 128" in pm.locator(".toolbar .muted.small").first.inner_text(), "saring per pembimbing (DYN: 5 mahasiswa)")
    pm.locator("table.data tbody tr.click").first.click()
    pm.wait_for_selector("#dialog[open] table")
    pm.wait_for_timeout(300)
    rinci = pm.locator("#dialog[open]").inner_text()
    cek("Dosen Pembimbing" in rinci and "Pelaksanaan" in rinci, "rincian per komponen + data KP")
    cek("null" not in rinci and "undefined" not in rinci, "rincian tanpa tulisan “null”")
    judul = pm.locator("#dialog[open] h2").first.inner_text()
    no_kel = judul.rsplit("Kelompok", 1)[-1].strip()
    tg = db(f"select to_char(p.tanggal, 'FMDD'), to_char(p.tanggal, 'YYYY') from sipintas.v_kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id join sipintas.kp_periode pr on pr.id = k.periode_id where pr.kode = '2025/2026' and k.no = {int(no_kel)} and p.komponen_kode = 'pembimbing'")
    baris_tgl = rinci.split("Tanggal penilaian", 1)[-1].split("\n")[1] if "Tanggal penilaian" in rinci else ""
    cek("Tanggal penilaian" in rinci and (tg[0][0] is None and "—" in baris_tgl or tg[0][0] is not None and baris_tgl.startswith(tg[0][0] + " ") and tg[0][1] in baris_tgl),
        f"rincian menampilkan tanggal penilaian dosen pembimbing ({baris_tgl})")
    pm.keyboard.press("Escape")
    with pm.expect_download() as dl:
        pm.click("button:has-text('Unduh CSV')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read()
    cek(isi.startswith('"Kelompok","NIM","Nama"') and "Dosen Pembimbing (60%)" in isi and isi.count("\n") == 5, "unduh CSV rekap (5 baris tersaring)")
    kepala = pm.locator("table.data thead").first.inner_text()
    cek("lama" not in kepala.lower() and "lama" not in isi.split("\n")[0].lower(), "rekap & CSV tanpa kolom Nilai lama / Huruf lama")
    shot(pm, "09_rekap_pemantau")
    pm.click(".tabs button:has-text('Capaian CPMK')"); pm.wait_for_selector("text=Unduh capaian per mahasiswa")
    cek(pm.locator(".card h2", has_text="Dosen Pembimbing").count() == 1 and pm.locator(".card table.data tbody tr").count() == 14, "capaian CPMK per komponen (6 + 8)")
    pm.click(".tabs button:has-text('Progres penilaian')"); pm.wait_for_selector("table.kk-progres")
    cek(pm.locator("table.kk-progres .kk-selbtn").count() == 0, "progres pemantau hanya-baca")
    pm.goto(BASE + "#/kp/admin"); ready(pm)
    cek("khusus admin KP" in pm.locator("#app").inner_text(), "pemantau tidak bisa membuka admin KP")

    # ---------- 5. Ponsel & batas akses
    m = page_as(br, "diyono@ugm.ac.id", "Diyono", w=390, h=844)
    m.goto(BASE + "#/kp"); ready(m)
    cek(m.locator("article.kp-card").count() == 3, "tampilan ponsel: kartu KP")
    shot(m, "10_ponsel_kartu")
    m.locator("article.kp-card", has_text="Kelompok 40").locator("a.btn").last.click(); ready(m)
    shot(m, "11_ponsel_instansi")
    hm = page_as(br, "helmy@ugm.ac.id", "Helmy")
    hm.goto(BASE + "#/kp/rekap"); ready(hm)
    cek("hanya untuk admin dan pemantau KP" in hm.locator("#app").inner_text(), "admin skripsi tidak bisa membuka rekap KP")
    mail = db("select o.email from core.orang o join sipintas.kp_anggota a on a.mahasiswa_id = o.id where o.email is not null limit 1")[0][0]
    mh = page_as(br, mail, "Mahasiswa")
    mh.goto(BASE + "#/kp"); ready(mh)
    cek(mh.locator("article.kp-card").count() == 0, "mahasiswa tidak melihat kartu KP")
    d.goto(BASE + "#/kp/admin"); ready(d)
    cek("khusus admin KP" in d.locator("#app").inner_text(), "dosen biasa tidak bisa membuka admin KP")
    d.goto(BASE + "#/kp/nilai/" + db("select p.id::text from sipintas.kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id "
                                       "where k.pembimbing_id <> (select orang_id from core.dosen where kode_dosen='DYN') limit 1")[0][0]); ready(d)
    cek("tidak ditemukan" in d.locator("#app").inner_text().lower(), "dosen tidak bisa membuka formulir kelompok lain")
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("ERROR KONSOL:"); [print(" ", e) for e in errors]; raise SystemExit(1)
print("Tanpa error konsol.")
