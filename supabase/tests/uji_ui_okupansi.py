"""Uji UI dashboard Okupansi Ruang (Chrome headless, data rekaan Maret 2031). Jalankan lewat:  UJI=uji_ui_okupansi bash supabase/tests/uji_ui_jadwal.sh"""
import json, os, re, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from uji_ui_pesanruang import BASE, cek, db, errors, ok, page_as, siap
from playwright.sync_api import sync_playwright

OUT = os.environ.get("SHOTS", "/home/claude/shots_jadwal/"); os.makedirs(OUT, exist_ok=True)
HAL = BASE + "okupansi.html"
DWI, HANIFAH, CALVIN, SIGIT, DOSEN, LIHAT = "dwi.sapto@ugm.ac.id", "hanifahdwi@ugm.ac.id", "calvin.wijaya@mail.ugm.ac.id", "sigitm@ugm.ac.id", "herisutanta@ugm.ac.id", "lihatokupansi@ugm.ac.id"
JAHAT = '<img src=x onerror="window.jebol=1">Rapat'


def benih():
    db("delete from pesanruang.pesanan where tanggal >= '2031-01-01'"); db("delete from pesanruang.okupansi_kategori")
    for e, n, l in ((DWI, "Dwi Uji", "admin"), (HANIFAH, "Hanifah Uji", "admin"), (LIHAT, "Pemantau Uji", "pemantau")):
        db("insert into core.orang (nama, email) select %s, %s where not exists (select 1 from core.orang where email = %s)", n, e, e)
        db("insert into core.akses (orang_id, aplikasi_id, level) select id, 'okupansi', %s from core.orang where email = %s on conflict (orang_id, aplikasi_id) do update set level = excluded.level", l, e)
    isi = [("2031-03-04", "08:00", "10:00", "III.1", "3A Kuliah Uji", 60), ("2031-03-04", "13:00", "15:30", "III.1", JAHAT, 20), ("2031-03-08", "06:00", "08:00", "III.1", "Pelatihan Pagi", None), ("2031-03-05", "09:00", "12:00", "RS.1", "Seminar Contoh ABC/DEF", 10)]
    isi += [(f"2031-03-{d:02d}", "07:00", "19:00", "RS.2", "Pelatihan Sepekan", 20) for d in range(3, 9)] + [(f"2031-03-{d:02d}", "09:00", "10:00", "III.2", "Uji Jam Sembilan", 5) for d in range(10, 30) if d not in (16, 23)]
    for t, a, z, r, n, p in isi: db("insert into pesanruang.pesanan (tanggal, mulai, selesai, ruang_kode, acara, pic, peserta) values (%s, %s, %s, %s, %s, 'PIC', %s)", t, a, z, r, n, p)


def buka(b, email=DWI, hash_="#p=minggu&t=2031-03-04", w=1440, h=900, tunggu=".ok-per"):
    p = page_as(b, email, "Uji Okupansi", w, h)
    p.context.route("**/calendar.min.json", lambda r: r.fulfill(status=200, content_type="application/json", headers={"access-control-allow-origin": "*"}, body=json.dumps({"2031-03-05": {"summary": ["Libur Uji"], "holiday": True}, "2031-03-06": {"summary": ["Peringatan"], "holiday": False}})))
    p.goto(HAL + hash_); p.wait_for_selector(tunggu, timeout=15000); return p


def baris(p): return p.locator(".ok-per li button").evaluate_all("xs => xs.map((x) => `${x.getAttribute('aria-label')} | ${x.querySelector('.pc').textContent} | ${x.querySelector('.ok-dom').textContent}`)")
def satu(p, ruang): return next((x for x in baris(p) if x.startswith(ruang + ",")), "")
def ada(p, s, t):
    """Tunggu sampai elemen s memuat teks t (ganti periode bisa mengambil data dulu)."""
    try: p.wait_for_function("([s, t]) => { const e = document.querySelector(s); return !!e && e.textContent.replace(/\\s+/g, ' ').includes(t); }", arg=[s, t], timeout=6000); return True
    except Exception: return False
def teks(p, s): return re.sub(r"\s+", " ", p.locator(s).inner_text())


def uji(b):
    p = page_as(b, ""); p.goto(HAL); p.wait_for_url("**/?next=*", timeout=15000); cek("okupansi.html" in p.url, "tanpa sesi: diarahkan ke portal lalu kembali ke okupansi.html"); p.close()
    for e, ok_, jd in ((CALVIN, True, True), (DWI, True, False), (HANIFAH, True, False), (SIGIT, False, True), (DOSEN, False, False)):
        p = page_as(b, e, "Uji", 1366, 768); siap(p)
        cek((p.locator("#btnOkupansi").is_visible(), p.locator("#btnJadwal").is_visible()) == (ok_, jd), f"{e}: tombol Okupansi {'tampil' if ok_ else 'tidak tampil'}, Simulasi Jadwal {'tampil' if jd else 'tidak tampil'}")
        if e == CALVIN:
            x = [p.locator(s).bounding_box() for s in (".header-title h1", "#btnOkupansi", "#btnJadwal", "#btnPortal")]
            cek(all(x[i]["x"] + x[i]["width"] + 6 <= x[i + 1]["x"] for i in range(3)) and abs(x[1]["y"] - x[3]["y"]) < 3, "urutan judul, Okupansi Ruang, Simulasi Jadwal, Portal MyDTGD; sebaris dan tidak mepet di 1366 px")
            for w in (1280, 1024, 920):
                p.set_viewport_size({"width": w, "height": 700}); a, c = p.locator(".header-title h1").bounding_box(), p.locator("#btnOkupansi").bounding_box()
                cek(a["x"] + a["width"] <= c["x"] and p.evaluate("document.documentElement.scrollWidth <= innerWidth"), f"lebar {w} px: judul dan tombol tidak bertabrakan")
            p.set_viewport_size({"width": 1366, "height": 768}); p.click("#btnOkupansi"); p.wait_for_selector(".ok-per, .ok-pesan"); cek("okupansi.html" in p.url and p.locator("#btnJadwal").is_visible(), "tombol membuka halaman okupansi; Simulasi Jadwal tetap terjangkau")
        p.close()
    p = buka(b, DOSEN, tunggu=".ok-pesan"); cek("khusus pimpinan dan admin" in teks(p, "#isi") and p.locator(".ok-alat").count() == 0, "dosen yang membuka alamatnya langsung: ditolak database"); p.close()

    p = buka(b); semua = p.locator(".ok-per li").count()
    cek("12 jam × 6 hari (Senin–Sabtu) = 72 jam" in teks(p, ".ok-dasar"), "dasar hitungan: 12 jam x 6 hari = 72 jam")
    cek("7,6%" in satu(p, "III.1") and "100%" in satu(p, "RS.2") and "4,2%" in satu(p, "RS.1"), "III.1 = 5,5/72 jam (pemakaian sebelum 07.00 tidak dihitung), RS.2 = 100%, RS.1 = 3/72 jam")
    cek(baris(p)[0].startswith("RS.2") and p.locator(".ok-per .pc.gawat").count() == 1, "urut tertinggi; ruang hampir penuh ditandai")
    cek("Hampir penuh, 95% ke atas 1 dari" in teks(p, ".ok-bukti") and "RS.2" in teks(p, ".ok-bukti"), "ringkasan menyebut ruang yang hampir penuh")
    cek("Semua ruang terpakai bersamaan Tidak pernah" in teks(p, ".ok-bukti") and f"Paling banyak 2 dari {semua} ruang" in teks(p, ".ok-bukti"), "ringkasan menyebut pemakaian bersamaan terbanyak")
    cek(p.evaluate("window.jebol") is None and "<img src=x" in teks(p, "#isi"), "nama acara dari database tidak dijalankan sebagai HTML")
    p.uncheck("#sabtu"); cek("12 jam × 5 hari (Senin–Jumat) = 60 jam" in teks(p, ".ok-dasar") and "7,5%" in satu(p, "III.1"), "Sabtu dimatikan: pembagi 60 jam, III.1 = 4,5/60 jam")
    p.select_option("#j1", "17"); cek("10 jam × 5 hari" in teks(p, ".ok-dasar") and "9,0%" in satu(p, "III.1"), "jam 07.00–17.00: III.1 = 4,5/50 jam")
    p.check("#libur"); cek("10 jam × 4 hari" in teks(p, ".ok-dasar") and "0%" in satu(p, "RS.1"), "libur nasional dilewati (peringatan biasa tetap dihitung)")
    cek(all(x in p.url for x in ("j1=17", "sabtu=0", "libur=1", "p=minggu")), "pengaturan tersimpan di alamat halaman")
    p.reload(); p.wait_for_selector(".ok-per"); cek("10 jam × 4 hari" in teks(p, ".ok-dasar"), "dibuka ulang: pengaturan tetap")
    p.click("#bawaan"); cek("12 jam × 6 hari" in teks(p, ".ok-dasar") and p.locator("#bawaan").count() == 0, "Kembalikan ke bawaan")

    for k, n in (("kuliah", "ruang kuliah"), ("sidang", "ruang sidang"), ("lab", "laboratorium")):
        p.click(f"[data-k={k}]"); d = db("select count(*) from pesanruang.ruang where kelompok = %s and aktif and cek_bentrok", k)[0][0]; cek(p.locator(".ok-per li").count() == d and f"{d} {n}" in teks(p, ".ok-utama"), f"saring {n}: {d} ruang")
    p.click("[data-k=semua]"); p.click("[data-urut=rendah]"); cek(baris(p)[-1].startswith("RS.2"), "urut terendah"); p.click("[data-urut=nama]"); cek(baris(p)[0].startswith("RS.1"), "urutan ruang"); p.click("[data-urut=tinggi]")
    p.click("[data-tampil=tinggi]"); cek([x.split(",")[0] for x in baris(p)] == ["RS.2"] and p.locator("tbody [data-ruang]").count() == 1, "saring 95% ke atas: grafik dan tabel hanya RS.2")
    p.fill("#tinggi", "7"); p.press("#tinggi", "Enter"); p.locator("#tinggi").blur(); p.wait_for_timeout(150); cek(p.input_value("#tinggi") == "51", "batas hampir penuh tidak bisa di bawah batas rendah")
    p.fill("#rendah", "5"); p.locator("#rendah").blur(); p.click("[data-tampil=rendah]"); cek(not any(x.startswith(("RS.2,", "III.1,")) for x in baris(p)) and "Di bawah 5%" in teks(p, "#bagRuang"), "batas rendah 5%: III.1 tidak lagi termasuk"); p.click("#bawaan"); p.click("[data-tampil=semua]")

    p.hover(".ok-per [data-ruang]"); cek("RS.2" in teks(p, "#tip") and "72 jam" in teks(p, "#tip"), "tooltip ruang: jam per kegiatan"); p.mouse.move(2, 2)
    p.locator(".ok-panas td").nth(1).hover(); cek("Senin 08.00–09.00" in teks(p, "#tip") and f"1,0 dari {semua} ruang" in teks(p, "#tip"), "tooltip peta hari dan jam"); p.mouse.move(2, 2)
    b1 = p.locator(".ok-per li button", has_text="III.1"); b1.focus(); p.keyboard.press("Enter"); m = teks(p, "#modalIsi")
    cek("5,5 jam" in m and "2 hari" in m and "Di luar jam dan hari yang dihitung, ruang ini juga dipakai 1 jam" in m and "3A Kuliah Uji" in m, "rincian III.1 lewat papan ketik: jam, hari, kegiatan, dan pemakaian di luar jam hitung")
    p.keyboard.press("Escape"); cek(not p.locator("#modalUtama").is_visible() and p.evaluate("document.activeElement.closest('li') && document.activeElement.textContent.includes('III.1')"), "Esc menutup, fokus kembali ke barisnya")
    p.uncheck("#warna"); cek(p.locator(".ok-per .tr").first.locator("i").count() == 1 and p.locator("#bagRuang .ok-legenda").count() == 0, "warna tunggal"); p.check("#warna")

    s = p.locator("#isi select[aria-label='Kategori Uji Jam Sembilan']"); p.click("[data-p=bulan]"); cek(ada(p, ".ok-geser", "Maret 2031"), "periode bulan dari tanggal yang sama"); s.wait_for(); cek(s.input_value() == "ujian" or s.input_value() == "lainnya", "kategori otomatis terisi")
    s.select_option("bimbingan"); p.wait_for_selector(".toast.ok"); cek(db("select kategori from pesanruang.okupansi_kategori where kunci = 'uji jam sembilan'") == [("bimbingan",)] and "Bimbingan & riset 100%" in satu(p, "III.2"), "kategori dibetulkan: tersimpan dan grafiknya ikut")
    p.reload(); p.wait_for_selector(".ok-per"); cek("Bimbingan & riset 100%" in satu(p, "III.2"), "kategori manual tetap setelah dibuka ulang")
    with p.expect_download() as d: p.click("#unduh")
    f = os.path.join(tempfile.mkdtemp(), d.value.suggested_filename); d.value.save_as(f); import openpyxl; wb = openpyxl.load_workbook(f); ws = wb.worksheets[0]; kep = [c.value for c in ws[4]]; r = {row[0].value: row for row in ws.iter_rows(min_row=5)}
    cek(d.value.suggested_filename == "Okupansi Ruang Maret 2031.xlsx" and len(wb.sheetnames) == 4 and kep[5] == "Okupansi (%)" and r["RS.2"][3].value == 72 and abs(r["RS.2"][5].value - round(72 / (26 * 12) * 100, 1)) < 0.06, f"Excel: 4 lembar, angka RS.2 benar ({r['RS.2'][5].value}%)")

    p.click("[data-p=tiga]"); cek(ada(p, ".ok-geser", "Feb – Apr 2031"), "3 bulan: Feb – Apr 2031"); p.click("[data-p=tahun]"); cek(ada(p, ".ok-geser", "Tahun ajaran 2030/2031"), "1 tahun: tahun ajaran")
    p.click("[data-p=semester]"); cek(ada(p, ".ok-geser", "Semester Genap 2030/2031") and "belum berjalan" in teks(p, ".ok-dasar"), "1 semester; periode yang akan datang diberi keterangan")
    p.click("[data-geser='-1']"); cek(ada(p, ".ok-geser", "Semester Gasal 2030/2031"), "panah ke semester sebelumnya"); p.click("[data-geser='0']"); p.wait_for_selector("[data-geser='0']", state="detached"); cek("t=" not in p.url, "Ke periode ini")
    kini = db("select private.pr_hari_ini()::text, (select min(m)::text from (select date_trunc('month', tanggal)::date m from pesanruang.pesanan group by 1 having count(*) >= 20) x)")[0]
    if p.locator("#penuh").count(): a = teks(p, ".ok-dasar"); p.click("#penuh"); cek("masih berjalan" in a and "sampai hari ini saja" in teks(p, ".ok-dasar") and "masih berjalan" not in teks(p, ".ok-dasar"), f"semester berjalan dihitung sampai hari ini ({kini[0]}), bisa diganti seluruh periode")
    p.click("[data-p=bebas]"); p.fill("#dDari", "2031-03-03"); p.fill("#dSampai", "2031-03-08"); p.locator("#dSampai").blur(); p.wait_for_timeout(300); cek("12 jam × 6 hari" in teks(p, ".ok-dasar") and "7,6%" in satu(p, "III.1"), "rentang lain: 3–8 Maret 2031")
    p.fill("#dSampai", "2031-03-01"); p.locator("#dSampai").blur(); p.wait_for_selector(".toast.bad"); cek("lebih awal" in p.locator(".toast.bad").last.inner_text(), "rentang terbalik ditolak dengan penjelasan")
    p.click("[data-p=hari]"); p.goto(HAL + "#p=hari&t=2031-03-09"); p.wait_for_selector(".ok-pesan"); cek("Tidak ada hari yang dihitung" in teks(p, "#isi") and p.locator("[data-geser='1']").count() == 1, "hari Minggu: diberi tahu, kendalinya tetap ada")
    p.goto(HAL + "#p=hari&t=2031-03-04"); p.wait_for_selector(".ok-per"); cek("12 jam × 1 hari" in teks(p, ".ok-dasar") and "37,5%" in satu(p, "III.1"), "per hari: III.1 = 4,5/12 jam"); p.close()

    p = buka(b, LIHAT); cek(p.locator("#isi select[data-acara]").count() == 0 and "Hanya melihat" in p.locator("#userRoles").text_content(), "pemantau: kategori tidak bisa diubah"); p.close()
    p = buka(b, HANIFAH, w=390, h=844); cek(p.evaluate("document.documentElement.scrollWidth <= innerWidth") and p.locator(".ok-per li").count() == semua, "ponsel: tidak ada gulir ke samping"); p.screenshot(path=OUT + "okupansi_hp.png", full_page=True); p.close()


if __name__ == "__main__":
    with sync_playwright() as pw:
        b = pw.chromium.launch(); benih()
        try: uji(b)
        except AssertionError as e: print("GAGAL", e); b.close(); sys.exit(1)
        finally: db("delete from pesanruang.pesanan where tanggal >= '2031-01-01'"); db("delete from pesanruang.okupansi_kategori")
        b.close()
    if errors: print("GALAT HALAMAN:", *errors[:8], sep="\n  "); sys.exit(1)
    print(f"\nUI okupansi: {len(ok)} OK")
