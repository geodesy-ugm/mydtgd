"""Uji UI 2 Des — pengingat skala nilai huruf TESIS di form penilaian (seminar proposal, seminar tesis,
naskah publikasi). Prasyarat: DB uji (migrasi s.d. 20261202000200), emulator :8787.
Data: bagian persiapan 19_uji_tutup_otomatis_tesis.sql (tanpa nilai)."""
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
open("/tmp/siap_skala_tesis.sql", "w").write(siap)
r = subprocess.run(PSQL + ["-v", "ON_ERROR_STOP=1", "-q", "-f", "/tmp/siap_skala_tesis.sql"], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
PUB = sql("select id from sipintas.ujian where tugas_akhir_id='c0000000-0000-0000-0000-000000000001' and tahap='publikasi'")
TAD = sql("select o.email from core.dosen d join core.orang o on o.id=d.orang_id where d.kode_dosen='TAD'")
FORM = {"Seminar Proposal": ("d0000000-0000-0000-0000-000000000001", 10),
        "Seminar Tesis": ("e0000000-0000-0000-0000-000000000001", 9),
        "Naskah Publikasi": (PUB, 10)}

def isi_semua(p, n, v):
    for i in range(1, n + 1):
        p.fill(f"#skor-{i}", str(v))
    p.wait_for_timeout(250)
    return p.inner_text(".huruf-live").strip() if p.locator(".huruf-live:not([hidden])").count() else ""

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    for nama, (uid, n) in FORM.items():
        p = page_as(br, TAD, "Trias Aditya")          # halaman baru per form (hindari membaca tampilan sebelumnya)
        p.goto(BASE + f"#/tesis/nilai/{uid}"); wait_ready(p)
        p.wait_for_selector(".skala-huruf .chip-huruf", timeout=8000)
        kotak = p.inner_text(".skala-huruf")
        cek("Skala nilai huruf tesis" in kotak and p.locator(".skala-huruf .chip-huruf").count() == 14,
            f"{nama}: kotak skala tesis, 14 huruf (A … E)")
        cek("≥ 85" in kotak and "81 – 84,99" in kotak and "77 – 80,99" in kotak and "35 – 40,99" in kotak and "< 35" in kotak,
            f"{nama}: batas skala tesis (A ≥ 85, A- 81–84,99, A/B 77–80,99, D 35–40,99, E < 35)")
        cek("Seminar Proposal ×2, Naskah Publikasi ×1 dan Seminar Tesis ×5" in kotak,
            f"{nama}: catatan bobot nilai akhir tesis (2/1/5)")
        h85, h84, h80 = isi_semua(p, n, 85), isi_semua(p, n, 84), isi_semua(p, n, 80)
        cek((h85, h84, h80) == ("A", "A-", "A/B"), f"{nama}: huruf ikut nilai yang diisi 85→A, 84→A-, 80→A/B (skripsi: 80→A) → {h85},{h84},{h80}")
        cek(p.inner_text(".skala-huruf .chip-huruf.aktif").startswith("A/B"), f"{nama}: chip A/B disorot")
        if nama == "Seminar Tesis":
            shot(p, "sk01_skala_seminar_tesis")
            p.locator(".skala-huruf").screenshot(path="/tmp/skala_tesis.png")
        p.context.close()
    br.close()

subprocess.run(PSQL + ["-q", "-c", "delete from sipintas.tugas_akhir where id::text like 'c0000000%'; delete from core.mahasiswa where nim like '25/59920_/PTK/1792_'; delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id'"])
errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal}")
