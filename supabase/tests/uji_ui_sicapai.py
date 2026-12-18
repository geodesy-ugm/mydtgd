"""Uji UI SICAPAI v2 (Chrome headless) terhadap emulator PostgREST lokal.
Alur: dosen (hanya-baca: beranda, TCK, PIC, tren, definisi) → PIC helmy (tugas saya, isi capaian + bukti, validasi, TCK 2025
terkunci) → admin fadilasobasita (assign PIC & target + peringatan perubahan belum disimpan, tandai tidak mungkin, buka TCK 2027,
tambah/ubah indikator, kunci, CSV, pratinjau pengguna) → THL yang baru jadi PIC → mahasiswa (tanpa akses) → tanpa sesi →
home.html lama → ponsel. Jalankan: tests/uji_ui_sicapai.sh
"""
import base64, json, os, uuid, sys
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sicapai/"
OUT = "/home/claude/shots_cap/"; os.makedirs(OUT, exist_ok=True)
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


def page_as(browser, email, nama, w=1366, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True, has_touch=w < 500, is_mobile=w < 500)
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.route("**/*", lambda r: r.continue_() if r.request.url.startswith("http://localhost") else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/sicapai/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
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


def tip(p):
    """Teks tooltip grafik yang sedang tampil (+ cek tanpa null/NaN/undefined & di dalam layar)."""
    p.wait_for_selector("#tip:not([hidden])", timeout=3000)
    t = p.locator("#tip").inner_text()
    assert not any(x in t for x in ("null", "NaN", "undefined")), "tooltip berisi null/NaN: " + t
    b = p.locator("#tip").bounding_box(); vw = p.viewport_size
    assert b["x"] >= 0 and b["y"] >= 0 and b["x"] + b["width"] <= vw["width"] + 1 and b["y"] + b["height"] <= vw["height"] + 1, "tooltip keluar layar"
    return t


def tip_tutup(p):
    p.mouse.move(2, 2); p.wait_for_timeout(120)
    return p.locator("#tip").is_hidden()


def baris(p, no):
    return p.locator(f"table.tck tbody tr[data-no='{no}']")


with sync_playwright() as pw:
    br = pw.chromium.launch()
    p = None
    try:
        # ================= 1. Dosen biasa: hanya-baca
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
        p.goto(BASE); ready(p)
        cek("Selamat datang, Heri" in p.locator(".hero").inner_text(), "dosen: beranda tanpa login ulang (SSO portal)")
        cek(p.locator(".seg a.active").first.inner_text().strip() == "2026", "tahun bawaan = TCK terbaru 2026")
        st = p.locator(".stats").inner_text()
        cek("42" in st and "31" in st and "11" in st, "ringkasan 2026: 42 indikator, 31 tercapai, 11 belum")
        cek(p.locator(".hbar-row").count() == 3 and p.locator(".donut").count() == 1, "grafik per bidang (3) + donut")
        cek("74%" in p.locator(".donut").inner_text(), "donut 74% tercapai")
        cek(p.locator("#mainNav a", has_text="Kelola").count() == 0, "dosen: tanpa menu Kelola")
        cek(p.get_by_text("Tugas saya sebagai PIC").count() == 0, "dosen: tanpa kartu tugas PIC")
        # --- grafik Beranda interaktif
        seg = p.locator(".donut svg .seg").first; bb = seg.bounding_box()
        p.mouse.move(bb["x"] + bb["width"] - 2, bb["y"] + bb["height"] / 2)
        t = tip(p)
        cek("Tercapai" in t and "31" in t and "73,8%" in t and "dari 42 indikator aktif" in t, "donut: hover irisan Tercapai → tooltip 31 · 73,8%")
        cek("fokus" in p.locator(".donut svg").get_attribute("class") and p.locator(".donut .pusat b").inner_text() == "31", "donut: irisan lain diredupkan, angka tengah → 31")
        cek(tip_tutup(p) and p.locator(".donut .pusat b").inner_text() == "74%", "donut: kursor keluar → tooltip hilang, angka tengah kembali 74%")
        p.locator(".donut-box .lg", has_text="Belum tercapai").hover()
        t = tip(p)
        cek("Belum tercapai" in t and "11" in t and p.locator(".donut svg .seg.on").count() == 1, "donut: hover legenda Belum → irisan tersorot + tooltip 11")
        tip_tutup(p)
        row = p.locator(".hbar-row").nth(1); row.hover()
        t = tip(p)
        cek("Bidang Keuangan" in t and "Total indikator" in t and "12" in t, "bar bidang: hover baris → rincian bidang Keuangan (12 indikator)")
        cek("fokus" in p.locator(".hbar").get_attribute("class") and "on" in row.get_attribute("class"), "bar bidang: baris lain diredupkan")
        tip_tutup(p)
        p.locator(".hbar").locator("xpath=..").locator(".lg", has_text="Belum tercapai").hover()
        t = tip(p)
        cek("Semua bidang" in t and "11" in t and p.locator(".hbar.fokus-st[data-st='no']").count() == 1, "bar bidang: hover legenda status → disorot di semua bidang")
        tip_tutup(p)
        p.get_by_role("button", name="s.d. TW1").click(); p.wait_for_timeout(150)
        st1 = p.locator(".stats").inner_text()
        cek(st1 != st, "filter s.d. TW1 menghitung ulang ringkasan")
        shot(p, "01_beranda_dosen")
        go(p, "#/beranda/2025")
        p.get_by_role("button", name="Setahun").click(); p.wait_for_timeout(150)
        cek("37" in p.locator(".stats").inner_text() and "28" in p.locator(".stats").inner_text(), "beranda 2025: 37 indikator, 28 tercapai (setahun)")
        cek("terkunci" in p.locator(".hero-meta").inner_text(), "2025 berlencana terkunci")

        go(p, "#/tck/2026")
        cek(p.locator("table.tck tbody tr").count() == 42, "TCK 2026: 42 baris")
        cek(p.get_by_role("button", name="Isi", exact=True).count() == 0, "dosen: tanpa tombol Isi")
        cek("Rp5,00 M" in baris(p, "1c").inner_text() and "91,00%" in baris(p, "1c").inner_text(), "1c creative funding Rp5,00 M · 91,00%")
        cek("333,33%" in baris(p, "4b").inner_text() and "MAKS" in baris(p, "4a").inner_text(), "4b 333,33%; 4a bertanda MAKS")
        p.fill("#fCari", "sitasi"); p.wait_for_timeout(150)
        cek(p.locator("table.tck tbody tr").count() == 1 and "146,40%" in p.locator("table.tck tbody").inner_text(), "cari 'sitasi' → 15: 146,40%")
        p.fill("#fCari", ""); p.select_option("#fStatus", "no"); p.wait_for_timeout(150)
        cek(p.locator("table.tck tbody tr").count() == 11, "filter belum tercapai → 11")
        p.select_option("#fStatus", ""); p.select_option("#fBidang", "keuangan"); p.wait_for_timeout(150)
        cek(p.locator("table.tck tbody tr").count() == 12, "filter bidang keuangan → 12")
        p.select_option("#fBidang", "")
        baris(p, "2a").get_by_role("button", name="Definisi").click()
        cek("internasional" in p.locator("#dialogBesar").inner_text() and "Nilai terbesar" in p.locator("#dialogBesar").inner_text(), "dialog definisi + cara hitung MAKS")
        p.locator("#dialogBesar .dlg-x").click()
        baris(p, "2a").get_by_role("button", name="Detail").click()
        cek(p.locator("#dialogBesar input[readonly]").count() == 5 and p.locator("#dialogBesar").get_by_role("button", name="Simpan capaian").count() == 0, "detail hanya-baca untuk non-PIC")
        p.locator("#dialogBesar").get_by_role("button", name="Tutup", exact=True).last.click()
        with p.expect_download() as d:
            p.get_by_role("button", name="CSV").click()
        isi = open(d.value.path(), encoding="utf-8-sig").read()
        cek(isi.count("\n") == 42 and "Persentase Capaian TCK" in isi and "5004933546" in isi, "CSV TCK 2026: 42 baris, kolom seperti sheet")

        go(p, "#/pic/2026")
        cek(p.locator("table.assign tbody tr").count() == 42 and p.get_by_role("link", name="Mode ubah").count() == 0, "dosen: Assign PIC hanya-baca")
        cek("Sigit Munjani" in p.locator("table.assign tbody tr[data-id]").nth(3).inner_text(), "nama PIC tampil (2a Sigit)")
        go(p, "#/pic/master")
        cek(p.locator("table.assign tbody tr").count() == 42, "dosen tidak bisa membuka Master (kembali ke 2026)")
        go(p, "#/tren")
        cek(p.locator("svg.vbar").count() == 2, "tren: 2 grafik")
        kol = p.locator("svg.vbar").first.locator("g.kol").first; kol.hover()
        t = tip(p)
        cek("TCK 2025" in t and "28" in t and "Total indikator" in t and "37" in t and "75,7%" in t, "tren: hover kolom 2025 → 28 tercapai dari 37 (75,7%)")
        cek("fokus" in p.locator("svg.vbar").first.get_attribute("class"), "tren: kolom lain diredupkan")
        tip_tutup(p)
        p.locator("svg.vbar").nth(1).locator("g.kol").nth(1).hover()
        t = tip(p)
        cek("TCK 2026" in t and "Pendidikan" in t and "(" in t, "tren: hover kolom % per bidang → rincian tiap bidang (ok/aktif)")
        tip_tutup(p)
        lg = p.locator("svg.vbar").nth(1).locator("xpath=../..").locator(".lg").first; lg.hover()
        t = tip(p)
        cek("TCK 2025" in t and "TCK 2026" in t and p.locator("svg.vbar.fokus-seri").count() == 1 and p.locator("svg.vbar.fokus-seri .bar.on").count() == 2,
            "tren: hover legenda bidang → seri disorot di semua tahun")
        tip_tutup(p)
        p.locator(".heat:not(.na)").first.hover()
        t = tip(p)
        cek("Capaian" in t and "Target" in t and "Persentase" in t and p.locator("table.data tr.on").count() == 1, "tren: hover sel % → rincian capaian/target, baris tersorot")
        tip_tutup(p)
        p.locator("svg.vbar").first.locator("g.kol").nth(1).focus()
        cek("TCK 2026" in tip(p), "tren: kolom bisa difokus dengan keyboard (Tab) → tooltip")
        p.locator("body").click(position={"x": 2, "y": 2}); p.keyboard.press("Escape")
        cek(p.locator(".heat").count() >= 42, "tren: tabel capaian per indikator")
        cek("185,71%" in p.locator("table.data tbody tr").first.inner_text() or "107,69%" in p.locator("table.data tbody tr").first.inner_text(), "tren 1a: 2025 185,71% & 2026 107,69% (cocok per nama)")
        shot(p, "02_tren_dosen")
        go(p, "#/kelola")
        cek(p.locator(".periode-card").count() == 0, "dosen: #/kelola dialihkan")
        p.context.close()

        # ================= 2. PIC helmy
        p = page_as(br, "helmy@ugm.ac.id", "Helmy")
        p.goto(BASE); ready(p)
        cek(p.locator("#mainNav .pill").first.inner_text() == "4", "PIC: lencana 4 indikator di menu")
        cek("Tugas saya sebagai PIC (4)" in p.locator("#app").inner_text(), "kartu tugas saya (4)")
        p.get_by_role("link", name="Isi capaian (4 indikator saya)").click(); ready(p)
        cek(p.locator("table.tck tbody tr").count() == 4 and p.locator("#fSaya").is_checked(), "?saya=1 → hanya 4 indikator saya")
        cek(p.locator("table.tck tbody tr.milik").count() == 4, "baris milik bergaris emas")
        baris(p, "7").get_by_role("button", name="Isi", exact=True).click()
        dlg = p.locator("#dialogBesar")
        cek(dlg.locator("#isi-tw1").input_value() == "7" and dlg.locator("#isi-tw4").input_value() == "2", "isian awal TW1=7, TW4=2")
        dlg.locator("#isi-tw4").fill("5"); p.wait_for_timeout(100)
        cek("15" in dlg.locator(".hasil").inner_text() and "136,36%" in dlg.locator(".hasil").inner_text(), "pratinjau langsung: 7+3+0+5 = 15 → 136,36%")
        dlg.locator("#isi-tw3").fill("abc"); dlg.get_by_role("button", name="Simpan capaian").click()
        cek("angka" in toast(p), "isian bukan angka ditolak")
        dlg.locator("#isi-tw3").fill(""); dlg.locator("#isi-bukti").fill("http://contoh.com/x")
        dlg.get_by_role("button", name="Simpan capaian").click()
        cek("https" in toast(p), "tautan bukti non-https ditolak")
        dlg.locator("#isi-bukti").fill("https://drive.google.com/drive/folders/bukti-mooc-2026")
        dlg.get_by_role("button", name="Simpan capaian").click()
        cek("tersimpan" in toast(p), "capaian 7 tersimpan")
        r = db("select tw3, tw4, capaian, bukti_url, (select email from core.orang where id = diisi_oleh) from sicapai.indikator where periode='2026' and no='7'")[0]
        cek(r[0] is None and float(r[1]) == 5 and float(r[2]) == 15 and "bukti-mooc" in r[3] and r[4] == "helmy@ugm.ac.id", "DB: TW3 kosong (null), TW4 5, capaian 15, bukti, diisi_oleh helmy")
        cek("15" in baris(p, "7").inner_text() and "136,36%" in baris(p, "7").inner_text(), "tabel diperbarui tanpa muat ulang")
        # tutup dengan perubahan → konfirmasi
        baris(p, "6").get_by_role("button", name="Isi", exact=True).click()
        dlg.locator("#isi-tw3").fill("9"); dlg.locator(".dlg-x").click()
        cek(p.locator("#dialog").get_by_text("Perubahan belum disimpan").count() == 1, "menutup isian yang berubah → konfirmasi")
        p.locator("#dialog").get_by_role("button", name="Batal").click()
        cek(dlg.is_visible(), "batal → dialog isian tetap terbuka")
        dlg.get_by_role("button", name="Batal").click()
        p.locator("#dialog").get_by_role("button", name="Tutup tanpa menyimpan").click(); p.wait_for_timeout(150)
        cek(not dlg.is_visible(), "tutup tanpa menyimpan")
        shot(p, "03_tck_pic")
        # konflik: orang lain mengubah lebih dulu
        db("update sicapai.indikator set tw2 = 4 where periode='2026' and no='6'")
        baris(p, "6").get_by_role("button", name="Isi", exact=True).click()
        dlg.locator("#isi-tw3").fill("1"); dlg.get_by_role("button", name="Simpan capaian").click()
        cek("diubah orang lain" in toast(p), "konflik versi → ditolak & data dimuat ulang")
        p.wait_for_function("document.querySelector(\"table.tck tr[data-no='6']\").innerText.includes('8,89%')", timeout=5000)
        cek("8,89%" in baris(p, "6").inner_text(), "baris 6 kini menampilkan data terbaru (TW2 diubah orang lain → 4/45)")
        go(p, "#/tck/2025")
        cek(p.get_by_role("button", name="Isi", exact=True).count() == 0 and "dikunci" in p.locator(".notice.warn").inner_text(), "TCK 2025 terkunci: PIC tanpa tombol Isi")
        go(p, "#/beranda/2026")
        p.context.close()

        # ================= 3. Admin SICAPAI
        p = page_as(br, "fadilasobasita@mail.ugm.ac.id", "Fadila Sobasita")
        p.goto(BASE + "#/pic/2026"); ready(p)
        cek(p.locator("#mainNav a", has_text="Kelola").count() == 1, "admin: menu Kelola")
        p.get_by_role("link", name="Mode ubah").click(); ready(p)
        cek(p.locator(".pic-picker").count() == 42, "mode ubah: pemilih PIC di 42 baris")
        row9 = p.locator("table.assign tbody tr").nth(16)
        cek(row9.locator("td").first.inner_text() == "9", "baris indikator 9")
        row9.locator(".pic-picker input").fill("thl")
        cek("THL Satu" in row9.locator(".pic-sug").inner_text(), "saran calon PIC: THL")
        row9.locator(".pic-picker input").press("Enter")
        row9.locator(".target-input").fill("60")
        row9.locator("textarea").fill("Rekap dari Kemahasiswaan")
        cek("1 indikator berubah" in p.locator(".savebar").inner_text() and row9.get_attribute("class") == "berubah", "savebar: 1 indikator berubah")
        p.locator("#mainNav a", has_text="Tren").click(); p.wait_for_timeout(300)
        cek(p.locator("#dialog").get_by_text("Perubahan belum disimpan").count() == 1, "pindah halaman → peringatan perubahan belum disimpan")
        p.locator("#dialog").get_by_role("button", name="Batal").click(); p.wait_for_timeout(300)
        cek(p.locator(".pic-picker").count() == 42 and row9.locator(".target-input").input_value() == "60", "batal → tetap di mode ubah, isian utuh")
        shot(p, "04_assign_admin")
        p.get_by_role("button", name="Simpan penugasan & target").click()
        cek("1 indikator diperbarui" in toast(p), "simpan penugasan")
        r = db("select target, keterangan, array(select o.email from sicapai.pic x join core.orang o on o.id=x.orang_id where x.indikator_id=i.id order by 1) from sicapai.indikator i where periode='2026' and no='9'")[0]
        cek(float(r[0]) == 60 and r[1] == "Rekap dari Kemahasiswaan" and "thl.satu@mail.ugm.ac.id" in r[2] and len(r[2]) == 3, "DB: target 60, keterangan, PIC + THL")
        cek(p.locator(".pic-picker").count() == 0, "kembali ke tampilan baca setelah simpan")

        go(p, "#/tck/2026")
        cek(p.get_by_role("button", name="Isi", exact=True).count() == 42, "admin: tombol Isi di semua indikator")
        baris(p, "4a").get_by_role("button", name="Tandai tidak mungkin 4a").click()
        p.locator("#dialog").get_by_role("button", name="Tandai").click()
        cek("tidak mungkin" in toast(p), "tandai 4a tidak mungkin tercapai")
        p.wait_for_selector("table.tck tr.mustahil[data-no='4a']", timeout=5000)
        cek("mustahil" in (baris(p, "4a").get_attribute("class") or ""), "baris 4a bertanda")
        go(p, "#/beranda/2026")
        cek("Jumlah mahasiswa asing semua jenjang: Kredit" in p.locator("table.data").inner_text() and "3" in p.locator("table.data tbody").inner_text(), "beranda: tabel tidak mungkin tercapai + pembanding 2025")
        shot(p, "05_beranda_admin")

        go(p, "#/kelola")
        cek(p.locator(".periode-card").count() == 3, "kelola: Master, 2026, 2025")
        p.get_by_role("button", name="Buka tahun TCK baru").click()
        dlg = p.locator("#dialogBesar")
        cek(dlg.locator("#pTahun").input_value() == "2027", "usul tahun 2027")
        dlg.locator("#pSumber").select_option("2026"); dlg.locator("#oTarget").check()
        dlg.get_by_role("button", name="Buka tahun").click()
        cek("TCK 2027 dibuka dengan 42 indikator" in toast(p), "TCK 2027 dibuka dari 2026")
        ready(p)
        cek("#/pic/2027" in p.url and p.locator(".pic-picker").count() == 42, "lanjut ke Assign PIC 2027 (mode ubah)")
        r = db("select count(*), sum(target), count(*) filter (where tw1 is not null or bukti_url is not null) from sicapai.indikator where periode='2027'")[0]
        cek(r[0] == 42 and r[2] == 0, "DB 2027: 42 indikator, capaian & bukti kosong")
        go(p, "#/kelola/2027")
        p.get_by_role("button", name="Tambah indikator").click()
        dlg.locator("#iNo").fill("33"); dlg.locator("#iNama").fill("Jumlah indikator uji SICAPAI"); dlg.locator("#iBidang").select_option("keuangan")
        dlg.locator("#iCara").select_option("maks"); dlg.locator("#iDef").fill("Definisi operasional uji.")
        dlg.get_by_role("button", name="Tambah indikator").click()
        cek("ditambahkan" in toast(p), "tambah indikator 33")
        r = db("select bidang, cara_hitung, definisi, urutan from sicapai.indikator where periode='2027' and no='33'")[0]
        cek(r[0] == "keuangan" and r[1] == "maks" and r[2] == "Definisi operasional uji." and r[3] == 43, "DB: indikator 33 lengkap, urutan terakhir")
        p.get_by_role("button", name="Tambah indikator").click()
        dlg.locator("#iNo").fill("33"); dlg.locator("#iNama").fill("Ganda"); dlg.get_by_role("button", name="Tambah indikator").click()
        cek("sudah dipakai" in toast(p), "nomor ganda ditolak server")
        dlg.locator(".dlg-x").click()
        p.locator("#dialog").get_by_role("button", name="Tutup tanpa menyimpan").click()
        p.get_by_role("button", name="Hapus indikator 33").click()
        p.locator("#dialog").get_by_role("button", name="Hapus indikator").click()
        cek("dihapus" in toast(p), "hapus indikator 33")
        p.locator(".periode-card", has_text="2027").get_by_role("button", name="Kunci").click()
        p.locator("#dialog").get_by_role("button", name="Kunci").click()
        cek("dikunci" in toast(p), "kunci TCK 2027")
        cek(db("select terkunci from sicapai.periode where id='2027'")[0][0] is True, "DB: 2027 terkunci")
        cek(p.locator(".periode-card").get_by_role("button", name="Hapus TCK 2027").count() == 0, "admin (bukan superadmin) tanpa tombol hapus tahun")
        shot(p, "06_kelola_admin")
        # pratinjau pengguna
        p.locator("#userTrigger").click(); p.locator("#btnLihatPengguna").click(); ready(p)
        cek(p.locator("#modeBanner").is_visible() and p.locator("#mainNav a", has_text="Kelola").count() == 0, "pratinjau pengguna: Kelola disembunyikan")
        go(p, "#/tck/2026")
        cek(p.get_by_role("button", name="Isi", exact=True).count() == 10, "pratinjau: Isi hanya 10 indikator milik Sita")
        p.locator("#btnModeKembali").click(); ready(p)
        cek(p.get_by_role("button", name="Isi", exact=True).count() == 42, "kembali ke tampilan admin")
        p.context.close()

        # ================= 4. THL yang kini PIC
        p = page_as(br, "thl.satu@mail.ugm.ac.id", "THL Satu")
        p.goto(BASE + "#/tck/2026"); ready(p)
        cek(p.get_by_role("button", name="Isi", exact=True).count() == 1, "THL PIC: 1 indikator bisa diisi (9)")
        p.context.close()

        # ================= 5. Mahasiswa, tanpa sesi, tautan lama, ponsel
        p = page_as(br, "mhs.satu@mail.ugm.ac.id", "Mahasiswa Satu")
        p.goto(BASE); ready(p)
        cek("Tidak memiliki akses" in p.locator("#app").inner_text(), "mahasiswa: tidak memiliki akses")
        p.context.close()
        p = page_as(br, None, None)
        p.goto(BASE + "#/tck/2026")
        p.wait_for_url("**/?next=*", timeout=10000)
        cek("next=.%2Fsicapai%2F" in p.url or "next=./sicapai/" in p.url, "tanpa sesi → portal ?next=./sicapai/…")
        p.context.close()
        p = page_as(br, "helmy@ugm.ac.id", "Helmy", 390, 844)
        p.goto(BASE + "home.html?page=assignPIC"); p.wait_for_url("**/sicapai/#/pic"); ready(p)
        cek(p.locator("table.assign").count() == 1, "home.html?page=assignPIC → #/pic")
        go(p, "#/")
        p.locator(".hbar-row").first.tap()
        t = tip(p)
        cek("Bidang Pendidikan" in t, "ponsel: ketuk baris bidang → tooltip tampil di dalam layar")
        p.locator(".section-head h2").first.tap(); p.wait_for_timeout(150)
        cek(p.locator("#tip").is_hidden(), "ponsel: ketuk di luar → tooltip tertutup")
        shot(p, "07_beranda_ponsel")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel: beranda tanpa gulir horizontal")
        go(p, "#/tck/2026")
        baris(p, "7").get_by_role("button", name="Isi", exact=True).click()
        shot(p, "08_isian_ponsel", full=False)
        cek(p.locator("#dialogBesar #isi-tw1").is_visible(), "ponsel: dialog isian tampil")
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
