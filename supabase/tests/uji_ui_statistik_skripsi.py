"""Uji UI Statistik Skripsi (SIPINTAS → Dashboard Eksekutif, khusus superadmin) terhadap emulator PostgREST lokal.
Setiap angka di layar, untuk setiap tahun, dibandingkan dengan hitungan mandiri dari tabel mentah (bukan dari RPC ss_data).
Alur: tab & akses → ringkasan semua tahun (per bulan, tahun ke-4, angkatan × tahun, Lab/KBK) → grafik kumulatif → per dosen →
daftar ujian (cari, saring, urut, CSV) → tetapkan Lab/KBK → jumlah mahasiswa → perlu diperiksa → simpan gagal → tahun baru →
migrasi belum dijalankan → ponsel. Perubahan data dikembalikan di akhir.
Jalankan: supabase/tests/uji_ui_statistik_skripsi.sh (DB uji + emulator). Arsip: _impor_lokal/28 bila ada, kalau tidak data rekaan.
"""
import base64, csv, io, json, os, random, re, subprocess, uuid
from collections import Counter, defaultdict
from datetime import date
import psycopg2
from playwright.sync_api import sync_playwright

AKAR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BASE = "http://localhost:8787/sipintas/"
OUT = os.environ.get("SHOTS", "/home/claude/shots_ss/"); os.makedirs(OUT, exist_ok=True)
SUPER, PEJABAT, DOSEN = "calvin.wijaya@mail.ugm.ac.id", "triasaditya@ugm.ac.id", "dwilestari@ugm.ac.id"
KBK = ["SP", "HID", "GGGF", "FPJ", "GIIG"]
BULAN = "Januari Februari Maret April Mei Juni Juli Agustus September Oktober November Desember".split()
errors, ok = [], []


def db(sql, *a):
    with psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t") as c, c.cursor() as k:
        k.execute(sql, a or None); return k.fetchall() if k.description else None


def rpc_sebagai(email, sql, *a):
    """Jalankan fungsi sebagai pengguna (role authenticated + klaim email); kembalikan kode galat atau None."""
    c = psycopg2.connect("host=/tmp port=54329 user=postgres dbname=t"); k = c.cursor()
    try:
        k.execute("select set_config('request.jwt.claims', %s, true)", [json.dumps({"email": email})]); k.execute("set local role authenticated")
        k.execute(sql, a or None); return None
    except psycopg2.Error as e: return e.pgcode
    finally: c.rollback(); c.close()


def siapkan_db():
    if not db("select 1 from sipintas.ss_arsip limit 1"):
        f = f"{AKAR}/supabase/_impor_lokal/28_impor_statistik_skripsi.sql"
        if os.path.exists(f): subprocess.run(["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-q", "-v", "ON_ERROR_STOP=1", "-f", f], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            r, ds = random.Random(7), [(str(i), k) for i, k in db("select orang_id, kode_dosen from core.dosen where kode_dosen is not null order by 2")]
            for th in range(2022, 2026):
                for no in range(1, 41):
                    b = r.randint(1, 12) if th > 2022 else None; d = r.sample(ds, 3)
                    db("""insert into sipintas.ss_arsip (tahun, no_urut, bulan, tanggal, nama, angkatan, kbk, pembimbing_id, pembimbing_kode, penguji1_id, penguji1_kode, penguji2_id, penguji2_kode, judul)
                          values (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""", th, no, b, date(th, b, r.randint(1, 28)) if b else None, f"Rekaan {'abcdefghij'[th % 10]} {chr(96 + (no - 1) // 26 + 1)}{chr(97 + (no - 1) % 26)}",
                       th - r.choice([4, 4, 4, 5, 6]), r.choice(KBK), *[x for y in d for x in y], f"Judul rekaan {th}-{no}")
            for a, n in ((2018, 90), (2019, 95), (2020, 100), (2021, 105), (2022, 140)): db("insert into sipintas.ss_angkatan (angkatan, jumlah) values (%s, %s) on conflict do nothing", a, n)
            db("insert into sipintas.ss_rekap (tahun, angkatan, jumlah) values (2021, 2017, 64), (2021, 2016, 21) on conflict do nothing")
    db("insert into core.eksekutif (email, jabatan) values (%s, 'Ketua Departemen') on conflict do nothing", PEJABAT)


def lab_kbk(lab):
    t = (lab or "").lower()
    for k, ws in (("HID", ["hidrografi"]), ("SP", ["keteknikan"]), ("GGGF", ["geometri", "fisis"]), ("FPJ", ["fotogrametri", "penginderaan"]), ("GIIG", ["kadaster", "geoinformatika"])):
        if any(w in t for w in ws): return k


def hitung():
    """Baris statistik disusun ulang dari tabel mentah: satu mahasiswa satu baris; SIPINTAS dulu, sisanya arsip."""
    kunci = lambda n: " ".join(re.sub(r"[^a-z ]", "", n.lower()).split())
    kode = {str(i): (k or n) for i, k, n in db("select o.id, d.kode_dosen, o.nama from core.orang o left join core.dosen d on d.orang_id = o.id")}
    lab = {str(i): lab_kbk(l) for i, l in db("select orang_id, lab from core.dosen")}
    kbk = {str(i): k for i, k in db("select tugas_akhir_id, kbk from sipintas.ss_kbk")}
    panel = defaultdict(dict); [panel[str(u)].__setitem__(p, str(o)) for u, p, o in db("select ujian_id, peran, orang_id from sipintas.penguji")]
    pb1 = {str(t): str(o) for t, o in db("select tugas_akhir_id, orang_id from sipintas.pembimbing where urutan = 1")}
    TA, akhir = {}, {}
    for t, n, a, nim in db("select t.id, o.nama, m.angkatan, m.nim from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id join core.orang o on o.id = t.mahasiswa_id where t.jenis = 'skripsi' and t.status <> 'batal'"):
        TA[str(t)] = (n, a or 2000 + int(nim[:2]))
    for t, u, p, tg in db("select tugas_akhir_id, id, percobaan, tanggal from sipintas.ujian where tahap = 'akhir' and status <> 'dibatalkan' and tanggal is not null"):
        if str(t) in TA and (str(t) not in akhir or p > akhir[str(t)][0]): akhir[str(t)] = (p, tg, str(u))
    arsip, out = {}, []
    A = db(f"select id, tahun, bulan, tanggal, nama, angkatan, kbk, {', '.join(f"coalesce({c}_id::text, (select orang_id::text from core.dosen where kode_dosen = {c}_kode), 'x:' || {c}_kode)" for c in ('pembimbing', 'penguji1', 'penguji2'))}, tugas_akhir_id from sipintas.ss_arsip order by tahun, no_urut")
    for r in A:
        t = str(r[10]) if r[10] else next((k for k, (n, a) in TA.items() if kunci(n) == kunci(r[4]) and abs(a - r[5]) <= 1), None)
        if t in akhir: arsip[t] = r; continue
        out.append(dict(id=str(r[0]), s="arsip", th=r[1], bl=r[2], t=r[3], n=r[4], a=r[5], k=r[6], pb=r[7], p1=r[8], p2=r[9], x=None))
    for t, (_, tg, u) in akhir.items():
        r = arsip.get(t); q = panel[u]
        out.append(dict(id=t, s="sipintas", th=tg.year, bl=tg.month, t=tg, n=TA[t][0], a=TA[t][1], k=kbk.get(t) or (r[6] if r else None), pb=q.get("ketua") or pb1.get(t), p1=q.get("penguji1"), p2=q.get("penguji2"), x=r))
    for b in out: b["kk"] = b["k"] or lab.get(b["pb"]); b["kode"] = [kode.get(b[c], (b[c] or "x:")[2:]) for c in ("pb", "p1", "p2")]
    return out


def jwt(email):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
    return b({"alg": "HS256", "typ": "JWT"}) + "." + b({"sub": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "email": email, "role": "authenticated", "aud": "authenticated", "exp": 4102444800, "iat": 1700000000}) + ".c2lnbmF0dXJl"


def sesi(email, nama):
    return {"access_token": jwt(email), "refresh_token": "uji", "expires_in": 3600, "expires_at": 4102444800, "token_type": "bearer",
            "user": {"id": str(uuid.uuid5(uuid.NAMESPACE_DNS, email)), "aud": "authenticated", "role": "authenticated", "email": email, "user_metadata": {"full_name": nama}, "app_metadata": {"provider": "google"}}}


def page_as(browser, email, nama, w=1366, h=900, ponsel=False):
    ctx = browser.new_context(viewport={"width": w, "height": h}, accept_downloads=True, has_touch=ponsel, is_mobile=ponsel)
    ctx.add_init_script("localStorage.setItem('mydtgd.sb.session', %s);" % json.dumps(json.dumps(sesi(email, nama))))
    p = ctx.new_page()
    p.on("console", lambda m: m.type == "error" and "Failed to load resource" not in m.text and errors.append(f"[{email}] console: {m.text}"))
    p.on("pageerror", lambda e: errors.append(f"[{email}] pageerror: {e}"))
    p.on("response", lambda r: r.status == 404 and "/assets/kartu-" not in r.url and "/rpc/ss_data" not in r.url and errors.append(f"[{email}] 404: {r.url}"))
    return p


def shot(p, name, full=True): p.wait_for_timeout(250); p.screenshot(path=OUT + name + ".png", full_page=full)
def ready(p): p.wait_for_function("!document.querySelector('#app .loading-screen')", timeout=20000); p.wait_for_timeout(300)
def cek(kondisi, pesan):
    if not kondisi: raise AssertionError(pesan)
    ok.append(pesan); print("OK ", pesan)
def toast(p):
    p.wait_for_selector(".toast", timeout=8000); t = p.locator(".toast").last.inner_text(); p.evaluate("document.getElementById('toastZone').replaceChildren()"); return t
def buka(p, tunggu=".ss-bilah, .ss .empty, .ss .notice"):
    p.goto(BASE + "#/eksekutif"); ready(p); t = p.locator("#app .tabs button:visible", has_text="Statistik Skripsi")
    if not t.count(): p.locator("#app .tabs button:visible", has_text="Lainnya").click()      # layar sempit
    t.first.click(); p.wait_for_selector(tunggu); p.wait_for_timeout(150)
def tab(p): return [t for t in p.locator("#app .tabs button").all_inner_texts() if not t.startswith("Lainnya")]
def tampilan(p, t): p.click(f".ss-bilah .eks-seg button:has-text('{t}')"); p.wait_for_timeout(120)
def tahun(p, t): p.select_option(".ss-bilah select", str(t)); p.wait_for_timeout(120)
def isi(p, css): return p.locator(css).evaluate("t => [...t.tBodies[0].rows].map((r) => [...r.cells].map((c) => c.textContent.trim()))")
def dlg(p, tombol): p.click(f"#dialog .dlg-foot >> text='{tombol}'")


angka = lambda t: 0 if t in ("", "–") else int(t)
pct = lambda a, b: f"{a / b * 100 + 1e-9:.1f}".replace(".", ",") + "%" if b else ""
kum = lambda n: [sum(n[:i + 1]) for i in range(12)]


def cek_ringkasan(p, B, th, hari):
    """Semua angka tampilan Ringkasan tahun th = hitungan mandiri."""
    N, REK = dict(db("select angkatan, jumlah from sipintas.ss_angkatan")), db("select tahun, angkatan, jumlah from sipintas.ss_rekap")
    S = [b for b in B if not b["t"] or b["t"] <= hari]; Y = lambda t: [b for b in S if b["th"] == t]
    per = lambda xs: [sum(b["bl"] == i for b in xs) for i in range(1, 13)]
    batas = lambda t: hari.month if t == hari.year else 12; ada = sorted({b["th"] for b in S})
    xs, a4 = Y(th), th - 4
    def lalu(t):
        if t - 1 not in ada: return None
        return len([b for b in Y(t - 1) if t < hari.year or (b["t"] and (b["t"].month, b["t"].day) <= (hari.month, hari.day)) or (not b["t"] and b["bl"] and b["bl"] < hari.month)])
    ubin = [x.split("\n") for x in p.locator(".ss .stat").all_inner_texts()]
    assert ubin[0][0] == str(len(xs)), ubin[0]
    n4 = sum(b["a"] == a4 for b in xs); assert ubin[1][0] == (pct(n4, N[a4]) if a4 in N else str(n4)), (ubin[1], n4)
    # per bulan
    dt = [t for t in range(th - 3, th + 1) if Y(t) and sum(b["bl"] is not None for b in Y(t)) >= 0.9 * len(Y(t))]; n = 0
    if th in dt:
        T1, T2 = isi(p, ".ss-bulan >> nth=0"), isi(p, ".ss-bulan >> nth=1")
        for i, t in enumerate(dt):
            m, m4, s = per(Y(t)), per([b for b in Y(t) if b["a"] == t - 4]), batas(t); r, k = T1[1 + i], T1[2 + len(dt) + i]; sel = "" if lalu(t) is None else f"{len(Y(t)) - lalu(t):+d}".replace("-", "−").replace("+0", "0")
            assert r[0] == str(t) and [angka(x) for x in r[1:13]] == [v if j < s else 0 for j, v in enumerate(m)] and r[13:] == [str(len(Y(t))), sel], (t, r, m, sel)
            assert [angka(x) for x in k[1:13]] == [v if j < s else 0 for j, v in enumerate(kum(m))], (t, k)
            r, k, j4 = T2[1 + i], T2[2 + len(dt) + i], N.get(t - 4)
            assert r[0] == f"{t - 4} ({t})" and [angka(x) for x in r[1:13]] == [v if j < s else 0 for j, v in enumerate(m4)] and r[13:] == [str(sum(m4)), str(j4 or ""), pct(sum(m4), j4)], (t, r, m4)
            assert [angka(x) for x in k[1:13]] == [v if j < s else 0 for j, v in enumerate(kum(m4))], (t, k); n += 52
        assert len(T1) == len(T2) == 2 + 2 * len(dt)
    else: assert p.locator(".ss-bulan").count() == 0 and "tidak bertanggal" in p.locator(".ss .notice").inner_text()
    # angkatan × tahun ujian
    ths = list(range(min([r[0] for r in REK] + ada), th + 1)); T = isi(p, ".ss-matriks"); sel = lambda a, t: sum(b["a"] == a for b in Y(t)) + sum(r[2] for r in REK if r[0] == t and r[1] == a)
    angs = sorted({r[1] for r in REK} | {b["a"] for b in S if b["th"] <= th} | {a for a in N if a + 4 <= th}); assert [r[0] for r in T[:-2]] == [str(a) for a in angs], (T, angs)
    sisa = 0
    for r, a in zip(T, angs):
        v = [sel(a, t) for t in ths]; tot = sum(v); j = N.get(a); assert [angka(x) for x in r[1:-4]] == v and r[-4] == str(tot), (a, r, v)
        assert r[-3:] == ([str(j), pct(min(tot, j), j), str(max(0, j - tot) or "–")] if j else ["", "", ""]), (a, r); sisa += max(0, j - tot) if j else 0; n += len(v) + 4
    assert [angka(x) for x in T[-2][1:len(ths) + 1]] == [sum(sel(a, t) for a in angs) for t in ths] and T[-2][-1] == str(sisa or "–") and ubin[2][0] == str(sisa), (T[-2], sisa, ubin[2])
    assert T[-1][1:len(ths) + 1] == [pct(sel(t - 4, t), sum(sel(a, t) for a in angs)) for t in ths], T[-1]
    # Lab/KBK
    tk = [t for t in ada if th - 6 < t <= th]; T = isi(p, ".ss-kbk-tabel"); lain = any(b["kk"] is None for t in tk for b in Y(t)); c = lambda t, ks: sum(b["kk"] in ks for b in Y(t))
    grup = [[k] for k in KBK] + ([[None]] if lain else []) + [KBK + [None], ["SP", "HID", "GGGF"], ["FPJ", "GIIG"]]; assert len(T) == len(grup), T
    for r, ks in zip(T, grup):
        assert [angka(x) for x in r[1:-1]] == [c(t, ks) for t in tk] and r[-1] == ("" if len(ks) > 5 else pct(c(th, ks), len(xs))), (ks, r); n += len(tk) + 1
    return n


siapkan_db()
ASAL = {t: db(f"select * from sipintas.{t} order by 1") for t in ("ss_kbk", "ss_angkatan")}, db("select id, kbk from sipintas.ss_arsip order by 1")
with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path=os.environ.get("CHROME") or None, args=["--no-sandbox"])
    try:
        B = hitung(); hari = db("select (now() at time zone 'Asia/Jakarta')::date")[0][0]; S = [b for b in B if not b["t"] or b["t"] <= hari]; TH = sorted({b["th"] for b in S}); kini = TH[-1]
        # ---------------- 1. Akses
        p = page_as(br, SUPER, "Calvin Wijaya"); buka(p)
        cek(tab(p) == ["Progres Tugas Akhir", "Beban Dosen", "Pembagian Beban Mengajar", "Statistik Skripsi"], "superadmin melihat tab Statistik Skripsi")
        cek(p.locator("text=Pengaturan akses").count() == 0, "panel pengaturan akses dashboard tidak ikut tampil di tab ini")
        for em, nm, siapa in ((PEJABAT, "Trias Aditya", "pejabat eksekutif"), (DOSEN, "Dwi Lestari", "dosen")):
            q = page_as(br, em, nm); q.add_init_script("sessionStorage.setItem('sipintas.eks', JSON.stringify({ tab: 'statistik' }));"); minta = []; q.on("request", lambda r: "/rpc/ss_" in r.url and minta.append(r.url))
            q.goto(BASE + "#/eksekutif"); ready(q); cek(q.locator("text=Statistik Skripsi").count() == 0 and q.locator(".ss").count() == 0 and not minta, f"{siapa} tidak melihat tab ini, juga bila tab tersimpan dipaksa")
            cek([rpc_sebagai(em, x) for x in ("select sipintas.ss_data()", "select sipintas.ss_atur_kbk(gen_random_uuid(), 'SP')", "select sipintas.ss_atur_angkatan('[{\"a\":2022,\"n\":1}]')")] == ["42501"] * 3, f"{siapa}: database juga menolak"); q.context.close()

        # ---------------- 2. Ringkasan, semua tahun
        cek(p.input_value(".ss-bilah select") == str(kini), f"tahun bawaan = tahun terakhir yang sudah ada ujiannya ({kini})")
        n = 0
        for th in TH: tahun(p, th); n += cek_ringkasan(p, B, th, hari)
        cek(n > 300, f"ringkasan {TH[0]}-{TH[-1]}: {n} angka sama dengan hitungan mandiri dari database")
        sk = p.locator(".ss-sumber").inner_text(); jum = Counter(b["s"] for b in S if b["th"] == kini); cek(all(f"{v} dari {'SIPINTAS' if k == 'sipintas' else 'arsip Excel'}" in sk for k, v in jum.items()), f"sumber data disebut: {sk}")
        shot(p, "01_ringkasan")
        dt = [t for t in range(kini - 3, kini + 1) if t in TH and sum(b["bl"] is not None for b in S if b["th"] == t) >= 0.9 * sum(b["th"] == t for b in S)]
        batang = p.locator(".ss .eks-card >> nth=0 >> .eks-svg path").count(); cek(batang == len({(b["th"], b["bl"]) for b in S if b["th"] in dt and b["bl"]}), f"grafik per bulan: {batang} batang untuk {len(dt)} tahun")
        p.locator(".ss .eks-card >> nth=0 >> .eks-hit").nth(5).hover(); tip = p.locator(".eks-tip").inner_text().split("\n"); cek(tip[0] == "Juni" and [int(x) for x in tip[1::2]] == [sum(b["th"] == t and b["bl"] == 6 for b in S) for t in dt], "keterangan grafik saat disorot: Juni, tiap tahun")
        p.click(".ss button:has-text('Kumulatif')"); p.wait_for_timeout(150); g = p.locator(".ss .eks-card >> nth=0 >> .eks-svg")
        cek(g.locator("path").count() == len(dt) and g.locator("text").last.text_content() == str(sum(b["th"] == kini for b in S)), "grafik kumulatif: satu garis per tahun, ujungnya = jumlah ujian"); p.click(".ss button:has-text('Per bulan')"); p.wait_for_timeout(100)
        for i, nm in ((0, f"Ujian skripsi per bulan {kini}.png"), (1, f"Angkatan tahun ke-4 per bulan {kini}.png")):
            with p.expect_download() as d: p.locator(".ss .eks-card").nth(i).locator("text=Unduh PNG").click()
            assert d.value.suggested_filename == nm and os.path.getsize(d.value.path()) > 20000
        cek(True, "unduh PNG grafik")

        # ---------------- 3. Per dosen
        tampilan(p, "Per dosen"); n = 0
        for th in TH:
            tahun(p, th); T = isi(p, ".ss-dosen"); pb, pj = Counter(), Counter()
            for b in S:
                if b["th"] == th: pb[b["kode"][0]] += 1; pj[b["kode"][1]] += 1; pj[b["kode"][2]] += 1
            kd = set(pb) | set(pj); assert len(T) == len(kd) + 2, (th, len(T), len(kd))
            for r in T[:-2]:
                k = next(k for k in kd if r[1] == k or r[1].endswith(" " + k)); assert [angka(x) for x in r[2:]] == [pb[k], pj[k], pb[k] + pj[k]], (th, r); n += 3
            assert T[-2][2:] == [str(sum(pb.values())), str(sum(pj.values())), str(sum(pb.values()) + sum(pj.values()))] and [angka(r[4]) for r in T[:-2]] == sorted((angka(r[4]) for r in T[:-2]), reverse=True)
            assert T[-1][4] == f"{sum((pb + pj).values()) / len(kd) + 1e-9:.1f}".replace(".", ","), (T[-1], len(kd))
        cek(n > 100, f"per dosen: {n} angka semua tahun sama dengan hitungan mandiri, urut terbanyak"); shot(p, "02_per_dosen")
        p.select_option(".ss .eks-card select", "nama"); nm = [r[1] for r in isi(p, ".ss-dosen")[:-2]]; cek(nm == sorted(nm, key=str.lower), "urut menurut nama"); p.select_option(".ss .eks-card select", "banyak")
        r0 = isi(p, ".ss-dosen")[0]; p.click(".ss-dosen tbody tr >> nth=0"); p.wait_for_selector("#dialog[open]"); T = p.locator("#dialog table").nth(1).locator("tbody tr"); peran = Counter(T.locator("td:first-child").all_inner_texts())
        cek(peran["Pembimbing"] == angka(r0[2]) and peran["Penguji"] == angka(r0[3]) and p.locator("#dialog table >> nth=0 >> tr:last-child td:last-child").inner_text() == r0[4], "klik dosen: rincian mahasiswa & rekap per tahun sesuai"); shot(p, "03_rincian_dosen", False); dlg(p, "Tutup")

        # ---------------- 4. Daftar ujian
        tampilan(p, "Daftar ujian"); Y = [b for b in B if b["th"] == kini]; rows = lambda: p.locator(".ss-daftar tbody tr"); nama = lambda: p.locator(".ss-daftar .ss-mhs b").all_inner_texts()
        cek(rows().count() == len(Y) and set(nama()) == {b["n"] for b in Y}, f"daftar {kini}: {len(Y)} mahasiswa"); shot(p, "04_daftar", False)
        x = Y[len(Y) // 2]; p.fill(".ss-saring input", x["n"].upper()[:12]); cek(x["n"] in nama() and rows().count() < len(Y), "cari nama"); kd = Counter(k for b in Y for k in b["kode"]).most_common(1)[0][0]
        p.fill(".ss-saring input", kd); cek({b["n"] for b in Y if kd in b["kode"]} <= set(nama()) and rows().count() < len(Y), f"cari dosen {kd}"); p.fill(".ss-saring input", "")
        p.select_option(".ss-saring select >> nth=0", "FPJ"); cek(rows().count() == sum(b["kk"] == "FPJ" for b in Y), "saring Lab/KBK"); p.select_option(".ss-saring select >> nth=0", "")
        p.select_option(".ss-saring select >> nth=1", str(kini - 4)); cek(rows().count() == sum(b["a"] == kini - 4 for b in Y), "saring angkatan"); p.select_option(".ss-saring select >> nth=1", "")
        awal = nama(); p.select_option(".ss-saring select >> nth=2", "baru"); cek(nama() == awal[::-1], "urut tanggal terbaru = kebalikan terlama"); p.select_option(".ss-saring select >> nth=2", "lama")
        with p.expect_download() as d: p.click(".ss .eks-card button:has-text('CSV')")
        C = list(csv.DictReader(io.StringIO(open(d.value.path(), encoding="utf-8-sig").read()))); M = {b["n"]: b for b in Y}
        cek(len(C) == len(Y) and all((r["Angkatan"], r["Lab/KBK"], r["Pembimbing"], r["Penguji 1"], r["Penguji 2"]) == (str(M[r["Nama"]]["a"]), M[r["Nama"]]["kk"] or "", *M[r["Nama"]]["kode"]) for r in C), "CSV: angkatan, Lab/KBK, pembimbing, penguji setiap mahasiswa benar")
        q = page_as(br, SUPER, "Calvin Wijaya"); buka(q); tahun(q, TH[0]); tampilan(q, "Daftar ujian"); cek(q.locator(".ss-daftar tbody tr").count() == sum(b["th"] == TH[0] for b in B), f"daftar {TH[0]} dari arsip Excel"); q.context.close()

        # ---------------- 5. Menetapkan Lab/KBK
        def atur(b, ke): p.locator(".ss-daftar tr", has=p.locator(f"b:text-is({json.dumps(b['n'])})")).locator("select").select_option(ke)
        b = sorted((b for b in Y if b["s"] == "sipintas"), key=lambda b: not b["k"])[0]; ke = next(k for k in KBK if k != b["kk"]); atur(b, ke); t = toast(p)
        cek(ke in t and db("select kbk from sipintas.ss_kbk where tugas_akhir_id = %s", b["id"]) == [(ke,)] and db("select judul_akhir, updated_at from sipintas.tugas_akhir where id = %s", b["id"]) is not None, "Lab/KBK skripsi SIPINTAS tersimpan di tabelnya sendiri")
        tampilan(p, "Ringkasan"); cek(cek_ringkasan(p, hitung(), kini, hari) > 0, "tabel Lab/KBK langsung ikut berubah"); tampilan(p, "Daftar ujian")
        a = next((b for b in Y if b["s"] == "arsip"), None)
        if a: ke = next(k for k in KBK if k != a["kk"]); atur(a, ke); toast(p); cek(db("select kbk from sipintas.ss_arsip where id = %s", a["id"]) == [(ke,)], "Lab/KBK baris arsip tersimpan")
        p.route("**/rpc/ss_atur_kbk", lambda r: r.abort()); s0 = p.locator(".ss-daftar tr", has=p.locator(f"b:text-is({json.dumps(b['n'])})")).locator("select"); sebelum = s0.input_value(); s0.select_option(next(k for k in KBK if k != sebelum))
        cek("belum tersimpan" in toast(p) and s0.input_value() == sebelum and s0.is_enabled(), "sambungan putus: ada pesan, pilihan kembali ke semula"); p.unroute("**/rpc/ss_atur_kbk")

        # ---------------- 6. Jumlah mahasiswa per angkatan
        tampilan(p, "Ringkasan"); J = dict(db("select angkatan, jumlah from sipintas.ss_angkatan")); a4 = kini - 4; baru = a4 + 1
        p.click(".ss button:has-text('Jumlah mahasiswa')"); p.wait_for_selector(".ss-form"); f = lambda a: p.locator(f"#dialog [aria-label='Jumlah mahasiswa {a}']")
        cek({a: f(a).input_value() for a in J} == {a: str(v) for a, v in J.items()} and f(baru).input_value() == "", f"dialog berisi angka tersimpan, angkatan {baru} bisa ditambahkan"); shot(p, "05_jumlah_mahasiswa", False)
        f(a4).fill("banyak"); dlg(p, "Simpan"); cek("harus berupa angka" in toast(p) and p.locator("#dialog[open]").count() == 1, "isian bukan angka ditolak sebelum dikirim")
        f(a4).fill("150"); f(baru).fill("99"); dlg(p, "Simpan"); toast(p); cek(dict(db("select angkatan, jumlah from sipintas.ss_angkatan")) == {**J, a4: 150, baru: 99}, "dua angkatan tersimpan sekaligus")
        cek(cek_ringkasan(p, hitung(), kini, hari) > 0, "persen dan sisa dihitung ulang memakai jumlah baru")
        p.click(".ss button:has-text('Jumlah mahasiswa')"); f(a4).fill("1"); f(baru).fill(""); dlg(p, "Simpan"); toast(p); cek(dict(db("select angkatan, jumlah from sipintas.ss_angkatan")) == {**J, a4: 1}, "dikosongkan = dihapus")
        cek("lebih banyak dari jumlah mahasiswanya" in p.locator(".ss-periksa").text_content(), "jumlah mahasiswa yang terlalu kecil masuk daftar Perlu diperiksa")

        # ---------------- 7. Perlu diperiksa
        p.click(".ss-periksa summary"); G = {re.sub(r" \(\d+\)$", "", h.split("\n")[0]): n for h, n in p.locator(".ss-periksa-grup").evaluate_all("xs => xs.map((x) => [x.querySelector('h4').textContent, x.querySelectorAll('li').length])")}
        Y = [b for b in hitung() if b["th"] == kini and (not b["t"] or b["t"] <= hari)]; X = [b for b in Y if b["x"]]; orang = lambda v: v or ""
        harap = {"Lab/KBK belum diisi, memakai perkiraan dari lab pembimbing": sum(not b["k"] for b in Y), "Belum punya tanggal seminar akhir di SIPINTAS, masih dibaca dari Excel": sum(b["s"] == "arsip" for b in Y) if any(b["s"] == "sipintas" for b in Y) else 0,
                 "Bulan ujian berbeda dengan Excel; yang dihitung tanggal SIPINTAS": sum(b["x"][1] != b["th"] or (b["x"][2] or b["bl"]) != b["bl"] for b in X),
                 "Pembimbing atau penguji berbeda dengan Excel; yang dihitung data SIPINTAS": sum(b["x"][7] != b["pb"] or {b["x"][8], b["x"][9]} != {b["p1"], b["p2"]} for b in X), "Angkatan berbeda dengan Excel; yang dihitung angkatan menurut NIM": sum(b["x"][5] != b["a"] for b in X)}
        cek({k: G.get(k, 0) for k in harap} == harap, f"daftar Perlu diperiksa sesuai: {list(harap.values())}"); shot(p, "06_perlu_diperiksa")
        if harap["Lab/KBK belum diisi, memakai perkiraan dari lab pembimbing"]:
            p.click(".ss-periksa button:has-text('Tetapkan di Daftar ujian')"); p.wait_for_timeout(150); cek(p.locator(".ss-daftar tbody tr").count() == harap["Lab/KBK belum diisi, memakai perkiraan dari lab pembimbing"] and p.locator(".ss-daftar .ss-kira").count() == p.locator(".ss-daftar tbody tr").count(), "pintasan membuka daftar yang Lab/KBK-nya masih perkiraan")

        # ---------------- 8. Mode dosen biasa, muat ulang, tahun baru, migrasi belum ada
        p.context.close(); p = page_as(br, SUPER, "Calvin Wijaya"); buka(p); p.locator("#btnModeDosen").evaluate("b => b.click()"); ready(p); p.goto(BASE + "#/eksekutif"); ready(p)
        cek(p.locator("#modeBanner").is_visible() and p.locator("text=Statistik Skripsi").count() == 0 and p.locator(".ss").count() == 0, "tab hilang saat superadmin melihat sebagai dosen biasa"); p.context.close()
        def palsu(p, ubah):
            def f(route):
                r = route.fetch(); d = r.json(); ubah(d); route.fulfill(response=r, json=d)
            p.route("**/rpc/ss_data", f)
        db("delete from sipintas.ss_angkatan where angkatan = %s", kini - 3); esok = date(kini + 1, 2, 15); p = page_as(br, SUPER, "Calvin Wijaya")
        def tahun_baru(d):
            d["hari_ini"] = esok.isoformat(); d["baris"] = [x for x in d["baris"] if x["th"] <= kini]; c = json.loads(json.dumps(next(x for x in d["baris"] if x["th"] == kini and x.get("t"))))
            for i, t in enumerate((f"{kini + 1}-01-07", f"{kini + 1}-02-10", f"{kini + 1}-03-01")): d["baris"].append({**c, "id": str(uuid.uuid4()), "n": f"Uji {'abc'[i]}", "t": t, "th": kini + 1, "bl": int(t[5:7]), "a": kini - 4})
        palsu(p, tahun_baru); buka(p); c = [x for x in p.locator(".ss .stat").all_inner_texts()]; T = isi(p, ".ss-bulan >> nth=0")
        cek(p.input_value(".ss-bilah select") == str(kini + 1) and c[0].startswith("2\n") and "pada tanggal yang sama" in c[0], f"Februari {kini + 1}: pindah ke tahun berjalan, dibandingkan pada tanggal yang sama")
        cek([r for r in T if r[0] == str(kini + 1)][0][1:13] == ["1", "1"] + [""] * 10 and "1 terjadwal" in p.locator(".ss-sumber").inner_text(), "bulan yang belum tiba kosong; ujian terjadwal disebut tetapi tidak dihitung")
        cek(p.locator(".ss .eks-card >> nth=1 >> .eks-svg text").first.text_content() == "0" and "%" not in p.locator(".ss .eks-card >> nth=1 >> .eks-legend").inner_text(), "satu angkatan belum punya jumlah mahasiswa: grafik memakai jumlah, bukan persen"); shot(p, "07_tahun_baru"); p.context.close()
        p = page_as(br, SUPER, "Calvin Wijaya"); p.route("**/rpc/ss_data", lambda r: r.fulfill(status=404, json={"code": "PGRST202", "message": "Could not find the function sipintas.ss_data"})); buka(p)
        cek("20261230000400_statistik_skripsi.sql" in p.locator(".ss .notice").inner_text(), "migrasi belum dijalankan: ada petunjuk yang jelas"); p.click(".tabs button:has-text('Beban Dosen')"); p.wait_for_timeout(200); cek(p.locator(".eks-chart svg").count() > 0, "tab lain tetap jalan"); p.context.close()
        p = page_as(br, SUPER, "Calvin Wijaya"); palsu(p, lambda d: d.update(baris=[], rekap=[], angkatan=[])); buka(p); cek("Belum ada ujian skripsi" in p.locator(".ss").inner_text(), "tanpa data sama sekali: pesan kosong, tidak galat"); p.context.close()
        p = page_as(br, SUPER, "Calvin Wijaya"); palsu(p, lambda d: d.update(angkatan=[])); buka(p); t = p.locator(".ss .stat").nth(2).inner_text()
        cek(t.startswith("–") and "belum diisi" in t and f"{kini - 4} belum diisi" in p.locator(".ss-matriks").locator("xpath=../following-sibling::p").inner_text(), "jumlah mahasiswa belum diisi: tidak mengaku semua sudah ujian"); p.context.close()
        p = page_as(br, SUPER, "Calvin Wijaya"); palsu(p, lambda d: d["baris"].append({**{k: v for k, v in d["baris"][-1].items() if k != "x"}, "id": str(uuid.uuid4()), "n": "Uji jadwal", "t": f"{kini + 1}-06-01", "th": kini + 1, "bl": 6}))
        buka(p); cek(p.input_value(".ss-bilah select") == str(kini), "tahun yang baru berisi jadwal tidak menjadi bawaan"); tahun(p, kini + 1); cek("Belum ada ujian skripsi pada" in p.locator(".ss .empty").inner_text(), "tahun yang baru berisi jadwal: ada penjelasan")
        p.click("text=Lihat daftar ujian"); cek(p.locator(".ss-daftar .badge", has_text="terjadwal").count() >= 1, "ujian terjadwal terlihat di daftar"); p.context.close()

        # ---------------- 9. Ponsel
        m = page_as(br, SUPER, "Calvin Wijaya", 390, 844, ponsel=True); buka(m); lebar = []
        for t in ("Ringkasan", "Per dosen", "Daftar ujian"): tampilan(m, t); lebar.append(m.evaluate("document.documentElement.scrollWidth"))
        cek(max(lebar) <= 390, "ponsel: halaman tidak melebar di ketiga tampilan"); tampilan(m, "Ringkasan"); shot(m, "08_ponsel"); m.context.close()
    finally:
        db("delete from sipintas.ss_kbk"); db("delete from sipintas.ss_angkatan")                # kembalikan data seperti semula
        for t, xs in ASAL[0].items():
            for x in xs: db(f"insert into sipintas.{t} values ({','.join(['%s'] * len(x))})", *x)
        for i, k in ASAL[1]: db("update sipintas.ss_arsip set kbk = %s where id = %s and kbk is distinct from %s", k, i, k)
        br.close()
if errors: print("\n".join(["GALAT KONSOL:"] + errors)); raise SystemExit(1)
print(f"\nLULUS: {len(ok)} pemeriksaan, tanpa galat konsol. Tangkapan layar: {OUT}")
