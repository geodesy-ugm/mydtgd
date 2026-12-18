"""Uji UI tutup otomatis TESIS (2 Des). Prasyarat: DB uji dengan migrasi 20261202000200, emulator :8787.
Menyiapkan data dari bagian persiapan 19_uji_tutup_otomatis_tesis.sql (3 tesis; tesis A lengkap di
proposal, seminar tesis, dan naskah publikasi), lalu memundurkan waktu kirim nilai 25 jam."""
import os, subprocess
_dir = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(_dir, "uji_ui.py")).read()
exec(_src.split("with sync_playwright() as pw:")[0])
PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t"]
sql = lambda s: subprocess.run(PSQL + ["-Atqc", s], check=True, capture_output=True, text=True).stdout.strip()
gagal = []
def cek(k, m):
    print(("OK   " if k else "GAGAL ") + m)
    if not k: gagal.append(m)

uji = open(os.path.join(_dir, "19_uji_tutup_otomatis_tesis.sql")).read()
siap = uji.split("-- ---------- 1. belum 24 jam")[0] + """
update sipintas.penilaian set dikirim_at = now() - interval '25 hours'
 where ujian_id in (select u.id from sipintas.ujian u where u.tugas_akhir_id::text like 'c0000000%');
"""
open("/tmp/siap_tutup_tesis.sql", "w").write(siap)
r = subprocess.run(PSQL + ["-v", "ON_ERROR_STOP=1", "-q", "-f", "/tmp/siap_tutup_tesis.sql"], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
PUB = sql("select id from sipintas.ujian where tugas_akhir_id='c0000000-0000-0000-0000-000000000001' and tahap='publikasi'")
TA_A = "c0000000-0000-0000-0000-000000000001"

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, "afiat@ugm.ac.id", "Afiat")
    a.goto(BASE + "#/tesis/admin"); wait_ready(a)
    t = toast_text(a); print("   toast:", t)
    cek("1 ujian otomatis Selesai" in t, "naskah publikasi (lengkap > 24 jam, tanpa BA) ditutup saat daftar dibuka")
    cek(sql(f"select status||'|'||dikunci||'|'||(ditutup_otomatis_at is not null) from sipintas.ujian where id='{PUB}'") == "selesai|true|true",
        "DB: naskah publikasi selesai + dikunci + ditutup_otomatis_at")
    a.fill("input[type=search]", "Uji Tutup Tesis"); a.wait_for_timeout(500)
    body = a.inner_text("table tbody")
    cek(body.count("BA belum diisi") >= 2, "lencana BA belum diisi (seminar proposal & seminar tesis A)")
    cek("Perlu dicek" in body or a.locator("tbody tr").count() >= 1, "daftar admin memuat tesis uji")
    shot(a, "tt01_daftar_tesis")
    a.goto(BASE + f"#/tesis/admin/ta/{TA_A}"); wait_ready(a)
    teks = a.inner_text("#app")
    cek("hasil Berita Acara belum diisi" in teks, "detail: peringatan BA belum diisi (proposal/seminar tesis)")
    cek("ditutup & dikunci otomatis oleh sistem" in teks, "detail: naskah publikasi tercatat ditutup otomatis")
    shot(a, "tt02_detail_tesis")
    # Ketua Tim Penguji membuka BA: proposal & seminar tesis memuat pemberitahuan; publikasi tidak
    k = page_as(br, sql("select o.email from core.dosen d join core.orang o on o.id=d.orang_id where d.kode_dosen='TAD'"), "TAD")
    k.goto(BASE + "#/tesis/ba/e0000000-0000-0000-0000-000000000001"); wait_ready(k)
    cek("otomatis Selesai & dikunci 24 jam" in k.inner_text("#app"), "BA seminar tesis: pemberitahuan untuk Ketua")
    shot(k, "tt03_ba_seminar_tesis")
    # ketua mengisi hasil BA → putaran cron (simulasi) menutup
    sql("update sipintas.ujian set hasil='diterima' where id='d0000000-0000-0000-0000-000000000001'")
    sql("update sipintas.ujian set hasil='lulus_perbaikan' where id='e0000000-0000-0000-0000-000000000001'")
    n = sql("select private.tutup_ujian_otomatis()")
    cek(int(n) >= 2, f"putaran pg_cron menutup proposal & seminar tesis ({n})")
    a.reload(); wait_ready(a)
    cek(a.inner_text("#app").count("ditutup & dikunci otomatis oleh sistem") >= 3, "detail: ketiga ujian tesis ditutup otomatis")
    shot(a, "tt04_detail_tertutup")
    br.close()

subprocess.run(PSQL + ["-q", "-c", "delete from sipintas.tugas_akhir where id::text like 'c0000000%'; delete from core.mahasiswa where nim like '25/59920_/PTK/1792_'; delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id'"])
errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal}")
