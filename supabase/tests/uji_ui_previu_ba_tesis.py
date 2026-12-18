"""Uji UI 3 Des — TESIS: Previu Nilai Proposal Tesis & Previu Nilai Naskah Publikasi Tesis (satu tahap),
Previu Nilai Tesis di seminar tesis tetap tiga tahap, dan BA tesis: tombol "Muat ulang nilai", catatan
tersimpan otomatis, empat kotak catatan selebar kartu (BA dipakai bersama skripsi).
Prasyarat: DB uji (migrasi s.d. 20261202000200), emulator :8787.
Data: bagian persiapan 19_uji_tutup_otomatis_tesis.sql (Ketua TAD, Anggota HST, Pembimbing RAN; tanpa nilai)."""
import os, subprocess
_dir = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(_dir, "uji_ui.py")).read().split("with sync_playwright() as pw:")[0])
PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t"]
sql = lambda s: subprocess.run(PSQL + ["-Atqc", s], check=True, capture_output=True, text=True).stdout.strip()
gagal = []
def cek(k, m):
    print(("OK   " if k else "GAGAL ") + m)
    if not k: gagal.append(m)

siap = open(os.path.join(_dir, "19_uji_tutup_otomatis_tesis.sql")).read().split("-- ---------- kirim nilai final")[0]
open("/tmp/siap_previu_tesis.sql", "w").write(siap)
r = subprocess.run(PSQL + ["-v", "ON_ERROR_STOP=1", "-q", "-f", "/tmp/siap_previu_tesis.sql"], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
email = lambda k: sql(f"select o.email from core.dosen d join core.orang o on o.id=d.orang_id where d.kode_dosen='{k}'")
PROP, SEM = "d0000000-0000-0000-0000-000000000001", "e0000000-0000-0000-0000-000000000001"
PUB = sql(f"select id from sipintas.ujian where tugas_akhir_id='c0000000-0000-0000-0000-000000000001' and tahap='publikasi'")
CATATAN = ["Usulan judul baru (kosongkan bila tidak ada)", "Catatan metode penelitian", "Catatan teknik penulisan", "Saran-saran lain"]

def isi(p, n, v):
    for i in range(1, n + 1): p.fill(f"#skor-{i}", str(v))

def kirim(p):
    p.click("button:has-text('Kirim & kunci nilai')"); p.click("dialog >> text=Ya, kirim nilai"); p.wait_for_url(BASE + "#/tesis", timeout=10000)

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    # Anggota (HST) mengirim nilai proposal
    a = page_as(br, email("HST"), "Heri Sutanta"); a.goto(BASE + f"#/tesis/nilai/{PROP}"); wait_ready(a)
    cek(a.locator("h2:has-text('Previu Nilai Proposal Tesis')").count() == 1, "form Seminar Proposal tesis: kartu Previu Nilai Proposal Tesis")
    isi(a, 10, 80); kirim(a)

    # Pembimbing (RAN) membuka form proposal: previu memuat nilai Anggota (final) + isiannya sendiri
    pb = page_as(br, email("RAN"), "Ruli Andaru"); pb.goto(BASE + f"#/tesis/nilai/{PROP}"); wait_ready(pb)
    isi(pb, 10, 84)
    pb.click("button:has-text('Lihat previu nilai')"); pb.wait_for_selector(".previu-tabel")
    head = pb.inner_text(".previu-tabel thead").replace("\n", " | ").replace("\t", " | ")
    body = pb.inner_text(".previu-tabel tbody").replace("\n", " ").replace("\t", " | ")
    ket = pb.inner_text(".previu-isi p")
    print("   head:", head); print("   body:", body)
    cek("Seminar Proposal" in head and "Ketua" in head and "Anggota" in head and "Pembimbing" in head and "Nilai Proposal Tesis" in head
        and "Seminar Tesis" not in head and "NA" not in [x.strip() for x in head.split("|")], "previu proposal: Ketua/Anggota/Pembimbing + Nilai Proposal Tesis + Huruf, tanpa kolom NA")
    cek("80.00" in body and "final" in body and "84.00" in body and "isian Anda" in body and "belum" in body, "previu proposal: Anggota final 80, isian Pembimbing 84, Ketua belum")
    cek(pb.locator("button:has-text('Muat ulang')").count() >= 1, "tombol Muat ulang")
    cek("0,25 × Ketua + 0,25 × Anggota + 0,50 × Pembimbing" in ket and "A ≥ 85" in ket and "Seminar Proposal ×2, Naskah Publikasi ×1, Seminar Tesis ×5" in ket,
        "catatan previu: rumus tesis, skala tesis, bobot nilai akhir 2/1/5")
    pb.locator(".previu").scroll_into_view_if_needed(); shot(pb, "pt01_previu_proposal_tesis")
    pb.fill("#skor-1", "90"); pb.wait_for_timeout(200)
    cek(pb.inner_text(".previu-tabel tbody").replace("\n", " ") != body, "previu ikut berubah saat Pembimbing mengubah skor")
    pb.fill("#skor-1", "84"); pb.wait_for_timeout(300)

    # Naskah publikasi: previu satu tahap; seminar tesis: Previu Nilai Tesis (tiga tahap) tetap
    pb.goto(BASE + f"#/tesis/nilai/{PUB}"); wait_ready(pb)
    try: pb.wait_for_selector("h2:has-text('Previu Nilai Naskah Publikasi Tesis')", timeout=8000); ada_pub = True
    except Exception: ada_pub = False
    cek(ada_pub and pb.locator("h2:has-text('Previu Nilai Proposal Tesis')").count() == 0, "form Naskah Publikasi: kartu Previu Nilai Naskah Publikasi Tesis")
    pb.click("button:has-text('Lihat previu nilai')"); pb.wait_for_selector(".previu-tabel")
    hp = pb.inner_text(".previu-tabel thead")
    cek("Naskah Publikasi" in hp and "Nilai Naskah Publikasi Tesis" in hp and "Seminar Proposal" not in hp, "previu publikasi hanya kolom Naskah Publikasi")
    pb.locator(".previu").scroll_into_view_if_needed(); shot(pb, "pt02_previu_publikasi_tesis")
    s = page_as(br, email("RAN"), "Ruli Andaru"); s.goto(BASE + f"#/tesis/nilai/{SEM}"); wait_ready(s)
    cek(s.locator("h2", has_text="Previu Nilai Tesis").count() == 1, "form Seminar Tesis: tetap Previu Nilai Tesis")
    s.click("button:has-text('Lihat previu nilai')"); s.wait_for_selector(".previu-tabel")
    hs = s.inner_text(".previu-tabel thead")
    cek(hs.find("Seminar Proposal") < hs.find("Naskah Publikasi") < hs.find("Seminar Tesis") and "Nilai Akhir Tesis" in hs, "previu seminar tesis: 3 tahap + Nilai Akhir Tesis (tidak berubah)")
    s.context.close()

    # BA proposal tesis: Ketua (TAD) membuka sebelum Pembimbing mengirim
    k = page_as(br, email("TAD"), "Trias Aditya"); k.goto(BASE + f"#/tesis/ba/{PROP}"); wait_ready(k)
    sebelum = k.inner_text("table.data tbody").replace("\t", " | ")
    cek(k.locator("button:has-text('Muat ulang nilai')").count() == 1, "BA tesis: tombol ↻ Muat ulang nilai di kotak Nilai penguji")
    k.fill("textarea[placeholder='Catatan metode penelitian']", "Perjelas metode validasi.")
    k.fill("textarea[placeholder='Saran-saran lain']", "Tambahkan peta lokasi studi.")
    k.wait_for_function("[...document.querySelectorAll('.card-head span')].some(s => s.textContent.includes('Catatan tersimpan otomatis'))", timeout=8000)
    lebar = [k.locator(f"textarea[placeholder='{ph}']").bounding_box()["width"] for ph in CATATAN]
    xs = [k.locator(f"textarea[placeholder='{ph}']").bounding_box()["x"] for ph in CATATAN]
    cek(max(lebar) - min(lebar) < 2 and max(xs) - min(xs) < 2, f"BA tesis: 4 kotak catatan sama lebar, 1 kolom ({[round(x) for x in lebar]})")
    pb.goto(BASE + f"#/tesis/nilai/{PROP}"); wait_ready(pb); kirim(pb)       # Pembimbing mengirim nilai proposal
    k.fill("textarea[placeholder='Catatan teknik penulisan']", "Rapikan daftar pustaka.")
    k.click("button:has-text('Muat ulang nilai')"); print("   toast:", toast_text(k))
    sesudah = k.inner_text("table.data tbody").replace("\t", " | ")
    print("   BA sesudah:", sesudah.replace("\n", " / "))
    cek(sesudah != sebelum and "84" in sesudah, "Muat ulang nilai: nilai Pembimbing tampil tanpa memuat ulang halaman")
    cek(k.input_value("textarea[placeholder='Catatan teknik penulisan']") == "Rapikan daftar pustaka.", "isian catatan tidak hilang saat memuat ulang nilai")
    k.wait_for_timeout(2600); shot(k, "pt03_ba_proposal_tesis")
    k.reload(); wait_ready(k)
    vals = [k.input_value(f"textarea[placeholder='{ph}']") for ph in CATATAN[1:]]
    cek(vals == ["Perjelas metode validasi.", "Rapikan daftar pustaka.", "Tambahkan peta lokasi studi."], "catatan BA tesis tetap ada setelah halaman dimuat ulang")
    # BA seminar tesis: tombol & tata letak sama
    k.goto(BASE + f"#/tesis/ba/{SEM}"); wait_ready(k)
    lebar = [k.locator(f"textarea[placeholder='{ph}']").bounding_box()["width"] for ph in CATATAN]
    cek(k.locator("button:has-text('Muat ulang nilai')").count() == 1 and max(lebar) - min(lebar) < 2, "BA seminar tesis: Muat ulang nilai + 4 catatan selebar kartu")
    br.close()

subprocess.run(PSQL + ["-q", "-c", "delete from sipintas.tugas_akhir where id::text like 'c0000000%'; delete from core.mahasiswa where nim like '25/59920_/PTK/1792_'; delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id'"])
errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal} {errs[:3]}")
