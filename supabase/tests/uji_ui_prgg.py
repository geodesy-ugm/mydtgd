"""Uji UI SIPINTAS v2 — modul PRGG (PRGG I & II), end-to-end (Chrome headless) terhadap emulator PostgREST lokal.
Alur: dosen DYN melihat kartu PRGG 2025/2026 (impor, satu mata kuliah) → admin PRGG (sigitm@) melihat matriks 30 kelompok,
mengisi tautan, membuat periode 2026/2027 (PRGG I + II), unggah CSV 5 kolom (galat lalu simpan), mengatur penilai PRGG I lalu
menyalin ke PRGG II, membuka hanya PRGG I → DYN (pembimbing) menilai & mengubah tautan → NRW (penguji 1) → admin atas nama
penguji 2 → pemantau (cecep.pratama@) rekap PRGG I / PRGG II (tanpa nilai lama), rincian, CPMK, progres, CSV → admin menghapus
kelompok & periode → ponsel → batas akses.
Jalankan: bash supabase/tests/uji_ui_prgg.sh (DB lengkap + migrasi kinerja), emulator: python3 supabase/tests/pgrest_mini.py <web> 8787.
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_prgg/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a); return k.fetchall() if k.description else None


def db_as(email, sql, *a):
    """Jalankan sebagai pengguna login (RLS/RPC aktif)."""
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute("select set_config('request.jwt.claims', %s, true)", (json.dumps({"email": email}),))
        k.execute("set local role authenticated")
        k.execute(sql, a); return k.fetchall() if k.description else None


def orang(kode):
    return db("select orang_id::text from core.dosen where kode_dosen = %s", kode)[0][0]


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


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def isi_semua(p, nilai_fn):
    """Isi kolom pertama tiap baris CPMK lalu klik Samakan."""
    n = p.locator(".kk-matrix tbody tr").count()
    for i in range(n):
        row = p.locator(".kk-matrix tbody tr").nth(i)
        row.locator("input").first.fill(str(nilai_fn(i)))
        row.locator("button:has-text('Samakan')").click()
    return n


CSV = '''﻿kelompok;nim;nama;email;judul;pembimbing
1;22/999301/TK/99301;Uji Satu;;Pemetaan Uji Satu dengan UAV;DYN
1;22/999302/TK/99302;Uji Dua;uji.dua.prgg@mail.ugm.ac.id;;
1;22/498460/TK/54677;;;;
2;22/999303/TK/99303;"Uji; Tiga";;"Peta Potensi Desa ""Uji""";
2;22/999304/TK/99304;Uji Empat;;;
'''
CSV_SALAH = CSV.replace("22/999304/TK/99304", "22-999304").replace("uji.dua.prgg@mail.ugm.ac.id", "bukan-email").replace(
    "1;22/498460/TK/54677;;;;", "1;22/498460/TK/54677;;;;\n2;22/999301/TK/99301;Ganda;;;")
P27 = "select id from sipintas.prgg_periode where kode = '2026/2027'"

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Dosen DYN: kartu PRGG 2025/2026 (impor, satu mata kuliah) → formulir hanya-baca
    d = page_as(br, "diyono@ugm.ac.id", "Diyono")
    d.goto(BASE + "#/"); ready(d)
    cek("Penilaian Saya" in d.locator("article.module", has_text="PRGG").inner_text(), "hub: modul PRGG versi baru")
    d.goto(BASE + "#/prgg"); ready(d)
    tabs = d.locator(".tabs > button").all_inner_texts()
    cek(len(tabs) == 3 and tabs[0].startswith("Sebagai Dosen Pembimbing"), f"tab per peran: {[t.split(chr(10))[0] for t in tabs]}")
    cek(d.locator(".prgg-mk").count() == 0, "periode lama (satu mata kuliah): tanpa pilihan PRGG I/II")
    cek(d.locator("article.prgg-card").count() == 2 and d.locator("article.prgg-card a.btn", has_text="Lihat nilai").count() == 2,
        "DYN sebagai pembimbing: 2 kartu, semua final")
    cek("PRGG · Dosen Pembimbing" in d.locator("article.prgg-card").first.inner_text(), "kartu berlabel mata kuliah · peran")
    shot(d, "02_prgg_penilaian_saya")
    d.click(".tabs > button:has-text('Penguji 1')")
    d.locator("article.prgg-card").first.locator("a.btn").click(); ready(d)
    cek(d.locator(".kk-matrix tbody tr").count() == 11, "formulir: 11 CPMK")
    cek(d.locator(".kk-cell input[readonly]").count() == d.locator(".kk-cell input").count(), "nilai final: semua sel hanya-baca")
    cek(d.locator(".prgg-tim > span").count() == 3 and d.locator(".prgg-tim > span.saya").count() == 1, "tim penilai (3) tampil, peran saya disorot")
    cek(d.locator("button:has-text('Ubah judul & tautan')").count() == 0, "penguji tidak bisa mengubah judul/tautan")

    # ---------- 2. Admin PRGG: matriks, tautan kelompok
    a = page_as(br, "sigitm@ugm.ac.id", "Sigit M")
    a.goto(BASE + "#/prgg"); ready(a)
    cek("#/prgg/admin" in a.url, "admin PRGG (bukan dosen) diarahkan ke halaman admin")
    cek([t.strip() for t in a.locator(".tabs > button").all_inner_texts()] == ["Kelompok & progres", "Upload kelompok (CSV)", "Atur penilai", "Peran & rubrik"],
        "admin: 4 tab termasuk Atur penilai")
    cek(a.locator("button:has-text('Hapus periode')").count() == 1, "admin: tombol Hapus periode")
    cek(a.locator("table.kk-progres tbody tr").count() == 20 and "30 kelompok" in a.locator(".toolbar .muted.small").first.inner_text(),
        "matriks kelompok × peran (30 kelompok, 20 per halaman)")
    shot(a, "04_admin_matriks")
    a.locator("table.kk-progres tbody tr", has_text="Kel 4").locator("button.kk-kel").click()
    a.wait_for_selector(".dialog[open] select[aria-label^='Status']")
    cek(a.locator(".dialog .prgg-mk").count() == 0, "periode lama (satu mata kuliah): satu set tautan")
    cek(a.locator(".dialog select[aria-label^='Status'] option:checked").all_inner_texts().count("Mundur") == 1,
        "dialog kelompok 4: 1 anggota mundur (No 17)")
    cek(a.locator(".dialog button:has-text('Hapus kelompok')").count() == 1, "dialog kelompok: tombol Hapus kelompok")
    a.locator(".dialog input[type=url]").nth(0).fill("https://drive.google.com/proposal-kel4")
    a.locator(".dialog input[type=url]").nth(4).fill("ftp://salah")
    a.click(".dialog button:has-text('Simpan judul')")
    cek("https://" in toast(a), "tautan non-http ditolak di browser")
    a.locator(".dialog input[type=url]").nth(4).fill("https://drive.google.com/poster-kel4")
    shot(a, "05_admin_dialog_kelompok", full=False)
    a.click(".dialog button:has-text('Simpan judul')")
    cek("diperbarui" in toast(a), "admin menyimpan tautan kelompok 4"); ready(a)
    cek(db("select t.link_proposal from sipintas.prgg_tautan t join sipintas.prgg_kelompok k on k.id = t.kelompok_id join sipintas.prgg_periode p on p.id = k.periode_id where p.kode = '2025/2026' and k.no = 4")[0][0]
        == "https://drive.google.com/proposal-kel4", "tautan tersimpan di DB")

    # ---------- 3. Periode 2026/2027 (PRGG I + II), unggah CSV 5 kolom
    a.click("button:has-text('+ Periode baru')")
    cek("PRGG I (semester 7) & PRGG II" in a.locator(".dialog select option:checked").inner_text(), "periode baru: bawaan PRGG I & PRGG II")
    a.fill(".dialog input[placeholder='2026/2027']", "2026/2027")
    a.click(".dialog button:has-text('Buat periode')")
    cek("Periode dibuat" in toast(a), "periode 2026/2027 dibuat"); ready(a)
    cek(db("select string_agg(nama || ':' || semester_ke, ',' order by urutan) from sipintas.prgg_mk where periode_id = (" + P27 + ")")[0][0] == "PRGG I:7,PRGG II:8",
        "DB: PRGG I (smt 7) & PRGG II (smt 8)")
    cek(a.locator(".tabs > button.active").inner_text().startswith("Upload"), "setelah buat periode langsung ke tab Upload")
    cek("kelompok, nim, nama, email, judul" in a.locator("#app").inner_text(), "petunjuk CSV: lima kolom")
    a.locator("textarea.input").fill(CSV_SALAH)
    a.click("button:has-text('Periksa')")
    a.wait_for_selector(".kk-laporan")
    teks = a.locator(".kk-laporan").inner_text()
    cek("22-999304" in teks and "bukan-email" in teks and "lebih dari sekali" in teks, "pratinjau menolak NIM salah format, email salah, NIM ganda")
    cek(a.locator("button:has-text('Simpan ke database')").is_disabled(), "tombol simpan nonaktif saat ada galat")
    shot(a, "07_upload_galat")
    path = OUT + "kelompok_prgg_uji.csv"
    open(path, "w", encoding="utf-8").write(CSV)
    a.locator("input[type=file]").set_input_files(path)
    a.click("button:has-text('Periksa')")
    a.wait_for_function("document.querySelector('.kk-laporan .notice.info')")
    info = a.locator("#app").inner_text()
    cek("pemisah “;”" in info and "diabaikan: pembimbing" in info, "pratinjau: pemisah ; terdeteksi, kolom pembimbing diabaikan")
    shot(a, "08_upload_pratinjau")
    a.click("button:has-text('Simpan ke database')")
    a.click(".dialog button:has-text('Simpan')")
    cek("tersimpan" in toast(a).lower(), "daftar kelompok tersimpan")
    cek(db("select count(*) from sipintas.prgg_anggota where periode_id = (" + P27 + ")")[0][0] == 5, "5 anggota di DB")
    cek(db("select nama from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '22/999303/TK/99303'")[0][0] == "Uji; Tiga", "sel berkutip berisi ; terbaca utuh")
    cek(db("select judul from sipintas.prgg_kelompok where no = 2 and periode_id = (" + P27 + ")")[0][0] == 'Peta Potensi Desa "Uji"', "judul (dengan kutip) tersimpan")
    cek(db("select count(*) from sipintas.prgg_penilaian x join sipintas.prgg_kelompok k on k.id = x.kelompok_id where k.periode_id = (" + P27 + ")")[0][0] == 0,
        "CSV tidak membuat penugasan (diatur admin)")

    # ---------- 4. Atur penilai: PRGG I per sel, bentrok, salin ke PRGG II, simpan
    a.wait_for_function("document.querySelector('.tabs > button.active') && document.querySelector('.tabs > button.active').textContent.startsWith('Atur')", timeout=8000)
    a.wait_for_selector("table.kk-penilai")
    cek(a.locator("table.kk-penilai thead th.prgg-mk-head").all_text_contents() == ["PRGG I · semester 7", "PRGG II · semester 8"], "tabel penilai: kolom PRGG I & PRGG II")
    cek(a.locator("table.kk-penilai select.kk-pilih").count() == 12, "2 kelompok × 6 sel (3 peran × 2 mata kuliah)")
    def pilih(mk, peran, kel, kode):
        a.select_option(f"select[aria-label='{mk} Dosen {peran} kelompok {kel}']", orang(kode) if kode else "")
    for kel, (p1, p2, p3) in {1: ("DYN", "NRW", "HST"), 2: ("BKC", "BLM", "CAR")}.items():
        pilih("PRGG I", "Pembimbing", kel, p1); pilih("PRGG I", "Penguji 1", kel, p2); pilih("PRGG I", "Penguji 2", kel, p3)
    pilih("PRGG I", "Penguji 1", 2, "BKC")
    cek(a.locator(".notice.bad", has_text="dua peran").count() == 1 and a.locator("button:has-text('Simpan perubahan')").is_disabled(),
        "dosen dobel peran dalam satu kelompok: ditandai & tombol simpan nonaktif")
    pilih("PRGG I", "Penguji 1", 2, "BLM")
    a.click("button:has-text('Salin PRGG I → PRGG II')")
    cek("6 sel PRGG II disalin" in toast(a), "salin penilai PRGG I → PRGG II (semua kelompok)")
    pilih("PRGG II", "Penguji 2", 1, "BKC")
    cek("12 perubahan" in a.locator(".scorebar").inner_text(), "12 perubahan belum disimpan")
    a.locator("details.kk-beban summary").click()
    cek("PRGG II Penguji 2" in a.locator("details.kk-beban").text_content(), "tabel beban dosen per mata kuliah & peran")
    shot(a, "09_atur_penilai")
    a.click("button:has-text('Simpan perubahan')")
    cek("12 penugasan disimpan" in toast(a), "12 penugasan disimpan"); ready(a)
    rows = db("""select m.kode, k.kode, d.kode_dosen from sipintas.prgg_penilaian x join sipintas.prgg_kelompok kl on kl.id = x.kelompok_id
                 join sipintas.prgg_komponen k on k.id = x.komponen_id join sipintas.prgg_mk m on m.id = k.mk_id
                 join core.dosen d on d.orang_id = x.penilai_id where kl.periode_id = (""" + P27 + ") and kl.no = 1 order by 1, k.urutan")
    cek(rows == [("prgg1", "pembimbing", "DYN"), ("prgg1", "penguji1", "NRW"), ("prgg1", "penguji2", "HST"),
                 ("prgg2", "pembimbing", "DYN"), ("prgg2", "penguji1", "NRW"), ("prgg2", "penguji2", "BKC")], f"DB: penilai kel 1 per mata kuliah {rows}")

    # ---------- 5. Peran & rubrik: buka hanya PRGG I
    a.click(".tabs > button:has-text('Peran')"); a.wait_for_selector(".kk-switch")
    cek(a.locator(".prgg-mk-sec").count() == 2 and "Rubrik PRGG II (11 CPMK)" in a.locator("#app").inner_text(), "tab Peran & rubrik: PRGG I & II, 11 CPMK masing-masing")
    sek = a.locator(".prgg-mk-sec").first
    for i in range(sek.locator(".kk-switch input").count()):
        sek.locator(".kk-switch input").nth(i).check(); toast(a)
    cek(db("select string_agg(distinct m.kode, ',') || ':' || count(*) from sipintas.prgg_komponen k join sipintas.prgg_mk m on m.id = k.mk_id where m.periode_id = (" + P27 + ") and k.dibuka")[0][0] == "prgg1:3",
        "hanya 3 peran PRGG I yang dibuka")
    shot(a, "10_peran_rubrik")

    # ---------- 6. DYN (pembimbing PRGG I kelompok 1): Samakan → draf → kirim; ubah tautan
    d.goto(BASE + "#/prgg"); ready(d)
    cek("2026/2027" in d.locator("select[aria-label='Periode PRGG'] option:checked").inner_text(), "dosen: periode default = yang masih punya tugas")
    cek(d.locator("article.prgg-card").count() == 1 and "PRGG I · Dosen Pembimbing" in d.locator("article.prgg-card").inner_text(),
        "kartu PRGG I saja (PRGG II belum dibuka)")
    shot(d, "11_dyn_kartu_baru")
    d.locator("article.prgg-card", has_text="Kelompok 1").locator("a.btn").click(); ready(d)
    cek("PRGG I · Dosen Pembimbing" in d.locator("#app").text_content(), "judul formulir memuat nama mata kuliah")
    cek(d.locator(".kk-matrix thead .kk-mhs").count() == 3, "formulir: 3 mahasiswa")
    isi_semua(d, lambda i: 80 + i % 5)
    d.click("button:has-text('Simpan draf')")
    cek("Draf" in toast(d), "draf tersimpan"); ready(d)
    d.click("button:has-text('Ubah judul & tautan')")
    d.locator(".dialog input[type=url]").nth(5).fill("https://github.com/uji/produk")
    d.click(".dialog button:has-text('Simpan')")
    cek("disimpan" in toast(d), "pembimbing menyimpan tautan produk"); ready(d)
    cek(d.locator(".prgg-links a", has_text="Produk").count() == 1, "tautan produk tampil di formulir")
    isi_semua(d, lambda i: 80 + i % 5)
    shot(d, "12_dyn_form")
    d.click("button:has-text('Kirim & kunci nilai')"); d.click(".dialog button:has-text('Ya, kirim nilai')")
    cek("terkirim" in toast(d), "DYN mengirim nilai pembimbing PRGG I"); ready(d)

    # ---------- 7. NRW (penguji 1) & admin atas nama penguji 2
    n = page_as(br, "nwidjajanti@ugm.ac.id", "Nurrohmat Widjajanti")
    n.goto(BASE + "#/prgg"); ready(n)
    n.locator("article.prgg-card", has_text="Kelompok 1").locator("a.btn").click(); ready(n)
    isi_semua(n, lambda i: 75)
    n.click("button:has-text('Kirim & kunci nilai')"); n.click(".dialog button:has-text('Ya, kirim nilai')")
    cek("terkirim" in toast(n), "NRW mengirim nilai penguji 1"); ready(n)
    n.goto(BASE + "#/prgg/admin"); ready(n)
    cek("Tidak diizinkan" in n.locator("#app").inner_text(), "dosen biasa ditolak di halaman admin PRGG")
    pen = db("select v.id from sipintas.v_prgg_penilaian v where v.periode_id = (" + P27 + ") and v.kelompok_no = 1 and v.mk_kode = 'prgg1' and v.komponen_kode = 'penguji2'")[0][0]
    a.goto(BASE + f"#/prgg/nilai/{pen}"); ready(a)
    cek(a.locator(".mode-admin").count() == 1, "admin: mode input atas nama penilai")
    isi_semua(a, lambda i: 70)
    a.click("button:has-text('Kirim & kunci nilai')"); a.click(".dialog button:has-text('Ya, kirim nilai')")
    cek("terkirim" in toast(a), "admin mengirim atas nama penguji 2"); ready(a)

    # ---------- 8. Pemantau: rekap PRGG I / PRGG II & 2025/2026
    r = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
    r.goto(BASE + "#/prgg/rekap"); ready(r)
    r.select_option("select[aria-label='Periode PRGG']", label="PRGG 2026/2027"); ready(r)
    cek(r.locator(".prgg-mk button").all_inner_texts() == ["PRGG I", "PRGG II"], "rekap: pilihan PRGG I | PRGG II")
    kepala_tabel = r.locator("table.data").first.locator("thead").inner_text()
    cek("lama" not in kepala_tabel.lower(), "rekap: tanpa kolom Nilai lama / Huruf lama")
    rek = db_as("cecep.pratama@ugm.ac.id", """select distinct r.nilai_akhir::text, r.huruf from sipintas.prgg_rekap((select id from sipintas.prgg_mk
                where kode = 'prgg1' and periode_id = (""" + P27 + "))) r where r.kelompok_no = 1")
    cek(rek == [("77.16", "A/B")], f"nilai akhir PRGG I kel 1 = 0,5×81,82 + 0,25×75 + 0,25×70 = 77,16 (A/B): {rek}")
    cek("77.16" in r.locator("table.data").first.inner_text(), "rekap UI menampilkan 77,16")
    shot(r, "13_rekap_prgg1")
    r.click(".prgg-mk button:has-text('PRGG II')"); ready(r)
    cek("Rekap Nilai PRGG II" in r.locator("#app").inner_text() and "77.16" not in r.locator("table.data").first.inner_text(),
        "rekap PRGG II terpisah (belum ada nilai)")
    r.click(".prgg-mk button:has-text('PRGG I')"); ready(r)
    opt = r.locator("select[aria-label='Periode PRGG'] option").all_inner_texts()
    r.select_option("select[aria-label='Periode PRGG']", index=[i for i, o in enumerate(opt) if "2025/2026" in o][0]); ready(r)
    cek(r.locator(".prgg-mk").count() == 0, "2025/2026: satu mata kuliah, tanpa tombol PRGG I/II")
    cek("136" in r.locator(".stats").first.inner_text() and "135" in r.locator(".stats").first.inner_text(), "rekap 2025/2026: 136 mahasiswa, 135 lengkap")
    shot(r, "14_rekap_2025")
    r.locator("table.data").first.locator("tbody tr").first.click(); r.wait_for_selector(".dialog[open] table")
    cek(r.locator(".dialog table tbody tr").count() == 3 and "lama" not in r.locator(".dialog").inner_text().lower(), "rincian: 3 peran, tanpa nilai lama")
    cek("null" not in r.locator(".dialog").inner_text(), "rincian rekap tanpa tulisan “null”")
    r.keyboard.press("Escape")
    with r.expect_download() as dl:
        r.click("button:has-text('Unduh CSV')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
    cek(isi[0].startswith('"Mata Kuliah","Kelompok","Judul"') and "lama" not in isi[0].lower() and len(isi) == 137, "unduh CSV rekap (136 baris, tanpa nilai lama)")
    r.click(".tabs > button:has-text('Capaian CPMK')"); r.wait_for_selector("text=CPMK-11")
    cek(r.locator(".tabs ~ div:not([hidden]) table.data tbody tr").count() == 11, "tab Capaian CPMK: 11 baris")
    with r.expect_download() as dl:
        r.click("button:has-text('Unduh capaian per mahasiswa')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
    cek(len(isi) == 136 and "CPMK-11" in isi[0], "unduh capaian CPMK per mahasiswa (135 aktif)")
    r.click(".tabs > button:has-text('Progres')"); r.wait_for_selector("table.kk-progres")
    cek(r.locator("button.kk-selbtn").count() == 0, "pemantau: matriks progres hanya-baca")
    r.goto(BASE + "#/prgg/admin"); ready(r)
    cek("Tidak diizinkan" in r.locator("#app").inner_text(), "pemantau tidak bisa membuka admin PRGG")

    # ---------- 9. Admin: progres PRGG I/II, hapus kelompok & periode
    a.goto(BASE + "#/prgg/admin"); ready(a)
    a.select_option("select[aria-label='Periode PRGG']", label="PRGG 2026/2027 · berjalan") if a.locator("select[aria-label='Periode PRGG'] option", has_text="2026/2027 · berjalan").count() else \
        a.select_option("select[aria-label='Periode PRGG']", label="PRGG 2026/2027")
    ready(a)
    a.click(".tabs > button:has-text('Kelompok')"); a.wait_for_selector("table.kk-progres")
    cek(a.locator("table.kk-progres thead th.prgg-mk-head").count() == 2 and a.locator("table.kk-progres tbody tr").first.locator("button.kk-selbtn").count() == 6,
        "matriks admin: kolom PRGG I & II (6 sel per kelompok)")
    shot(a, "15_admin_progres_12")
    cek("PRGG I 1/6 · PRGG II 0/6" in a.locator("table.kk-progres tbody tr", has_text="Kel 1").inner_text(), "matriks: jumlah tautan per mata kuliah (produk PRGG I dari pembimbing)")

    # ---------- 9a. Dialog kelompok: judul bersama, tautan per mata kuliah, kelola anggota tanpa CSV
    def buka_kel(no):
        a.locator("table.kk-progres tbody tr", has_text=f"Kel {no}").locator("button.kk-kel").click()
        a.wait_for_selector(".dialog[open] select[aria-label^='Status']")
    buka_kel(1)
    cek(a.locator(".dialog .prgg-mk button").count() == 2, "dialog kelompok: tautan dengan pilihan PRGG I | PRGG II")
    a.fill(".dialog textarea[aria-label='Judul topik PRGG']", "Pemetaan Uji Satu dengan UAV (rev)")
    a.click(".dialog .prgg-mk button:has-text('PRGG II')")
    a.fill(".dialog input[aria-label='Tautan Poster PRGG II']", "https://drive.google.com/poster-prgg2")
    cek("PRGG II · 1/6" in a.locator(".dialog .prgg-mk").inner_text(), "tombol mata kuliah menghitung tautan terisi")
    a.click(".dialog button:has-text('Tutup')")
    cek("belum disimpan" in toast(a) and a.locator(".dialog[open]").count() == 1, "Tutup dengan perubahan belum disimpan: diperingatkan dulu")
    shot(a, "15b_dialog_kelompok_tautan", full=False)
    a.click(".dialog button:has-text('Simpan judul')")
    cek("diperbarui" in toast(a), "judul & tautan PRGG II disimpan"); ready(a)
    cek(db("select judul from sipintas.prgg_kelompok where no = 1 and periode_id = (" + P27 + ")")[0][0] == "Pemetaan Uji Satu dengan UAV (rev)"
        and db("select m.kode, t.link_poster from sipintas.prgg_tautan t join sipintas.prgg_mk m on m.id = t.mk_id join sipintas.prgg_kelompok k on k.id = t.kelompok_id where k.no = 1 and k.periode_id = (" + P27 + ") order by 1")
        == [("prgg1", None), ("prgg2", "https://drive.google.com/poster-prgg2")], "DB: judul bersama; poster hanya di PRGG II (produk PRGG I dari pembimbing tetap)")
    a.wait_for_selector("table.kk-progres")
    cek("PRGG I 1/6 · PRGG II 1/6" in a.locator("table.kk-progres tbody tr", has_text="Kel 1").inner_text(), "matriks diperbarui setelah simpan")
    buka_kel(1)
    cek(a.locator(".dialog table.prgg-anggota tbody tr").count() == 3 and a.locator(".dialog button.prgg-keluar:disabled").count() == 3,
        "anggota bernilai: tombol Keluarkan nonaktif")
    a.fill(".dialog input[aria-label='NIM anggota baru']", "22/999305/tk/99305")
    a.fill(".dialog input[aria-label='Nama anggota baru']", "Uji Lima")
    a.press(".dialog input[aria-label='Nama anggota baru']", "Enter")
    cek("Mahasiswa baru 22/999305/TK/99305" in toast(a), "tambah anggota baru dari dialog (Enter)")
    a.wait_for_function("document.querySelectorAll('.dialog table.prgg-anggota tbody tr').length === 4")
    cek("buka kunci" in a.locator(".dialog .notice.warn").inner_text(), "peringatan: penilaian PRGG I yang sudah final perlu dibuka kuncinya")
    baris = a.locator(".dialog table.prgg-anggota tbody tr", has_text="99305")
    baris.locator("button:has-text('Ubah')").click()
    a.fill(".dialog input[aria-label='Nama 22/999305/TK/99305']", "Uji Lima Benar")
    a.click(".dialog button:has-text('Simpan data')")
    cek("diperbarui" in toast(a), "ubah nama mahasiswa buatan PRGG")
    a.wait_for_function("[...document.querySelectorAll('.dialog table.prgg-anggota td')].some(td => td.textContent.includes('Uji Lima Benar'))")
    a.locator(".dialog table.prgg-anggota tbody tr", has_text="Uji Satu").locator("button:has-text('Ubah')").click()
    cek("tidak bisa dipindah" in a.locator(".dialog tr.prgg-edit").inner_text(), "anggota bernilai: pindah tidak tersedia")
    a.locator(".dialog table.prgg-anggota tbody tr", has_text="Uji Satu").locator("button:has-text('Tutup')").click()
    a.locator(".dialog table.prgg-anggota tbody tr", has_text="99305").locator("button:has-text('Ubah')").click()
    a.fill(".dialog input[aria-label='Pindah ke kelompok']", "2")
    shot(a, "15c_dialog_anggota", full=False)
    a.click(".dialog button:has-text('Pindahkan')")
    cek("dipindah ke kelompok 2" in toast(a), "pindah anggota ke kelompok 2")
    a.wait_for_function("document.querySelectorAll('.dialog table.prgg-anggota tbody tr').length === 3")
    a.click(".dialog button:has-text('Tutup')"); ready(a); a.wait_for_selector("table.kk-progres")
    buka_kel(2)
    a.select_option(".dialog select[aria-label='Status Uji Empat']", "mundur")
    cek("diperbarui" in toast(a), "status anggota langsung tersimpan")
    cek(db("select a.status from sipintas.prgg_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id where m.nim = '22/999304/TK/99304'")[0][0] == "mundur", "DB: status mundur")
    a.wait_for_selector(".dialog select[aria-label='Status Uji Empat']")
    a.select_option(".dialog select[aria-label='Status Uji Empat']", "aktif"); toast(a)
    a.wait_for_function("document.querySelectorAll('.dialog table.prgg-anggota tbody tr').length === 3")
    k = a.locator(".dialog table.prgg-anggota tbody tr", has_text="99305").locator("button.prgg-keluar")
    k.click()
    cek(k.inner_text() == "Yakin keluarkan?" and a.locator(".dialog table.prgg-anggota tbody tr").count() == 3, "keluarkan: konfirmasi dua langkah")
    k.click()
    cek("dikeluarkan dari kelompok 2" in toast(a), "anggota dikeluarkan")
    a.wait_for_function("document.querySelectorAll('.dialog table.prgg-anggota tbody tr').length === 2")
    cek(db("select count(*) from sipintas.prgg_anggota where periode_id = (" + P27 + ")")[0][0] == 5
        and db("select count(*) from core.mahasiswa where nim = '22/999305/TK/99305'")[0][0] == 1, "DB: 5 anggota, data mahasiswa baru tetap ada")
    a.click(".dialog button:has-text('Tutup')"); ready(a); a.wait_for_selector("table.kk-progres")
    a.locator("table.kk-progres tbody tr", has_text="Kel 1").locator("button.kk-kel").click(); a.wait_for_selector(".dialog[open]")
    a.click(".dialog button:has-text('Hapus kelompok')"); a.wait_for_selector(".dialog[open] input[placeholder='HAPUS']")
    cek("SUDAH PUNYA NILAI" in a.locator(".dialog").inner_text(), "hapus kelompok bernilai: peringatan + wajib ketik HAPUS")
    a.fill(".dialog input[placeholder='HAPUS']", "hapus"); a.click(".dialog button:has-text('Hapus kelompok')")
    cek("HAPUS" in toast(a), "konfirmasi salah ditolak")
    a.click(".dialog button:has-text('Batal')")
    a.locator("table.kk-progres tbody tr", has_text="Kel 2").locator("button.kk-kel").click(); a.wait_for_selector(".dialog[open]")
    a.click(".dialog button:has-text('Hapus kelompok')"); a.wait_for_selector(".dialog[open] h2:has-text('Hapus Kelompok 2')")
    cek(a.locator(".dialog input[placeholder='HAPUS']").count() == 0, "kelompok tanpa nilai: cukup konfirmasi")
    a.click(".dialog button:has-text('Hapus kelompok')")
    cek("Kelompok 2 dihapus" in toast(a), "kelompok 2 dihapus"); ready(a)
    cek(db("select count(*) from sipintas.prgg_kelompok where periode_id = (" + P27 + ")")[0][0] == 1 and
        db("select count(*) from core.mahasiswa where nim = '22/999303/TK/99303'")[0][0] == 1, "DB: 1 kelompok tersisa, data mahasiswa tetap")
    a.click("button:has-text('+ Periode baru')")
    a.fill(".dialog input[placeholder='2026/2027']", "2027/2028")
    a.click(".dialog button:has-text('Buat periode')"); toast(a); ready(a)
    a.click("button:has-text('Hapus periode')"); a.wait_for_selector(".dialog[open] input[placeholder='2027/2028']")
    a.fill(".dialog input[placeholder='2027/2028']", "2027"); a.click(".dialog button:has-text('Hapus periode')")
    cek("persis" in toast(a), "hapus periode: kode salah ditolak")
    a.fill(".dialog input[placeholder='2027/2028']", "2027/2028")
    shot(a, "16_hapus_periode", full=False)
    a.click(".dialog button:has-text('Hapus periode')")
    cek("dihapus" in toast(a), "periode 2027/2028 dihapus"); ready(a)
    cek(db("select count(*) from sipintas.prgg_periode where kode = '2027/2028'")[0][0] == 0
        and db("select count(*) from sipintas.prgg_periode")[0][0] == 2, "DB: periode terhapus, dua periode lain utuh")

    # ---------- 10. Ponsel & batas akses
    m = page_as(br, "diyono@ugm.ac.id", "Diyono", w=390, h=844)
    m.goto(BASE + "#/prgg"); ready(m); shot(m, "17_ponsel_kartu")
    s = page_as(br, "helmy@ugm.ac.id", "Helmy")
    s.goto(BASE + "#/prgg/admin"); ready(s)
    cek("Tidak diizinkan" in s.locator("#app").inner_text(), "admin skripsi tidak bisa membuka admin PRGG")
    mh = db("select o.email from core.orang o join sipintas.prgg_anggota a on a.mahasiswa_id = o.id where o.email is not null limit 1")[0][0]
    x = page_as(br, mh, "Mahasiswa")
    x.goto(BASE + "#/prgg"); ready(x)
    cek("Belum ada akses" in x.locator("#app").inner_text(), "mahasiswa tidak punya akses PRGG")
    d.goto(BASE + "#/kk"); ready(d)
    cek("Kemah Kerja" in d.locator("#app").inner_text(), "modul KK tetap terbuka")
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
errors = [e for e in errors if "favicon" not in e]
print("ERROR KONSOL:", *errors, sep="\n  ") if errors else print("Tanpa error konsol.")
