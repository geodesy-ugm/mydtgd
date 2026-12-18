"""Uji UI: dialog “Perubahan belum disimpan” (gaya SweetAlert, bukan window.confirm) di semua modul SIPINTAS.
Kemah Kerja, PRGG, Kerja Praktik (modul kelompok): isi satu skor → pindah halaman →
dialog bergaya muncul → “Tetap di halaman ini” (URL kembali, isian utuh) → pindah lagi → “Tinggalkan halaman” (pindah, isian dibuang).
Formulir tanpa perubahan pindah halaman tanpa dialog. Skripsi/Tesis/Disertasi: isian disimpan otomatis (draf),
jadi pindah halaman tanpa dialog dan isian pulih saat formulir dibuka lagi. Satu penilaian per modul dibuka kuncinya langsung di DB uji.
Jalankan: DB "t" = db_lengkap.sh + migrasi 20261122000100/000200, emulator: python3 tests/pgrest_mini.py <web> 8787.
"""
import os
# pakai helper dari uji_ui_kp.py (bagian sebelum skenario) tanpa menjalankan skenarionya
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui_kp.py"), encoding="utf-8").read()
exec(_src[:_src.index("with sync_playwright")])

BASE = "http://localhost:8787/sipintas/"
OUT = "/home/claude/shots_konfirmasi/"; os.makedirs(OUT, exist_ok=True)


def buka_inti(jenis):
    r = db("""select u.id::text, o.email, p.id::text from sipintas.penilaian p join sipintas.ujian u on u.id = p.ujian_id
              join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
              join core.orang o on o.id = p.penilai_id where o.email is not null and t.jenis = %s
              order by u.tanggal desc nulls last, p.peran limit 1""", jenis)[0]
    db("update sipintas.ujian set dikunci = false, status = 'dijadwalkan' where id = %s", r[0])
    db("update sipintas.penilaian set dikunci = false, dikirim_at = null where id = %s", r[2])
    return f"#/{jenis}/nilai/{r[0]}", r[1], "input[id^='skor-']"


def buka_kelompok(mod):
    r = db(f"""select p.id::text, p.penilai_email, p.komponen_id::text from sipintas.v_{mod}_penilaian p join sipintas.{mod}_periode pr on pr.id = p.periode_id
               where p.penilai_email is not null and not pr.dikunci and p.jumlah_anggota > 0 order by pr.kode desc, p.kelompok_no limit 1""")[0]
    db(f"update sipintas.{mod}_penilaian set dikunci = false where id = %s", r[0])
    db(f"update sipintas.{mod}_komponen set dibuka = true where id = %s", r[2])
    return f"#/{mod}/nilai/{r[0]}", r[1], ".kk-matrix tbody input"


def buka_kp():
    r = db("""select p.id::text, o.email, p.komponen_id::text from sipintas.kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id
              join sipintas.kp_periode pr on pr.id = k.periode_id join sipintas.kp_komponen km on km.id = p.komponen_id
              join core.orang o on o.id = k.pembimbing_id
              where o.email is not null and not pr.dikunci and km.kode = 'pembimbing' order by pr.kode, k.no limit 1""")[0]
    db("update sipintas.kp_penilaian set dikunci = false where id = %s", r[0])
    db("update sipintas.kp_komponen set dibuka = true where id = %s", r[2])
    return f"#/kp/nilai/{r[0]}", r[1], ".kk-matrix tbody input"


with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    for nama, (rute, email, sel) in {
        "Skripsi": buka_inti("skripsi"), "Tesis": buka_inti("tesis"), "Disertasi": buka_inti("disertasi"),
        "Kemah Kerja": buka_kelompok("kk"), "PRGG": buka_kelompok("prgg"), "Kerja Praktik": buka_kp(),
    }.items():
        p = page_as(br, email, nama)
        p.goto(BASE + rute); ready(p)
        p.wait_for_selector(sel, timeout=15000)
        url = p.url
        tujuan = "#/" + rute.split("/")[1]
        # tanpa perubahan → langsung pindah
        p.evaluate(f"location.hash = '{tujuan}'"); ready(p)
        cek(p.locator("#dialog.dlg-alert[open]").count() == 0 and p.url.endswith(tujuan), f"{nama}: tanpa perubahan → pindah tanpa dialog")
        p.goto(BASE + rute); ready(p); p.wait_for_selector(sel)
        inp = p.locator(sel).first
        inp.fill("77")
        if nama in ("Skripsi", "Tesis", "Disertasi"):
            # formulir inti: isian disimpan otomatis (draf) → pindah halaman tanpa dialog, isian tetap ada saat kembali
            p.evaluate(f"location.hash = '{tujuan}'"); ready(p); p.wait_for_timeout(300)
            cek(p.locator("#dialog.dlg-alert[open]").count() == 0 and p.url.endswith(tujuan), f"{nama}: isian tersimpan otomatis → pindah tanpa dialog")
            p.goto(BASE + rute); ready(p); p.wait_for_selector(sel)
            cek(p.locator(sel).first.input_value() == "77", f"{nama}: isian pulih saat formulir dibuka lagi")
            p.context.close(); continue
        p.evaluate(f"location.hash = '{tujuan}'")
        p.wait_for_selector("#dialog.dlg-alert[open]", timeout=5000)
        teks = p.locator("#dialog[open]").inner_text()
        cek("Perubahan belum disimpan" in teks and p.locator("#dialog[open] .dlg-ikon.warn").count() == 1, f"{nama}: dialog bergaya muncul")
        p.wait_for_timeout(500); p.screenshot(path=OUT + nama.replace(" ", "_").lower() + ".png")
        p.click("#dialog[open] button:has-text('Tetap di halaman ini')"); p.wait_for_timeout(400)
        cek(p.url == url and p.locator(sel).first.input_value() == "77", f"{nama}: “Tetap di halaman ini” → URL & isian utuh")
        p.evaluate(f"location.hash = '{tujuan}'")
        p.wait_for_selector("#dialog.dlg-alert[open]", timeout=5000)
        p.click("#dialog[open] button:has-text('Tinggalkan halaman')"); ready(p)
        cek(p.url.endswith(tujuan) and p.locator("#dialog[open]").count() == 0, f"{nama}: “Tinggalkan halaman” → pindah")
        p.evaluate("history.back()"); ready(p); p.wait_for_timeout(500)
        cek(p.locator("#dialog.dlg-alert[open]").count() == 0, f"{nama}: kembali ke formulir tidak memicu dialog lagi")
        p.context.close()
    br.close()

print(f"\n{len(ok)} pemeriksaan lulus")
if errors:
    print("ERROR KONSOL:"); [print(" ", e) for e in errors]; raise SystemExit(1)
print("Tanpa error konsol.")
