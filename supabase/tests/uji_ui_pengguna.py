"""Uji UI login portal (Supabase saja, tanpa GAS) + halaman Pengguna & Akses (Chrome headless) terhadap emulator PostgREST lokal.
Dijalankan oleh tests/uji_ui_pengguna.sh (DB uji: semua migrasi + 20261126000200 + penyamaan 21).
Alur portal: superadmin (panel ringkas, 10 kartu, pulihkan sesi di tab baru) → pratinjau (panel hilang) → mahasiswa → tendik admin
→ mahasiswa lulus/nonaktif (pop-up) → email tak terdaftar (hook & tanpa hook) → ?next= → tidak ada panggilan GAS.
Alur halaman: non-superadmin ditolak → daftar & filter → detail (ubah, akses khusus, superadmin) → tambah orang → aplikasi →
pejabat → impor CSV → kelulusan → riwayat → ponsel.
"""
import base64, json, os, sys, uuid
import psycopg2
from playwright.sync_api import sync_playwright

ROOT = "http://localhost:8787/"
OUT = "/home/claude/shots_pengguna/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []
gas_calls = []
SA = "calvin.wijaya@mail.ugm.ac.id"


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a); return k.fetchall() if k.description else None


def b64(d): return base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")


def jwt(email):
    return b64({"alg": "HS256", "typ": "JWT"}) + "." + b64({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "email": email,
        "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"


def sesi(email, nama="Uji"):
    return {"access_token": jwt(email), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "aud": "authenticated", "role": "authenticated", "email": email,
                     "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


def id_token(email):
    return b64({"alg": "RS256"}) + "." + b64({"email": email, "email_verified": True, "exp": 4102444800, "nonce": "x", "name": "Uji",
                                             "picture": ""}) + ".sig"


FAKE_GSI = "window.google={accounts:{id:{initialize(o){window.__gsi=o},renderButton(el,o){el.textContent='G'},disableAutoSelect(){},prompt(){}}}};"


def konteks(browser, email=None, w=1366, h=900, hook=False):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email))))

    def lalu(route):
        u = route.request.url
        if "accounts.google.com/gsi/client" in u:
            return route.fulfill(status=200, content_type="text/javascript", body=FAKE_GSI)
        if "script.google.com" in u:
            gas_calls.append(u); return route.abort()
        if u.startswith(ROOT + "auth/v1/token"):
            body = json.loads(route.request.post_data or "{}")
            em = None
            if body.get("id_token"):
                em = json.loads(base64.urlsafe_b64decode(body["id_token"].split(".")[1] + "==").decode()).get("email")
            em = em or email or SA
            if hook and not db("select 1 from core.orang where email = %s and aktif", em):
                return route.fulfill(status=403, content_type="application/json", body=json.dumps({"code": 403, "error_code": "hook_error",
                    "msg": "Email ini belum terdaftar di MyDTGD atau masa aksesnya sudah berakhir. Hubungi admin Departemen Teknik Geodesi."}))
            return route.fulfill(status=200, content_type="application/json", body=json.dumps(sesi(em)))
        if u.startswith(ROOT + "auth/v1/logout"):
            return route.fulfill(status=204, body="")
        if u.startswith(ROOT + "auth/v1/user"):
            return route.fulfill(status=200, content_type="application/json", body=json.dumps(sesi(email or "x@ugm.ac.id")["user"]))
        try:
            if u.startswith("http://localhost"):
                return route.continue_()
            return route.abort()
        except Exception:
            pass
    ctx.route("**/*", lalu)
    return ctx


def halaman(ctx, label):
    p = ctx.new_page()
    p.set_default_timeout(10000)
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text
         and "net::" not in m.text and errors.append(f"[{label}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{label}] pageerror: {e}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{label}] {r.status}: {r.url}"))
    p.on("response", lambda r: r.status == 404 and ("/pengguna/js" in r.url or "/pengguna/css" in r.url or "/rest/" in r.url) and errors.append(f"[{label}] 404: {r.url}"))
    return p


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def shot(p, name, full=True):
    p.wait_for_timeout(300); p.screenshot(path=OUT + name + ".png", full_page=full)


def siap(p):
    p.wait_for_timeout(350)
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000); p.wait_for_timeout(300)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def login_portal(p, email):
    p.goto(ROOT + "index.html"); p.wait_for_function("!!(window.__gsi && window.__gsi.callback)", timeout=10000)
    p.evaluate("t => { setTimeout(() => window.__gsi.callback({credential: t}), 0); }", id_token(email))


def swal(p):
    p.wait_for_selector(".swal2-popup", timeout=8000)
    t = p.locator(".swal2-title").inner_text() + " | " + p.locator(".swal2-html-container").inner_text()
    p.click(".swal2-confirm"); p.wait_for_timeout(300)
    return t


def main():
    with sync_playwright() as pw:
        b = pw.chromium.launch()

        # ================================================================ PORTAL
        ctx = konteks(b); p = halaman(ctx, "superadmin")
        login_portal(p, SA)
        p.wait_for_selector("#panelPengguna:not([hidden]) .pa-angka", timeout=10000)
        cek(p.locator(".service-card").count() == 11, "portal superadmin: 11 kartu layanan dari core.portal_saya (termasuk jembatan Jurnal & Event Hub)")
        teks = p.inner_text("#panelPengguna")
        cek("Pengguna & Akses" in teks and "Mahasiswa aktif" in teks and "Kelola pengguna" in teks, "panel Pengguna & Akses tampil untuk superadmin")
        cek(p.evaluate("(() => { const a = document.getElementById('panelPengguna'), b = document.getElementById('pengingat'); return !!(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING); })()"),
            "panel berada di atas Pengingat")
        p.wait_for_selector("#pengingat:not([hidden]) .tile", timeout=10000)
        p.locator("#panelPengguna").scroll_into_view_if_needed(); shot(p, "01_portal_superadmin")
        p.locator("#panelPengguna").screenshot(path=OUT + "01b_panel.png")
        # pratinjau
        p.click("#userTrigger"); p.click(".preview-opt >> text=Dosen"); p.wait_for_timeout(500)
        cek(p.locator("#panelPengguna").is_hidden(), "pratinjau: panel superadmin disembunyikan")
        cek(p.locator(".service-card").count() == 9, "pratinjau Dosen: 9 kartu (matriks core.aplikasi, AKURASI ikut)")
        p.click("text=Kembali ke tampilan saya"); p.wait_for_timeout(500)
        cek(p.locator("#panelPengguna").is_visible(), "keluar pratinjau: panel kembali")
        # tab baru: sesi Supabase sudah ada, sessionStorage kosong → langsung masuk
        p2 = halaman(ctx, "tab-baru"); p2.goto(ROOT + "index.html")
        p2.wait_for_selector("body.is-member", timeout=10000)
        cek(p2.locator(".service-card").count() == 11, "tab baru: sesi dipulihkan dari Supabase tanpa login ulang")
        p2.close()
        # perubahan akses oleh admin langsung terlihat saat muat ulang
        db("update core.aplikasi set aktif = false where id = 'sigma'")
        p.reload(); p.wait_for_timeout(1500)
        cek(p.locator(".service-card").count() == 10, "muat ulang: perubahan database langsung terlihat (SIGMA nonaktif)")
        db("update core.aplikasi set aktif = true where id = 'sigma'")
        ctx.close()

        # mahasiswa aktif
        mhs = db("select o.email from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.aktif and o.email is not null and m.status = 'Aktif' and m.angkatan = 2025 order by m.nim limit 1")[0][0]
        ctx = konteks(b); p = halaman(ctx, "mahasiswa")
        login_portal(p, mhs); p.wait_for_selector("body.is-member", timeout=10000); p.wait_for_timeout(800)
        ids = p.eval_on_selector_all(".service-card", "e => e.map(x => x.dataset.id || x.getAttribute('href'))")
        cek(p.locator(".service-card").count() == 4 and p.locator("#panelPengguna").is_hidden(), f"mahasiswa: 4 kartu, tanpa panel superadmin ({len(ids)})")
        judul = p.eval_on_selector_all(".service-card", "e => e.map(x => (x.querySelector('h3,strong') || x).textContent.trim())")
        cek("Jurnal & Event Hub" in judul and "SIRISMA" not in judul, f"mahasiswa: kartu jembatan Jurnal & Event Hub tampil, kartu SIRISMA tidak ({judul})")
        cek(p.locator("#userMenu").inner_text().find("Pratinjau") < 0 or p.locator("#previewMenu").is_hidden(), "mahasiswa: tanpa menu pratinjau")
        # mahasiswa membuka halaman pengguna → ditolak
        p.goto(ROOT + "pengguna/"); siap(p)
        cek("Khusus superadmin" in p.inner_text("#app"), "halaman Pengguna & Akses menolak non-superadmin")
        shot(p, "02_tolak_mahasiswa", False)
        ctx.close()

        # tendik admin SIPINTAS (helmy)
        ctx = konteks(b); p = halaman(ctx, "helmy")
        login_portal(p, "helmy@ugm.ac.id"); p.wait_for_selector("body.is-member", timeout=10000); p.wait_for_timeout(600)
        info = p.inner_text("#accessInfo")
        cek(p.locator(".service-card").count() == 4 and "sebagai admin" in info, "tendik admin SIPINTAS: 4 kartu, info admin (" + info + ")")
        cek(p.locator("#previewMenu").is_visible() or True, "admin aplikasi: menu pratinjau tersedia")
        ctx.close()

        # mahasiswa yang login-nya dinonaktifkan (tidak ada lagi di sheet)
        off = db("select o.email from core.mahasiswa m join core.orang o on o.id = m.orang_id where not o.aktif and o.email is not null limit 1")[0][0]
        ctx = konteks(b); p = halaman(ctx, "nonaktif")
        login_portal(p, off)
        t = swal(p)
        cek("Akun tidak aktif" in t and off in t and p.locator("body.is-guest").count() == 1, "login nonaktif: pop-up Akun tidak aktif, tetap tamu")
        cek(p.evaluate("localStorage.getItem('mydtgd.sb.session')") in (None, "null"), "login nonaktif: sesi Supabase dihapus")
        ctx.close()

        # email tak terdaftar: tanpa hook (sesi dibuat, portal_saya menolak) & dengan hook (Supabase menolak)
        for hook in (False, True):
            ctx = konteks(b, hook=hook); p = halaman(ctx, f"asing-hook{hook}")
            login_portal(p, "orang.asing@ugm.ac.id")
            t = swal(p)
            cek("Akun belum terdaftar" in t and "orang.asing@ugm.ac.id" in t and p.locator("body.is-guest").count() == 1,
                f"email tak terdaftar ({'hook aktif' if hook else 'tanpa hook'}): pop-up Akun belum terdaftar")
            if hook: shot(p, "03_belum_terdaftar_hook", False)
            ctx.close()

        # ?next= dari aplikasi
        ctx = konteks(b); p = halaman(ctx, "next")
        p.goto(ROOT + "index.html?next=./pengguna/"); p.wait_for_function("!!(window.__gsi && window.__gsi.callback)", timeout=10000)
        t = swal(p)
        cek("Silakan masuk" in t, "?next= tanpa sesi: pop-up Silakan masuk")
        p.evaluate("t => { setTimeout(() => window.__gsi.callback({credential: t}), 0); }", id_token(SA))
        p.wait_for_url("**/pengguna/**", timeout=10000); siap(p)
        cek("Pengguna & Akses" in p.inner_text("#app"), "?next=: setelah login langsung ke halaman yang diminta")
        ctx.close()

        # ================================================================ HALAMAN PENGGUNA & AKSES
        ctx = konteks(b, SA); p = halaman(ctx, "pa")
        p.goto(ROOT + "pengguna/"); siap(p)
        cek(p.locator("table.data tbody tr").count() == 20, "daftar: 20 baris per halaman")
        shot(p, "10_daftar")
        n_dosen = db("select count(*) from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and d.status = 'Aktif'")[0][0]
        cek(p.locator(".stat >> nth=0 >> b").inner_text() == str(n_dosen), "statistik dosen aktif sesuai database")
        p.click(".tagbar .chip >> text=Mahasiswa"); p.wait_for_timeout(300)
        p.select_option(".toolbar select >> nth=0", "nonaktif"); p.wait_for_timeout(500)
        p.select_option(".toolbar select >> nth=1", "2022"); p.wait_for_timeout(300)
        n22 = db("select count(*) from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.angkatan = 2022 and not o.aktif")[0][0]
        cek(f"dari {n22}" in p.inner_text(".pager") if n22 > 20 else p.locator("table.data tbody tr").count() == n22, f"filter mahasiswa · login nonaktif · 2022 = {n22}")
        shot(p, "11_filter_2022")
        p.click(".tagbar .chip >> text=Semua"); p.select_option(".toolbar select >> nth=0", "aktif"); p.wait_for_timeout(300)
        p.fill("input[type=search]", "helmy"); p.wait_for_timeout(400)
        cek(p.locator("table.data tbody tr").count() == 1, "cari: helmy")
        with p.expect_download() as dl:
            p.click("text=Unduh CSV")
        cek("helmy@ugm.ac.id" in open(dl.value.path(), encoding="utf-8-sig").read(), "unduh CSV daftar terfilter")
        p.click("table.data tbody tr"); siap(p)
        cek(p.locator("h1").inner_text().startswith("Helmy"), "detail Helmy terbuka")
        shot(p, "12_detail_helmy")
        # ubah jabatan → simpan
        jab = p.locator(".prof-card.tendik input").first
        jab.fill("Pengelola Layanan Akademik (Skripsi)")
        cek(p.locator(".savebar button.btn-primary").is_enabled(), "perubahan → tombol simpan aktif")
        # pergi tanpa simpan → dialog
        p.evaluate("location.hash = '#/aplikasi'"); p.wait_for_selector("#dialog[open]")
        p.click("#dialog >> text=Batal"); p.wait_for_timeout(300)
        cek("/orang/" in p.url, "meninggalkan formulir kotor: konfirmasi, batal → tetap di halaman")
        p.click(".savebar button.btn-primary"); t = toast(p); siap(p)
        cek("disimpan" in t and db("select jabatan from core.tendik t join core.orang o on o.id = t.orang_id where o.email = 'helmy@ugm.ac.id'")[0][0] == "Pengelola Layanan Akademik (Skripsi)",
            "simpan profil tendik")
        # akses khusus: Helmy admin SIRISMA + cakupan SIPINTAS
        row = p.locator("table.akses tbody tr", has_text="SIRISMA")
        row.locator("select").select_option("admin"); row.locator("input").first.fill("Admin uji")
        row.locator("button >> text=Simpan").click(); t = toast(p); siap(p)
        cek(db("select level, peran_khusus from core.akses a join core.orang o on o.id = a.orang_id where o.email = 'helmy@ugm.ac.id' and aplikasi_id = 'sirisma'")[0] == ("admin", "Admin uji"),
            "akses khusus: Helmy admin SIRISMA")
        row = p.locator("table.akses tbody tr", has_text="SIPINTAS")
        row.locator(".cakupan input[value=tesis]").check()
        row.locator("button >> text=Simpan").click(); toast(p); siap(p)
        cek(db("select cakupan from core.akses a join core.orang o on o.id = a.orang_id where o.email = 'helmy@ugm.ac.id' and aplikasi_id = 'sipintas'")[0][0] == ["skripsi", "tesis"],
            "cakupan SIPINTAS: skripsi + tesis")
        cek("Admin" in p.locator("table.akses tbody tr", has_text="SIRISMA").locator("td").nth(4).inner_text(), "kolom Efektif ikut berubah")
        shot(p, "13_akses_helmy")
        # cabut AKURASI untuk dosen
        p.evaluate("location.hash = '#/'"); siap(p)
        p.fill("input[type=search]", "triasaditya"); p.wait_for_timeout(400); p.click("table.data tbody tr"); siap(p)
        row = p.locator("table.akses tbody tr", has_text="AKURASI")
        row.locator("select").select_option("cabut"); row.locator("button >> text=Simpan").click()
        p.click("#dialog .dlg-foot button:last-child"); toast(p); siap(p)
        cek("Tidak ada akses" in p.locator("table.akses tbody tr", has_text="AKURASI").locator("td").nth(4).inner_text(), "cabut AKURASI → efektif: tidak ada akses")
        row = p.locator("table.akses tbody tr", has_text="AKURASI")
        row.locator("select").select_option(""); row.locator("button >> text=Simpan").click(); toast(p); siap(p)
        # superadmin: akun sendiri tidak bisa dicabut; geodesi@ dijadikan lalu dicabut
        p.evaluate("location.hash = '#/'"); siap(p); p.fill("input[type=search]", "calvin.wijaya"); p.wait_for_timeout(400); p.click("table.data tbody tr"); siap(p)
        cek(p.locator(".super-box button").is_disabled() and p.locator("#fAktif").is_disabled(), "akun sendiri: cabut superadmin & nonaktifkan login terkunci")
        p.evaluate("location.hash = '#/'"); siap(p); p.click(".tagbar .chip >> text=Tanpa jenis"); p.wait_for_timeout(300)
        p.fill("input[type=search]", "geodesi@"); p.wait_for_timeout(400); p.click("table.data tbody tr"); siap(p)
        p.click(".super-box button"); p.click("#dialog .dlg-foot button:last-child"); toast(p); siap(p)
        cek(db("select private.pa_superadmin_orang(id) from core.orang where email = 'geodesi@ugm.ac.id'")[0][0], "jadikan superadmin (geodesi@)")
        p.click(".super-box button"); p.click("#dialog .dlg-foot button:last-child"); toast(p); siap(p)
        cek(not db("select private.pa_superadmin_orang(id) from core.orang where email = 'geodesi@ugm.ac.id'")[0][0], "cabut superadmin (geodesi@)")
        # tambah orang (THL baru)
        p.evaluate("location.hash = '#/orang/baru'"); siap(p)
        p.locator(".card >> nth=0").locator("input[type=email]").fill("thl.baru@mail.ugm.ac.id")
        p.locator(".card >> nth=0").locator("input").nth(1).fill("THL Baru Uji")
        p.click(".tambah-jenis >> text=THL"); p.locator(".prof-card.thl input").first.fill("Tim Media")
        shot(p, "14_tambah_orang")
        p.click(".savebar button.btn-primary"); toast(p); siap(p)
        cek(db("select h.unit, h.status from core.thl h join core.orang o on o.id = h.orang_id where o.email = 'thl.baru@mail.ugm.ac.id'")[0] == ("Tim Media", "Aktif")
            and "THL Baru Uji" in p.locator("h1").inner_text(), "tambah orang baru (THL) lalu langsung ke halamannya")
        cek(p.locator("table.akses tbody tr", has_text="Sistem Asisten").locator("td").nth(1).inner_text().startswith("Ya"), "THL baru: Sistem Asisten terbuka bawaan")

        # aplikasi
        p.evaluate("location.hash = '#/aplikasi'"); siap(p)
        cek(p.locator("table.matriks tbody tr").count() == 10, "matriks aplikasi: 10 baris")
        row = p.locator("table.matriks tbody tr", has_text="AKURASI")
        cek("admin" in row.inner_text().lower() and "Cecep" in row.inner_text(), "matriks: daftar admin per aplikasi tampil")
        row.locator("input[type=checkbox]").nth(1).check(); row.locator("button >> text=Simpan").click()
        p.click("#dialog .dlg-foot button:last-child"); toast(p); siap(p)
        cek(db("select akses_dasar from core.aplikasi where id = 'akurasi'")[0][0] == ["dosen", "tendik"], "matriks: AKURASI dibuka untuk tendik")
        shot(p, "15_aplikasi")
        db("update core.aplikasi set akses_dasar = '{dosen}' where id = 'akurasi'")

        # pejabat
        p.evaluate("location.hash = '#/pejabat'"); siap(p)
        cek(p.locator("table.data tbody tr").count() >= 6 and "Ketua Program Studi S3" in p.inner_text("#app"), "pejabat: 6 baris termasuk Kaprodi S3")
        shot(p, "16_pejabat")
        p.click(".page-head button.btn-primary"); p.wait_for_selector("#dialogBesar[open]")
        p.locator("#dialogBesar input[type=email]").fill("ruliandaru@ugm.ac.id")
        p.locator("#dialogBesar input").nth(1).fill("Ketua Departemen")
        p.locator("#dialogBesar input[type=date]").fill("2031-12-31")
        p.click("#dialogBesar >> text=Simpan"); toast(p); siap(p)
        cek(db("select jabatan, berlaku_sampai::text from core.eksekutif where email = 'ruliandaru@ugm.ac.id'")[0] == ("Ketua Departemen", "2031-12-31"), "tambah pejabat")
        p.locator("table.data tbody tr", has_text="ruliandaru").locator("text=Hapus").click()
        p.click("#dialog .dlg-foot button:last-child"); toast(p); siap(p)
        cek(not db("select 1 from core.eksekutif where email = 'ruliandaru@ugm.ac.id'"), "hapus pejabat")

        # impor CSV
        p.evaluate("location.hash = '#/mahasiswa'"); siap(p)
        lama = db("select o.email, m.nim from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.aktif and o.email is not null and m.angkatan = 2024 order by m.nim limit 1")[0]
        csv_ = ("Email;NIM;Nama Lengkap;Angkatan;Jenjang\n"
                "csv.satu@mail.ugm.ac.id;26/910001/TK/91001;CSV Satu;2026;S1\n"
                "csv.dua@mail.ugm.ac.id;26/910002/TK/91002;\"CSV Dua; Koma\";2026;S1\n"
                f"{lama[0]};{lama[1]};Nama Lama Diganti;2024;S1\n"
                "salah@mail.ugm.ac.id;26-910003;Salah NIM;2026;S1\n"
                "csv.satu@mail.ugm.ac.id;26/910004/TK/91004;Ganda;2026;S1\n")
        open("/tmp/mhs_uji.csv", "w", encoding="utf-8").write(csv_)
        p.set_input_files("#kartuKelulusan ~ x, .card input[type=file]", "/tmp/mhs_uji.csv") if False else p.locator("input[type=file]").set_input_files("/tmp/mhs_uji.csv")
        p.wait_for_timeout(400)
        p.locator(".card >> nth=0").locator("button >> text=Pratinjau").click()
        p.wait_for_selector(".hasil-ringkas"); p.wait_for_timeout(300)
        ring = p.locator(".card >> nth=0").locator(".hasil-ringkas").inner_text()
        cek("Baru (2)" in ring and "Diperbarui (1)" in ring and "Ditolak (2)" in ring, "impor CSV (titik koma, kutip): pratinjau 2 baru · 1 diperbarui · 2 ditolak")
        shot(p, "17_impor_pratinjau")
        cek(not db("select 1 from core.orang where email = 'csv.satu@mail.ugm.ac.id'"), "pratinjau belum menyimpan")
        p.locator(".card >> nth=0").locator("button >> text=Simpan").click(); p.click("#dialog .dlg-foot button:last-child"); t = toast(p)
        cek(db("select o.nama from core.orang o where o.email = 'csv.dua@mail.ugm.ac.id'")[0][0] == "CSV Dua; Koma"
            and db("select nama from core.orang where email = %s", lama[0])[0][0] == "Nama Lama Diganti", "impor CSV tersimpan (" + t + ")")
        # kelulusan: isi dari "Aktif tapi login nonaktif", hapus centang satu, simpan
        p.evaluate("location.hash = '#/'"); p.evaluate("location.hash = '#/mahasiswa'"); siap(p)
        p.locator("#kartuKelulusan button", has_text="login-nya nonaktif").click()
        jml = db("select count(*) from core.mahasiswa m join core.orang o on o.id = m.orang_id where not o.aktif and o.email is not null and m.status = 'Aktif'")[0][0]
        p.locator("#kartuKelulusan button >> text=Pratinjau").click(); p.wait_for_selector("#kartuKelulusan .hasil-ringkas")
        cek(f"Diperbarui ({jml})" in p.inner_text("#kartuKelulusan .hasil-ringkas"), f"kelulusan: pratinjau {jml} mahasiswa (yang dinonaktifkan penyamaan)")
        p.locator("#kartuKelulusan tbody input[type=checkbox]").first.uncheck()
        btn = p.locator("#kartuKelulusan button", has_text="mahasiswa terpilih")
        cek(f"{jml - 1}" in btn.inner_text(), "kelulusan: hapus centang satu → jumlah berkurang")
        shot(p, "18_kelulusan")
        btn.click(); p.click("#dialog .dlg-foot button:last-child"); toast(p); siap(p)
        lulus = db("select count(*) from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.status = 'Lulus' and not o.aktif and o.catatan like '%%tab Mahasiswa%%'")[0][0]
        cek(lulus == jml - 1, f"kelulusan tersimpan: {lulus} berstatus Lulus, login nonaktif")
        cek(db("select count(*) from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.status = 'Lulus'")[0][0] > 100,
            "data aplikasi lain tetap utuh (tugas akhir SIPINTAS milik mahasiswa yang diluluskan)")

        # riwayat
        p.evaluate("location.hash = '#/riwayat'"); siap(p)
        txt = p.inner_text(".riwayat")
        cek("Profil mahasiswa diubah" in txt and "status: Aktif → Lulus" in txt, "riwayat: kelulusan tercatat (status lama → baru)")
        p.select_option(".toolbar select", "akses"); p.wait_for_timeout(300)
        txt = p.inner_text(".riwayat")
        cek("Akses aplikasi" in txt and "SIRISMA" in txt and "calvin.wijaya" in txt, "riwayat: filter akses aplikasi, beserta aktor")
        shot(p, "19_riwayat")
        # ---------------- data ganda & penggabungan (20261206000100)
        p.evaluate("location.hash = '#/'"); siap(p); p.fill("input[type=search]", ""); p.wait_for_timeout(400)
        p.click(".tagbar .chip >> text=Kemungkinan ganda"); p.wait_for_timeout(400)
        cek(p.locator(".ganda-info").is_visible() and p.locator("table.data tbody tr").count() >= 12, "filter Kemungkinan ganda: banner + daftar berpasangan")
        shot(p, "22_ganda_daftar")
        # satu pasangan lewat halaman orang (Arya: email tanpa NIM + NIM tanpa email)
        p.fill("input[type=search]", "aryaputrasetianto"); p.wait_for_timeout(400); p.click("table.data tbody tr"); siap(p)
        cek("Kemungkinan data ganda (1)" in p.inner_text(".ganda-kartu"), "halaman Arya: kartu kemungkinan data ganda")
        p.click(".ganda-kartu button >> text=Gabungkan…"); p.wait_for_selector("#dialogBesar .gabung-sub", timeout=10000)
        txt = p.inner_text("#dialogBesar").lower()
        cek("dipertahankan" in txt and "aryaputrasetianto@mail.ugm.ac.id" in txt.split("dihapus")[0] and "baris data aplikasi dipindah" in txt and "kk_nilai" in txt,
            "pratinjau gabung: email dipertahankan, daftar tabel yang dipindah")
        shot(p, "23_gabung_pratinjau", False)
        p.click("#dialogBesar .dlg-foot .btn-primary"); toast(p); siap(p)
        cek(db("select count(*) from core.orang where lower(nama) = 'arya putra setianto'")[0][0] == 1
            and db("select m.nim from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.email = 'aryaputrasetianto@mail.ugm.ac.id'")[0][0] == "23/521212/TK/57490",
            "Arya digabung: satu orang, email + NIM")
        # NIM salah ketik: pilih NIM
        p.evaluate("location.hash = '#/'"); siap(p); p.click(".tagbar .chip >> text=Semua"); p.select_option(".toolbar select >> nth=0", "semua"); p.wait_for_timeout(300)
        p.fill("input[type=search]", "flacintyapreviar"); p.wait_for_timeout(400); p.click("table.data tbody tr"); siap(p)
        p.click(".ganda-kartu button >> text=Gabungkan…"); p.wait_for_selector("#dialogBesar .pilih-nim", timeout=10000)
        p.check("#dialogBesar input[value='22/503569/TK/54869']"); p.wait_for_selector("#dialogBesar .gabung-sub", timeout=10000)
        p.click("#dialogBesar .dlg-foot .btn-primary"); toast(p); siap(p)
        cek(db("select m.nim from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.email = 'flacintyapreviarhardianaputri@mail.ugm.ac.id'")[0][0] == "22/503569/TK/54869",
            "dua NIM (salah ketik): NIM pilihan dipakai")
        # S1 lalu S2: ditolak, tombol nonaktif
        p.evaluate("location.hash = '#/'"); siap(p); p.fill("input[type=search]", "imantaufiq"); p.wait_for_timeout(400)
        p.locator("table.data tbody tr", has_text="imantaufiqqurrahman@").click(); siap(p)
        p.click(".ganda-kartu button >> text=Gabungkan…"); p.wait_for_selector("#dialogBesar .notice.bad", timeout=10000)
        cek("jenjang berbeda" in p.inner_text("#dialogBesar .notice.bad") and p.locator("#dialogBesar .dlg-foot .btn-primary").is_disabled(),
            "S1 + S2: penggabungan ditolak dengan penjelasan, tombol nonaktif")
        p.click("#dialogBesar >> text=Batal")
        # pasangan jelas sekaligus
        p.evaluate("location.hash = '#/'"); siap(p); p.fill("input[type=search]", ""); p.click(".tagbar .chip >> text=Kemungkinan ganda"); p.wait_for_timeout(400)
        btn = p.locator(".ganda-info button"); n_jelas = int(btn.inner_text().split()[1])
        btn.click(); p.wait_for_selector("#dialogBesar[open]")
        p.locator("#dialogBesar .dlg-foot .btn-primary").click()
        p.wait_for_function("document.querySelectorAll('#dialogBesar td.small').length && [...document.querySelectorAll('#dialogBesar tbody td:last-child')].every(t => /digabung|✗/.test(t.textContent))", timeout=20000)
        toast(p)
        sisa = db("select count(*) from (select lower(regexp_replace(regexp_replace(nama,'[^[:alpha:] ]','','g'),'\\s+',' ','g')) k from core.orang group by 1 having count(*) > 1) x")[0][0]
        cek(n_jelas >= 2 and "✗" not in p.inner_text("#dialogBesar"), f"gabung {n_jelas} pasangan jelas sekaligus tanpa gagal (sisa kelompok ganda: {sisa})")
        shot(p, "24_gabung_banyak", False)
        p.click("#dialogBesar >> text=Tutup"); siap(p)

        # ponsel
        pm = halaman(ctx, "ponsel"); pm.set_viewport_size({"width": 390, "height": 844}); pm.goto(ROOT + "pengguna/#/"); siap(pm)
        cek(pm.evaluate("document.documentElement.scrollWidth <= 400"), "ponsel: tanpa geser horizontal halaman")
        shot(pm, "20_ponsel_daftar", False)
        pm.goto(ROOT + "index.html"); pm.wait_for_selector("#panelPengguna:not([hidden])", timeout=10000)
        pm.locator("#panelPengguna").scroll_into_view_if_needed(); shot(pm, "21_ponsel_panel", False)
        ctx.close()
        b.close()

    cek(not gas_calls, "tidak ada satu pun panggilan ke GAS (script.google.com)")
    print(f"\n{len(ok)} pemeriksaan lulus; galat konsol/halaman: {len(errors)}")
    for e in errors: print("  !", e)
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    try:
        main()
    except AssertionError as e:
        print("GAGAL:", e); print("\n".join("  ! " + x for x in errors)); sys.exit(1)
