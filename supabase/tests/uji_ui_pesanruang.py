"""Uji UI Pesan Ruang v2 (Chrome headless) terhadap emulator PostgREST lokal (tests/uji_ui_pesanruang.sh).
Alur: tanpa sesi (layar TV: agenda tampil, tombol Masuk → portal, pesan ditolak, detail tanpa email/CC) → dosen abd_basith
(otomatis masuk dari sesi portal, pesan harian + teks berbahaya di-escape, bentrok ditolak, ubah & hapus milik sendiri, tidak bisa
mengubah milik orang lain, berulang) → admin dwi.sapto (Kelola: ruang, pengaturan, notifikasi, bentrok lama; ubah milik orang lain;
pesankan atas nama dosen; lihat sebagai dosen/tendik) → mahasiswa (hanya melihat) → tampilan mingguan, list, filter, rapat →
list.html (TV) → ponsel 390 px.
"""
import base64, datetime, json, os, re, uuid
import psycopg2
from playwright.sync_api import sync_playwright

ROOT = "http://localhost:8787/"
BASE = ROOT + "pesanruang/"
OUT = "/home/claude/shots_pesanruang/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []
SU, ADM, D1, D2, MHS = ("calvin.wijaya@mail.ugm.ac.id", "dwi.sapto@ugm.ac.id", "abd_basith@ugm.ac.id", "bambangkun@ugm.ac.id",
                        "nabilaarinurhasanah@mail.ugm.ac.id")
HARI_INI = datetime.date.today()
BESOK = HARI_INI + datetime.timedelta(days=1)
LUSA = HARI_INI + datetime.timedelta(days=2)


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


def page_as(browser, email, nama="", w=1440, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h})
    if email:
        ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(sesi(email, nama))))
    ctx.route("**/*", lambda r: r.continue_() if r.request.url.startswith("http://localhost") else r.abort())
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and "ERR_FAILED" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/pesanruang/" in r.url and errors.append(f"[{email}] 404: {r.url}"))
    p.on("response", lambda r: r.status >= 500 and errors.append(f"[{email}] {r.status}: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(300); p.screenshot(path=OUT + name + ".png", full_page=full)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def siap(p, url=BASE):
    p.goto(url)
    p.wait_for_function("document.querySelectorAll('#tableBody tr').length > 0 && document.getElementById('tableLoading').classList.contains('hidden')", timeout=20000)
    p.wait_for_timeout(300)


def swal_teks(p):
    p.wait_for_selector(".swal2-popup", state="visible", timeout=10000); p.wait_for_timeout(250)
    return p.locator(".swal2-popup").inner_text()


def swal_ok(p):
    p.locator(".swal2-confirm").click(); p.wait_for_timeout(300)


def swal_tutup(p):
    p.keyboard.press("Escape"); p.wait_for_selector(".swal2-popup", state="detached", timeout=5000)


def ke_tanggal(p, d):
    p.evaluate("(t) => document.querySelector('#btnToday').click()", None)
    p.wait_for_timeout(300)
    for _ in range((d - HARI_INI).days):
        p.click("#btnNextDay"); p.wait_for_timeout(250)
    p.wait_for_function("document.getElementById('tableLoading').classList.contains('hidden')")
    p.wait_for_timeout(200)


def blok(p, teks):
    return p.locator("#lapisAgenda .ab", has_text=teks).first


def buka_detail(p, teks):
    blok(p, teks).click()
    p.wait_for_selector(".swal2-popup .det-kepala", timeout=10000); p.wait_for_timeout(250)
    return p.locator(".swal2-popup").inner_text()


def isi_form(p, tanggal, ruang, acara, mulai=("09", "00"), selesai=("10", "00"), peserta="", mode="harian"):
    p.click("#openModal"); p.wait_for_selector("#bookingModal.buka")
    p.wait_for_timeout(300)
    if mode != "harian": p.click(f".booking-tabs [data-mode={mode}]")
    if mode == "harian": p.fill("#tglKegiatan", tanggal.isoformat())
    p.select_option("#pilihRuang", ruang)
    p.fill("#namaAcara", acara)
    p.select_option("#jamMulai", mulai[0]); p.select_option("#menitMulai", mulai[1])
    p.select_option("#jamSelesai", selesai[0]); p.select_option("#menitSelesai", selesai[1])
    if peserta: p.fill("#jumlahPartisipan", peserta)


def kirim(p):
    p.click("#btnKirim"); swal_teks(p); swal_ok(p)        # konfirmasi "Kirim Pesanan?"
    p.wait_for_function("!document.querySelector('.swal2-loading')", timeout=15000)
    return swal_teks(p)


def main():
    # agenda hari ini untuk tampilan tanpa sesi / TV
    db("delete from pesanruang.pesanan where acara like 'UJI-UI%%'")
    db("""insert into pesanruang.pesanan (tanggal, mulai, selesai, ruang_kode, acara, pic, peserta, pemilik_id, email_pemilik, cc)
          select %s, '08:00', '10:30', 'RS.1', 'UJI-UI Rapat Pimpinan', 'Sekretariat', 12, o.id, o.email, array['caris@ugm.ac.id']
          from core.orang o where o.email = %s""", HARI_INI, D2)
    db("""insert into pesanruang.pesanan (tanggal, mulai, selesai, ruang_kode, acara, pic, pemilik_id, email_pemilik)
          select %s, '13:00', '15:00', 'III.6', 'UJI-UI Kuliah Umum', 'Prodi S1', o.id, o.email from core.orang o where o.email = %s""", BESOK, D2)
    for mulai, selesai, ruang, acara in (("13:00", "13:50", "III.7", "UJI-UI 3A Statistika"), ("13:50", "15:30", "III.7", "UJI-UI 3IUP Statistika"),
                                         ("15:35", "17:15", "III.7", "UJI-UI 5A Survei"), ("09:00", "11:00", "Lainnya", "UJI-UI Lobby pameran"),
                                         ("09:00", "12:00", "Lainnya", "UJI-UI Parkir bazar")):
        db("""insert into pesanruang.pesanan (tanggal, mulai, selesai, ruang_kode, acara, pic, pemilik_id, email_pemilik)
              select %s, %s, %s, %s, %s, 'Prodi', o.id, o.email from core.orang o where o.email = %s""", LUSA, mulai, selesai, ruang, acara, D2)
    with sync_playwright() as pw:
        br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

        # 1. tanpa sesi -------------------------------------------------------------------------------------------
        p = page_as(br, None)
        siap(p)
        cek(p.is_visible("#btnMasuk") and not p.is_visible("#userMenu"), "anon: tombol Masuk tampil, menu pengguna tidak")
        cek("next=.%2Fpesanruang%2F" in p.get_attribute("#btnMasuk", "href") or "next=./pesanruang/" in p.get_attribute("#btnMasuk", "href"),
            "anon: Masuk → portal dengan ?next=./pesanruang/")
        cek("tanpa masuk" in p.inner_text("#statusBar"), "anon: status bar menjelaskan mode lihat")
        cek(p.locator("#agendaTable thead th").count() == 21, "anon: 20 kolom ruang + jam")
        cek(blok(p, "UJI-UI Rapat Pimpinan").is_visible(), "anon: agenda hari ini tampil di tabel")
        rowh = p.evaluate("document.querySelector('#tableBody tr.baris-jam').offsetHeight")
        h = blok(p, "UJI-UI Rapat Pimpinan").evaluate("e => e.getBoundingClientRect().height")
        cek(abs(h - 2.5 * rowh) <= 4, f"anon: 08:00–10:30 = satu blok setinggi 2,5 baris jam ({h:.0f}px)")
        cek(p.evaluate("document.getElementById('agendaTable').classList.contains('tight-layout')")
            and p.evaluate("document.getElementById('agendaTable').scrollWidth <= document.getElementById('tableWrapper').clientWidth + 2"),
            "bawaan: tampilan rapat (semua ruang muat satu layar)")
        cek(not p.locator("#panduan").evaluate("e => e.open") and p.is_visible("#ahList"), "bawaan: panduan terlipat, panel agenda tampil")
        cek("UJI-UI Rapat Pimpinan" in p.inner_text("#ahList") and "Agenda hari ini" in p.inner_text("#ahJudul"), "panel agenda hari ini berisi agenda")
        kiri, kanan = p.evaluate("[...document.querySelectorAll('.dashboard-row > .card-dashboard')].map(e => e.offsetHeight)")
        cek(abs(kiri - kanan) <= 2, "kartu kalender & kartu kanan sama tinggi")
        lebar_judul = p.evaluate("(() => { const t = document.getElementById('tableTitleDynamic'); return t.scrollWidth <= t.clientWidth + 1; })()")
        cek(lebar_judul and str(HARI_INI.year) in p.inner_text("#tableTitleDynamic"), "judul tabel tidak terpotong (tahun tampil)")
        cek(not p.query_selector("#btnToggleGuide") and not p.query_selector("#btnToggleTopRow"), "tombol perluas kalender & fokus tabel dihapus")
        cek("Tampilan Agenda" in p.inner_text(".watermark"), "footer: Tampilan Agenda")
        p.click("#panduan summary"); p.wait_for_timeout(300)
        cek(p.is_visible(".guide-list"), "panduan bisa dibuka")
        p.click("#panduan summary")
        cek("KANTOR DTGD" in p.inner_text(".booking-header").upper() and p.locator(".logo-header").count() == 2, "key visual: header logo + judul dipertahankan")
        shot(p, "01_anon")
        p.click("#openModal")
        cek("Masuk untuk memesan" in swal_teks(p), "anon: Pesan Ruang → ajakan masuk")
        p.locator(".swal2-cancel").click(); p.wait_for_timeout(300)
        t = buka_detail(p, "UJI-UI Rapat Pimpinan")
        cek("Detil Informasi" in t and "DIPESAN OLEH" not in t.upper() and "caris" not in t and not p.is_visible("#editBtn"),
            "anon: detail tanpa pemesan/CC/tombol ubah")
        swal_tutup(p)
        p.click("#btnListView"); p.wait_for_selector("#listModal.buka"); p.wait_for_timeout(500)
        cek("UJI-UI Rapat Pimpinan" in p.inner_text("#listTableContainer"), "anon: list agenda mingguan")
        p.click("#listModal [data-tutup]")
        p.context.close()

        # 2. dosen ------------------------------------------------------------------------------------------------
        p = page_as(br, D1, "Abd. Basith")
        siap(p)
        cek(p.is_visible("#userMenu") and not p.is_visible("#btnMasuk"), "dosen: otomatis masuk dari sesi portal (tanpa login lagi)")
        cek(not p.locator("#openModal").evaluate("e => e.classList.contains('disabled')") and not p.is_visible("#btnKelola"),
            "dosen: Pesan Ruang aktif, tanpa Kelola")
        isi_form(p, BESOK, "RS.2", "UJI-UI <img src=x onerror=alert(1)> Bimbingan", peserta="5")
        cek(p.input_value("#picKegiatan").strip() != "", "dosen: PIC terisi nama pengguna")
        p.click("#toggleCC"); p.wait_for_timeout(500)
        cek(p.locator("#ccDosen1 option").count() > 30, "dosen: pilihan CC dari dosen & tendik core")
        p.select_option("#ccDosen1", D2)
        t = kirim(p)
        cek("Berhasil" in t, "dosen: pesan harian berhasil")
        swal_ok(p)
        cek(p.locator("#lapisAgenda .ab", has_text="onerror").count() == 1 and p.locator("#lapisAgenda img, #ahList img").count() == 0,
            "teks acara di-escape (tidak menjadi elemen HTML)")
        cek(db("select count(*) from pesanruang.notifikasi n join pesanruang.pesanan x on x.id = n.pesanan_id where x.acara like 'UJI-UI <img%%' and %s = any(n.cc)", D2)[0][0] == 1,
            "dosen: notifikasi + CC masuk antrean")
        shot(p, "02_dosen_pesan")
        # bentrok
        isi_form(p, BESOK, "RS.2", "UJI-UI tabrakan", mulai=("09", "30"), selesai=("11", "00"))
        t = kirim(p)
        cek("Jadwal Bentrok" in t and "Bimbingan" in t, "dosen: jadwal bentrok ditolak dengan daftar agenda bentrok")
        swal_ok(p); p.click("#bookingModal [data-tutup]")
        # H-3
        isi_form(p, BESOK, "III.1", "UJI-UI Seminar panjang", mulai=("08", "00"), selesai=("13", "00"))
        t = kirim(p)
        cek("H-3" in t, "dosen: durasi 5 jam pada H-1 ditolak (aturan H-3)")
        swal_ok(p); p.click("#bookingModal [data-tutup]")
        # ubah milik sendiri
        buka_detail(p, "Bimbingan")
        cek(p.is_visible("#editBtn") and "DIPESAN OLEH" in p.inner_text(".swal2-popup").upper(), "dosen: detail milik sendiri bisa diubah, CC terlihat")
        p.click("#editBtn"); p.wait_for_timeout(300)
        p.fill("#detAcara", "UJI-UI Bimbingan skripsi"); p.click("#saveUpdateBtn")
        swal_teks(p); swal_ok(p)
        p.wait_for_function("!document.querySelector('.swal2-loading')", timeout=15000)
        t = swal_teks(p)
        cek("Berhasil" in t, "dosen: ubah agenda sendiri")
        p.wait_for_selector(".swal2-popup", state="detached", timeout=5000)
        cek(blok(p, "UJI-UI Bimbingan skripsi").is_visible(), "tabel diperbarui setelah ubah")
        # milik orang lain
        buka_detail(p, "UJI-UI Kuliah Umum")
        cek(not p.is_visible("#editBtn") and "DIPESAN OLEH" not in p.inner_text(".swal2-popup").upper(), "dosen: agenda orang lain tanpa tombol ubah/hapus & tanpa CC")
        swal_tutup(p)
        # peserta / undangan (26 Nov 2026): pemesan men-tag Seluruh Dosen + perorangan saat memesan
        isi_form(p, BESOK, "R. Bersama", "UJI-UI Rapat Departemen", mulai=("13", "00"), selesai=("14", "00"))
        p.click("#togglePeserta"); p.wait_for_selector("#ppForm .pp-cari")
        p.check("#ppForm [data-pp=dosen]")
        nama_su = db("select o.nama from core.orang o where o.email = %s", SU)[0][0]
        p.fill("#ppForm .pp-cari", f"{nama_su} — {SU}"); p.wait_for_timeout(200)
        cek(p.locator("#ppForm .pp-chip").count() == 1, "form: tambah peserta perorangan (chip)")
        t = kirim(p)
        cek("Peserta ditandai" in t, "form: pesan + tag peserta berhasil")
        swal_ok(p)
        tags = db("select t.jenis, t.nilai from pesanruang.peserta t join pesanruang.pesanan x on x.id = t.pesanan_id where x.acara = 'UJI-UI Rapat Departemen' order by 1")
        cek(tags == [("dosen", ""), ("orang", SU)], "DB: tag Seluruh Dosen + perorangan tersimpan")
        # Pesanan Saya
        p.click("#btnMyBooking"); p.wait_for_timeout(300)
        warna = p.locator("#lapisAgenda .ab", has_text="Kuliah Umum").first.evaluate("e => getComputedStyle(e).opacity")
        cek(float(warna) < 0.9, "Pesanan Saya: agenda orang lain diredupkan")
        p.click("#btnMyBooking")
        # berulang
        senin = HARI_INI + datetime.timedelta(days=(7 - HARI_INI.weekday()) % 7 + 7)
        isi_form(p, None, "III.4", "UJI-UI Kuliah Hitung Perataan", mulai=("07", "00"), selesai=("09", "30"), mode="berulang")
        p.fill("#tglAwal", senin.isoformat()); p.fill("#tglAkhir", (senin + datetime.timedelta(days=13)).isoformat())
        p.check("input[name=repeatDay][value='1']"); p.check("input[name=repeatDay][value='3']")
        t = kirim(p)
        cek("4 agenda tersimpan" in t, "dosen: berulang Senin & Rabu 2 minggu → 4 agenda")
        swal_ok(p)
        cek(blok(p, "Kuliah Hitung Perataan").is_visible(), "berulang: pindah ke tanggal pertama & tampil")
        # hapus seri dari pertemuan ke-1
        buka_detail(p, "Kuliah Hitung Perataan")
        cek("SERI PEMESANAN" in p.inner_text(".swal2-popup").upper(), "detail seri tampil")
        p.click("#deleteBtn"); swal_teks(p)
        p.check("input[name=lingkupHapus][value=seri]"); swal_ok(p)
        p.wait_for_function("!document.querySelector('.swal2-loading')", timeout=15000)
        cek("4 agenda dihapus" in swal_teks(p), "dosen: hapus seluruh seri")
        p.context.close()

        # 2b. dosen lain yang di-tag --------------------------------------------------------------------------------
        p = page_as(br, D2, "Bambang")
        siap(p)
        ke_tanggal(p, BESOK)
        cek("diundang" in blok(p, "UJI-UI Rapat Departemen").get_attribute("class"), "dosen yang di-tag: blok bertanda diundang")
        cek("Diundang" in p.inner_text("#ahList"), "panel agenda: label Diundang")
        t = buka_detail(p, "UJI-UI Rapat Departemen")
        cek("Anda diundang" in t and "SELURUH DOSEN" in t.upper() and not p.is_visible("#btnAturPeserta"), "detail: Anda diundang + daftar peserta, tanpa tombol atur")
        swal_tutup(p)
        p.context.close()
        p = page_as(br, None)
        siap(p); ke_tanggal(p, BESOK)
        t = buka_detail(p, "UJI-UI Rapat Departemen")
        cek("SELURUH DOSEN" in t.upper() and "1 ORANG LAINNYA" in t.upper() and "calvin" not in t.lower(), "anon/TV: label kelompok tanpa nama perorangan")
        swal_tutup(p)
        p.context.close()
        p = page_as(br, D1, "Abd. Basith")
        siap(p); ke_tanggal(p, BESOK)
        buka_detail(p, "UJI-UI Rapat Departemen")
        p.click("#btnAturPeserta"); p.wait_for_selector("#ppDetail [data-pp=dosen]"); p.wait_for_timeout(400)
        cek(p.is_checked("#ppDetail [data-pp=dosen]") and p.locator("#ppDetail .pp-chip").count() == 1, "atur peserta: isian awal sesuai tag tersimpan")
        p.uncheck("#ppDetail [data-pp=dosen]"); p.check("#ppDetail [data-pp=tendik]")
        p.locator("#ppDetail [data-pp=lab]").first.check()
        swal_ok(p)
        p.wait_for_selector(".swal2-popup .det-kepala", timeout=10000)
        tags = db("select t.jenis from pesanruang.peserta t join pesanruang.pesanan x on x.id = t.pesanan_id where x.acara = 'UJI-UI Rapat Departemen' order by 1")
        cek([x[0] for x in tags] == ["lab", "orang", "tendik"], "pemesan mengubah peserta (tendik + lab + perorangan)")
        swal_tutup(p)
        p.context.close()

        # 3. admin ------------------------------------------------------------------------------------------------
        p = page_as(br, ADM, "Dwi Sapto Wardoyo")
        siap(p)
        cek(p.is_visible("#btnKelola"), "admin: tombol Kelola tampil")
        p.click("#userTrigger")
        cek("Admin Pesan Ruang" in p.inner_text("#userRoles"), "admin: chip peran")
        p.click("#userTrigger")
        ke_tanggal(p, BESOK)
        buka_detail(p, "Bimbingan skripsi")
        cek(p.is_visible("#editBtn"), "admin: bisa mengubah agenda dosen lain")
        p.click("#editBtn"); p.wait_for_timeout(600)
        cek(p.locator("#detPemilik option").count() > 30, "admin: pilihan pemilik saat mengubah")
        p.select_option("#detJamMulai", "08"); p.select_option("#detJamSelesai", "09")
        p.click("#saveUpdateBtn"); swal_teks(p); swal_ok(p)
        p.wait_for_function("!document.querySelector('.swal2-loading')", timeout=15000)
        cek("Berhasil" in swal_teks(p), "admin: ubah jam agenda dosen")
        p.wait_for_selector(".swal2-popup", state="detached", timeout=5000)
        cek(db("select mulai::text from pesanruang.pesanan where acara = 'UJI-UI Bimbingan skripsi'")[0][0] == "08:00:00", "admin: perubahan tersimpan di DB")
        # pesankan atas nama dosen D2, ≥ 5 jam besok (admin boleh)
        isi_form(p, BESOK, "III.1", "UJI-UI Ujian Akhir (admin)", mulai=("08", "00"), selesai=("15", "00"), peserta="150")
        p.select_option("#pilihPemilik", D2)
        t = kirim(p)
        cek("Berhasil" in t, "admin: pesan ≥ 5 jam H-1 & melebihi kapasitas atas nama dosen")
        swal_ok(p)
        cek(db("select email_pemilik from pesanruang.pesanan where acara = 'UJI-UI Ujian Akhir (admin)'")[0][0] == D2, "admin: pemilik = dosen yang dipilih")
        # Kelola
        p.click("#btnKelola"); p.wait_for_selector("#adminModal.buka"); p.wait_for_selector(".adm-tabel")
        cek(p.locator("#admIsi tbody tr").count() == 21, "Kelola · Ruang: 20 ruang + baris tambah")
        baris = p.locator("#admIsi tr[data-kode='RS.3']")
        baris.locator("input[name=kapasitas]").fill("14"); baris.locator("[data-simpan]").click()
        p.wait_for_selector(".toast"); p.wait_for_timeout(1200)
        cek(db("select kapasitas from pesanruang.ruang where kode = 'RS.3'")[0][0] == 14, "Kelola · Ruang: ubah kapasitas")
        p.click("#admTabs [data-tab=pengaturan]"); p.wait_for_selector("#formPengaturan")
        p.fill("#pg_kontak_admin", "Pak Dwi Sapto (Admin Ruang)"); p.click("#formPengaturan .btn-submit")
        p.wait_for_timeout(1500)
        cek(db("select kontak_admin from pesanruang.pengaturan")[0][0] == "Pak Dwi Sapto (Admin Ruang)", "Kelola · Pengaturan tersimpan")
        cek("Pak Dwi Sapto (Admin Ruang)" in p.text_content("#kontakAdmin"), "panduan memakai kontak admin terbaru")
        p.click("#admTabs [data-tab=notifikasi]"); p.wait_for_timeout(800)
        cek("Belum terhubung" in p.inner_text("#admIsi") or "Tidak ada kabar" in p.inner_text("#admIsi") and p.locator("#admIsi tbody tr").count() >= 1,
            "Kelola · Notifikasi: status GAS & antrean")
        cek(not p.is_visible("#btnToken"), "Kelola · token GAS hanya superadmin")
        shot(p, "03_admin_notifikasi")
        p.click("#admTabs [data-tab=bentrok]"); p.wait_for_timeout(300)
        cek("bentrok" in p.inner_text("#admIsi").lower(), "Kelola · Bentrok data lama")
        p.click("#adminModal [data-tutup]")
        # lihat sebagai
        p.click("#userTrigger"); p.click("#btnLihatPengguna"); p.wait_for_timeout(400)
        cek(p.is_visible("#modeBanner") and not p.is_visible("#btnKelola"), "admin: lihat sebagai dosen/tendik menyembunyikan Kelola")
        buka_detail(p, "Kuliah Umum")
        cek(not p.is_visible("#editBtn"), "pratinjau: agenda orang lain tanpa tombol ubah")
        swal_tutup(p)
        p.click("#btnModeKembali"); p.wait_for_timeout(300)
        cek(p.is_visible("#btnKelola"), "kembali ke tampilan admin")
        p.context.close()

        # 3b. superadmin token
        p = page_as(br, SU, "Calvin Wijaya")
        siap(p)
        p.click("#btnKelola"); p.wait_for_selector(".adm-tabel"); p.click("#admTabs [data-tab=notifikasi]"); p.wait_for_selector("#btnToken")
        p.click("#btnToken"); swal_teks(p); swal_ok(p); p.wait_for_selector(".kotak-token")
        cek(p.inner_text(".kotak-token").startswith("prg_"), "superadmin: buat token GAS (ditampilkan sekali)")
        p.context.close()

        # 4. mahasiswa --------------------------------------------------------------------------------------------
        p = page_as(br, MHS, "Nabila")
        siap(p)
        cek("tidak memiliki akses memesan" in p.inner_text("#statusBar") and p.locator("#openModal").evaluate("e => e.classList.contains('disabled')"),
            "mahasiswa: hanya melihat (Pesan Ruang nonaktif)")
        p.click("#openModal"); cek("Akses terbatas" in swal_teks(p), "mahasiswa: pesan → akses terbatas")
        p.context.close()

        # 5. tampilan --------------------------------------------------------------------------------------------
        p = page_as(br, D1, "Abd. Basith")
        siap(p)
        p.click("#btnToggleView"); p.wait_for_timeout(800)
        cek(p.locator("#tableBody tr.weekly-row").count() == 7 and "TERISI" in p.inner_text("#tableBody"), "tampilan mingguan: 7 hari, sel TERISI")
        shot(p, "04_mingguan")
        p.locator("#tableBody .weekly-cell .agenda-block").first.click(); p.wait_for_timeout(800)
        cek(p.locator("#tableBody tr.weekly-row").count() == 0, "klik sel mingguan → tampilan harian")
        p.click("#btnToggleLayout"); p.wait_for_timeout(400)
        cek(p.evaluate("document.getElementById('agendaTable').scrollWidth > document.getElementById('tableWrapper').clientWidth + 50"),
            "klik → tampilan lebar (geser ke samping)")
        shot(p, "05_lebar", full=False)
        p.reload(); p.wait_for_function("document.getElementById('tableLoading').classList.contains('hidden')"); p.wait_for_timeout(500)
        cek(not p.evaluate("document.getElementById('agendaTable').classList.contains('tight-layout')"), "pilihan tampilan lebar diingat")
        p.click("#btnToggleLayout"); p.wait_for_timeout(300)
        p.click("#btnFilterRuang"); swal_teks(p)
        p.click("#fltHapus"); p.check(".room-cb[value='RS.1']"); p.check(".room-cb[value='III.6']"); swal_ok(p); p.wait_for_timeout(300)
        cek(p.locator("#agendaTable thead th").count() == 3, "filter ruang: hanya 2 kolom terpilih")
        p.click("#btnFilterRuang"); swal_teks(p); p.click("#fltSemua"); swal_ok(p); p.wait_for_timeout(300)
        # jam yang tidak pas per jam (SKS 50 menit): satu agenda = satu blok utuh, bersambung tanpa tumpang-tindih
        ke_tanggal(p, LUSA)
        b1 = blok(p, "UJI-UI 3A Statistika").bounding_box(); b2 = blok(p, "UJI-UI 3IUP Statistika").bounding_box()
        cek(p.locator("#lapisAgenda .ab", has_text="UJI-UI 3IUP Statistika").count() == 1, "13:50–15:30 tampil sebagai SATU blok (tidak terpecah per jam)")
        cek(b2["y"] >= b1["y"] + b1["height"] - 1 and abs(b1["x"] - b2["x"]) < 2 and abs(b2["height"] / b1["height"] - 100 / 50) < 0.15,
            "13:00–13:50 lalu 13:50–15:30: bersambung, tinggi sebanding durasi")
        l1 = blok(p, "UJI-UI Lobby").bounding_box(); l2 = blok(p, "UJI-UI Parkir").bounding_box()
        cek(abs(l1["y"] - l2["y"]) < 2 and (l1["x"] + l1["width"] <= l2["x"] + 1 or l2["x"] + l2["width"] <= l1["x"] + 1),
            "agenda bersamaan di Lainnya: berdampingan, tidak bertumpuk")
        shot(p, "08_menit_sks", full=False)
        p.context.close()

        # 6. TV & ponsel ------------------------------------------------------------------------------------------
        p = page_as(br, None, w=1920, h=1080)
        p.goto(BASE + "list.html?mode=weekly")
        p.wait_for_function("document.querySelector('#listTableContainer table')", timeout=15000); p.wait_for_timeout(500)
        teks = p.inner_text("#listTableContainer")
        cek("UJI-UI Rapat Pimpinan" in teks and ("UJI-UI Kuliah Umum" in teks or HARI_INI.weekday() == 6) and "@" not in teks, "TV (list.html): agenda minggu ini tanpa login, tanpa email")
        cek(re.match(r"\d\d:\d\d", p.inner_text("#tvJam")), "TV: jam berjalan")
        shot(p, "06_tv")
        p.context.close()
        p = page_as(br, D1, "Abd. Basith", w=390, h=844)
        siap(p)
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 2"), "ponsel 390 px: halaman tidak melebar (tabel bergulir di dalam)")
        shot(p, "07_ponsel")
        p.context.close()
        br.close()

    if errors:
        print("\n".join(errors)); raise SystemExit(f"{len(errors)} galat konsol/jaringan")
    print(f"SEMUA UJI UI PESAN RUANG LULUS ({len(ok)} pemeriksaan)")


if __name__ == "__main__":
    main()
