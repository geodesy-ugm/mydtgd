"""Uji UI Pesan Ruang — pesan BANYAK RUANG sekaligus + periodik hari kerja + tampilan gabungan (6 Des 2026).
Jalankan setelah server uji hidup:  bash supabase/tests/uji_ui_pesanruang.sh --serve && python3 supabase/tests/uji_ui_pesanruang_multi.py
Alur (dosen abd_basith): periodik Senin–Minggu + hari kerja + "Ruang Kuliah" minus 1.1 → 35 agenda (7 ruang × 5 hari) →
panel Agenda hari ini & list (modal + list.html/TV) menampilkan SATU baris "III.1–III.7" → detail menyebut 7 ruang →
bentrok di satu ruang menggagalkan semuanya → hapus "semua ruang" mulai Rabu → tersisa Senin & Selasa.
"""
import datetime, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from uji_ui_pesanruang import (BASE, D1, OUT, HARI_INI, db, page_as, shot, cek, siap, swal_teks, swal_ok, kirim, errors, ok)
from playwright.sync_api import sync_playwright

SENIN = HARI_INI + datetime.timedelta(days=(7 - HARI_INI.weekday()) + 7)   # Senin minggu depannya lagi (bebas aturan H-3)
MINGGU = SENIN + datetime.timedelta(days=6)
ACARA = "UJI-UI UAS Gasal 2026/2027"


def main():
    db("delete from pesanruang.pesanan where acara like 'UJI-UI UAS%%' or acara like 'UJI-UI Bentrok%%'")
    with sync_playwright() as pw:
        b = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
        p = page_as(b, D1, "Abdul Basith")
        siap(p)
        # ---- formulir: periodik + banyak ruang
        p.click("#openModal"); p.wait_for_selector("#bookingModal.buka"); p.wait_for_timeout(300)
        p.click(".booking-tabs [data-mode=periodik]")
        cek(p.locator("#group-periodik").is_visible() and p.locator("#hariKerja").is_checked(), "periodik: opsi hari kerja tampil & tercentang")
        p.fill("#tglAwal", SENIN.isoformat()); p.fill("#tglAkhir", MINGGU.isoformat())
        p.locator("#tglAkhir").dispatch_event("change"); p.wait_for_timeout(200)
        info = p.locator("#infoTanggal").inner_text()
        cek("5 hari dipesan" in info and "Dilewati 2 hari" in info, f"pratinjau: 5 hari dipesan, Sabtu-Minggu dilewati ({info!r})")
        p.click("#toggleMultiRuang"); p.wait_for_selector("#multiRuangContainer:not([hidden])")
        cek(p.locator("#pilihRuang").is_disabled(), "mode banyak ruang: pilihan tunggal dinonaktifkan")
        p.click(".mr-judul[data-g=kuliah]")
        p.locator(".mr-cb[value='1.1']").uncheck()
        ring = p.locator("#mrRingkas").inner_text()
        cek("7 ruang dipilih" in ring and "III.1–III.7" in ring, f"ringkasan pilihan: {ring!r}")
        p.fill("#namaAcara", ACARA); p.fill("#picKegiatan", "Akademik")
        p.select_option("#jamMulai", "07"); p.select_option("#menitMulai", "30")
        p.select_option("#jamSelesai", "09"); p.select_option("#menitSelesai", "30")
        shot(p, "m1_form_banyak_ruang", full=False)
        p.click("#btnKirim"); t = swal_teks(p)
        cek("7 ruang (III.1–III.7)" in t and "5 hari" in t and "35 agenda" in t, f"konfirmasi menyebut 7 ruang × 5 hari: {t!r}")
        swal_ok(p); p.wait_for_function("!document.querySelector('.swal2-loading')", timeout=15000)
        t = swal_teks(p)
        cek("35 agenda tersimpan (7 ruang × 5 hari)" in t, f"berhasil: {t!r}")
        swal_ok(p)
        n = db("select count(*), count(distinct ruang_kode), count(distinct tanggal), count(distinct grup_id), "
               "count(*) filter (where extract(isodow from tanggal) >= 6) from pesanruang.pesanan where acara = %s", ACARA)[0]
        cek(n == (35, 7, 5, 1, 0), f"DB: 35 baris, 7 ruang, 5 tanggal, 1 grup, tanpa akhir pekan {n}")

        # ---- panel agenda hari terpilih: satu baris
        p.wait_for_timeout(500)
        ah = p.locator("#ahList .ah-item", has_text=ACARA)
        cek(ah.count() == 1 and "III.1–III.7" in ah.first.inner_text() and "7 ruang" in ah.first.inner_text(), "panel agenda: UAS tampil satu baris III.1–III.7")
        cek(p.locator("#lapisAgenda .ab", has_text="UAS Gasal").count() == 7, "tabel harian: tetap 7 blok (satu per kolom ruang)")
        shot(p, "m2_setelah_pesan")

        # ---- list modal
        p.click("#btnListView"); p.wait_for_selector("#listModal.buka"); p.wait_for_timeout(600)
        baris = p.locator("#listTableContainer tbody tr", has_text=ACARA)
        cek(baris.count() == 5 and "III.1–III.7" in baris.first.inner_text(), f"list mingguan: 5 baris (bukan 35), ruang III.1–III.7 ({baris.count()})")
        shot(p, "m3_list_modal", full=False)
        p.locator("#listModal [data-tutup]").first.click(); p.wait_for_timeout(200)

        # ---- detail + bentrok atomik
        p.locator("#lapisAgenda .ab", has_text="UAS Gasal").first.click()
        p.wait_for_selector(".swal2-popup .det-kepala", timeout=10000); p.wait_for_timeout(250)
        t = p.locator(".swal2-popup").inner_text()
        cek("DIPESAN BERSAMA (7 RUANG)" in t.upper() and "Periodik hari kerja" in t, "detail: dipesan bersama 7 ruang, periodik hari kerja")
        p.keyboard.press("Escape"); p.wait_for_timeout(300)
        p.click("#openModal"); p.wait_for_selector("#bookingModal.buka"); p.wait_for_timeout(300)
        p.fill("#tglKegiatan", SENIN.isoformat())
        p.click("#toggleMultiRuang")
        p.locator(".mr-cb[value='R. Bersama']").check(); p.locator(".mr-cb[value='III.4']").check()
        p.fill("#namaAcara", "UJI-UI Bentrok"); p.select_option("#jamMulai", "08"); p.select_option("#jamSelesai", "09")
        t = kirim(p)
        cek("Bentrok" in t and "III.4" in t, "bentrok di III.4 ditampilkan")
        cek(db("select count(*) from pesanruang.pesanan where acara = 'UJI-UI Bentrok'")[0][0] == 0, "R. Bersama tidak ikut tersimpan (atomik)")
        swal_ok(p); p.locator("#bookingModal [data-tutup]").first.click(); p.wait_for_timeout(200)

        # ---- hapus semua ruang mulai Rabu
        rabu = SENIN + datetime.timedelta(days=2)
        rid = db("select id from pesanruang.pesanan where acara = %s and tanggal = %s and ruang_kode = 'III.3'", ACARA, rabu)[0][0]
        p.click("#btnToday"); p.wait_for_timeout(300)
        for _ in range((rabu - HARI_INI).days):
            p.click("#btnNextDay"); p.wait_for_timeout(120)
        p.wait_for_function("document.getElementById('tableLoading').classList.contains('hidden')"); p.wait_for_timeout(300)
        p.locator("#lapisAgenda .ab", has_text="UAS Gasal").nth(2).click()
        p.wait_for_selector(".swal2-popup .det-kepala"); p.wait_for_timeout(250)
        p.click("#deleteBtn"); t = swal_teks(p)
        cek("Semua ruang III.1–III.7, tanggal ini & 2 hari berikutnya (21 agenda)" in t, f"pilihan hapus semua ruang: {t!r}")
        shot(p, "m4_hapus_grup", full=False)
        p.locator("input[name=lingkupHapus][value=grup]").check(); p.locator("#hapusEmail").uncheck()
        swal_ok(p); p.wait_for_function("!document.querySelector('.swal2-loading')", timeout=15000)
        t = swal_teks(p)
        cek("21 agenda dihapus" in t, f"hapus grup: {t!r}")
        n = db("select count(*), max(tanggal) from pesanruang.pesanan where acara = %s", ACARA)[0]
        cek(n[0] == 14 and n[1] == SENIN + datetime.timedelta(days=1), f"tersisa Senin & Selasa (14) {n}")

        # ---- layar TV
        tv = page_as(b, None)
        tv.goto(BASE + f"list.html?mode=weekly&date={SENIN.isoformat()}")
        tv.wait_for_selector("#listTableContainer table", timeout=15000); tv.wait_for_timeout(500)
        baris = tv.locator("#listTableContainer tbody tr", has_text=ACARA)
        cek(baris.count() == 2 and "III.1–III.7" in baris.first.inner_text() and "7 ruang" in baris.first.inner_text(),
            f"list.html (TV): UAS 2 baris (Senin, Selasa), ruang III.1–III.7 ({baris.count()})")
        shot(tv, "m5_tv_list", full=False)
        b.close()
    db("delete from pesanruang.pesanan where acara like 'UJI-UI UAS%%'")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        errors.append(f"GAGAL: {e}")
    nyata = [e for e in errors if "raw.githubusercontent" not in e]
    print(f"\n{len(ok)} pemeriksaan OK, {len(nyata)} galat")
    for e in nyata: print("  ✗", e)
    sys.exit(1 if nyata else 0)
