"""Uji UI Pendaftaran PRGG di Hub Mahasiswa (sipintas/hub.html#/prgg, DRAF superadmin) + tab Pendaftaran (draf) di Admin PRGG
+ halaman Tema PRGG dosen + log bimbingan di formulir pembimbing.
Alur: akses (tanpa akses / superadmin / mahasiswa hanya PRGG) → superadmin membuka Tahap I & pemasangan tema → dosen NRW memasang
2 tema → Tahap I: ketua membuat kelompok, mengundang (terima/tolak), isi tema & calon pembimbing, ajukan → superadmin
mengalihkan pembimbing & menyetujui → kelompok PRGG I & II → tautan dokumen PRGG I → log bimbingan → pembimbing memeriksa dari
formulir SIPINTAS → Tahap II: bidding berurutan prioritas → isi otomatis & tetapkan → mahasiswa melihat kelompoknya → CSV.
Jalankan: tests/uji_ui_prgg_hub.sh (DB uji db_prgg_hub.sh + emulator PostgREST + Chrome headless). Data mahasiswa uji fiktif.
"""
import os
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui_kp.py"), encoding="utf-8").read()
exec(_src[:_src.index("with sync_playwright")])
OUT = "/home/claude/shots_prgg_hub/"; os.makedirs(OUT, exist_ok=True)
HUB = BASE + "hub.html#/prgg"
SUPER = ("calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
M = {i: (f"prgghub{i}@mail.ugm.ac.id", f"PRGG UI Mahasiswa {i}", f"25/99950{i}/TK/9950{i}") for i in range(1, 10)}

# mahasiswa uji fiktif: 1–8 diberi akses prggdaftar, 9 tidak
for i, (email, nama, nim) in M.items():
    db("insert into core.orang (email, nama, catatan) values (%s, %s, 'uji UI hub PRGG') on conflict do nothing", email, nama)
    db("insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, %s, 2025, 'S1' from core.orang where email = %s on conflict do nothing", nim, email)
    if i <= 8:
        db("insert into core.akses (orang_id, aplikasi_id, level) select id, 'prggdaftar', 'pengguna' from core.orang where email = %s on conflict do nothing", email)
# periode PRGG baru (PRGG I & II) lewat RPC sebagai superadmin agar peran & rubrik tersalin
db("select set_config('request.jwt.claims', '{\"email\":\"calvin.wijaya@mail.ugm.ac.id\"}', true); "
   "select sipintas.prgg_buat_periode('2031/2032', 'PRGG 2031/2032 (uji hub)', null, null, null, null)")
PER = db("select id from sipintas.prgg_periode where kode = '2031/2032'")[0][0]
DOSEN = {k: db("select d.orang_id::text, o.email, o.nama from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = %s", k)[0]
         for k in ("DYN", "HST", "NRW")}


def buka(br, siapa, url=HUB, **kw):
    p = page_as(br, M[siapa][0], M[siapa][1], **kw) if isinstance(siapa, int) else page_as(br, *siapa, **kw)
    p.goto(url); ready(p)
    return p


def konfirmasi(p, teks=None):
    p.wait_for_selector(".dialog[open] .dlg-foot .btn-primary, .dialog[open] .dlg-foot .btn-danger")
    p.locator(".dialog[open] .dlg-foot .btn").last.click()


with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 0. akses
    p = buka(br, 9)
    cek("belum dibuka" in p.locator("#app").inner_text().lower() and "Google Form Kaprodi" in p.locator("#app").inner_text(),
        "mahasiswa tanpa akses: Hub Mahasiswa belum dibuka (draf)")
    p.context.close()
    p = buka(br, 1)
    # 8 Des 2026: tab Skripsi (log bimbingan) kini punya aplikasi core sendiri (skripsilog) → tidak tampil tanpa aksesnya
    cek(p.locator("#mainNav a").evaluate_all("els => els.map(e => e.getAttribute('href'))") == ["#/prgg"],
        "mahasiswa uji coba PRGG saja: tab PRGG saja (tanpa KP & Skripsi)")
    cek("Pendaftaran PRGG belum dibuka" in p.locator("#app").inner_text(), "belum ada periode pendaftaran yang diatur")
    p.goto(p.url.split("#")[0] + "#/skripsi"); ready(p)
    cek(p.url.endswith("#/prgg"), "tab Skripsi tanpa akses skripsilog dialihkan ke PRGG")
    p.context.close()
    s = buka(br, SUPER)
    cek(s.locator("#mainNav a").evaluate_all("els => els.map(e => e.getAttribute('href'))") == ["#/kp", "#/prgg", "#/skripsi"]
        and "tidak terdaftar sebagai mahasiswa" in s.locator("#app").inner_text() and s.locator("a:has-text('Buka Admin PRGG')").count() == 1,
        "superadmin: tab KP · PRGG · Skripsi; info verifikator + tautan Admin PRGG")
    s.context.close()

    # ---------- 1. superadmin membuka pendaftaran (Tahap I + pemasangan tema)
    a = buka(br, SUPER, BASE + "#/prgg/admin")
    a.select_option("select[aria-label='Periode PRGG']", PER); ready(a)
    cek(a.locator(".tabs button:has-text('Pendaftaran (draf)')").count() == 1, "Admin PRGG (superadmin): tab Pendaftaran (draf)")
    a.click(".tabs button:has-text('Pendaftaran (draf)')"); a.wait_for_selector(".hb-adm-atur")
    cek("belum dipakai untuk pendaftaran" in a.locator("#app").inner_text(), "periode belum diatur: petunjuk membuka")
    a.check("input[aria-label='Tahap I dibuka (usulan mandiri)']")
    a.check("input[aria-label='Dosen boleh memasang tema']")
    a.fill("input[aria-label='Anggota maksimal']", "4")
    a.fill("input[aria-label='Maks. pilihan tema']", "2")
    a.fill("textarea[aria-label='Catatan untuk mahasiswa']", "Uji coba pendaftaran PRGG angkatan 2028.")
    a.click("button:has-text('Buka pendaftaran periode ini')")
    cek("tersimpan" in toast(a), "pengaturan tersimpan"); ready(a)
    cek(db("select tahap1_buka and tema_buka and not tahap2_buka and anggota_maks = 4 and bid_maks = 2 from sipintas.prgg_daftar_atur where periode_id = %s", PER)[0][0],
        "DB: Tahap I & tema dibuka, maks 4 anggota, 2 pilihan")
    shot(a, "01_admin_pengaturan")
    g = buka(br, ("sigitm@ugm.ac.id", "Sigit M"), BASE + "#/prgg/admin")
    cek(g.locator(".tabs button:has-text('Pendaftaran')").count() == 0, "admin PRGG biasa (bukan superadmin): tab Pendaftaran tidak tampil selama draf")
    g.context.close()

    # ---------- 2. dosen NRW memasang tema
    n = buka(br, (DOSEN["NRW"][1], DOSEN["NRW"][2]), BASE + "#/prgg/tema")
    cek(n.locator("#subNav a", has_text="Tema PRGG").count() == 1 and "pemasangan tema dibuka" in n.locator("#app").inner_text(),
        "dosen: menu Tema PRGG, pemasangan tema dibuka")
    for judul, kuota in (("Survei batimetri Waduk Sermo", "2"), ("Pemetaan kadaster 3D gedung kampus", "3")):
        n.click("button:has-text('+ Tema baru')"); n.wait_for_selector(".dialog[open]")
        n.fill(".dialog textarea[aria-label='Judul tema']", judul)
        n.fill(".dialog textarea[aria-label='Batasan tema']", "Batasan: lokasi, data, metode, keluaran.")
        n.fill(".dialog input[aria-label='KBK']", "Hidrografi" if "batimetri" in judul else "Kadaster")
        n.fill(".dialog input[aria-label='Kuota mahasiswa']", kuota)
        n.click(".dialog button:has-text('Simpan')")
        cek("ditambahkan" in toast(n), f"tema “{judul}” ditambahkan"); ready(n)
    cek(n.locator(".card h3").count() == 2, "dosen melihat 2 temanya")
    shot(n, "02_dosen_tema")

    # ---------- 3. Tahap I: ketua membuat kelompok & mengundang
    k = buka(br, 1)
    cek("Dibuka" in k.locator(".hb-chip.buka").inner_text() and "Uji coba pendaftaran PRGG" in k.locator(".hb-periode").inner_text(),
        "hub: periode, Tahap I dibuka, catatan admin")
    k.click("button:has-text('Buat kelompok (saya ketua)')"); konfirmasi(k)
    cek("Kelompok dibuat" in toast(k), "ketua membuat kelompok"); ready(k)
    for i in (2, 3, 4):
        k.fill("input[aria-label='NIM anggota yang diundang']", M[i][2]); k.click(".kph-undang button")
        cek("Undangan dikirim" in toast(k), f"undang mahasiswa {i}"); ready(k)
    cek(k.locator(".kph-undang").count() == 0 and "maksimal" in k.locator(".kph-anggota").locator("xpath=..").inner_text(),
        "kelompok penuh (4 maks.): kotak undang hilang")
    k.wait_for_selector("select[aria-label='Calon dosen pembimbing'] option:nth-child(5)", state="attached")
    k.fill("textarea[aria-label='Tema / judul PRGG']", "Pemetaan genangan banjir Kali Code berbasis UAV")
    k.fill("textarea[aria-label='Uraian singkat']", "Fotogrametri UAV + DEM untuk zona genangan.")
    k.select_option("select[aria-label='Calon dosen pembimbing']", DOSEN["DYN"][0])
    k.click("button:has-text('Simpan')")
    cek("tersimpan" in toast(k), "ketua menyimpan tema & calon pembimbing"); ready(k)
    shot(k, "03_ketua_kelompok")
    for i, terima in ((2, True), (3, False), (4, True)):
        m = buka(br, i)
        cek(m.locator(".kph-undangan").count() == 1, f"mahasiswa {i} melihat undangan")
        if terima:
            m.click("button:has-text('Terima & bergabung')"); cek("bergabung" in toast(m), f"mahasiswa {i} menerima")
        else:
            m.click(".kph-undangan button:has-text('Tolak')"); konfirmasi(m); cek("ditolak" in toast(m), f"mahasiswa {i} menolak")
        if i == 2: shot(m, "04_anggota_bergabung")
        m.context.close()
    k.reload(); ready(k)
    k.click("button:has-text('Ajukan ke Kaprodi/admin')"); konfirmasi(k)
    cek("dikirim" in toast(k), "ketua mengajukan (3 anggota)"); ready(k)
    cek(k.locator(".kph-tahap li.kini").inner_text() == "Diajukan", "stepper: Diajukan")

    # ---------- 4. superadmin: periksa → alihkan pembimbing → setujui
    a.reload(); ready(a); a.click(".tabs button:has-text('Pendaftaran (draf)')"); a.wait_for_selector(".seg-tabs")
    cek("Usulan Tahap I (1)" in a.locator(".seg-tabs").inner_text(), "antrean: 1 usulan menunggu")
    a.click("table.data button:has-text('Periksa')"); a.wait_for_selector(".dialog[open] select[aria-label='Dosen pembimbing']")
    cek("Pemetaan genangan banjir" in a.locator(".dialog").inner_text() and "(calon)" in a.locator(".dialog select option:checked").inner_text(),
        "dialog periksa: tema, anggota, calon terpilih")
    a.select_option(".dialog select[aria-label='Dosen pembimbing']", DOSEN["HST"][0])
    shot(a, "05_admin_periksa", full=False)
    a.click(".dialog button:has-text('Setujui')")
    a.wait_for_selector(".toast"); a.wait_for_timeout(400)
    t = " | ".join(a.locator(".toast").all_inner_texts()); a.evaluate("document.getElementById('toastZone').replaceChildren()")
    cek("kelompok 1 dibuat" in t and "dialihkan" in t, f"disetujui + peringatan pembimbing dialihkan: {t}"); ready(a)
    rows = db("""select m.kode, d.kode_dosen from sipintas.prgg_penilaian p join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id
                 join sipintas.prgg_komponen k on k.id = p.komponen_id join sipintas.prgg_mk m on m.id = k.mk_id
                 join core.dosen d on d.orang_id = p.penilai_id where kl.periode_id = %s and kl.no = 1 order by m.urutan""", PER)
    cek(rows == [("prgg1", "HST"), ("prgg2", "HST")], f"DB: kelompok 1, pembimbing HST untuk PRGG I & II ({rows})")

    # ---------- 5. dokumen & log bimbingan
    k.reload(); ready(k)
    cek("Disetujui" in k.locator(".notice.ok").inner_text() and "Heri" in k.locator(".notice.ok").inner_text() or "HST" in k.locator(".notice.ok").inner_text(),
        "hub: disetujui + dosen pembimbing")
    cek(k.locator(".hb-dok").count() == 2 and k.locator("input[aria-label='Proposal PRGG I']").count() == 1
        and k.locator("input[aria-label='Laporan akhir PRGG II']").count() == 1, "dokumen: PRGG I (proposal…) & PRGG II (laporan akhir…)")
    k.fill("input[aria-label='Proposal PRGG I']", "https://drive.google.com/proposal-uji")
    k.click("button:has-text('Simpan tautan PRGG I')")
    cek("tersimpan" in toast(k), "ketua menyimpan tautan proposal PRGG I"); ready(k)
    cek(db("select t.link_proposal from sipintas.prgg_tautan t join sipintas.prgg_kelompok kl on kl.id = t.kelompok_id where kl.periode_id = %s and kl.no = 1", PER)[0][0]
        == "https://drive.google.com/proposal-uji", "DB: tautan masuk prgg_tautan (terlihat penilai)")
    m2 = buka(br, 2)
    cek(m2.locator("input[aria-label='Proposal PRGG I']").count() == 0 and m2.locator(".prgg-links a", has_text="Proposal").count() == 1,
        "anggota (bukan ketua): tautan hanya dibaca")
    m2.fill("textarea[aria-label='Topik & hasil bimbingan']", "Diskusi rencana terbang UAV dan GCP.")
    m2.click("button:has-text('+ Catat bimbingan')")
    cek("tercatat" in toast(m2), "anggota mencatat bimbingan")
    m2.wait_for_selector(".kph-log li")
    shot(m2, "06_log_bimbingan")
    pen = db("""select p.id from sipintas.prgg_penilaian p join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id
                join sipintas.prgg_komponen k on k.id = p.komponen_id join sipintas.prgg_mk m on m.id = k.mk_id
                where kl.periode_id = %s and kl.no = 1 and m.kode = 'prgg1'""", PER)[0][0]
    d = buka(br, (DOSEN["HST"][1], DOSEN["HST"][2]), BASE + f"#/prgg/nilai/{pen}")
    d.wait_for_selector("text=Log bimbingan (Hub Mahasiswa)")
    d.fill("input[aria-label='Catatan dosen']", "Tambahkan 2 GCP di sisi timur.")
    d.click("button:has-text('Sudah diperiksa')")
    cek("diperiksa" in toast(d), "pembimbing memeriksa log dari formulir SIPINTAS")
    shot(d, "07_dosen_periksa")
    m2.reload(); ready(m2); m2.wait_for_selector(".kph-log li")
    cek("Tambahkan 2 GCP" in m2.locator(".kph-catatan").inner_text(), "mahasiswa melihat catatan pembimbing")
    m2.context.close(); d.context.close()

    # ---------- 6. Tahap II: bidding
    a.reload(); ready(a); a.click(".tabs button:has-text('Pendaftaran (draf)')"); a.wait_for_selector(".hb-adm-atur")
    a.uncheck("input[aria-label='Dosen boleh memasang tema']")
    a.check("input[aria-label='Tahap II dibuka (bidding tema dosen)']")
    a.click("button:has-text('Simpan pengaturan')"); toast(a); ready(a)
    b5 = buka(br, 5)
    cek(b5.locator(".hb-tema").count() == 2, "mahasiswa melihat 2 tema dosen")
    b5.locator(".hb-tema", has_text="kadaster").locator("button:has-text('Pilih')").click()
    b5.locator(".hb-tema", has_text="batimetri").locator("button:has-text('Pilih')").click()
    cek(b5.locator(".hb-tema button:has-text('Pilih'):disabled").count() == 0 and b5.locator(".hb-pilihan li").count() == 2, "2 pilihan (maks.)")
    b5.locator(".hb-pilihan li").nth(1).locator("button[aria-label='Naikkan prioritas']").click()
    cek("batimetri" in b5.locator(".hb-pilihan li").first.inner_text(), "urutan prioritas diubah (batimetri jadi pilihan 1)")
    b5.fill("input[aria-label='Alasan pilihan ke-1']", "Minat hidrografi")
    shot(b5, "08_bidding")
    b5.click("button:has-text('Simpan pilihan')")
    cek("tersimpan" in toast(b5), "pilihan tema tersimpan"); ready(b5)
    cek(db("select string_agg(t.judul || ':' || b.prioritas, ',' order by b.prioritas) from sipintas.prgg_bid b join sipintas.prgg_tema t on t.id = b.tema_id "
           "join core.mahasiswa m on m.orang_id = b.mahasiswa_id where m.nim = %s", M[5][2])[0][0].startswith("Survei batimetri Waduk Sermo:1"), "DB: prioritas 1 = batimetri")
    b5.context.close()
    for i, temas in ((6, ["batimetri"]), (7, ["kadaster"])):
        b = buka(br, i)
        for tj in temas: b.locator(".hb-tema", has_text=tj).locator("button:has-text('Pilih')").click()
        b.click("button:has-text('Simpan pilihan')"); toast(b); b.context.close()
    n.reload(); ready(n)
    cek("2 peminat" in n.locator(".card", has_text="batimetri").inner_text(), "dosen melihat peminat temanya")
    n.context.close()

    # ---------- 7. superadmin: isi otomatis & tetapkan
    a.reload(); ready(a); a.click(".tabs button:has-text('Pendaftaran (draf)')"); a.wait_for_selector(".seg-tabs")
    a.click(".seg-tabs button:has-text('Tema & bidding')"); a.wait_for_selector(".hb-adm-tema")
    a.click("button:has-text('Isi otomatis')")
    cek("dicentang" in toast(a), "isi otomatis sesuai prioritas & kuota")
    kartu = a.locator(".hb-adm-tema .card", has_text="batimetri")
    cek(kartu.locator("input[type=checkbox]:checked").count() == 2, "tema batimetri (kuota 2): 2 peminat prioritas 1 dicentang")
    shot(a, "09_admin_tema")
    kartu.locator("button:has-text('Tetapkan kelompok')").click()
    t = toast(a); cek("Kelompok 2 ditetapkan" in t, f"tetapkan tema → {t}"); ready(a)
    a.click(".seg-tabs button:has-text('Tema & bidding')"); a.wait_for_selector(".hb-adm-tema")
    cek(a.locator(".card", has_text="batimetri").locator(".badge", has_text="Kelompok 2").count() == 1, "tema batimetri: sudah ditetapkan (kelompok 2)")
    b5 = buka(br, 5)
    cek("Ditempatkan" in b5.locator(".notice.ok").inner_text() and "Kelompok PRGG 2" in b5.locator(".notice.ok").inner_text()
        and b5.locator(".kph-tahap li.kini").inner_text() == "Bimbingan & dokumen", "mahasiswa terpilih: kelompok 2 dari tema dosen")
    shot(b5, "10_mhs_ditempatkan")
    b5.context.close()

    # ---------- 8. CSV & ponsel
    a.click(".seg-tabs button:has-text('Usulan Tahap I')"); a.select_option("select[aria-label='Saring status']", "disetujui")
    cek(a.locator("table.data tbody tr").count() == 2, "2 kelompok disetujui/ditetapkan")
    with a.expect_download() as dl:
        a.click("button:has-text('Unduh CSV kelompok')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read().splitlines()
    cek(isi[0] == '"kelompok","nim","nama","email","judul"' and len(isi) == 1 + 3 + 2, f"CSV format unggah: {len(isi) - 1} baris anggota")
    hp = buka(br, 1, w=390, h=844)
    shot(hp, "11_ponsel")
    hp.context.close()
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
errors = [e for e in errors if "favicon" not in e]
print("ERROR KONSOL:", *errors, sep="\n  ") if errors else print("Tanpa error konsol.")
