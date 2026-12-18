"""Uji UI baris tab SIPINTAS tanpa scroll bar horizontal: tab yang tidak muat pindah ke menu "Lainnya" (17 Des 2026).
Jalankan setelah DB uji siap (tests/db_kp_hub.sh) + emulator: python3 tests/pgrest_mini.py <web> 8787.
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/shots_tab/"; os.makedirs(OUT, exist_ok=True)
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




JS_TAB = """() => { const t = document.querySelector('#app .tabs'); if (!t) return null;
  const vis = [...t.children].filter(c => !c.classList.contains('tabs-lain') && c.style.display !== 'none');
  const lain = t.querySelector('.tabs-lain');
  return { scroll: t.scrollWidth, client: t.clientWidth, tampil: vis.map(c => c.textContent.trim()),
           aktif: (t.querySelector('button.active:not(.tabs-lain-btn), a.active') || {}).textContent,
           aktifTampil: vis.some(c => c.classList.contains('active')),
           lain: lain && !lain.hidden ? lain.querySelector('.tabs-lain-teks').textContent : null,
           kanan: t.getBoundingClientRect().right, kananLain: lain && !lain.hidden ? lain.getBoundingClientRect().right : null }; }"""

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    for w in (1600, 1280, 900, 390):
        c = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin", w=w, h=900)
        c.goto(BASE + "#/kp/admin"); ready(c); c.wait_for_selector(".tabs[data-rapi]"); c.wait_for_timeout(300)
        t = c.evaluate(JS_TAB)
        cek(t["scroll"] <= t["client"] + 1, f"{w}px: baris tab tanpa scroll horizontal ({t['scroll']}/{t['client']})")
        if w <= 1280:
            cek(t["lain"] and t["lain"].startswith("Lainnya ("), f"{w}px: tombol {t['lain']} tampil ({len(t['tampil'])} tab terlihat)")
        if t["lain"]:
            cek(abs(t["kananLain"] - t["kanan"]) < 2, f"{w}px: tombol Lainnya di ujung kanan")
            c.click(".tabs-lain-btn"); c.wait_for_selector(".tabs-lain-menu:not([hidden])")
            isi = c.locator(".tabs-lain-menu .tabs-lain-item").all_inner_texts()
            cek("Pendaftaran (draf)" in isi and not any(x in t["tampil"] for x in isi), f"{w}px: menu berisi tab yang tersembunyi saja ({', '.join(isi)})")
            if w in (1280, 390): shot(c, f"menu_{w}", full=False)
            c.click(".tabs-lain-menu .tabs-lain-item:has-text('Pendaftaran (draf)')"); c.wait_for_timeout(600)
            t2 = c.evaluate(JS_TAB)
            cek(c.locator(".tabs-lain-menu").is_hidden() and "Pendaftaran (draf)" in t2["aktif"] and t2["aktifTampil"] and t2["scroll"] <= t2["client"] + 1,
                f"{w}px: pilih tab dari menu → tab aktif pindah ke baris tab, panel Pendaftaran terbuka, tetap tanpa scroll")
            cek(c.locator("text=Pendaftaran KP").count() > 0 or c.locator(".stats:visible").count() > 0, f"{w}px: isi panel Pendaftaran tampil")
            c.click(".tabs-lain-btn"); c.keyboard.press("Escape")
            cek(c.locator(".tabs-lain-menu").is_hidden(), f"{w}px: Escape menutup menu")
            c.click(".tabs-lain-btn"); c.mouse.click(5, 5)
            cek(c.locator(".tabs-lain-menu").is_hidden(), f"{w}px: klik di luar menutup menu")
        if w == 1600: shot(c, "tab_1600", full=False)
        c.context.close()
    # modul lain (rekap KP & admin KK/PRGG) juga tanpa scroll
    c = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin", w=700, h=900)
    for rute in ("#/kp/rekap", "#/kk/admin", "#/prgg/admin"):
        c.goto(BASE + rute); ready(c); c.wait_for_timeout(500)
        t = c.evaluate(JS_TAB)
        if t: cek(t["scroll"] <= t["client"] + 1, f"700px {rute}: tab tanpa scroll horizontal ({t['lain'] or 'semua muat'})")
    br.close()

print()
if errors:
    print("ERROR KONSOL/JARINGAN:"); [print(" ", e) for e in errors]; raise SystemExit(1)
print(f"{len(ok)} pemeriksaan lulus"); print("Tanpa error konsol.")
