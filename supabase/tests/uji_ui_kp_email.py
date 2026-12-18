"""Uji UI email terima kasih penilaian dosen pembimbing KP + tanggal penilaian di rincian rekap (17 Des 2026).
Alur: admin KP (sigitm@) → tab Email penilaian (bawaan mati, simpan CC, nyalakan, buat token) → DYN mengirim nilai dosen kel. 40
(2025/2026) → pesan email di formulir → admin: riwayat (isi, batalkan, kirim ulang) → GAS tiruan (gerbang ambil/lapor) → terkirim
→ rincian rekap menampilkan tanggal penilaian dosen → batas akses.
Jalankan: tests/uji_ui_kp_email.sh (DB uji + KP + migrasi email), emulator: python3 tests/pgrest_mini.py <web> 8787.
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/shots_kp_email/"; os.makedirs(OUT, exist_ok=True)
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



def riw(p):
    return p.locator(".card", has_text="Riwayat email")


def tunggu(p):
    p.wait_for_load_state("networkidle"); p.wait_for_timeout(400); p.wait_for_selector(".kk-switch")


HARI_INI = db("select to_char((now() at time zone 'Asia/Jakarta')::date, 'YYYY-MM-DD')")[0][0]
BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"]
th, bl, hr = HARI_INI.split("-"); TGL_ID = f"{int(hr)} {BULAN[int(bl) - 1]} {th}"

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Admin KP: tab Email penilaian
    a = page_as(br, "sigitm@ugm.ac.id", "Sigit")
    a.goto(BASE + "#/kp/admin"); ready(a)
    a.click(".tabs button:has-text('Email penilaian')");
    tunggu(a)
    tab = a.locator("#app")
    cek("Mati" in a.locator(".kk-switch").inner_text() and not a.locator(".kk-switch input").is_checked(), "bawaan: email terima kasih mati")
    cek("Belum ada token" in tab.inner_text() and "GAS belum pernah menghubungi" in tab.inner_text(), "status GAS: belum ada token, belum terhubung")
    cek(a.locator("input[aria-label='CC']").input_value() == "sigitm@ugm.ac.id" and a.locator("input[aria-label='Balas ke']").input_value() == "sigitm@ugm.ac.id",
        "CC & balas-ke bawaan sigitm@ugm.ac.id")
    cek("Belum ada email penilaian" in tab.inner_text(), "riwayat kosong")
    a.fill("input[aria-label='CC']", "sigitm@ugm.ac.id, bukan email")
    a.click("button:has-text('Simpan pengaturan')")
    cek("tidak valid" in toast(a), "CC tidak valid ditolak server")
    a.fill("input[aria-label='CC']", "sigitm@ugm.ac.id; Kaprodi.Uji@ugm.ac.id")
    a.click("button:has-text('Simpan pengaturan')")
    cek("disimpan" in toast(a), "simpan CC 2 alamat");
    tunggu(a)
    cek(a.locator("input[aria-label='CC']").input_value() == "sigitm@ugm.ac.id, kaprodi.uji@ugm.ac.id", "CC dinormalkan (huruf kecil, pemisah koma)")
    a.fill("input[aria-label='CC']", "sigitm@ugm.ac.id"); a.click("button:has-text('Simpan pengaturan')"); toast(a); tunggu(a)
    a.locator(".kk-switch input").check()
    a.wait_for_selector("#dialog[open]")
    cek("Token GAS pengirim belum dibuat" in a.locator("#dialog[open]").inner_text(), "menyalakan tanpa GAS → peringatan antrean menunggu")
    konfirmasi(a)
    cek("dinyalakan" in toast(a), "email terima kasih dinyalakan");
    tunggu(a)
    cek(a.locator(".kk-switch input").is_checked() and "Aktif" in a.locator(".kk-switch").inner_text(), "sakelar: Aktif")
    a.click("button:has-text('Buat token GAS')"); konfirmasi(a)
    a.wait_for_selector("#dialog[open] code")
    token = a.locator("#dialog[open] code").first.inner_text()
    cek(token.startswith("kpe_") and "KP_EMAIL_TOKEN" in a.locator("#dialog[open]").inner_text(), "token GAS ditampilkan sekali (KP_EMAIL_TOKEN)")
    a.click("#dialog[open] button:has-text('Selesai')")
    a.wait_for_selector("text=Token aktif", timeout=8000)
    cek("Token aktif" in tab.inner_text(), "status: token aktif")
    shot(a, "01_email_admin_awal")

    # ---------- 2. Dosen DYN mengirim nilai dosen kel. 40
    d = page_as(br, "diyono@ugm.ac.id", "Diyono")
    d.goto(BASE + "#/kp"); ready(d)
    d.locator("article.kp-card", has_text="Kelompok 40").locator("a.btn:has-text('Nilai Dosen')").click(); ready(d)
    isi_semua(d, lambda i: 80 - i)
    d.click("button:has-text('Kirim & kunci nilai')"); konfirmasi(d)
    t = toast(d)
    cek("terkirim" in t and "Email terima kasih" in t and "diyono@ugm.ac.id" in t, "formulir: pesan email terima kasih akan dikirim ke email dosen")
    d.goto(BASE + "#/kp/admin"); ready(d)
    cek("khusus admin KP" in d.locator("#app").inner_text(), "dosen tidak membuka admin (tab email)")

    # ---------- 3. Admin: riwayat, isi, batalkan, kirim ulang
    a.reload(); ready(a); a.click(".tabs button:has-text('Email penilaian')");
    tunggu(a)
    baris = riw(a).locator("table.data tbody tr", has_text="Kel. 40")
    cek(baris.count() == 1 and "Menunggu" in baris.inner_text() and "diyono@ugm.ac.id" in baris.inner_text() and "CC sigitm@ugm.ac.id" in baris.inner_text(),
        "riwayat: 1 email menunggu untuk DYN (CC sigitm@)")
    cek(TGL_ID in baris.inner_text(), "riwayat: tanggal penilaian hari ini")
    baris.locator("button:has-text('Isi')").click(); a.wait_for_selector("#dialog[open] table")
    isi = a.locator("#dialog[open]").inner_text()
    n_mhs = db("select count(*) from sipintas.kp_anggota a join sipintas.kp_kelompok k on k.id = a.kelompok_id join sipintas.kp_periode p on p.id = k.periode_id where p.kode = '2025/2026' and k.no = 40 and a.status = 'aktif'")[0][0]
    cek("PT KAI DAOP 6" in isi and "Tanggal penilaian" in isi and TGL_ID in isi and a.locator("#dialog[open] tbody tr").count() == n_mhs,
        f"isi email: instansi, tanggal penilaian, {n_mhs} mahasiswa dengan nilai")
    shot(a, "02_isi_email", full=False)
    a.click("#dialog[open] .dlg-foot button:has-text('Tutup')")
    baris.locator("button:has-text('Batalkan')").click(); konfirmasi(a)
    cek("dibatalkan" in toast(a), "admin membatalkan email");
    tunggu(a)
    cek("Dibatalkan" in riw(a).locator("table.data tbody tr", has_text="Kel. 40").first.inner_text(), "status: Dibatalkan")
    riw(a).locator("table.data tbody tr", has_text="Kel. 40").first.locator("button:has-text('Kirim ulang')").click(); konfirmasi(a)
    cek("antrean" in toast(a), "admin mengirim ulang → antrean");
    tunggu(a)
    cek(riw(a).locator("table.data tbody tr", has_text="Kel. 40").count() == 2 and "Menunggu" in riw(a).locator("table.data tbody tr").first.inner_text(), "riwayat: email baru menunggu")

    # ---------- 4. GAS tiruan: ambil → lapor terkirim
    amb = db("select gerbang.kp_email_ambil(%s, 100, 20, 'kp-email-gas-1.0')", token)[0][0]
    cek(amb["ada"] and len(amb["email"]) == 1 and amb["email"][0]["kepada"] == "diyono@ugm.ac.id" and amb["email"][0]["cc"] == ["sigitm@ugm.ac.id"],
        "GAS mengambil 1 email (To DYN, CC sigitm@)")
    db("select gerbang.kp_email_lapor(%s, %s::jsonb, 97)", token, json.dumps([{"id": amb["email"][0]["id"], "ok": True}]))
    a.reload(); ready(a); a.click(".tabs button:has-text('Email penilaian')");
    tunggu(a)
    cek("Terkirim" in riw(a).locator("table.data tbody tr").first.inner_text() and "GAS terhubung" in tab.inner_text() and "sisa kuota email hari ini 97" in tab.inner_text(),
        "setelah GAS: email terkirim, status GAS terhubung + sisa kuota")
    a.select_option("select[aria-label='Status email']", "batal")
    cek(riw(a).locator("table.data tbody tr").count() == 1 and "Dibatalkan" in riw(a).locator("table.data tbody tr").inner_text(), "saring status: Dibatalkan")
    shot(a, "03_email_admin_terkirim")

    # ---------- 5. Rincian rekap: tanggal penilaian dosen
    a.goto(BASE + "#/kp/rekap"); ready(a)
    a.select_option("select[aria-label='Periode KP']", label=a.locator("select[aria-label='Periode KP'] option", has_text="2025/2026").inner_text()); ready(a)
    a.fill("input[type='search']", "PT KAI DAOP 6"); a.wait_for_timeout(300)
    a.locator("table.data tbody tr.click").first.click(); a.wait_for_selector("#dialog[open] table"); a.wait_for_timeout(300)
    rinci = a.locator("#dialog[open]").inner_text()
    baris_tgl = rinci.split("Tanggal penilaian", 1)[-1].split("\n")[1] if "Tanggal penilaian" in rinci else ""
    cek(baris_tgl.strip() == TGL_ID, f"rincian rekap: tanggal penilaian dosen = {baris_tgl.strip()}")
    shot(a, "04_rincian_rekap", full=False)
    a.keyboard.press("Escape")
    with a.expect_download() as dl:
        a.click("button:has-text('Unduh CSV')")
    isi_csv = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
    cek(all(ln.rstrip().endswith(f'"{HARI_INI}"') or ln.rstrip().endswith(HARI_INI) for ln in isi_csv[1:]) and len(isi_csv) > 1,
        "CSV rekap: kolom Tanggal Penilaian = tanggal dosen pembimbing")
    br.close()

print()
if errors:
    print("ERROR KONSOL/JARINGAN:"); [print(" ", e) for e in errors]; raise SystemExit(1)
print(f"{len(ok)} pemeriksaan lulus"); print("Tanpa error konsol.")
