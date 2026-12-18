"""Uji UI SIPINTAS v2 end-to-end (Chrome headless) terhadap emulator PostgREST lokal."""
import base64, json, sys, uuid, time
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/test/shots/"
NIM = "25/570004/TK/64202"
errors = []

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
    p.wait_for_timeout(400)
    p.screenshot(path=OUT + name + ".png", full_page=True)

def wait_ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=15000)

def toast_text(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # 1) Admin skripsi (Helmy): daftar → tambah skripsi → jadwal → penguji
    p = page_as(br, "helmy@ugm.ac.id", "Helmy Noor Ardian")
    p.goto(BASE + "#/skripsi"); wait_ready(p)
    assert "#/skripsi/admin" in p.url, p.url
    shot(p, "01_admin_daftar")
    p.click("text=Perlu dicek"); shot(p, "02_admin_perlu_dicek")
    p.click("text=+ Tambah skripsi"); wait_ready(p)
    p.fill("input[placeholder^='mis. 22']", NIM.replace("/", ""))  # uji normalisasi NIM
    p.click("button:has-text('Cek')"); p.wait_for_selector(".notice.ok")
    sel = p.locator("select").first
    sel.select_option(label="Dr. Ir. Bambang Kun Cahyono, S.T., M.Sc., IPU. (BKC)")
    p.fill("textarea[placeholder='Judul proposal skripsi']", "Uji Coba Pemetaan Digital Twin Kampus UGM")
    p.fill("input[type=url]", "https://drive.google.com/uji")
    p.locator("input[type=date]").last.fill("2026-11-25")  # isian terakhir = jadwal
    shot(p, "03_admin_tambah")
    p.click("button:has-text('Simpan')")
    try:
        p.wait_for_url("**/#/skripsi/admin/ta/*", timeout=10000)
    except Exception:
        shot(p, "03b_gagal_simpan"); print("TOAST:", p.inner_text(".toast-zone")); raise
    wait_ready(p)
    ta_url = p.url
    shot(p, "03c_detail_baru")
    p1 = p.locator("table.data select").nth(0); p2 = p.locator("table.data select").nth(1)
    p1.select_option(label="Ir. Ruli Andaru, S.T., M.Eng., Ph.D. (RAN)")
    p2.select_option(label="Dr. Dedi Atunggal S.P., S.T., M.Sc. (DAT)")
    p.fill("input[type=time] >> nth=0", "09:00"); p.fill("input[type=time] >> nth=1", "11:00")
    p.fill("input[list^=ruang]", "Ruang Sidang 1")
    p.click("button:has-text('Simpan ujian & penguji')")
    print("toast simpan ujian:", toast_text(p)); wait_ready(p)
    shot(p, "04_admin_detail")
    # uji tolak: Penguji 1 = Penguji 2
    p1 = p.locator("table.data select").nth(0)
    print("ketua di tabel:", p.locator("table.data tbody tr").first.inner_text().replace("\n", " | "))

    # 2) Penguji 1 (Ruli): kartu → isi nilai → draf → kirim
    q = page_as(br, "ruliandaru@ugm.ac.id", "Ruli Andaru")
    q.goto(BASE); wait_ready(q); shot(q, "04b_hub_dosen")
    q.goto(BASE + "#/skripsi"); wait_ready(q)
    shot(q, "05_dosen_beranda")
    card = q.locator("article.exam", has_text="Narayan")
    assert card.count() == 1, "kartu tidak muncul"
    card.locator("a:has-text('Lakukan penilaian')").click(); wait_ready(q)
    for i, v in enumerate([80, 82, 79, 81, 80, 78, 85], start=1):
        q.fill(f"#skor-{i}", str(v))
    shot(q, "06_form_nilai")
    print("nilai tampil:", q.inner_text(".scorebar .total"))
    assert q.locator("button:has-text('Simpan draf')").count() == 0, "skripsi: dosen tidak punya tombol Simpan draf"
    q.wait_for_function("document.querySelector('.autosave') && document.querySelector('.autosave').textContent.includes('Tersimpan otomatis')", timeout=8000)
    print("draf otomatis:", q.inner_text(".autosave"))
    q.click("button:has-text('Kirim & kunci nilai')"); q.click("dialog >> text=Ya, kirim nilai")
    q.wait_for_url(BASE + "#/skripsi"); wait_ready(q)
    shot(q, "07_dosen_setelah_kirim")

    # 3) Penguji 2 (Dedi) kirim; Ketua (Bambang) kirim lalu berita acara
    for email, nama, skor in [("dediatunggal@ugm.ac.id", "Dedi Atunggal", [78] * 7), ("bambangkun@ugm.ac.id", "Bambang Kun Cahyono", [84, 85, 83, 84, 85, 84, 84])]:
        r = page_as(br, email, nama); r.goto(BASE + "#/skripsi"); wait_ready(r)
        r.locator("article.exam", has_text="Narayan").locator("a:has-text('Lakukan penilaian')").click(); wait_ready(r)
        for i, v in enumerate(skor, start=1): r.fill(f"#skor-{i}", str(v))
        r.click("button:has-text('Kirim & kunci nilai')"); r.click("dialog >> text=Ya, kirim nilai")
        r.wait_for_url(BASE + "#/skripsi"); wait_ready(r)
    k = r  # ketua
    k.locator("article.exam", has_text="Narayan").locator("a:has-text('Berita acara')").click(); wait_ready(k)
    k.select_option("select >> nth=0", "09:00"); k.select_option("select >> nth=1", "11:00")
    k.check("input[value=diterima_perbaikan]")
    k.fill("textarea[placeholder='Catatan metode penelitian']", "Perjelas metode validasi.")
    k.click("button:has-text('Simpan')"); print("toast BA:", toast_text(k))
    with k.expect_download() as d: k.click("button:has-text('Unduh berita acara')")
    dl = d.value; dl.save_as(OUT + "BA_proposal.docx"); print("BA terunduh:", dl.suggested_filename)
    shot(k, "08_berita_acara")

    # 4) Admin: buka kunci Penguji 2, input atas nama; tutup ujian
    p.goto(ta_url); p.reload(); wait_ready(p)
    p.locator("tr", has_text="Penguji 2").locator("button:has-text('Buka kunci')").click()
    p.fill("dialog textarea", "Uji: koreksi butir 3"); p.click("dialog button:has-text('Buka kunci')")
    print("toast buka kunci:", toast_text(p)); wait_ready(p)
    p.locator("tr", has_text="Penguji 2").locator("a").click(); p.wait_for_url("**/#/skripsi/nilai/**"); wait_ready(p)
    assert p.locator(".mode-admin").count() == 1
    p.fill("#skor-3", "88"); shot(p, "09_admin_input_atas_nama")
    p.click("button:has-text('Kirim & kunci nilai')"); p.click("dialog >> text=Ya, kirim nilai")
    p.wait_for_url("**/#/skripsi/admin/ta/*"); wait_ready(p); shot(p, "10_admin_setelah_input")

    # 5) Pemantau (Cecep): rekap; tidak bisa admin
    c = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
    c.goto(BASE + "#/skripsi/rekap"); wait_ready(c); shot(c, "11_rekap_pemantau")
    print("rekap baris/hal:", c.locator("table.data tbody tr").count(), "|", c.inner_text(".pager span").strip())
    c.click("th.sortable"); c.wait_for_timeout(200); print("urut terlama, baris1:", c.locator("table.data tbody tr").first.inner_text().replace("\t"," | ")[:120])
    c.click(".pager button:has-text('2')"); c.wait_for_timeout(200); print("halaman 2:", c.inner_text(".pager span"))
    c.goto(BASE + "#/skripsi/admin"); wait_ready(c); print("pemantau di admin:", c.inner_text("#app")[:80].replace("\n", " "))

    # 6) Afiat (admin tesis) tidak melihat skripsi; mahasiswa ditolak
    a = page_as(br, "afiat@ugm.ac.id", "Afiat"); a.goto(BASE); wait_ready(a); shot(a, "14_hub_afiat"); print("afiat nav:", a.inner_text("#mainNav").replace("\n", " | "))
    m = page_as(br, "nabilaarinurhasanah@mail.ugm.ac.id", "Nabila"); m.goto(BASE); wait_ready(m); print("mahasiswa:", m.inner_text("#app")[:120].replace("\n", " "))
    s = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya"); s.goto(BASE + "#/skripsi/admin"); wait_ready(s); shot(s, "12_superadmin_admin")
    print("subnav superadmin:", s.inner_text("#subNav").replace("\n", " | "))
    s.click("#userTrigger"); s.click("#btnModeDosen"); s.wait_for_url("**/#/skripsi"); wait_ready(s)
    print("subnav mode dosen:", s.inner_text("#subNav").replace("\n", " | "), "| banner:", s.is_visible("#modeBanner"))
    s.click("text=Riwayat & Catatan"); s.wait_for_timeout(300); shot(s, "15_mode_dosen_riwayat")
    s.locator("button:has-text('Lihat catatan')").first.click(); s.wait_for_selector("dialog .score-grid"); shot(s, "16_lihat_catatan")
    print("catatan:", s.inner_text("dialog .score-grid").replace("\n", " "))
    s.click("dialog button:has-text('Tutup')"); s.click("#btnModeKembali"); s.wait_for_timeout(500)
    print("subnav setelah kembali:", s.inner_text("#subNav").replace("\n", " | "))

    # 7) Tampilan ponsel
    mob = page_as(br, "ruliandaru@ugm.ac.id", "Ruli Andaru", w=390); mob.goto(BASE); wait_ready(mob); shot(mob, "13_ponsel_hub")
    br.close()

print("\n".join(errors) if errors else "Tidak ada error konsol.")
