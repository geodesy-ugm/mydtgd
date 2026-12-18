"""Uji UI: Previu Nilai Proposal Skripsi + BA (muat ulang nilai, catatan tersimpan otomatis, catatan lebar penuh).
Jalankan setelah DB dibangun ulang (memakai langkah 1–2 uji_ui.py)."""
import textwrap
_src = open("supabase/tests/uji_ui.py").read()
exec(_src.split("with sync_playwright() as pw:")[0])
_awal = _src.split("with sync_playwright() as pw:")[1].split("    # 3) Penguji 2")[0]
OUT = "/home/claude/sip/test/shots/"

with sync_playwright() as pw:
    exec(textwrap.dedent(_awal))          # admin buat skripsi + jadwal; Ruli (Penguji 1) kirim nilai proposal

    # A) Dedi (Penguji 2) buka form proposal: ada Previu Nilai Proposal Skripsi
    d = page_as(br, "dediatunggal@ugm.ac.id", "Dedi Atunggal"); d.goto(BASE + "#/skripsi"); wait_ready(d)
    d.locator("article.exam", has_text="Narayan").locator("a:has-text('Lakukan penilaian')").click(); wait_ready(d)
    assert d.locator("h2:has-text('Previu Nilai Proposal Skripsi')").count() == 1, "kartu previu proposal tidak ada"
    for i in range(1, 8): d.fill(f"#skor-{i}", "78")
    d.click("button:has-text('Lihat previu nilai')")
    d.wait_for_selector(".previu-tabel")
    head = d.inner_text(".previu-tabel thead").replace("\n", " | ").replace("\t", " | ")
    body = d.inner_text(".previu-tabel tbody").replace("\n", " ").replace("\t", " | ")
    print("previu head:", head); print("previu body:", body)
    assert "Nilai Proposal Skripsi" in head and "Seminar Akhir" not in head and "NA" not in head.split("|")
    assert d.locator("button:has-text('Muat ulang')").count() >= 1
    print("previu catatan:", d.inner_text(".previu-isi p").replace("\n", " ")[:300])
    d.locator(".previu").scroll_into_view_if_needed(); shot(d, "20_previu_proposal")

    # B) Ketua (Bambang) buka BA sebelum Dedi kirim; tulis catatan → tersimpan otomatis
    k = page_as(br, "bambangkun@ugm.ac.id", "Bambang Kun Cahyono"); k.goto(BASE + "#/skripsi"); wait_ready(k)
    k.locator("article.exam", has_text="Narayan").locator("a:has-text('Berita acara')").click(); wait_ready(k)
    sebelum = k.inner_text("table.data tbody").replace("\t", " | ")
    print("BA sebelum:\n", sebelum)
    k.fill("textarea[placeholder='Catatan metode penelitian']", "Perjelas metode validasi akurasi.")
    k.fill("textarea[placeholder='Saran-saran lain']", "Tambahkan peta lokasi studi.")
    k.wait_for_function("[...document.querySelectorAll('.card-head span')].some(s => s.textContent.includes('Catatan tersimpan otomatis'))", timeout=8000)
    lebar = [k.locator(f"textarea[placeholder='{ph}']").bounding_box()["width"] for ph in
             ["Usulan judul baru (kosongkan bila tidak ada)", "Catatan metode penelitian", "Catatan teknik penulisan", "Saran-saran lain"]]
    print("lebar textarea:", lebar); assert max(lebar) - min(lebar) < 2, "catatan harus sama lebar"

    # C) Dedi kirim nilai; ketua klik Muat ulang nilai tanpa reload — catatan tetap
    d.click("button:has-text('Kirim & kunci nilai')"); d.click("dialog >> text=Ya, kirim nilai"); d.wait_for_url(BASE + "#/skripsi")
    k.fill("textarea[placeholder='Catatan teknik penulisan']", "Rapikan daftar pustaka.")   # belum tersimpan otomatis
    k.click("button:has-text('Muat ulang nilai')"); print("toast muat:", toast_text(k))
    sesudah = k.inner_text("table.data tbody").replace("\t", " | ")
    print("BA sesudah:\n", sesudah)
    assert sesudah != sebelum and "78,00" in sesudah.replace(".", ","), "nilai Dedi belum tampil"
    assert k.input_value("textarea[placeholder='Catatan teknik penulisan']") == "Rapikan daftar pustaka."
    k.wait_for_timeout(2600)
    shot(k, "21_ba_muat_ulang")

    # D) Muat ulang halaman: catatan tetap ada (tersimpan otomatis ke server)
    k.reload(); wait_ready(k)
    vals = [k.input_value(f"textarea[placeholder='{ph}']") for ph in ["Catatan metode penelitian", "Catatan teknik penulisan", "Saran-saran lain"]]
    print("setelah reload:", vals)
    assert vals == ["Perjelas metode validasi akurasi.", "Rapikan daftar pustaka.", "Tambahkan peta lokasi studi."]

    # E) Tombol Simpan tetap berfungsi
    k.check("input[value=diterima_perbaikan]"); k.click(".scorebar button:has-text('Simpan')"); print("toast simpan:", toast_text(k))
    with k.expect_download() as dl: k.click("button:has-text('Unduh berita acara')")
    print("BA terunduh:", dl.value.suggested_filename)

    bad = [e for e in errors if "404" not in e]
    print("error lain:", bad or "tidak ada"); assert not bad
    print("LULUS uji_ui_previu_ba")
