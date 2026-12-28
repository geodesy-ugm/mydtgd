"""Uji UI SIPINTAS v2 — Kemah Kerja: tim polut (tim poligon utama) (Chrome headless, emulator PostgREST lokal).
Jalankan setelah tests/db_semua.sh (DB "t" bersih) + tests/siapkan_web_uji.sh /home/claude/web,
emulator: python3 tests/pgrest_mini.py /home/claude/web 8787. Data uji dibuat lewat tampilan: periode 2026/2027,
CSV 25 kelompok x 5 mahasiswa (nama rekaan), orang pertama tiap kelompok = tim polut.
Dosen kelompok: d1 Shift 1, d2 Shift 2, ds Studio (masing-masing semua kelompok). Penilai seluruh tim polut: dp di Shift 1, dp2 di Studio (opsional).
"""
import base64, csv, datetime as dt, io, json, os, re, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_kkpolut/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a); return k.fetchall() if k.description else None


def sebagai(email, sql, *a):
    """RPC sebagai seseorang (langsung ke DB), untuk menyiapkan data."""
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute("select set_config('request.jwt.claims', %s, true)", (json.dumps({"email": email}),)); k.execute(sql, a)
        return k.fetchall() if k.description else None


def sesi(email, nama):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    uid = str(uuid.uuid5(uuid.NAMESPACE_DNS, email))
    tok = b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": uid, "email": email, "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"
    return {"access_token": tok, "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": uid, "aud": "authenticated", "role": "authenticated", "email": email, "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


UBIN = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mM8c+bMfwAGgAL+gA3DxQAAAABJRU5ErkJggg==")   # PNG 1x1


def page_as(browser, email, nama="Uji", w=1280, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    ctx.route(re.compile(r"arcgisonline\.com|tile\.openstreetmap\.org"), lambda r: r.fulfill(body=UBIN, content_type="image/png"))
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.add_init_script("window.__jalan=0;{const f=window.fetch;window.fetch=(...a)=>{window.__jalan++;return f(...a).finally(()=>{window.__jalan--;});};}")   # banyaknya permintaan yang sedang berjalan, untuk tenang()
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    return p


def shot(p, name, full=True): p.wait_for_timeout(200); p.screenshot(path=OUT + name + ".png", full_page=full)
def ready(p): p.wait_for_function("document.querySelector('#app .page-head, #app .empty') && !document.querySelector('#app .loading-screen')", timeout=15000); p.wait_for_timeout(200)
def buka(p, rute):   # alamat yang sama tidak memuat ulang data, jadi dimuat ulang
    u = BASE + "#/kk" + rute; p.reload() if p.url == u else p.goto(u); p.wait_for_timeout(150); ready(p)
def rapi(t): return re.sub(r"\s+", " ", t).strip()
def teks(p, sel): return rapi(p.locator(sel).inner_text())


def tenang(p):
    """Tunggu sampai tidak ada permintaan ke server selama 150 ms."""
    p.evaluate("() => new Promise((ya) => { let sejak = performance.now(); const cek = () => { const t = performance.now(); if (window.__jalan) sejak = t; t - sejak > 150 ? ya() : setTimeout(cek, 25); }; cek(); })")


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()"); tenang(p)
    return t


def galat(kode, n=1):
    """Permintaan yang memang ditolak server meninggalkan tepat n baris 'Failed to load resource' di konsol."""
    kena = [e for e in errors if f"status of {kode}" in e]; errors[:] = [e for e in errors if e not in kena]; return len(kena) == n


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


DEPAN = "Adi Bagas Citra Dimas Eka Fajar Gita Hana Indra Joko Kartika Lestari Maya Nanda Oka Putri Rangga Sari Tegar Utami Vina Wahyu Yoga Zahra Arif".split()
BLKG = "Pratama Saputra Wibowo Nugroho Hidayat".split()
nama = lambda no, u: f"{DEPAN[no - 1]} {BLKG[u - 1]}"          # kelompok no, urutan u di file
nim = lambda no, u: f"24/{540000 + 10 * no + u}/TK/{59000 + 10 * no + u}"
CSV = "\ufeffkelompok;nim;nama;email\n" + "\n".join(f"{no};{nim(no, u)};{nama(no, u)};" for no in range(1, 26) for u in range(1, 6)) + "\n"
ADM = "sigitm@ugm.ac.id"
POLUT = """select string_agg(k.no || ':' || o.nama, ', ' order by k.no) from sipintas.kk_anggota a join sipintas.kk_kelompok k on k.id = a.kelompok_id
           join core.orang o on o.id = a.mahasiswa_id join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027' and a.polut"""
NSKOR = """select count(*) from sipintas.kk_nilai n join sipintas.v_kk_penilaian v on v.id = n.penilaian_id join sipintas.kk_periode p on p.id = v.periode_id
           where p.kode = '2026/2027' and v.komponen_kode = 'shift1' and v.polut = %s and v.kelompok_no = any(%s)"""

# dosen tanpa peran khusus dan tanpa penilaian KK periode lama yang belum selesai
dosen = db("""select o.id::text, o.email, coalesce(d.nama_gelar, o.nama) from core.dosen d join core.orang o on o.id = d.orang_id
              where d.status in ('Aktif', '') and o.aktif and d.kode_dosen is not null and not exists (select 1 from core.akses a where a.orang_id = d.orang_id)
                and not exists (select 1 from sipintas.kk_penilaian p where p.penilai_id = d.orang_id and not p.dikunci) order by o.email limit 5""")
d1, dp, dp2, d2, ds = dosen

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Admin: unggah CSV pertama kali, tim polut otomatis = orang pertama tiap kelompok
    a = page_as(br, ADM, "Sigit M"); buka(a, "/admin")
    cek(a.locator("table.kk-progres th", has_text="Polut").count() == 0 and a.locator("button.kk-selbtn").count() > 100, "periode 2025/2026 tanpa tim polut: tabel admin tetap seperti semula")
    a.click("button:has-text('+ Periode baru')"); a.fill(".dialog input[placeholder='2026/2027']", "2026/2027"); a.click(".dialog button:has-text('Buat periode')"); toast(a); ready(a)
    cek("Orang pertama di setiap kelompok otomatis menjadi tim polut" in teks(a, "#app"), "petunjuk unggah menyebut aturan tim polut")
    a.fill("textarea.input", CSV); a.click("button:has-text('Periksa')"); a.wait_for_selector(".kk-polut-daftar")
    daftar = [rapi(t) for t in a.locator(".kk-polut-daftar li").all_inner_texts()]
    cek(len(daftar) == 25 and daftar[0] == f"Kel 1 {nama(1, 1)}" and daftar[24] == f"Kel 25 {nama(25, 1)}" and "akan ditetapkan" in teks(a, ".kk-laporan") and db(POLUT)[0][0] is None,
        "pratinjau: 25 calon tim polut = orang pertama tiap kelompok, belum disimpan")
    shot(a, "01_pratinjau")
    a.click("button:has-text('Simpan ke database')"); a.click(".dialog button:has-text('Simpan')"); cek("tersimpan" in toast(a).lower(), "daftar kelompok tersimpan")
    cek(db(POLUT)[0][0] == ", ".join(f"{n}:{nama(n, 1)}" for n in range(1, 26)), "DB: 25 tim polut ditetapkan dari unggahan pertama")
    per = db("select id::text from sipintas.kk_periode where kode = '2026/2027'")[0][0]

    # ---------- 2. Kelompok & progres: tanpa kolom tambahan; tim polut satu baris di atas Kel 1, ganti/lepas orangnya lewat dialog kelompok
    a.wait_for_timeout(1300); a.click(".tabs button:has-text('Kelompok & progres')"); a.wait_for_selector("table.kk-progres tbody tr"); tenang(a)
    kepala_tabel = lambda q: [rapi(t).upper() for t in q.locator("table.kk-progres th").all_inner_texts()]
    baris = lambda no: a.locator("table.kk-progres tbody tr", has=a.locator("button.kk-kel", has_text=re.compile(rf"^Kel {no}$")))
    tim = lambda q: q.locator("table.kk-progres tbody tr.kk-baris-polut")
    sel_tim = lambda i, q: rapi(tim(q).locator(":scope > td").nth(i).inner_text())
    cek(len(kepala_tabel(a)) == 8 and not any("POLUT" in x for x in kepala_tabel(a)), f"Kelompok & progres tanpa kolom tim polut {kepala_tabel(a)[2:]}")
    cek(tim(a).count() == 1 and "kk-baris-polut" in (a.locator("table.kk-progres tbody tr").first.get_attribute("class") or "") and sel_tim(0, a) == "Tim Polut" and sel_tim(1, a).startswith("25 mahasiswa")
        and [sel_tim(i, a) for i in range(2, 8)] == ["—", "—", "Belum ditugaskan", "—", "—", "—"], "satu baris Tim Polut di atas Kel 1: hanya Shift 1 yang perlu penilai, Studio opsional, komponen lain strip")
    cek("0/151" in teks(a, ".stats") and rapi(a.locator(".stats .stat").last.inner_text()).startswith("126 "), "ringkasan: 25 × 6 penilaian kelompok + 1 tim polut; 126 di antaranya belum ada penilai")
    muat = lambda tabel: a.evaluate("t => { const w = document.querySelector(t).parentElement; return w.scrollWidth <= w.clientWidth + 1; }", tabel)
    cek(muat("table.kk-progres"), "tabel progres muat di layar 1280 tanpa geser ke samping")
    a.fill("input[type=search]", "tim polut"); a.wait_for_timeout(200)
    cek(a.locator("table.kk-progres tbody tr").count() == 1 and tim(a).count() == 1, "pencarian \"tim polut\" menampilkan barisnya"); a.fill("input[type=search]", ""); a.wait_for_timeout(200)
    a.click("section.pager button:has-text('2'), .pager button:has-text('2')"); a.wait_for_timeout(200)
    cek(tim(a).count() == 0 and baris(25).count() == 1, "halaman kedua hanya berisi kelompok"); a.click(".pager button:has-text('1')"); a.wait_for_timeout(200)
    baris(3).locator("button.kk-kel").click(); a.wait_for_selector("#dialog[open] .kk-pilih-polut input"); tenang(a)
    radio = lambda no, u: a.locator(f"#dialog input[aria-label='Tim polut {nim(no, u)}']")
    cek(radio(3, 1).is_checked() and a.locator("#dialog .kk-pilih-polut input:checked").count() == 1, "dialog kelompok: tim polut terpilih di kolom Polut")
    radio(3, 2).check(); t = toast(a)
    cek(t == f"{nama(3, 2)} sekarang tim polut kelompok 3, menggantikan {nama(3, 1)}." and radio(3, 2).is_checked() and not radio(3, 1).is_checked(), f"ganti tim polut dengan satu klik ({t})")
    cek("Penilai tim polut belum ditentukan" in teks(a, "#dialog .notice") and "baris Tim Polut" in teks(a, "#dialog .notice"), "peringatan: penilai tim polut belum ditentukan, dan di mana memilihnya")
    shot(a, "02_dialog_kelompok", full=False)
    a.click("#dialog .dlg-foot button:has-text('Tutup')"); ready(a); tenang(a)
    tim(a).locator("details summary").click(); daftar = [rapi(t) for t in tim(a).locator("li").all_inner_texts()]
    cek(len(daftar) == 25 and daftar[2].startswith(nama(3, 2)) and "Kel 3" in daftar[2], f"daftar orang di baris Tim Polut mengikuti pergantian ({daftar[2]})")
    shot(a, "02b_progres")
    baris(4).locator("button.kk-kel").click(); a.wait_for_selector("#dialog[open] .kk-pilih-polut input"); tenang(a)
    a.click(f"#dialog button[aria-label='Ubah {nim(4, 1)}']"); a.click("#dialog button:has-text('Lepas dari tim polut')"); toast(a)
    cek("sekarang tanpa tim polut" in teks(a, "#dialog .notice") and a.locator("#dialog .kk-pilih-polut input:checked").count() == 0, "tim polut dapat dilepas")
    a.locator(f"#dialog select[aria-label='Status {nim(4, 5)}']").select_option("mundur"); toast(a)
    cek(radio(4, 5).is_disabled() and radio(4, 2).is_enabled(), "mahasiswa mundur tidak dapat dipilih sebagai tim polut")
    a.locator(f"#dialog select[aria-label='Status {nim(4, 5)}']").select_option("aktif"); toast(a)
    a.click("#dialog .dlg-foot button:has-text('Tutup')"); ready(a); tenang(a)
    cek("Belum punya tim polut: Kelompok 4." in teks(a, "#app") and sel_tim(1, a).startswith("24 mahasiswa"), "kelompok tanpa tim polut disebut di atas tabel")
    baris(4).locator("button.kk-kel").click(); a.wait_for_selector("#dialog[open] .kk-pilih-polut input"); tenang(a)
    radio(4, 1).check(); toast(a); a.click("#dialog .dlg-foot button:has-text('Tutup')"); ready(a); tenang(a)
    cek("Belum punya tim polut" not in teks(a, "#app") and sel_tim(1, a).startswith("25 mahasiswa"), "tim polut kelompok 4 ditetapkan kembali")

    def dialog_tim(i):
        tim(a).locator(":scope > td").nth(i).locator("button").click(); a.wait_for_selector("#dialog[open] select")
    dialog_tim(4); cek("Tim Polut" in teks(a, "#dialog h2") and "25 mahasiswa" in teks(a, "#dialog") and a.locator("#dialog button:has-text('Isi nilai')").count() == 0, "sel Shift 1 di baris Tim Polut membuka penugasannya; formulirnya baru ada setelah dosennya dipilih")
    a.click("#dialog button:has-text('Tutup')")
    dialog_tim(7); cek("opsional" in teks(a, "#dialog").lower() and "rata-rata" in teks(a, "#dialog"), "sel Studio menjelaskan bahwa penilainya opsional dan nilainya dirata-rata"); a.click("#dialog button:has-text('Tutup')")

    # ---------- 3. Atur penilai: satu baris Tim Polut di atas Kel 1
    a.click(".tabs button:has-text('Atur penilai')"); a.wait_for_selector("table.kk-penilai tbody tr")
    kol = [rapi(t).upper() for t in a.locator("table.kk-penilai th").all_inner_texts()]; tr = a.locator("table.kk-penilai tbody tr"); b0 = tr.first.locator(":scope > td")
    cek(len(kol) == 7 and not any("POLUT" in x for x in kol) and tr.count() == 26 and rapi(b0.nth(1).inner_text()) == "Tim Polut 25 mhs" and rapi(tr.nth(1).locator("td").nth(1).inner_text()).startswith("Kel 1 "), f"Atur penilai: baris Tim Polut di atas Kel 1, tanpa kolom tambahan ({kol[2:]})")
    cek([rapi(b0.nth(i).inner_text()) for i in (2, 4, 5)] == ["—", "—", "—"] and b0.nth(3).locator("select").count() == 1 and b0.nth(6).locator("select").count() == 1 and tr.first.locator("input[type=checkbox]").count() == 0, "baris Tim Polut: hanya Shift 1 dan Studio yang dapat dipilih, lainnya strip")
    p1, pst = a.locator("select[aria-label='Penilai tim polut Shift 1']"), a.locator("select[aria-label='Penilai tim polut Studio']")
    cek(p1.locator("option").first.inner_text() == "—" and "opsional" in pst.locator("option").first.inner_text() and "dirata-rata" in teks(a, "#app"), "Studio ditandai opsional, dan petunjuk menyebut nilainya dirata-rata")
    cek(muat("table.kk-penilai") and not any("Polut" in t for t in a.locator(".kk-massal select >> nth=0").locator("option").all_inner_texts()), "Atur penilai muat di layar 1280; isi massal hanya untuk kelompok")
    p1.select_option(value=dp[0]); cek("1 perubahan" in teks(a, ".scorebar"), "memilih satu dosen untuk seluruh tim polut = satu perubahan")
    a.locator("table.kk-penilai thead input[type=checkbox]").check()
    def massal(komp, d):
        a.select_option(".kk-massal select >> nth=0", label=next(t for t in a.locator(".kk-massal select >> nth=0").locator("option").all_inner_texts() if t.startswith(komp)))
        a.select_option(".kk-massal select >> nth=1", value=d[0]); a.click("button:has-text('Terapkan ke kelompok tercentang')"); return toast(a)
    cek("25 kelompok diisi" in massal("Shift 1", d1) and p1.input_value() == dp[0], "isi massal Shift 1 mengisi 25 kelompok, penilai tim polut tidak tersentuh")
    massal("Shift 2", d2); massal("Studio", ds); cek("76 perubahan" in teks(a, ".scorebar"), "76 perubahan menunggu disimpan")
    a.locator("details.kk-beban summary").click(); beban = [rapi(t) for t in a.locator("details.kk-beban tbody tr").all_inner_texts()]
    cek(any(t.endswith(" Polut 1") for t in beban) and "50 sel belum ada penilai" in teks(a, "details.kk-beban summary"), f"beban dosen menyebut tim polut; Studio tim polut yang kosong tidak dihitung kurang ({[t for t in beban if 'Polut' in t]})")
    shot(a, "03_atur_penilai")
    a.click(".scorebar button:has-text('Simpan perubahan')"); cek("76 penugasan" in toast(a), "76 penugasan disimpan"); ready(a); a.wait_for_selector("table.kk-penilai tbody tr")
    cek(db("""select string_agg(x.k, ' ' order by x.k) from (select v.komponen_kode || '/' || v.polut || '/' || v.penilai_email || '/' || count(*) as k from sipintas.v_kk_penilaian v where v.periode_id = %s and v.komponen_kode in ('shift1', 'studio')
              group by v.komponen_kode, v.polut, v.penilai_email) x""", per)[0][0] == f"shift1/false/{d1[1]}/25 shift1/true/{dp[1]}/25 studio/false/{ds[1]}/25" and p1.input_value() == dp[0], "DB: dosen itu menjadi penilai ke-25 orang tim polut")
    a.click(".tabs button:has-text('Komponen')"); a.wait_for_selector(".kk-switch")
    for i in range(a.locator(".kk-switch input").count()): a.locator(".kk-switch input").nth(i).check(); toast(a)

    # ---------- 4. Penilai tim polut: satu kartu, formulir per lima orang
    p = page_as(br, dp[1], dp[2]); p.goto(BASE + "#/"); p.wait_for_selector("article.module:has-text('Kemah Kerja') >> text=/menunggu/"); tenang(p)
    cek("1 menunggu" in rapi(p.locator("article.module", has_text="Kemah Kerja").inner_text()), "beranda SIPINTAS: tim polut dihitung satu penilaian")
    buka(p, ""); p.click(".tabs button:has-text('Shift 1')") if p.locator(".tabs button").count() > 1 else None
    kartu = p.locator("article.kk-kartu-polut")
    bagian = lambda q=p: [rapi(t) for t in q.locator(".kk-bagian a").all_inner_texts()]
    cek("tim polut (25 mahasiswa)" in teks(p, ".page-head") and kartu.count() == 1 and p.locator("article.kk-card").count() == 1 and "0/300 skor" in teks(p, "article.kk-kartu-polut") and "rata-rata" not in teks(p, "article.kk-kartu-polut"), "Penilaian Saya: satu kartu untuk 25 orang tim polut")
    cek(bagian() == [f"Kelompok {x} Belum dinilai" for x in ("1–5", "6–10", "11–15", "16–20", "21–25")], f"kartu dibagi per lima orang: {bagian()}")
    shot(p, "04_kartu_polut")
    p.click(".kk-bagian a:has-text('Kelompok 6–10')"); p.wait_for_selector(".kk-matrix"); ready(p)
    kol = [rapi(t) for t in p.locator(".kk-matrix thead th.kk-mhs").all_inner_texts()]
    cek(teks(p, ".page-head h1") == "Tim Polut · Kelompok 6–10" and kol == [f"KEL {n} {nama(n, 1)} {nim(n, 1)}" for n in range(6, 11)] and p.locator(".kk-matrix tbody tr").count() == 12 and p.locator(".kk-cell input").count() == 60,
        "formulir tim polut: Kelompok 6–10, lima kolom, 12 butir")
    baris_f = lambda i, q=p: q.locator(".kk-matrix tbody tr").nth(i)
    baris_f(0).locator("input").nth(0).fill("80"); baris_f(0).locator("button:has-text('Samakan')").click()
    p.click(".kk-bagian a:has-text('Kelompok 11–15')"); p.wait_for_selector("#dialog[open]")
    cek("belum disimpan" in teks(p, "#dialog"), "pindah bagian dengan skor yang belum disimpan: ditanya dulu")
    p.click("#dialog button:has-text('Tetap di halaman ini')"); p.wait_for_timeout(200)
    cek(teks(p, ".page-head h1") == "Tim Polut · Kelompok 6–10" and baris_f(0).locator("input").nth(4).input_value() == "80", "tetap di halaman: skor tidak hilang")
    p.click("button:has-text('Simpan draf')"); cek("Draf tersimpan" in toast(p), "draf tim polut tersimpan"); ready(p)
    cek(db(NSKOR, True, list(range(6, 11)))[0][0] == 5 and "5 dari 60 skor" in teks(p, ".kk-bagian a.active"), "DB: 5 skor di lima penilaian tim polut; kemajuannya tampil di pilihan bagian")
    for i in range(12): baris_f(i).locator("input").nth(0).fill(str(78 + i)); baris_f(i).locator("button:has-text('Samakan')").click()
    baris_f(3).locator("input").nth(2).fill("130"); p.click("button:has-text('Kirim & kunci nilai')"); cek("0–100" in toast(p), "skor 130 ditolak")
    baris_f(3).locator("input").nth(2).fill(""); p.click("button:has-text('Kirim & kunci nilai')"); cek("Masih ada 1 skor kosong" in toast(p), "skor kosong ditolak saat mengirim")
    baris_f(3).locator("input").nth(2).fill("90"); p.click("button:has-text('Kirim & kunci nilai')"); p.wait_for_selector("#dialog[open]")
    cek("Kelompok 6–10 (5 mahasiswa) akan dikirim dan dikunci" in teks(p, "#dialog"), "konfirmasi menyebut kelompok dan jumlah mahasiswanya")
    p.click("#dialog button:has-text('Ya, kirim nilai')"); t = toast(p); p.wait_for_function("document.querySelector('.page-head h1')?.innerText.includes('11–15')"); ready(p)
    cek("Lanjut ke Kelompok 11–15" in t and "Nilai terkirim" in bagian()[1], f"setelah dikirim langsung ke bagian berikutnya ({t})")
    cek(db("select count(*) from sipintas.v_kk_penilaian where periode_id = %s and polut and dikunci and kelompok_no between 6 and 10 and jumlah_terisi = 12", per)[0][0] == 5, "DB: lima penilaian tim polut terkunci lengkap")
    p.click(".kk-bagian a:has-text('Kelompok 6–10')"); p.wait_for_function("document.querySelector('.page-head h1')?.innerText.includes('6–10')"); ready(p)
    cek("sudah terkirim dan terkunci" in teks(p, "#app .notice.ok") and p.locator(".kk-cell input:not([readonly])").count() == 0 and p.locator("button:has-text('Kirim & kunci')").count() == 0 and p.locator("button:has-text('Buka kunci')").count() == 0, "bagian yang sudah terkirim hanya dapat dilihat")
    shot(p, "05_polut_terkirim")

    # ---------- 5. Dosen Shift 1 kelompok: kolom polut tertutup
    q = page_as(br, d1[1], d1[2]); buka(q, "")
    k2 = q.locator("article.kk-card", has=q.locator("h3", has_text=re.compile(r"^Kelompok 2$")))
    cek("0/48 skor" in k2.inner_text() and k2.locator(".kk-anggota li").count() == 5 and k2.locator("li", has_text=nama(2, 1)).locator(".badge.polut").count() == 1 and k2.locator(".badge.polut").count() == 1
        and f"Tim polut dinilai terpisah oleh {dp[2]}" in rapi(k2.inner_text()), "kartu Shift 1: 4 × 12 skor, polut ditandai beserta nama penilainya")
    k2.locator("a.btn").click(); q.wait_for_selector(".kk-matrix"); ready(q)
    kol = [rapi(t) for t in q.locator(".kk-matrix thead th.kk-mhs").all_inner_texts()]
    cek(q.locator(".kk-cell input").count() == 48 and kol[4] == f"MHS 5 {nama(2, 1)} {nim(2, 1)} Tim polut" and q.locator("td.terpisah").count() == 1 and f"dinilai terpisah oleh {dp[2]}" in teks(q, "td.terpisah"),
        "formulir Shift 1: empat kolom isian, kolom tim polut tertutup dengan keterangan penilainya")
    cek("4 mahasiswa dinilai di sini, 1 tim polut dinilai terpisah" in teks(q, "dl.kv"), "keterangan anggota menyebut tim polut")
    shot(q, "06_form_shift1")
    for i in range(12): baris_f(i, q).locator("input").nth(0).fill(str(80 + i % 4)); baris_f(i, q).locator("button:has-text('Samakan')").click()
    cek("48/48" in teks(q, ".scorebar"), "Samakan mengisi empat anggota")
    q.click("button:has-text('Kirim & kunci nilai')"); q.wait_for_selector("#dialog[open]"); cek("(4 mahasiswa)" in teks(q, "#dialog"), "konfirmasi: 4 mahasiswa")
    q.click("#dialog button:has-text('Ya, kirim nilai')"); toast(q); ready(q)
    cek(db(NSKOR, False, [2])[0][0] == 48 and db(NSKOR, True, [2])[0][0] == 0, "DB: 48 skor kelompok, tanpa skor untuk tim polut")
    q.goto(BASE + f"#/kk/polut/{per}?kel=2"); q.wait_for_selector("#app .empty"); cek("bukan penilai tim polut" in teks(q, "#app"), "dosen Shift 1 biasa ditolak di formulir tim polut")

    # ---------- 6. Shift 2: lima anggota dinilai bersama, polut hanya ditandai
    r = page_as(br, d2[1], d2[2]); buka(r, "")
    k3 = r.locator("article.kk-card", has=r.locator("h3", has_text=re.compile(r"^Kelompok 3$")))
    n_butir2 = db("select count(*) from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id where k.periode_id = %s and k.kode = 'shift2'", per)[0][0]
    cek(f"0/{5 * n_butir2} skor" in k3.inner_text() and k3.locator("li", has_text=nama(3, 2)).locator(".badge.polut").count() == 1 and "dinilai terpisah" not in k3.inner_text(), "kartu Shift 2: lima anggota, polut (hasil penggantian) ditandai")
    k3.locator("a.btn").click(); r.wait_for_selector(".kk-matrix"); ready(r)
    cek(r.locator(".kk-cell input").count() == 5 * n_butir2 and r.locator("td.terpisah").count() == 0 and [rapi(t).endswith("Tim polut") for t in r.locator("th.kk-mhs").all_inner_texts()] == [False, True, False, False, False], "formulir Shift 2: semua anggota diisi, polut ditandai di tempatnya")
    shot(r, "07_form_shift2")

    # ---------- 7. Admin: formulir tim polut atas nama penilai, buka kunci satu orang, mengganti polut yang sudah dinilai
    buka(a, "/admin"); a.click(".tabs button:has-text('Kelompok & progres')"); a.wait_for_selector("table.kk-progres tbody tr"); tenang(a)
    cek("5 dari 25 orang terkirim" in sel_tim(4, a) and "Draf tersimpan" in sel_tim(4, a), f"baris Tim Polut menyebut kemajuan penilaiannya ({sel_tim(4, a)})")
    dialog_tim(4)
    cek(a.locator("#dialog select").is_disabled() and "buka kunci" in teks(a, "#dialog").lower() and "5 dari 25 orang terkirim" in teks(a, "#dialog"), "penilai tim polut tidak dapat diganti selama ada nilai yang sudah terkirim; alasannya disebutkan")
    a.click("#dialog button:has-text('Isi nilai (admin)')"); a.wait_for_selector(".kk-matrix"); ready(a)
    cek(teks(a, ".page-head h1") == "Tim Polut · Kelompok 1–5" and "semua=1" in a.url and "komp=shift1" in a.url, "admin membuka formulir tim polut di bagian yang belum selesai")
    a.click(".kk-bagian a:has-text('Kelompok 6–10')"); a.wait_for_function("document.querySelector('.page-head h1')?.innerText.includes('6–10')"); ready(a)
    a.click(f"button[aria-label='Buka kunci nilai {nama(7, 1)}']"); a.fill("#dialog textarea", "Koreksi butir g1"); a.click("#dialog button:has-text('Buka kunci')"); toast(a); ready(a)
    cek("4 dari 5 orang terkirim" in teks(a, ".kk-bagian a.active") and a.locator(".kk-cell input:not([readonly])").count() == 12 and "4 dari 5 mahasiswa di bagian ini sudah terkirim" in teks(a, "#app .notice.info") and a.locator(".mode-admin").count() == 1,
        "kunci dibuka untuk satu orang saja; empat kolom lain tetap terkunci")
    shot(a, "08_admin_satu_orang")
    baris_f(0, a).locator("input").nth(1).fill("95"); a.click("button:has-text('Kirim & kunci nilai')"); a.wait_for_selector("#dialog[open]")
    cek("tim polut Kelompok 7 (1 mahasiswa)" in teks(a, "#dialog"), "hanya kolom yang terbuka yang dikirim"); a.click("#dialog button:has-text('Ya, kirim nilai')"); toast(a); ready(a)
    cek(db("select sumber from sipintas.v_kk_penilaian where periode_id = %s and polut and kelompok_no = 7 and dikunci", per)[0][0] == "admin", "DB: terkunci kembali, tercatat diisi admin")
    sebagai(dp[1], "select sipintas.kk_kirim_polut(jsonb_build_array(jsonb_build_object('penilaian_id', p.id, 'skor', jsonb_build_object(a.mahasiswa_id, (select jsonb_object_agg(b.id, 88) from sipintas.kk_butir b where b.komponen_id = p.komponen_id))))) "
            "from sipintas.v_kk_penilaian p join sipintas.kk_anggota a on a.kelompok_id = p.kelompok_id and a.polut where p.periode_id = %s and p.polut and p.komponen_kode = 'shift1' and p.kelompok_no = 1", per)
    buka(a, "/admin"); a.wait_for_selector("table.kk-progres tbody tr"); tenang(a)
    baris(6).locator("button.kk-kel").click(); a.wait_for_selector("#dialog[open] .kk-pilih-polut input"); tenang(a)
    radio(6, 2).check(); t = toast(a); cek("sudah final" in t and radio(6, 1).is_checked() and galat(400), "polut yang nilainya sudah final tidak dapat diganti; pilihan kembali ke semula")
    a.click("#dialog .dlg-foot button:has-text('Tutup')"); a.wait_for_timeout(200)
    baris(1).locator("button.kk-kel").click(); a.wait_for_selector("#dialog[open] .kk-pilih-polut input"); tenang(a)
    radio(1, 3).check(); a.wait_for_selector("#dialog .kk-tanya")
    cek(f"{nama(1, 1)} (12 skor Shift 1 dari penilai tim polut)" in teks(a, "#dialog .kk-tanya") and db(NSKOR, True, [1])[0][0] == 12, "mengganti polut yang sudah punya draf: diminta persetujuan, belum ada yang dihapus")
    shot(a, "09_ganti_polut_bernilai", full=False)
    a.click("#dialog .kk-tanya button:has-text('Batal')"); cek(radio(1, 1).is_checked() and a.locator("#dialog .kk-tanya").count() == 0 and radio(1, 3).is_enabled(), "batal: pilihan kembali ke semula")
    radio(1, 3).check(); a.click("#dialog .kk-tanya button:has-text('Hapus draf dan ganti')"); cek("menggantikan" in toast(a) and radio(1, 3).is_checked() and db(NSKOR, True, [1])[0][0] == 0, "disetujui: draf lama dihapus dan tim polut berganti")
    a.click("#dialog .dlg-foot button:has-text('Tutup')"); ready(a); tenang(a)

    # ---------- 8. Studio: dosen kelompok menilai kelima orang; penilai tim polut opsional dan nilainya dirata-rata
    skor_db = lambda no, polut: db("""select count(*) from sipintas.kk_nilai n join sipintas.v_kk_penilaian v on v.id = n.penilaian_id where v.periode_id = %s and v.komponen_kode = 'studio' and v.polut = %s and v.kelompok_no = %s""", per, polut, no)[0][0]
    pen_db = lambda: db("select count(*), coalesce(min(penilai_email), '-') from sipintas.v_kk_penilaian where periode_id = %s and komponen_kode = 'studio' and polut", per)[0]
    def tab(q, awal): q.locator(".tabs button", has_text=awal).click() if q.locator(".tabs button").count() > 1 else None; q.wait_for_timeout(150)
    kartu_kel = lambda q, no: q.locator("article.kk-card", has=q.locator("h3", has_text=re.compile(rf"^Kelompok {no}$")))
    u = page_as(br, ds[1], ds[2]); buka(u, "")
    cek("0/60 skor" in kartu_kel(u, 2).inner_text() and kartu_kel(u, 2).locator(".badge.polut").count() == 0 and "dinilai" not in kartu_kel(u, 2).locator("ol + *").first.inner_text().lower(), "Studio tanpa penilai tim polut: lima anggota dinilai seperti biasa, tanpa penanda")
    sebagai(ds[1], "select sipintas.kk_kirim_nilai(p.id, (select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, 80) from sipintas.kk_butir b where b.komponen_id = p.komponen_id)) from sipintas.kk_anggota a where a.kelompok_id = p.kelompok_id), true) "
            "from sipintas.v_kk_penilaian p where p.periode_id = %s and p.komponen_kode = 'studio' and not p.polut and p.kelompok_no = 2", per)
    buka(a, "/admin"); a.click(".tabs button:has-text('Atur penilai')"); a.wait_for_selector("table.kk-penilai tbody tr")
    cek(p1.is_disabled() and "5/25 final" in rapi(tr.first.locator(":scope > td").nth(3).inner_text()) and pst.is_enabled(), "Atur penilai: penilai Shift 1 tim polut terkunci selama ada nilai final, Studio masih dapat dipilih")
    pst.select_option(value=dp2[0]); a.click(".scorebar button:has-text('Simpan perubahan')"); cek("1 penugasan" in toast(a) and pen_db() == (25, dp2[1]), "admin memilih penilai tim polut di Studio: berlaku untuk ke-25 orang"); ready(a)
    a.click(".tabs button:has-text('Kelompok & progres')"); a.wait_for_selector("table.kk-progres tbody tr"); tenang(a)
    cek("Belum dinilai" in sel_tim(7, a) and "/152" in teks(a, ".stats"), "baris Tim Polut: sel Studio kini berisi penilai dan statusnya, dan ikut dihitung")
    buka(u, ""); k = rapi(kartu_kel(u, 3).inner_text())
    cek("0/60 skor" in k and kartu_kel(u, 3).locator("li", has_text=nama(3, 2)).locator(".badge.polut").count() == 1 and f"Tim polut juga dinilai oleh {dp2[2]}" in k and "rata-rata" in k, "kartu Studio kelompok: tetap lima orang, dengan catatan bahwa polut juga dinilai penilai kedua")
    kartu_kel(u, 3).locator("a.btn").click(); u.wait_for_selector(".kk-matrix"); ready(u)
    cek(u.locator(".kk-cell input:not([readonly])").count() == 60 and u.locator("td.terpisah").count() == 0 and [rapi(t).endswith("Tim polut") for t in u.locator("th.kk-mhs").all_inner_texts()] == [False, True, False, False, False]
        and f"juga dinilai oleh {dp2[2]}" in teks(u, "#app .notice.info") and "5 mahasiswa aktif" in teks(u, "dl.kv"), "formulir Studio kelompok: kelima kolom diisi, kolom polut ditandai dan dijelaskan")
    for i in range(12): baris_f(i, u).locator("input").nth(0).fill("70"); baris_f(i, u).locator("button:has-text('Samakan')").click()
    kaki = [rapi(t) for t in u.locator(".kk-matrix tfoot tr").nth(1).locator("td").all_inner_texts()]
    cek(kaki[1] == "dirata-rata" and kaki[0] == kaki[4] != "—" and [rapi(t) for t in u.locator(".kk-matrix tfoot tr").nth(0).locator("td").all_inner_texts()] == ["70.00"] * 5, f"kontribusi polut tidak dihitung dari satu penilai saja ({kaki})")
    shot(u, "10_form_studio"); u.click("button:has-text('Simpan draf')"); toast(u); ready(u); cek(skor_db(3, False) == 60, "DB: draf Studio kelompok 3 berisi kelima anggota")

    v = page_as(br, dp2[1], dp2[2]); buka(v, "")
    cek("tim polut (25 mahasiswa)" in teks(v, ".page-head") and v.locator("article.kk-card").count() == 1 and "Studio" in teks(v, "article.kk-kartu-polut") and "rata-rata nilai Anda dan nilai dosen kelompoknya" in teks(v, "article.kk-kartu-polut") and len(bagian(v)) == 5,
        "penilai tim polut di Studio: satu kartu berisi 25 orang, dengan keterangan rata-rata")
    shot(v, "11_kartu_polut_studio"); v.click(".kk-bagian a:has-text('Kelompok 1–5')"); v.wait_for_selector(".kk-matrix"); ready(v)
    cek(teks(v, ".page-head h1") == "Tim Polut · Kelompok 1–5" and "komp=studio" in v.url and "STUDIO" in teks(v, ".page-head").upper() and v.locator(".kk-cell input").count() == 60 and "rata-rata" in teks(v, "#app .notice.info"), "formulir tim polut Studio: butir Studio, lima orang per halaman")
    for i in range(12): baris_f(i, v).locator("input").nth(0).fill("90"); baris_f(i, v).locator("button:has-text('Samakan')").click()
    cek(all(rapi(t) == "dirata-rata" for t in v.locator(".kk-matrix tfoot tr").nth(1).locator("td").all_inner_texts()), "semua kolomnya dirata-rata")
    v.click("button:has-text('Kirim & kunci nilai')"); v.wait_for_selector("#dialog[open]"); cek("Nilai Studio tim polut Kelompok 1–5 (5 mahasiswa)" in teks(v, "#dialog"), "konfirmasi menyebut Studio")
    v.click("#dialog button:has-text('Ya, kirim nilai')"); toast(v); v.wait_for_function("document.querySelector('.page-head h1')?.innerText.includes('6–10')"); ready(v)
    cek("komp=studio" in v.url and skor_db(2, True) == 12 and skor_db(2, False) == 60, "lanjut ke bagian berikutnya di Studio; DB: nilai kedua penilai tersimpan terpisah")
    v.goto(BASE + f"#/kk/polut/{per}?kel=2"); v.wait_for_selector("#app .empty"); cek("bukan penilai tim polut" in teks(v, "#app"), "penilai Studio tim polut tidak dapat membuka formulir Shift 1 tim polut")

    # ---------- 8b. Rekap: penanda, saringan, rata-rata Studio, rincian, CSV
    m = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta"); buka(m, "/rekap")
    m.select_option("select[aria-label='Periode Kemah Kerja']", value=per); ready(m); tenang(m)
    m.select_option("select:has(option:has-text('Tim polut saja'))", "polut")
    cek(rapi(m.locator(".toolbar .muted.small").first.inner_text()) == "25 dari 125 mahasiswa" and m.locator("table.data tbody tr").count() == 25 and m.locator("table.data tbody .badge.polut").count() == 25, "rekap: saringan Tim polut saja menampilkan 25 orang bertanda")
    studio = lambda no, u_: m.locator("table.data tbody tr", has_text=nama(no, u_)).locator("td").nth(9)
    cek(studio(2, 1).inner_text() == "85.00" and "kk-draf" not in studio(2, 1).get_attribute("class") and "80.00" in studio(2, 1).get_attribute("title") and "90.00" in studio(2, 1).get_attribute("title"), "Studio polut kelompok 2 = rata-rata 80 dan 90")
    cek(studio(5, 1).inner_text() == "90.00" and "kk-draf" in studio(5, 1).get_attribute("class") and "dosen kelompok belum menilai" in studio(5, 1).get_attribute("title"), "polut yang belum dinilai dosen kelompoknya: nilai sementara, sebabnya ada di keterangan")
    cek("rata-rata" in teks(m, "#app table.data ~ *, #app .table-wrap ~ p"), "keterangan di bawah tabel menjelaskan nilai Studio tim polut")
    shot(m, "12_rekap_polut")
    isi_dialog = lambda: [rapi(t) for t in m.locator("#dialog tbody tr").all_inner_texts()]
    m.locator("table.data tbody tr", has_text=nama(6, 1)).click(); m.wait_for_selector("#dialog[open] table"); b1 = isi_dialog()[2]
    cek("(Tim Polut)" in b1 and dp[2] in b1 and "Nilai terkirim" in b1 and m.locator("#dialog .badge.polut").count() == 1, f"rincian: Shift 1 dari penilai tim polut ({b1[:110]})")
    m.keyboard.press("Escape"); m.locator("table.data tbody tr", has_text=nama(2, 1)).click(); m.wait_for_selector("#dialog[open] table"); b = isi_dialog()
    cek(len(b) == 8 and "85.00" in b[5] and "Rata-rata dua penilai" in b[5] and b[6].startswith("Dosen kelompok 80.00") and ds[2] in b[6] and b[7].startswith("Penilai tim polut 90.00") and dp2[2] in b[7], f"rincian Studio polut: rata-rata beserta nilai kedua penilainya ({b[5:]})")
    shot(m, "13_rincian_studio", full=False)
    m.keyboard.press("Escape"); m.select_option("select:has(option:has-text('Tim polut saja'))", "2")
    cek(studio(2, 3).inner_text() == "80.00", "anggota lain: nilai Studio tetap dari dosen kelompok")
    m.locator("table.data tbody tr", has_text=nama(2, 3)).click(); m.wait_for_selector("#dialog[open] table"); b = isi_dialog()
    cek(len(b) == 6 and "Tim Polut" not in b[2] and d1[2] in b[2] and ds[2] in b[5], "rincian anggota lain: Shift 1 dan Studio dari dosen kelompoknya"); m.keyboard.press("Escape")
    with m.expect_download() as dl: m.click("button:has-text('Unduh CSV')")
    rows = list(csv.reader(open(dl.value.path(), encoding="utf-8-sig")))
    cek(rows[0][-1] == "Tim Polut" and [x[-1] for x in rows[1:]].count("Ya") == 1 and len(rows) == 6 and next(x for x in rows if x[3] == nama(2, 1))[10] == "85.00", "CSV rekap: nilai Studio rata-rata, kolom Tim Polut di ujung kanan")
    m.click(".tabs button:has-text('Progres')"); m.wait_for_selector("table.kk-progres tbody tr")
    cek(len(kepala_tabel(m)) == 8 and tim(m).count() == 1 and "5 dari 25 orang terkirim" in sel_tim(7, m) and m.locator("button.kk-selbtn").count() == 0, "pemantau: progres penilaian memuat baris Tim Polut, hanya-baca")
    opsi = m.locator("select[aria-label='Periode Kemah Kerja'] option", has_text="2025/2026").get_attribute("value")
    m.select_option("select[aria-label='Periode Kemah Kerja']", value=opsi); ready(m); tenang(m); m.click(".tabs button:has-text('Rekap nilai')")
    with m.expect_download() as dl: m.click("button:has-text('Unduh CSV')")
    rows = list(csv.reader(open(dl.value.path(), encoding="utf-8-sig")))
    cek(rows[0][-1] == "Huruf" and m.locator("option:has-text('Tim polut saja')").count() == 0 and m.locator(".badge.polut").count() == 0 and "polut" not in teks(m, "#app").lower(), "rekap 2025/2026: tanpa penanda, tanpa kolom, dan tanpa keterangan tim polut")

    # ---------- 8c. Mengosongkan penilai Studio tim polut
    sebagai(ADM, "select sipintas.kk_buka_kunci(p.id, 'uji') from sipintas.v_kk_penilaian p where p.periode_id = %s and p.komponen_kode = 'studio' and p.polut and p.dikunci", per)
    buka(a, "/admin"); a.wait_for_selector("table.kk-progres tbody tr"); tenang(a)
    def kosongkan(): dialog_tim(7); a.select_option("#dialog select", ""); a.click("#dialog button:has-text('Simpan')"); a.wait_for_selector("#dialog[open] >> text=60 draf skor")
    kosongkan(); cek("5 mahasiswa" in teks(a, "#dialog") and pen_db()[0] == 25, "mengosongkan penilai Studio yang sudah punya draf: diminta persetujuan, belum ada yang dihapus")
    shot(a, "14_kosongkan_studio", full=False); a.click("#dialog .btn-outline:visible"); a.wait_for_timeout(300); tenang(a); cek(pen_db() == (25, dp2[1]) and skor_db(2, True) == 12, "batal: tidak ada yang berubah")
    a.evaluate("document.getElementById('toastZone').replaceChildren()"); buka(a, "/admin"); a.wait_for_selector("table.kk-progres tbody tr"); tenang(a)
    kosongkan(); a.click("#dialog .btn-danger"); cek("disimpan" in toast(a) and pen_db()[0] == 0 and skor_db(2, False) == 60, "disetujui: penugasan dan draf tim polut di Studio hilang, nilai dosen kelompok utuh"); ready(a); tenang(a)
    cek(sel_tim(7, a) == "—" and "/151" in teks(a, ".stats"), "sel Studio di baris Tim Polut kembali strip")

    # ---------- 9. Monitoring dan presensi
    h = db("select private.kk_hari_ini()")[0][0]; t = lambda n: str(h + dt.timedelta(days=n))
    sebagai(ADM, "select sipintas.kk_atur_jadwal(%s, %s)", per, json.dumps([{"shift": 1, "mulai": t(-1), "selesai": t(3)}, {"shift": 2, "mulai": t(3), "selesai": t(7)}, {"shift": 3, "mulai": t(7), "selesai": t(11)}]))
    kel2 = db("select id::text from sipintas.kk_kelompok where periode_id = %s and no = 2", per)[0][0]
    buka(p, "/monitoring/presensi"); p.click(".kk-ps-kel[data-kelompok='2'] button:has-text('Tandai')"); p.wait_for_timeout(200)
    cek(p.locator(".kk-ps-mhs", has_text=nama(2, 1)).locator(".badge.polut").count() == 1 and p.locator(".kk-ps-kel[data-kelompok='2'] .badge.polut").count() == 1
        and p.locator(".kk-ps-mhs .badge.polut").bounding_box()["width"] < 90, "presensi: tim polut ditandai")
    p.click(".kk-ps-kel[data-kelompok='2'] button:has-text('Hadir semua')"); tenang(p)
    cek(db("select count(*) from sipintas.kk_presensi where periode_id = %s and status = 'H'", per)[0][0] == 5, "penilai tim polut dapat mengisi presensi selama Shift 1")
    buka(p, f"/monitoring/{kel2}")
    cek("Anda bukan dosen pembimbing kelompok ini" in teks(p, "#app") and p.locator(".kk-ps-tabel .badge.polut").count() == 1 and p.locator("button:has-text('Isi progres')").count() == 0, "halaman progres kelompok: penilai tim polut hanya melihat, polut ditandai di daftar anggota")

    # ---------- 10. Ponsel
    w = page_as(br, dp[1], dp[2], w=390, h=844); buka(w, "")
    lebar = lambda: w.evaluate("document.documentElement.scrollWidth")
    cek(lebar() <= 390 and w.locator("article.kk-kartu-polut").is_visible(), f"ponsel: Penilaian Saya tidak melebar ({lebar()} px)"); shot(w, "11_ponsel_kartu")
    w.click(".kk-bagian a:has-text('Kelompok 11–15')"); w.wait_for_selector(".kk-matrix"); ready(w)
    cek(lebar() <= 390 and w.locator(".kk-bagian a").count() == 5, "ponsel: formulir tim polut tidak melebar"); shot(w, "12_ponsel_form", full=False)

    # ---------- 11. Bagian terakhir selesai → kembali ke Penilaian Saya
    sebagai(dp[1], "select sipintas.kk_kirim_polut((select jsonb_agg(jsonb_build_object('penilaian_id', p.id, 'skor', jsonb_build_object(a.mahasiswa_id, (select jsonb_object_agg(b.id, 81) from sipintas.kk_butir b where b.komponen_id = p.komponen_id)))) "
            "from sipintas.v_kk_penilaian p join sipintas.kk_anggota a on a.kelompok_id = p.kelompok_id and a.polut where p.periode_id = %s and p.polut and p.kelompok_no between 11 and 25), true)", per)
    buka(p, f"/polut/{per}")
    cek("Kelompok 1–5" in teks(p, ".page-head h1") and p.locator(".kk-mhs", has_text=nama(1, 3)).count() == 1, "tanpa nomor kelompok: langsung ke bagian yang belum selesai, dengan tim polut yang baru")
    for i in range(12): baris_f(i).locator("input").nth(0).fill("85"); baris_f(i).locator("button:has-text('Samakan')").click()
    p.click("button:has-text('Kirim & kunci nilai')"); p.click("#dialog button:has-text('Ya, kirim nilai')"); toast(p); p.wait_for_selector("article.kk-kartu-polut"); ready(p)
    cek("Semua penilaian Anda sudah terkirim" in teks(p, ".page-head") and all("Nilai terkirim" in x for x in bagian()) and "300/300 skor" in teks(p, "article.kk-kartu-polut"), "semua bagian terkirim: kembali ke Penilaian Saya, kartu selesai")
    br.close()

sisa = [e for e in errors if "favicon" not in e and "ERR_TUNNEL" not in e]
print(f"\n{len(ok)} pemeriksaan lulus. Error konsol: {len(sisa)}")
for e in sisa[:10]: print("  ", e[:300])
assert not sisa, "ada error konsol"
