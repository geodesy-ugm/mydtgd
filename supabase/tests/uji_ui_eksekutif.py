"""Uji UI Dashboard Eksekutif SIPINTAS (Chrome headless) terhadap emulator PostgREST lokal.
Alur: Ketua Departemen (triasaditya@) → Beranda: tab Dashboard Eksekutif → Progres TA (skripsi/tesis/disertasi, batang/donat,
drill-down status, rentang bulan, bandingkan bulan, tabel, unduh PNG & CSV) → Beban Dosen (semester, angkatan, peran, urut,
rincian dosen + tren, unduh PNG) → superadmin: pengaturan akses (status sinkron, buat token) → admin skripsi (helmy@): unggah
bimbingan CSV (galat → simpan), status bimbingan, tanggal mulai di detail → batas akses (dosen biasa, pejabat kedaluwarsa) → ponsel.
Jalankan: tests/uji_ui_eksekutif.sh (DB uji + emulator).
"""
import base64, json, os, uuid, sys
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/shots_eks/"; os.makedirs(OUT, exist_ok=True)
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


def page_as(browser, email, nama, w=1280, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/assets/kartu-" not in r.url and errors.append(f"[{email}] 404: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(300)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000)
    p.wait_for_timeout(300)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000)
    t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()")
    return t


def unduh(p, klik):
    with p.expect_download() as d:
        klik()
    dl = d.value
    path = OUT + dl.suggested_filename
    dl.save_as(path)
    return path, dl.suggested_filename


with sync_playwright() as pw:
    br = pw.chromium.launch()
    try:
        # ---------------- 1. Ketua Departemen
        p = page_as(br, "triasaditya@ugm.ac.id", "Trias Aditya")
        p.goto(BASE + "index.html#/"); ready(p)
        cek(p.locator(".seg-tabs a").count() == 2 and "Modul penilaian" in p.locator(".seg-tabs a.active").inner_text(),
            "Beranda pejabat: tab Modul penilaian | Dashboard Eksekutif, modul aktif")
        cek(p.locator(".module").count() == 6, "kartu modul tetap tampil di tab Modul penilaian")
        p.click(".seg-tabs a:has-text('Dashboard Eksekutif')")
        p.wait_for_selector(".eks-root .eks-svg", timeout=20000)
        cek(p.url.endswith("#/eksekutif"), "tab Dashboard Eksekutif → #/eksekutif")
        cek("Ketua Departemen" in p.locator(".hero").inner_text() and "geodesi.jpg" in p.locator(".hero").get_attribute("style"), "hero banner (foto gedung) memuat jabatan (Ketua Departemen)")
        cek(p.locator(".eks-root .tabs button.active").inner_text() == "Progres Tugas Akhir", "tab bawaan: Progres Tugas Akhir")
        shot(p, "01_progres_skripsi")
        # status saat ini: batang = 7 status (tanpa batal bila 0)
        n_status = p.locator(".eks-card").first.locator(".eks-hit").count()
        cek(n_status == 5, f"grafik status skripsi: {n_status} batang (bimbingan s.d. revisi skripsi; Selesai/Batal tidak digambar)")
        selesai = db("select count(*) from sipintas.tugas_akhir where jenis='skripsi' and status='selesai'")[0][0]
        kartu_st = p.locator(".eks-card").first
        cek(kartu_st.locator(".eks-hit", has_text="Selesai").count() == 0 and f"Selesai {selesai}" in kartu_st.locator(".eks-cat").inner_text(),
            f"Selesai tidak digambar; jumlahnya ({selesai}) disebut di catatan grafik")
        # tooltip
        p.locator(".eks-card").first.locator(".eks-hit", has_text="Revisi Proposal").hover()
        p.wait_for_selector(".eks-tip:not([hidden])")
        cek("mahasiswa" in p.locator(".eks-tip").text_content(), "tooltip muncul saat batang disorot")
        # drill-down
        p.locator(".eks-card").first.locator(".eks-hit", has_text="Revisi Proposal").click()
        p.wait_for_selector(".eks-drill .eks-card")
        rp = db("select count(*) from sipintas.tugas_akhir where jenis='skripsi' and status='revisi_proposal'")[0][0]
        cek(f"{rp} mahasiswa" in p.locator(".eks-drill h3").inner_text() and p.locator(".eks-drill tbody tr").count() == rp,
            f"klik batang Revisi Proposal → daftar {rp} mahasiswa (tanpa nilai)")
        cek("nilai" not in p.locator(".eks-drill thead").inner_text().lower(), "daftar mahasiswa tidak memuat kolom nilai")
        shot(p, "02_drill_revisi")
        p.wait_for_timeout(600)
        p.locator(".eks-drill button:has-text('Tutup')").click()
        cek(p.locator(".eks-drill .eks-card").count() == 0, "tombol Tutup menutup daftar mahasiswa")
        # donat
        p.click(".eks-seg button:has-text('Donat')")
        p.wait_for_selector(".eks-card .eks-legend")
        cek(p.locator(".eks-card").first.locator("path[fill-rule]").count() == 4, "bentuk donat: irisan per status + legenda")
        shot(p, "03_donat", full=False)
        # unduh PNG status
        path, nama = unduh(p, lambda: p.locator(".eks-card").first.locator("button:has-text('Unduh PNG')").click())
        cek(nama.endswith(".png") and open(path, "rb").read(8) == b"\x89PNG\r\n\x1a\n" and os.path.getsize(path) > 15000,
            f"unduh PNG grafik status: {nama} ({os.path.getsize(path)//1024} KB)")
        # kegiatan per bulan: rentang 24 bulan + tabel
        p.select_option(".eks-filter select[aria-label='Rentang bulan']", "24")
        p.wait_for_timeout(400)
        kartu_ev = p.locator(".eks-card").filter(has=p.locator("h3", has_text="Kegiatan per bulan"))
        n_kol = kartu_ev.locator(".eks-hit").count(); cek(n_kol == 24, f"rentang 24 bulan → {n_kol} kolom bulan")
        kartu_ev.locator(".eks-hit").nth(18).hover()
        cek("null" not in p.locator(".eks-tip").text_content() and "Lulus" in p.locator(".eks-tip").text_content(), "tooltip kegiatan per bulan tanpa teks “null”")
        kartu_ev.locator("button:has-text('Lihat tabel')").click()
        jun = kartu_ev.locator(".eks-tabel tr", has_text="Juni 2026").inner_text()
        akhir_jun = db("select count(*) from sipintas.ujian u join sipintas.tugas_akhir t on t.id=u.tugas_akhir_id where t.jenis='skripsi' and u.tahap='akhir' and u.status<>'dibatalkan' and to_char(u.tanggal,'YYYY-MM')='2026-06'")[0][0]
        cek(f"\t{akhir_jun}\t" in jun, f"tabel kegiatan: seminar akhir Juni 2026 = {akhir_jun} (sama dengan DB)")
        path, nama = unduh(p, lambda: kartu_ev.locator("button:has-text('CSV')").click())
        cek(open(path, encoding="utf-8-sig").readline().strip() == "Bulan,Seminar proposal,Seminar akhir,Lulus", f"unduh CSV kegiatan: {nama}")
        path, nama = unduh(p, lambda: kartu_ev.locator("button:has-text('Unduh PNG')").click())
        cek(os.path.getsize(path) > 20000, f"unduh PNG kegiatan per bulan ({os.path.getsize(path)//1024} KB)")
        # posisi akhir bulan
        kartu_pos = p.locator(".eks-card", has_text="Posisi mahasiswa di akhir bulan")
        kartu_pos.locator(".eks-hit").nth(23).hover()
        cek("Akhir" in p.locator(".eks-tip").text_content() and "Total" in p.locator(".eks-tip").text_content(), "tooltip posisi akhir bulan: per tahap + total")
        # bandingkan dua bulan
        kartu_b = p.locator(".eks-card", has_text="Bandingkan dua bulan")
        kartu_b.locator("select[aria-label='Bulan pembanding']").select_option("2026-05")
        kartu_b = p.locator(".eks-card", has_text="Bandingkan dua bulan")
        kartu_b.locator("select[aria-label='Bulan utama']").select_option("2026-06")
        kartu_b = p.locator(".eks-card", has_text="Bandingkan dua bulan")
        brs = kartu_b.locator("tbody tr").nth(1).inner_text()
        cek("Mei 2026" in kartu_b.inner_text() and "▲" in brs, f"bandingkan Mei vs Juni 2026: seminar akhir naik ({brs.split(chr(9))[-1]})")
        shot(p, "04_progres_24bulan")
        # angkatan
        p.select_option(".eks-filter select[aria-label='Angkatan']", "2022")
        p.wait_for_timeout(300)
        jml22 = db("select count(*) from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where t.jenis='skripsi' and m.angkatan=2022 and t.status not in ('selesai','batal')")[0][0]
        cek(p.locator(".eks-stats .stat").first.locator("b").inner_text() == str(jml22), f"filter angkatan 2022: skripsi berjalan = {jml22}")
        p.select_option(".eks-filter select[aria-label='Angkatan']", "")
        # tesis & disertasi
        p.click(".eks-filter .eks-seg button:has-text('Tesis')")
        p.wait_for_timeout(300)
        cek("Seminar tesis" in p.locator(".eks-root").inner_text(), "jenis Tesis: label Seminar tesis")
        p.click(".eks-filter .eks-seg button:has-text('Disertasi')")
        p.wait_for_timeout(300)
        cek("Ujian komprehensif" in p.locator(".eks-root").inner_text(), "jenis Disertasi: tonggak Ujian komprehensif / tertutup")
        p.click(".eks-filter .eks-seg button:has-text('Skripsi')")
        p.click(".eks-seg button:has-text('Batang')")

        # ---------------- 2. Beban dosen
        p.click(".eks-root .tabs button:has-text('Beban Dosen')")
        p.wait_for_selector(".eks-beban")
        cek("2026/2027 Gasal" in p.locator(".eks-filter select[aria-label='Semester']").inner_text(), "semester bawaan: 2026/2027 Gasal (berjalan)")
        shot(p, "05_beban_dosen")
        # semester 2025/2026 Gasal: KP/PRGG/KK ada
        p.select_option(".eks-filter select[aria-label='Semester']", "2025-1")
        p.wait_for_timeout(400)
        tbl = p.locator(".eks-beban").inner_text()
        cek("kel bimbing" in tbl and "kel" in tbl, "2025/2026 Gasal: kolom PRGG (bimbing/uji) & KP/KK terisi")
        # cocokkan PRGG pembimbing satu dosen dengan DB
        r = db("""select o.email, count(*), sum((select count(*) from sipintas.prgg_anggota a where a.kelompok_id=n.kelompok_id and a.status='aktif'))
                  from sipintas.prgg_penilaian n join sipintas.prgg_komponen k on k.id=n.komponen_id join core.orang o on o.id=n.penilai_id
                  where k.kode='pembimbing' group by 1 order by 2 desc limit 1""")[0]
        kode = db("select d.kode_dosen from core.dosen d join core.orang o on o.id=d.orang_id where o.email=%s", r[0])[0][0]
        baris = p.locator(".eks-beban tbody tr", has_text=kode).first.inner_text()
        cek(f"{r[1]} kel bimbing" in baris, f"PRGG {kode}: {r[1]} kelompok dibimbing ({r[2]} mahasiswa) = DB")
        tot_awal = int(p.locator(".eks-beban tbody tr", has_text=kode).first.locator("td").last.inner_text())
        p.click(".eks-chip:has-text('Kemah Kerja')"); p.wait_for_timeout(300)
        kartu_bb = p.locator(".eks-card", has_text="Mahasiswa bimbingan per dosen")
        tot_tanpa = int(p.locator(".eks-beban tbody tr", has_text=kode).first.locator("td").last.inner_text())
        kk_mhs = db("""select coalesce(sum(n),0) from (select distinct n.kelompok_id, (select count(*) from sipintas.kk_anggota a where a.kelompok_id=n.kelompok_id and a.status='aktif') n
                       from sipintas.kk_penilaian n where n.penilai_id=(select orang_id from core.dosen where kode_dosen=%s)) x""", kode)[0][0]
        cek(kartu_bb.locator(".eks-leg").count() == 5 and tot_awal - tot_tanpa == kk_mhs,
            f"chip Kemah Kerja dimatikan: legenda 5 jenis, total {kode} {tot_awal} → {tot_tanpa} (−{kk_mhs} mahasiswa KK)")
        p.click(".eks-chip:has-text('Kemah Kerja')"); p.wait_for_timeout(300)
        # rincian dosen + tren
        p.locator(".eks-beban tbody tr", has_text=kode).first.click()
        p.wait_for_selector("#dialog[open] .eks-dlg")
        dl = p.locator("#dialog .eks-dlg")
        cek("Tren beban per semester" in dl.inner_text() and dl.locator(".eks-svg").count() >= 1, "rincian dosen: tren per semester (grafik + tabel)")
        cek("PRGG (pembimbing)" in dl.inner_text(), "rincian dosen: daftar kelompok PRGG")
        shot(p, "06_rincian_dosen")
        path, nama = unduh(p, lambda: dl.locator("button:has-text('Unduh PNG')").first.click())
        cek(os.path.getsize(path) > 10000, f"unduh PNG tren dosen: {nama}")
        p.locator("#dialog .dlg-foot button:has-text('Tutup')").click()
        # semester skripsi berjalan: per angkatan
        p.select_option(".eks-filter select[aria-label='Semester']", "2026-1")
        p.wait_for_timeout(300)
        tad = db("""select count(*) from sipintas.pembimbing p join sipintas.tugas_akhir t on t.id=p.tugas_akhir_id
                    where t.jenis='skripsi' and p.orang_id=(select orang_id from core.dosen where kode_dosen='TAD')
                    and t.tanggal_mulai<='2027-01-31' and (t.tanggal_selesai is null or t.tanggal_selesai>='2026-08-01')""")[0][0]
        baris = p.locator(".eks-beban tbody tr", has_text="TAD").first
        cek(baris.locator("td").nth(1).locator("b").inner_text() == str(tad), f"TAD skripsi aktif 2026/2027 Gasal = {tad} (DB)")
        cek("angk." in baris.inner_text(), "sel skripsi memuat sebaran angkatan")
        p.click(".eks-filter .eks-seg button:has-text('Pembimbing utama saja')")
        p.wait_for_timeout(300)
        tad_u = db("""select count(*) from sipintas.pembimbing p join sipintas.tugas_akhir t on t.id=p.tugas_akhir_id
                    where t.jenis='skripsi' and p.urutan=1 and p.orang_id=(select orang_id from core.dosen where kode_dosen='TAD')
                    and t.tanggal_mulai<='2027-01-31' and (t.tanggal_selesai is null or t.tanggal_selesai>='2026-08-01')""")[0][0]
        baris = p.locator(".eks-beban tbody tr", has_text="TAD").first
        cek(baris.locator("td").nth(1).locator("b").inner_text() == str(tad_u), f"pembimbing utama saja: TAD = {tad_u}")
        p.click(".eks-filter .eks-seg button:has-text('Utama + pendamping')")
        path, nama = unduh(p, lambda: p.locator(".eks-card", has_text="Rincian beban per dosen").locator("button:has-text('Unduh CSV')").click())
        cek("Skripsi aktif" in open(path, encoding="utf-8-sig").readline(), f"unduh CSV beban dosen: {nama}")
        path, nama = unduh(p, lambda: p.locator(".eks-card", has_text="Mahasiswa bimbingan per dosen").locator("button:has-text('Unduh PNG')").click())
        cek(os.path.getsize(path) > 20000, f"unduh PNG beban dosen ({os.path.getsize(path)//1024} KB)")
        cek(p.locator(".eks-akses").count() == 0, "pejabat non-superadmin tidak melihat pengaturan akses")
        p.context.close()

        # ---------------- 3. superadmin: pengaturan akses
        p = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
        p.goto(BASE + "index.html#/eksekutif"); ready(p)
        p.wait_for_selector(".eks-akses")
        p.click(".eks-akses summary")
        p.wait_for_selector(".eks-akses table")
        cek(p.locator(".eks-akses tbody tr").count() == 6 and "Ketua Departemen" in p.locator(".eks-akses").inner_text(), "superadmin: daftar 6 pejabat tersinkron")
        p.click(".eks-akses button:has-text('Buat token')")
        p.click("#dialog[open] .dlg-foot .btn-primary")
        p.wait_for_selector("#dialog[open] input[readonly]")
        tok = p.locator("#dialog input[readonly]").input_value()
        cek(tok.startswith("eks_") and len(tok) > 60, "superadmin membuat token sinkron (ditampilkan sekali)")
        shot(p, "07_akses_token", full=False)
        p.click("#dialog .dlg-foot button:has-text('Selesai')")
        p.context.close()

        # ---------------- 4. admin skripsi: unggah bimbingan
        p = page_as(br, "helmy@ugm.ac.id", "Helmy")
        p.goto(BASE + "index.html#/"); ready(p)
        cek(p.locator(".seg-tabs").count() == 0, "admin skripsi (bukan pejabat) tidak melihat tab Dashboard Eksekutif")
        p.goto(BASE + "index.html#/eksekutif"); p.wait_for_timeout(800)
        cek(p.url.endswith("#/"), "#/eksekutif dialihkan ke Beranda untuk non-pejabat")
        p.goto(BASE + "index.html#/skripsi/admin"); ready(p)
        cek(p.locator(".stat", has_text="Bimbingan (pra-proposal)").count() == 1, "admin skripsi: ubin Bimbingan (pra-proposal)")
        p.click("a:has-text('Unggah bimbingan (CSV)')"); ready(p)
        p.fill("textarea[aria-label='Isi CSV']", "NIM;Nama;Email;Pembimbing 1;Pembimbing 2;Judul;Tanggal mulai\n"
               "23/599001/TK/59001;Uji Bimbingan Satu;;TAD;HST;Judul uji satu;01/09/2026\n"
               "23/599002/TK/59002;Uji Bimbingan Dua;;ZZZ;;;\n")
        p.click("button:has-text('Periksa')")
        p.wait_for_selector(".notice.bad")
        cek("ZZZ" in p.locator(".notice.bad").inner_text() and p.locator("button:has-text('Simpan ke database')").is_disabled(),
            "unggah bimbingan: kode dosen salah → galat, tombol simpan nonaktif")
        p.fill("textarea[aria-label='Isi CSV']", "NIM;Nama;Email;Pembimbing 1;Pembimbing 2;Judul;Tanggal mulai\n"
               "23/599001/TK/59001;Uji Bimbingan Satu;;TAD;HST;Judul uji satu;01/09/2026\n"
               "23599002TK59002;Uji Bimbingan Dua;;PBS;;;\n")
        p.click("button:has-text('Periksa')")
        p.wait_for_selector(".notice.ok")
        p.click("button:has-text('Simpan ke database')")
        p.click("#dialog[open] .dlg-foot .btn-primary")
        cek("tersimpan" in toast(p).lower(), "unggah bimbingan: 2 mahasiswa tersimpan")
        r = db("select t.status, t.tanggal_mulai::text from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='23/599001/TK/59001'")[0]
        cek(r == ("bimbingan", "2026-09-01"), "status bimbingan + tanggal mulai 01/09/2026 → 2026-09-01")
        shot(p, "08_unggah_bimbingan")
        p.goto(BASE + "index.html#/skripsi/admin"); ready(p)
        p.locator(".stat", has_text="Bimbingan (pra-proposal)").click()
        cek(p.locator("tbody tr", has_text="Uji Bimbingan Satu").count() == 1, "daftar admin: saring status bimbingan")
        p.locator("tbody tr", has_text="Uji Bimbingan Satu").click(); ready(p)
        cek(p.locator("label:has-text('Mulai bimbingan') + input").input_value() == "2026-09-01", "detail admin: isian Mulai bimbingan")
        p.locator("label:has-text('Mulai bimbingan') + input").fill("2026-08-25")
        p.click("button:has-text('Simpan data skripsi')")
        toast(p)
        cek(db("select t.tanggal_mulai::text from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='23/599001/TK/59001'")[0][0] == "2026-08-25",
            "admin mengubah tanggal mulai bimbingan")
        p.context.close()

        # ---------------- 5. batas akses
        p = page_as(br, "ruliandaru@ugm.ac.id", "Ruli Andaru")
        p.goto(BASE + "index.html#/"); ready(p)
        cek(p.locator(".seg-tabs").count() == 0, "pejabat yang belum/tidak ada di sheet tidak melihat dashboard")
        p.context.close()
        db("update core.eksekutif set berlaku_sampai = current_date - 1 where email = 'cecep.pratama@ugm.ac.id'")
        p = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama")
        p.goto(BASE + "index.html#/eksekutif"); p.wait_for_timeout(1500)
        cek(p.locator(".seg-tabs").count() == 0 and p.url.endswith("#/"), "masa jabatan berakhir (berlaku_sampai lewat) → dashboard tertutup")
        p.context.close()
        db("update core.eksekutif set berlaku_sampai = null where email = 'cecep.pratama@ugm.ac.id'")

        # ---------------- 6. ponsel
        p = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta", w=390, h=844)
        p.goto(BASE + "index.html#/eksekutif"); ready(p)
        p.wait_for_selector(".eks-svg")
        lebar = p.evaluate("document.documentElement.scrollWidth")
        cek(lebar <= 400, f"ponsel 390 px: tanpa gulir horizontal halaman ({lebar} px)")
        shot(p, "09_ponsel_progres")
        p.click(".eks-root .tabs button:has-text('Beban Dosen')"); p.wait_for_selector(".eks-beban")
        shot(p, "10_ponsel_beban")
        p.context.close()
    finally:
        br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("ERROR KONSOL:"); [print(" ", e) for e in errors]
    sys.exit(1)
