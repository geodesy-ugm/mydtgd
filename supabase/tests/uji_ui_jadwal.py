"""Uji UI Simulasi Jadwal (Chrome headless, data rekaan). Jalankan lewat:  bash supabase/tests/uji_ui_jadwal.sh
Alur: hak akses & tombol di Pesan Ruang -> kalender semester -> impor SIPORTO/Beban Mengajar -> ubah kuota, dosen, kelas -> ruang SGLC ->
papan kuliah (seret, bentrok, tukar, izin, urungkan, kunci, pindah hari, tampilan angkatan/dosen, versi bersamaan) -> final -> terbit ->
Excel -> papan ujian -> final & terbit UTS -> aturan jadwal (jadwal pasti FT, jam kosong, ruang prioritas, urutan prioritas, cek mengulang) -> pemantau -> ponsel.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uji_ui_pesanruang as U
from uji_ui_pesanruang import BASE, ROOT, cek, db, errors, ok, page_as, siap, swal_teks, swal_ok
from playwright.sync_api import sync_playwright

OUT = os.environ.get("SHOTS", "/home/claude/shots_jadwal/"); os.makedirs(OUT, exist_ok=True)
HAL = BASE + "jadwal.html"
SIGIT, GEO, ADM, LIHAT, DOSEN = "sigitm@ugm.ac.id", "geodesi@ugm.ac.id", "adminruang@ugm.ac.id", "lihatjadwal@ugm.ac.id", "herisutanta@ugm.ac.id"
LIBUR = {"2027-03-08": "Hari Suci Nyepi", "2027-03-09": "Idul Fitri", "2027-05-01": "Hari Buruh", "2027-05-02": "Libur Minggu", "2027-06-08": "Libur saat UAS", "2027-06-25": "Libur setelah UAS"}


def buka(b, email=SIGIT, nama="Sigit Uji", w=1440, h=900, **k):
    p = page_as(b, email, nama, w, h)
    p.context.route("**/calendar.min.json", lambda r: r.fulfill(status=200, content_type="application/json", headers={"access-control-allow-origin": "*"},
                    body=json.dumps({t: {"summary": [s], "holiday": True} for t, s in LIBUR.items()} | {"2027-03-20": {"summary": ["Bukan libur"], "holiday": False}})))
    return p


def shot(p, n, full=False):
    p.wait_for_timeout(250); p.screenshot(path=OUT + n + ".png", full_page=full)


def sel(p, ruang, slot, hari=None):
    h = f'[data-hari="{hari}"]' if hari else ""
    return p.locator(f'.mx-baris{h}[data-baris="{ruang}"] .sel[data-s="{slot}"]')


def seret(p, asal, tujuan, geser=(0.5, 0.5), lewat=None, lepas=True):
    """Seret elemen `asal` ke tengah elemen `tujuan` dengan tetikus sungguhan."""
    tujuan.scroll_into_view_if_needed(); asal.scroll_into_view_if_needed(); p.wait_for_timeout(60)
    a = asal.bounding_box(); p.mouse.move(a["x"] + 12, a["y"] + a["height"] / 2); p.mouse.down()
    p.mouse.move(a["x"] + 30, a["y"] + a["height"] / 2 + 8, steps=3)
    if lewat:
        l = lewat.bounding_box(); p.mouse.move(l["x"] + l["width"] / 2, l["y"] + l["height"] / 2, steps=5); p.wait_for_timeout(650)
    t = tujuan.bounding_box(); p.mouse.move(t["x"] + t["width"] * geser[0], t["y"] + t["height"] * geser[1], steps=8); p.wait_for_timeout(80)
    if lepas: p.mouse.up(); p.wait_for_timeout(120)


def tersimpan(p):
    p.wait_for_function("window.Jadwal && !Jadwal.Antre.peta.size && !Jadwal.Antre.jalan", timeout=10000)


def posisi(judul, sim="Simulasi 1", ke=1):
    """(hari, slot, ruang, kunci) satu pertemuan dari database; None bila belum diletakkan."""
    r = db("""select p.hari, p.slot, coalesce(p.ruang, l.nama), p.kunci from pesanruang.jd_posisi p join pesanruang.jd_simulasi s on s.id = p.simulasi_id join pesanruang.jd_kelas k on k.id = p.kelas_id
              join pesanruang.jd_mk m on m.id = k.jd_mk join siporto.mata_kuliah c on c.id = m.mk_id left join pesanruang.jd_ruang l on l.id = p.ruang_luar
              where s.nama = %s and p.ke = %s and private.jd_judul(m.program, m.semester_ke, k.label, k.jenis, c.nama, true) = %s""", sim, ke, judul)
    return r[0] if r else None


def laci(p, teks): return p.locator("#laci .blok", has_text=teks).first
def kotak(p, teks): return p.locator("#papan .blok:not([data-arah])", has_text=teks).first
def bentrok(p): return p.locator("#btnMasalah").inner_text().split()


def uji_akses(b):
    p = page_as(b, "")
    p.goto(HAL); p.wait_for_url("**/?next=*", timeout=15000)
    cek("next=.%2Fpesanruang%2Fjadwal.html" in p.url, "tanpa sesi: diarahkan ke portal lalu kembali ke jadwal.html"); p.close()
    for email, nama, tampil in ((SIGIT, "Sigit", True), (GEO, "Official", True), ("calvin.wijaya@mail.ugm.ac.id", "Calvin", True), (ADM, "Admin Ruang", False), (DOSEN, "Heri", False)):
        p = buka(b, email, nama); siap(p)
        cek(p.locator("#btnJadwal").is_visible() == tampil, f"{email}: tombol Simulasi Jadwal {'tampil' if tampil else 'tidak tampil'}")
        if email == SIGIT:
            a, c = p.locator("#btnJadwal").bounding_box(), p.locator("#btnPortal").bounding_box()
            cek(a["x"] + a["width"] <= c["x"] and abs(a["y"] - c["y"]) < 3 and p.locator("#btnJadwal").inner_text() == "Simulasi Jadwal", "tombol berada tepat di kiri Portal MyDTGD")
        if email == ADM:
            cek(p.locator("#btnKelola").is_visible(), "admin Pesan Ruang tetap punya Kelola")
            p.goto(HAL); p.wait_for_selector(".jd-pesan")
            cek("khusus pengelola jadwal" in p.locator("#isi").inner_text() and not p.locator("#jdAtas").is_visible(), "admin Pesan Ruang membuka alamatnya langsung: ditolak")
        p.close()
    p = buka(b, "calvin.wijaya@mail.ugm.ac.id", "Calvin"); siap(p); p.click("#userTrigger"); p.click("#btnLihatPengguna"); p.wait_for_timeout(300)
    cek(not p.locator("#btnJadwal").is_visible(), "mode lihat sebagai dosen/tendik: tombol ikut tersembunyi"); p.close()


def uji_semester_impor(p):
    siap(p); p.click("#btnJadwal"); p.wait_for_selector("#fKal")
    cek(p.url.endswith("/pesanruang/jadwal.html") and p.locator(".jd-tab button").all_inner_texts() == ["Simulasi Jadwal Mata Kuliah", "Simulasi Ujian (UTS/UAS)"], "tombol membuka halaman baru dengan dua tab")
    sem = lambda: (p.locator("[name=smt]:checked").input_value(), p.input_value("#kalTahun"), p.locator("#kalTahun2").inner_text(), p.locator("#fKal button[type=submit]").inner_text())
    cek(sem() == ("2", "2026", "2027", "Siapkan Genap 2026/2027") and p.locator("#kalSem").count() == 0 and p.locator("[name=kuliah_mulai]").input_value() == "2027-02-08" and p.locator("[name=uts_mulai]").input_value() == "2027-03-29" and p.locator("[name=uas_selesai]").input_value() == "2027-06-18", "kalender Genap 2026/2027 terisi otomatis")
    p.wait_for_selector("[data-libur]")
    cek([x.get_attribute("data-libur") for x in p.locator("[data-libur]").all()] == ["2027-03-08", "2027-03-09", "2027-05-01", "2027-06-08"], "libur nasional masuk (Minggu dan bukan-libur dilewati)")
    cek("minggu ke-8 dan 9" in p.locator("#kalHitung").inner_text() and "13 sampai 14" not in p.locator("#kalHitung").inner_text(), "ringkasan: UTS minggu ke-8 dan 9")
    p.check("[name=smt][value='1']", force=True); p.fill("#kalTahun", "2031"); p.wait_for_timeout(200)
    cek(sem() == ("1", "2031", "2032", "Siapkan Gasal 2031/2032") and p.locator("[name=kuliah_mulai]").input_value().startswith("2031-08") and p.locator("[name=uas_selesai]").input_value().startswith("2031-12") and "Libur nasional 2031 belum tersedia" in p.locator("#kalLibur").inner_text(), f"tahun ajaran bebas: tanggal ikut berganti, libur nasional 2031 belum ada {sem()}"); shot(p, "01b_tahun_bebas", True)
    p.fill("#kalTahun", "20"); cek(p.locator("#kalSemPesan").is_hidden() and p.locator("#fKal button[type=submit]").is_disabled(), "selama tahun masih diketik: belum ditegur, belum bisa disimpan"); p.locator("#kalTahun").press("Tab"); cek("empat angka" in p.locator("#kalSemPesan").inner_text(), "tahun tidak lengkap: diberi tahu")
    p.fill("#kalTahun", "2025"); cek("Gasal 2025/2026 sudah lewat" in p.locator("#kalSemPesan").inner_text() and p.locator("#fKal button[type=submit]").is_disabled() and sem()[3] == "Siapkan semester" and p.evaluate("!!document.querySelector('#kalIsi') && document.querySelector('#kalIsi').inert"), f"semester yang sudah lewat ditolak, isian lain diredupkan {sem()}"); shot(p, "01a_semester_lewat")
    p.fill("#kalTahun", ""); p.locator("#kalTahun").press_sequentially("2026/2027"); cek(p.input_value("#kalTahun") == "2026" and p.locator("#kalSemPesan").is_hidden() and sem()[3] == "Siapkan Gasal 2026/2027" and p.locator("#fKal button[type=submit]").is_enabled() and not p.evaluate("document.querySelector('#kalIsi').inert"), f"semester yang sedang berjalan masih boleh, diketik 2026/2027 pun dimengerti {sem()}")
    k = p.locator("#kalTahun").bounding_box(); p.mouse.move(k["x"] + 20, k["y"] + 15); p.mouse.wheel(0, 240); p.wait_for_timeout(150); cek(p.input_value("#kalTahun") == "2026", "gulir tetikus di atas kolom tahun tidak mengganti tahunnya")
    p.locator("#kalTahun").press("Enter"); p.wait_for_timeout(400); cek(db("select count(*) from pesanruang.jd_semester")[0][0] == 0 and p.locator("#fKal").is_visible(), "Enter di kolom tahun tidak langsung menyimpan")
    p.check("[name=smt][value='2']", force=True); p.wait_for_timeout(200); cek(sem()[3] == "Siapkan Genap 2026/2027" and p.locator("[name=kuliah_mulai]").input_value() == "2027-02-08" and p.locator("[data-libur]").count() == 4, "kembali ke Genap 2026/2027: tanggal dan liburnya terisi lagi")
    p.fill("#liburTgl", "2027-02-19"); p.fill("#liburKet", "<b>Dies</b>"); p.click("#liburTambah"); p.wait_for_timeout(100)
    cek(p.locator("[data-libur='2027-02-19']").is_checked() and p.locator("#kalLibur b b").count() == 0, "libur tambahan masuk, teks berbahaya di-escape")
    p.locator("[data-libur='2027-05-01']").uncheck(); shot(p, "01_kalender", True)
    p.click("#fKal button[type=submit]"); p.wait_for_selector("#btnImpor")
    cek([x["t"] for x in db("select libur from pesanruang.jd_semester where kode = '2026-2'")[0][0]] == ["2027-02-19", "2027-03-08", "2027-03-09", "2027-06-08"], "libur tersimpan sesuai centang")

    p.click("#btnImpor"); p.wait_for_selector("#iKirim"); isi = p.locator("#iIsi")
    cek(p.locator("#iBm").is_checked() and p.locator("#iKirim").inner_text() == "Impor 9 mata kuliah", f"pilihan awal dari Beban Mengajar: {p.locator('#iKirim').inner_text()}")
    sig = isi.locator("tr", has_text="Sistem Informasi Geografis").first.inner_text()
    cek("A, B 70" in sig and "CLV/HST" in sig and "Beban Mengajar" in sig, f"SIG: 2 kelas x 70, CLV/HST ({sig!r})")
    cek("2 + 1 praktikum" in isi.locator("tr", has_text="Pemrograman Komputer").inner_text() and "MIPA" in isi.locator("tr", has_text="Geodesi Uji").inner_text() and "Beban Mengajar: 3" in isi.locator("tr", has_text="Kecerdasan Uji").inner_text(), "MK gabungan 2 + 1 praktikum; dosen luar; beda SKS ditandai")
    cek(isi.locator("tr", has_text="MK Uji Tanpa SKS").locator("input").is_disabled() and isi.locator("tr", has_text="Kartografi Uji").count() == 0, "MK tanpa SKS tidak bisa dipilih; MK semester ganjil tersaring")
    cek(p.locator("#iTahun").input_value() == "2026" and isi.locator("tr", has_text="Pilihan Lama Uji").count() == 0, "saringan awal: Kurikulum 2026")
    p.select_option("#iSem", ""); cek(isi.locator("tr", has_text="Kartografi Uji").count() == 1 and isi.locator("tr", has_text="Skripsi").locator("input").is_checked() is False, "semua semester: MK ganjil muncul; Skripsi tidak dicentang")
    p.select_option("#iSem", "sesuai"); p.uncheck("#iBm"); p.wait_for_timeout(100)
    cek(p.locator("#iKirim").inner_text() == "Impor 1 mata kuliah" and isi.locator("tr", has_text="Proyeksi Peta Uji").locator("input").is_checked(), "tanpa Beban Mengajar: penawaran SIPORTO yang dipakai"); p.check("#iBm"); p.wait_for_timeout(100)
    p.click("#iProgram [data-p=IUP]"); cek("IUP 15" in isi.inner_text() and "TAD" in isi.inner_text(), "IUP: satu kelas IUP kuota 15, dosen berbeda")
    p.click("#iProgram [data-p=S1]")
    for nama in ("Proyeksi Peta Uji", "Infrastruktur Uji"): isi.locator("tr", has_text=nama).locator("input").check()
    p.click(".jd-bawaan summary"); p.locator("[data-b=S1P][data-j='1']").fill("65"); p.locator("[data-b=S1P][data-j='1']").dispatch_event("change"); p.wait_for_timeout(100)
    cek("A 65" in isi.locator("tr", has_text="Infrastruktur Uji").inner_text() and p.locator("#iKirim").inner_text() == "Impor 11 mata kuliah", "bawaan kuota pilihan diubah; centang tetap"); shot(p, "02_impor")
    p.click("#iKirim"); p.wait_for_selector("#tabelMk tbody tr[data-mk]", timeout=15000)
    cek(db("select count(*) from pesanruang.jd_mk")[0][0] == 11 and db("select bawaan->'S1P' from pesanruang.jd_semester")[0][0] == [1, 65], "11 MK masuk, bawaan baru tersimpan")


def uji_mk(p):
    t = p.locator("#tabelMk"); shot(p, "03_mk")
    cek("11 MK" in p.locator("[data-langkah=mk]").inner_text() and t.locator("tr.kohor").count() == 5, "tabel dikelompokkan per angkatan (S1 smt 2, 4, 6, IUP, S2)")
    b = t.locator("tr", has_text="Kalkulus Uji").first
    cek(b.locator(".kls").inner_text() == "A, B" and b.locator(".dosen").input_value() == "AAA/BBB", "kelas A dan B yang sama digabung satu baris")
    b.locator(".kuota").fill("60"); b.locator(".kuota").press("Tab"); p.wait_for_timeout(500)
    cek(db("select array_agg(distinct k.kuota), count(*) from pesanruang.jd_kelas k join pesanruang.jd_mk m on m.id = k.jd_mk join siporto.mata_kuliah c on c.id = m.mk_id where c.kode = 'TKGD262201'")[0] == ([60], 2), "ubah kuota di tabel berlaku untuk A dan B")
    d = b.locator(".dosen"); d.click(); d.fill("AAA/BBB/c"); p.wait_for_selector("#saranDosen:not([hidden])")
    saran = p.locator("#saranDosen b").all_inner_texts(); cek(saran[:3] == ["CCC", "CLV", "CPT"] and "AAA" not in saran, f"saran dosen menurut kode: {saran}")
    p.keyboard.press("Enter"); cek(d.input_value() == "AAA/BBB/CCC/", "Enter memilih saran"); p.keyboard.press("Enter"); p.wait_for_timeout(500)
    cek(db("select string_agg(private.jd_kode_dosen(g.orang_id), '/' order by g.urutan) from pesanruang.jd_pengampu g join pesanruang.jd_kelas k on k.id = g.kelas_id join pesanruang.jd_mk m on m.id = k.jd_mk join siporto.mata_kuliah c on c.id = m.mk_id where c.kode = 'TKGD262201' group by k.id") == [("AAA/BBB/CCC",)] * 2, "tiga dosen tersimpan untuk kedua kelas, urut")
    d.click(); d.fill("AAA/ZZZ"); p.keyboard.press("Escape"); p.keyboard.press("Tab"); p.wait_for_selector(".toast.bad")
    cek("ZZZ" in p.locator(".toast.bad").inner_text() and "salah" in d.get_attribute("class"), "kode dosen tidak dikenal ditolak"); d.fill("AAA/BBB"); d.press("Enter"); p.wait_for_timeout(400)
    b.locator("[data-atur]").click(); p.wait_for_selector("#fMk")
    p.locator("#fMk tr[data-i='1'] [name=dosen]").fill("DLN"); p.locator("#eKelas [data-tambah=teori]").click(); p.wait_for_timeout(100)
    cek(p.locator("#fMk tr[data-i]").count() == 3 and p.locator("#fMk tr[data-i='2'] [name=label]").input_value() == "C", "dialog: tambah kelas C"); p.locator("#fMk tr[data-i='2'] .btn-hapus").click()
    p.fill("#eTeori", "1"); p.fill("#ePrak", "1"); p.locator("#ePrak").press("Tab"); p.wait_for_timeout(100)
    cek(p.locator("#eKelas fieldset").count() == 2 and p.locator("#eSelisih").is_hidden(), "pecah 2 SKS menjadi 1 teori + 1 praktikum: kelas praktikum A dan B dibuat"); shot(p, "04_atur")
    p.fill("#eTeori", "2"); p.fill("#ePrak", "0"); p.locator("#ePrak").press("Tab"); p.click("#fMk button[type=submit]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_timeout(300)
    b2 = p.locator("#tabelMk tr", has_text="Kalkulus Uji").first
    cek(b2.locator(".kls").inner_text() == "A" and p.locator("#tabelMk tr.lanjut .dosen").first.input_value() == "DLN", "dosen A dan B berbeda: dua baris")
    p.click("[data-program=IUP]"); cek(p.locator("#tabelMk tr[data-mk]").count() == 1, "saring program IUP"); p.click("[data-program='']")
    p.fill("#cariMk", "cpt"); cek("Pemrograman Komputer" in p.locator("#tabelMk").inner_text() and "Kalkulus" not in p.locator("#tabelMk").inner_text(), "cari menurut kode dosen"); p.fill("#cariMk", "")
    p.click("#btnRuang"); p.wait_for_selector("#fRuang"); p.fill("#rNama", "4B2, 11B1"); p.fill("#rKap", "90"); p.click("#fRuang summary"); p.locator("[name=jatah][value='11']").check(); p.locator("[name=jatah][value='21']").check()
    p.click("#fRuang button[type=submit]"); p.wait_for_selector("#modalIsi td:has-text('11B1')"); cek("Senin sesi 1; Selasa sesi 1" in p.locator("#modalIsi").inner_text(), "ruang SGLC ditambah beberapa sekaligus dengan jatah waktu"); shot(p, "05_ruang")
    p.click("#modalUtama .close")
    p.select_option("#pilihSemester", "+"); p.wait_for_selector("#fKal"); cek(p.locator("#fKal button[type=submit]").inner_text() == "Siapkan Gasal 2027/2028", "siapkan semester lain: diusulkan semester berikutnya")
    p.fill("#kalTahun", "2026"); p.check("[name=smt][value='2']", force=True); cek("Genap 2026/2027 sudah disiapkan" in p.locator("#kalSemPesan").inner_text() and p.locator("#fKal button[type=submit]").is_disabled(), "semester yang sudah ada: tidak dibuat dua kali"); shot(p, "05a_semester_lain"); p.click("[data-buka-sem]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_selector("#tabelMk tbody tr[data-mk]"); cek(p.input_value("#pilihSemester") == "2026-2", "tombol Buka semester ini membukanya")
    # semester jauh ke depan sungguh bisa disiapkan; libur nasionalnya menyusul setelah diumumkan
    p.select_option("#pilihSemester", "+"); p.wait_for_selector("#fKal"); p.fill("#kalTahun", "2031"); p.fill("#liburTgl", "2031-09-10"); p.fill("#liburKet", "Dies"); p.click("#liburTambah"); p.click("#fKal button[type=submit]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_function("document.querySelector('#pilihSemester').value === '2031-1'")
    cek(db("select kuliah_mulai::text, uas_selesai::text, jsonb_array_length(libur) from pesanruang.jd_semester where kode = '2031-1'")[0] == ("2031-08-18", "2031-12-19", 1) and p.locator("#btnImpor").is_visible(), "Gasal 2031/2032 tersimpan dan siap diisi")
    LIBUR["2031-10-08"] = "Libur yang baru diumumkan"; p.reload(); p.wait_for_selector("#btnKalender"); p.click("#btnKalender"); p.wait_for_selector("[data-libur='2031-10-08']"); cek(p.locator("[data-libur='2031-10-08']").is_checked() and p.locator("[data-libur='2031-09-10']").is_checked(), "libur nasional yang baru diumumkan langsung tercentang, libur tambahan tetap")
    p.click("#kalHapus"); p.wait_for_timeout(300); cek("Hapus Gasal 2031/2032?" in swal_teks(p), "hapus semester: ditanya dulu"); swal_ok(p); p.wait_for_function("document.querySelector('#pilihSemester').value === '2026-2'"); p.wait_for_selector("#tabelMk tbody tr[data-mk]"); del LIBUR["2031-10-08"]
    cek(db("select count(*) from pesanruang.jd_semester")[0][0] == 1, "semester percobaan terhapus, Genap 2026/2027 tetap")
    p.click("#btnKalender"); p.wait_for_selector("#kalHapus"); cek(p.locator("[data-libur='2027-05-01']").is_checked() is False and p.locator("[data-libur='2027-02-19']").is_checked(), "kalender dibuka lagi: pilihan libur sama seperti yang disimpan")
    p.fill("[name=uas_selesai]", "2027-06-26"); p.wait_for_timeout(150); cek(p.locator("[data-libur='2027-06-25']").is_checked() and p.locator("[data-libur='2027-05-01']").is_checked() is False, "UAS diperpanjang: libur nasional yang baru masuk langsung dicentang, pilihan lama tetap")
    p.fill("#liburTgl", "2027-08-02"); p.click("#liburTambah"); p.wait_for_timeout(100); cek(p.locator("[data-libur='2027-08-02']").count() == 0 and "di luar" in p.locator("#toastZone").inner_text(), "libur tambahan di luar semester ditolak"); p.click("#modalUtama .close")
    p.locator("#tabelMk [data-pilih]").first.check(); cek("1 mata kuliah dipilih" in p.locator("#mkTerpilih").inner_text(), "pilih MK untuk aksi massal"); p.click("#mkBatal")


LAMA = """update pesanruang.jd_semester set aturan = jsonb_set(aturan, '{tingkat,sglc}', '1') || '{"sglc":{"semester":[1,2],"mk":[]},"briefing":[]}'"""   # aturan ruang seperti sebelum 20270101000400; yang baru diuji di uji_ruang


def uji_papan(p):
    db(LAMA); p.reload(); p.wait_for_selector(".jd-tab")
    p.click("[data-langkah=plot]"); p.wait_for_selector("#papan .mx-baris"); n = db("select sum(cardinality(pola)) from pesanruang.jd_kelas")[0][0]
    cek(f"0 dari {n} pertemuan" in p.locator("[data-langkah=plot]").inner_text() and p.locator("#laci .blok").count() == n, f"papan kosong, {n} pertemuan di laci")
    cek(p.locator("#panelKet").is_visible() and p.locator("#panelKet .jd-legenda li").count() >= 5, "keterangan papan terbuka pada kunjungan pertama")
    # susun otomatis: papan kosong -> dihitung di Web Worker -> disetujui -> tersimpan -> diurungkan
    isi = lambda: db("select count(*) from pesanruang.jd_posisi")[0][0]
    p.click("#laci [data-aksi=susun]"); p.wait_for_selector("#susunMulai"); cek("Aturan jadwal" in p.locator("#susunIsi").inner_text() and p.locator("[name=cara]").count() == 0, "susun otomatis: papan kosong, tidak perlu memilih cara"); shot(p, "07a_susun_awal")
    p.click("#susunMulai"); p.wait_for_selector("#susunTeks"); p.wait_for_function("document.querySelector('#susunBanyak').textContent.includes('kemungkinan susunan')"); a = p.locator("#susunBanyak").inner_text(); shot(p, "07b_susun_jalan"); p.wait_for_selector("#susunPasang", timeout=60000); shot(p, "07c_susun_hasil")
    c = p.locator("#susunBanyak").inner_text(); cek(f"{n} pertemuan, masing-masing punya rata-rata" in a and "× 10" in a and "Dipilih dari sekitar" in c and "digit" in c and "ditimbang sistem" in c, f"jumlah kemungkinan susunan disebut: {c!r}")
    cek(f"{n} dari {n} pertemuan mendapat tempat" in p.locator("#susunIsi").inner_text() and isi() == 0, f"semua mendapat tempat, papan belum berubah sebelum disetujui: {p.locator('#susunIsi p').first.inner_text()!r}")
    p.click("#susunPasang"); p.wait_for_selector("#modalUtama", state="hidden"); tersimpan(p); shot(p, "07d_susun_papan")
    keras = lambda: db("select count(*) from pesanruang.jd_simulasi s cross join lateral private.jd_periksa(s.id) m where s.jenis = 'kuliah' and m.keras")[0][0]
    cek(isi() == n and keras() == 0 and bentrok(p)[0] == "0" and p.locator("#laci .blok").count() == 0, f"{n} pertemuan tersimpan, database menemukan 0 bentrok")
    lama = db("select kelas_id::text, ke, hari, slot, coalesce(ruang, ruang_luar::text) from pesanruang.jd_posisi order by 1, 2")
    p.click("#laci [data-aksi=susun]"); p.wait_for_selector("[name=cara]"); cek(p.locator("[name=cara][value=isi]").is_disabled() and p.locator("[name=cara][value=ulang]").is_checked(), "papan penuh: hanya bisa susun ulang"); p.click("#modalIsi [data-tutup]"); cek(isi() == n, "batal: papan tetap")
    p.locator("#papan .blok:not([data-arah])").first.click(); k1 = p.evaluate("document.querySelector('#papan .blok.pilih').dataset.k").split(":"); p.click("#barPilih [data-aksi=kunci]"); p.click("#barPilih [data-aksi=tutup]"); tersimpan(p); satu = lambda: db("select hari, slot, coalesce(ruang, ruang_luar::text), kunci from pesanruang.jd_posisi where kelas_id = %s and ke = %s", k1[0], int(k1[1]))[0]; sb = satu()
    p.click("#laci [data-aksi=susun]"); p.wait_for_selector("[name=cara]"); cek("1 kotak yang terkunci tetap" in p.locator("#susunIsi").inner_text() and f"({n - 1} pertemuan)" in p.locator("#susunIsi").inner_text(), "kotak terkunci disebut"); shot(p, "07e_susun_ulang")
    p.click("#susunMulai"); p.wait_for_selector("#susunCukup:not([disabled])", timeout=30000); p.click("#susunCukup"); p.wait_for_selector("#susunPasang", timeout=30000); p.click("#susunPasang"); p.wait_for_selector("#modalUtama", state="hidden"); tersimpan(p)
    baru = db("select kelas_id::text, ke, hari, slot, coalesce(ruang, ruang_luar::text) from pesanruang.jd_posisi order by 1, 2"); cek(satu() == sb and sb[3] is True and baru != lama and len(baru) == n and keras() == 0, "susun ulang dihentikan lebih awal: susunan baru tanpa bentrok, kotak terkunci tidak pindah")
    for _ in range(3): p.click("#btnUrung"); p.wait_for_timeout(60)
    tersimpan(p); cek(isi() == 0 and p.locator("#laci .blok").count() == n, "urungkan tiga kali: papan kosong lagi")
    p.click("#btnKet"); ukuran = p.viewport_size; p.set_viewport_size({"width": 1366, "height": 768}); p.wait_for_timeout(150); p.evaluate("scrollTo(0, 99999)"); p.wait_for_timeout(150)
    r = p.evaluate("[document.querySelector('.papan-alat').getBoundingClientRect().bottom, document.querySelector('.mx-kepala').getBoundingClientRect().top]")
    cek(not p.locator("#panelKet").is_visible() and p.evaluate("localStorage.getItem('jadwal.ket')") == "false" and r[1] >= r[0] - 1, f"laptop 1366x768 digulir sampai bawah: jam di kepala papan tetap terlihat {[round(x) for x in r]}")
    p.evaluate("scrollTo(0, 0)"); p.set_viewport_size(ukuran); p.wait_for_timeout(150)
    cek(p.locator(".mx-nama", has_text="III.6").inner_text().split("\n") == ["III.6", "190 kursi"] and p.locator(".mx-jam").first.inner_text().split() == ["07.15", "08.05"] and p.locator(".mx-sesi").count() == 4, "baris ruang dari Pesan Ruang (III.6 = 190), 12 slot dalam 4 sesi")
    # seret dari laci
    seret(p, laci(p, "4A Sistem Informasi Geografis"), sel(p, "D:III.5", 1), lepas=False)
    cek(p.locator(".jd-hantu.boleh").count() == 1 and sel(p, "D:III.4", 1).get_attribute("class").find("larang") > 0 and "boleh" in sel(p, "D:III.1", 5).get_attribute("class"), "saat diseret: sel boleh hijau, ruang 20 kursi terlarang"); shot(p, "06_seret"); p.mouse.up(); tersimpan(p)
    cek(posisi("4A Sistem Informasi Geografis") == (1, 1, "III.5", False), "dilepas di III.5 Senin slot 1: tersimpan di database")
    seret(p, laci(p, "4B Sistem Informasi Geografis"), sel(p, "D:III.1", 1)); t = swal_teks(p)
    cek("Dosen CLV, HST mengajar dua kelas" in t, "4B SIG di jam yang sama: ditahan, alasannya dosen"); p.locator(".swal2-cancel").click(); p.wait_for_timeout(200)
    cek(posisi("4B Sistem Informasi Geografis") is None and laci(p, "4B Sistem Informasi Geografis").count() == 1, "batal: kotak kembali ke laci")
    seret(p, laci(p, "4B Sistem Informasi Geografis"), sel(p, "D:III.5", 4)); tersimpan(p); cek(posisi("4B Sistem Informasi Geografis") == (1, 3, "III.5", False) or posisi("4B Sistem Informasi Geografis") == (1, 4, "III.5", False), f"4B SIG sesudahnya di ruang sama: diterima {posisi('4B Sistem Informasi Geografis')}")
    # jeda siang: sel slot 6 otomatis bergeser agar tidak memotong 12.20-13.00
    seret(p, laci(p, "4A Praktikum Sistem Informasi Geografis"), sel(p, "D:Lab Geokom", 6)); tersimpan(p); cek(posisi("4A Praktikum Sistem Informasi Geografis") is None or posisi("4A Praktikum Sistem Informasi Geografis")[1] == 4, "praktikum 3 slot di slot 6 bergeser ke slot 4-6 atau ditahan")
    if p.locator(".swal2-popup").count(): p.locator(".swal2-cancel").click(); p.wait_for_timeout(200)
    seret(p, laci(p, "4A Praktikum Sistem Informasi Geografis") if posisi("4A Praktikum Sistem Informasi Geografis") is None else kotak(p, "4A Praktikum"), sel(p, "D:Lab Geokom", 8)); tersimpan(p)
    cek(posisi("4A Praktikum Sistem Informasi Geografis")[0] == 1 and posisi("4A Praktikum Sistem Informasi Geografis")[1] in (7, 8) and posisi("4A Praktikum Sistem Informasi Geografis")[2] == "Lab Geokom", "praktikum 1 SKS menempati 3 slot di Lab Geokom")
    # tukar tempat dengan kotak sama panjang
    seret(p, laci(p, "2A Kalkulus Uji"), sel(p, "D:III.1", 1)); tersimpan(p)
    if posisi("2A Kalkulus Uji") is None: raise AssertionError("2A Kalkulus gagal diletakkan")
    seret(p, kotak(p, "2A Kalkulus Uji"), sel(p, "D:III.5", 1)); t = swal_teks(p)
    cek("Tempat ini sudah terisi" in t and "Tukar tempat" in t, "menaruh di tempat terisi: ditawari tukar"); swal_ok(p); tersimpan(p)
    cek(posisi("2A Kalkulus Uji")[2] == "III.5" and posisi("4A Sistem Informasi Geografis")[2] == "III.1", "kedua kotak bertukar ruang")
    p.keyboard.press("Control+z"); tersimpan(p); cek(posisi("2A Kalkulus Uji")[2] == "III.1" and posisi("4A Sistem Informasi Geografis")[2] == "III.5", "Ctrl+Z mengembalikan keduanya")
    p.keyboard.press("Control+y"); tersimpan(p); cek(posisi("2A Kalkulus Uji")[2] == "III.5", "Ctrl+Y mengulang"); p.keyboard.press("Control+z"); tersimpan(p)
    # tetap letakkan -> merah -> bolehkan dengan alasan
    seret(p, kotak(p, "4B Sistem Informasi Geografis"), sel(p, "D:III.6", 1)); swal_teks(p); p.locator(".swal2-deny").click(); p.wait_for_timeout(200); tersimpan(p)
    cek(bentrok(p)[:2] == ["1", "bentrok"] and p.locator("#papan .blok.keras").count() == 2 and "1 bentrok" in p.locator("[data-langkah=plot]").inner_text(), "tetap diletakkan: dua kotak merah, 1 bentrok"); shot(p, "07_bentrok")
    p.click("#btnMasalah"); cek("Dosen CLV, HST mengajar dua kelas" in p.locator("#panelMasalah").inner_text(), "daftar masalah menyebut sebabnya")
    p.click("[data-izin]"); p.wait_for_selector(".swal2-input"); swal_ok(p); cek("Tulis alasannya" in p.locator(".swal2-popup").inner_text(), "izin tanpa alasan ditolak"); p.fill(".swal2-input", "Mengajar <i>bergantian</i>"); swal_ok(p); p.wait_for_timeout(500)
    cek(bentrok(p)[0] == "0" and "Mengajar <i>bergantian</i>" in p.locator("#panelMasalah").inner_text() and db("select count(*) from pesanruang.jd_izin")[0][0] == 1, "bentrok dibolehkan dengan alasan (teks di-escape)")
    p.click("[data-cabut]"); p.wait_for_timeout(500); cek(bentrok(p)[0] == "1", "izin bisa dicabut"); p.click("#btnMasalah")
    # bar bawah: pindah hari lewat pilihan, kunci, keluarkan
    kotak(p, "4B Sistem Informasi Geografis").click(); p.wait_for_selector("#barPilih:not([hidden])"); p.select_option("[data-atur=h]", "2"); p.wait_for_timeout(200); tersimpan(p)
    cek(posisi("4B Sistem Informasi Geografis")[0] == 2 and p.locator("[data-hari-tab='2']").get_attribute("aria-pressed") == "true" and bentrok(p)[0] == "0", "pindah ke Selasa lewat bar: papan ikut ke Selasa, bentrok hilang")
    p.click("[data-aksi=kunci]"); p.wait_for_timeout(100); tersimpan(p); cek(posisi("4B Sistem Informasi Geografis")[3] is True, "kotak dikunci")
    seret(p, kotak(p, "4B Sistem Informasi Geografis"), sel(p, "D:III.5", 9)); tersimpan(p); cek(posisi("4B Sistem Informasi Geografis")[2] == "III.6", "kotak terkunci tidak bisa diseret")
    if p.locator("#barPilih").is_hidden(): kotak(p, "4B Sistem Informasi Geografis").click()
    p.click("[data-aksi=kunci]"); p.wait_for_timeout(100); p.keyboard.press("Escape")
    # seret lintas hari: tahan di tab hari
    p.click("[data-hari-tab='1']"); seret(p, kotak(p, "2A Kalkulus Uji"), sel(p, "D:III.1", 9), lewat=p.locator("[data-hari-tab='3']")); tersimpan(p)
    cek(posisi("2A Kalkulus Uji")[0] == 3, f"menyeret sambil menahan di tab Rabu: pindah hari {posisi('2A Kalkulus Uji')}")
    # kembalikan ke laci
    seret(p, kotak(p, "2A Kalkulus Uji"), p.locator("#laci h3")); tersimpan(p); cek(posisi("2A Kalkulus Uji") is None, "dilepas di laci: keluar dari papan")
    # klik lalu klik (tanpa menyeret) + ruang SGLC menurut jatah
    p.click("[data-hari-tab='1']"); laci(p, "2A Kalkulus Uji").click(); idr = db("select id from pesanruang.jd_ruang where nama = '4B2'")[0][0]
    cek("boleh" in sel(p, f"L:{idr}", 2).get_attribute("class") and "larang" in sel(p, f"L:{idr}", 5).get_attribute("class"), "4B2: hijau di Senin sesi 1, merah di luar jatah"); sel(p, f"L:{idr}", 1).click(); tersimpan(p)
    cek(posisi("2A Kalkulus Uji") == (1, 1, "4B2", False), "klik kotak lalu klik sel: diletakkan di SGLC 4B2"); p.keyboard.press("Escape")
    # tampilan angkatan & dosen
    p.click("[data-tampilan=angkatan]"); cek([x.split("\n")[0] for x in p.locator(".mx-nama").all_inner_texts()] == ["2A", "2B", "4A", "4B", "6", "IUP 4", "S2"], f"tampilan angkatan: {[x for x in p.locator('.mx-nama').all_inner_texts()]}")
    seret(p, laci(p, "6A Kecerdasan Uji"), p.locator(".mx-baris[data-baris='S1|6|'] .sel[data-s='1']")); tersimpan(p); cek(posisi("6A Kecerdasan Uji")[:2] == (1, 1) and posisi("6A Kecerdasan Uji")[2] is not None, f"di tampilan angkatan ruang dipilihkan otomatis {posisi('6A Kecerdasan Uji')}")
    p.click("[data-tampilan=dosen]"); cek(p.locator(".mx-baris", has_text="CLV").first.locator(".blok").count() >= 2, "tampilan dosen: kuliah CLV sehari"); shot(p, "08_dosen")
    p.fill("#sorot", "hst"); cek(p.locator("#papan .blok.redup").count() > 0 and p.locator("#papan .blok:not(.redup)").first.inner_text().find("HST") >= 0, "sorot dosen HST, lainnya diredupkan"); p.fill("#sorot", "")
    p.click("[data-tampilan=ruang]"); p.click("[data-hari-tab='0']"); cek(p.locator(".mx-hari").count() == 5 and p.locator("#papan .blok").count() >= 5, "semua hari dalam satu papan"); p.click("[data-hari-tab='1']")
    # dua orang mengubah bersamaan
    db("update pesanruang.jd_simulasi set versi = versi + 1, diubah_oleh = (select id from core.orang where email = 'geodesi@ugm.ac.id') where nama = 'Simulasi 1'")
    seret(p, laci(p, "4A Geodesi Uji"), sel(p, "D:III.2", 5)); t = swal_teks(p); cek("baru saja diubah oleh Official Uji" in t, f"versi bersamaan: diberi tahu, tidak menimpa ({t[:80]!r})"); swal_ok(p); p.wait_for_timeout(900)
    cek(posisi("4A Geodesi Uji") is None and laci(p, "4A Geodesi Uji").count() == 1, "setelah muat ulang papan sesuai database")
    # jaringan putus: perubahan tetap di layar dan bisa disimpan lagi
    p.route("**/rpc/jd_simpan_posisi", lambda r: r.abort()); seret(p, laci(p, "4A Geodesi Uji"), sel(p, "D:III.2", 5)); p.wait_for_selector("[data-coba-lagi]:not([hidden])")
    cek("Belum tersimpan" in p.locator("[data-status-simpan]").inner_text() and posisi("4A Geodesi Uji") is None and kotak(p, "4A Geodesi Uji").count() == 1, "jaringan putus: diberi tahu, kotak tidak hilang dari layar")
    p.unroute("**/rpc/jd_simpan_posisi"); p.click("[data-coba-lagi]"); tersimpan(p); cek(posisi("4A Geodesi Uji") == (1, 5, "III.2", False) and p.locator("[data-coba-lagi]").is_hidden(), "Simpan lagi: tersimpan")
    p.keyboard.press("Control+z"); tersimpan(p); cek(posisi("4A Geodesi Uji") is None, "diurungkan lagi")


def uji_final_terbit(p):
    p.click("[data-sim=salin]"); p.wait_for_selector(".swal2-input"); cek(p.input_value(".swal2-input") == "Simulasi 2", "nama salinan diusulkan"); swal_ok(p); p.wait_for_timeout(800)
    cek(p.locator("#pilihSim option").all_inner_texts() == ["Simulasi 1", "Simulasi 2"] and p.locator("#papan .blok").count() > 0, "salinan dibuat dan langsung dibuka")
    p.click("[data-sim=okupansi]"); p.wait_for_selector(".jd-oku"); t = p.locator(".jd-oku").first.inner_text()
    sql = """select round(coalesce(sum(extract(epoch from sz.selesai - sl.mulai) / 60), 0) / ((select count(*) from pesanruang.ruang where kelompok = 'kuliah' and aktif and cek_bentrok) * %s) * 100, 1)::text
      from pesanruang.jd_simulasi s join pesanruang.jd_posisi p on p.simulasi_id = s.id join pesanruang.jd_kelas k on k.id = p.kelas_id join pesanruang.ruang r on r.kode = p.ruang and r.kelompok = 'kuliah' and r.aktif and r.cek_bentrok
      join private.jd_slot() sl on sl.no = p.slot join private.jd_slot() sz on sz.no = p.slot + k.pola[p.ke] - 1 where s.nama = 'Simulasi 1' and s.jenis = 'kuliah' and s.semester = '2026-2'"""
    a, c = (db(sql, n)[0][0].replace(".", ",") + "%" for n in (72 * 60, 50 * 60))
    cek("Simulasi 1" in t and "Simulasi 2" in t and a != "0,0%" and a in t, f"perkiraan okupansi: kedua simulasi dibandingkan, angkanya sama dengan database ({a} selama masa kuliah)")
    p.select_option("#okuJam", "kerja"); cek(c in p.locator(".jd-oku").first.inner_text() and "50 jam per ruang" in p.locator("#okuIsi").inner_text(), f"jam hitung 07.00-17.00 Senin-Jumat: {c}"); p.select_option("#okuRuang", "lab"); cek("Lab" in p.locator(".jd-oku").nth(1).inner_text(), "okupansi laboratorium bisa dipilih"); p.keyboard.press("Escape")
    with p.expect_download() as d: p.click("[data-sim=unduh]")
    cek("Simulasi 2.xlsx" in d.value.suggested_filename, f"draf bisa diunduh langsung dari papan: {d.value.suggested_filename}")
    p.click("[data-langkah=terbit]"); p.wait_for_selector("#tUnduh"); cek("Jadikan satu simulasi final dulu" in p.locator("#tIsi").inner_text(), "belum final: belum bisa terbit")
    p.locator("tr", has_text="Simulasi 2").locator("[data-final]").click(); t = swal_teks(p); cek("belum diletakkan" in t, "peringatan: masih ada pertemuan di luar papan"); swal_ok(p); p.wait_for_selector("#tTerbit", timeout=15000)
    teks = p.locator("#tIsi").inner_text(); n = int(teks.split("\n")[0].replace(".", "")); shot(p, "09_terbit", True)
    cek(n > 0 and "0\nagenda lama akan dihapus" in teks, f"pratinjau: {n} agenda akan ditambahkan"); cek(db("select count(*) from pesanruang.pesanan where sumber = 'jadwal'")[0][0] == 0, "pratinjau belum menulis ke Pesan Ruang")
    p.click("#tTerbit"); cek("Email tidak dikirim" in swal_teks(p), "konfirmasi terbit"); swal_ok(p); p.wait_for_selector("text=Pesan Ruang sudah sama", timeout=20000)
    cek(db("select count(*) from pesanruang.pesanan where sumber = 'jadwal'")[0][0] == n and "sudah terbit" in p.locator("[data-langkah=terbit]").inner_text(), f"{n} agenda terbit")
    r = db("select count(*), min(mulai)::text, min(ruang_kode), min(pic), bool_or(tanggal between '2027-03-29' and '2027-04-09' or tanggal in ('2027-03-08','2027-02-19')) from pesanruang.pesanan where acara = '4A Sistem Informasi Geografis'")[0]
    cek(r == (14, "07:15:00", "III.5", "CLV/HST", False), f"4A SIG: 14 Senin (tanpa UTS dan Nyepi), III.5, 07.15, CLV/HST {r}")
    p.click("[data-langkah=plot]"); p.wait_for_selector(".jd-pita.final"); seret(p, kotak(p, "4A Sistem Informasi Geografis"), sel(p, "D:III.6", 9)); p.wait_for_timeout(700)
    cek(posisi("4A Sistem Informasi Geografis", "Simulasi 2")[2] == "III.5" and p.locator("#btnUrung").count() == 0, "papan final terkunci")
    with p.expect_download() as d: p.click("[data-langkah=terbit]"); p.wait_for_selector("#tUnduh"); p.click("#tUnduh")
    f = OUT + "jadwal.xlsx"; d.value.save_as(f); import openpyxl, warnings; warnings.simplefilter("ignore"); wb = openpyxl.load_workbook(f)
    cek(d.value.suggested_filename == "Jadwal Kuliah Genap 2026-2027 Simulasi 2.xlsx" and wb.sheetnames == ["Matriks", "Untuk SIMASTER", "Per dosen", "Mengulang"], f"Excel: {d.value.suggested_filename}")
    rows = [r for r in wb["Untuk SIMASTER"].iter_rows(min_row=4, values_only=True)]; x = [r for r in rows if r[3] == "Sistem Informasi Geografis" and r[0] == "S1" and r[6] == "A"][0]
    cek(len(rows) == db("select sum(cardinality(pola)) from pesanruang.jd_kelas")[0][0] and x[9:13] == ("Senin", "07.15", "08.55", "III.5") and x[8] == 70 and str(x[14]).startswith("CLV"), f"lembar SIMASTER: satu baris per pertemuan {x[9:13]}")
    cek(any("4A Sistem Informasi Geografis\nCLV/HST" == c for r in wb["Matriks"].iter_rows(values_only=True) for c in r if c), "lembar matriks memuat kotak 4A SIG")
    rows = list(wb["Mengulang"].iter_rows(values_only=True)); kep = next(r for r in rows if r[0] == "Program"); isi = {r[3]: dict(zip(kep[5:], r[5:])) for r in rows if r[0] == "S1"}
    cek(kep[5:8] == ("Mahasiswa 4A", "Mahasiswa 4B", "Mahasiswa 6") and (isi["Kalkulus Uji"]["Mahasiswa 4A"], isi["Kalkulus Uji"]["Mahasiswa 4B"]) == ("(B)", "A, (B)") and not isi["Sistem Informasi Geografis"]["Mahasiswa 4A"] and "B" in str(isi["Sistem Informasi Geografis"]["Mahasiswa 6"]), f"lembar Mengulang: kelas yang bisa diambil tiap kelompok {isi['Kalkulus Uji']}")
    q = buka(p.context.browser, GEO, "Official"); siap(q); q.evaluate("document.querySelector('#nextMonth').click()"); q.wait_for_timeout(600)
    if "Februari 2027" not in q.locator("#currentMonthLabel").inner_text(): q.close(); print("   (lewati pemeriksaan tampilan Pesan Ruang: bulan berjalan bukan Januari 2027)")
    else:
        q.locator(".cal-day", has_text="8").first.click(); q.wait_for_timeout(700); b = q.locator("#lapisAgenda .ab", has_text="4A Sistem Informasi").first; cek(b.count() == 1, "Pesan Ruang: 4A SIG tampil di Senin 8 Februari"); b.click(); q.wait_for_selector(".det-kepala")
        t = q.locator(".swal2-popup").inner_text(); cek("Terbit dari Simulasi Jadwal" in t and "diterbitkan Sigit Uji" in t and q.locator("#detPeserta").input_value() == "70" and q.locator("#editBtn").count() == 1, "detail: asal agenda, jumlah partisipan, bisa diubah pengelola jadwal"); q.close()


def uji_ujian(p):
    p.click(".jd-tab [data-tab=ujian]"); p.wait_for_selector(".jd-pesan [data-sim=baru]"); cek("Belum ada simulasi UTS" in p.locator("#isi").inner_text(), "tab ujian: belum ada simulasi UTS")
    p.click(".jd-pesan [data-sim=baru]"); p.wait_for_selector(".swal2-input"); swal_ok(p); p.wait_for_selector(".uj-baris")
    unit = db("select count(*) from pesanruang.jd_mk where ujian")[0][0]; cek(p.locator("#laci .blok").count() == unit and p.locator(".uj-baris").count() == 10 and p.locator(".uj-kepala > div").count() == 4, f"{unit} ujian di laci, 10 hari x 3 sesi")
    s = lambda t, i: p.locator(f".uj-sel[data-t='{t}'][data-i='{i}']")
    p.click("#laci [data-aksi=susun]"); p.click("#susunMulai"); p.wait_for_selector("#susunPasang", timeout=60000); cek(f"{unit} dari {unit} ujian mendapat tempat" in p.locator("#susunIsi").inner_text(), "susun otomatis UTS: semua mendapat tempat"); p.click("#susunPasang"); p.wait_for_selector("#modalUtama", state="hidden"); tersimpan(p); shot(p, "09a_susun_uts")
    cek(db("select count(*), count(*) filter (where cardinality(ruang) + cardinality(ruang_luar) > 0) from pesanruang.jd_ujian")[0] == (unit, unit) and db("select count(*) from pesanruang.jd_simulasi s cross join lateral private.jd_periksa_ujian(s.id) m where s.jenis = 'uts' and m.keras")[0][0] == 0, "ujian tersimpan lengkap dengan ruang, database menemukan 0 bentrok")
    p.click("#btnUrung"); tersimpan(p); cek(db("select count(*) from pesanruang.jd_ujian")[0][0] == 0, "ujian diurungkan")
    seret(p, laci(p, "Sistem Informasi Geografis"), s("2027-03-29", 1)); tersimpan(p)
    r = db("select u.tanggal::text, u.sesi, u.ruang from pesanruang.jd_ujian u"); cek(len(r) == 1 and r[0][:2] == ("2027-03-29", 1) and len(r[0][2]) >= 1, f"SIG ujian Senin sesi 1, ruang dipilihkan {r}")
    seret(p, laci(p, "Geodesi Uji"), s("2027-03-29", 1), lepas=False); cek("larang" in s("2027-03-29", 1).get_attribute("class") and "diujikan bersamaan" in p.locator(".jd-hantu p").inner_text() and "boleh" in s("2027-03-29", 2).get_attribute("class"), "MK semester 4 lain: sesi yang sama merah, sesi lain hijau"); shot(p, "10_ujian_seret")
    b = s("2027-03-29", 2).bounding_box(); p.mouse.move(b["x"] + 40, b["y"] + 20, steps=5); p.mouse.up(); tersimpan(p); cek(bentrok(p)[0] == "0", "dilepas di sesi 2: tanpa bentrok")
    laci(p, "Proyeksi Peta Uji").click(); cek("hati" in s("2027-03-29", 3).get_attribute("class") and "boleh" in s("2027-03-30", 1).get_attribute("class"), "ujian ketiga sehari: kuning (batas 2)"); s("2027-03-29", 3).click(position={"x": 200, "y": 8}); tersimpan(p)
    cek(int(bentrok(p)[2]) >= 3, "catatan padat untuk semester 4"); p.select_option("[data-atur=t]", "2027-03-30"); p.wait_for_timeout(200); tersimpan(p); cek(bentrok(p)[2] == "0", "dipindah ke Selasa lewat bar: catatan hilang")
    ruang = db("select u.ruang from pesanruang.jd_ujian u join pesanruang.jd_mk m on m.id = u.jd_mk join siporto.mata_kuliah c on c.id = m.mk_id where c.nama = 'Proyeksi Peta Uji'")[0][0]
    for k in ruang: p.locator(f"[data-ruang='D:{k}']").uncheck(); p.wait_for_timeout(80)
    cek("Belum ada ruang" in p.locator(".blok.pilih").inner_text(), "ruang bisa dikosongkan"); p.locator("[data-ruang='D:III.5']").check(); p.wait_for_timeout(100); cek("80 kursi untuk 140 peserta" in p.locator(".uj-daya").inner_text() and bentrok(p)[0] == "1", "ruang kurang: kapasitas bentrok")
    p.click("[data-aksi=usul]"); p.wait_for_timeout(150); cek(bentrok(p)[0] == "0", "Pilihkan ruang membereskannya"); tersimpan(p); shot(p, "11_ujian")
    seret(p, laci(p, "Kalkulus Uji"), s("2027-03-29", 1), lepas=False); t = p.locator(".jd-hantu p").inner_text(); cek("hati" in s("2027-03-29", 1).get_attribute("class") and "Semester 4 yang mengulang Kalkulus Uji" in t, f"ujian semester 2 dan 4 serentak: kuning, menyulitkan yang mengulang ({t!r})")
    p.keyboard.press("Escape"); p.mouse.up(); p.wait_for_timeout(200)
    p.click("#btnSesi"); p.wait_for_selector("#fSesi"); p.click("#sesiTambah"); p.fill("#ujMaks", "1"); p.click("#fSesi button[type=submit]"); p.wait_for_selector("#fSesi", state="detached"); p.wait_for_timeout(400)
    cek(p.locator(".uj-kepala > div").count() == 5 and "15.15–17.15" in p.locator(".uj-kepala").inner_text() and int(bentrok(p)[2]) >= 2, "sesi ke-4 ditambah, batas 1 ujian per hari langsung diperiksa")
    p.click("[data-langkah=terbit]"); p.wait_for_selector("[data-final]"); p.click("[data-final]"); swal_ok(p); p.wait_for_selector("#tTerbit"); p.click("#tTerbit"); swal_ok(p); p.wait_for_selector("text=Pesan Ruang sudah sama", timeout=15000)
    cek(db("select count(distinct acara) from pesanruang.pesanan where acara like 'UTS %%'")[0][0] == 3 and db("select count(*) from pesanruang.pesanan where acara = 'UTS Sistem Informasi Geografis (4A, 4B)' and tanggal = '2027-03-29' and mulai = '07:15'")[0][0] >= 1, "UTS terbit di Pesan Ruang dengan nama & jam yang benar")
    p.click("[data-ujian=uas]"); p.wait_for_selector(".jd-pesan"); cek("UAS" in p.locator("#isi").inner_text() and p.url.endswith("#ujian/uas/terbit"), "UAS terpisah")
    p.click("#tTarik", timeout=1000) if p.locator("#tTarik").count() else None
    p.click("[data-ujian=uts]"); p.wait_for_selector("#tTarik"); p.click("#tTarik"); swal_ok(p); p.wait_for_timeout(1200); cek(db("select count(*) from pesanruang.pesanan where acara like 'UTS %%'")[0][0] == 0 and db("select count(*) from pesanruang.pesanan where sumber = 'jadwal'")[0][0] > 0, "UTS ditarik, jadwal kuliah tetap")


def uji_aturan(p):
    """Aturan dari chat Sekprodi 1 Jan 2027, di simulasi tersendiri."""
    aturan = lambda: db("select aturan from pesanruang.jd_semester where kode = '2026-2'")[0][0]
    p.click(".jd-tab [data-tab=kuliah]"); p.click("[data-langkah=plot]"); p.wait_for_selector("#papan .mx-baris"); p.click("[data-sim=baru]"); p.wait_for_selector(".swal2-input"); p.fill(".swal2-input", "Aturan"); swal_ok(p); p.wait_for_timeout(900)
    # jam dianjurkan kosong & ruang prioritas di papan
    p.click("[data-tampilan=ruang]"); p.click("[data-hari-tab='5']"); t = p.locator(".mx-pita").inner_text()
    cek("Dianjurkan kosong" in t and "RKD" in t and "Salat Jumat" in t and p.locator(".mx-baris").first.locator(".sel.anjur").count() == 3, f"Jumat: pita jam dianjurkan kosong dan salat Jumat {t!r}")
    cek(p.locator(".mx-nama", has_text="III.3").inner_text().split("\n") == ["III.3", "45 kursi", "untuk S2, S3, IUP"] and p.locator(".mx-nama .utama").count() == 3, "III.3, III.4, III.7 diberi keterangan prioritas S2, S3, IUP")
    laci(p, "4A Sistem Informasi Geografis").click(); kls = lambda s: sel(p, "D:III.5", s).get_attribute("class")
    cek("boleh" in kls(1) and "imbau" in kls(3) and "imbau" in kls(5) and "larang" in kls(6) and "boleh" in kls(7), "warna Jumat: 07.15 hijau, 09.00-11.00 biru, salat Jumat merah"); shot(p, "13_jumat")
    sel(p, "D:III.5", 3).click(); tersimpan(p); cek(posisi("4A Sistem Informasi Geografis", "Aturan") == (5, 3, "III.5", False) and not p.locator(".swal2-popup").count() and bentrok(p)[0] == "0" and bentrok(p)[4] == "1" and p.locator("#papan .blok.imbau").count() == 1, f"tetap bisa diletakkan di Jumat 09.00: hanya imbauan {bentrok(p)}")
    p.click("#btnMasalah"); t = p.locator("#panelMasalah").inner_text(); cek("Imbauan 1" in t and "Jumat 09.00–11.00 dianjurkan kosong untuk kuliah umum" in t and p.locator("[data-izin]").count() == 0, "daftar masalah: kelompok Imbauan"); p.click("#btnMasalah")
    # dialog
    p.click("#btnAturan"); p.wait_for_selector("#fAtur"); p.wait_for_timeout(500)
    cek(p.locator("#atrUrut li").count() == 23 and p.locator("#atrUrut .tetap").count() == 4 and [x.split("\n")[0] for x in p.locator("#atrUrut h4").all_inner_texts()][0].startswith("Wajib") and p.locator("[data-isi]:visible").count() == 1, "dialog aturan: 23 aturan kuliah berurutan, 4 selalu wajib")
    p.click("[data-bag=ujian]"); cek(p.locator("#atrUrut li").count() == 10, "10 aturan ujian"); p.click("[data-bag=kuliah]")
    p.select_option("[data-tk=jamkosong]", "3"); cek("Jam yang dianjurkan kosong" in p.locator("#atrUrut h4.keras + ol").inner_text() and p.locator("[data-bawaan]").count() == 1, "tingkat dinaikkan: aturannya pindah ke kelompok Wajib"); shot(p, "14_aturan_urut")
    p.click("#fAtur [data-tab=ft]"); ft = p.locator("#atrFt tr[data-i]"); cek(ft.count() == 5 and "Belum ada di SIPORTO" in ft.nth(0).inner_text() and "07.00–09.30" in ft.nth(0).inner_text(), "jadwal pasti: 5 MK FT, nama yang belum ada di SIPORTO ditandai")
    ft.nth(0).locator("[name=mk]").fill("kalkulus uji"); ft.nth(0).locator("[name=mk]").press("Tab"); cek("Kurikulum 2026, semester 2" in ft.nth(0).inner_text(), "nama dicocokkan dengan SIPORTO tanpa membedakan huruf besar")
    for h, c in ((1, False), (2, True), (3, False), (4, True)): ft.nth(0).locator(f"[name=hari][value='{h}']").set_checked(c)
    ft.nth(1).locator(".btn-hapus").click(); cek(p.locator("#atrFt tr[data-i]").count() == 4 and p.locator("#atrFt tr[data-i] [name=mk]").first.input_value() == "kalkulus uji", "baris dihapus, isian lain tetap"); shot(p, "15_aturan_ft")
    p.click("#fAtur [data-tab=ruang]"); p.locator("[data-ruang='III.5'][value=IUP]").check(); p.locator("[data-ruang='III.7'][value=S3]").uncheck(); shot(p, "16_aturan_ruang")
    p.click("#fAtur [data-tab=kosong]"); p.click("[data-tambah=kosong]"); b = p.locator(".atr-jam").nth(1); b.locator("[name=hari]").select_option("1"); b.locator("[name=mulai]").fill("11:00"); b.locator("[name=selesai]").fill("10:00"); b.locator("[name=ket]").fill("<b>sharing</b>")
    p.click("#fAtur button[type=submit]"); p.wait_for_selector(".toast.bad"); cek("Jam kosong hari Senin tidak valid" in p.locator(".toast.bad").inner_text() and p.locator("#fAtur").is_visible(), "jam terbalik ditolak, isian tidak hilang")
    b.locator("[name=mulai]").fill("10:00"); b.locator("[name=selesai]").fill("11:00"); p.click("#fAtur button[type=submit]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_timeout(500); a = aturan()
    cek(a["bracket"][0] == {"mk": "kalkulus uji", "hari": [2, 4], "sesi": 1, "mulai": "07:00"} and len(a["bracket"]) == 4 and a["ruang"]["III.5"] == ["IUP"] and a["ruang"]["III.7"] == ["IUP", "S2", "MBR"] and [k["hari"] for k in a["kosong"]] == [1, 5] and a["tingkat"]["jamkosong"] == 3, f"keempat bagian tersimpan {a['kosong']}")
    cek(bentrok(p)[0] == "1" and p.locator("#papan .blok.keras").count() == 1, "tingkat baru langsung berlaku di papan: imbauan tadi menjadi bentrok")
    p.click("[data-hari-tab='1']"); cek("<b>sharing</b>" in p.locator(".mx-pita").inner_text() and p.locator(".mx-pita b b").count() == 0, "keterangan jam kosong di-escape")
    # jadwal pasti FT di papan
    sg = "L:" + db("select id::text from pesanruang.jd_ruang where nama like 'SGLC (%%' and semester = '2026-2'")[0][0]; laci(p, "2A Kalkulus Uji").click(); cek("larang" in sel(p, sg, 1).get_attribute("class"), "Kalkulus di Senin sesi 1: merah"); p.click("[data-hari-tab='2']")
    cek("boleh" in sel(p, sg, 1).get_attribute("class") and "larang" in sel(p, sg, 4).get_attribute("class") and "Jam MK FT smt 2 Kalkulus Uji" in p.locator(".mx-pita").inner_text(), "Kalkulus di Selasa: hanya sesi 1 yang hijau"); sel(p, sg, 1).click(); tersimpan(p)
    cek(p.locator("[data-atur=s] option:checked").inner_text() == "07.00–08.40" and "Jadwal pasti FT: Selasa atau Kamis sesi 1 (07.00–09.30)" in p.locator("#barPilih").inner_text(), "jamnya memakai jam fakultas 07.00"); p.keyboard.press("Escape")
    laci(p, "2B Hitung Perataan Uji").click(); cek("hati" in sel(p, sg, 2).get_attribute("class") and "boleh" in sel(p, sg, 7).get_attribute("class"), "MK lain semester 2 di jam MK FT: kuning"); p.keyboard.press("Escape")
    # cek mengulang
    laci(p, "2B Kalkulus Uji").click(); sel(p, sg, 3).click(); tersimpan(p); p.keyboard.press("Escape"); p.click("[data-hari-tab='5']"); kotak(p, "4A Sistem Informasi Geografis").click(); p.select_option("[data-atur=h]", "2"); p.wait_for_timeout(150); p.select_option("[data-atur=s]", "2"); p.wait_for_timeout(150); tersimpan(p); p.keyboard.press("Escape")
    cek(posisi("2B Kalkulus Uji", "Aturan")[:2] == (2, 2) and posisi("4A Sistem Informasi Geografis", "Aturan")[:2] == (2, 2) and bentrok(p)[0] == "0" and bentrok(p)[2] == "1", f"kedua kelas Kalkulus bersamaan dengan 4A SIG: satu perhatian {bentrok(p)}")
    p.click("#btnMengulang"); p.wait_for_selector("#ulIsi table"); r = p.locator("#ulIsi tr", has_text="Kalkulus Uji"); cek([x.strip() for x in r.locator("td").all_inner_texts()][:5] == ["Kalkulus Uji", "2", "Tidak bisa", "A, B", "A, B"] and "1 dari" in p.locator("#modalIsi .jd-hitung").first.inner_text(), f"cek mengulang: 4A tidak bisa, 4B bisa {[x.strip() for x in r.locator('td').all_inner_texts()]}"); shot(p, "17_mengulang")
    p.check("#ulHanya"); cek(p.locator("#ulIsi .tak").count() == 1 and p.locator("#ulIsi tbody tr:not(.kohor)").count() == 1, "saringan: hanya yang tertutup"); p.click("#ulIsi .tak button"); p.wait_for_selector("#modalUtama", state="hidden")
    cek("Kalkulus Uji" in p.locator("#papan .blok.pilih").inner_text() and "4A tidak bisa mengulang Kalkulus Uji" in p.locator("#barPilih .bar-masalah").inner_text(), "klik Tidak bisa: kotaknya dibuka di papan dengan sebabnya"); p.keyboard.press("Escape")
    # ruang yang diusulkan mengikuti prioritas
    p.click("[data-tampilan=angkatan]"); p.click("[data-hari-tab='3']"); laci(p, "4IUP Sistem Informasi Geografis").click(); p.locator(".mx-baris[data-baris='IUP|4|'] .sel[data-s='1']").click(); tersimpan(p); cek(posisi("4IUP Sistem Informasi Geografis", "Aturan")[2] == "III.4", f"IUP diusulkan ke ruang prioritasnya {posisi('4IUP Sistem Informasi Geografis', 'Aturan')}"); p.keyboard.press("Escape"); p.click("[data-tampilan=ruang]")
    p.click("[data-langkah=mk]"); p.wait_for_selector("#tabelMk"); cek("Jadwal pasti FT: Selasa atau Kamis sesi 1 (07.00–09.30)" in p.locator("#tabelMk tr", has_text="Kalkulus Uji").first.inner_text(), "tabel MK menyebut jadwal pastinya")
    p.click("[data-langkah=plot]"); p.wait_for_selector("#papan .mx-baris"); p.click("#btnAturan"); p.wait_for_selector("#fAtur"); p.click("[data-bawaan]"); cek(p.locator("[data-tk=jamkosong]").input_value() == "1" and p.locator("[data-bawaan]").count() == 0, "kembalikan ke urutan bawaan"); p.click("#modalUtama .close"); cek(aturan()["tingkat"]["jamkosong"] == 3, "ditutup tanpa menyimpan: tidak berubah")
    p.click("[data-sim=hapus]"); swal_ok(p); p.wait_for_timeout(900); db("update pesanruang.jd_semester set aturan = '{}'"); cek(aturan()["tingkat"]["jamkosong"] == 1 and len(aturan()["bracket"]) == 5, "aturan dikembalikan ke bawaan untuk uji berikutnya")


def uji_istirahat(p):
    """Batas kelas per hari dan jeda (permintaan Calvin 1 Jan 2027 malam), saat kotak diletakkan sendiri."""
    p.click("[data-sim=baru]"); p.wait_for_selector(".swal2-input"); p.fill(".swal2-input", "Istirahat"); swal_ok(p); p.wait_for_timeout(900)
    p.click("[data-tampilan=ruang]"); p.click("[data-hari-tab='1']"); laci(p, "4A Sistem Informasi Geografis").click(); sel(p, "D:III.5", 1).click(); tersimpan(p)
    laci(p, "4A Praktikum Sistem Informasi Geografis").click(); k = lambda s: sel(p, "D:III.5", s).get_attribute("class"); cek("hati" in k(3) and "hati" not in k(4) and "hati" not in k(7), f"menempel pada kuliah 4A sebelumnya: kuning; berselang satu slot: tidak {k(3)!r} {k(4)!r}"); shot(p, "18_jeda")
    sel(p, "D:III.5", 3).click(); tersimpan(p); p.click("#btnMasalah"); t = p.locator("#panelMasalah").inner_text(); cek("Mahasiswa 4A tidak punya jeda: 4A Sistem Informasi Geografis (Senin 07.15–08.55) lalu 4A Praktikum Sistem Informasi Geografis (09.00–11.30)" in t, f"daftar masalah menyebut urutan kelasnya {t[:200]!r}"); p.click("#btnMasalah")
    p.click("#btnAturan"); p.wait_for_selector("#fAtur"); p.click("[data-tab=istirahat]"); cek([p.input_value(f"[name=ist_{x}]") for x in ("maks", "maks_dosen", "jeda")] == ["3", "3", "40"], "dialog: 3 kelas sehari, jeda 40 menit"); p.fill("[name=ist_maks]", "1"); p.fill("[name=ist_jeda]", "0"); p.locator("[name=ist_jeda]").press("Tab"); shot(p, "18a_batas_harian")
    p.click("[data-tab=urut]"); t = p.locator("#atrUrut").inner_text(); cek("batas kelas per hari (1 kelas)" in t and "di antara dua kelas (0 menit)" in t, "urutan prioritas menyebut angkanya"); p.click("#fAtur button[type=submit]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_selector("#papan .mx-baris"); p.wait_for_timeout(300)
    cek(db("select aturan -> 'istirahat' from pesanruang.jd_semester where kode = '2026-2'")[0][0] == {"maks": 1, "maks_dosen": 3, "jeda": 0}, "batas dan jeda tersimpan"); p.click("#btnMasalah"); t = p.locator("#panelMasalah").inner_text(); cek("Mahasiswa 4A punya 2 kelas hari Senin (batas 1)" in t and "tidak punya jeda" not in t, "batas 1 kelas: dua kelas sehari disebut; jeda 0 tidak diperiksa"); p.click("#btnMasalah")
    db("update pesanruang.jd_semester set aturan = aturan || '{\"istirahat\":{\"maks\":3,\"maks_dosen\":3,\"jeda\":40}}'"); p.reload(); p.wait_for_selector("#laci [data-aksi=susun]")
    p.click("#laci [data-aksi=susun]"); p.check("[name=cara][value=ulang]"); p.click("#susunMulai"); p.wait_for_selector("#susunPasang", timeout=90000); cek("Semua aturan terpenuhi" in p.locator("#susunIsi").inner_text(), "susun otomatis juga mematuhi batas harian dan jeda"); p.click("#susunPasang"); p.wait_for_selector("#modalUtama", state="hidden"); tersimpan(p)
    cek(db("select count(*) from pesanruang.jd_simulasi s cross join lateral private.jd_periksa(s.id) m where s.nama = 'Istirahat' and m.jenis in ('maksmhs','jedamhs','maksdosen','jedadosen')")[0][0] == 0, "database: tidak ada kelas menempel atau lebih dari 3 sehari")


def uji_ruang(p):
    """Ruang briefing praktikum (1.1) dan daftar kuliah di SGLC, dengan aturan bawaan."""
    db("update siporto.mata_kuliah set nama = 'Praktikum Survei GNSS Uji' where nama = 'Praktikum Sistem Informasi Geografis'"); p.reload(); p.wait_for_selector("#laci [data-aksi=susun]")
    p.click("[data-sim=baru]"); p.wait_for_selector(".swal2-input"); p.fill(".swal2-input", "Ruang"); swal_ok(p); p.wait_for_timeout(900); p.click("[data-tampilan=ruang]"); p.click("[data-hari-tab='2']")
    cek(p.locator(".mx-baris[data-baris='D:1.1'] .mx-nama").inner_text().split("\n")[-1] == "untuk briefing praktikum", "1.1 diberi keterangan briefing praktikum")
    lap = db("select 'L:' || id from pesanruang.jd_ruang where semester = '2026-2' and nama = 'Lapangan'")[0][0]; sg = db("select 'L:' || id from pesanruang.jd_ruang where semester = '2026-2' and nama like 'SGLC (%%'")[0][0]; k = lambda r, x=1: sel(p, r, x).get_attribute("class")
    laci(p, "2A Hitung Perataan Uji").click(); cek("hati" in k("D:1.1") and "boleh" in k("D:III.5") and "hati" in k(sg), f"MK semester 2 yang tidak terdaftar: III.5 hijau, 1.1 dan SGLC kuning {k('D:1.1')!r} {k('D:III.5')!r} {k(sg)!r}"); shot(p, "20_ruang")
    sel(p, "D:1.1", 1).click(); tersimpan(p); p.click("#btnMasalah"); cek("1.1 disisihkan untuk briefing praktikum" in p.locator("#panelMasalah").inner_text() and bentrok(p)[0] == "0", "tetap bisa dipakai bila terpaksa: hanya perhatian"); p.click("#btnMasalah"); p.click("#btnUrung"); tersimpan(p)
    # praktikum lapangan: briefing otomatis di 1.1, kecuali sedang dipakai
    laci(p, "4A Praktikum Survei GNSS Uji").click(); sel(p, lap, 7).click(); tersimpan(p); arah = lambda l: db("select q.hari, q.slot, q.arah from pesanruang.jd_posisi q join pesanruang.jd_simulasi s on s.id = q.simulasi_id and s.nama = 'Ruang' join pesanruang.jd_kelas k on k.id = q.kelas_id and k.label = %s join pesanruang.jd_mk m on m.id = k.jd_mk join siporto.mata_kuliah c on c.id = m.mk_id where c.nama = 'Praktikum Survei GNSS Uji'", l)[0]
    cek(arah("A") == (2, 7, "1.1") and p.locator("#papan .blok[data-arah]").inner_text().startswith("Briefing"), f"praktikum di Lapangan langsung mendapat briefing di 1.1 {arah('A')}")
    p.click("[data-hari-tab='3']"); laci(p, "Infrastruktur Uji").click(); sel(p, "D:1.1", 7).click(); tersimpan(p); laci(p, "4B Praktikum Survei GNSS Uji").click(); sel(p, lap, 7).click(); tersimpan(p); cek(arah("B") == (3, 7, None) and bentrok(p)[0] in "01", f"1.1 sudah dipakai di jam itu: tanpa ruang briefing, tidak menabrak {arah('B')}"); shot(p, "20a_briefing")
    # dialog
    p.click("#btnAturan"); p.wait_for_selector("#fAtur"); p.click("[data-tab=sglc]"); p.wait_for_function("document.querySelectorAll('#atrSglc small').length === 7"); cek(p.locator("[name=sglcSem]:checked").count() == 1 and p.locator("[name=sglcSem][value='1']").is_checked() and p.locator("[name=sglcMk]").count() == 7 and p.locator("[name=sglcMk]").nth(5).input_value() == "Keterampilan Masa Depan Berkelanjutan", "dialog: semester 1 dan tujuh MK di SGLC"); shot(p, "20b_sglc")
    p.locator("#atrSglc [data-hapus]").first.click(); cek(p.locator("[name=sglcMk]").count() == 6, "MK bisa dihapus dari daftar"); p.click("[data-tambah=sglc]"); p.locator("[name=sglcMk]").last.fill("kalkulus uji"); p.locator("[name=sglcMk]").last.press("Tab"); cek("Semester 2" in p.locator("#atrSglc > div").last.inner_text(), "nama yang ditambahkan dicocokkan dengan SIPORTO")
    p.click("[data-tab=ruang]"); cek(p.locator("[data-briefing]:checked").evaluate_all("xs => xs.map(x => x.value)") == ["1.1"], "dialog: ruang briefing 1.1"); p.check("[data-briefing][value='III.2']"); shot(p, "20c_ruang_briefing"); p.click("#fAtur button[type=submit]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_timeout(400)
    a = db("select aturan from pesanruang.jd_semester where kode = '2026-2'")[0][0]; cek(a["briefing"] == ["1.1", "III.2"] and a["sglc"]["semester"] == [1] and "kalkulus uji" in a["sglc"]["mk"] and "Aljabar Linear" not in a["sglc"]["mk"], "daftar tersimpan")
    p.click("[data-hari-tab='4']"); laci(p, "2A Kalkulus Uji").click(); cek("hati" in k("D:III.5") and "hati" not in k(sg), "MK yang ditambahkan ke daftar: kini SGLC yang dianjurkan"); p.click("[data-langkah=mk]"); p.wait_for_selector("#tabelMk tbody tr[data-mk]"); cek("Kuliah di SGLC" in p.locator("#tabelMk tr", has_text="Kalkulus Uji").first.inner_text(), "tabel MK menyebut kuliah di SGLC")
    # susun otomatis mengikuti daftar yang sama
    p.click("[data-langkah=plot]"); p.click("#laci [data-aksi=susun]"); p.check("[name=cara][value=ulang]"); p.click("#susunMulai"); p.wait_for_selector("#susunPasang", timeout=90000); p.click("#susunPasang"); p.wait_for_selector("#modalUtama", state="hidden"); tersimpan(p)
    cek(db("select count(*) from pesanruang.jd_simulasi s cross join lateral private.jd_periksa(s.id) m where s.nama = 'Ruang' and m.jenis in ('sglc','ruangbriefing')")[0][0] == 0 and arah("A")[2] in ("1.1", "III.2") and arah("B")[2] in ("1.1", "III.2"), f"susun otomatis: kuliah di tempatnya, kedua praktikum mendapat ruang briefing {arah('A')} {arah('B')}")
    p.click("[data-sim=hapus]"); swal_ok(p); p.wait_for_timeout(900); db("update siporto.mata_kuliah set nama = 'Praktikum Sistem Informasi Geografis' where nama = 'Praktikum Survei GNSS Uji'"); db("update pesanruang.jd_semester set aturan = '{}'"); p.reload(); p.wait_for_selector("#pilihSim")
    p.select_option("#pilihSim", label="Istirahat"); p.wait_for_selector("#laci [data-aksi=susun]")


def uji_ambil(p):
    """Jadwal Genap 2026/2027 dipakai lagi di Genap 2027/2028."""
    p.click("#laci [data-aksi=ambil]"); p.wait_for_selector("#modalIsi p"); cek("Belum ada semester genap lain" in p.locator("#modalIsi").inner_text(), "belum ada semester genap lain: dijelaskan"); p.click("#modalIsi [data-tutup]")
    p.select_option("#pilihSemester", "+"); p.wait_for_selector("#fKal"); p.fill("#kalTahun", "2027"); p.check("[name=smt][value='2']", force=True); p.wait_for_timeout(200); p.click("#fKal button[type=submit]"); p.wait_for_selector("#modalUtama", state="hidden"); p.wait_for_function("document.querySelector('#pilihSemester').value === '2027-2'")
    p.click("[data-langkah=mk]"); p.wait_for_selector("#btnAmbil"); p.click("#btnAmbil"); p.wait_for_selector("#ambKirim:not([disabled])")
    n = db("select count(*) from pesanruang.jd_posisi p join pesanruang.jd_simulasi s on s.id = p.simulasi_id where s.nama = 'Istirahat'")[0][0]; m = db("select count(*) from pesanruang.jd_mk where semester = '2026-2'")[0][0]
    p.select_option("#ambSim", label="Istirahat"); p.wait_for_timeout(150); t = p.locator("#ambIsi").inner_text(); cek(p.locator("#ambSem option").all_inner_texts() == ["Genap 2026/2027"] and f"{n} dari {n} pertemuan" in t and f"Tambahkan {m} mata kuliah" in t and p.locator("#ambKirim").inner_text() == "Pasang ke Simulasi 1", f"ringkasan sebelum diambil {t[:160]!r}"); shot(p, "19_ambil")
    p.uncheck("#ambTambah"); cek(p.locator("#ambKirim").is_disabled() and "0 dari 0" in p.locator("#ambIsi").inner_text(), "tanpa menambah mata kuliah: belum ada yang bisa dipakai"); p.check("#ambTambah")
    p.click("#ambKirim"); p.wait_for_selector("#modalJudul:has-text('sudah diambil')", timeout=20000); t = p.locator("#modalIsi").inner_text(); cek(f"{n} dari {n} pertemuan terpasang di Simulasi 1, tanpa bentrok" in t, f"hasilnya diringkas {t[:120]!r}"); shot(p, "19a_diambil"); p.click("#modalIsi [data-tutup]")
    sama = """select count(*) from pesanruang.jd_posisi a join pesanruang.jd_simulasi s on s.id = a.simulasi_id and s.nama = 'Istirahat' join pesanruang.jd_kelas k on k.id = a.kelas_id join pesanruang.jd_mk m on m.id = k.jd_mk
      join pesanruang.jd_mk m2 on m2.semester = '2027-2' and m2.mk_id = m.mk_id and m2.program = m.program join pesanruang.jd_kelas k2 on k2.jd_mk = m2.id and k2.jenis = k.jenis and k2.label = k.label and k2.kuota = k.kuota and k2.pola = k.pola
      join pesanruang.jd_posisi b on b.kelas_id = k2.id and b.ke = a.ke and b.hari = a.hari and b.slot = a.slot and b.ruang is not distinct from a.ruang and (a.ruang_luar is null) = (b.ruang_luar is null)"""
    cek(db(sama)[0][0] == n and p.locator("#laci .blok").count() == 0 and p.locator("#papan .mx-baris").count() > 0, f"{n} pertemuan di hari, jam, dan ruang yang sama; papan langsung terbuka")
    cek(db("select count(*) from (select orang_id, k.label, m.mk_id, m.program, k.jenis from pesanruang.jd_pengampu g join pesanruang.jd_kelas k on k.id = g.kelas_id join pesanruang.jd_mk m on m.id = k.jd_mk where m.semester = '2026-2' except select orang_id, k.label, m.mk_id, m.program, k.jenis from pesanruang.jd_pengampu g join pesanruang.jd_kelas k on k.id = g.kelas_id join pesanruang.jd_mk m on m.id = k.jd_mk where m.semester = '2027-2') x")[0][0] == 0, "dosennya ikut")
    # ujian: hari ujian ke-n
    p.click(".jd-tab [data-tab=ujian]"); p.wait_for_selector("#btnAmbil"); p.click("#btnAmbil"); p.wait_for_selector("#ambKirim:not([disabled])"); t = p.locator("#ambIsi").inner_text(); u = db("select count(*) from pesanruang.jd_ujian u join pesanruang.jd_simulasi s on s.id = u.simulasi_id where s.semester = '2026-2' and s.jenis = 'uts' and s.final")[0][0]
    p.click("#ambKirim"); p.wait_for_selector("#modalJudul:has-text('sudah diambil')", timeout=20000); shot(p, "19b_uts_diambil"); p.click("#modalIsi [data-tutup]"); b = db("select count(*), min(u.tanggal)::text from pesanruang.jd_ujian u join pesanruang.jd_simulasi s on s.id = u.simulasi_id where s.semester = '2027-2'")[0]
    cek(b[0] >= 1 and (u == 0 or b[0] == u) and b[1] >= "2028-" and "ujian" in t and p.locator("#papan .blok").count() == b[0], f"UTS diambil: {b[0]} ujian, tanggalnya menyesuaikan kalender baru (mulai {b[1]})")
    p.click("#btnKalender"); p.wait_for_selector("#kalHapus"); p.click("#kalHapus"); p.wait_for_timeout(300); swal_ok(p); p.wait_for_function("document.querySelector('#pilihSemester').value === '2026-2'"); db("delete from pesanruang.jd_simulasi where nama = 'Istirahat'"); db("update pesanruang.jd_semester set aturan = '{}'"); p.reload(); p.wait_for_selector(".jd-tab")
    cek(db("select count(*) from pesanruang.jd_semester")[0][0] == 1, "semester percobaan dihapus lagi")


def uji_pemantau(b):
    p = buka(b, LIHAT, "Pemantau"); p.goto(HAL + "#kuliah/plot"); p.wait_for_selector("#papan .mx-baris")
    cek(p.locator("[data-sim]:not([data-sim=unduh]):not([data-sim=okupansi])").count() == 0 and p.locator("[data-sim=unduh]").is_visible() and p.locator("#btnUrung").count() == 0, "pemantau: tanpa tombol ubah, tetap bisa mengunduh Excel dan melihat okupansi"); p.select_option("#pilihSim", label="Simulasi 1"); p.wait_for_timeout(300)
    seret(p, kotak(p, "4A Sistem Informasi Geografis"), sel(p, "D:III.6", 9)); cek(posisi("4A Sistem Informasi Geografis")[2] == "III.5", "pemantau tidak bisa menyeret")
    p.click("[data-langkah=mk]"); p.wait_for_selector("#tabelMk"); cek(p.locator("#tabelMk .kuota").first.is_disabled() and p.locator("#btnImpor").count() == 0, "pemantau: tabel hanya baca")
    p.click("#btnAturan"); p.wait_for_selector("#fAtur"); cek(p.locator("#fAtur input:enabled, #fAtur select:enabled").count() == 0 and p.locator("#fAtur button[type=submit]").count() == 0 and p.locator("#atrFt tr[data-i]").count() == 5, "pemantau: aturan bisa dibaca, tidak bisa diubah"); p.close()


def uji_ponsel(b):
    ctx = b.new_context(viewport={"width": 390, "height": 844}, has_touch=True, is_mobile=True)
    ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(U.sesi(SIGIT, "Sigit Uji"))))
    ctx.route("**/*", lambda r: r.continue_() if r.request.url.startswith("http://localhost") else r.abort()); p = ctx.new_page(); p.on("pageerror", lambda e: errors.append(f"[ponsel] {e}"))
    for h, s in (("#kuliah/mk", "#tabelMk tbody tr"), ("#kuliah/terbit", "#tUnduh"), ("#ujian/uts/plot", ".uj-baris"), ("#kuliah/plot", "#papan .mx-baris")):
        p.goto(HAL + h); p.reload(); p.wait_for_selector(s); p.wait_for_timeout(300); cek(p.evaluate("document.documentElement.scrollWidth") <= 391, f"ponsel {h}: tidak melebar")
    lebar = "[document.documentElement.scrollWidth, document.querySelector('#modalUtama').scrollWidth, document.querySelector('#modalUtama .modal-content').getBoundingClientRect().right]"
    p.click("#btnAturan"); p.wait_for_selector("#fAtur")
    for t in ("urut", "istirahat", "ft", "sglc", "kosong", "ruang"): p.click(f"#fAtur [data-tab={t}]"); p.wait_for_timeout(120); w = p.evaluate(lebar); cek(max(w) <= 391, f"ponsel: dialog aturan, bagian {t}, tidak melebar {w}"); shot(p, f"12_aturan_{t}")
    p.click("#modalUtama .close"); p.click("#btnMengulang"); p.wait_for_selector("#ulIsi"); w = p.evaluate(lebar); cek(max(w) <= 391, f"ponsel: cek mengulang tidak melebar {w}"); p.click("#modalUtama .close")
    p.select_option("#pilihSim", label="Simulasi 1"); p.wait_for_timeout(300); k = laci(p, "4A Geodesi Uji"); k.scroll_into_view_if_needed(); k.tap(); p.wait_for_selector("#barPilih:not([hidden])"); shot(p, "12_ponsel")
    c = p.locator(".sel.boleh").first; c.evaluate("e => e.scrollIntoView({ block: 'center', inline: 'center' })"); p.wait_for_timeout(200); q = c.bounding_box(); p.touchscreen.tap(q["x"] + 10, q["y"] + 10); p.wait_for_timeout(200); tersimpan(p); cek(posisi("4A Geodesi Uji") is not None, f"ponsel: ketuk kotak lalu ketuk sel {posisi('4A Geodesi Uji')}"); ctx.close()


def uji_tablet(b):
    """Seret dengan jari (tahan 0,3 detik) lewat peristiwa sentuh asli; usapan biasa tetap menggulir."""
    ctx = b.new_context(viewport={"width": 820, "height": 1180}, has_touch=True, is_mobile=True)
    ctx.add_init_script("try { localStorage.setItem('mydtgd.sb.session', %s); } catch (_) {}" % json.dumps(json.dumps(U.sesi(SIGIT, "Sigit Uji"))))
    ctx.route("**/*", lambda r: r.continue_() if r.request.url.startswith("http://localhost") else r.abort()); p = ctx.new_page(); p.on("pageerror", lambda e: errors.append(f"[tablet] {e}"))
    p.goto(HAL + "#kuliah/plot"); p.wait_for_selector("#papan .mx-baris"); p.select_option("#pilihSim", label="Simulasi 1"); p.wait_for_timeout(300); p.click("[data-hari-tab='5']"); k = laci(p, "2B Kalkulus Uji"); p.evaluate("document.querySelector('#laci').scrollIntoView({ block: 'start' })")
    k.evaluate("(el) => { const w = el.closest('.laci-isi'); w.scrollTop += el.getBoundingClientRect().top - w.getBoundingClientRect().top - 4; }"); p.wait_for_timeout(200)
    c = ctx.new_cdp_session(p); ev = lambda ty, x=0, y=0: c.send("Input.dispatchTouchEvent", {"type": ty, "touchPoints": [] if ty == "touchEnd" else [{"x": x, "y": y}]})
    a, t = k.bounding_box(), sel(p, "D:III.1", 1).bounding_box(); x, y = a["x"] + 20, a["y"] + 12
    ev("touchStart", x, y); p.wait_for_timeout(480); cek(p.locator(".jd-hantu").count() == 1, "tablet: tahan sebentar, kotak terangkat")
    for i in range(1, 9): ev("touchMove", x + (t["x"] + 15 - x) * i / 8, y + (t["y"] + 20 - y) * i / 8); p.wait_for_timeout(20)
    ev("touchEnd"); p.wait_for_timeout(300); tersimpan(p); cek(posisi("2B Kalkulus Uji") is not None and posisi("2B Kalkulus Uji")[0] == 5 and posisi("2B Kalkulus Uji")[2] == "III.1", f"tablet: diseret dengan jari ke Jumat III.1 {posisi('2B Kalkulus Uji')}")
    kotak(p, "2B Kalkulus Uji").evaluate("(el) => el.scrollIntoView({ block: 'center' })"); p.wait_for_timeout(200); a = kotak(p, "2B Kalkulus Uji").bounding_box(); g = "document.querySelector('#gulir').scrollTop + scrollY"; g0 = p.evaluate(g); ev("touchStart", a["x"] + 20, min(a["y"] + 10, 1150))
    for i in range(1, 9): ev("touchMove", a["x"] + 20, min(a["y"] + 10, 1150) - 15 * i); p.wait_for_timeout(12)
    diangkat = p.locator(".jd-hantu").count(); ev("touchEnd"); p.wait_for_timeout(400); cek(diangkat == 0 and p.evaluate(g) > g0, "tablet: usapan cepat menggulir, bukan mengangkat kotak"); ctx.close()


def main():
    with sync_playwright() as pw:
        b = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
        uji_akses(b); p = buka(b); uji_semester_impor(p); uji_mk(p); uji_papan(p); uji_final_terbit(p); uji_ujian(p); uji_aturan(p); uji_istirahat(p); uji_ruang(p); uji_ambil(p); uji_pemantau(b); uji_ponsel(b); uji_tablet(b); b.close()
    cek(not errors, f"tidak ada galat konsol/halaman {errors[:4]}")
    print(f"LULUS uji_ui_jadwal ({len(ok)})")


if __name__ == "__main__":
    main()
