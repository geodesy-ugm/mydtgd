"""Uji asap perapian 18 Des 2026: SIPINTAS tanpa kode v1, tanpa tombol Kirim PI, tanggal lokal WIB.
Jam browser dipatok 19 Des 2026 06:30 WIB (UTC masih 18 Des) untuk membuktikan tanggal tidak mundur.

Cara menjalankan (DB uji lengkap + emulator, web = salinan dengan mydtgd-auth.js → localhost:8787):
  export PYTHONUTF8=1 LANG=C.UTF-8 PGCLIENTENCODING=UTF8   # tanpa ini emulator gagal membaca teks non-ASCII
  bash supabase/tests/db_kp_hub.sh
  python3 supabase/tests/pgrest_mini.py <web> 8787 &
  python3 supabase/tests/uji_ui_perapian.py
Hasil 18 Des: 19/19 lulus, 0 galat konsol (kode lama: 15/19 — 4 perilaku yang diperbaiki).
"""
import base64, json, sys, uuid, datetime
from playwright.sync_api import sync_playwright
import psycopg2
BASE = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8787/sipintas/"
ADMIN = "calvin.wijaya@mail.ugm.ac.id"
errs, hasil = [], []
def cek(ok, pesan):
    hasil.append(ok); print(("OK  " if ok else "GAGAL ") + pesan)
def jwt(email):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    return b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "email": email,
        "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"
def sesi(email):
    return {"access_token": jwt(email), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "aud": "authenticated", "role": "authenticated", "email": email,
                     "user_metadata": {"full_name": "Uji"}, "app_metadata": {"provider": "google"}}}
WAKTU = datetime.datetime(2026, 12, 19, 6, 30, tzinfo=datetime.timezone(datetime.timedelta(hours=7)))
def page_as(br, email):
    ctx = br.new_context(viewport={"width": 1280, "height": 900}, timezone_id="Asia/Jakarta", accept_downloads=True)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email))))
    p = ctx.new_page()
    p.clock.install(time=WAKTU)
    p.on("console", lambda m: m.type == "error" and "tile.openstreetmap" not in m.text and "Failed to load resource" not in m.text and errs.append(f"[{email}] {m.text}"))
    p.on("pageerror", lambda e: errs.append(f"[{email}] pageerror: {e}"))
    return p
def siap(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen') && !document.querySelector('.spinner')", timeout=20000)
    p.wait_for_timeout(300)

con = psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t"); con.autocommit = True
cur = con.cursor()
cur.execute("select count(*) from core.akses a join core.orang o on o.id=a.orang_id where o.email=%s and a.level='superadmin'", (ADMIN,))
print("superadmin calvin di DB:", cur.fetchone()[0])

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, ADMIN)
    cek(a.evaluate("new Date().toISOString().slice(0,10)") == "2026-12-18" and a.evaluate("new Date().getDate()") == 19,
        "jam uji: lokal 19 Des 06.30 WIB, UTC masih 18 Des")
    # 1. Beranda: 6 modul v2, tanpa sisa modul lama
    a.goto(BASE + "#/"); siap(a)
    kartu = a.locator(".modules > article.card.module").count()
    cek(kartu == 6, f"Beranda: 6 kartu modul v2 (dapat {kartu})")
    teks = a.inner_text("body")
    cek("Versi lama" not in teks and a.locator("a[href*='lama.html']").count() == 0, "Beranda & menu tanpa tautan/kartu versi lama")
    cek(a.locator("#mainNav a").count() >= 7, f"menu atas: Beranda + modul ({a.locator('#mainNav a').count()} tautan)")
    # 2. Rekap skripsi & tesis: dialog rincian tanpa tombol Kirim PI
    for jenis in ("skripsi", "tesis"):
        a.goto(BASE + f"#/{jenis}/rekap"); siap(a)
        n = a.locator("table.data tbody tr").count()
        cek(n > 0, f"rekap {jenis}: {n} baris di halaman pertama")
        # pilih baris dengan nilai akhir lengkap bila ada (dulu syarat tombol Kirim PI)
        baris = a.locator("table.data tbody tr").filter(has_text=",")
        (baris.first if baris.count() else a.locator("table.data tbody tr").first).click()
        a.wait_for_selector("#dialog[open] h2", timeout=10000); a.wait_for_timeout(400)
        d = a.inner_text("#dialog")
        cek("Nilai akhir" in d and "Kirim PI" not in d, f"rincian {jenis}: tampil, tanpa tombol 'Kirim PI ke SIPORTO'")
        a.click("#dialog button:has-text('Tutup')")
    # 3. CSV rekap: nama file memakai tanggal lokal
    a.goto(BASE + "#/skripsi/rekap"); siap(a)
    with a.expect_download() as dl:
        a.click("button:has-text('Unduh CSV')")
    nama = dl.value.suggested_filename
    cek(nama.endswith("2026-12-19.csv"), f"nama CSV rekap memakai tanggal lokal: {nama}")
    # 4. Tambah skripsi (admin): tanggal mulai bawaan = hari ini WIB
    a.goto(BASE + "#/skripsi/admin"); siap(a)
    tombol = a.locator("text=/\\+ Tambah skripsi/")
    if tombol.count():
        tombol.first.click(); siap(a)
        v = a.locator("input[type=date]").evaluate_all("els => els.map(e => e.value)")
        cek("2026-12-19" in v and "2026-12-18" not in v, f"form tambah skripsi: tanggal bawaan lokal {v}")
    else:
        cek(False, "tombol + Tambah skripsi tidak ditemukan")
    # 5. Modul KK/KP/PRGG tetap termuat
    for m in ("kk", "kp", "prgg"):
        a.goto(BASE + f"#/{m}"); siap(a)
        cek(a.locator("#app h1, #app h2").count() > 0, f"modul {m} termuat")
    # 6. Halaman v1 sudah tidak ada
    for u in ("lama.html", "login.html", "dashboard.js", "skripsi/proposalskripsi.js", "js/config.js"):
        r = a.request.get(BASE + u)
        cek(r.status == 404, f"{u} → HTTP {r.status}")
    r = a.request.get(BASE + "skripsi/1_Form%20Penilaian%20Proposal%20Skripsi.docx")
    cek(r.status == 200, f"templat .docx tetap tersedia → HTTP {r.status}")
    br.close()
print("galat konsol/halaman:", len(errs)); [print("  ", e[:200]) for e in errs[:10]]
print(f"RINGKAS: {sum(hasil)}/{len(hasil)} lulus, {len(errs)} galat konsol")
