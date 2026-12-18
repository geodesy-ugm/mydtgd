"""Uji UI 18 Des — SIPINTAS Tesis: nilai otomatis naskah publikasi (migrasi 20261218000300).
Publikasi diterima/dipublikasikan di jurnal internasional bereputasi / Sinta 1-2 -> butir penilaian terisi otomatis 85 (A),
butir tempat publikasi dari saran tabel; penguji tetap boleh mengubah; berganti status/jenis -> isian otomatis ditarik;
isian penguji sendiri tidak ditimpa. Sinta 5-6 terpisah dari Sinta 3-4 (saran 80/85).
Prasyarat: DB uji, emulator :8787. Data: bagian persiapan 19_uji_tutup_otomatis_tesis.sql (Ketua TAD, Anggota HST, Pembimbing RAN)."""
import os, subprocess, re
_dir = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(_dir, "uji_ui.py")).read().split("with sync_playwright() as pw:")[0])
PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t"]
sql = lambda s: subprocess.run(PSQL + ["-Atqc", s], check=True, capture_output=True, text=True).stdout.strip()
gagal = []
def cek(k, m):
    print(("OK   " if k else "GAGAL ") + m)
    if not k: gagal.append(m)

siap = open(os.path.join(_dir, "19_uji_tutup_otomatis_tesis.sql")).read().split("-- ---------- kirim nilai final")[0]
open("/tmp/siap_pub_otomatis.sql", "w").write(siap)
r = subprocess.run(PSQL + ["-v", "ON_ERROR_STOP=1", "-q", "-f", "/tmp/siap_pub_otomatis.sql"], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
email = lambda k: sql(f"select o.email from core.dosen d join core.orang o on o.id=d.orang_id where d.kode_dosen='{k}'")
TA = "c0000000-0000-0000-0000-000000000001"
PUB = sql(f"select id from sipintas.ujian where tugas_akhir_id='{TA}' and tahap='publikasi' and ke=1")
sql(f"insert into sipintas.publikasi (tugas_akhir_id, ke, judul, jenis_publikasi, status_publikasi, nama_venue) values "
    f"('{TA}', 1, 'Artikel Uji', 'jurnal_sinta_1_2', 'diterima', 'Jurnal Geodesi') on conflict (tugas_akhir_id, ke) do update "
    f"set jenis_publikasi = 'jurnal_sinta_1_2', status_publikasi = 'diterima'")
skor = lambda p: [p.input_value(f"#skor-{i}") for i in range(1, 11)]
total = lambda p: p.inner_text(".scorebar .total")

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    # ---------- 1. Anggota (HST) membuka form naskah publikasi: terisi otomatis
    p = page_as(br, email("HST"), "Heri Sutanta"); p.goto(BASE + f"#/tesis/nilai/{PUB}"); wait_ready(p)
    p.wait_for_selector("#skor-10")
    s = skor(p); print("   skor:", s, "|", total(p).replace("\n", " "))
    cek(s[:9] == ["85"] * 9 and s[9] == "90", "Sinta 1-2 diterima: butir 1-9 = 85, butir tempat publikasi = saran 90")
    cek("85.50" in total(p) and "A" in total(p), "total 85,50 → A")
    info = p.locator(".notice.isi-otomatis")
    cek(info.is_visible() and "terisi otomatis 85" in info.inner_text() and "boleh diubah" in info.inner_text(), "pemberitahuan isi otomatis tampil")
    shot(p, "otomatis01_form")

    # ---------- 2. status -> submitted: isian otomatis ditarik; kembali diterima: terisi lagi
    st = p.locator(".card", has_text="Data publikasi").locator("label:has-text('Status publikasi') + select")
    st.select_option("submitted"); p.wait_for_timeout(200)
    s = skor(p)
    cek(s[:9] == [""] * 9 and not info.is_visible(), "status submitted: isian otomatis dikosongkan")
    st.select_option("diterima"); p.wait_for_timeout(200)
    cek(skor(p)[:9] == ["85"] * 9 and info.is_visible(), "kembali diterima: terisi otomatis lagi")

    # ---------- 3. penguji mengubah butir 3 -> tetap boleh; ganti jenis tidak menimpa isian sendiri
    p.fill("#skor-3", "78"); p.wait_for_timeout(200)
    cek(p.input_value("#skor-3") == "78" and "84.80" in total(p), "penguji mengubah butir 3 = 78 → total 84,80")
    jn = p.locator(".card", has_text="Data publikasi").locator("label:has-text('Jenis publikasi') + select")
    opsi = jn.locator("option").all_inner_texts()
    cek("Jurnal nasional terakreditasi Sinta 5 dan 6" in opsi and "Jurnal nasional terakreditasi Sinta 3 dan 4" in opsi, "pilihan jenis: Sinta 3-4 dan Sinta 5-6 terpisah")
    jn.select_option("jurnal_sinta_5_6"); p.wait_for_timeout(200)
    s = skor(p)
    cek(s[2] == "78" and s[9] == "80" and s[0] == "", "Sinta 5-6: isian sendiri (butir 3) tetap, isian otomatis ditarik, saran tempat publikasi 80")
    jn.select_option("jurnal_internasional"); p.wait_for_timeout(200)
    s = skor(p)
    cek(s[2] == "78" and s[0] == "" and s[9] == "95", "jurnal internasional setelah penguji mengisi sendiri: tidak menimpa (butir lain tetap kosong), saran 95")
    p.context.close()

    # ---------- 4. Pembimbing (RAN): terisi otomatis, mengubah satu butir lalu kirim -> nilai tersimpan sesuai isian
    q = page_as(br, email("RAN"), "Ruli Andaru"); q.goto(BASE + f"#/tesis/nilai/{PUB}"); wait_ready(q); q.wait_for_selector("#skor-10")
    s = skor(q)
    cek(s[:9] == ["85"] * 9, "Pembimbing: terisi otomatis 85 (jenis/status dari data publikasi tersimpan)")
    q.fill("#skor-1", "90")
    q.click("button:has-text('Kirim')"); q.wait_for_selector("dialog[open]"); q.locator("dialog[open] .btn-primary").click()
    print("   toast:", toast_text(q)); q.wait_for_timeout(800)
    r = sql(f"select nilai::text from sipintas.penilaian where ujian_id='{PUB}' and peran='penguji2'")
    # data publikasi kini jurnal internasional (diubah Anggota di langkah 3) -> butir 10 = 95: (90 + 8 x 85 + 95) / 10 = 86,5
    cek(r != "" and abs(float(r) - 86.5) < 0.01, f"nilai Pembimbing tersimpan sesuai isian (butir 1 = 90, butir 10 = 95): {r}")
    q.context.close()

    # ---------- 5. Ketua (TAD) yang sudah punya draf tidak ditimpa
    sql(f"update sipintas.publikasi set jenis_publikasi='jurnal_sinta_1_2', status_publikasi='diterima' where tugas_akhir_id='{TA}' and ke=1")
    sql(f"with p as (insert into sipintas.penilaian (ujian_id, peran, penilai_id) values ('{PUB}', 'ketua', (select orang_id from core.dosen where kode_dosen='TAD')) "
        f"on conflict (ujian_id, peran) do update set nilai = null returning id) "
        f"insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor) select p.id, r.id, v.skor from p, (values (1, 70), (2, 72)) v(no, skor) "
        f"join sipintas.rubrik r on r.jenis = 'tesis' and r.tahap = 'publikasi' and r.no = v.no on conflict do nothing")
    k = page_as(br, email("TAD"), "Trias Aditya"); k.goto(BASE + f"#/tesis/nilai/{PUB}"); wait_ready(k); k.wait_for_selector("#skor-10")
    s = skor(k)
    cek(s[0] == "70" and s[1] == "72" and s[2] == "", "Ketua dengan draf sendiri: tidak diisi otomatis")
    k.context.close()
    br.close()

subprocess.run(PSQL + ["-q", "-c", "delete from sipintas.tugas_akhir where id::text like 'c0000000%'; delete from core.mahasiswa where nim like '25/59920_/PTK/1792_'; delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id'"])
errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal} {errs[:3]}")
