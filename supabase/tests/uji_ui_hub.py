"""Uji UI Jurnal & Event Hub SIRISMA: usulan dosen/mahasiswa, verifikasi admin, dan JEMBATAN mahasiswa (sirisma/hub.html).
Jalankan: tests/uji_ui_hub.sh (DB uji db_publikasi.sh + emulator PostgREST + Chrome headless).
"""
import json
exec(open(__file__.replace("uji_ui_hub.py", "uji_ui_publikasi.py")).read().split("with sync_playwright() as pw:")[0])
OUT = "/home/claude/shots_hub/"; os.makedirs(OUT, exist_ok=True)
MHS = ("nabilaarinurhasanah@mail.ugm.ac.id", "Nabila Ari Nur Hasanah")
MHS2 = ("diazdaniswara1304@mail.ugm.ac.id", "Diaz Daniswara")
DOSEN = ("dediatunggal@ugm.ac.id", "Dedi Atunggal")
ADMIN = ("calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
HUBURL = ROOT + "sirisma/hub.html"
KONF = "The 2nd International Conference on Data Science and Geoinformatics (ICDSG 2026)"


SEJAJAR_JS = """() => { const salah = [];
  document.querySelectorAll('.konf-grid').forEach(g => { if (!g.offsetParent) return;
    const kol = getComputedStyle(g).gridTemplateColumns.split(' ').length, k = [...g.children];
    for (let i = 0; i < k.length; i += kol) { const baris = k.slice(i, i + kol).map(e => e.getBoundingClientRect());
      if (baris.some(r => Math.abs(r.top - baris[0].top) > 0.5 || Math.abs(r.height - baris[0].height) > 0.5)) salah.push(i / kol + 1); } });
  return { kartu: document.querySelectorAll('.konf-grid > .konf').length, salah }; }"""

def isi_form(p, nilai):
    for k, v in nilai.items():
        el = p.locator(f"#dialogBesar [name='{k}']")
        if el.evaluate("e => e.tagName") == "SELECT": el.select_option(v)
        else: el.fill(v)


with sync_playwright() as pw:
    br = pw.chromium.launch(args=["--no-sandbox"])
    try:
        # ================= 1. mahasiswa lewat jembatan
        p = page_as(br, *MHS)
        p.goto(HUBURL); ready(p); p.wait_for_selector("table.hub")
        cek(p.locator(".brand strong").inner_text() == "Jurnal & Event Hub", "jembatan: judul Jurnal & Event Hub")
        cek(p.locator("#mainNav > a").count() == 1 and p.locator("#mainNav > a").inner_text().strip() == "Jurnal & Event Hub", "jembatan: menu hanya Hub (tanpa Beranda/Monitor/Artikel)")
        cek(p.url.endswith("#/hub"), "jembatan: dibuka di #/hub")
        cek(p.locator(".konf-grid .konf").count() >= 1 and p.locator("table.hub tbody tr").count() > 100, "mahasiswa melihat konferensi & jurnal")
        cek(p.locator("#app button", has_text="Hapus").count() == 0 and p.locator("#app button", has_text="Ajukan perubahan").count() == 0
            and p.locator("#app button", has_text="Ubah").count() == 0, "mahasiswa: tanpa Ubah/Hapus/Ajukan perubahan")
        cek(p.locator(".hub-tabs a").count() == 2, "tab: Jurnal & konferensi + Usulan saya (tanpa Verifikasi)")
        cek("Mahasiswa" in p.locator("#userRoles").inner_text(), "chip peran: Mahasiswa · NIM")
        shot(p, "1_jembatan_mahasiswa")
        for h_ in ("#/monitor", "#/", "#/kelola", "#/publikasi"):
            p.evaluate(f"location.hash = {json.dumps(h_)}"); p.wait_for_timeout(400)
            cek(p.url.endswith("#/hub"), f"jembatan: {h_} dialihkan ke #/hub")
        # usulkan konferensi: validasi lalu kirim
        p.click("button[data-aksi='usul-konferensi']"); p.wait_for_selector("#dialogBesar[open] [name='nama']")
        isi_form(p, {"nama": "International Symposium on Geospatial Digital Twins 2027", "batas_akhir": "2027-03-01"})
        p.click("#dialogBesar button:has-text('Kirim usulan')")
        cek("URL situs resmi" in toast(p), "usulan tanpa URL ditolak server (pesan jelas)")
        isi_form(p, {"url": "https://gdt2027.example.org", "negara": "Jepang", "alasan": "Dari CFP di milis ISPRS"})
        p.click("#dialogBesar button:has-text('Kirim usulan')")
        cek("diverifikasi admin" in toast(p), "usulan terkirim")
        p.wait_for_selector(".usul-list .card.usul")
        cek(p.url.endswith("#/hub/usulan") and "Menunggu verifikasi" in p.locator(".card.usul").first.inner_text(), "pindah ke Usulan saya: status Menunggu verifikasi")
        cek(p.locator(".hub-tabs a[data-tab='usulan'] .pill").inner_text() == "1", "tab Usulan saya: angka 1")
        # usulan duplikat → peringatan data serupa
        p.click("#app button:has-text('Usulkan konferensi')"); p.wait_for_selector("#dialogBesar[open] [name='nama']")
        isi_form(p, {"nama": KONF, "batas_akhir": "2026-12-20", "url": "https://icdsg.example.org"})
        p.click("#dialogBesar button:has-text('Kirim usulan')")
        p.wait_for_selector("#dialog[open]")
        cek("Data serupa sudah ada" in p.locator("#dialog").inner_text() and "ICDSG" in p.locator("#dialog").inner_text(), "peringatan data serupa sebelum mengirim")
        p.click("#dialog button:has-text('Tetap kirim usulan')"); toast(p)
        # ubah usulan sendiri
        p.wait_for_selector(".usul-list .card.usul")
        kartu = p.locator(".card.usul", has_text="Geospatial Digital Twins")
        kartu.locator("button:has-text('Ubah usulan')").click(); p.wait_for_selector("#dialogBesar[open] [name='nama']")
        isi_form(p, {"nama": "International Symposium on Geospatial Digital Twins (GDT 2027)"})
        p.click("#dialogBesar button:has-text('Simpan perubahan usulan')")
        cek("diperbarui" in toast(p), "pengusul mengubah usulannya sendiri")
        p.wait_for_selector(".card.usul")
        cek(p.locator(".card.usul", has_text="(GDT 2027)").count() == 1, "kartu usulan menampilkan isi baru")
        shot(p, "2_usulan_saya_mahasiswa")
        # mahasiswa tidak bisa membuka SIRISMA lengkap
        p.goto(ROOT + "sirisma/index.html"); p.wait_for_timeout(1500)
        cek("Tidak memiliki akses" in p.locator("#app").inner_text(), "mahasiswa membuka SIRISMA lengkap → Tidak memiliki akses")
        p.context.close()

        # ================= 2. mahasiswa lain: tidak melihat usulan orang lain
        p = page_as(br, *MHS2)
        p.goto(HUBURL + "#/hub/usulan"); ready(p); p.wait_for_selector(".hub-tabs")
        cek(p.locator(".card.usul").count() == 0, "mahasiswa lain: usulan orang lain tidak terlihat")
        p.context.close()

        # ================= 3. dosen di SIRISMA: ajukan perubahan, tanpa hapus
        p = page_as(br, *DOSEN)
        p.goto(BASE + "#/hub"); ready(p); p.wait_for_selector("table.hub")
        cek(p.locator("#app button", has_text="Hapus").count() == 0, "dosen: tanpa tombol Hapus")
        cek(p.locator(".konf button[data-aksi='ajukan-ubah']").count() >= 1 and p.locator("table.hub button[data-aksi='ajukan-ubah']").count() > 100, "dosen: tombol Ajukan perubahan di konferensi & jurnal")
        p.click("details.lipat summary")   # tenggat ICDSG 2026 sudah lewat → di daftar "sudah ditutup"
        r = p.evaluate(SEJAJAR_JS)
        cek(r["kartu"] >= 3 and not r["salah"], f"kartu konferensi sejajar & sama tinggi per baris ({r})")
        kartu = p.locator(".konf", has_text="ICDSG 2026").first
        kartu.locator("button[data-aksi='ajukan-ubah']").click(); p.wait_for_selector("#dialogBesar[open] [name='nama']")
        cek(p.locator("#dialogBesar [name='nama']").input_value() == KONF and p.locator("#dialogBesar [name='batas_akhir']").input_value() == "2026-09-05", "form perubahan terisi data sekarang")
        p.click("#dialogBesar button:has-text('Kirim usulan')")
        cek("Belum ada data yang diubah" in toast(p), "tanpa perubahan → ditolak di browser")
        isi_form(p, {"batas_akhir": "2026-12-31", "biaya": "IDR 2.500.000"})
        p.click("#dialogBesar button:has-text('Kirim usulan')")
        cek("alasan perubahan" in toast(p), "perubahan wajib alasan")
        isi_form(p, {"alasan": "Tenggat diperpanjang panitia (email 1 Des)"})
        p.click("#dialogBesar button:has-text('Kirim usulan')"); toast(p)
        p.wait_for_selector(".card.usul")
        k = p.locator(".card.usul").first
        cek("Perubahan data" in k.inner_text() and k.locator("td.lama").count() == 2 and k.locator("td.baru", has_text="IDR 2.500.000").count() == 1,
            "Usulan saya dosen: tabel Sekarang → Usulan (2 kolom berubah)")
        shot(p, "3_usulan_dosen")
        cek(p.locator("#mainNav > a", has_text="Jurnal & Event Hub").locator(".pill").count() == 0, "dosen: tanpa angka verifikasi di menu")
        p.context.close()

        # ================= 4. admin: verifikasi
        p = page_as(br, *ADMIN)
        p.goto(BASE + "#/hub"); ready(p); p.wait_for_selector("table.hub")
        cek(p.locator("#mainNav a", has_text="Jurnal & Event Hub").first.locator(".pill").inner_text() == "3" or
            p.locator("#mainNav .nav-lain-btn .pill").inner_text() == "3", "admin: angka 3 usulan menunggu di menu Hub")
        cek(p.locator(".hub-notice").count() == 1 and "3 usulan menunggu" in p.locator(".hub-notice").inner_text(), "admin: pemberitahuan usulan menunggu")
        cek(p.locator("#app button", has_text="Ajukan perubahan").count() == 0 and p.locator(".konf button", has_text="Hapus").count() >= 1, "admin: Ubah/Hapus langsung, tanpa Ajukan perubahan")
        p.click(".hub-notice a"); ready(p); p.wait_for_selector(".card.usul")
        cek(p.locator(".card.usul").count() == 3, "verifikasi: 3 usulan menunggu")
        cek("Mahasiswa" in p.locator(".card.usul", has_text="GDT 2027").inner_text() and "Pengusul: Nabila" in p.locator(".card.usul", has_text="GDT 2027").inner_text(), "verifikasi: identitas pengusul tampil untuk admin")
        dup = p.locator(".card.usul", has_text="Usulan baru").filter(has_text="Mungkin duplikat")
        cek(dup.count() == 1, "verifikasi: usulan duplikat ditandai")
        shot(p, "4_verifikasi_admin")
        # tolak duplikat (alasan wajib)
        dup.locator("button[data-aksi='tolak']").click(); p.wait_for_selector("#dialogBesar[open] textarea")
        p.click("#dialogBesar button:has-text('Tolak usulan')")
        cek("alasan" in toast(p).lower(), "tolak tanpa alasan → diminta alasan")
        p.fill("#dialogBesar textarea", "Sudah ada di Hub (ICDSG 2026)."); p.click("#dialogBesar button:has-text('Tolak usulan')")
        cek("ditolak" in toast(p), "usulan duplikat ditolak")
        p.wait_for_selector(".card.usul")
        # terima usulan mahasiswa (dengan suntingan)
        p.locator(".card.usul", has_text="GDT 2027").locator("button[data-aksi='terima']").click(); p.wait_for_selector("#dialogBesar[open] [name='nama']")
        isi_form(p, {"batas_akhir": "2027-03-15", "catatan_admin": "Tanggal disesuaikan dengan situs resmi."})
        p.click("#dialogBesar button:has-text('Terima & tampilkan')")
        cek("diterima" in toast(p), "usulan mahasiswa diterima")
        p.wait_for_selector(".card.usul")
        p.locator(".card.usul", has_text="Perubahan data").locator("button[data-aksi='terima']").click(); p.wait_for_selector("#dialogBesar[open] [name='nama']")
        cek(p.locator("#dialogBesar [name='batas_akhir']").input_value() == "2026-12-31", "form terima perubahan berisi nilai usulan")
        p.click("#dialogBesar button:has-text('Terima & terapkan perubahan')"); toast(p)
        p.wait_for_timeout(500)
        cek(p.locator(".card.usul").count() == 0 and "Tidak ada usulan" in p.locator("#app").inner_text(), "antrean kosong setelah diputuskan")
        cek(db("select batas_akhir::text from sirisma.konferensi where nama = %s", KONF)[0][0] == "2026-12-31", "DB: perubahan dosen diterapkan")
        cek(db("select batas_akhir::text from sirisma.konferensi where nama = 'International Symposium on Geospatial Digital Twins (GDT 2027)'")[0][0] == "2027-03-15",
            "DB: konferensi usulan mahasiswa tampil dengan suntingan admin")
        p.check(".filters .switch input"); p.wait_for_selector(".card.usul.diterima")
        cek(p.locator(".card.usul.diterima").count() == 2 and p.locator(".card.usul.ditolak").count() == 1, "riwayat keputusan: 2 diterima, 1 ditolak")
        p.goto(BASE + "#/hub"); ready(p); p.wait_for_selector("table.hub")
        cek(p.locator(".konf", has_text="GDT 2027").count() == 1 and p.locator(".hub-notice").count() == 0, "Hub admin: konferensi baru tampil, pemberitahuan hilang")
        p.context.close()

        # ================= 5. mahasiswa melihat keputusan
        p = page_as(br, *MHS)
        p.goto(HUBURL + "#/hub/usulan"); ready(p); p.wait_for_selector(".card.usul")
        cek("Diterima" in p.locator(".card.usul", has_text="GDT 2027").inner_text() and "Tanggal disesuaikan" in p.locator(".card.usul", has_text="GDT 2027").inner_text(),
            "mahasiswa: usulan diterima + catatan admin")
        tolak = p.locator(".card.usul.ditolak")
        cek("Sudah ada di Hub" in tolak.inner_text() and tolak.locator("button:has-text('Ubah usulan')").count() == 0, "mahasiswa: alasan penolakan, tidak bisa diubah lagi")
        p.click(".hub-tabs a[data-tab='hub']"); ready(p); p.wait_for_selector("table.hub")
        cek(p.locator(".konf", has_text="GDT 2027").count() == 1, "mahasiswa melihat konferensi usulannya di Hub")
        p.context.close()

        # ================= 6. ponsel
        p = page_as(br, *MHS, 390, 844)
        p.goto(HUBURL); ready(p); p.wait_for_selector("table.hub")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel 390 px: Hub jembatan tanpa geser horizontal")
        shot(p, "5_ponsel_jembatan")
        p.goto(HUBURL + "#/hub/usulan"); ready(p); p.wait_for_selector(".card.usul")
        cek(p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), "ponsel 390 px: Usulan saya tanpa geser horizontal")
        p.context.close()
    finally:
        br.close()

if errors:
    print("\nERROR KONSOL/HALAMAN:"); [print(" ", e) for e in errors]
    raise SystemExit(1)
print(f"\n{len(ok)} pemeriksaan lulus\nSEMUA UJI UI HUB LULUS")
