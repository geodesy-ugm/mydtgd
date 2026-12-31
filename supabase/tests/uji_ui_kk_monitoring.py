"""Uji UI SIPINTAS v2 — Kemah Kerja: Monitoring Progress & presensi (Chrome headless, emulator PostgREST lokal).
Jalankan setelah tests/db_semua.sh (DB "t" bersih) + tests/siapkan_web_uji.sh /home/claude/web,
emulator: python3 tests/pgrest_mini.py /home/claude/web 8787. Data uji dibuat sendiri (periode 2026/2027, 6 kelompok,
nama rekaan); hari ini = hari ke-6 (hari ke-2 Shift 2). Dosen: d1 Shift 1 kel 1–3, d2 Shift 1 kel 4–6,
d3 Shift 2 kel 1–3, d4 Shift 2 kel 4–6, d5 Shift 3 semua, d6 tanpa tugas.
Bagian 2–2b memakai jadwal dengan hari pergantian (hari ini = hari terakhir Shift 1 = hari pertama Shift 2).
"""
import base64, csv, datetime as dt, io, json, os, re, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_kkmon/"; os.makedirs(OUT, exist_ok=True)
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


# ---------------------------------------------------------------- data uji
hari = db("select private.kk_hari_ini()")[0][0]
H = lambda n: hari + dt.timedelta(days=n)          # H(0) = hari ini = hari ke-6; Shift 1: H(-5)..H(-2), Shift 2: H(-1)..H(2), Shift 3: H(3)..H(6)
BLN = "Jan Feb Mar Apr Mei Jun Jul Agu Sep Okt Nov Des".split(); HR = "Sen Sel Rab Kam Jum Sab Min".split()
pendek = lambda d: f"{d.day} {BLN[d.month - 1]}"; panjang = lambda d: f"{HR[d.weekday()]}, {pendek(d)}"
ADM = "sigitm@ugm.ac.id"
per = sebagai(ADM, "select sipintas.kk_buat_periode('2026/2027', 'Kemah Kerja 2026/2027')")[0][0]
kel = {}
for no in range(1, 7):
    kel[no] = db("insert into sipintas.kk_kelompok(periode_id, no, lokasi) values (%s, %s, %s) returning id::text", per, no, chr(64 + no) if no < 4 else None)[0][0]
    for u in range(5 if no != 6 else 4):
        n = no * 10 + u
        o = db("insert into core.orang(nama) values (%s) returning id::text", f"Mhs {no}{'ABCDE'[u]}")[0][0]
        db("insert into core.mahasiswa(orang_id, nim, angkatan, jenjang) values (%s, %s, 2024, 'S1')", o, f"24/9997{n}/TK/997{n}")
        db("insert into sipintas.kk_anggota(kelompok_id, mahasiswa_id, periode_id, urutan) values (%s, %s, %s, %s)", kel[no], o, per, u + 1)
ds = db("""select o.email, d.kode_dosen, o.id::text from core.dosen d join core.orang o on o.id = d.orang_id where d.status in ('Aktif', '') and o.aktif and d.kode_dosen is not null
           and not exists (select 1 from core.akses a where a.orang_id = d.orang_id) order by o.email limit 6""")
d1, d2, d3, d4, d5, d6 = [x[0] for x in ds]
kode = {x[0]: x[1] for x in ds}; oid = {x[0]: x[2] for x in ds}
for s, peta in ((1, {d1: (1, 2, 3), d2: (4, 5, 6)}), (2, {d3: (1, 2, 3), d4: (4, 5, 6)}), (3, {d5: (1, 2, 3, 4, 5, 6)})):
    for e, nos in peta.items():
        for no in nos:
            db("insert into sipintas.kk_penilaian(kelompok_id, komponen_id, penilai_id) select %s, id, %s from sipintas.kk_komponen where periode_id = %s and kode = %s", kel[no], oid[e], per, f"shift{s}")
kotak = lambda x, y: {"type": "Polygon", "coordinates": [[[x, y], [x + .0015, y], [x + .0015, y + .0015], [x, y + .0015], [x, y]]]}
sebagai(ADM, "select sipintas.kk_simpan_lokasi_set('Uji', %s, 'uji.geojson', 'EPSG:4326', %s)",
        json.dumps([{"fid": i, "kode": "ABCD"[i], "luas": 28900, "geom": kotak(110.300 + .002 * i, -7.8)} for i in range(4)]), per)
menu = lambda p: p.locator("#subNav a").all_inner_texts()
kartu = lambda p, k: p.locator(f"[data-kerja='{k}']")
tombol = lambda p, k: kartu(p, k).locator(".card-head button").all_inner_texts()
riwayat = lambda p, k: [rapi(x) for x in kartu(p, k).locator(".kk-riwayat tbody tr").all_inner_texts()]
pres = lambda no, t=hari: dict(db("select o.nama, p.status from sipintas.kk_presensi p join core.orang o on o.id = p.mahasiswa_id join sipintas.kk_anggota x on x.mahasiswa_id = p.mahasiswa_id where x.kelompok_id = %s and p.tanggal = %s", kel[no], t))
baris = lambda p, no: p.locator(f".kk-ps-kel[data-kelompok='{no}']")
jadwal_db = lambda: [(x - hari).days for r in db("select mulai, selesai from sipintas.kk_jadwal where periode_id = %s order by shift", per) for x in r]


def isi(p, k, **nilai):
    """Isi kotak formulir menurut label."""
    for label, v in nilai.items(): kartu(p, k).get_by_label(label.replace("_", " "), exact=True).fill(str(v))


with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Jadwal belum diatur
    c = page_as(br, d3); buka(c, "")
    cek(menu(c) == ["Penilaian Saya", "Peta Lokasi", "Monitoring Progress"], "submenu dosen: Penilaian Saya, Peta Lokasi, Monitoring Progress")
    c.click("#subNav a:has-text('Monitoring Progress')"); ready(c)
    cek("Jadwal shift belum diatur" in teks(c, "#app") and "Hubungi admin" in teks(c, "#app") and c.locator("button:has-text('Atur jadwal')").count() == 0, "jadwal belum diatur: dosen diberi tahu, tanpa tombol mengatur")
    cek(c.locator("table.kk-mon tbody tr").count() == 3 and "Kelompok saya (3)" in teks(c, ".toolbar"), "kelompok tetap terdaftar; bawaan dosen = kelompok bimbingannya")
    buka(c, f"/monitoring/{kel[1]}")
    cek(sum(len(tombol(c, k)) for k in ("kerangka", "detil", "plot", "uji")) == 0, "tanpa jadwal: tidak ada tombol isi progres")
    buka(c, "/monitoring/presensi")
    cek("Jadwal shift belum diatur" in teks(c, "#app") and c.locator(".kk-ps-kel").count() == 0, "tanpa jadwal: presensi belum tampil")

    # ---------- 2. Admin mengatur jadwal
    a = page_as(br, ADM, "Sigit M"); buka(a, "/admin")
    cek("Jadwal shift Belum diatur" in teks(a, ".kk-periode"), "admin: jadwal shift terlihat belum diatur")
    tgl, ket = a.locator("#dialog input[type=date]"), a.locator("#dialog .kk-pergantian")
    nilai = lambda: [(dt.date.fromisoformat(tgl.nth(i).input_value()) - hari).days for i in range(6)]
    def dialog_jadwal(*n):
        """Buka dialog jadwal; n = keenam tanggal (selisih dari hari ini) yang diketik satu per satu."""
        a.click("button:has-text('Atur jadwal shift')"); a.wait_for_selector("#dialog[open]")
        for i, x in enumerate(n): tgl.nth(i).fill(str(H(x)))
    dialog_jadwal(-7)
    cek(nilai() == [-7, -3, -3, 1, 1, 5], f"mengisi mulai Shift 1 melengkapi sisanya; tiap shift mulai pada hari terakhir shift sebelumnya ({nilai()})")
    tgl.nth(0).fill(str(H(-4)))
    cek(nilai() == [-4, 0, 0, 4, 4, 8], "mengganti mulai Shift 1 menggeser semuanya")
    cek(rapi(ket.inner_text()) == f"{pendek(H(0))} (Shift 1 dan 2), {pendek(H(4))} (Shift 2 dan 3). Pada hari itu dosen kedua shift dapat mengisi.", f"dialog menyebutkan hari pergantian ({rapi(ket.inner_text())})")
    tgl.nth(2).fill(str(H(-4))); a.click("#dialog button:has-text('Simpan jadwal')"); a.wait_for_timeout(300)
    cek("Shift 2 harus dimulai setelah Shift 1 dimulai" in ket.inner_text() and "bad" in ket.get_attribute("class") and a.locator("#dialog[open]").count() == 1 and nilai() == [-4, 0, -4, 4, 4, 8] and galat(400, 0) and not jadwal_db(),
        "urutan salah: dijelaskan di dialog, dialog tetap terbuka, isian tidak hilang")
    tgl.nth(2).fill(str(H(0))); toast(a); shot(a, "01_jadwal", False)
    a.click("#dialog button:has-text('Simpan jadwal')")
    cek("Jadwal shift tersimpan" in toast(a) and jadwal_db() == [-4, 0, 0, 4, 4, 8], "jadwal dengan hari pergantian tersimpan"); ready(a)
    cek("Shift 2: " in teks(a, ".kk-periode") and "Belum diatur" not in teks(a, ".kk-periode"), "ringkasan periode memuat jadwal ketiga shift")

    a.route("**/kk_jadwal?*", lambda r: r.fulfill(status=404, content_type="application/json", body='{"message":"uji"}')); buka(a, "/admin")
    cek("Jadwal shift Tidak dapat dibaca" in teks(a, ".kk-periode") and a.locator("table.kk-progres tbody tr").count() == 6 and galat(404), "jadwal gagal dibaca: halaman Admin tetap tampil"); a.unroute("**/kk_jadwal?*")

    # ---------- 2b. Hari pergantian: hari ini milik Shift 1 dan Shift 2
    s1, s2, s3 = (page_as(br, x) for x in (d1, d3, d5))   # dosen Shift 1, 2, 3 kelompok 1; halaman sendiri agar pilihan tab tidak terbawa
    semua_tombol = lambda p: tuple(tombol(p, k) for k in ("kerangka", "detil", "plot", "uji"))
    buka(s2, "/monitoring")
    cek("Hari ke-5 dari 13, Shift 1 dan 2." in teks(s2, ".page-head") and [x.split("\n")[0] for x in s2.locator(".kk-shift.kini").all_inner_texts()] == ["Shift 1", "Shift 2"], "hari pergantian: hari ke-5 dari 13 (tiap tanggal dihitung sekali), kedua shift berjalan")
    buka(s1, f"/monitoring/{kel[1]}"); buka(s2, f"/monitoring/{kel[1]}"); buka(s3, f"/monitoring/{kel[1]}")
    cek(semua_tombol(s1) == (["+ Update hari ini"], [], [], []) and semua_tombol(s2) == (["+ Update hari ini"], ["+ Update hari ini"], [], []) and semua_tombol(s3) == ([], [], [], []),
        "hari pergantian: dosen Shift 1 mengisi kerangka, dosen Shift 2 kerangka dan detil, dosen Shift 3 belum")
    kartu(s1, "kerangka").locator(".card-head button").click()
    opsi = kartu(s1, "kerangka").locator(".kk-form-tgl option").all_inner_texts()
    cek(opsi == [f"{panjang(H(n))} · Shift 1" for n in range(-4, 0)] + [f"{panjang(H(0))} · Shift 1 dan 2 (hari ini)"], f"pilihan tanggal dosen Shift 1 sampai hari pergantian ({opsi[-1]})")
    kartu(s1, "kerangka").locator(".kk-form-isi input").first.fill("9"); s1.click("[data-kerja='kerangka'] button[type=submit]")
    cek("tersimpan" in toast(s1), "dosen Shift 1 menyimpan kerangka pada hari pergantian")
    kartu(s2, "detil").locator(".card-head button").click()
    opsi = kartu(s2, "detil").locator(".kk-form-tgl option").all_inner_texts()
    cek(opsi == [f"{panjang(H(0))} · Shift 1 dan 2 (hari ini)"], f"dosen Shift 2: hanya hari pergantian, tanggal Shift 1 sebelumnya tidak ({opsi})")
    isi(s2, "detil", Jumlah_titik_detil_sampai_tanggal_ini="60"); s2.click("[data-kerja='detil'] button[type=submit]")
    cek("tersimpan" in toast(s2) and tombol(s2, "kerangka") == ["Ubah catatan hari ini"], "dosen Shift 2 menyimpan detil dan dapat melanjutkan kerangka hari itu")
    buka(s1, "/monitoring/presensi")
    cek(s1.locator(".kk-hari-shift > span").all_inner_texts() == ["Shift 1", "Shift 1 & 2", "Shift 2", "Shift 2 & 3", "Shift 3"] and s1.locator(".kk-hari button b").all_inner_texts() == [pendek(H(n)) for n in range(-4, 9)],
        "presensi: 13 tanggal, hari pergantian tampil sekali dengan kedua shiftnya")
    cek("Shift 1 dan 2, hari ke-5 (hari ini)" in teks(s1, ".kk-ps-bar"), "presensi hari pergantian terbuka lebih dulu (hari ini)")
    baris(s1, 4).get_by_role("button", name="Tandai hadir 5 mahasiswa kelompok 4").click(); tenang(s1)
    buka(s2, "/monitoring/presensi"); baris(s2, 4).get_by_role("button", name="Tandai kelompok 4").click()
    baris(s2, 4).get_by_role("group", name="Presensi Mhs 4B").get_by_role("button", name="Terlambat").click(); tenang(s2)
    cek(pres(4) == {"Mhs 4A": "H", "Mhs 4B": "T", "Mhs 4C": "H", "Mhs 4D": "H", "Mhs 4E": "H"}, "satu presensi per tanggal: diisi dosen Shift 1, lalu ditandai dosen Shift 2")
    buka(s3, "/monitoring/presensi")
    cek("Presensi tanggal ini diisi dosen pembimbing Shift 1 dan 2 atau admin Kemah Kerja" in teks(s3, "#app .notice") and s3.locator("button:has-text('Hadir')").count() == 0, "dosen Shift 3 hanya melihat presensi hari pergantian Shift 1–2")
    buka(s1, "/monitoring/presensi"); shot(s1, "06_presensi_pergantian"); s1.click(".kk-ps-tab button:has-text('Rekap')"); s1.wait_for_selector(".kk-ps-tabel")
    grup = s1.locator(".kk-ps-tabel .kk-ps-shift").evaluate_all("els => els.map((e) => [e.innerText.toUpperCase(), e.colSpan, e.title])")
    cek(grup == [["SHIFT 1", 4, "Shift 1"], ["1 & 2", 1, "Shift 1 dan 2"], ["SHIFT 2", 3, "Shift 2"], ["2 & 3", 1, "Shift 2 dan 3"], ["SHIFT 3", 4, "Shift 3"]] and s1.locator(".kk-ps-tabel .kk-ps-tgl").count() == 13, f"rekap: satu kolom per tanggal, hari pergantian berkepala sendiri ({grup})")
    cek(s1.locator(".kk-ps-tabel tbody tr", has_text="Mhs 4B").locator(".kk-ps-n").all_inner_texts() == ["", "1", "", "", ""], "rekap: hari pergantian dihitung satu kali")
    shot(s1, "07_rekap_pergantian")
    with s1.expect_download() as dl: s1.click("button:has-text('Unduh CSV')")
    kepala_csv = next(csv.reader(io.StringIO(open(dl.value.path(), encoding="utf-8-sig").read())))
    cek(kepala_csv[4:17] == [f"Shift {x} {H(n)}" for n, x in zip(range(-4, 9), ["1"] * 4 + ["1/2"] + ["2"] * 3 + ["2/3"] + ["3"] * 4)], f"CSV presensi: tiap tanggal satu kolom ({kepala_csv[8]})")
    for lebar in (390, 360):
        m = page_as(br, d1, w=lebar, h=800); buka(m, "/monitoring/presensi"); shot(m, f"08_hp_presensi_pergantian_{lebar}")
        lajur = m.locator(".kk-hari button").evaluate_all("els => [...new Set(els.map((e) => Math.round(e.getBoundingClientRect().top)))].length")
        cek(m.evaluate("document.documentElement.scrollWidth") <= lebar and lajur == 3, f"ponsel {lebar} px: 13 tanggal muat dalam 3 baris, halaman tidak melebar ({lajur} baris)")
    for x in (s1, s2, s3): x.context.close()
    for t in ("kk_presensi", "kk_kerangka", "kk_detil"): db(f"delete from sipintas.{t}")

    # jadwal tanpa hari pergantian, dipakai bagian selanjutnya
    buka(a, "/admin"); dialog_jadwal(-5, -2, -1, 2, 3, 6)
    cek(rapi(ket.inner_text()) == "Tidak ada", "shift yang tidak beririsan: tidak ada hari pergantian")
    a.click("#dialog button:has-text('Simpan jadwal')")
    cek("Jadwal shift tersimpan" in toast(a) and jadwal_db() == [-5, -2, -1, 2, 3, 6], "jadwal tanpa hari pergantian tetap dapat dipakai"); ready(a)

    # ---------- 3. Dosen Shift 2 mengisi detil kelompok bimbingannya
    buka(c, "/monitoring")
    cek("Hari ke-6 dari 12, Shift 2." in teks(c, ".page-head") and c.locator(".kk-shift.kini").inner_text().startswith("Shift 2"), "ringkasan: hari ke-6 dari 12, Shift 2 ditandai berjalan")
    cek(c.locator(".kk-mon-sel.saya").all_inner_texts()[0].startswith(kode[d3]) and c.locator(".kk-mon-sel.saya").count() == 3, "kode dosen tiap shift; milik saya disorot")
    c.click(".toolbar button:has-text('Semua (6)')")
    cek(c.locator("table.kk-mon tbody tr").count() == 6, "beralih ke semua kelompok")
    c.fill(".toolbar input[type=search]", kode[d4])
    cek([rapi(x).split(" ")[1] for x in c.locator(".kk-mon-kel").all_inner_texts()] == ["4", "5", "6"], "pencarian menurut kode dosen")
    c.fill(".toolbar input[type=search]", ""); c.click(".toolbar button:has-text('Kelompok saya')")
    c.click("table.kk-mon tbody tr:first-child td:nth-child(3)"); c.wait_for_selector(".kk-mon-daftar .card-head"); c.wait_for_timeout(200)
    cek(c.evaluate("location.hash") == f"#/kk/monitoring/{kel[1]}" and "Kelompok 1 · Lokasi A" in teks(c, ".page-head"), "klik baris → halaman kelompok")
    cek("Anda membimbing kelompok ini di Shift 2" in teks(c, "#app .notice"), "keterangan hak isi: Shift 2 beserta tanggalnya")
    cek((tombol(c, "kerangka"), tombol(c, "detil"), tombol(c, "plot"), tombol(c, "uji")) == (["+ Update hari ini"], ["+ Update hari ini"], [], [])
        and kartu(c, "detil").locator(".card-head button").get_attribute("class").count("btn-primary") == 1, "dosen Shift 2: boleh detil dan melanjutkan kerangka; plotting & uji peta hanya dilihat")
    kartu(c, "detil").locator(".card-head button").click()
    opsi = kartu(c, "detil").locator(".kk-form-tgl option").all_inner_texts()
    cek(opsi == [f"{panjang(H(-1))} · Shift 2", f"{panjang(H(0))} · Shift 2 (hari ini)"], f"pilihan tanggal hanya hari Shift 2 yang sudah berlangsung ({opsi})")
    kartu(c, "detil").locator(".kk-form-tgl select").select_option(str(H(-1)))
    isi(c, "detil", Jumlah_titik_detil_sampai_tanggal_ini="176", Titik_poligon_yang_sudah_dipakai="2")
    c.click("[data-kerja='detil'] button[type=submit]")
    cek("Progres detil Kelompok 1 tersimpan" in toast(c), "detil hari pertama tersimpan"); c.wait_for_timeout(300)
    kartu(c, "detil").locator(".card-head button").click()
    f = kartu(c, "detil").locator(".kk-form")
    cek(f.locator(".kk-form-isi input").nth(0).input_value() == "176" and f"Angka awal disalin dari {panjang(H(-1))}" in rapi(f.inner_text()), "hari berikutnya: angka awal disalin dari catatan sebelumnya")
    isi(c, "detil", Jumlah_titik_detil_sampai_tanggal_ini="150")
    cek("Lebih kecil dari catatan" in f.inner_text() and "bukan tambahan hari itu" in f.inner_text(), "angka kumulatif yang turun diberi peringatan")
    isi(c, "detil", Jumlah_titik_detil_sampai_tanggal_ini="1.080", Perkiraan_selesai="120")
    cek("+904 sejak" in f.inner_text(), "tambahan sejak catatan sebelumnya dihitung; titik ribuan diterima")
    c.click("[data-kerja='detil'] button[type=submit]")
    cek("Periksa kotak" in toast(c) and f.locator("input.invalid").count() == 1, "persen di atas 100 ditandai merah dan tidak dikirim")
    isi(c, "detil", Jumlah_titik_detil_sampai_tanggal_ini="420", Perkiraan_selesai="35,5", Titik_poligon_yang_sudah_dipakai="3"); kartu(c, "detil").get_by_label("Catatan (opsional)").fill("sisi timur\nbelum")
    c.click("[data-kerja='detil'] button[type=submit]"); toast(c); c.wait_for_timeout(300)
    cek(riwayat(c, "detil") == [f"{panjang(H(-1))} 176 — 2 {kode[d3]} Ubah Hapus", f"{panjang(H(0))} sisi timur belum 420 +244 36% 3 {kode[d3]} Ubah Hapus"], f"riwayat detil per tanggal: {riwayat(c, 'detil')}")
    cek(tombol(c, "detil") == ["Ubah catatan hari ini"] and float(db("select persen from sipintas.kk_detil where kelompok_id = %s and tanggal = %s", kel[1], hari)[0][0]) == 35.5,
        "koma desimal tersimpan benar (35,5); tombol menjadi Ubah catatan hari ini")
    shot(c, "02_detil")

    # ---------- 4. Kerangka: hitungan langsung, sama dengan server
    kartu(c, "kerangka").locator(".card-head button").click(); f = kartu(c, "kerangka").locator(".kk-form")
    c.click("[data-kerja='kerangka'] button[type=submit]")
    cek("Isi jumlah titik poligon" in toast(c), "kerangka: jumlah titik poligon wajib")
    kotakF = f.locator(".kk-form-isi input")   # urutan: poligon, cabang, KKH pol/cab, fs, toleransi, fl, KKV pol/cab, pergi, pulang, 12 mm akar D
    kotakF.nth(0).fill("9"); kotakF.nth(1).fill("3")
    cek("10″√9 = 30″" in f.inner_text(), "saran toleransi sudut 10″√n")
    for i, v in ((2, "10"), (3, "2"), (4, "26.25"), (5, "30"), (6, "49.326"), (7, "9"), (8, "0"), (9, "10"), (10, "8"), (11, "10,1")): kotakF.nth(i).fill(v)
    cek("Melebihi jumlah titik poligon (9)" in f.inner_text(), "titik terukur melebihi jumlah titik: ditandai di kotaknya")
    kotakF.nth(2).fill("9"); sama = "bertanda sama" in f.inner_text(); f.locator("button[aria-label='Ganti tanda plus/minus ∆h pulang']").click()
    cek(sama and "bertanda sama" not in f.inner_text(), "∆h pergi dan pulang bertanda sama sehingga selisihnya melebihi toleransi: diperingatkan sampai tandanya dibetulkan")
    hitungan = lambda: [rapi(x) for x in f.locator(".kk-hitung").all_inner_texts()]
    hit = hitungan()
    cek(hit == ["Pengukuran bobot 50% 83%", "Sudut (|fs| < toleransi) bobot 25% Memenuhi", "Linier (fl > 10.000) bobot 25% Memenuhi", "Progres KKH 92%",
                "Pengukuran bobot 50% 50%", "Selisih = ∆h pergi + ∆h pulang 2 mm", "∆h (|selisih| ≤ 12 mm √D) bobot 50% Memenuhi", "Progres KKV 75%"], f"hitungan langsung (kelompok 1 KK 2025): {hit}")
    # KKV: selisih pergi + pulang (bukan reratanya) tidak boleh lebih dari 12 mm √D (dikoreksi 31 Des 2026)
    kkv = lambda: [x for x in hitungan() if x.startswith(("Selisih", "∆h ("))]; aturan = "∆h (|selisih| ≤ 12 mm √D) bobot 50% "; hasilK = []
    for pergi, pulang, tol in (("1234", "-1236", "10"), ("1250", "-1238", "10"), ("1234", "1236", "10"), ("3", "5", "8"), ("3,1", "5", "8,1"), ("3,2", "5", "8,1"), ("1234", "", "10"), ("1234", "-1236", "")):
        kotakF.nth(9).fill(pergi); kotakF.nth(10).fill(pulang); kotakF.nth(11).fill(tol); x = kkv(); hasilK.append((x[0].replace("Selisih = ∆h pergi + ∆h pulang ", ""), x[1].replace(aturan, ""), "bertanda sama" in f.inner_text()))
    cek(hasilK == [("-2 mm", "Memenuhi", False), ("12 mm", "Tidak memenuhi", False), ("2.470 mm", "Tidak memenuhi", True), ("8 mm", "Memenuhi", False), ("8,1 mm", "Memenuhi", False), ("8,2 mm", "Tidak memenuhi", True),
                   ("—", "Belum dihitung", False), ("-2 mm", "Belum dihitung", False)], f"KKV memakai selisih pergi + pulang, tepat di batas masih memenuhi, tanda sama hanya diperingatkan bila tidak memenuhi: {hasilK}")
    kotakF.nth(9).fill("1,234"); meter = rapi(f.inner_text()); kotakF.nth(9).fill("1234"); mm = rapi(f.inner_text())
    cek("1,234 m ditulis 1234" in meter and "ditulis 1234" not in mm and "D dalam km" in mm, "isian ∆h yang tampak dalam meter diingatkan memakai mm; toleransi diberi keterangan D dalam km")
    for i, v in ((9, "10"), (10, "-8"), (11, "10,1")): kotakF.nth(i).fill(v)
    kotakF.nth(4).fill("-31")
    cek("Sudut (|fs| < toleransi) bobot 25% Tidak memenuhi" in hitungan() and "Progres KKH 67%" in hitungan(), "fs −31″ dengan toleransi 30″: Tidak memenuhi (nilai mutlak), dan progres KKH turun ke 67%")
    # persen 100% hanya bila semua titik terukur DAN hitungannya memenuhi (Pak RMY, 30 Des 2026)
    for i, v in ((3, "3"), (4, ""), (5, ""), (6, ""), (8, "3"), (9, ""), (10, ""), (11, "")): kotakF.nth(i).fill(v)
    cek([x for x in hitungan() if x.startswith(("Progres", "Pengukuran"))] == ["Pengukuran bobot 50% 100%", "Progres KKH 50%", "Pengukuran bobot 50% 100%", "Progres KKV 50%"], f"semua titik terukur, belum ada hitungan: KKH dan KKV 50%, bukan 100% ({hitungan()})")
    kotakF.nth(4).fill("26,25"); kotakF.nth(5).fill("30")
    cek("Progres KKH 75%" in hitungan() and "Linier (fl > 10.000) bobot 25% Belum dihitung" in hitungan(), "sudut memenuhi, linier belum dihitung: KKH 75%")
    for i, v in ((6, "49.326"), (9, "10"), (10, "-8"), (11, "10,1")): kotakF.nth(i).fill(v)
    cek("Progres KKH 100%" in hitungan() and "Progres KKV 100%" in hitungan(), "semua titik terukur dan semua hitungan memenuhi: 100%")
    for i, v in ((2, "9"), (3, "2"), (8, "0")): kotakF.nth(i).fill(v)
    cek(hitungan() == hit, "isian dikembalikan: hitungannya sama lagi"); shot(c, "03_form_kerangka")
    lewat = []
    for lebar in (390, 360, 320):
        c.set_viewport_size({"width": lebar, "height": 844}); c.wait_for_timeout(150)
        lewat += f.evaluate("""(f, w) => [...f.querySelectorAll('.kk-grup')].flatMap((g) => [...g.querySelectorAll('*')].filter((e) => e.getBoundingClientRect().right > g.getBoundingClientRect().right).map((e) => w + ': ' + e.className))""", lebar)
        if c.evaluate("document.documentElement.scrollWidth") > lebar: lewat.append(f"{lebar}: halaman melebar")
    c.set_viewport_size({"width": 1280, "height": 900})
    cek(not lewat, f"ponsel 390, 360, dan 320 px: isi formulir kerangka tidak melewati bingkainya {lewat[:4]}")
    c.click("[data-kerja='kerangka'] button[type=submit]"); toast(c); c.wait_for_timeout(300)
    t = teks(c, "[data-kerja='kerangka']")
    cek(all(x in t for x in ("Titik poligon 9/9 · cabang 2/3", "26,25″ / 30″", "1 : 49.326", "10 mm dan -8 mm", "Selisih pergi + pulang, maksimal 12 mm √D", "2 mm / 10,1 mm")) and "rerata" not in t.lower() and kartu(c, "kerangka").locator(".kk-hasil .badge.ok").count() == 3, "ringkasan kerangka setelah disimpan")
    r = db("select persen_kkh, persen_kkv, dh_selisih, fl from sipintas.kk_kerangka where kelompok_id = %s", kel[1])[0]
    cek([float(x) for x in r] == [91.67, 75.0, 2.0, 49326.0], "nilai di database sama dengan pratinjau formulir")
    cek([rapi(x) for x in kartu(c, "kerangka").locator(".kk-blok .split").all_inner_texts()] == ["Horizontal (KKH) 92%", "Vertikal (KKV) 75%"]
        and "KKH: 50% titik terukur, 25% sudut, 25% linier. KKV: 50% titik terukur, 50% ∆h." in t, "halaman kelompok: persen KKH dan KKV memuat hitungannya, dengan keterangan bobot")

    # ---------- 5. Ubah, hapus, perubahan belum disimpan
    kartu(c, "detil").locator("button[aria-label^='Ubah catatan']").first.click()
    cek(kartu(c, "detil").locator(".kk-form-tgl select").input_value() == str(H(-1)) and "Menyimpan akan mengganti catatan" in teks(c, "[data-kerja='detil']"), "Ubah membuka catatan tanggal itu")
    isi(c, "detil", Jumlah_titik_detil_sampai_tanggal_ini="180")
    c.click("#subNav a:has-text('Peta Lokasi')"); c.wait_for_selector("#dialog.dlg-alert[open]")
    cek("belum disimpan" in teks(c, "#dialog").lower(), "pindah halaman dengan isian belum disimpan → konfirmasi")
    c.locator("#dialog button").filter(has_text=re.compile("Tetap|Kembali|Batal|Lanjut mengisi", re.I)).first.click(); c.wait_for_timeout(300)
    cek(c.evaluate("location.hash").startswith("#/kk/monitoring/") and kartu(c, "detil").locator(".kk-form-isi input").nth(0).input_value() == "180", "tetap di halaman, isian tidak hilang")
    c.click("#subNav a:has-text('Peta Lokasi')"); c.wait_for_selector("#dialog.dlg-alert[open]"); c.click("#dialog button:has-text('Tinggalkan halaman')")
    c.wait_for_selector(".page-head h1:has-text('Peta Lokasi')"); c.click("#subNav a:has-text('Monitoring Progress')"); c.wait_for_selector("table.kk-mon")
    cek(c.locator("#dialog[open]").count() == 0, "ditinggalkan: pindah halaman, konfirmasi tidak muncul lagi")
    buka(c, f"/monitoring/{kel[1]}"); cek(riwayat(c, "detil")[0].startswith(f"{panjang(H(-1))} 176 "), "isian yang ditinggalkan tidak tersimpan")
    kartu(c, "detil").locator("button[aria-label^='Hapus catatan']").first.click(); c.wait_for_selector("#dialog[open]")
    c.click("#dialog button:has-text('Hapus')")
    cek("Catatan dihapus" in toast(c), "hapus catatan dengan konfirmasi"); c.wait_for_timeout(300)
    cek(len(riwayat(c, "detil")) == 1, "catatan yang dihapus hilang dari riwayat")
    buka(c, f"/monitoring/{kel[4]}")
    cek("Anda bukan dosen pembimbing kelompok ini" in teks(c, "#app .notice") and c.locator(".kk-mon-kartu .card-head button, .kk-aksi").count() == 0, "kelompok yang tidak dibimbing: hanya dapat dilihat")

    # ---------- 6. Dosen Shift 1 & dosen tanpa tugas
    b = page_as(br, d1); buka(b, f"/monitoring/{kel[1]}")
    cek((tombol(b, "kerangka"), tombol(b, "detil"), tombol(b, "plot"), tombol(b, "uji")) == (["+ Isi progres"], [], [], []), "dosen Shift 1 saat Shift 2 berjalan: hanya kerangka, untuk tanggal Shift 1")
    kartu(b, "kerangka").locator(".card-head button").click()
    cek(kartu(b, "kerangka").locator(".kk-form-tgl option").count() == 4 and kartu(b, "kerangka").locator(".kk-form-tgl select").input_value() == str(H(-2)), "pilihannya empat tanggal Shift 1; bawaan tanggal terakhir")
    cek(b.locator(".kk-aksi").count() == 0, "catatan tanggal Shift 2 tidak bisa diubah dosen Shift 1")
    e5 = page_as(br, d5); buka(e5, f"/monitoring/{kel[1]}")
    cek("Progres dapat diisi mulai tanggal itu" in teks(e5, "#app .notice") and e5.locator(".kk-mon-kartu .card-head button").count() == 0, "dosen Shift 3 sebelum shiftnya mulai: belum bisa mengisi")
    g = page_as(br, d6); buka(g, "/monitoring")
    cek(g.locator("table.kk-mon tbody tr").count() == 6 and g.locator(".toolbar .eks-seg").count() == 0, "dosen tanpa tugas KK melihat semua kelompok")
    sel1 = [rapi(x) for x in g.locator("table.kk-mon tbody tr").first.locator("td").all_inner_texts()]
    cek(sel1 == ["Kel 1 Lokasi A", f"{kode[d1]} 83% KKH 92% · KKV 75% Sudut Linier ∆h", f"{kode[d3]} 36% 420 titik · 3/9 poligon", f"{kode[d5]} —", panjang(hari)], f"isi baris ringkasan: {sel1}")
    cek("KKH dan KKV: 50% dari titik terukur, 50% dari hitungan yang memenuhi toleransi" in teks(g, "#app"), "ringkasan: keterangan arti persen KKH dan KKV")

    # ---------- 7. Admin: semua kelompok dan tanggal; plotting dan uji peta
    buka(a, f"/monitoring/{kel[2]}")
    cek(all(len(tombol(a, k)) == 1 for k in ("kerangka", "detil", "plot", "uji")) and a.locator(".mode-admin").count() == 1, "admin KK: semua pekerjaan dapat diisi")
    kartu(a, "plot").locator(".card-head button").click()
    cek(kartu(a, "plot").locator(".kk-form-tgl option").count() == 12 and "Jumlah titik detil belum dicatat" in teks(a, "[data-kerja='plot']"), "admin dapat memilih ke-12 tanggal; plotting tanpa detil diberi keterangan")
    a.click("[data-kerja='plot'] button:has-text('Batal')")
    sebagai(ADM, "select sipintas.kk_simpan_progres(%s, 'detil', %s, %s)", kel[2], H(0), json.dumps({"titik": 1080, "persen": 100}))
    buka(a, f"/monitoring/{kel[2]}")
    kartu(a, "plot").locator(".card-head button").click(); isi(a, "plot", Jumlah_titik_terplot_sampai_tanggal_ini="1100")
    cek("Melebihi jumlah titik detil (1.080)" in teks(a, "[data-kerja='plot']"), "titik terplot melebihi detil: diperingatkan")
    isi(a, "plot", Jumlah_titik_terplot_sampai_tanggal_ini="300")
    cek(teks(a, "[data-kerja='plot'] .kk-hitung") == "Dari 1.080 titik detil 28%", "persen plotting = titik terplot / titik detil")
    a.click("[data-kerja='plot'] button[type=submit]"); toast(a); a.wait_for_timeout(300)
    cek(riwayat(a, "plot")[0].startswith(f"{panjang(hari)} 300 28%"), f"riwayat plotting ({riwayat(a, 'plot')})")
    kartu(a, "uji").locator(".card-head button").click(); f = kartu(a, "uji").locator(".kk-form")
    f.locator(".kk-form-tgl select").select_option(str(H(6))); f.get_by_label("Kelompok penguji").select_option(label="Kelompok 5")
    p1, p2 = f.locator("fieldset").nth(0), f.locator("fieldset").nth(1)
    p1.get_by_label("Titik uji").fill("20"); p1.get_by_label("Memenuhi").fill("21")
    cek("Melebihi jumlah titik uji" in p1.inner_text(), "uji peta: memenuhi melebihi titik uji ditandai")
    p1.get_by_label("Memenuhi").fill("16"); p1.get_by_label("Ketelitian").select_option("1")
    p2.get_by_label("Garis kontur").fill("10"); p2.get_by_label("Titik uji").fill("20"); p2.get_by_label("Memenuhi").fill("10"); p2.get_by_label("Ketelitian").select_option("1")
    f.locator("fieldset").nth(2).locator("textarea").fill("belum ada label kontur <b>x</b>")
    cek("80%" in p1.inner_text() and "50%" in p2.inner_text(), "persen memenuhi dihitung otomatis")
    a.click("[data-kerja='uji'] button[type=submit]"); toast(a); a.wait_for_timeout(300)
    t = teks(a, "[data-kerja='uji']")
    cek(all(x in t for x in ("diuji Kelompok 5", "16 dari 20 titik memenuhi · Kelas 1", "10 garis kontur · 10 dari 20 titik memenuhi · Kelas 1", "belum ada label kontur <b>x</b>")), "hasil uji peta tampil (teks apa adanya, bukan HTML)")
    shot(a, "04_kelompok_admin")
    buka(a, f"/monitoring/{kel[3]}"); kartu(a, "uji").locator(".card-head button").click()
    cek("Kelompok 5 (menguji Kel 2)" in kartu(a, "uji").get_by_label("Kelompok penguji").locator("option").all_inner_texts(), "kelompok yang sudah menjadi penguji ditandai")
    a.click("[data-kerja='uji'] button:has-text('Batal')")
    a.click("a:has-text('Kel 4 ›')"); a.wait_for_function("document.querySelector('.page-head h1')?.innerText.startsWith('Kelompok 4')")
    cek(a.locator("a:has-text('‹ Kel 3')").count() == 1, "pindah ke kelompok sebelum/sesudah")

    # ---------- 8. Presensi massal
    buka(c, "/monitoring/presensi")
    cek(c.locator(".kk-ps-kel").count() == 6 and "0 dari 29 mahasiswa terisi" in teks(c, ".kk-ps-bar") and "(hari ini)" in teks(c, ".kk-ps-bar"), "presensi hari ini: semua kelompok, 29 mahasiswa")
    cek([b.is_disabled() for b in c.locator(".kk-hari button").all()] == [False] * 6 + [True] * 6, "tanggal yang belum berlangsung tidak dapat dipilih dosen")
    baris(c, 4).get_by_role("button", name="Tandai hadir 5 mahasiswa kelompok 4").click(); tenang(c)
    cek(pres(4) == {f"Mhs 4{x}": "H" for x in "ABCDE"} and "5 hadir" in rapi(baris(c, 4).inner_text()), "satu ketukan: kelompok 4 hadir semua (dosen Shift 2 lain pun boleh)")
    baris(c, 4).get_by_role("button", name="Tandai kelompok 4").click()
    baris(c, 4).get_by_role("group", name="Presensi Mhs 4B").get_by_role("button", name="Terlambat").click()
    baris(c, 4).get_by_role("group", name="Presensi Mhs 4D").get_by_role("button", name="Sakit").click(); tenang(c)
    cek(pres(4)["Mhs 4B"] == "T" and pres(4)["Mhs 4D"] == "S" and "3 hadir Terlambat: Mhs 4B Sakit: Mhs 4D" in rapi(baris(c, 4).inner_text()), "yang terlambat/sakit ditandai satu per satu dan tampil di baris kelompok")
    cek(c.evaluate("document.activeElement?.getAttribute('aria-label')") == "Sakit", "fokus tetap di tombol yang baru diketuk")
    shot(c, "05_presensi")
    c.click("button:has-text('Hadir semua yang tersisa (24)')"); tenang(c)
    cek(sum(len(pres(n)) for n in range(1, 7)) == 29 and pres(4)["Mhs 4B"] == "T" and c.locator(".kk-ps-kel.lengkap").count() == 6, "hadirkan sisa semua kelompok tanpa mengubah yang sudah ditandai")
    baris(c, 1).get_by_role("button", name="Tandai kelompok 1").click(); c.click("button:has-text('Kosongkan presensi Kel 1')"); tenang(c)
    cek(pres(1) == {} and "5 mahasiswa" in rapi(baris(c, 1).inner_text()), "presensi satu kelompok dapat dikosongkan")
    for n in "ABCDE": baris(c, 1).get_by_role("group", name=f"Presensi Mhs 1{n}").get_by_role("button", name="Hadir").click()
    baris(c, 1).get_by_role("group", name="Presensi Mhs 1A").get_by_role("button", name="Terlambat").click(); tenang(c)
    cek(pres(1) == {"Mhs 1A": "T", "Mhs 1B": "H", "Mhs 1C": "H", "Mhs 1D": "H", "Mhs 1E": "H"}, "ketukan cepat beruntun tersimpan berurutan")
    # gagal simpan → pesan dan kembali ke keadaan server
    c.route("**/rpc/kk_simpan_presensi", lambda r: r.fulfill(status=500, content_type="application/json", body='{"message":"uji gagal"}'))
    baris(c, 1).get_by_role("group", name="Presensi Mhs 1B").get_by_role("button", name="Izin").click()
    cek("Presensi belum tersimpan: uji gagal" in toast(c), "gagal menyimpan: diberi tahu"); tenang(c)
    cek("4 hadir Terlambat: Mhs 1A" in rapi(baris(c, 1).inner_text()), "tampilan kembali sesuai data di server"); c.unroute("**/rpc/kk_simpan_presensi")
    cek(galat(500), "tidak ada percobaan ulang diam-diam setelah gagal")
    c.locator(".kk-hari button").nth(2).click(); c.wait_for_timeout(200)
    cek("Presensi tanggal ini diisi dosen pembimbing Shift 1 atau admin" in teks(c, "#app .notice") and c.locator("button:has-text('Hadir')").count() == 0, "dosen Shift 2 hanya melihat presensi tanggal Shift 1")
    buka(b, "/monitoring/presensi")
    cek(b.locator("button:has-text('Hadir semua')").count() == 0 and "29 dari 29" in teks(b, ".kk-ps-bar"), "dosen Shift 1 melihat presensi hari ini tanpa tombol")
    b.locator(".kk-hari button").nth(0).click(); b.click("button:has-text('Hadir semua kelompok')"); tenang(b)
    cek(sum(len(pres(n, H(-5))) for n in range(1, 7)) == 29, "dosen Shift 1 mengisi presensi tanggal Shift 1 untuk seluruh kelompok sekaligus")

    # ---------- 9. Rekap presensi & CSV
    b.click(".kk-ps-tab button:has-text('Rekap')"); b.wait_for_selector(".kk-ps-tabel")
    cek(b.locator(".kk-ps-tabel tbody tr").count() == 29 and b.locator(".kk-ps-tabel thead tr").nth(1).locator("th").count() == 12, "rekap: 29 mahasiswa × 12 tanggal")
    r4 = b.locator(".kk-ps-tabel tbody tr", has_text="Mhs 4B").locator(".kk-ps-n").all_inner_texts()
    cek(r4 == ["1", "1", "", "", ""], f"jumlah hadir/terlambat per mahasiswa ({r4})")
    b.select_option("select[aria-label='Kelompok']", "4")
    cek(b.locator(".kk-ps-tabel tbody tr").count() == 5, "rekap disaring per kelompok")
    with b.expect_download() as dl: b.click("button:has-text('Unduh CSV')")
    rows = list(csv.reader(io.StringIO(open(dl.value.path(), encoding="utf-8-sig").read())))
    cek(dl.value.suggested_filename == "Presensi Kemah Kerja 2026-2027.csv" and len(rows) == 30 and len(rows[0]) == 21 and next(x for x in rows if x[3] == "Mhs 4B")[4 + 5] == "T", "CSV presensi: semua mahasiswa, kolom per tanggal")
    buka(g, "/monitoring")
    with g.expect_download() as dl: g.click("button:has-text('Unduh CSV')")
    rows = list(csv.DictReader(io.StringIO(open(dl.value.path(), encoding="utf-8-sig").read())))
    cek(len(rows) == 6 and rows[0]["% KKH"] == "91.67" and rows[0]["% KKV"] == "75" and rows[0]["Selisih pergi + pulang (mm)"] == "2" and rows[0]["KKV"] == "Memenuhi" and rows[1]["% plotting"] == "27.78" and rows[1]["Kelompok penguji"] == "5" and rows[1]["Planimetris: %"] == "80", "CSV progres: satu baris per kelompok, seluruh kolom")

    # ---------- 10. Peta Lokasi → progres kelompok
    buka(g, "/peta"); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip")
    p3 = g.locator(".kk-peta-daftar a.kk-p3")
    cek(p3.count() == 3 and p3.first.get_attribute("aria-label") == "Progres kelompok 1: Shift 1 83%, Shift 2 36%, Shift 3 belum ada. Buka rincian", f"peta: kolom Progres ({p3.first.get_attribute('aria-label')})")
    g.locator(".kk-peta-daftar tbody tr").nth(1).click(); g.wait_for_selector(".leaflet-popup"); g.wait_for_timeout(500)
    cek("Shift 1 — Shift 2 100% Shift 3 28% Lihat progres kelompok" in teks(g, ".leaflet-popup-content"), f"popup peta memuat progres ({teks(g, '.leaflet-popup-content')})")
    g.click(".leaflet-popup a:has-text('Lihat progres kelompok')"); g.wait_for_selector(".kk-mon-daftar .card-head")
    cek("Kelompok 2" in teks(g, ".page-head") and "Kembali ke Peta Lokasi" in teks(g, "#app .back") and g.locator(".kk-mon-kartu .card-head button").count() == 0, "dari peta ke progres kelompok: hanya lihat")
    g.click("#app .back"); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip"); p3.first.click(); g.wait_for_selector(".kk-mon-daftar .card-head")
    cek("Kelompok 1" in teks(g, ".page-head"), "klik kolom Progres langsung membuka progres kelompok"); g.go_back(); g.wait_for_selector(".kk-peta-dosen")

    # server belum menjalankan migrasi monitoring: kelompok tanpa id dan progres → peta tetap tampil
    def peta_lama(r):
        j = r.fetch().json()
        for l in j["lokasi"]:
            if l["kelompok"]: l["kelompok"] = {"no": l["kelompok"]["no"], "progres": None}
        r.fulfill(json=j)
    g.route("**/rpc/kk_peta", peta_lama); buka(g, "/peta"); g.wait_for_selector(".kk-peta-dosen .leaflet-tooltip")
    cek(g.locator(".kk-peta-daftar tbody tr").count() == 4 and g.locator("a.kk-p3").count() == 0, "peta tetap tampil bila server belum mengirim progres"); g.unroute("**/rpc/kk_peta")

    # ---------- 11. Shift 3 berjalan: dosen Shift 3 melanjutkan detil; catatan di luar jadwal baru
    buka(a, "/monitoring"); a.click("button:has-text('Atur jadwal shift')"); a.wait_for_selector("#dialog[open]")
    tgl = a.locator("#dialog input[type=date]"); tgl.nth(0).fill(str(H(-9)))
    cek([tgl.nth(i).input_value() for i in range(6)] == [str(H(n)) for n in (-9, -6, -5, -2, -1, 2)], "jadwal yang sudah ada digeser sekaligus")
    a.click("#dialog button:has-text('Simpan jadwal')"); a.wait_for_selector("#dialog:has-text('di luar jadwal baru')")
    cek("1 catatan progres pada " + pendek(H(6)) in teks(a, "#dialog"), f"catatan di luar jadwal baru disebutkan ({teks(a, '#dialog p')})")
    a.click("#dialog button:has-text('Batal')"); a.wait_for_timeout(200)
    cek(db("select mulai from sipintas.kk_jadwal where periode_id = %s and shift = 1", per)[0][0] == H(-5) and db("select count(*) from sipintas.kk_uji_peta")[0][0] == 1, "dibatalkan: jadwal dan catatan tidak berubah")
    a.click("button:has-text('Atur jadwal shift')"); a.wait_for_selector("#dialog[open]"); tgl.nth(0).fill(str(H(-9))); a.click("#dialog button:has-text('Simpan jadwal')")
    a.click("#dialog button:has-text('Hapus dan simpan jadwal')"); cek("tersimpan" in toast(a) and db("select count(*) from sipintas.kk_uji_peta")[0][0] == 0, "dikonfirmasi: jadwal baru tersimpan, catatan di luar jadwal dihapus")
    buka(e5, f"/monitoring/{kel[1]}")
    cek([len(tombol(e5, k)) for k in ("kerangka", "detil", "plot", "uji")] == [1, 1, 1, 1] and "btn-primary" in kartu(e5, "plot").locator(".card-head button").get_attribute("class")
        and "btn-outline" in kartu(e5, "detil").locator(".card-head button").get_attribute("class"), "dosen Shift 3: plotting & uji peta utama, detil dan kerangka dapat dilanjutkan")
    kartu(e5, "detil").locator(".card-head button").click(); isi(e5, "detil", Jumlah_titik_detil_sampai_tanggal_ini="1080", Perkiraan_selesai="100"); e5.click("[data-kerja='detil'] button[type=submit]"); toast(e5); e5.wait_for_timeout(300)
    cek("1.080" in riwayat(e5, "detil")[-1] and kode[d5] in riwayat(e5, "detil")[-1], "detil dilanjutkan dosen yang bertugas hari itu")
    buka(c, f"/monitoring/{kel[1]}")
    cek(c.locator(f"[data-kerja='detil'] button[aria-label='Ubah catatan {pendek(hari)}']").count() == 0, "dosen Shift 2 tidak bisa mengubah catatan tanggal Shift 3")

    # ---------- 12. Mode pratinjau, pemantau, batas akses
    pm = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta"); buka(pm, f"/monitoring/{kel[1]}")
    cek(pm.locator(".kk-mon-kartu .card-head button").count() == 0 and pm.locator(".mode-admin").count() == 0, "pemantau KK hanya melihat")
    sa = db("select o.email from core.akses x join core.orang o on o.id = x.orang_id join core.dosen d on d.orang_id = o.id where x.level = 'superadmin' and d.status in ('Aktif', '') limit 1")
    if sa:
        su = page_as(br, sa[0][0]); buka(su, "/monitoring")
        cek(su.locator("button:has-text('Atur jadwal shift')").count() == 1, "superadmin dapat mengatur jadwal")
        su.click("#userTrigger"); su.click("#btnModeDosen:has-text('Lihat sebagai dosen biasa')"); su.wait_for_timeout(500); ready(su)
        cek(su.locator("button:has-text('Atur jadwal shift')").count() == 0 and su.locator("#modeBanner").is_visible(), "mode pratinjau dosen biasa: tanpa tombol admin")
        buka(su, f"/monitoring/{kel[1]}"); cek(su.locator(".mode-admin").count() == 0 and su.locator(".kk-mon-kartu .card-head button").count() == 0, "mode pratinjau: halaman kelompok seperti dosen biasa")
    for em, siapa in (("helmy@ugm.ac.id", "admin skripsi (tendik)"), (db("select o.email from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.email is not null and o.aktif limit 1")[0][0], "mahasiswa")):
        x = page_as(br, em)
        for rute in ("/monitoring", "/monitoring/presensi", f"/monitoring/{kel[1]}"):
            buka(x, rute); cek("Belum ada akses" in teks(x, "#app") and "Monitoring Progress" not in menu(x), f"{siapa} ditolak: {rute[:20]}")
    buka(g, "/monitoring/bukan-id"); cek("Halaman tidak ditemukan" in teks(g, "#app"), "alamat kelompok yang salah")

    # ---------- 13. Ponsel
    m = page_as(br, d5, w=390, h=844)
    for rute, nama in (("/monitoring", "ringkasan"), (f"/monitoring/{kel[1]}", "kelompok"), ("/monitoring/presensi", "presensi"), ("/peta", "peta")):
        buka(m, rute); m.wait_for_timeout(300); shot(m, "10_hp_" + nama)
        k = m.locator("#subNav a:has-text('Monitoring Progress')").bounding_box()
        cek(m.evaluate("document.documentElement.scrollWidth") <= 390 and k["x"] >= 0 and k["x"] + k["width"] <= 390, f"ponsel: {nama} tidak melebar, menu Monitoring Progress terlihat")
    buka(m, f"/monitoring/{kel[1]}"); kartu(m, "kerangka").locator(".card-head button").click(); m.wait_for_timeout(200)
    cek(m.evaluate("document.documentElement.scrollWidth") <= 390, "ponsel: formulir kerangka tidak melebar"); m.click("[data-kerja='kerangka'] button:has-text('Batal')")
    kb = kartu(m, "detil").locator("button[aria-label^='Ubah catatan']").first.bounding_box()
    cek(kb["x"] + kb["width"] <= 390, "ponsel: tombol Ubah di riwayat langsung terlihat")
    buka(m, "/monitoring/presensi"); hs = baris(m, 1).locator("button").first.bounding_box(); cek(hs["height"] >= 32 and hs["x"] + hs["width"] <= 390, "ponsel: tombol presensi terjangkau")

    # ---------- 14. Periode dikunci
    sebagai(ADM, "select sipintas.kk_kunci_periode(%s, true)", per)
    buka(a, f"/monitoring/{kel[1]}")
    cek("sudah dikunci" in teks(a, "#app .notice") and a.locator(".kk-mon-kartu .card-head button, .kk-aksi").count() == 0, "periode dikunci: progres hanya dapat dilihat (admin pun)")
    buka(a, "/monitoring/presensi"); cek("sudah dikunci" in teks(a, "#app .notice") and a.locator("button:has-text('Hadir')").count() == 0, "periode dikunci: presensi hanya dapat dilihat")
    br.close()

sisa = [e for e in errors if "favicon" not in e and "ERR_TUNNEL" not in e]
print(f"\n{len(ok)} pemeriksaan lulus. Error konsol: {len(sisa)}")
for e in sisa[:10]: print("  ", e[:300])
assert not sisa, "ada error konsol"
