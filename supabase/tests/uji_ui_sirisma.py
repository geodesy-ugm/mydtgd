"""Uji UI SIRISMA v2 + endorse SIPINTAS (Chrome headless) terhadap emulator PostgREST lokal.
Alur: dosen CPT (beranda, monitor, tambah artikel dengan dosen/mahasiswa/eksternal + urutan + corresponding, pratinjau skor,
perbarui status → Published → Artikel Terbit) → TAD (penulis: bisa ubah, tidak bisa hapus) → HST (tidak melihat, hub hanya-baca)
→ pejabat HST? (herisutanta = Kaprodi S1 di DB uji: matriks kontribusi) → superadmin (Kelola, tambah jurnal hub, pratinjau dosen)
→ mahasiswa (tanpa akses) → tanpa sesi → home.html lama → ponsel → SIPINTAS: endorse skripsi (Riwayat & BA) dan tesis.
Jalankan: tests/uji_ui_sirisma.sh
"""
import base64, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

ROOT = "http://localhost:8787/"
BASE = ROOT + "sirisma/"
OUT = "/home/claude/shots_sir/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []
JUDUL = "Uji UI SIRISMA: Pemantauan Deformasi dengan GNSS Murah"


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
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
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
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000); p.wait_for_timeout(250)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    p.wait_for_timeout(900)   # data dimuat ulang & halaman digambar ulang setelah toast
    return t


def titik_irisan(p, idx=0):
    """Koordinat layar di tengah busur irisan donut ke-idx (lingkaran berlubang: tengah kotak bukan di garis)."""
    return p.evaluate("""(i) => { const c = document.querySelectorAll('.donut svg .seg')[i];
      const K = c.getTotalLength(), da = c.getAttribute('stroke-dasharray').split(' ').map(Number), off = -Number(c.getAttribute('stroke-dashoffset'));
      const pt = c.getPointAtLength((off + da[0] / 2) % K).matrixTransform(c.getScreenCTM()); return [pt.x, pt.y]; }""", idx)

def go(p, hash_):
    p.evaluate(f"location.hash = {json.dumps(hash_)}"); ready(p)


def kartu(p, judul):
    return p.locator("article.art", has_text=judul)


with sync_playwright() as pw:
    br = pw.chromium.launch()
    try:
        # ================= 1. Dosen CPT
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
        p.goto(BASE); ready(p)
        cek(p.locator("h1", has_text="Selamat datang, Cecep").count() == 1, "CPT: beranda tanpa login ulang (sesi portal)")
        cek(p.locator(".prodi-card").count() == 4 and "10.257" in p.locator(".prodi-card").nth(1).inner_text(), "beranda: 4 kartu skor SINTA (S1 = 10.257)")
        cek(p.locator("#mainNav a", has_text="Kelola").count() == 0, "dosen: tanpa menu Kelola")
        cek(p.locator("text=Matriks kontribusi dosen").count() == 0, "dosen: tanpa matriks kontribusi departemen")
        cek(p.locator("text=Kontribusi saya").count() == 1, "dosen: kartu Kontribusi saya")
        p.locator(".prodi-card").nth(1).click(); p.wait_for_selector("#dialogBesar[open] table")
        cek("bobot" in p.locator("#dialogBesar").inner_text().lower() and p.locator("#dialogBesar tbody tr").count() >= 1, "kartu S1 → rincian Metrics Score (indeksasi × bobot)")
        p.click("#dialogBesar .dlg-foot button:has-text('Tutup')")
        shot(p, "1_cpt_beranda")
        # grafik interaktif: donut Keterlibatan mahasiswa, bar Status/Indeksasi, kolom per bulan
        donut = p.locator(".card:has(h2:has-text('Keterlibatan mahasiswa'))")
        pusat0 = donut.locator(".pusat").inner_text()
        donut.scroll_into_view_if_needed(); x, y = titik_irisan(p, 0)
        cek(p.evaluate("([x, y]) => document.elementFromPoint(x, y).classList.contains('seg')", [x, y]), "donut: irisan dapat dijangkau kursor (teks tengah tidak menghalangi)")
        p.mouse.move(x, y); p.wait_for_timeout(200)
        tip = p.locator("#tip")
        cek(tip.is_visible() and "Porsi" in tip.inner_text() and "%" in tip.inner_text(), "donut: arahkan kursor ke irisan → tooltip Jumlah/Porsi")
        cek(donut.locator("svg.fokus").count() == 1 and donut.locator("svg .seg.on").count() == 1 and donut.locator(".legend .lg.on").count() == 1, "donut: irisan + legenda tersorot, irisan lain diredupkan")
        cek(donut.locator(".pusat").inner_text() != pusat0 and "%" in donut.locator(".pusat").inner_text(), "donut: angka tengah berganti ke irisan yang disorot")
        shot(p, "1_cpt_donut_hover", full=False)
        p.mouse.move(5, 5); p.wait_for_timeout(200)
        cek(not tip.is_visible() and donut.locator("svg.fokus").count() == 0 and donut.locator(".pusat").inner_text() == pusat0, "donut: kursor keluar → tooltip hilang, sorotan lepas")
        donut.locator(".legend .lg:not(.nol)").first.hover(); p.wait_for_timeout(200)
        cek(tip.is_visible() and donut.locator("svg .seg.on").count() == 1, "donut: arahkan kursor ke legenda → irisan terkait tersorot")
        p.locator(".card:has(h2:has-text('Status artikel')) .brow").first.hover(); p.wait_for_timeout(200)
        cek(tip.is_visible() and "dari seluruh baris" in tip.inner_text() and p.locator(".blist.interaktif.fokus .brow.on").count() == 1, "bar Status artikel: tooltip + baris tersorot")
        kol = p.locator("svg.vbar.interaktif g.kol")
        cek(kol.count() == 12, "kolom per bulan: 12 grup interaktif")
        kol.nth(0).hover(); p.wait_for_timeout(200)
        cek(tip.is_visible() and "Total" in tip.inner_text() and p.locator("svg.vbar.interaktif.fokus g.kol.on").count() == 1, "kolom per bulan: tooltip rincian + kolom tersorot")
        p.mouse.move(5, 5); p.wait_for_timeout(150)
        go(p, "#/monitor")
        cek(p.locator("article.art").count() == 5, "monitor: 5 kartu per halaman")
        p.fill(".filters input[type=search]", "Pekalongan"); p.wait_for_timeout(400)
        cek(p.locator("article.art").count() == 1 and p.locator("article.art .sumber-badge").count() == 1, "monitor: cari + lencana Endorse skripsi")
        p.fill(".filters input[type=search]", ""); p.wait_for_timeout(400)
        # tambah artikel
        p.click("button:has-text('Tambah artikel')")
        p.wait_for_selector("#dialogBesar[open] #f-judul")
        p.fill("#f-judul", JUDUL)
        p.select_option("#f-ind", "q2")
        p.fill("input[list=dl-dosen]", "TAD — Trias Aditya"); p.dispatch_event("input[list=dl-dosen]", "change")
        p.fill("input[aria-label='Cari mahasiswa']", "Nadia Safa"); p.wait_for_selector(".sug button", timeout=5000)
        p.locator(".sug button").first.click()
        p.click("button:has-text('Penulis eksternal')")
        p.fill(".pen-row:nth-child(4) input[placeholder='Nama penulis eksternal']", "Jen-Yu Han")
        p.fill(".pen-row:nth-child(4) input[placeholder='Institusi / afiliasi']", "National Taiwan University")
        cek(p.locator(".pen-row").count() == 4, "form: 4 penulis (CPT, TAD, mahasiswa, eksternal)")
        prev = p.locator(".skor-prev").inner_text()
        cek("CPT" in prev and "+22" in prev and "TAD" in prev and "+14" in prev, "pratinjau skor: CPT first +22, TAD member +14 (Q2)")
        p.locator(".pen-row").nth(1).locator("button[aria-label=Naikkan]").click()          # TAD jadi penulis pertama
        p.locator(".pen-row").nth(1).locator(".pen-kor input").check()                       # CPT corresponding
        prev = p.locator(".skor-prev").inner_text()
        cek("First author" in prev and "Member author" in prev and "+14" in prev and "S1 +24" in prev and "S3 +24" in prev, "pratinjau: TAD first +22, CPT corresponding = member +14; skor prodi S1 +24 & S3 +24 (bobot Q2)")
        shot(p, "2_cpt_form")
        p.click("#dialogBesar .dlg-foot button:has-text('Simpan artikel')")
        cek("tersimpan" in toast(p), "artikel baru tersimpan")
        r = db("select string_agg(coalesce(d.kode_dosen, p.jenis) || case when p.korespondensi then '*' else '' end, ',' order by p.urutan) "
               "from sirisma.penulis p join sirisma.artikel a on a.id = p.artikel_id left join core.dosen d on d.orang_id = p.orang_id where a.judul = %s", JUDUL)
        cek(r[0][0] == "TAD,CPT*,mahasiswa,eksternal", "DB: urutan penulis TAD, CPT*, mahasiswa, eksternal")
        cek(kartu(p, JUDUL).count() == 1 and "Skor pribadi +14" in kartu(p, JUDUL).inner_text(), "kartu baru di Monitor dengan skor saya")
        # perbarui status → published
        kartu(p, JUDUL).locator("button:has-text('Perbarui status')").click()
        p.select_option("#st-status", "submitted"); p.click("button:has-text('Simpan status')")
        cek("Submitted" in toast(p), "status → Submitted")
        kartu(p, JUDUL).locator("button:has-text('Perbarui status')").click()
        p.select_option("#st-status", "published"); p.click("button:has-text('Simpan status')")
        cek("URL" in toast(p), "Published tanpa URL ditolak di browser")
        p.fill("#st-url", "https://doi.org/10.1515/jag-2026-0999"); p.click("button:has-text('Simpan status')")
        cek("terbit" in toast(p).lower(), "status → Published")
        cek(kartu(p, JUDUL).count() == 0, "artikel terbit hilang dari Monitor")
        go(p, "#/terbit")
        cek(p.locator("table.data tbody tr", has_text=JUDUL).count() == 1, "Artikel Terbit memuat artikel baru")
        cek(db("select count(*) from sirisma.riwayat r join sirisma.artikel a on a.id = r.artikel_id where a.judul = %s", JUDUL)[0][0] == 3, "riwayat: draft → submitted → published")
        shot(p, "3_cpt_terbit")
        p.context.close()

        # ================= 2. TAD: penulis, bisa ubah, tidak bisa hapus
        p = page_as(br, "triasaditya@ugm.ac.id", "Trias Aditya")
        p.goto(BASE + "#/terbit"); ready(p)
        p.locator("table.data tbody tr", has_text=JUDUL).locator("button.linkbtn").click()
        p.wait_for_selector("#dialogBesar[open]")
        cek(p.locator("#dialogBesar .dlg-foot button:has-text('Hapus')").count() == 0 and p.locator("#dialogBesar .dlg-foot button:has-text('Ubah')").count() == 1,
            "TAD (penulis): tombol Ubah ada, Hapus tidak")
        p.click("#dialogBesar .dlg-foot button:has-text('Ubah')")
        p.wait_for_selector("#f-catatan")
        cek(p.locator("text=Hanya pemilik").count() == 1, "form TAD: keterangan hanya pemilik yang bisa menghapus")
        p.fill("#f-catatan", "Diperbarui oleh Prof. Trias")
        p.click("#dialogBesar .dlg-foot button:has-text('Simpan perubahan')")
        cek("tersimpan" in toast(p).lower(), "TAD menyimpan perubahan")
        cek(db("select catatan from sirisma.artikel where judul = %s", JUDUL)[0][0] == "Diperbarui oleh Prof. Trias", "DB: catatan dari TAD")
        p.context.close()

        # ================= 3. HST (pejabat Kaprodi S1 di DB uji): tidak melihat artikel CPT, ada matriks, hub hanya-baca
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE); ready(p)
        cek(p.locator("text=Matriks kontribusi dosen").count() == 1, "pejabat: matriks kontribusi dosen tampil")
        cek(p.locator(".filters label", has_text="KBK").count() == 1, "pejabat: filter KBK & homebase")
        go(p, "#/terbit")
        cek(p.locator("table.data tbody tr", has_text=JUDUL).count() == 0, "HST tidak melihat artikel yang tidak memuat namanya")
        go(p, "#/hub")
        cek(p.locator("button:has-text('Tambah jurnal')").count() == 0 and p.locator("table.hub tbody tr").count() == 144, "hub dosen: 144 jurnal, tanpa tombol admin")
        p.select_option(".filters select >> nth=1", "Q1"); p.wait_for_timeout(200)
        cek(0 < p.locator("table.hub tbody tr").count() < 144, "hub: filter indeksasi Q1")
        p.context.close()

        # ================= 4. Superadmin
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        p.goto(BASE + "#/kelola"); ready(p)
        cek(p.locator("h2", has_text="Bobot prodi, skor pribadi").count() == 1 and p.locator("h2", has_text="program studi").count() == 1, "superadmin: halaman Kelola")
        shot(p, "4_clv_kelola")
        go(p, "#/hub")
        p.click("button:has-text('Tambah jurnal')"); p.wait_for_selector("#hub-nama")
        p.fill("#hub-nama", "Jurnal Uji SIRISMA"); p.select_option("#hub-indeksasi", "Q2"); p.fill("#hub-sjr", "0,61"); p.fill("#hub-url", "https://example.org/jurnal")
        p.click("#dialogBesar .dlg-foot button:has-text('Simpan')")
        cek("Tersimpan" in toast(p), "superadmin menambah jurnal hub")
        ready(p)
        cek(p.locator("table.hub tbody tr", has_text="Jurnal Uji SIRISMA").count() == 1, "jurnal baru tampil di hub")
        go(p, "#/monitor")
        n_admin = p.locator(".pager > span").first.evaluate("e => e.firstChild.textContent")
        p.click("#userTrigger"); p.click("#btnLihatPengguna"); ready(p)
        cek(p.locator("#modeBanner").is_visible() and p.locator("#mainNav a", has_text="Kelola").count() == 0, "pratinjau dosen: banner, tanpa Kelola")
        n_dosen = p.locator(".pager > span").first.evaluate("e => e.firstChild.textContent")
        cek(n_admin != n_dosen, f"pratinjau dosen: daftar menyempit ({n_admin} → {n_dosen})")
        p.click("#btnModeKembali"); ready(p)
        cek(p.locator("#mainNav > a", has_text="Kelola").count() == 1, "kembali ke tampilan admin")
        p.context.close()

        # ================= 5. mahasiswa, tanpa sesi, tautan lama, ponsel
        mhs = db("select o.email, o.nama from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.status = 'Aktif' and o.email is not null order by m.nim limit 1")[0]
        p = page_as(br, mhs[0], mhs[1]); p.goto(BASE); ready(p)
        cek(p.locator("h2", has_text="Tidak memiliki akses").count() == 1, "mahasiswa: tidak memiliki akses")
        p.context.close()
        p = page_as(br, None, None); p.goto(BASE + "#/monitor"); p.wait_for_timeout(1500)
        cek("next=" in p.url and "/sirisma/" not in p.url.split("?")[0], "tanpa sesi → portal ?next=")
        p.context.close()
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama"); p.goto(BASE + "home.html?page=jurnalhub"); ready(p)
        cek(p.url.endswith("#/hub"), "home.html?page=jurnalhub lama → #/hub")
        p.context.close()
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama", 390, 844); p.goto(BASE); ready(p)
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel 390 px: tanpa geser horizontal (beranda)")
        shot(p, "5_ponsel_beranda")
        # sentuh: ketuk irisan → tooltip; ketuk di luar → tutup
        p.locator(".donut").scroll_into_view_if_needed(); p.wait_for_timeout(700); x, y = titik_irisan(p, 0)
        p.evaluate("""([x, y]) => document.elementFromPoint(x, y).dispatchEvent(new PointerEvent('pointerdown', { pointerType: 'touch', bubbles: true, clientX: x, clientY: y }))""", [x, y])
        p.wait_for_timeout(150)
        cek(p.locator("#tip").is_visible() and p.locator(".donut svg.fokus").count() == 1, "ponsel: ketuk irisan donut → tooltip + sorotan")
        cek(p.evaluate("(() => { const r = document.getElementById('tip').getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth; })()"), "ponsel: tooltip tetap di dalam layar")
        shot(p, "5_ponsel_donut_tap", full=False)
        p.evaluate("document.querySelector('h1').dispatchEvent(new PointerEvent('pointerdown', { pointerType: 'touch', bubbles: true }))")
        p.wait_for_timeout(150)
        cek(not p.locator("#tip").is_visible() and p.locator(".donut svg.fokus").count() == 0, "ponsel: ketuk di luar → tooltip tertutup")
        go(p, "#/monitor")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel 390 px: monitor tanpa geser horizontal")
        shot(p, "5_ponsel_monitor")
        p.context.close()

        # ================= 6. SIPINTAS: endorse skripsi (Riwayat) oleh pembimbing CPT
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
        p.goto(ROOT + "sipintas/#/skripsi"); p.wait_for_selector(".tabs button", timeout=20000); p.wait_for_timeout(400)
        p.click(".tabs button:has-text('Riwayat')"); p.wait_for_timeout(300)
        p.fill("input[placeholder^='Cari NIM']", "22/494787"); p.wait_for_timeout(300)
        btn = p.locator("button:has-text('Endorse skripsi')")
        cek(btn.count() == 1, "SIPINTAS riwayat: tombol Endorse skripsi untuk pembimbing (seminar akhir)")
        cek(p.locator("table tr", has_text="22/494787").filter(has_text="Proposal").locator("button:has-text('Endorse')").count() == 0, "tidak ada tombol endorse di baris proposal")
        btn.click(); p.wait_for_selector("#dialog[open]")
        p.locator("#dialog select[aria-label='Target indeksasi']").select_option("sinta2")
        shot(p, "6_sipintas_endorse_dialog", False)
        p.click("#dialog button:has-text('Endorse ke SIRISMA')")
        cek("di-endorse" in toast(p), "endorse skripsi berhasil")
        cek(p.locator("a:has-text('SIRISMA · Draft')").count() >= 1, "tombol berubah jadi tautan SIRISMA · Draft")
        r = db("select a.sumber, string_agg(coalesce(d.kode_dosen, p.jenis) || case when p.korespondensi then '*' else '' end, ',' order by p.urutan) "
               "from sirisma.artikel a join sirisma.penulis p on p.artikel_id = a.id left join core.dosen d on d.orang_id = p.orang_id "
               "join sipintas.tugas_akhir t on t.id = a.tugas_akhir_id join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '22/494787/TK/54311' group by a.sumber")
        cek(r and r[0] == ("skripsi", "mahasiswa,CPT*"), "DB: endorse skripsi → mahasiswa penulis pertama, CPT corresponding")
        # BA seminar akhir skripsi lain (CPT ketua = pembimbing)
        uj = db("select u.id from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id join core.mahasiswa m on m.orang_id = t.mahasiswa_id "
                "where m.nim = '22/504443/TK/55176' and u.tahap = 'akhir' order by u.percobaan desc limit 1")[0][0]
        p.goto(ROOT + f"sipintas/#/skripsi/ba/{uj}"); p.wait_for_selector(".scorebar", timeout=20000)
        cek(p.locator(".scorebar button:has-text('Endorse skripsi')").count() == 1, "BA seminar akhir: tombol Endorse skripsi (menggantikan tautan lama)")
        p.context.close()
        # tesis: pembimbing RAN
        p = page_as(br, "ruliandaru@ugm.ac.id", "Ruli Andaru")
        p.goto(ROOT + "sipintas/#/tesis"); p.wait_for_selector(".tabs button", timeout=20000); p.wait_for_timeout(400)
        p.click(".tabs button:has-text('Riwayat')"); p.wait_for_timeout(300)
        p.fill("input[placeholder^='Cari NIM']", "23/528953"); p.wait_for_timeout(300)
        cek(p.locator("button:has-text('Endorse tesis')").count() == 1, "SIPINTAS tesis: tombol Endorse tesis pada naskah publikasi")
        p.locator("button:has-text('Endorse tesis')").click(); p.wait_for_selector("#dialog[open]")
        p.locator("#dialog select[aria-label='Target indeksasi']").select_option("q3")
        p.click("#dialog button:has-text('Endorse ke SIRISMA')")
        cek("di-endorse" in toast(p), "endorse tesis berhasil")
        p.goto(BASE + "#/monitor"); ready(p)
        cek(p.locator("article.art .sumber-badge", has_text="Endorse tesis").count() == 1, "SIRISMA monitor RAN: artikel Endorse tesis tampil")
        shot(p, "7_ran_monitor")
        p.context.close()
    finally:
        br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("ERROR KONSOL/JARINGAN:"); print("\n".join(errors)); raise SystemExit(1)
print("SEMUA UJI UI SIRISMA LULUS")
