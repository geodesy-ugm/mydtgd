"""Uji UI tutup otomatis (2 Des). Prasyarat: DB uji + bagian persiapan 18_uji_tutup_otomatis.sql
(ujian 1 lewat 24 jam tanpa BA, ujian 2 baru saja lengkap + hasil BA diisi), emulator :8787."""
import os, subprocess
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui.py")).read()
exec(_src.split("with sync_playwright() as pw:")[0])
sql = lambda s: subprocess.run(["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-Atqc", s], check=True, capture_output=True, text=True).stdout.strip()
gagal = []
def cek(k, m):
    print(("OK   " if k else "GAGAL ") + m)
    if not k: gagal.append(m)
with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, "helmy@ugm.ac.id", "Helmy Noor Ardian")
    a.goto(BASE + "#/skripsi/admin"); wait_ready(a)
    t = toast_text(a); print("   toast:", t)
    cek("otomatis Selesai" in t, "ujian lama (nilai lengkap > 24 jam) ditutup saat daftar dibuka")
    a.fill("input[type=search]", "Uji Tutup"); a.wait_for_timeout(500)
    body = a.inner_text("table tbody")
    cek("BA belum diisi" in body, "lencana BA belum diisi")
    cek("otomatis selesai" in body, "lencana otomatis selesai <waktu> (BA terisi)")
    cek(body.count("Perlu dicek") >= 1, "ujian tertahan masuk Perlu dicek")
    shot(a, "t01_daftar")
    a.goto(BASE + "#/skripsi/admin/ta/a0000000-0000-0000-0000-000000000001"); wait_ready(a)
    cek("hasil Berita Acara belum diisi" in a.inner_text("#app"), "detail: peringatan BA belum diisi")
    a.goto(BASE + "#/skripsi/admin/ta/a0000000-0000-0000-0000-000000000002"); wait_ready(a)
    cek("otomatis Selesai & dikunci pada" in a.inner_text("#app") or "hasil Berita Acara belum diisi" in a.inner_text("#app"), "detail: info jadwal tutup otomatis")
    # ketua isi BA ujian 1 → buka daftar → tertutup
    k = page_as(br, sql("select o.email from core.dosen d join core.orang o on o.id=d.orang_id where d.kode_dosen='HST'"), "HST")
    k.goto(BASE + "#/skripsi/ba/b0000000-0000-0000-0000-000000000001"); wait_ready(k)
    cek("otomatis Selesai & dikunci 24 jam" in k.inner_text("#app"), "BA: pemberitahuan untuk ketua")
    shot(k, "t02_ba")
    sql("update sipintas.ujian set hasil='diterima' where id='b0000000-0000-0000-0000-000000000001'")
    a.goto(BASE + "#/skripsi/admin"); wait_ready(a); print("   toast:", toast_text(a))
    a.goto(BASE + "#/skripsi/admin/ta/a0000000-0000-0000-0000-000000000001"); wait_ready(a)
    cek("ditutup & dikunci otomatis oleh sistem" in a.inner_text("#app"), "detail: ditutup otomatis tercatat")
    shot(a, "t03_detail")
    br.close()
errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal}")
