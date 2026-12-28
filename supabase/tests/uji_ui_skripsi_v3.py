"""Uji UI pembaruan 20 Nov: kartu modul (sejajar, klik, foto), previu nilai skripsi, rekap dosen,
antrean rute (tidak memantul ke rekap), dan sidang ulang. Jalankan setelah DB uji dibangun + emulator aktif."""
import os
# pakai helper dari uji_ui.py (bagian sebelum skenario) tanpa menjalankan skenarionya
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui.py")).read()
exec(_src.split("with sync_playwright() as pw:")[0])

import subprocess
PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-Atqc"]
# seminar akhir 22/498755/TK/54719: Ruli = ketua (pembimbing), Harintaka P1, Caris P2 (UUID berubah tiap build → cari lewat NIM)
UJIAN_AKHIR = subprocess.run(PSQL + ["""select u.id from sipintas.ujian u join sipintas.tugas_akhir t on t.id=u.tugas_akhir_id
  join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='22/498755/TK/54719' and u.tahap='akhir' order by u.percobaan desc limit 1"""],
  check=True, capture_output=True, text=True).stdout.strip()
NIM_REVISI = "20/460255/TK/50844"
# siapkan: nilai ketua (Ruli) & penguji2 pada ujian ini dibuka kembali → ketua mengisi, penguji2 jadi draf
subprocess.run(PSQL + [
  f"update sipintas.penilaian set dikunci=false, dikirim_at=null where ujian_id='{UJIAN_AKHIR}' and peran in ('ketua','penguji2')"], check=True)
gagal = []
def cek(kond, pesan):
    print(("OK   " if kond else "GAGAL ") + pesan)
    if not kond: gagal.append(pesan)

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # 1–3) Beranda: kartu sejajar, foto, klik kartu
    p = page_as(br, "ruliandaru@ugm.ac.id", "Ruli Andaru")
    p.goto(BASE + "#/"); wait_ready(p); p.wait_for_timeout(800)
    tops = p.eval_on_selector_all(".modules > .module", "els => els.map(e => Math.round(e.getBoundingClientRect().top))")
    cek(len(set(tops[:2])) == 1, f"kartu baris pertama sejajar {tops[:3]}")
    cek(p.locator(".module.has-foto").count() >= 1, "foto latar terpasang pada kartu skripsi")
    shot(p, "v3_01_beranda")
    box = p.locator(".modules > .module").first.bounding_box()
    p.mouse.click(box["x"] + box["width"] - 30, box["y"] + 90)   # area kosong kartu
    p.wait_for_timeout(500); wait_ready(p)
    cek(p.url.endswith("#/skripsi"), "klik area kartu → Penilaian Saya: " + p.url)

    # 5) Rekap untuk dosen biasa
    p.goto(BASE + "#/skripsi/rekap"); wait_ready(p)
    head = p.inner_text("table thead")
    cek("peran saya" in head.lower(), "rekap dosen punya kolom Peran saya")
    cek("Mahasiswa Saya" in p.inner_text("h1"), "judul rekap dosen")
    n = p.locator("table tbody tr").count()
    print("   baris rekap dosen:", n, "|", p.inner_text(".pager").split("\n")[0] if p.locator(".pager").count() else "")
    p.locator("table tbody tr").first.click(); p.wait_for_timeout(1200)
    dlg = p.inner_text("#dialog") if p.locator("#dialog[open]").count() else p.inner_text("#app")
    cek("Buka di admin" not in dlg and "SIPORTO" not in dlg, "detail rekap dosen tanpa tombol admin/SIPORTO")
    shot(p, "v3_02_rekap_dosen")
    p.keyboard.press("Escape")

    # 4) Previu nilai seminar akhir (Ruli = ketua)
    p.goto(BASE + f"#/skripsi/nilai/{UJIAN_AKHIR}"); wait_ready(p)
    cek(p.locator("text=Previu Nilai Skripsi").count() == 1, "panel previu tampil")
    inputs = p.locator(".rubric-row input")
    for i in range(inputs.count()): inputs.nth(i).fill("85")
    p.click("button:has-text('Lihat previu nilai')"); p.wait_for_selector(".previu-tabel")
    t = p.inner_text(".previu-tabel")
    print("   previu:", t.replace("\n", " | ")[:300])
    cek("isian Anda" in t and "85.00" in t, "isian sendiri ikut dihitung")
    inputs.nth(0).fill("60"); p.wait_for_timeout(200)
    t2 = p.inner_text(".previu-tabel")
    cek(t2 != t, "previu ikut berubah saat skor diubah")
    shot(p, "v3_03_previu")

    # 6) Antrean rute: superadmin klik Rekap lalu cepat Penilaian Saya → tetap di Penilaian Saya
    s = page_as(br, "calvin.wijaya@mail.ugm.ac.id", "Calvin Wijaya")
    s.goto(BASE + "#/skripsi"); wait_ready(s)
    s.evaluate("location.hash = '#/skripsi/rekap'"); s.wait_for_timeout(30)
    s.evaluate("location.hash = '#/skripsi'"); s.wait_for_timeout(2500); wait_ready(s)
    h1 = s.inner_text("h1")
    cek(s.url.endswith("#/skripsi") and "Rekap" not in h1, f"tidak memantul ke rekap (h1: {h1})")
    act = s.inner_text(".subnav a.active") if s.locator(".subnav a.active").count() else ""
    cek(act == "Penilaian Saya", "menu aktif: " + act)

    # 7) Sidang ulang karena revisi tidak selesai (admin skripsi)
    a = page_as(br, "helmy@ugm.ac.id", "Helmy Noor Ardian")
    a.goto(BASE + "#/skripsi/admin"); wait_ready(a)
    a.fill("input[type=search]", NIM_REVISI); a.wait_for_timeout(600)
    cek(a.locator("text=Revisi > 1 bulan").count() >= 1, "lencana Revisi > 1 bulan")
    a.locator("table tbody tr").first.click()
    a.wait_for_selector("h1:not(:has-text('Kelola Data Skripsi'))"); wait_ready(a)   # halaman lama tetap tampil sampai data siap
    a.click("button:has-text('Seminar Akhir')") if a.locator("button.tab:has-text('Seminar Akhir')").count() else None
    btn = a.locator("button:has-text('Sidang ulang (revisi tidak selesai)')")
    cek(btn.count() == 1, "tombol sidang ulang tersedia")
    if btn.count():
        btn.click(); a.wait_for_selector("#dialog[open]")
        a.click("#dialog .btn-primary"); a.wait_for_timeout(300)
        cek(a.locator("#dialog[open]").count() == 1, "alasan wajib diisi")
        a.fill("#dialog textarea", "Revisi tidak selesai dalam 1 bulan")
        a.click("#dialog .btn-primary")
        print("   toast:", toast_text(a)); wait_ready(a); a.wait_for_timeout(800)
        body = a.inner_text("#app")
        cek("percobaan ke-2" in body.lower() or "Percobaan 2" in body or "ke-2" in body, "percobaan ke-2 tampil")
        cek("Seminar Akhir ulang (percobaan ke-2)" in body, "catatan admin tercatat")
        shot(a, "v3_04_sidang_ulang")

    br.close()

errs = [e for e in errors if "404" not in e]
print("console errors (selain 404 foto):", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal}")
if gagal or errs: raise SystemExit(1)
