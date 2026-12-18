"""Uji UI SIPINTAS Skripsi (8 Des 2026): musyawarah nilai seminar akhir (pernyataan Ketua + peringatan selisih) dan
log bimbingan lewat Hub Mahasiswa. Jalankan setelah DB uji dibangun (db_kp_hub.sh) dan emulator berjalan:
  python3 supabase/tests/pgrest_mini.py /tmp/webN 8787 &   lalu   python3 supabase/tests/uji_ui_musyawarah_bimbingan.py"""
import subprocess, re
_src = open("supabase/tests/uji_ui.py").read()
exec(_src.split("with sync_playwright() as pw:")[0])
OUT = "/home/claude/sip/test/shots/"
HUB = "http://localhost:8787/sipintas/hub.html"
lulus = []

def sql(s):
    r = subprocess.run(["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-v", "ON_ERROR_STOP=1", "-Atq", "-c", s],
                       capture_output=True, text=True)
    if r.returncode: raise RuntimeError(r.stderr)
    return r.stdout.strip()

def ok(cond, pesan):
    assert cond, pesan
    lulus.append(pesan); print("OK ", pesan)

SKOR7 = lambda v: "{" + ",".join(f'"{i}":{v}' for i in range(1, 8)) + "}"
# ---------- persiapan data: skripsi dengan proposal final (BKC 80, RAN 78, DAT 76) & seminar akhir dijadwalkan ----------
sql("""
insert into core.orang (email, nama) values ('uji.musy@mail.ugm.ac.id', 'Annisa Uji Musyawarah') on conflict (email) do nothing;
insert into core.mahasiswa (orang_id, nim) select id, '22/500001/TK/50001' from core.orang where email = 'uji.musy@mail.ugm.ac.id' on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level) select id, 'skripsilog', 'pengguna' from core.orang where email = 'uji.musy@mail.ugm.ac.id' on conflict do nothing;
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal, judul_akhir, tanggal_mulai)
select '99000000-0000-0000-0000-000000000001', 'skripsi', id, 'seminar_akhir', 'Proposal Uji', 'Pemodelan Digital Twin Gedung Teknik Geodesi', current_date - 200
from core.orang where email = 'uji.musy@mail.ugm.ac.id' on conflict do nothing;
insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) select '99000000-0000-0000-0000-000000000001', 1, orang_id from core.dosen where kode_dosen = 'BKC' on conflict do nothing;
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal, status) values ('99000000-0000-0000-0000-0000000000a1', '99000000-0000-0000-0000-000000000001', 'proposal', date '2026-09-14', 'dijadwalkan') on conflict do nothing;
insert into sipintas.penguji (ujian_id, peran, orang_id) select '99000000-0000-0000-0000-0000000000a1', x.p, d.orang_id from (values ('penguji1','RAN'),('penguji2','DAT')) x(p,k) join core.dosen d on d.kode_dosen = x.k on conflict do nothing;
""")
for email, v in [("bambangkun@ugm.ac.id", 80), ("ruliandaru@ugm.ac.id", 78), ("dediatunggal@ugm.ac.id", 76)]:
    sql(f"""select set_config('request.jwt.claims', '{{"email":"{email}"}}', false), sipintas.kirim_nilai('99000000-0000-0000-0000-0000000000a1', '{SKOR7(v)}', true)""")
sql("""
update sipintas.ujian set status = 'selesai', hasil = 'diterima' where id = '99000000-0000-0000-0000-0000000000a1';
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal, jam_mulai, ruang) values ('99000000-0000-0000-0000-0000000000a2', '99000000-0000-0000-0000-000000000001', 'akhir', current_date, '09:00', 'Ruang Sidang 1') on conflict do nothing;
insert into sipintas.penguji (ujian_id, peran, orang_id) select '99000000-0000-0000-0000-0000000000a2', x.p, d.orang_id from (values ('penguji1','RAN'),('penguji2','DAT')) x(p,k) join core.dosen d on d.kode_dosen = x.k on conflict do nothing;
""")
UJ = "99000000-0000-0000-0000-0000000000a2"

def isi_akhir(pg, v):
    for i in range(1, 13): pg.fill(f"#skor-{i}", str(v))

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---------- 1. Penguji 1 (Ruli): kirim nilai seminar akhir → belum dikunci, tetap di halaman ----------
    r = page_as(br, "ruliandaru@ugm.ac.id", "Ruli Andaru"); r.goto(BASE + f"#/skripsi/nilai/{UJ}"); wait_ready(r)
    ok(r.locator("button:has-text('Kirim nilai')").count() == 1 and r.locator("button:has-text('Kirim & kunci')").count() == 0, "seminar akhir: tombol 'Kirim nilai' (bukan 'Kirim & kunci')")
    ok("belum dikunci" in r.inner_text(".notice.info"), "pemberitahuan: nilai yang dikirim belum dikunci")
    isi_akhir(r, 74)
    r.click("button:has-text('Kirim nilai')"); r.wait_for_selector("dialog[open]")
    ok("BELUM dikunci" in r.inner_text("dialog"), "dialog kirim menjelaskan musyawarah")
    r.click("dialog >> text=Ya, kirim nilai"); print("toast:", toast_text(r)); wait_ready(r)
    ok(r.url.endswith(f"/nilai/{UJ}") and "menunggu musyawarah" in r.inner_text("#app"), "setelah kirim: tetap di halaman, status menunggu musyawarah")
    ok(r.locator("button:has-text('Kirim ulang nilai')").count() == 1 and not r.locator("#skor-1").evaluate("e => e.readOnly"), "masih bisa diubah & dikirim ulang")
    r.goto(BASE + "#/skripsi"); wait_ready(r); r.click("text=Seminar Akhir")
    ok("menunggu musyawarah" in r.locator("article.exam", has_text="Uji Musyawarah").inner_text(), "kartu: 'Terkirim · menunggu musyawarah'")
    r.goto(BASE + f"#/skripsi/nilai/{UJ}"); wait_ready(r)

    # ---------- 2. Penguji 2 (Dedi) kirim ----------
    d = page_as(br, "dediatunggal@ugm.ac.id", "Dedi Atunggal"); d.goto(BASE + f"#/skripsi/nilai/{UJ}"); wait_ready(d)
    isi_akhir(d, 72); d.click("button:has-text('Kirim nilai')"); d.click("dialog >> text=Ya, kirim nilai"); toast_text(d); wait_ready(d)

    # ---------- 3. Ketua (Bambang, pembimbing): isi 88 (belum dikirim) → Bacakan pernyataan ----------
    k = page_as(br, "bambangkun@ugm.ac.id", "Bambang Kun Cahyono"); k.goto(BASE + f"#/skripsi/nilai/{UJ}"); wait_ready(k)
    isi_akhir(k, 88); k.wait_for_timeout(300)
    k.click("button:has-text('Lihat previu nilai')"); k.wait_for_selector(".previu-tabel")
    print("previu:", k.inner_text(".previu-tabel tbody").replace("\n", " ").replace("\t", " | "))
    ok("terkirim" in k.inner_text(".previu-tabel tbody"), "previu: lencana 'terkirim' untuk nilai penguji")
    for pg_, nm in [(r, "Penguji 1"), (d, "Penguji 2")]:
        pg_.click("button:has-text('Lihat previu nilai')"); pg_.wait_for_selector(".previu-tabel")
        ok(pg_.locator("button:has-text('pernyataan')").count() == 0 and "Ketua" in pg_.inner_text(".previu .notice"), f"{nm}: tidak ada tombol pernyataan (tugas Ketua Sidang)")
    k.click("button:has-text('Bacakan pernyataan nilai')"); k.wait_for_selector("dialog .pernyataan")
    teks = k.inner_text("dialog .pernyataan"); print("PERNYATAAN:\n", teks)
    ok("Annisa Uji Musyawarah" in teks and "22/500001/TK/50001" in teks and "Pemodelan Digital Twin" in teks, "pernyataan: nama, NIM, judul")
    ok("14 September 2026" in teks and "80,00" in teks and "78,50" in teks, "pernyataan: seminar proposal (tanggal, nilai per penguji, rata-rata 78,50)")
    ok("88,00" in teks and "74,00" in teks and "72,00" in teks and "80,50" in teks, "pernyataan: seminar akhir (88/74/72, rata-rata 80,50) — nilai Ketua ikut dikirim otomatis")
    ok(re.search(r"memperoleh nilai\s*A\b", teks.replace("\n", " ")) is not None and "setuju" in teks, "pernyataan: huruf A + 'apakah setuju?'")
    per = k.inner_text("dialog .per-musy"); print("PERINGATAN:", per)
    ok("14,00 poin" in per and "pembimbing" in per.lower() and k.locator("dialog .per-musy .badge.bad").count() >= 1, "peringatan selisih tinggi & nilai pembimbing jauh di atas penguji")
    shot(k, "30_pernyataan_ketua")
    k.click("dialog button:has-text('Semua setuju')"); ok("Centang" in toast_text(k), "kunci ditolak sebelum centang 'selisih sudah dibahas'")
    k.check("#cekBahas"); k.fill("dialog textarea", "Selisih dibahas; pembimbing menjelaskan kontribusi mahasiswa.")
    k.click("dialog button:has-text('Semua setuju')"); print("toast:", toast_text(k))
    k.wait_for_selector("dialog .notice.ok:has-text('Sudah disepakati')")
    ok(True, "Ketua: 'Semua setuju — kunci nilai' → disepakati")
    shot(k, "31_pernyataan_disepakati")
    k.click("dialog button:has-text('Tutup')"); k.wait_for_timeout(800); wait_ready(k)
    ok("disepakati dalam musyawarah" in k.inner_text("#app") and k.locator("#skor-1").evaluate("e => e.readOnly"), "halaman Ketua terkunci setelah sepakat")

    # ---------- 4. halaman Penguji 1 yang masih terbuka ikut terkunci (tanpa muat ulang) ----------
    r.wait_for_function("document.querySelector('#skor-1') && document.querySelector('#skor-1').readOnly", timeout=25000)
    ok("disepakati dalam musyawarah" in r.inner_text("#app"), "halaman Penguji 1 yang terbuka ikut terkunci otomatis (≤15 detik)")
    shot(r, "32_penguji_terkunci")

    # ---------- 5. BA: status & nilai ujian ----------
    k.goto(BASE + f"#/skripsi/ba/{UJ}"); wait_ready(k)
    tb = k.inner_text("table.data tbody"); print("BA:", tb.replace("\n", " | ").replace("\t", " "))
    ok(tb.count("Final") == 3, "BA: ketiga nilai Final")
    ok("80.50" in k.inner_text(".scorebar"), "BA: nilai ujian 80,50 muncul setelah musyawarah")
    k.click("button:has-text('Bacakan pernyataan')"); k.wait_for_selector("dialog .pernyataan")
    ok("Sudah disepakati" in k.inner_text("dialog"), "BA: pernyataan & bukti musyawarah dapat dibuka")
    k.click("dialog button:has-text('Tutup')")

    # ---------- 6. Hub Mahasiswa: mahasiswa mencatat bimbingan ----------
    m = page_as(br, "uji.musy@mail.ugm.ac.id", "Annisa Uji Musyawarah"); m.goto(HUB + "#/skripsi")
    m.wait_for_selector("text=Catat bimbingan", timeout=15000)
    ok(m.locator("#mainNav a:has-text('Skripsi')").count() == 1 and m.locator("#mainNav .tag").count() == 0, "Hub: tab Skripsi aktif (bukan 'segera')")
    ok("BKC" in m.inner_text("#app") or "Bambang" in m.inner_text("#app"), "Hub: DPS tampil")
    m.fill("input[aria-label='Topik bimbingan']", "Revisi bab 3 — metode pengolahan point cloud")
    m.fill("textarea[aria-label='Catatan bimbingan']", "Dosen meminta perbandingan dua metode registrasi.\nTindak lanjut: uji ICP dan NDT.")
    m.fill("input[aria-label='Tautan dokumentasi']", "https://drive.google.com/file/d/uji")
    m.fill("input[aria-label='Progres skripsi (%)']", "60")
    m.click("button:has-text('Kirim catatan bimbingan')"); m.wait_for_selector("dialog[open]")
    ok("tidak dapat Anda ubah" in m.inner_text("dialog"), "Hub: konfirmasi (catatan tidak bisa diubah mahasiswa)")
    m.click("dialog button:has-text('Kirim')"); print("toast:", toast_text(m))
    m.wait_for_selector("article.entri-bimbingan")
    ok("Bimbingan ke-1" in m.inner_text("article.entri-bimbingan") and m.locator("article.entri-bimbingan button").count() == 0, "Hub: entri tercatat, tanpa tombol ubah/hapus")
    m.fill("input[aria-label='Topik bimbingan']", "Hasil uji ICP"); m.fill("input[aria-label='Progres skripsi (%)']", "70")
    m.click("button:has-text('Kirim catatan bimbingan')"); m.click("dialog button:has-text('Kirim')"); toast_text(m)
    m.wait_for_function("document.querySelectorAll('article.entri-bimbingan').length === 2")
    shot(m, "33_hub_bimbingan")

    # ---------- 7. DPS (Bambang) di SIPINTAS: daftar, tanggapi, ubah, hapus ----------
    k.goto(BASE + "#/skripsi/bimbingan"); wait_ready(k)
    ok("Bimbingan" in k.inner_text("#subNav"), "SIPINTAS: menu 'Bimbingan' di Skripsi")
    row = k.locator("table.data tbody tr", has_text="Uji Musyawarah")
    print("baris DPS:", row.inner_text().replace("\t", " | "))
    ok("70%" in row.inner_text() and "Pembimbing utama" in row.inner_text(), "daftar DPS: progres terakhir 70%, peran saya")
    shot(k, "34_sipintas_daftar_bimbingan")
    row.locator("a:has-text('Buka')").click(); wait_ready(k)
    e1 = k.locator("article.entri-bimbingan", has_text="Bimbingan ke-1")
    e1.locator("textarea").fill("Bagus. Tambahkan analisis akurasi (RMSE) untuk kedua metode.")
    e1.locator("button:has-text('Kirim tanggapan')").click(); toast_text(k); wait_ready(k)
    ok("RMSE" in k.locator("article.entri-bimbingan", has_text="Bimbingan ke-1").inner_text(), "DPS memberi tanggapan")
    k.locator("article.entri-bimbingan", has_text="Bimbingan ke-1").locator("button:has-text('Ubah')").click()
    k.locator("article.entri-bimbingan input[type=number]").nth(1).fill("55")
    k.click("button:has-text('Simpan perubahan')"); toast_text(k); wait_ready(k)
    ok("55%" in k.locator("article.entri-bimbingan", has_text="Bimbingan ke-1").inner_text() and "diubah" in k.locator("article.entri-bimbingan", has_text="Bimbingan ke-1").inner_text(), "DPS mengubah entri (progres 55%)")
    k.locator("article.entri-bimbingan", has_text="Bimbingan ke-2").locator("button:has-text('Hapus')").click(); k.click("dialog button:has-text('Hapus')"); toast_text(k); wait_ready(k)
    ok(k.locator("article.entri-bimbingan").count() == 1, "DPS menghapus entri")
    shot(k, "35_sipintas_log_bimbingan")

    # ---------- 8. mahasiswa melihat tanggapan; pemantau (Cecep) baca saja ----------
    m.reload(); m.wait_for_selector("article.entri-bimbingan")
    ok("RMSE" in m.inner_text("article.entri-bimbingan") and "diperbaiki" in m.inner_text("article.entri-bimbingan"), "Hub: mahasiswa melihat tanggapan & perbaikan DPS")
    c = page_as(br, "cecep.pratama@ugm.ac.id", "Cecep Pratama"); c.goto(BASE + "#/skripsi/bimbingan"); wait_ready(c)
    c.goto(BASE + f"#/skripsi/ba/{UJ}"); wait_ready(c)
    ok(c.locator("button:has-text('pernyataan')").count() == 0, "pemantau di BA: tidak ada tombol pernyataan")
    c.goto(BASE + "#/skripsi/bimbingan"); wait_ready(c)
    c.click(".seg-tabs button:has-text('Semua mahasiswa')"); wait_ready(c)
    ok(c.locator("table.data tbody tr", has_text="Uji Musyawarah").count() == 1, "pemantau: 'Semua mahasiswa' memuat log")
    c.locator("table.data tbody tr", has_text="Uji Musyawarah").locator("a:has-text('Buka')").click(); c.wait_for_selector("article.entri-bimbingan"); wait_ready(c)
    print("pemantau tombol:", c.locator("article.entri-bimbingan button").count(), "| textarea:", c.locator("article.entri-bimbingan textarea").count())
    ok(c.locator("article.entri-bimbingan button").count() == 0 and c.locator("article.entri-bimbingan textarea").count() == 0 and "Mode pemantauan" in c.inner_text("#app"), "pemantau: baca saja (tanpa ubah/hapus/tanggapi)")
    mob = page_as(br, "uji.musy@mail.ugm.ac.id", "Annisa", w=390); mob.goto(HUB + "#/skripsi"); mob.wait_for_selector("article.entri-bimbingan"); shot(mob, "36_hub_ponsel")
    br.close()

bad = [e for e in errors if "404" not in e]
print("\n".join(bad) if bad else "Tidak ada error konsol (selain 404 foto kartu).")
print(f"{len(lulus)} pemeriksaan lulus")
assert not bad
