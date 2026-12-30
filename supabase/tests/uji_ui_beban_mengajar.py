"""Uji UI Pembagian Beban Mengajar (SIPINTAS → Dashboard Eksekutif, khusus superadmin) terhadap emulator PostgREST lokal.
Semester uji dibuat sendiri lewat tampilan (2041-x, 2042-x) dan dihapus di akhir; matriks hasil impor tidak disentuh.
Setiap angka di layar dan di berkas Excel dibandingkan dengan hitungan mandiri dari database memakai pecahan eksak.
Alur: semester baru → tambah MK dari SIPORTO → isi 1, pecahan, papan ketik, urungkan → dosen luar → atur MK (SKS, jumlah kelas,
label, tambah/hapus/geser kelas) → rekap (program, urut, rincian, perlu diperiksa) → setahun → Excel → kunci → salin semester →
simpan gagal lalu coba lagi → batas akses (pejabat, dosen, tampilan dosen biasa) → ponsel → hapus semester.
Jalankan: supabase/tests/uji_ui_beban_mengajar.sh (DB uji + emulator).
"""
import base64, csv, json, os, sys, uuid
from collections import defaultdict
from fractions import Fraction as F
import psycopg2
from playwright.sync_api import sync_playwright

AKAR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BASE = "http://localhost:8787/sipintas/"
OUT = os.environ.get("SHOTS", "/home/claude/shots_bm/"); os.makedirs(OUT, exist_ok=True)
SUPER, PEJABAT, DOSEN = "calvin.wijaya@mail.ugm.ac.id", "triasaditya@ugm.ac.id", "dwilestari@ugm.ac.id"
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a or None); return k.fetchall() if k.description else None


def rpc_sebagai(email, sql, *a):
    """Jalankan fungsi sebagai pengguna (role authenticated + klaim email); kembalikan (hasil, kode galat)."""
    c = psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t"); k = c.cursor()
    try:
        k.execute("select set_config('request.jwt.claims', %s, true)", [json.dumps({"email": email})]); k.execute("set local role authenticated")
        k.execute(sql, a or None); h = k.fetchone()[0]; c.commit(); return h, None
    except psycopg2.Error as e:
        c.rollback(); return None, e.pgcode
    finally:
        c.close()


def siapkan_db():
    """Katalog S1 Kurikulum 2026 (dari template impor SIPORTO) + minimal satu MK S2 + satu pejabat eksekutif."""
    for x in csv.DictReader(open(f"{AKAR}/siporto/assets/template/mk_kurikulum2026_S1.csv", encoding="utf-8-sig"), delimiter=";"):
        db("insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks, semester, sifat) values ('S1-2026', %s, %s, %s, %s, %s) on conflict do nothing",
           x["kode"], x["nama"], x["sks"] or None, x["semester"] or None, x["sifat"] or None)
    if not db("select 1 from siporto.mata_kuliah where kurikulum_id = 'S2-2021' limit 1"):
        db("insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks, sifat) values ('S2-2021', 'TKD226201', 'Sistem Referensi dan Penentuan Posisi', 3, 'W')")
    db("insert into core.eksekutif (email, jabatan) values (%s, 'Ketua Departemen') on conflict do nothing", PEJABAT)
    db("delete from sipintas.bm_semester where kode like '204%%'")


def jwt(email):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    return b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "email": email,
        "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"


def sesi(email, nama):
    return {"access_token": jwt(email), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "aud": "authenticated", "role": "authenticated", "email": email,
                     "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


def page_as(browser, email, nama, w=1366, h=900, ponsel=False):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True, has_touch=ponsel, is_mobile=ponsel)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/assets/kartu-" not in r.url and errors.append(f"[{email}] 404: {r.url}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(250); p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000); p.wait_for_timeout(300)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def toast(p):
    p.wait_for_selector(".toast", timeout=8000); t = p.locator(".toast").last.inner_text()
    p.evaluate("document.getElementById('toastZone').replaceChildren()"); return t


def angka(t):
    t = t.strip().replace("–", "0").replace("−", "-").replace("+", "").replace(".", "").replace(",", ".")
    return float(t or 0)


def buka(p):
    p.goto(BASE + "#/eksekutif"); ready(p); t = p.locator("#app .tabs button:visible", has_text="Pembagian Beban Mengajar")
    if not t.count(): p.locator("#app .tabs button:visible", has_text="Lainnya").click()      # layar sempit
    t.first.click(); p.wait_for_selector(".bm-bilah, .bm .empty")


def tab(p): return [t for t in p.locator("#app .tabs button").all_inner_texts() if t != "Lainnya"]   # "Lainnya" = perapi tab layar sempit
def dlg(p, tombol): p.click(f"#dialog .dlg-foot >> text='{tombol}'")
def sel(p, dosen, mk, kelas="A"):
    k, o = db("select k.id::text, null from sipintas.bm_kelas k join siporto.mata_kuliah m on m.id = k.mk_id where k.semester = %s and k.program = %s and m.kode = %s and k.kelas = %s", p.sem, p.prog, mk, kelas)[0]
    o = "luar" if dosen is None else str(db("select id from core.orang where nama = %s", dosen)[0][0])
    return p.locator(f'td.bm-sel[data-k="{k}"][data-o="{o}"]')


def tersimpan(p):
    p.wait_for_function("/^Tersimpan \\d/.test(document.querySelector('.bm-status')?.textContent || '')", timeout=6000)


def hitung(sem, program=None):
    """Beban eksak dari database: {orang|'luar': {lembar: SKS}}, {orang: jumlah kelas}."""
    K = db("""select k.id, k.program, k.semester_ke, k.jumlah_kelas, coalesce(k.sks_khusus, m.sks)::text, k.luar
              from sipintas.bm_kelas k join siporto.mata_kuliah m on m.id = k.mk_id where k.semester = %s""", sem)
    isi = defaultdict(dict)
    for k, o, v in db("select i.kelas_id, i.orang_id, i.isian from sipintas.bm_isi i join sipintas.bm_kelas k on k.id = i.kelas_id where k.semester = %s", sem): isi[k][str(o)] = F(v)
    beban, kelas = defaultdict(lambda: defaultdict(F)), defaultdict(F)
    for kid, pr, ke, n, sks, luar in K:
        baris = dict(isi[kid]) | ({"luar": F(luar)} if luar else {}); p = sum(baris.values(), F(0))
        for o, v in baris.items():
            if program and pr not in program: continue
            beban[o][(pr, ke)] += F(n) * v * F(sks) / p; kelas[o] += F(n) * v
    return beban, kelas


def bandingkan_matriks(p, sem, program, ke, pesan):
    """Setiap baris lembar yang tampil: jumlah kelas & beban di layar = hitungan database."""
    beban, _ = hitung(sem); n = 0
    for tr in p.locator(".bm-tabel tbody tr:not(.bm-seksi)").all():
        o = tr.locator("td.bm-sel").first.get_attribute("data-o"); layar = angka(tr.locator("td.bm-hasil-sks").inner_text())
        assert abs(layar - float(beban.get(o, {}).get((program, ke), 0))) < 0.0051, (pesan, o, layar, float(beban.get(o, {}).get((program, ke), 0))); n += 1
    cek(n >= 25, f"{pesan}: {n} baris cocok dengan hitungan database")


siapkan_db()
with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path=os.environ.get("CHROME") or None, args=["--no-sandbox"])
    try:
        # ---------------- 1. Semester baru & menambah mata kuliah
        p = page_as(br, SUPER, "Calvin Wijaya"); p.sem, p.prog = "2041-2", "S1"; buka(p)
        cek(tab(p)[:3] == ["Progres Tugas Akhir", "Beban Dosen", "Pembagian Beban Mengajar"], "superadmin melihat tab Pembagian Beban Mengajar")
        cek(p.locator("text=Pengaturan akses").count() == 0, "panel pengaturan akses dashboard tidak ikut tampil di tab ini")
        p.click(".bm >> text=/Semester baru|Buat matriks semester/")
        p.evaluate("""() => { const [t, g, s] = document.querySelectorAll('#dialog select'); t.append(new Option('2041/2042', '2041')); t.value = '2041';
            g.value = '2'; g.dispatchEvent(new Event('change')); s.value = ''; s.dispatchEvent(new Event('change')); }""")
        dlg(p, "Buat matriks"); cek("Genap 2041/2042 dibuat" in toast(p), "semester kosong dibuat lewat dialog")
        p.wait_for_selector(".bm-lembar"); pil = p.locator(".bm-lembar .chip").evaluate_all("xs => xs.map((x) => x.firstChild.textContent)")
        cek(pil == ["Sem 2", "IUP Sem 2", "Sem 4", "IUP Sem 4", "Sem 6", "IUP Sem 6", "Sem 8", "IUP Sem 8", "S2", "S2 MBR", "S3"], "lembar semester genap tersedia seperti di Excel")
        p.click("text=Tambah mata kuliah"); p.wait_for_selector(".bm-pilih-mk")
        cek(p.locator("#dialog [aria-label='Semester kurikulum']").input_value() == "2" and p.locator(".bm-pilih-mk tbody tr").count() == 9, "katalog SIPORTO tersaring ke semester 2 Kurikulum 2026")
        for kode in ("TKGD262201", "TKGD262204", "TKGD262208"): p.locator(".bm-pilih-mk tr", has_text=kode).locator("input").check()
        dlg(p, "Tambahkan 3 mata kuliah"); cek("6 kelas ditambahkan" in toast(p), "3 mata kuliah × kelas A, B = 6 kelas")
        MK = {k: (n, s) for k, n, s in db("select kode, nama, sks from siporto.mata_kuliah where kode in ('TKGD262201','TKGD262204','TKGD262208')")}
        cek([t.strip() for t in p.locator(".bm-mk").all_inner_texts()] == [MK[k][0] for k in ("TKGD262201", "TKGD262204", "TKGD262208")]
            and [t.strip() for t in p.locator(".bm-r-sks td:not(.bm-hasil)").all_inner_texts()] == [str(MK[k][1]) for k in ("TKGD262201", "TKGD262204", "TKGD262208")], "nama & SKS kolom dibaca dari SIPORTO")

        # ---------------- 2. Mengisi sel
        F2, HP, PST = "TKGD262201", "TKGD262204", "TKGD262208"
        for d in ("Abdul Basith", "Hilmiyati Ulinnuha"): sel(p, d, F2).click()
        sel(p, None, F2).click(); tersimpan(p)
        cek(p.locator(f'.bm-r-pengampu td[data-k="{sel(p, None, F2).get_attribute("data-k")}"]').inner_text() == "3", "jumlah pengampu = jumlah angka di kolom, termasuk dosen luar")
        cek(db("select count(*) from sipintas.bm_isi i join sipintas.bm_kelas k on k.id = i.kelas_id where k.semester = '2041-2'")[0][0] == 2
            and db("select luar from sipintas.bm_kelas k join siporto.mata_kuliah m on m.id = k.mk_id where k.semester = '2041-2' and m.kode = %s and k.kelas = 'A'", F2)[0][0] == "1", "klik sel tersimpan otomatis ke database")
        sel(p, "Bambang Kun Cahyono", PST).click(); p.keyboard.press("Delete"); p.keyboard.type("4/14"); p.keyboard.press("Enter")
        cek(p.evaluate("document.activeElement.classList.contains('bm-sel')"), "Enter menyimpan isian dan pindah ke sel di bawahnya")
        sel(p, "Mohamad Bagas Setiawan", PST).focus(); p.keyboard.type("10/14"); p.keyboard.press("Enter"); tersimpan(p)
        cek(sel(p, "Bambang Kun Cahyono", PST).inner_text() == "4/14" and sel(p, "Mohamad Bagas Setiawan", PST).inner_text() == "10/14", "pecahan pertemuan diketik langsung di sel")
        sel(p, "Bambang Kun Cahyono", PST).click(); cek("4/14" in p.locator(".bm-bar-info").inner_text() and sel(p, "Bambang Kun Cahyono", PST).inner_text() == "4/14", "klik pada pecahan tidak menghapusnya; rumusnya tampil di bilah bawah")
        p.fill(".bm-isian", "satu"); p.keyboard.press("Enter"); cek("tidak dikenali" in toast(p) and sel(p, "Bambang Kun Cahyono", PST).inner_text() == "4/14", "isian yang bukan angka ditolak")
        p.keyboard.press("Escape"); sel(p, "Dwi Lestari", HP).click(); sel(p, "Dwi Lestari", HP).press("ArrowRight"); p.keyboard.press(" ")
        cek(sel(p, "Dwi Lestari", HP, "B").inner_text() == "1", "panah pindah sel, Spasi mengisi 1")
        p.keyboard.press("Control+z"); cek(sel(p, "Dwi Lestari", HP, "B").inner_text() == "", "Ctrl+Z membatalkan isian terakhir")
        p.keyboard.press(" "); p.keyboard.press("Delete"); p.click(".bm-bar >> text=Urungkan"); cek(sel(p, "Dwi Lestari", HP, "B").inner_text() == "1", "tombol Urungkan mengembalikan isian yang dihapus")
        tersimpan(p); bandingkan_matriks(p, "2041-2", "S1", 2, "matriks Sem 2"); shot(p, "01_matriks_ubah")

        # ---------------- 3. Mengatur mata kuliah
        p.click(f".bm-mk-btn >> text={MK[HP][0]}"); d = p.locator("#dialog")
        d.locator('[aria-label="SKS"]').fill("4"); d.locator('[aria-label="Jumlah kelas A"]').fill("2"); d.locator('[aria-label="Dosen luar kelas B"]').fill("1/2"); d.locator('[aria-label="Asal dosen luar kelas B"]').fill("FMIPA")
        d.locator('[aria-label="Label kelas B"]').fill("c"); dlg(p, "Simpan"); toast(p)
        r = db("select k.kelas, k.jumlah_kelas, k.sks_khusus::float, k.luar, k.luar_dari from sipintas.bm_kelas k join siporto.mata_kuliah m on m.id = k.mk_id where k.semester = '2041-2' and m.kode = %s order by k.kelas", HP)
        cek(r == [("A", 2, 4.0, None, None), ("C", 1, 4.0, "1/2", "FMIPA")], "SKS khusus, jumlah kelas, dosen luar & asalnya, dan label kelas tersimpan")
        cek("4*" in p.locator(".bm-r-sks").inner_text(), "SKS yang berbeda dengan SIPORTO diberi tanda"); bandingkan_matriks(p, "2041-2", "S1", 2, "setelah SKS & jumlah kelas diubah")
        p.locator(".bm-r-n td:not(.bm-hasil)").nth(2).click(); cek(d.locator("h2").inner_text() == MK[HP][0] and p.evaluate("document.activeElement.getAttribute('aria-label')") == "Jumlah kelas A", "klik baris Jumlah kelas/SKS langsung membuka isiannya"); dlg(p, "Batal")
        p.click(f".bm-mk-btn >> text={MK[PST][0]}"); d.locator("text=Geser ke kiri").click(); p.wait_for_timeout(500); dlg(p, "Batal")
        cek([t.strip() for t in p.locator(".bm-mk").all_inner_texts()] == [MK[k][0] for k in (F2, PST, HP)], "kolom mata kuliah bisa digeser")
        p.click(f".bm-mk-btn >> text={MK[F2][0]}"); d.locator("text=Tambah kelas").click(); cek("Kelas C ditambahkan" in toast(p), "kelas paralel ditambah dari dialog mata kuliah")
        d.locator("tbody tr").last.locator("text=Hapus").click(); dlg(p, "Batal"); p.wait_for_timeout(200); cek(d.locator("h2").inner_text() == MK[F2][0], "batal menghapus kembali ke dialog mata kuliah")
        d.locator("tbody tr").last.locator("text=Hapus").click(); dlg(p, "Hapus kelas"); cek("Kelas dihapus" in toast(p) and p.locator(".bm-r-kelas td:not(.bm-hasil)").count() == 6, "kelas dihapus setelah konfirmasi")

        # ---------------- 4. S2 (tanpa semester kurikulum) lalu rekap
        p.click(".bm-lembar >> text=S2 >> nth=0"); p.click("text=Tambah mata kuliah"); p.wait_for_selector(".bm-pilih-mk"); p.fill("#dialog input[type=search]", "a"); p.wait_for_timeout(150)
        p.locator(".bm-pilih-mk tbody input").first.check(); dlg(p, "Tambahkan 1 mata kuliah"); toast(p); p.prog = "S2"
        p.locator("td.bm-sel").nth(11).click(); tersimpan(p); p.click(".bm-bar >> text=Selesai"); p.wait_for_selector("text=Ubah matriks")
        cek(p.locator(".bm-bar").count() == 0 and p.locator(".bm-lembar .chip").count() == 2, "tampilan biasa hanya memuat lembar yang berisi")
        p.click(".bm-bilah >> text=Rekap per dosen"); p.wait_for_selector(".bm-rekap"); beban, kelas = hitung("2041-2"); nama = {str(i): n for i, n in db("select id, nama from core.orang")}
        baris = {tr.locator("td").nth(1).inner_text().split("\n")[0]: tr for tr in p.locator(".bm-rekap tbody tr").all()}
        for o, x in beban.items():
            nm = "Dosen luar" if o == "luar" else nama[o]; tr = next(v for k, v in baris.items() if k.startswith(nm)); td = tr.locator("td.num").all_inner_texts()
            assert abs(angka(td[-1]) - float(sum(x.values()))) < 0.0051 and abs(angka(td[-2]) - float(kelas[o])) < 0.0051, (nm, td, float(sum(x.values())))
        cek(True, f"rekap gabungan: total SKS & jumlah kelas {len(beban)} baris cocok dengan database")
        total = sum(sum(x.values()) for o, x in beban.items()); cek(abs(angka(p.locator(".bm-rekap tr.bm-jml").last.locator("td").last.inner_text()) - float(total)) < 0.0051, "jumlah seluruhnya = total SKS semua kelas")
        aktif = db("select count(*) from core.orang o join core.dosen d on d.orang_id = o.id where coalesce(nullif(d.status, ''), 'Aktif') = 'Aktif' and o.aktif")[0][0]
        cek(f"normal {aktif} dosen aktif × 4 = {aktif * 4} SKS" in p.locator(".eks-stats").inner_text(), "beban normal = jumlah dosen aktif × 4 SKS"); shot(p, "02_rekap")
        p.click(".eks-chip >> text=/^S2$/"); s1, _ = hitung("2041-2", ("S1", "IUP", "MBR", "S3")); cek(abs(angka(p.locator(".bm-rekap tr.bm-jml").last.locator("td").last.inner_text()) - float(sum(sum(x.values()) for x in s1.values()))) < 0.0051, "program bisa dikeluarkan dari hitungan"); p.click(".eks-chip >> text=/^S2$/")
        p.locator(".bm-rekap tbody tr", has_text="Bambang Kun Cahyono").click(); t = d.inner_text(); cek("4/14" in t and MK[PST][0] in t, "rincian dosen menampilkan kelas dan isiannya"); dlg(p, "Tutup")
        p.click(".bm-periksa summary"); t = p.locator(".bm-periksa").inner_text(); cek("SKS berbeda dengan SIPORTO (1)" in t and "Jumlah pengampu tidak bulat" in t and "Dosen aktif tanpa beban" in t, "daftar yang perlu diperiksa sesuai isi matriks")
        p.click(".bm-periksa >> text=Ikuti SIPORTO"); cek("mengikuti SIPORTO" in toast(p) and db("select count(*) from sipintas.bm_kelas where semester = '2041-2' and sks_khusus is not null")[0][0] == 0, "SKS bisa dikembalikan mengikuti SIPORTO")

        # ---------------- 5. Setahun: Gasal belum ada → dibuat → rerata
        p.click(".bm-bilah >> text=Setahun"); cek("Gasal 2041/2042 belum ada" in p.locator(".bm .notice").inner_text() and p.locator(".bm-rekap tr.bm-jml td").nth(4).inner_text() == "", "rerata setahun kosong selama Gasal belum ada")
        p.click("text=Buat Gasal 2041/2042"); p.evaluate("() => { const s = document.querySelectorAll('#dialog select')[2]; s.value = '2041-2'; s.dispatchEvent(new Event('change')); }")
        dlg(p, "Buat matriks"); cek("Gasal 2041/2042 dibuat dengan 7 kelas" in toast(p), "semester baru disalin dari semester lain beserta isinya")
        gasal, _ = hitung("2041-1"); genap, _ = hitung("2041-2"); jml = lambda x: {o: sum(v.values()) for o, v in x.items()}; cek(jml(gasal) == jml(genap), "salinan menghasilkan beban yang sama persis")
        db("update sipintas.bm_kelas set jumlah_kelas = 3 where semester = '2041-1' and program = 'S1'"); p.click("text=Muat ulang data"); p.wait_for_selector(".bm-tabel"); p.click(".bm-bilah >> text=Setahun"); gasal, _ = hitung("2041-1")
        for o in genap:
            if o == "luar": continue
            td = [angka(x) for x in p.locator(".bm-rekap tbody tr", has=p.locator(f"b:text-is(\"{nama[o]}\")")).locator("td.num").all_inner_texts()[1:]]
            s = lambda x: float(sum(v for (pr, _), v in x[o].items() if pr in ("S1", "IUP"))); a = lambda x: float(sum(x[o].values()))
            harap = [s(gasal), s(genap), (s(gasal) + s(genap)) / 2, a(gasal), a(genap), (a(gasal) + a(genap)) / 2]; assert all(abs(x - y) < 0.0051 for x, y in zip(td, harap)), (nama[o], td, harap)
        cek(True, "setahun: Gasal, Genap, dan rerata (sarjana & semua prodi) cocok dengan database"); shot(p, "03_setahun")

        # ---------------- 6. Unduh Excel
        with p.expect_download() as dl: p.click("text=Unduh Excel")
        f = OUT + dl.value.suggested_filename; dl.value.save_as(f); cek(dl.value.suggested_filename == "Pembagian Beban Mengajar Gasal 2041-2042.xlsx", "nama berkas Excel memuat semesternya")
        import openpyxl
        W, V = openpyxl.load_workbook(f), openpyxl.load_workbook(f, data_only=True); cek(W.sheetnames[-2:] == ["Matriks-Gab", "BM Gabungan"] and len(W.sheetnames) == 4, "lembar Excel: matriks + Matriks-Gab + BM Gabungan")
        cek(str(W["Matriks-Gab"]["D6"].value).startswith("=SUM(") and "SUMPRODUCT(" in str(W[W.sheetnames[0]].cell(10, 4 + 6 + 1).value), "hasil hitung di Excel berupa rumus")
        g = jml(gasal); gelar = {str(i): n for i, n in db("select o.id, coalesce(d.nama_gelar, o.nama) from core.orang o left join core.dosen d on d.orang_id = o.id")}
        x = {V["Matriks-Gab"].cell(r, 3).value: V["Matriks-Gab"].cell(r, 4).value for r in range(6, 50)}
        assert all(abs(x["Dosen luar" if o == "luar" else gelar[o]] - float(b)) < 1e-9 for o, b in g.items()); cek(True, "beban tiap dosen di Excel = database")

        # ---------------- 7. Kunci & akses server
        p.click(".bm-bilah >> text=Matriks"); p.select_option(".bm-bilah select", "2041-2"); p.wait_for_selector("text=Ubah matriks"); p.click(".bm-bilah >> text=Pengaturan"); d.locator('[aria-label="Beban normal"]').fill("4,5"); d.locator("textarea").fill("Hasil rapat prodi"); dlg(p, "Simpan"); toast(p)
        cek("Hasil rapat prodi" in p.locator(".bm-catatan").inner_text() and float(db("select sks_normal from sipintas.bm_semester where kode = '2041-2'")[0][0]) == 4.5, "beban normal & catatan tersimpan")
        p.click(".bm-bilah >> text=Pengaturan"); dlg(p, "Kunci matriks"); toast(p); cek(p.locator("text=Ubah matriks").count() == 0 and p.locator(".bm-bilah .badge").inner_text() == "Dikunci", "matriks terkunci tidak bisa diubah di layar")
        kid = db("select id::text from sipintas.bm_kelas where semester = '2041-2' limit 1")[0][0]; isi1 = json.dumps([{"k": kid, "o": None, "v": "1"}])
        cek(rpc_sebagai(SUPER, "select to_jsonb(sipintas.bm_simpan_isi('2041-2', %s::jsonb))", isi1)[1] == "55000", "server juga menolak perubahan saat terkunci")
        p.click(".bm-bilah >> text=Pengaturan"); dlg(p, "Buka kunci"); toast(p)
        for em, siapa in ((PEJABAT, "pejabat eksekutif"), (DOSEN, "dosen")):
            cek([rpc_sebagai(em, q, *a)[1] for q, a in (("select sipintas.bm_data(null)", ()), ("select sipintas.bm_katalog('S1', '2041-2')", ()), ("select to_jsonb(sipintas.bm_simpan_isi('2041-2', %s::jsonb))", (isi1,)))] == ["42501"] * 3, f"server menolak {siapa} membaca maupun mengubah matriks")

        # ---------------- 8. Simpan gagal → coba lagi, dan penjaga menutup halaman
        p.click("text=Ubah matriks"); p.wait_for_selector(".bm-bar"); p.prog = "S1"; p.click(".bm-lembar >> text=Sem 2 >> nth=0"); p.route("**/rpc/bm_simpan_isi", lambda r: r.abort()); s = sel(p, "Trias Aditya", F2); s.click()
        p.wait_for_selector(".bm-status >> text=Coba lagi", timeout=8000); cek("Belum tersimpan" in p.locator(".bm-status").inner_text() and s.inner_text() == "1", "gagal simpan diberitahukan, isian tidak hilang")
        cek(p.evaluate("() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; }"), "menutup halaman ditahan selama ada isian belum tersimpan")
        p.click(".bm-bilah >> text=Selesai mengubah"); cek("belum tersimpan" in toast(p) and p.locator(".bm-bar").count() == 1, "mode ubah tidak ditutup sebelum tersimpan")
        p.unroute("**/rpc/bm_simpan_isi"); p.click(".bm-status >> text=Coba lagi"); tersimpan(p); cek(db("select count(*) from sipintas.bm_isi i join sipintas.bm_kelas k on k.id = i.kelas_id where k.semester = '2041-2' and i.orang_id = (select id from core.orang where nama = 'Trias Aditya')")[0][0] >= 1, "coba lagi menyimpan isian yang tertunda")
        s.click(); tersimpan(p); p.click(".bm-bar >> text=Selesai")

        # ---------------- 9. Tampilan dosen biasa, pejabat, dosen
        p.goto(BASE + "#/"); ready(p); p.click("#userTrigger"); p.wait_for_timeout(200)
        if p.locator("text=Lihat sebagai dosen biasa").count():
            p.click("text=Lihat sebagai dosen biasa"); ready(p); p.goto(BASE + "#/eksekutif"); ready(p); cek(p.locator("text=Pembagian Beban Mengajar").count() == 0, "tab hilang saat superadmin melihat sebagai dosen biasa")
        q = page_as(br, PEJABAT, "Trias Aditya"); q.add_init_script("sessionStorage.setItem('sipintas.eks', JSON.stringify({ tab: 'mengajar' }));"); q.goto(BASE + "#/eksekutif"); ready(q)
        cek(tab(q) == ["Progres Tugas Akhir", "Beban Dosen"] and q.locator(".bm").count() == 0, "pejabat eksekutif tidak melihat tabnya, termasuk bila state peramban diubah"); q.context.close()
        q = page_as(br, DOSEN, "Dwi Lestari"); q.goto(BASE + "#/eksekutif"); ready(q); cek(q.locator("text=Pembagian Beban Mengajar").count() == 0, "dosen tidak melihat dashboard ini"); q.context.close()

        # ---------------- 10. Ponsel
        m = page_as(br, SUPER, "Calvin Wijaya", 390, 844, ponsel=True); m.sem, m.prog = "2041-2", "S1"; m.add_init_script("sessionStorage.setItem('sipintas.bm', JSON.stringify({ sem: '2041-2' }));"); buka(m); m.wait_for_selector(".bm-tabel"); m.wait_for_timeout(300)
        cek(m.evaluate("document.documentElement.scrollWidth") <= 390 and m.locator(".bm-gulir.bm-lebar").count() == 1, "ponsel: halaman tidak melebar, matriks digulir di dalam kotaknya")
        m.tap("text=Ubah matriks"); m.wait_for_selector(".bm-bar"); s = sel(m, "Trias Aditya", F2); s.scroll_into_view_if_needed(); s.tap(); tersimpan(m); cek(s.inner_text() == "1", "ponsel: ketuk sel mengisi 1"); shot(m, "04_ponsel", False); s.tap(); tersimpan(m); m.context.close()

        # ---------------- 11. Hapus semester
        p = page_as(br, SUPER, "Calvin Wijaya"); p.add_init_script("sessionStorage.setItem('sipintas.bm', JSON.stringify({ sem: '2041-1' }));"); buka(p); p.wait_for_selector(".bm-tabel"); d = p.locator("#dialog")
        for _ in range(2):
            p.click(".bm-bilah >> text=Pengaturan"); dlg(p, "Hapus"); p.wait_for_timeout(200); cek("tidak bisa diurungkan" in d.inner_text().lower(), "hapus matriks meminta konfirmasi"); dlg(p, "Hapus matriks"); toast(p); p.wait_for_selector(".bm-bilah, .bm .empty")
            if db("select count(*) from sipintas.bm_semester where kode = '2041-2'")[0][0]: p.select_option(".bm-bilah select", "2041-2"); p.wait_for_selector(".bm-tabel")
        cek(db("select count(*) from sipintas.bm_semester where kode like '204%%'")[0][0] == 0, "kedua semester uji terhapus")
        cek(not errors, "tidak ada galat konsol")
        print(f"\nLULUS: {len(ok)} pemeriksaan")
    except Exception as e:
        try: shot(p, "GAGAL")
        except Exception: pass
        print("\nGAGAL:", type(e).__name__, str(e)[:1500]); print("galat konsol:", errors[:5]); sys.exit(1)
    finally:
        br.close()
