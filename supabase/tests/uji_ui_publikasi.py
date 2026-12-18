"""Uji UI SIRISMA · Kinerja Publikasi (Chrome headless) terhadap emulator PostgREST lokal (DB uji db_publikasi.sh).
Alur: pejabat HST (menu, rekap 2026 = hitungan DB, ganti tahun, Scholar, tooltip, PNG/CSV, per dosen + rincian, daftar karya + cari,
skor SINTA + pembanding prodi, tanpa tab Sumber data, cetak) → dosen biasa DAT (tanpa menu, dialihkan) → superadmin (token,
ambil data sekarang, ubah identitas peneliti, koreksi karya) → ponsel 390 px.
Jalankan: tests/uji_ui_publikasi.sh
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

ROOT = "http://localhost:8787/"
BASE = ROOT + "sirisma/"
OUT = "/home/claude/shots_pub/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []
TH = 2026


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


def page_as(browser, email, nama, w=1366, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); sessionStorage.removeItem('sirisma.pub'); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.add_init_script("window.print = () => { window.__dicetak = true; };")
    ctx.route("**/*", lambda r: r.continue_() if r.request.url.startswith("http://localhost") else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/sirisma/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{email}] {r.status}: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(250); p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000); p.wait_for_timeout(300)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    p.wait_for_timeout(900)
    return t


def go(p, hash_):
    p.evaluate(f"location.hash = {json.dumps(hash_)}"); ready(p)


def tab(p, nama):
    p.click(f".pub-root .tabs button[data-tab='{nama}']"); p.wait_for_timeout(300)


def tile(p, label):
    return p.locator(".pub-stats .stat", has_text=label).first.locator("b").inner_text()


def harapan(tahun, scholar=False):
    """Hitungan referensi langsung dari DB (aturan sama dengan JS): karya tahun itu, ada dosen tidak ditolak, tidak disembunyikan,
    Scholar-saja dikecualikan, + artikel SIRISMA terbit yang tidak ditemukan di sumber lain."""
    k = db("""select count(*) from sirisma.pub_karya k where coalesce((k.koreksi->>'tahun')::int, k.tahun) = %s and not k.disembunyikan
              and exists (select 1 from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and not kd.ditolak)
              and (%s or not (k.sumber <@ array['scholar','impor_scholar']))""", tahun, scholar)[0][0]
    s = db("""select count(*) from sirisma.artikel a where a.terbit and a.tahun = %s and not exists (select 1 from sirisma.pub_karya k
              where not k.disembunyikan and ((private.pub_doi_dari_url(a.url_publikasi) is not null and k.doi = private.pub_doi_dari_url(a.url_publikasi))
              or k.judul_norm = private.pub_norm(a.judul)))""", tahun)[0][0]
    return k + s


with sync_playwright() as pw:
    br = pw.chromium.launch(args=["--no-sandbox"])
    try:
        # ================= 1. pejabat (Kaprodi S1 di DB uji)
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE); ready(p)
        cek(p.locator("#mainNav > a", has_text="Kinerja Publikasi").count() == 1, "pejabat: menu Kinerja Publikasi tampil")
        p.click("#mainNav a:has-text('Kinerja Publikasi')"); ready(p)
        p.wait_for_selector(".pub-root .pub-stats", timeout=15000)
        cek(p.locator(".pub-root h1").inner_text() == f"Publikasi Dosen {TH}", "hero: Publikasi Dosen 2026")
        cek(p.locator(".pub-status").count() == 1 and "spreadsheet lama" in p.locator(".pub-status").inner_text(), "status: data masih dari spreadsheet (belum ada putaran GAS)")
        exp = harapan(TH)
        cek(tile(p, f"Total karya {TH}") == str(exp), f"total karya {TH} = hitungan DB ({exp})")
        cek(p.locator(".pub-root .tabs button[data-tab='sumber']").count() == 0, "pejabat: tanpa tab Sumber data")
        cek("Tambahan dari SIRISMA" in p.locator(".pub-stats").inner_text() and tile(p, "Tambahan dari SIRISMA") == "4", "ubin tambahan dari SIRISMA = 4")
        shot(p, "1_rekap_2026")
        # tooltip
        g = p.locator("[data-kartu='kat'] svg .eks-hit").first
        g.hover(); p.wait_for_timeout(200)
        cek(p.locator(".eks-tip").is_visible() and "karya" in p.locator(".eks-tip").inner_text(), "tooltip grafik kategori")
        # PNG & CSV
        with p.expect_download() as d:
            p.click("[data-kartu='kat'] button:has-text('Unduh PNG')")
        cek(d.value.suggested_filename == f"rekap-publikasi-{TH}.png", "Unduh PNG rekap per kategori")
        with p.expect_download() as d:
            p.click("[data-kartu='tren'] button:has-text('CSV')")
        isi = open(d.value.path(), encoding="utf-8-sig").read().splitlines()
        cek(isi[0].startswith("Tahun,Jurnal internasional") and len(isi) >= 6, "CSV tren per tahun")
        p.click("[data-kartu='kat'] button:has-text('Lihat tabel')"); p.wait_for_timeout(200)
        cek(p.locator("[data-kartu='kat'] tr.total td").nth(1).inner_text() == str(exp), "tabel rekap: baris total = total karya")
        # ganti tahun & Scholar
        p.click(".pub-root .hero .seg button:has-text('2025')"); p.wait_for_timeout(500)
        cek(p.locator(".pub-root h1").inner_text() == "Publikasi Dosen 2025" and tile(p, "Total karya 2025") == str(harapan(2025)), "ganti tahun 2025: total sesuai DB")
        p.check(".pub-root .filters input[type=checkbox]"); p.wait_for_timeout(400)
        cek(tile(p, "Total karya 2025") == str(harapan(2025, True)), "Sertakan temuan Scholar: total bertambah sesuai DB")
        p.uncheck(".pub-root .filters input[type=checkbox]"); p.wait_for_timeout(300)
        p.select_option(".pub-root .pub-tahun-lain", "2019"); ready(p); p.wait_for_selector(".pub-stats")
        cek(p.locator(".pub-root h1").inner_text() == "Publikasi Dosen 2019" and tile(p, "Total karya 2019") == str(harapan(2019)), "tahun lama (2019) memuat ulang rentang data")
        p.click(".pub-root .hero .seg button:has-text('2026')"); p.wait_for_timeout(500)
        # filter KBK
        p.select_option(".pub-root .filters select >> nth=0", "Geodesi"); p.wait_for_timeout(300)
        cek(int(tile(p, f"Total karya {TH}")) < exp, "filter KBK Geodesi mengurangi total")
        p.select_option(".pub-root .filters select >> nth=0", ""); p.wait_for_timeout(300)
        # per dosen
        tab(p, "dosen")
        n_dosen = db("select count(*) from core.dosen d join core.orang o on o.id = d.orang_id left join sirisma.pub_dosen pd on pd.orang_id = o.id where pd.orang_id is not null or (o.aktif and d.status in ('Aktif','','Tugas Belajar'))")[0][0]
        cek(p.locator("[data-kartu='dosen'] svg g.eks-hit").count() == n_dosen and p.locator(".pub-tabel-dosen tbody tr").count() == n_dosen, f"per dosen: {n_dosen} dosen di grafik & tabel")
        cascade_dosen = db("select count(*) from sirisma.pub_karya_dosen kd join sirisma.pub_karya k on k.id = kd.karya_id where k.scopus_eid = '2-s2.0-105030691813'")[0][0]
        p.locator(".pub-tabel-dosen tbody tr", has_text="CLV").click(); p.wait_for_selector("#dialogBesar[open]")
        cek("Calvin Wijaya" in p.locator("#dialogBesar h2").inner_text() and "CASCADE-3D" in p.locator("#dialogBesar").inner_text(), "rincian dosen CLV: karya 2026 memuat CASCADE-3D")
        cek(p.locator("#dialogBesar a", has_text="SINTA").count() == 1, "rincian dosen: tautan profil SINTA")
        shot(p, "2_rincian_dosen", False)
        p.click("#dialogBesar .dlg-x")
        # daftar karya
        tab(p, "karya")
        p.fill(".pub-cari input", "CASCADE"); p.wait_for_timeout(700)
        cek(p.locator(".pub-root .pub-list .pub-item").count() == 1, "daftar karya: cari CASCADE → 1")
        it = p.locator(".pub-root .pub-list .pub-item").first
        cek("Internasional Q1" in it.inner_text() and "Top 10%" in it.inner_text() and it.locator(".pub-dosen").inner_text().count(",") == cascade_dosen - 1, "item: Q1, Top 10%, kode semua dosen")
        cek(it.locator("a").get_attribute("href") == "https://doi.org/10.1109/jstars.2026.3663677", "item: tautan DOI")
        cek(p.locator(".pub-root .pub-item button:has-text('Koreksi')").count() == 0, "pejabat: tanpa tombol Koreksi")
        p.fill(".pub-cari input", ""); p.wait_for_timeout(700)
        p.select_option(".pub-filter-karya select >> nth=1", "sirisma"); p.wait_for_timeout(300)
        cek(p.locator(".pub-root .pub-list .pub-item").count() == 4 and p.locator(".pub-root .pub-item .badge", has_text="Tambahan dari SIRISMA").count() == 4, "filter sumber SIRISMA → 4 tambahan")
        p.select_option(".pub-filter-karya select >> nth=1", ""); p.wait_for_timeout(300)
        with p.expect_download() as d:
            p.click("button:has-text('Unduh CSV')")
        cek(len(open(d.value.path(), encoding="utf-8-sig").read().splitlines()) == exp + 1, "CSV daftar karya = total + header")
        shot(p, "3_daftar_karya")
        # skor SINTA
        tab(p, "sinta")
        cek(p.locator("[data-kartu='sintadosen'] svg g.eks-hit").count() == 25, "skor SINTA: 25 dosen")
        cek(p.locator("[data-kartu='sintaprodi'] svg g.eks-sorot").count() == 1 and "UGM peringkat" in p.locator("[data-kartu='sintaprodi']").inner_text(), "pembanding prodi: UGM disorot + peringkat")
        p.click("[data-kartu='sintaprodi'] .eks-seg button:has-text('S2')"); p.wait_for_timeout(300)
        cek("prodi S2" in p.locator("[data-kartu='sintaprodi'] h3").inner_text(), "pembanding prodi S2")
        shot(p, "4_skor_sinta")
        # cetak
        p.click(".pub-root .filters button:has-text('Cetak rekap')"); p.wait_for_timeout(400)
        cek(p.evaluate("window.__dicetak === true") and p.locator(".pub-root .tabs button.active").get_attribute("data-tab") == "rekap", "Cetak rekap: pindah ke tab rekap lalu print()")
        p.context.close()

        # ================= 2. dosen biasa
        p = page_as(br, "dediatunggal@ugm.ac.id", "Dedi Atunggal")
        p.goto(BASE); ready(p)
        cek(p.locator("#mainNav a", has_text="Kinerja Publikasi").count() == 0, "dosen biasa: tanpa menu Kinerja Publikasi")
        go(p, "#/publikasi")
        cek(p.url.endswith("#/") and p.locator(".pub-root").count() == 0, "dosen biasa: #/publikasi dialihkan ke beranda")
        p.context.close()

        # ================= 3. superadmin
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        p.goto(BASE + "#/publikasi"); ready(p); p.wait_for_selector(".pub-stats")
        tab(p, "sumber")
        cek(p.locator("button:has-text('Ambil data sekarang')").is_disabled(), "tanpa token: Ambil data sekarang nonaktif")
        p.click("button:has-text('Buat token GAS')"); p.wait_for_selector("#dialog[open]"); p.click("#dialog .btn-primary")
        p.wait_for_selector("#dialog[open] input[readonly]")
        tok = p.locator("#dialog input[readonly]").input_value()
        cek(tok.startswith("pub_") and len(tok) == 68, "token GAS ditampilkan sekali")
        p.click("#dialog button:has-text('Selesai')"); ready(p); p.wait_for_selector(".pub-kv"); p.wait_for_timeout(300)
        cek(p.locator(".pub-root .tabs button.active").get_attribute("data-tab") == "sumber" and "ada (dibuat" in p.locator(".pub-kv").inner_text(), "status token: ada")
        p.click("button:has-text('Ambil data sekarang')")
        cek("15 menit" in toast(p), "Ambil data sekarang → permintaan terkirim")
        cek(db("select diminta_oleh from private.pub_gerbang")[0][0] == "calvin.wijaya@mail.ugm.ac.id", "DB: permintaan tercatat")
        cek(p.locator("button:has-text('Menunggu GAS')").count() == 1, "tombol menjadi Menunggu GAS…")
        p.select_option(".pub-kv + .actions select", "2021"); toast(p); ready(p); p.wait_for_selector(".pub-kv")
        cek(db("select tahun_mulai from private.pub_gerbang")[0][0] == 2021, "tahun mulai diatur 2021")
        cek(p.locator(".eks-data tbody tr").count() >= 26, "riwayat pengambilan + tabel identitas dosen")
        p.locator("tr", has_text="CLV").locator("button:has-text('Ubah')").click(); p.wait_for_selector("#dialogBesar[open] form")
        p.fill("#dialogBesar input[name=orcid]", "0000-0002-1825-009X")
        p.fill("#dialogBesar input[name=id_scopus]", "58730229200, 12345678")
        p.click("#dialogBesar button:has-text('Simpan')")
        cek("disimpan" in toast(p), "ubah identitas peneliti CLV")
        cek(db("select orcid || ' ' || array_to_string(id_scopus, ',') from sirisma.pub_dosen where orang_id = (select orang_id from core.dosen where kode_dosen='CLV')")[0][0]
            == "0000-0002-1825-009X 12345678,58730229200", "DB: ORCID & 2 ID Scopus")
        shot(p, "5_sumber_data")
        tab(p, "karya")
        p.fill(".pub-cari input", "CASCADE"); p.wait_for_timeout(700)
        p.click(".pub-root .pub-item button:has-text('Koreksi')"); p.wait_for_selector("#dialogBesar[open] form")
        p.select_option("#dialogBesar select[name=peringkat]", "q2")
        p.locator("#dialogBesar input[name=dosen]").first.uncheck()
        p.click("#dialogBesar button:has-text('Simpan koreksi')")
        cek("disimpan" in toast(p), "koreksi karya tersimpan")
        ready(p); p.wait_for_selector(".pub-filter-karya"); p.wait_for_timeout(300)
        p.fill(".pub-cari input", "CASCADE"); p.wait_for_timeout(700)
        it = p.locator(".pub-root .pub-list .pub-item").first
        cek("Internasional Q2" in it.inner_text() and "Dikoreksi" in it.inner_text() and it.locator(".pub-dosen").inner_text().count(",") == cascade_dosen - 2,
            "koreksi tampil: Q2, bertanda Dikoreksi, satu dosen dilepas")
        cek(db("select koreksi->>'peringkat' from sirisma.pub_karya where scopus_eid = '2-s2.0-105030691813'")[0][0] == "q2", "DB: koreksi q2")
        p.context.close()

        # ================= 3b. menu atas tanpa geser horizontal (dropdown "Lainnya")
        for w in (1366, 900, 390):
            p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya", w, 800)
            p.goto(BASE + "#/publikasi"); ready(p); p.wait_for_timeout(400)
            info = p.evaluate("""() => { const n = document.getElementById('mainNav'), l = n.querySelector('.nav-lain');
              return { sw: n.scrollWidth, cw: n.clientWidth, lain: !l.hidden, aktif: !!n.querySelector(':scope > a.active:not([hidden])'),
                       menu: n.querySelectorAll('.nav-lain-menu a').length, total: n.querySelectorAll(':scope > a').length,
                       tampil: n.querySelectorAll(':scope > a:not([hidden])').length } }""")
            cek(info["sw"] <= info["cw"] + 1 and info["aktif"] and info["menu"] + info["tampil"] == info["total"],
                f"{w} px: menu atas tanpa geser horizontal, menu aktif tampil, sisanya di Lainnya ({info['menu']})")
            if info["lain"]:
                p.click("#mainNav .nav-lain-btn"); p.wait_for_timeout(150)
                item = p.locator("#mainNav .nav-lain-menu a").last
                href = item.get_attribute("href"); item.click(); ready(p)
                cek(p.url.endswith(href) and p.locator("#mainNav > a.active:not([hidden])").count() == 1 and not p.locator("#mainNav .nav-lain-menu").is_visible(),
                    f"{w} px: pilih item Lainnya → pindah halaman, menu tertutup, halaman aktif tampil di bar")
            p.context.close()

        # ================= 4. ponsel
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta", 390, 844)
        p.goto(BASE + "#/publikasi"); ready(p); p.wait_for_selector(".pub-stats")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel 390 px: rekap tanpa geser horizontal")
        shot(p, "6_ponsel_rekap")
        tab(p, "dosen")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel 390 px: per dosen tanpa geser horizontal halaman")
        p.context.close()

        # ================= 5. prosiding terbit di SIRISMA terhitung (judul sama dengan karya Scholar-saja) + data dimuat ulang
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE + "#/publikasi"); ready(p); p.wait_for_selector(".pub-stats")
        tab(p, "dosen")
        sel = lambda: p.locator(".pub-tabel-dosen tbody tr", has_text="CLV").locator("td").nth(10).inner_text()
        pros0 = sel()
        go(p, "#/monitor")
        db("""update sirisma.artikel set judul = (select judul from sirisma.pub_karya where judul like 'Performance Analysis of Point Cloud Classification Techniques%%'),
              status = 'published', tanggal_terbit = date '2026-11-20' where kode_lama = 'PROSIDING_INTERNASIONAL_0004'""")
        p.click("#mainNav a:has-text('Kinerja Publikasi')") if p.locator("#mainNav > a:not([hidden])", has_text="Kinerja Publikasi").count() else go(p, "#/publikasi")
        ready(p); p.wait_for_selector(".pub-tabel-dosen")
        cek(sel() == str(int(pros0) + 1), f"prosiding CLV terbit di SIRISMA langsung terhitung saat menu dibuka lagi ({pros0} → {sel()})")
        tab(p, "karya"); p.fill(".pub-cari input", "Performance Analysis of Point Cloud"); p.wait_for_timeout(700)
        it = p.locator(".pub-root .pub-list .pub-item").first
        cek("Prosiding internasional" in it.inner_text() and "Tercatat di SIRISMA" in it.inner_text(), "karya tampil sebagai prosiding internasional, bertanda Tercatat di SIRISMA")
        p.context.close()
    finally:
        br.close()

if errors:
    print("\nERROR KONSOL/HALAMAN:"); [print(" ", e) for e in errors]
    raise SystemExit(1)
print(f"\n{len(ok)} pemeriksaan lulus\nSEMUA UJI UI PUBLIKASI LULUS")
