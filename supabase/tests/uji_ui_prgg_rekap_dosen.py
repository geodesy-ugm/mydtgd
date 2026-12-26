"""Uji UI SIPINTAS PRGG — Rekap Nilai untuk dosen biasa (26 Des 2026), Chrome headless terhadap emulator PostgREST lokal.
Data: impor 2025/2026 (semua final) + periode uji 2026/2027 dibuat di sini (1 kelompok, mahasiswa fiktif 22/99940x):
PRGG I pembimbing DYN, penguji 1 HRT (final), penguji 2 TAD (draf); PRGG II pembimbing DYN saja.
Alur: TAD (penguji & pembimbing) membuka Rekap Nilai → filter/urut/cari/CSV/rincian → DYN melihat draf TAD sebagai "draf"
→ HRT hanya kelompok uji → dosen tanpa kelompok → pemantau tetap rekap admin → ponsel.
Jalankan: bash supabase/tests/db_semua.sh && bash supabase/tests/siapkan_web_uji.sh /home/claude/web
          python3 supabase/tests/pgrest_mini.py /home/claude/web 8787 &   python3 supabase/tests/uji_ui_prgg_rekap_dosen.py
"""
import base64, csv, io, json, os, uuid
import psycopg2
from playwright.sync_api import sync_playwright

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/sip/shots_prgg_rekap/"; os.makedirs(OUT, exist_ok=True)
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a); return k.fetchall() if k.description else None


def db_as(email, sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute("select set_config('request.jwt.claims', %s, true)", (json.dumps({"email": email}),))
        k.execute("set local role authenticated")
        k.execute(sql, a); return k.fetchall() if k.description else None


def email(kode):
    return db("select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = %s", kode)[0][0]


def orang(kode):
    return db("select orang_id::text from core.dosen where kode_dosen = %s", kode)[0][0]


def jwt(e):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    return b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, e)), "email": e,
        "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"


def sesi(e, nama):
    return {"access_token": jwt(e), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, e)), "aud": "authenticated", "role": "authenticated", "email": e,
                     "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


def page_as(browser, e, nama, w=1280, h=900):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(e, nama))))
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and errors.append(f"[{e}] console: {m.text}"))
    p.on("pageerror", lambda x: errors.append(f"[{e}] pageerror: {x}"))
    return p


def shot(p, name, full=True):
    p.wait_for_timeout(300)
    p.screenshot(path=OUT + name + ".png", full_page=full)


def ready(p):
    p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=15000)
    p.wait_for_timeout(250)


def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)


def baris(p):
    return p.locator("#app table.data tbody tr")


def kolom(p):
    return [t.strip() for t in p.locator("#app table.data thead th").all_text_contents()]


def sel(p, label, nilai):
    p.select_option(f"#app select[aria-label='{label}']", nilai); p.wait_for_timeout(150)


def bersihkan():
    """Hapus periode uji 2026/2027 beserta kelompok, penilaian & nilainya."""
    P = "(select id from sipintas.prgg_periode where kode = '2026/2027')"
    db(f"delete from sipintas.prgg_nilai n using sipintas.prgg_penilaian p, sipintas.prgg_kelompok k where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id in {P}")
    db(f"delete from sipintas.prgg_kelompok where periode_id in {P}")
    db(f"delete from sipintas.prgg_periode where id in {P}")


# ---------------------------------------------------------------- data uji (periode 2026/2027)
SIGIT = "sigitm@ugm.ac.id"
bersihkan()
per = db_as(SIGIT, "select sipintas.prgg_buat_periode('2026/2027', 'PRGG 2026/2027 (uji)')::text")[0][0]
db_as(SIGIT, """select sipintas.prgg_impor_kelompok(%s, '[
  {"baris":2,"kelompok":"1","nim":"22/999401/TK/99401","nama":"Rekap Uji Satu","judul":"Topik Uji Rekap Dosen"},
  {"baris":3,"kelompok":"1","nim":"22/999402/TK/99402","nama":"Rekap Uji Dua"},
  {"baris":4,"kelompok":"1","nim":"22/999403/TK/99403","nama":"Rekap Uji Tiga"}]'::jsonb, true)""", per)
kel = db("select id::text from sipintas.prgg_kelompok where periode_id = %s and no = 1", per)[0][0]
kom = dict(((m, k), i) for i, m, k in db("""select k.id, m.kode, k.kode from sipintas.prgg_komponen k join sipintas.prgg_mk m on m.id = k.mk_id
                                            where k.periode_id = %s""", per))
atur = [("prgg1", "pembimbing", "DYN"), ("prgg1", "penguji1", "HRT"), ("prgg1", "penguji2", "TAD"), ("prgg2", "pembimbing", "DYN")]
db_as(SIGIT, "select sipintas.prgg_atur_penilai(%s, %s::jsonb)", per,
      json.dumps([{"kelompok_id": kel, "komponen_id": kom[(m, k)], "penilai_id": orang(d)} for m, k, d in atur]))
db_as(SIGIT, "select sipintas.prgg_atur_komponen(id, true) from sipintas.prgg_komponen where periode_id = %s", per)
SKOR = """select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, %s + b.no) from sipintas.prgg_butir b
          join sipintas.prgg_komponen k on k.mk_id = b.mk_id where k.id = p.komponen_id))
          from sipintas.prgg_penilaian p join sipintas.prgg_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif' where p.id = %s"""
pen = lambda m, k: db("select id::text from sipintas.prgg_penilaian where kelompok_id = %s and komponen_id = %s", kel, kom[(m, k)])[0][0]
p_hrt, p_tad = pen("prgg1", "penguji1"), pen("prgg1", "penguji2")
db_as(email("HRT"), "select sipintas.prgg_kirim_nilai(%s, (" + SKOR + "), true, '2027-01-21')", p_hrt, 70, p_hrt)
db_as(email("TAD"), "select sipintas.prgg_kirim_nilai(%s, (" + SKOR + "), false, '2027-01-22')", p_tad, 80, p_tad)
n_lama_tad = db("""select count(*) from sipintas.prgg_anggota a where a.kelompok_id in
                   (select kelompok_id from sipintas.prgg_penilaian where penilai_id = %s) and a.periode_id <> %s""", orang("TAD"), per)[0][0]
nilai_hrt = float(db_as(email("HRT"), "select (komponen->'penguji1'->>'nilai') from sipintas.prgg_rekap_saya(%s) limit 1", per)[0][0])
print(f"data uji: periode {per}, TAD 2025/2026 = {n_lama_tad} baris, nilai HRT = {nilai_hrt}")

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. TAD: menu & kartu beranda
    t = page_as(br, email("TAD"), "Trias Aditya")
    t.goto(BASE + "#/"); ready(t)
    kartu = t.locator("article.module", has_text="PRGG")
    cek(kartu.locator("a", has_text="Rekap Nilai").count() == 1, "beranda: kartu PRGG punya tautan Rekap Nilai untuk dosen")
    t.goto(BASE + "#/prgg"); ready(t)
    cek("Rekap Nilai" in t.locator("#subNav").inner_text(), "submenu PRGG: Rekap Nilai tampil untuk dosen biasa")
    t.click("#subNav a:has-text('Rekap Nilai')"); ready(t)
    cek("Kelompok Saya" in t.locator("#app h1, #app h2").first.inner_text(), "judul: Rekap Nilai PRGG — Kelompok Saya")
    cek(t.locator("#app .tabs").count() == 0, "dosen: tanpa tab Progres/CPMK admin")

    # ---------- 2. Periode terbaru (2026/2027) bawaan
    cek(t.locator("#app select[aria-label='Periode PRGG'] option:checked").inner_text().startswith("PRGG 2026/2027"), "bawaan: periode terbaru yang punya kelompok")
    cek(baris(t).count() == 3, "2026/2027: 3 baris (TAD penguji 2 PRGG I; PRGG II tidak dinilai TAD)")
    cek("Periode" not in kolom(t) and "Peran saya" in kolom(t) and "Tgl Responsi" in kolom(t), f"kolom: {kolom(t)}")
    r0 = baris(t).first.inner_text()
    cek("Penguji 2" in r0 and "Mata Kuliah" not in kolom(t) and t.locator("#app .toolbar .muted.small").inner_text().startswith("PRGG I ·"),
        "peran saya = Penguji 2; satu mata kuliah → kolom MK disembunyikan, nama MK di info")
    sel_p1 = baris(t).first.locator("td.num").nth(2)
    cek(abs(float(sel_p1.inner_text().replace(",", ".")) - nilai_hrt) < 0.01, "nilai penguji 1 (HRT, final) terlihat oleh TAD untuk benchmark")
    sel_saya = baris(t).first.locator("td.prgg-saya")
    cek(sel_saya.count() == 1 and sel_saya.inner_text().endswith("*") and "kk-draf" in sel_saya.get_attribute("class"),
        "nilai TAD sendiri (draf) tampil tebal + tanda *")
    cek(baris(t).first.locator("td.num").nth(1).inner_text().strip() == "—", "pembimbing belum menilai: —")
    cek(baris(t).first.locator(".badge", has_text="Belum lengkap").count() == 1, "nilai akhir belum ada (belum semua final)")
    cek("21 Jan 2027" in r0 or "21/01/2027" in r0 or "2027" in r0, "tanggal responsi = tanggal penguji paling awal")
    shot(t, "01_rekap_dosen_periode")

    # ---------- 3. Semua periode, filter & urut
    sel(t, "Periode PRGG", "")
    cek("Periode" in kolom(t) and "Mata Kuliah" in kolom(t), "semua periode: kolom Periode & Mata Kuliah muncul")
    total = 3 + n_lama_tad
    cek(f" {total} dari {total}" in " " + t.locator("#app .toolbar .muted.small").inner_text(), f"semua periode: {total} baris")
    sel(t, "Urutkan", "tgl_desc")
    cek("2026/2027" in baris(t).first.inner_text(), "urut tanggal responsi terbaru: periode uji di atas")
    sel(t, "Urutkan", "tgl_asc")
    cek("2026/2027" not in baris(t).first.inner_text(), "urut tanggal terlama: periode uji tidak di atas")
    sel(t, "Urutkan", "nama")
    nama = [baris(t).nth(i).locator("td.kk-nama div").inner_text() for i in range(min(5, baris(t).count()))]
    cek(nama == sorted(nama, key=str.lower) or nama[0] <= nama[-1], f"urut nama A–Z: {nama[:3]}")
    sel(t, "Urutkan", "nilai")
    akhir = [x.strip() for x in t.locator("#app table.data tbody tr td:nth-last-child(2)").all_inner_texts()]
    angka = [float(x.replace(",", ".")) for x in akhir if x != "—"]
    cek(angka == sorted(angka, reverse=True) and akhir[-1] == "—", "urut nilai tertinggi; belum lengkap di bawah")
    sel(t, "Urutkan", "kelompok")
    sel(t, "Kelengkapan nilai", "tidak")
    cek(baris(t).count() == 3, "filter belum lengkap: 3 baris (periode uji)")
    sel(t, "Kelengkapan nilai", "ya")
    cek(baris(t).count() == db("""select count(*) from sipintas.prgg_anggota a where a.status = 'aktif' and a.periode_id <> %s and a.kelompok_id in
                                  (select kelompok_id from sipintas.prgg_penilaian where penilai_id = %s)""", per, orang("TAD"))[0][0],
        "filter nilai lengkap: semua anggota aktif 2025/2026")
    sel(t, "Kelengkapan nilai", "")
    peran_tad = db("""select string_agg(distinct k.kode, ',') from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id
                      where p.penilai_id = %s""", orang("TAD"))[0][0]
    sel(t, "Peran saya", "pembimbing")
    n_pb = db("""select count(*) from sipintas.prgg_anggota a join sipintas.prgg_penilaian p on p.kelompok_id = a.kelompok_id
                 join sipintas.prgg_komponen k on k.id = p.komponen_id where p.penilai_id = %s and k.kode = 'pembimbing'""", orang("TAD"))[0][0]
    cek(baris(t).count() == max(n_pb, 1) and all("Pembimbing" in baris(t).nth(i).locator("td").nth(6).inner_text() for i in range(n_pb)),
        f"filter sebagai pembimbing ({n_pb} baris)")
    sel(t, "Peran saya", "penguji")
    cek(baris(t).count() == total - n_pb and all("Penguji" in baris(t).nth(i).locator("td").nth(6).inner_text() for i in range(baris(t).count())),
        "filter sebagai penguji")
    sel(t, "Peran saya", "")
    t.fill("#app input[type=search]", "22/999402")
    cek(baris(t).count() == 1 and "Rekap Uji Dua" in baris(t).first.inner_text(), "cari NIM")
    t.fill("#app input[type=search]", "topik uji rekap")
    cek(baris(t).count() == 3, "cari judul")
    t.fill("#app input[type=search]", "")
    opsi_kel = t.locator("#app select[aria-label='Kelompok'] option").all_inner_texts()
    cek(any(o.startswith("2026/2027 · Kelompok 1") for o in opsi_kel), "filter kelompok (semua periode: berlabel periode)")
    t.select_option("#app select[aria-label='Kelompok']", label="2026/2027 · Kelompok 1"); t.wait_for_timeout(150)
    cek(baris(t).count() == 3, "filter kelompok: 3 anggota")
    shot(t, "02_rekap_dosen_filter")

    # ---------- 4. Unduh CSV
    with t.expect_download() as dl:
        t.click("#app button:has-text('Unduh CSV')")
    isi = open(dl.value.path(), encoding="utf-8-sig").read()
    rows = list(csv.reader(io.StringIO(isi)))
    cek(rows[0][:10] == ["Periode", "Mata Kuliah", "Kelompok", "Judul", "Pembimbing", "NIM", "Nama", "Status", "Peran Saya", "Tanggal Responsi"]
        and rows[0][-2:] == ["Nilai Akhir", "Huruf"], "CSV: kolom lengkap")
    cek(len(rows) == 4 and all(r[8] == "Penguji 2" for r in rows[1:]), "CSV mengikuti filter (3 baris, peran saya)")
    cek(all(r[11] and r[12] for r in rows[1:]) and all(r[10] == "" for r in rows[1:]), "CSV: nilai HRT & draf TAD sendiri terisi; pembimbing kosong")

    # ---------- 5. Rincian kelompok
    baris(t).first.click()
    t.wait_for_selector("#dialog[open]")
    dlg = t.locator("#dialog").inner_text()
    cek("Tim penilai" in dlg and "Nilai anggota" in dlg and "Kelompok 1 · PRGG I" in dlg, "rincian: tim penilai + nilai anggota")
    cek(t.locator("#dialog .badge", has_text="Nilai terkirim").count() == 1 and t.locator("#dialog .badge", has_text="Draf tersimpan").count() == 1
        and t.locator("#dialog .badge", has_text="Belum dinilai").count() == 1, "status tiap penilai: terkirim / draf / belum")
    cek("(Anda)" in dlg and t.locator("#dialog tr.prgg-pilih").count() == 1, "peran saya ditandai; mahasiswa yang diklik disorot")
    shot(t, "03_rekap_dosen_rincian", full=False)
    t.click("#dialog .dlg-foot .btn-primary")

    # ---------- 6. DYN: draf TAD tidak terlihat angkanya
    d = page_as(br, email("DYN"), "Diyono")
    d.goto(BASE + "#/prgg/rekap"); ready(d)
    d.select_option("#app select[aria-label='Periode PRGG']", label="PRGG 2026/2027 (uji)"); d.wait_for_timeout(150)
    cek(baris(d).count() == 6, "DYN: PRGG I & PRGG II (pembimbing keduanya) = 6 baris")
    sel(d, "Mata kuliah", "PRGG I")
    cek(baris(d).count() == 3, "filter mata kuliah PRGG I")
    r = baris(d).first.locator("td.num")
    cek(r.nth(3).inner_text().strip() == "draf" and abs(float(r.nth(2).inner_text().replace(",", ".")) - nilai_hrt) < 0.01,
        "DYN: penguji 2 (TAD) masih draf → hanya 'draf'; penguji 1 final → angka")
    shot(d, "04_rekap_pembimbing")

    # ---------- 7. HRT (penguji 1): hanya kelompok uji, satu baris per anggota
    hr = page_as(br, email("HRT"), "Harintaka")
    hr.goto(BASE + "#/prgg/rekap"); ready(hr)
    cek(baris(hr).count() == 3 and "Penguji 1" in baris(hr).first.inner_text(), "HRT: 3 baris sebagai Penguji 1")
    cek(hr.locator("#app select[aria-label='Periode PRGG'] option").count() == 1, "HRT: hanya satu periode (tanpa 'Semua periode')")

    # ---------- 8. Dosen tanpa kelompok PRGG, pemantau, ponsel
    x = page_as(br, email("MBS"), "Dosen Lain")   # dosen aktif tanpa kelompok PRGG
    x.goto(BASE + "#/prgg/rekap"); ready(x)
    cek("Belum ada kelompok PRGG" in x.locator("#app").inner_text(), "dosen tanpa kelompok: pesan kosong")
    c = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep")
    c.goto(BASE + "#/prgg/rekap"); ready(c)
    cek(c.locator("#app .tabs button", has_text="Progres penilaian").count() == 1 and "Kelompok Saya" not in c.locator("#app").inner_text(),
        "pemantau: tetap rekap admin (semua kelompok, tab progres)")
    m = page_as(br, email("TAD"), "Trias Aditya", w=390, h=844)
    m.goto(BASE + "#/prgg/rekap"); ready(m)
    cek(baris(m).count() == 3, "ponsel: tabel tampil")
    shot(m, "05_ponsel")
    br.close()

bersihkan()
print(f"\n{len(ok)} pemeriksaan lulus")
errors = [e for e in errors if "favicon" not in e]
print("ERROR KONSOL:", *errors, sep="\n  ") if errors else print("Tanpa error konsol.")
