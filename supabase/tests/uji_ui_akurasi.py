"""Uji UI AKURASI v2 (Chrome headless) terhadap emulator PostgREST lokal.
Alur: dosen (beranda, simulator LAMTEK: isi nilai kuantitatif/kualitatif, NDTPS global, filter tidak mengubah total, simpan, CSV;
riwayat: muat simulasi lama → skor 399,96; IABEE: evaluasi + tarik data LAMTEK; komponen hanya-lihat; draf bertahan setelah muat ulang)
→ mahasiswa (tanpa akses) → admin cecep.pratama@ (status akreditasi, tautan bukti, grup relasi: buat/tambah/keluarkan/simpan,
prioritas, peringatan perubahan belum disimpan, hapus simulasi orang lain, pratinjau dosen) → tanpa sesi → home.html lama → ponsel.
Jalankan: tests/uji_ui_akurasi.sh
"""
import base64, json, os, uuid, sys
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/akurasi/"
OUT = "/home/claude/shots_aku/"; os.makedirs(OUT, exist_ok=True)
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


def lokal(url): return url.startswith("http://localhost")


def page_as(browser, email, nama, w=1366, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.route("**/*", lambda r: r.continue_() if lokal(r.request.url) else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/akurasi/" in r.url and "geodesi.jpg" not in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{email}] {r.status}: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(250)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000)
    p.wait_for_timeout(200)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def go(p, hash_):
    p.evaluate(f"location.hash = {json.dumps(hash_)}"); ready(p)


def total(p): return p.locator(".scorebar .skor-total b").inner_text()
def pred(p): return p.locator(".scorebar .pred-badge").inner_text()


def titik_irisan(p, box_i, seg_i):
    """Titik layar di atas cincin irisan (pusat lingkaran kosong, jadi hover biasa tidak mengenai stroke)."""
    return p.evaluate("""([bi, si]) => {
      const svg = document.querySelectorAll('.donut-box')[bi].querySelector('svg');
      const seg = svg.querySelectorAll('circle.seg')[si];
      seg.scrollIntoView({ block: 'center', behavior: 'instant' });
      const r = svg.getBoundingClientRect(), cx = r.left + r.width / 2, cy = r.top + r.height / 2, rad = r.width * 15.9155 / 42;
      for (let a = 0; a < 360; a += 3) {
        const x = cx + rad * Math.cos(a * Math.PI / 180), y = cy + rad * Math.sin(a * Math.PI / 180);
        if (document.elementFromPoint(x, y) === seg) return [x, y];
      }
      return null; }""", [box_i, seg_i])


with sync_playwright() as pw:
    br = pw.chromium.launch()
    try:
        # ================= 1. Dosen biasa
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE); ready(p)
        cek(p.locator(".akre-card").count() == 4, "dosen: 4 kartu status akreditasi")
        cek(p.locator(".akre-card h3").first.inner_text().startswith("IABEE S1"), "kartu pertama IABEE S1")
        cek(p.locator(".countdown").count() == 4, "hitung mundur tampil")
        p.locator("details.ts summary").first.click()
        cek("TS-2: 2025/2026" in p.locator("details.ts").first.inner_text(), "info TS IABEE (berakhir Mar 2029 → TS 2027/2028)")
        cek(p.locator(".donut-box").count() == 3, "3 donut proporsi indikator")
        cek("35" in p.locator(".donut-box").first.inner_text(), "donut S1: 35 indikator")
        # grafik interaktif: arahkan kursor ke irisan → tooltip + sorotan + angka tengah berganti
        d1 = p.locator(".donut-box").first
        xy = titik_irisan(p, 0, 1); p.mouse.move(xy[0] - 3, xy[1]); p.mouse.move(*xy); p.wait_for_timeout(150)
        tip = p.locator("#tip")
        cek(tip.is_visible() and "Kuantitatif · LAMTEK S1" in tip.inner_text() and "Jumlah indikator" in tip.inner_text()
            and "21" in tip.inner_text() and "Porsi skor maks." in tip.inner_text(), "hover irisan: tooltip Kuantitatif S1 (21 indikator, bobot, porsi skor)")
        cek(d1.locator("svg.fokus").count() == 1 and d1.locator("circle.seg.on").count() == 1, "hover irisan: irisan disorot, lainnya diredupkan")
        cek(d1.locator(".pusat b").inner_text() == "21" and "60%" in d1.locator(".pusat span").inner_text(), "hover irisan: angka tengah 21 · 60%")
        cek("null" not in tip.inner_text() and "undefined" not in tip.inner_text() and "NaN" not in tip.inner_text(), "tooltip tanpa null/undefined/NaN")
        p.mouse.move(5, 5); p.wait_for_timeout(150)
        cek(not tip.is_visible() and d1.locator("svg.fokus").count() == 0 and d1.locator(".pusat b").inner_text() == "35", "kursor keluar: tooltip hilang, sorotan lepas")
        p.locator(".donut-box").nth(2).locator(".legend .lg").first.hover()
        cek(tip.is_visible() and "Kualitatif · LAMTEK S3" in tip.inner_text() and p.locator(".donut-box").nth(2).locator("circle.seg.on").count() == 1, "hover legenda S3: tooltip + irisan tersorot")
        bx = tip.bounding_box()
        cek(bx["x"] >= 0 and bx["x"] + bx["width"] <= 1366, "tooltip tetap di dalam layar")
        p.mouse.move(5, 5); p.wait_for_timeout(100)
        xy = titik_irisan(p, 0, 0); p.mouse.move(*xy); p.wait_for_timeout(150); shot(p, "01b_donut_hover", full=False); p.mouse.move(5, 5)
        cek(p.locator("table.data tbody tr").count() >= 1 and "LAMTEK S1" in p.locator("table.data tbody").inner_text(), "tabel komponen prioritas berisi LAMTEK")
        cek(p.get_by_role("button", name="Ubah").count() == 0 and p.get_by_text("Atur tautan").count() == 0, "dosen: tanpa tombol admin di beranda")
        cek(p.locator("#mainNav .pill").count() == 0, "dosen: tanpa lencana Admin di menu")
        shot(p, "01_beranda_dosen")

        # --- Simulator LAMTEK S1
        go(p, "#/lamtek/S1")
        cek(p.locator("table.sim tbody tr").count() == 39, "LAMTEK S1: 39 baris indikator")
        cek(total(p) == "0,00", "total awal 0,00")
        p.fill("#gNDTPS", "10"); p.wait_for_timeout(150)
        t0 = float(total(p).replace(".", "").replace(",", "."))
        cek(t0 > 0, f"NDTPS global = 10 menghitung ulang indikator yang memakai NDTPS (perilaku lama) → {t0:.2f}")
        p.get_by_role("button", name="Isi nilai LAMTEK_S1_0008").click()
        dlg = p.locator("#dialogBesar")
        cek("Kerja Sama" in dlg.inner_text() and "Kondisi skor 4" in dlg.inner_text(), "dialog indikator: kriteria & kondisi skor 4")
        cek(dlg.locator("input[readonly]").input_value() == "10", "NDTPS diambil dari isian global")
        for v in ("N1", "N2", "N3"): dlg.get_by_label(v, exact=True).fill("10")
        cek(dlg.locator(".preview-nilai b").inner_text() == "3,00", "pratinjau nilai RK=(10+10+10)/10 → 3,00")
        dlg.locator("input[type=url]").fill("https://drive.google.com/drive/folders/bukti-kerjasama")
        dlg.get_by_role("button", name="Simpan nilai").click(); toast(p)
        row = p.locator("table.sim tbody tr[data-g='KR_S1_06']").first
        cek("3,00" in row.inner_text(), "nilai 3,00 tampil di tabel")
        t1 = float(total(p).replace(".", "").replace(",", "."))
        cek(abs((t1 - t0) - 1.77) < 0.011, f"total naik (3 + 2·II)/3 × 1,7689 ≈ 1,77 (II tetap) → {t1 - t0:.2f}")
        # kualitatif massal
        p.locator("input[type=range]").first.fill("4")
        p.get_by_role("button", name="Terapkan ke semua kualitatif").click()
        p.locator("#dialog").get_by_role("button", name="Terapkan").click(); toast(p)
        t_all = total(p)
        cek(float(t_all.replace(".", "").replace(",", ".")) > t1, f"total setelah semua kualitatif = 4 → {t_all}")
        # filter tidak mengubah total
        p.select_option("#lfTipe", "Kuantitatif"); p.wait_for_timeout(150)
        n_kuant = p.locator("table.sim tbody tr").count()
        cek(0 < n_kuant < 39 and total(p) == t_all, f"filter Kuantitatif: {n_kuant} baris, total tetap {t_all}")
        p.fill("#lfCari", "zzz-tidak-ada"); p.wait_for_timeout(150)
        cek("Tidak ada indikator" in p.locator("table.sim tbody").inner_text() and total(p) == t_all, "pencarian kosong: total tetap")
        p.get_by_role("button", name="Reset filter").click(); ready(p)
        cek(p.locator("table.sim tbody tr").count() == 39, "reset filter: 39 baris")
        p.get_by_role("button", name="Urut bobot").click(); p.wait_for_timeout(100)
        cek(p.locator("table.sim tbody tr .grp-no").first.inner_text() == "10", "urut bobot: kriteria no.10 (bobot 11,43) di atas")
        shot(p, "02_lamtek_s1_dosen")
        # CSV
        with p.expect_download() as d:
            p.get_by_role("button", name="Export CSV").click()
        isi = open(d.value.path(), encoding="utf-8-sig").read()
        cek("TOTAL SKOR SIMULASI" in isi and "LAMTEK_S1_0008" in isi and "bukti-kerjasama" in isi, "CSV LAMTEK berisi indikator, link & total")
        # simpan
        p.get_by_role("button", name="Simpan simulasi").click()
        p.locator("#dialog input").fill("Uji UI dosen S1")
        p.locator("#dialog").get_by_role("button", name="Simpan").click()
        cek("tersimpan" in toast(p), "simulasi LAMTEK S1 tersimpan")
        r = db("select total_skor, hasil, parameter, detail->'LAMTEK_S1_0008' from akurasi.simulasi where nama = 'Uji UI dosen S1'")
        cek(r and f"{float(r[0][0]):.2f}".replace(".", ",") == t_all and r[0][2]["NDTPS"] == 10 and r[0][3]["vars"]["N1"] == 10
            and r[0][3]["link"].endswith("bukti-kerjasama"), "DB: skor, NDTPS, vars & link tersimpan")
        cek("Dimuat dari simulasi" in p.locator(".sumber-sim").inner_text(), "pemberitahuan sumber simulasi")

        # --- Riwayat & muat simulasi lama (S2)
        go(p, "#/riwayat")
        cek(p.locator("table.data tbody tr").count() == 5, "riwayat: 5 simulasi")
        cek(p.locator("table.data tbody .btn-danger").count() == 1, "dosen hanya bisa menghapus simulasinya sendiri")
        p.locator("table.data tbody tr", has_text="SIM-20260501193457").get_by_role("button", name="Muat").click()
        p.wait_for_function("location.hash === '#/lamtek/S2'"); ready(p)
        cek(total(p) == "399,96" and pred(p) == "UNGGUL 5 TAHUN", "muat simulasi lama S2 → 399,96 · UNGGUL 5 TAHUN (sama dengan spreadsheet)")
        cek(p.locator("#gNDTPS").input_value() == "10" and p.locator("#gNM").input_value() == "5", "NDTPS/NM simulasi lama dipulihkan")
        cek(p.locator("table.sim tbody tr").count() == 68, "LAMTEK S2: 68 baris")
        shot(p, "03_lamtek_s2_muat")
        p.reload(); ready(p)
        cek(total(p) == "399,96" and "SIM-20260501193457" in p.locator(".sumber-sim").inner_text(), "draf bertahan setelah muat ulang halaman")
        go(p, "#/lamtek/S1")
        cek(total(p) == t_all, "draf S1 tetap terpisah dari S2")

        # --- IABEE
        go(p, "#/iabee")
        cek(p.locator("table.sim tbody tr").count() == 52, "IABEE: 52 item")
        cek(pred(p) == "BELUM ADA PENILAIAN", "prediksi IABEE awal")
        p.get_by_role("button", name="Evaluasi IABEE_S1_0001").click()
        dlg = p.locator("#dialogBesar")
        cek("Keterlibatan Pemangku Kepentingan" in dlg.locator(".lamtek-helper").inner_text(), "helper relasi LAMTEK menampilkan grup")
        dlg.get_by_role("button", name="Tarik data dari simulasi LAMTEK").click()
        dlg.locator(".lamtek-helper tr", has_text="Simulasi S2 Unggul").get_by_role("button", name="Tarik").click()
        p.wait_for_timeout(300)
        cek("[LAMTEK_S2_0008]" in dlg.locator(".lamtek-helper").inner_text() and "Nilai simulasi" in dlg.locator(".lamtek-helper").inner_text(), "data LAMTEK S2 tertarik ke dialog IABEE")
        shot(p, "04_iabee_tarik", full=False)
        dlg.locator(".acwd label", has_text="Acceptable").click()
        dlg.locator("textarea").fill("PPM sudah ditetapkan.")
        dlg.get_by_role("button", name="Simpan evaluasi").click(); toast(p)
        cek(pred(p) == "ACCREDITED – 5 YEARS (PROYEKSI)", "A → proyeksi 5 tahun")
        p.get_by_role("button", name="Evaluasi IABEE_S1_0002").click()
        p.locator("#dialogBesar .acwd label", has_text="Weakness").click()
        p.locator("#dialogBesar").get_by_role("button", name="Simpan evaluasi").click(); toast(p)
        cek(pred(p) == "ACCREDITED – 2 YEARS", "W → 2 tahun")
        p.get_by_role("button", name="Simpan simulasi").click()
        p.locator("#dialog input").fill("Uji IABEE dosen"); p.locator("#dialog").get_by_role("button", name="Simpan").click()
        cek("tersimpan" in toast(p), "simulasi IABEE tersimpan")
        cek(db("select detail->'IABEE_S1_0001'->>'deskripsi' from akurasi.simulasi where nama='Uji IABEE dosen'")[0][0] == "PPM sudah ditetapkan.", "DB: deskripsi IABEE tersimpan")
        shot(p, "05_iabee_dosen")

        # --- Komponen (hanya lihat)
        go(p, "#/komponen")
        cek(p.locator(".lane").count() == 7, "komponen: 7 grup relasi")
        cek(p.get_by_role("button", name="Buat grup").count() == 0 and p.locator(".item-x").count() == 0, "dosen: tanpa tombol kelola relasi")
        cek("Mode lihat" in p.locator(".notice").inner_text(), "pemberitahuan mode lihat")
        p.locator(".item").first.click()
        cek(p.locator("#dialogBesar select").count() == 0 and "Status prioritas" in p.locator("#dialogBesar").inner_text(), "detail komponen tanpa ubah prioritas")
        p.locator("#dialogBesar .dlg-foot").get_by_role("button", name="Tutup").click()
        p.fill("#kfCari", "LAMTEK_S2_0008"); p.wait_for_timeout(150)
        cek(p.locator(".item").count() == 1, "pencarian ID komponen")
        shot(p, "06_komponen_dosen")
        go(p, "#/ami")
        cek("Sedang disiapkan" in p.locator("#app").inner_text(), "Simulator AMI: placeholder")
        p.context.close()

        # ================= 2. Mahasiswa: tanpa akses
        p = page_as(br, "mhs.satu@mail.ugm.ac.id", "Mahasiswa Satu")
        p.goto(BASE); ready(p)
        cek("Tidak memiliki akses" in p.locator("#app").inner_text(), "mahasiswa: tidak memiliki akses")
        p.context.close()

        # ================= 3. Admin (cecep)
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
        p.goto(BASE); ready(p)
        cek(p.locator("#mainNav .pill").inner_text() == "Admin", "admin: lencana Admin di menu")
        p.locator(".akre-card", has_text="LAMTEK S2").get_by_role("button", name="Ubah").click()
        dlg = p.locator("#dialogBesar")
        dlg.locator("input[type=text]").fill("Unggul (uji)")
        dlg.get_by_role("button", name="Simpan").click(); toast(p)
        cek("UNGGUL (UJI)" in p.locator(".akre-card", has_text="LAMTEK S2").inner_text().upper(), "admin mengubah status akreditasi")
        p.locator("table.data tbody tr").first.get_by_role("button", name="Atur tautan").click()
        p.locator("#dialogBesar input[type=url]").fill("https://drive.google.com/drive/folders/data-bukti-uji")
        p.locator("#dialogBesar").get_by_role("button", name="Simpan tautan").click(); toast(p)
        cek(p.locator("table.data tbody tr").first.get_by_role("link", name="Buka data").count() == 1, "admin menyimpan tautan data bukti")
        cek(db("select count(*) from akurasi.tautan_bukti")[0][0] == 1, "DB: tautan bukti tersimpan")
        shot(p, "07_beranda_admin")

        go(p, "#/komponen")
        cek(p.get_by_role("button", name="Simpan relasi").is_disabled(), "tombol Simpan relasi nonaktif saat belum ada perubahan")
        p.get_by_role("button", name="Buat grup").click()
        p.locator("#dialogBesar input[type=text]").fill("Kurikulum dan CPL (uji)")
        p.locator("#dialogBesar select").select_option("Kualitatif")
        p.locator("#dialogBesar").get_by_role("button", name="Buat grup").click()
        cek(p.locator(".lane").count() == 8 and p.locator("#chipKotor").is_visible(), "grup baru + tanda belum disimpan")
        lane = p.locator(".lane", has_text="Kurikulum dan CPL (uji)")
        lane.locator(".kolom", has_text="LAMTEK Sarjana").get_by_role("button", name="Tambah").click()
        d2 = p.locator("#dialogBesar")
        sels = d2.locator("select")
        sels.nth(0).select_option(index=1); sels.nth(1).select_option(index=1); sels.nth(2).select_option(index=1)
        d2.get_by_role("button", name="Tambahkan komponen").click()
        cek(lane.locator(".item").count() == 1, "komponen LAMTEK S1 ditambahkan ke grup baru")
        lane.locator(".kolom", has_text="IABEE Sarjana").get_by_role("button", name="Tambah").click()
        sels = p.locator("#dialogBesar select")
        sels.nth(0).select_option(index=1); sels.nth(1).select_option(index=1); sels.nth(2).select_option(index=1)
        p.locator("#dialogBesar").get_by_role("button", name="Tambahkan komponen").click()
        g1 = p.locator(".lane").first
        n_awal = g1.locator(".item").count()
        g1.locator(".item-x").first.click()
        cek(g1.locator(".item").count() == n_awal - 1, "komponen dikeluarkan dari grup pertama")
        # peringatan saat meninggalkan halaman
        p.evaluate("location.hash = '#/'"); p.wait_for_selector("#dialog[open]")
        cek("belum disimpan" in p.locator("#dialog").inner_text(), "peringatan perubahan belum disimpan")
        p.locator("#dialog").get_by_role("button", name="Batal").click(); p.wait_for_timeout(300)
        cek(p.evaluate("location.hash") == "#/komponen" and p.locator(".lane").count() == 8, "batal → tetap di Manajemen Komponen dengan perubahan")
        shot(p, "08_komponen_admin")
        p.get_by_role("button", name="Simpan relasi").click()
        cek("tersimpan" in toast(p), "relasi tersimpan")
        r = db("select topik, tipe_dukungan, cardinality(lamtek_s1), cardinality(iabee), urutan from akurasi.relasi where topik like 'Kurikulum%%'")
        cek(r and r[0][1] == "Kualitatif" and r[0][2] == 1 and r[0][3] == 1 and r[0][4] == 8, "DB: grup baru dengan 1 LAMTEK S1 + 1 IABEE di urutan 8")
        cek(db("select cardinality(iabee)+cardinality(lamtek_s1)+cardinality(lamtek_s2)+cardinality(lamtek_s3) from akurasi.relasi where urutan=1")[0][0] == n_awal - 1, "DB: item grup pertama berkurang satu")
        cek(p.get_by_role("button", name="Simpan relasi").is_disabled(), "setelah simpan: tombol nonaktif lagi")
        # simpan dengan versi kedaluwarsa (admin lain mengubah)
        db("update akurasi.relasi set keterangan = 'diubah admin lain' where urutan = 2")
        p.locator(".lane").nth(1).locator(".item-x").first.click()
        p.get_by_role("button", name="Simpan relasi").click()
        cek("admin lain" in toast(p), "konflik versi: simpan ditolak dengan pesan jelas")
        # prioritas lewat detail
        p.evaluate("location.reload()"); ready(p)
        p.locator("#dialog").evaluate("d => d.open && d.close()")
        go(p, "#/komponen")
        p.locator(".lane").first.locator(".item").first.click()
        p.locator("#dialogBesar select").select_option("Ya")
        p.locator("#dialogBesar").get_by_role("button", name="Simpan prioritas").click(); toast(p)
        cek(p.locator(".lane").first.locator(".item").first.locator(".mark.prio").count() == 1, "admin menandai prioritas")
        # hapus simulasi orang lain
        go(p, "#/riwayat")
        cek(p.locator("table.data tbody .btn-danger").count() == p.locator("table.data tbody tr").count(), "admin bisa menghapus semua simulasi")
        p.locator("table.data tbody tr", has_text="Uji IABEE dosen").locator(".btn-danger").click()
        p.locator("#dialog").get_by_role("button", name="Hapus").click()
        cek("dihapus" in toast(p) and db("select count(*) from akurasi.simulasi where nama='Uji IABEE dosen'")[0][0] == 0, "admin menghapus simulasi dosen lain")
        # pratinjau dosen
        p.locator("#userTrigger").click(); p.locator("#btnLihatDosen").click(); ready(p)
        cek(p.locator("#modeBanner").is_visible() and p.locator("table.data tbody .btn-danger").count() == 0, "pratinjau dosen: tombol hapus milik orang lain hilang")
        go(p, "#/komponen")
        cek(p.get_by_role("button", name="Buat grup").count() == 0 and p.locator("#mainNav .pill").count() == 0, "pratinjau dosen: tanpa kontrol admin")
        p.locator("#btnModeKembali").click(); ready(p)
        cek(p.get_by_role("button", name="Buat grup").count() == 1, "kembali ke tampilan admin")
        p.context.close()

        # ================= 4. Tanpa sesi → portal
        p = page_as(br, None, None)
        p.goto(BASE + "#/lamtek/S2")
        p.wait_for_url("**/?next=*", timeout=10000)
        cek("next=.%2Fakurasi%2F" in p.url or "next=./akurasi/" in p.url, "tanpa sesi → portal ?next=./akurasi/…")
        p.context.close()

        # ================= 5. Tautan lama & ponsel
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta", 390, 844)
        p.goto(BASE + "home.html?page=simulatoriabee"); p.wait_for_url("**/akurasi/#/iabee"); ready(p)
        cek(p.locator("table.sim tbody tr").count() == 52, "home.html?page=simulatoriabee → #/iabee")
        shot(p, "09_iabee_ponsel")
        go(p, "#/")
        shot(p, "10_beranda_ponsel")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel: beranda tanpa gulir horizontal")
        xy = titik_irisan(p, 0, 0); p.wait_for_timeout(300)   # biarkan event scroll selesai sebelum mengetuk
        p.evaluate("""([x, y]) => { const el = document.elementFromPoint(x, y);
          el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerType: 'touch', clientX: x, clientY: y })); }""", xy)
        p.wait_for_timeout(150)
        cek(p.locator("#tip").is_visible() and "LAMTEK S1" in p.locator("#tip").inner_text(), "ponsel: ketuk irisan → tooltip tampil")
        tb = p.locator("#tip").bounding_box()
        cek(tb["x"] >= 0 and tb["x"] + tb["width"] <= 390, "ponsel: tooltip di dalam layar")
        shot(p, "10b_donut_ketuk_ponsel", full=False)
        p.evaluate("document.body.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerType: 'touch' }))")
        p.wait_for_timeout(100)
        cek(not p.locator("#tip").is_visible(), "ponsel: ketuk di luar → tooltip tertutup")
        p.context.close()
    except Exception as e:
        errors.append("GAGAL: " + str(e))
        try: shot(p, "zz_gagal")
        except Exception: pass
    finally:
        br.close()

print(f"\n{len(ok)} pemeriksaan UI lulus")
for e in errors: print("  ✗", e)
sys.exit(1 if errors else 0)
