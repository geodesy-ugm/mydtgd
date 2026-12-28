"""Uji UI SIPINTAS v2 — modul Kemah Kerja, end-to-end (Chrome headless) terhadap emulator PostgREST lokal.
Alur: dosen (BKC) melengkapi draf shift 3 kelompok 19 → admin KK (sigitm@) melihat matriks, membuat periode baru,
unggah CSV kelompok (pemisah ;) dengan pratinjau galat lalu simpan, membuka komponen, impor eLOK (tempel CSV) →
dosen DAT menilai kelompok baru (Samakan, draf, kirim) → admin buka kunci → pemantau (herisutanta@) rekap & progres →
tampilan ponsel → batas akses (admin skripsi, mahasiswa).
Jalankan: DB "t" = tests/db_semua.sh (semua migrasi, tanpa uji 04), web = tests/siapkan_web_uji.sh /home/claude/web,
emulator: python3 tests/pgrest_mini.py /home/claude/web 8787. Berkas uji lokasi: GEO (lokasi_utm49s/ha/ganda .geojson, .parquet).
19 Des 2026: + soal pilihan Ujian Praktik/eks Pre-test (DYN) dan unduh set lokasi GeoJSON/GeoParquet (diunggah ulang).
27 Des 2026: + Peta Lokasi untuk seluruh dosen (3c, ponsel, batas akses) dan set lokasi hasil suntingan disimpan ulang
(kelompok harus tetap di lokasinya). Ubin peta dasar diganti gambar kosong agar uji tidak bergantung internet.
"""
import base64, json, os, re, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_kk/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a); return k.fetchall() if k.description else None


def sebagai(email, sql, *a):
    """RPC sebagai seseorang (langsung ke DB), untuk menyiapkan data."""
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute("select set_config('request.jwt.claims', %s, true)", (json.dumps({"email": email}),)); k.execute(sql, a)
        return k.fetchall() if k.description else None


def jwt(email):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    return b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "email": email,
        "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"


def sesi(email, nama):
    return {"access_token": jwt(email), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "aud": "authenticated", "role": "authenticated", "email": email,
                     "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


UBIN = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mM8c+bMfwAGgAL+gA3DxQAAAABJRU5ErkJggg==")   # PNG 1x1


def page_as(browser, email, nama, w=1280, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    ctx.route(re.compile(r"arcgisonline\.com|tile\.openstreetmap\.org"), lambda r: r.fulfill(body=UBIN, content_type="image/png"))
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.add_init_script("window.__jalan=0;{const f=window.fetch;window.fetch=(...a)=>{window.__jalan++;return f(...a).finally(()=>{window.__jalan--;});};}")   # banyaknya permintaan yang sedang berjalan, untuk tenang()
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("dialog", lambda d: d.accept())
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(300)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=15000)
    p.wait_for_timeout(250)


def tenang(p):
    """Tunggu sampai tidak ada permintaan ke server selama 150 ms: daftar disegarkan setelah menyimpan, dan penyegaran itu mengosongkan pilihan yang belum dikirim."""
    p.evaluate("() => new Promise((ya) => { let sejak = performance.now(); const cek = () => { const t = performance.now(); if (window.__jalan) sejak = t; t - sejak > 150 ? ya() : setTimeout(cek, 25); }; cek(); })")


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


CSV = """\ufeffkelompok;nim;nama;email
1;23/999201/TK/99201;Uji Satu;
1;23/999202/TK/99202;Uji Dua;uji.dua@mail.ugm.ac.id
1;23/999203/TK/99203;"Uji; Tiga";
2;23/999204/TK/99204;Uji Empat;
2;23/999205/TK/99205;Uji Lima;
"""
CSV_SALAH = CSV.replace("23/999205/TK/99205", "23-999205").replace("uji.dua@mail.ugm.ac.id", "bukan-email")
GEO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data_geo") + "/"

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Dosen BKC: hub → kartu KK → lengkapi draf shift 3 kelompok 19
    d = page_as(br, "bambangkun@ugm.ac.id", "Bambang Kun Cahyono")
    d.goto(BASE + "#/"); ready(d)
    kartu = d.locator("article.module", has_text="Kemah Kerja")
    cek("Versi baru" in kartu.inner_text() and "menunggu" in kartu.inner_text(), "hub: modul KK versi baru + jumlah menunggu")
    shot(d, "01_hub_dosen")
    d.goto(BASE + "#/kk"); ready(d)
    cek(d.locator(".tabs button.active").inner_text().startswith("Shift 3"), "tab default = komponen yang masih ada draf (Shift 3)")
    shot(d, "02_kk_penilaian_saya")
    d.locator("article.kk-card", has_text="Kelompok 19").locator("a.btn").click(); ready(d)
    kosong = d.locator(".kk-cell input").evaluate_all("els => els.filter(e => e.value === '').length")
    cek(kosong == 1, "formulir kelompok 19: 1 skor kosong (dulu 0)")
    shot(d, "03_form_draf")
    d.locator(".kk-cell input").evaluate_all("els => { const e = els.find(x => x.value === ''); e.focus(); }")
    d.keyboard.type("78")
    d.click("button:has-text('Kirim & kunci nilai')")
    d.click(".dialog button:has-text('Ya, kirim nilai')")
    cek("terkirim" in toast(d), "BKC mengirim nilai shift 3 kelompok 19")
    ready(d)
    cek(db("select dikunci from sipintas.v_kk_penilaian where kelompok_no = 19 and komponen_kode = 'shift3'")[0][0], "penilaian final di DB")

    # ---------- 2. Admin KK: matriks, periode baru, unggah CSV
    a = page_as(br, "sigitm@ugm.ac.id", "Sigit M")
    a.goto(BASE + "#/kk"); ready(a)
    cek("#/kk/admin" in a.url, "admin KK (bukan dosen) diarahkan ke halaman admin")
    cek(a.locator("table.kk-progres tbody tr").count() == 20, "matriks kelompok × komponen (20 per halaman)")
    shot(a, "04_admin_matriks")
    a.select_option("select:has(option:has-text('Semua kelompok'))", "belum")
    cek(a.locator("table.kk-progres tbody tr").count() == 4, "filter: 4 kelompok masih punya penilaian belum final")
    a.locator("table.kk-progres tbody tr", has_text="Kel 29").locator("button.kk-selbtn").first.click()
    a.wait_for_selector(".dialog[open]")
    shot(a, "05_admin_dialog_penilaian", full=False)
    a.click(".dialog button:has-text('Tutup')")

    a.click("button:has-text('+ Periode baru')")
    a.fill(".dialog input[placeholder='2026/2027']", "2026/2027")
    a.click(".dialog button:has-text('Buat periode')")
    cek("Periode dibuat" in toast(a), "periode 2026/2027 dibuat (rubrik disalin)")
    ready(a)
    cek(a.locator(".tabs button.active").inner_text().startswith("Upload"), "setelah buat periode langsung ke tab Upload")
    a.locator("textarea.input").fill(CSV_SALAH)
    a.click("button:has-text('Periksa')")
    a.wait_for_selector(".kk-laporan")
    teks = a.locator(".kk-laporan").inner_text()
    cek("galat" in teks.lower() and "bukan-email" in teks and "23-999205" in teks, "pratinjau menolak NIM salah & email tidak valid")
    cek(a.locator("button:has-text('Simpan ke database')").is_disabled(), "tombol simpan nonaktif saat ada galat")
    shot(a, "06_upload_galat")
    path = OUT + "kelompok_uji.csv"
    open(path, "w", encoding="utf-8").write(CSV)
    a.locator("input[type=file]").set_input_files(path)
    cek("kelompok_uji.csv" in a.locator(".kk-drop").inner_text() and a.locator("textarea.input").input_value() == "", "zona file menampilkan nama file; isian tempel dikosongkan")
    a.click("button:has-text('Periksa')")
    a.wait_for_function("document.querySelector('.kk-laporan .notice.info')")
    teks = a.locator(".kk-laporan").inner_text()
    cek("Mahasiswa baru" in teks and "pemisah “;”" in a.locator("#app").inner_text(), "pratinjau file: pemisah ; terdeteksi, 5 mahasiswa baru")
    shot(a, "07_upload_pratinjau")
    a.click("button:has-text('Simpan ke database')")
    a.click(".dialog button:has-text('Simpan')")
    cek("tersimpan" in toast(a).lower(), "daftar kelompok tersimpan")
    cek(db("select count(*) from sipintas.v_kk_anggota a join sipintas.kk_periode p on p.id = a.periode_id where p.kode = '2026/2027'")[0][0] == 5, "5 anggota di DB")
    cek(db("select nama from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '23/999203/TK/99203'")[0][0] == "Uji; Tiga", "sel bertanda kutip berisi ; terbaca utuh")

    # unggahan pertama menetapkan tim polut (diuji di uji_ui_kk_polut.py); dilepas di sini supaya alur di bawah berlaku untuk kelompok tanpa polut
    lepas = sebagai("sigitm@ugm.ac.id", """select sipintas.kk_kelola_anggota(a.kelompok_id, 'polut', jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'polut', false)) from sipintas.kk_anggota a where a.polut""")
    cek(len(lepas) == 2 and db("select count(*) from sipintas.kk_anggota where polut")[0][0] == 0, "2 tim polut dari unggahan CSV dilepas")

    # ---- atur penilai interaktif
    a.wait_for_timeout(1500); ready(a)
    a.click(".tabs button:has-text('Atur penilai')"); a.wait_for_selector("table.kk-penilai")
    shot(a, "08a_penilai_kosong")
    a.locator("table.kk-penilai thead input[type=checkbox]").check()
    a.select_option(".kk-massal select >> nth=0", label="Ujian Praktik")
    dyn = db("select orang_id::text from core.dosen where kode_dosen = 'NRW'")[0][0]
    a.select_option(".kk-massal select >> nth=1", value=dyn)
    a.click("button:has-text('Terapkan ke kelompok tercentang')"); toast(a)
    def pilih(kel, kol, kode):
        oid = db("select orang_id::text from core.dosen where kode_dosen = %s", kode)[0][0]
        a.locator("table.kk-penilai tbody tr").nth(kel - 1).locator("select.kk-pilih").nth(kol).select_option(value=oid)
    for kol, kode in enumerate(["DYN", "DAT", "DYN", "LSH", "PBS"]): pilih(1, kol, kode)
    for kol, kode in enumerate(["NRW", "MBS", "RMY", "BKC", "HRT"]): pilih(2, kol, kode) if kol else None
    cek("10 perubahan" in a.locator(".scorebar").inner_text(), "isi massal + pilihan per sel: 10 perubahan tertunda (disorot)")
    shot(a, "08b_penilai_diubah")
    a.click(".scorebar button:has-text('Simpan perubahan')")
    cek("10 penugasan" in toast(a), "10 penugasan disimpan sekaligus")
    ready(a)
    cek(db("select count(*) from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id where p.kode = '2026/2027' and v.penilai_kode is not null")[0][0] == 10,
        "DB: 10 penugasan dosen")

    # dosen sebelum komponen dibuka: periode baru langsung jadi default walau pilihan periode admin/rekap = periode lama
    t0 = page_as(br, "dediatunggal@ugm.ac.id", "Dedi Atunggal")
    t0.goto(BASE + "#/kk"); ready(t0)
    per_lama = db("select id::text from sipintas.kk_periode where kode = '2025/2026'")[0][0]
    t0.evaluate("id => sessionStorage.setItem('sipintas.kk.periode', id)", per_lama)
    t0.reload(); ready(t0)
    cek("2026/2027" in t0.locator("select[aria-label='Periode Kemah Kerja'] option:checked").inner_text(),
        "periode baru langsung tampil di Penilaian Saya (sebelum komponen dibuka)")
    cek(t0.locator("article.kk-card .badge:has-text('Belum dibuka')").count() == 1 and t0.locator("article.kk-card a:has-text('Lihat rubrik')").count() == 1,
        "kartu komponen tertutup: lencana 'Belum dibuka' + tombol 'Lihat rubrik'")
    cek("belum dibuka oleh admin" in t0.inner_text("body"), "pesan kepala: penilaian belum dibuka admin")
    shot(t0, "08a_dosen_belum_dibuka")
    t0.click("#subNav a:has-text('Peta Lokasi')"); t0.wait_for_selector(".page-head h1:has-text('Peta Lokasi Kemah Kerja')")
    teks = t0.locator("#app").inner_text()
    cek("Peta lokasi Kemah Kerja 2026/2027 belum disiapkan" in teks and "setelah admin Kemah Kerja memasang lokasinya" in teks and t0.locator(".kk-peta").count() == 0,
        "Peta Lokasi: periode tanpa set lokasi → keterangan, bukan galat")
    t0.context.close()

    # ---- kelola anggota tanpa unggah ulang: tambah → pindah (kelompok baru) → tukar → kembalikan → keluarkan → hapus kelompok
    a.click(".tabs button:has-text('Kelompok')"); a.wait_for_selector("table.kk-progres button.kk-kel")
    a.locator("table.kk-progres button.kk-kel", has_text="Kel 2").click()
    a.wait_for_selector("#dialog[open] table.prgg-anggota tbody tr td:nth-child(2)")
    dl = a.locator("#dialog[open]")
    n_baris = lambda n: a.wait_for_function(f"document.querySelectorAll('#dialog[open] table.prgg-anggota tbody tr:not(.prgg-edit)').length === {n}")
    dl.locator("input[aria-label='NIM anggota baru']").fill("23/999206/tk/99206")
    dl.locator("input[aria-label='Nama anggota baru']").fill("Uji Enam")
    dl.locator("button:has-text('+ Tambah')").click()
    cek("Mahasiswa baru 23/999206/TK/99206" in toast(a), "tambah anggota baru dari dialog kelompok (tanpa unggah CSV)")
    n_baris(3)
    dl.locator("button[aria-label='Ubah 23/999206/TK/99206']").click()
    shot(a, "08e_kelola_anggota", full=False)
    dl.locator("input[aria-label='Pindah ke kelompok']").fill("3")
    dl.locator("button:has-text('Pindahkan')").click()
    cek("dipindah ke kelompok 3" in toast(a) and "Kelompok 3 belum ada" in dl.locator(".notice.warn").inner_text(),
        "pindah ke kelompok 3 (belum ada → dibuat, ada peringatan atur penilai)")
    n_baris(2)
    dl.locator("button[aria-label='Ubah 23/999205/TK/99205']").click()
    sel_t = dl.locator("select[aria-label='Tukar dengan']")
    sel_t.select_option(label=sel_t.locator("option", has_text="99206").inner_text())
    dl.locator("button:has-text('Tukar')").click()
    cek("ditukar dengan" in toast(a), "tukar anggota kel. 2 ⇄ kel. 3")
    kel_of = lambda nim: db("select kl.no from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id "
                            "join sipintas.kk_periode p on p.id = kl.periode_id where p.kode = '2026/2027' and m.nim = %s", nim)[0][0]
    cek(kel_of("23/999205/TK/99205") == 3 and kel_of("23/999206/TK/99206") == 2, "DB: 99205 di kel. 3, 99206 di kel. 2")
    a.wait_for_selector("#dialog[open] button[aria-label='Ubah 23/999206/TK/99206']")
    dl.locator("button[aria-label='Ubah 23/999206/TK/99206']").click()
    dl.locator("input[aria-label='Nama 23/999206/TK/99206']").fill("Uji Enam Diubah")
    dl.locator("tr.prgg-edit button:text-is('Simpan data')").click()
    cek("diperbarui" in toast(a) and db("select o.nama from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '23/999206/TK/99206'")[0][0] == "Uji Enam Diubah",
        "ubah nama mahasiswa yang dibuat KK")
    tenang(a)
    sel_t = dl.locator("select[aria-label='Tukar dengan']")
    sel_t.select_option(label=sel_t.locator("option", has_text="99205").inner_text())
    dl.locator("button:has-text('Tukar')").click(); toast(a); tenang(a)
    a.wait_for_selector("#dialog[open] button[aria-label='Ubah 23/999205/TK/99205']")
    n_baris(2)
    dl.locator(".dlg-foot button:has-text('Tutup')").click(); ready(a)
    a.wait_for_selector("table.kk-progres button.kk-kel")
    a.locator("table.kk-progres button.kk-kel", has_text="Kel 3").click()
    a.wait_for_selector("#dialog[open] button[aria-label='Keluarkan 23/999206/TK/99206']")
    tenang(a)   # dialog menyegarkan daftar anggota sekali setelah terbuka
    dl.locator("button[aria-label='Keluarkan 23/999206/TK/99206']").click()
    dl.locator("button[aria-label='Keluarkan 23/999206/TK/99206']:has-text('Yakin keluarkan?')").click()
    cek("dikeluarkan" in toast(a), "keluarkan anggota (klik dua kali untuk konfirmasi)")
    a.wait_for_selector("#dialog[open] td:has-text('Belum ada anggota')")
    a.click("#dialog[open] .dlg-foot button:has-text('Hapus kelompok')")
    a.click(".dialog[open] button:has-text('Hapus kelompok')")
    cek("Kelompok 3 dihapus" in toast(a), "hapus kelompok kosong")
    ready(a)
    cek(db("select string_agg(kl.no || ':' || m.nim, ',' order by kl.no, m.nim) from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id "
           "join core.mahasiswa m on m.orang_id = a.mahasiswa_id join sipintas.kk_periode p on p.id = kl.periode_id where p.kode = '2026/2027'")[0][0]
        == "1:23/999201/TK/99201,1:23/999202/TK/99202,1:23/999203/TK/99203,2:23/999204/TK/99204,2:23/999205/TK/99205",
        "DB: susunan anggota kembali (kel. 1: 3, kel. 2: 2), kelompok 3 terhapus")

    # ---- lokasi: unggah GeoJSON (UTM 49S) → simpan → tetapkan lewat daftar & popup peta
    a.click(".tabs button:has-text('Lokasi')"); a.wait_for_selector(".kk-unggah")
    a.locator(".kk-unggah input[type=file]").set_input_files(GEO + "lokasi_ganda.geojson")
    a.wait_for_selector(".kk-unggah .notice")
    cek("ganda" in a.locator(".kk-unggah").inner_text() and a.locator("button:has-text('Simpan ke server')").is_disabled(), "file dengan kode lokasi ganda ditolak di pratinjau")
    a.locator(".kk-unggah input[type=file]").set_input_files(GEO + "lokasi_utm49s_zstd.parquet")
    a.wait_for_function("document.querySelector('.kk-unggah .notice') && /poligon terbaca/.test(document.querySelector('.kk-unggah .notice').innerText)")
    cek("30 poligon" in a.locator(".kk-unggah").inner_text() and "EPSG:32749" in a.locator(".kk-unggah").inner_text(), "GeoParquet (zstd, UTM 49S) terbaca & dikonversi")
    # luas dalam hektare (urutan fitur terbalik) → terdeteksi otomatis, diurutkan A, B, C, …
    a.locator(".kk-unggah input[type=file]").set_input_files(GEO + "lokasi_ha.geojson")
    a.wait_for_function("document.querySelector('.kk-unggah .notice') && /30 poligon/.test(document.querySelector('.kk-unggah .notice').innerText) && document.querySelector('.kk-lokasi-tabel')")
    baris1 = a.locator(".kk-lokasi-tabel tbody tr").first.locator("td").all_inner_texts()
    cek("hektare" in a.locator(".kk-unggah").inner_text() and baris1[:2] == ["0", "A"] and baris1[2] == "2,89" and baris1[3] == "28.900",
        f"GeoJSON luas dalam ha terdeteksi otomatis, tabel urut lokasi A… ({baris1})")
    shot(a, "08b2_lokasi_ha")
    a.locator("select[aria-label='Satuan luas di file']").select_option("m2")
    a.wait_for_function("/berbeda > 20%/.test(document.querySelector('.kk-unggah').innerText)")
    cek("tampaknya dalam hektare" in a.locator(".kk-unggah").inner_text(), "satuan m² dipaksa untuk nilai ha → peringatan")
    a.locator("select[aria-label='Satuan luas di file']").select_option("")
    a.locator(".kk-unggah input[type=file]").set_input_files(GEO + "lokasi_utm49s.geojson")
    a.wait_for_function("document.querySelector('.kk-unggah .notice') && /30 poligon/.test(document.querySelector('.kk-unggah .notice').innerText)")
    a.wait_for_timeout(800)
    shot(a, "08c_lokasi_pratinjau")
    a.fill(".kk-unggah input[placeholder^='mis.']", "Lokasi uji 2026")
    a.click("button:has-text('Simpan ke server')")
    cek("30 poligon tersimpan" in toast(a), "set lokasi (30 poligon) tersimpan di server")
    ready(a); a.wait_for_selector(".kk-lokasi-daftar select")
    a.wait_for_timeout(800)
    b = db("select bbox from sipintas.kk_lokasi l join sipintas.kk_lokasi_set s on s.id = l.set_id where s.nama = 'Lokasi uji 2026' and l.kode = 'A'")[0][0]
    cek(110.3 < float(b[0]) < 110.5 and -7.9 < float(b[1]) < -7.7, f"koordinat tersimpan dalam WGS84 ({float(b[0]):.4f}, {float(b[1]):.4f})")
    lz = db("select luas from sipintas.kk_lokasi l join sipintas.kk_lokasi_set s on s.id = l.set_id where s.nama = 'Lokasi uji 2026' and l.kode = 'A'")[0][0]
    cek(float(lz) == 28900, f"luas tersimpan dalam m² ({lz})")
    lok_c = db("select l.id from sipintas.kk_lokasi l join sipintas.kk_lokasi_set s on s.id = l.set_id where s.nama = 'Lokasi uji 2026' and l.kode = 'C'")[0][0]
    a.locator(".kk-lokasi-baris").nth(0).locator("select").select_option(value=str(lok_c))
    cek("Kelompok 1 → lokasi C" in toast(a), "kelompok 1 → lokasi C lewat daftar")
    a.locator(".kk-peta path.leaflet-interactive").nth(1).click()
    a.wait_for_selector(".leaflet-popup .kk-popup")
    a.locator(".leaflet-popup select").select_option(label="Kelompok 2")
    a.click(".leaflet-popup button:has-text('Simpan')")
    cek("Kelompok 2 → lokasi B" in toast(a), "kelompok 2 → lokasi B lewat klik poligon di peta")
    a.wait_for_timeout(500)
    shot(a, "08d_lokasi_peta")
    cek(db("select string_agg(no || ':' || lokasi, ',' order by no) from sipintas.kk_kelompok k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027'")[0][0] == "1:C,2:B",
        "DB: lokasi kelompok 1 = C, 2 = B")

    # ---- unduh set lokasi (GeoJSON CRS asal / GeoParquet WGS84) → bisa diunggah lagi
    a.click(".tabs button:has-text('Lokasi')"); a.wait_for_selector(".kk-unduh")
    a.locator(".kk-unduh summary").click()
    cek(a.locator("select[aria-label='Sistem koordinat unduhan']").input_value() == "32749", "unduh: CRS default = CRS asal set (UTM 49S)")
    with a.expect_download() as dl_info:
        a.locator(".kk-unduh button:has-text('Unduh')").click()
    f_gj = "/tmp/unduh_lokasi.geojson"; dl_info.value.save_as(f_gj); toast(a)
    gj = json.load(open(f_gj))
    asli = json.load(open(GEO + "lokasi_utm49s.geojson"))
    fa = [f for f in gj["features"] if f["properties"]["lokasi"] == "A"][0]
    oa = [f for f in asli["features"] if f["properties"]["lokasi"] == "A"][0]
    c1, c0 = fa["geometry"]["coordinates"][0][0], oa["geometry"]["coordinates"][0][0]
    while isinstance(c1[0], list): c1 = c1[0]
    while isinstance(c0[0], list): c0 = c0[0]
    kel_c = [f for f in gj["features"] if f["properties"]["lokasi"] == "C"][0]["properties"]["kelompok"]
    cek(len(gj["features"]) == 30 and gj["crs"]["properties"]["name"].endswith("EPSG::32749") and gj["features"][0]["properties"]["lokasi"] == "A"
        and fa["properties"]["luas"] == 2.89 and kel_c == 1 and abs(c1[0] - c0[0]) < 0.05 and abs(c1[1] - c0[1]) < 0.05,
        f"GeoJSON UTM 49S: 30 poligon urut A…, luas 2,89 ha, kelompok C = 1, koordinat sama dengan file asli (selisih {abs(c1[0]-c0[0]):.3f} m)")
    a.select_option("select[aria-label='Format unduhan']", "parquet")
    cek(a.locator("select[aria-label='Sistem koordinat unduhan']").is_disabled(), "GeoParquet: CRS dikunci WGS 84")
    with a.expect_download() as dl_info:
        a.locator(".kk-unduh button:has-text('Unduh')").click()
    f_pq = "/tmp/unduh_lokasi.parquet"; dl_info.value.save_as(f_pq); toast(a)
    try:
        import geopandas as gpd
        gdf = gpd.read_parquet(f_pq)
        luas_utm = gdf.to_crs(32749).area.iloc[0] / 10000
        cek(len(gdf) == 30 and gdf.crs is not None and gdf.crs.is_geographic and gdf.crs.equals("OGC:CRS84") and list(gdf.columns[:4]) == ["id", "lokasi", "luas", "kelompok"]
            and abs(luas_utm - 2.89) < 0.01, f"GeoParquet terbaca geopandas: 30 baris, WGS 84, luas geometri {luas_utm:.3f} ha")
    except ImportError:
        cek(os.path.getsize(f_pq) > 1000, "GeoParquet terunduh")
    # unggah ulang hasil unduhan (alur QGIS) → terbaca: 30 poligon, luas hektare
    a.evaluate("document.querySelector('.kk-unggah').open = true")
    for f_up, cek_crs in ((f_gj, "EPSG:32749"), (f_pq, "WGS 84")):
        a.locator(".kk-unggah input[type=file]").set_input_files(f_up)
        a.wait_for_function("document.querySelector('.kk-unggah .notice') && /30 poligon/.test(document.querySelector('.kk-unggah .notice').innerText) && document.querySelector('.kk-lokasi-tabel')")
        a.wait_for_timeout(500)
        teks = a.locator(".kk-unggah").inner_text()
        b1 = a.locator(".kk-lokasi-tabel tbody tr").first.locator("td").all_inner_texts()
        cek(cek_crs in teks and "hektare" in teks and b1[:4] == ["0", "A", "2,89", "28.900"], f"unggah ulang {os.path.basename(f_up)}: 30 poligon, {cek_crs}, luas ha terdeteksi")
    shot(a, "08c_unduh_lokasi")
    a.fill(".kk-unggah input[placeholder^='mis.']", "Lokasi uji 2026 (revisi)")
    a.click("button:has-text('Simpan ke server')")
    cek("30 poligon tersimpan; 2 kelompok otomatis terhubung" in toast(a), "hasil unduhan disimpan sebagai set baru: 2 kelompok otomatis terhubung")
    ready(a); a.wait_for_selector(".kk-lokasi-daftar select")
    cek(db("select string_agg(k.no || ':' || k.lokasi, ',' order by k.no) from sipintas.kk_kelompok k join sipintas.kk_periode p on p.id = k.periode_id "
           "join sipintas.kk_lokasi l on l.id = k.lokasi_id and l.set_id = p.lokasi_set_id join sipintas.kk_lokasi_set s on s.id = l.set_id "
           "where p.kode = '2026/2027' and s.nama = 'Lokasi uji 2026 (revisi)'")[0][0] == "1:C,2:B", "DB: kelompok 1 tetap di C, 2 tetap di B, pada poligon set baru")

    # komponen dibuka
    a.click(".tabs button:has-text('Komponen')"); a.wait_for_selector(".kk-switch")
    for i in range(a.locator(".kk-switch input").count()):
        a.locator(".kk-switch input").nth(i).check(); toast(a)
    cek(db("select count(*) from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027' and k.dibuka")[0][0] == 5,
        "5 komponen dosen dibuka dari tab Komponen")
    shot(a, "08_komponen")
    # impor eLOK (tempel)
    cek(a.locator(".tabs button:has-text('Impor nilai (Tes Awal)')").count() == 1 and "eLOK" not in a.locator("#app").inner_text(),
        "admin: tab 'Impor nilai (Tes Awal)', tanpa sebutan eLOK")
    a.click(".tabs button:has-text('Impor nilai')")
    a.locator("textarea.input:visible").fill("nim;skor\n23/999201/TK/99201;81,5\n23/999202/TK/99202;77\n23/999203/TK/99203;90\n23/999204/TK/99204;60\n23/999205/TK/99205;70")
    a.click("button:visible:has-text('Periksa')"); a.wait_for_selector(".kk-laporan:visible")
    a.click("button:has-text('Simpan nilai')"); toast(a)
    cek(db("select count(*) from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id where p.kode = '2026/2027' and v.komponen_kode = 'elok' and v.status = 'final'")[0][0] == 2,
        "impor eLOK: 2 kelompok final")
    shot(a, "09_impor_elok")

    # ---------- 3. Dosen DAT: kartu kelompok baru → Samakan → draf → kirim
    t = page_as(br, "dediatunggal@ugm.ac.id", "Dedi Atunggal")
    t.goto(BASE + "#/kk"); ready(t)
    cek("2026/2027" in t.locator("select[aria-label='Periode Kemah Kerja'] option:checked").inner_text(), "dosen: periode default = yang masih punya tugas")
    t.locator("article.kk-card", has_text="Kelompok 1").locator("button:has-text('Peta lokasi')").click()
    t.wait_for_selector(".dialog[open] .leaflet-container"); t.wait_for_timeout(800)
    cek("Lokasi C" in t.locator(".dialog[open]").inner_text(), "dosen melihat peta lokasi kelompoknya")
    shot(t, "10a_dosen_peta", full=False)
    t.click(".dialog button:has-text('Tutup')")
    shot(t, "10_dat_kartu")
    t.locator("article.kk-card", has_text="Kelompok 1").locator("a.btn").click(); ready(t)
    n_butir = t.locator(".kk-matrix tbody tr").count()
    cek(n_butir == 12, "formulir shift 1: 12 butir × 3 mahasiswa")
    for i in range(n_butir):
        row = t.locator(".kk-matrix tbody tr").nth(i)
        row.locator("input").first.fill(str(80 + i % 5))
        row.locator("button:has-text('Samakan')").click()
    t.locator(".kk-matrix tbody tr").nth(0).locator("input").nth(2).fill("90")
    t.click("button:has-text('Simpan draf')")
    cek("Draf" in toast(t), "draf tersimpan"); ready(t)
    shot(t, "11_dat_form")
    t.locator(".kk-matrix tbody tr").nth(1).locator("input").nth(1).fill("120")
    t.click("button:has-text('Kirim & kunci nilai')")
    cek("0–100" in toast(t), "skor 120 ditolak di browser")
    t.locator(".kk-matrix tbody tr").nth(1).locator("input").nth(1).fill("85")
    t.click("button:has-text('Kirim & kunci nilai')"); t.click(".dialog button:has-text('Ya, kirim nilai')")
    cek("terkirim" in toast(t), "DAT mengirim nilai shift 1"); ready(t)
    nilai = db("""select round(sum(b.bobot * n.skor) / sum(b.bobot), 2) from sipintas.kk_nilai n join sipintas.kk_butir b on b.id = n.butir_id
                  join core.mahasiswa m on m.orang_id = n.mahasiswa_id where m.nim = '23/999203/TK/99203' and b.komponen_id =
                  (select k.id from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027' and k.kode = 'shift1')""")[0][0]
    cek(nilai is not None, f"nilai shift 1 mahasiswa ke-3 = {nilai}")
    t.goto(BASE + "#/kk/admin"); ready(t)
    cek("Tidak diizinkan" in t.locator("#app").inner_text(), "dosen biasa ditolak di halaman admin KK")

    # ---------- 3b. Penguji Pre-test (DYN): soal pilihan a-d per mahasiswa (opsional)
    em_dyn, nm_dyn = db("select o.email, o.nama from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'DYN'")[0]
    pt = page_as(br, em_dyn, nm_dyn)
    pen_pt = db("select v.id from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id where p.kode = '2026/2027' and v.kelompok_no = 1 and v.komponen_kode = 'pretest'")[0][0]
    pt.goto(BASE + f"#/kk/nilai/{pen_pt}"); ready(pt)
    pt.wait_for_selector(".kk-soal-panel")
    panel = pt.locator(".kk-soal-panel")
    ket_soal = lambda p=pt: [x.strip() for x in p.locator(".kk-soal-panel .kk-soal-n").all_inner_texts()]
    tinggi_panel = panel.bounding_box()["height"]
    cek(panel.locator(".kk-soal-daftar li").count() == 4 and "Setting satuan dan setting pengukuran" in panel.inner_text()
        and "Belum ada soal pilihan yang dicatat" in panel.inner_text() and ket_soal() == [""] * 4,
        "panel soal pilihan: 4 soal (a-d) tampil, tanpa keterangan selama belum ada yang dicatat")
    teks_pt = pt.locator("#app").inner_text()
    cek("Ujian Praktik" in teks_pt and "Pre-test" not in teks_pt, "formulir: komponen bernama Ujian Praktik (bukan Pre-test)")
    sel = pt.locator("select.kk-soal")
    cek(sel.count() == 6, "pilihan soal di butir 2 & 3 untuk 3 mahasiswa (6 kotak pilihan)")
    sel.nth(0).select_option("a")          # mhs 1 soal 1
    cek(sel.nth(3).locator("option[value='a']").is_disabled(), "soal a dinonaktifkan di soal 2 mahasiswa yang sama")
    sel.nth(3).select_option("c")          # mhs 1 soal 2 (baris butir 3, kolom mhs 1)
    sel.nth(1).select_option("b")          # mhs 2 soal 1
    teks = panel.inner_text()
    # soal yang tidak dipilih = "tidak diujikan" dengan warna biasa: ujian sudah tuntas, bukan peringatan (masukan 28 Des 2026)
    netral = panel.evaluate("""e => { const li = [...e.querySelectorAll('.kk-soal-daftar li')], w = (x, sifat) => getComputedStyle(x)[sifat];
        return w(li[3], 'borderTopColor') === w(li[0], 'borderTopColor') && w(li[3].querySelector('.kk-soal-n'), 'color') === w(e.querySelector('.muted'), 'color'); }""")
    cek("Tidak diujikan di kelompok ini: d." in teks and ket_soal() == ["diujikan ke 1 mhs"] * 3 + ["tidak diujikan"] and "belum diujikan" not in teks.lower()
        and netral and panel.bounding_box()["height"] == tinggi_panel,
        "panel memperbarui: a, b, c diujikan; d tidak diujikan (warna biasa), tabel di bawahnya tidak bergeser")
    rows = pt.locator(".kk-matrix tbody tr")
    rows.nth(0).locator("input").first.fill("85")
    pt.click("button:has-text('Simpan draf')")
    cek("Draf" in toast(pt), "draf Pre-test tersimpan (skor + soal pilihan)"); ready(pt)
    cek(db("select string_agg(m.nim || ':' || b.no || x.kode, ',' order by m.nim, b.no) from sipintas.kk_pilihan x join sipintas.kk_butir b on b.id = x.butir_id "
           "join core.mahasiswa m on m.orang_id = x.mahasiswa_id where x.penilaian_id = %s", pen_pt)[0][0]
        == "23/999201/TK/99201:2a,23/999201/TK/99201:3c,23/999202/TK/99202:2b", "DB: soal pilihan tersimpan per mahasiswa per butir")
    pt.wait_for_selector("select.kk-soal")
    cek(pt.locator("select.kk-soal").nth(3).input_value() == "c" and "Tidak diujikan di kelompok ini: d." in pt.locator(".kk-soal-panel").inner_text(),
        "setelah dimuat ulang: pilihan & ringkasan tetap")
    shot(pt, "11b_pretest_soal_pilihan")
    pt.locator("select.kk-soal").nth(1).select_option("")   # hapus pilihan mhs 2
    pt.click("button:has-text('Simpan draf')"); toast(pt); ready(pt)
    cek(db("select count(*) from sipintas.kk_pilihan where penilaian_id = %s", pen_pt)[0][0] == 2, "pilihan dikosongkan → terhapus (opsional)")
    pt.context.close()

    # ---------- 3c. Peta Lokasi (hanya-baca) untuk seluruh dosen, termasuk yang tidak menilai KK
    em_lps, nm_lps = db("""select o.email, o.nama from core.dosen d join core.orang o on o.id = d.orang_id where d.status in ('Aktif', '') and o.aktif
        and not exists (select 1 from sipintas.kk_penilaian p where p.penilai_id = d.orang_id)
        and not exists (select 1 from core.akses x where x.orang_id = d.orang_id) order by o.email limit 1""")[0]
    menu = lambda p: p.locator("#subNav a").all_inner_texts()
    def buka_peta(p):
        p.goto(BASE + "#/kk/peta"); p.wait_for_selector(".kk-peta-dosen .leaflet-tooltip", timeout=15000); p.wait_for_timeout(500)
    def popup(p, kode):
        p.wait_for_function("k => { const e = document.querySelectorAll('.kk-peta-dosen .leaflet-popup-content'); return e.length === 1 && e[0].innerText.includes('Lokasi ' + k + '\\n'); }", arg=kode, timeout=8000)
        p.wait_for_timeout(400)
        return re.sub(r"\s+", " ", p.locator(".leaflet-popup-content").inner_text())
    baris = lambda p, kode: p.locator(f".kk-peta-daftar tbody tr:has(button[aria-label='Tampilkan lokasi {kode} di peta'])")
    terpilih = lambda p: p.locator(".kk-peta-daftar tr.pilih button.kk-kel").all_inner_texts()
    g = page_as(br, em_lps, nm_lps)
    g.goto(BASE + "#/kk"); ready(g)
    cek(menu(g) == ["Penilaian Saya", "Peta Lokasi", "Monitoring Progress"], f"dosen tanpa tugas KK ({em_lps}): submenu Penilaian Saya, Peta Lokasi, Monitoring Progress")
    g.click("#subNav a:has-text('Peta Lokasi')"); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip"); g.wait_for_timeout(500)
    cek(g.locator("#subNav a.active").inner_text() == "Peta Lokasi" and "30 lokasi, 2 sudah ditempati kelompok." in g.locator(".page-head").inner_text(),
        "Peta Lokasi: menu aktif, 30 lokasi, 2 sudah ditempati kelompok")
    kepala = [x.upper() for x in g.locator(".kk-peta-daftar th").all_inner_texts()]
    isi = [[c.strip() for c in tr.split("\t")] for tr in g.locator(".kk-peta-daftar tbody tr").evaluate_all("els => els.map(e => [...e.cells].map(c => c.innerText).join('\\t'))")]
    cek(kepala == ["ID", "LOKASI", "LUAS", "KELOMPOK", "PROGRES"] and len(isi) == 30
        and isi[:3] == [["0", "A", "2,89 ha", "Belum", ""], ["1", "B", "2,89 ha", "Kel 2", ""], ["2", "C", "2,89 ha", "Kel 1", ""]] and isi[-1][:2] == ["29", "AD"]
        and g.locator(".kk-peta-daftar a.kk-p3").evaluate_all("els => els.map(e => e.getAttribute('aria-label').split(':')[0])") == ["Progres kelompok 2", "Progres kelompok 1"],
        "daftar: ID, lokasi (A … AD), luas ha, kelompok, progres (tautan bagi lokasi yang sudah ditempati)")
    label_ok = g.locator(".kk-peta-dosen .kk-label.ok").all_inner_texts()
    cek(g.locator(".kk-peta-dosen path.leaflet-interactive").count() == 30 and sorted(x.split()[0] for x in label_ok) == ["B", "C"], f"peta: 30 poligon, B dan C berwarna terisi ({label_ok})")
    shot(g, "11c_peta_lokasi")
    baris(g, "C").click()
    pt_c = popup(g, "C")
    cek("ID 2" in pt_c and "Luas 2,89 ha (28.900 m²)" in pt_c and "Kelompok 1" in pt_c and "Shift 1 — Shift 2 — Shift 3 — Lihat progres kelompok" in pt_c and terpilih(g) == ["C"],
        f"klik baris → popup lokasi ({pt_c.replace(chr(10), ' ')}), baris disorot")
    shot(g, "11d_peta_lokasi_popup", full=False)
    g.locator(".leaflet-popup-close-button").click(); g.wait_for_timeout(300)
    cek(terpilih(g) == [], "popup ditutup → sorotan baris hilang")
    baris(g, "D").locator("button.kk-kel").focus(); g.keyboard.press("Enter")
    pt_d = popup(g, "D")
    cek("Kelompok Belum ditetapkan" in pt_d and "rogres" not in pt_d and terpilih(g) == ["D"], "papan ketik (Enter) → popup lokasi tanpa kelompok: Belum ditetapkan")
    baris(g, "E").click(); g.wait_for_timeout(60); baris(g, "AD").click()
    popup(g, "AD"); g.wait_for_timeout(600)
    cek(terpilih(g) == ["AD"] and g.locator(".leaflet-popup").count() == 1, "dua klik cepat → hanya lokasi terakhir yang terbuka")
    lihat = g.locator(".kk-peta-daftar").evaluate("d => { const r = d.querySelector('tr.pilih').getBoundingClientRect(), k = d.getBoundingClientRect(); return r.top >= k.top - 1 && r.bottom <= k.bottom + 1; }")
    cek(lihat, "baris lokasi terpilih digulir ke dalam pandangan daftar")
    g.reload(); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip"); g.wait_for_timeout(600)
    titik = g.evaluate("""() => { const e = [...document.querySelectorAll('.kk-peta-dosen .kk-label')].find(x => x.innerText.trim().startsWith('B')).getBoundingClientRect(); return [e.left + e.width / 2, e.top + e.height / 2]; }""")
    g.mouse.click(*titik)
    cek("Kelompok 2" in popup(g, "B") and terpilih(g) == ["B"], "klik poligon di peta → popup dan baris yang sama")
    teks = g.locator("#app").inner_text()
    cek(g.locator("#app input, #app select, #app textarea").evaluate_all("els => els.filter(e => !e.closest('.leaflet-control-layers')).length") == 0
        and not re.search(r"[Uu]nggah|[Uu]nduh|Simpan|23/9992|Uji (Satu|Dua|Empat|Lima)", teks), "hanya-baca: tanpa unggah, unduh, isian; tanpa nama/NIM mahasiswa")
    # dua periode punya peta → pilihan periode tampil dan diingat; bawaan tetap periode yang berjalan
    db("update sipintas.kk_periode set lokasi_set_id = (select lokasi_set_id from sipintas.kk_periode where kode = '2026/2027') where kode = '2025/2026'")
    buka_peta(g); g.reload(); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip")
    pil = g.locator("select[aria-label='Periode Kemah Kerja']")
    cek(pil.locator("option").count() == 2 and "2026/2027" in pil.locator("option:checked").inner_text(), "dua periode berpeta: pilihan periode, bawaan 2026/2027")
    pil.select_option(index=[i for i, o in enumerate(pil.locator("option").all_inner_texts()) if "2025/2026" in o][0])
    g.wait_for_function("/Kelompok belum ditetapkan oleh admin/.test(document.querySelector('.page-head')?.innerText)"); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip")
    cek(g.locator(".kk-peta-dosen .kk-label.ok").count() == 0 and g.locator(".kk-peta.leaflet-container").count() == 1, "ganti periode 2025/2026: 30 lokasi, kelompok belum ditetapkan")
    g.reload(); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip")
    cek("2025/2026" in g.locator("select[aria-label='Periode Kemah Kerja'] option:checked").inner_text(), "pilihan periode peta diingat setelah dimuat ulang")
    db("update sipintas.kk_periode set lokasi_set_id = null where kode = '2025/2026'")
    g.reload(); g.wait_for_selector(".page-head h1:has-text('Peta Lokasi')"); g.wait_for_timeout(800)
    cek("Peta lokasi Kemah Kerja 2025/2026 belum disiapkan" in g.locator("#app").inner_text() and g.locator("select[aria-label='Periode Kemah Kerja'] option").count() == 2,
        "peta periode terpilih dilepas admin → keterangan, periode berpeta tetap bisa dipilih")
    g.context.close()
    # pengelola: menu & peta sama; mode "Lihat sebagai dosen biasa" tetap memperlihatkan Peta Lokasi
    ap = page_as(br, "sigitm@ugm.ac.id", "Sigit M"); buka_peta(ap)
    cek(menu(ap) == ["Peta Lokasi", "Monitoring Progress", "Rekap Nilai", "Admin Kemah Kerja"] and ap.locator(".kk-peta-daftar tbody tr").count() == 30, "admin KK (tendik): Peta Lokasi di samping Rekap dan Admin")
    ap.context.close()
    pm = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta"); buka_peta(pm)
    cek(menu(pm)[:3] == ["Penilaian Saya", "Peta Lokasi", "Monitoring Progress"], f"pemantau KK: {menu(pm)}")
    pm.click("#userTrigger"); pm.click("#btnModeDosen:has-text('Lihat sebagai dosen biasa')"); pm.wait_for_timeout(400)
    pm.wait_for_selector(".kk-peta-dosen .leaflet-tooltip")
    cek(menu(pm) == ["Penilaian Saya", "Peta Lokasi", "Monitoring Progress"] and pm.locator("#modeBanner").is_visible(), "mode pratinjau dosen biasa: Penilaian Saya, Peta Lokasi, Monitoring Progress")
    shot(pm, "11e_peta_mode_dosen")
    pm.context.close()

    # ---------- 4. Admin: buka kunci dari formulir
    pen = db("select v.id from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id where p.kode = '2026/2027' and v.kelompok_no = 1 and v.komponen_kode = 'shift1'")[0][0]
    a.goto(BASE + f"#/kk/nilai/{pen}"); ready(a)
    a.click("button:has-text('Buka kunci')")
    a.fill(".dialog textarea", "Koreksi butir c3"); a.click(".dialog button:has-text('Buka kunci')")
    cek("Kunci dibuka" in toast(a), "admin membuka kunci (alasan tercatat)"); ready(a)
    cek(a.locator(".mode-admin").count() == 1, "admin melihat mode input atas nama penilai")
    shot(a, "12_admin_atas_nama")

    # ---------- 5. Pemantau: rekap & progres 2025/2026
    r = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
    r.goto(BASE + "#/kk/rekap"); ready(r)
    r.select_option("select[aria-label='Periode Kemah Kerja']", label="Kemah Kerja 2025/2026 · …") if False else None
    opt = [o for o in r.locator("select[aria-label='Periode Kemah Kerja'] option").all_inner_texts()]
    r.select_option("select[aria-label='Periode Kemah Kerja']", index=[i for i, o in enumerate(opt) if "2025/2026" in o][0]); ready(r)
    teks = r.locator(".stats").first.inner_text()
    cek("149" in teks, "rekap 2025/2026: 149 mahasiswa")
    shot(r, "13_rekap")
    cek("Nilai lama" not in r.locator("table.data").first.inner_text() and "Huruf lama" not in r.locator("#app").inner_text(), "rekap tanpa kolom nilai/huruf lama")
    kepala = r.locator("table.data thead").first.inner_text().upper()   # th bergaya huruf kapital
    cek("TES AWAL" in kepala and "UJIAN PRAKTIK" in kepala and "ELOK" not in kepala and "PRE-TEST" not in kepala, "rekap: kolom Tes Awal & Ujian Praktik" + " (" + kepala.replace(chr(10), " ").replace(chr(9), " ")[:120] + ")")
    info = r.locator(".toolbar .muted.small").first.inner_text()
    n = r.locator("table.data").first.locator("tbody tr").count()
    cek(n == 50 and info.startswith("149"), f"rekap: {info} (halaman pertama {n} baris)")
    r.locator("table.data").first.locator("tbody tr").first.click(); r.wait_for_selector(".dialog[open] table")
    shot(r, "14_rekap_detail", full=False)
    r.keyboard.press("Escape")
    with r.expect_download() as dl:
        r.click("button:has-text('Unduh CSV')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
    cek(isi[0].startswith('"Kelompok","Lokasi","NIM"') and len(isi) > 60, "unduh CSV rekap")
    r.click(".tabs button:has-text('Progres')")
    shot(r, "15_progres")
    cek(r.locator("button.kk-selbtn").count() == 0, "pemantau: matriks progres hanya-baca")

    # ---------- 6. Ponsel
    m = page_as(br, "dediatunggal@ugm.ac.id", "Dedi Atunggal", w=390, h=844)
    m.goto(BASE + f"#/kk"); ready(m); shot(m, "16_ponsel_kartu")
    pen2 = db("select v.id from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id where p.kode = '2025/2026' and v.penilai_kode = 'DAT' limit 1")[0][0]
    m.goto(BASE + f"#/kk/nilai/{pen2}"); ready(m); shot(m, "17_ponsel_form", full=False)
    buka_peta(m); shot(m, "18_ponsel_peta")
    cek(m.evaluate("document.documentElement.scrollWidth") <= 390, "ponsel: Peta Lokasi tidak melebar ke samping")
    baris(m, "V").locator("button.kk-kel").scroll_into_view_if_needed(); baris(m, "V").click(); popup(m, "V")
    kotak = m.locator(".leaflet-popup").bounding_box()
    cek(kotak["y"] >= 0 and kotak["y"] + kotak["height"] <= 844 and kotak["x"] >= 0 and kotak["x"] + kotak["width"] <= 390, "ponsel: ketuk baris → halaman kembali ke peta, popup terlihat utuh")
    shot(m, "19_ponsel_peta_popup", full=False)

    # ---------- 7. Batas akses
    s = page_as(br, "helmy@ugm.ac.id", "Helmy")
    s.goto(BASE + "#/kk/admin"); ready(s)
    cek("Tidak diizinkan" in s.locator("#app").inner_text(), "admin skripsi tidak bisa membuka admin KK")
    s.goto(BASE + "#/kk/peta"); s.wait_for_selector("text=Belum ada akses Peta Lokasi")
    cek("Peta Lokasi" not in menu(s) and s.locator(".kk-peta").count() == 0, "admin skripsi (tendik): tanpa menu dan ditolak di Peta Lokasi")
    mh = db("select o.email from core.orang o join sipintas.kk_anggota a on a.mahasiswa_id = o.id where o.email is not null limit 1")[0][0]
    x = page_as(br, mh, "Mahasiswa")
    x.goto(BASE + "#/kk"); ready(x)
    cek("Belum ada akses" in x.locator("#app").inner_text() or "tidak memiliki peran" in x.locator("#app").inner_text(), "mahasiswa tidak punya akses KK")
    x.goto(BASE + "#/kk/peta"); x.wait_for_timeout(600); ready(x)
    cek("Belum ada akses" in x.locator("#app").inner_text() and x.locator(".kk-peta").count() == 0 and "Peta Lokasi" not in menu(x), "mahasiswa ditolak di Peta Lokasi")
    db("""with o as (insert into core.orang (email, nama) values ('uji.tamu.kk@contoh.ac.id', 'Uji Tamu KK') on conflict do nothing returning id)
          insert into core.tamu (orang_id, instansi, berlaku_sampai) select id, 'Kampus Lain', current_date + 30 from o""")
    tm = page_as(br, "uji.tamu.kk@contoh.ac.id", "Uji Tamu KK")
    tm.goto(BASE + "#/kk/peta"); tm.wait_for_timeout(600); ready(tm)
    cek("Belum ada akses" in tm.locator("#app").inner_text() and tm.locator(".kk-peta").count() == 0 and "Peta Lokasi" not in menu(tm), "penguji tamu ditolak di Peta Lokasi")
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
errors = [e for e in errors if "favicon" not in e]
print("ERROR KONSOL:", *errors, sep="\n  ") if errors else print("Tanpa error konsol.")
