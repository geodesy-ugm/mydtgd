"""Uji UI 25 Nov — SIPINTAS Tesis: pendaftaran dari Google Form (satu form, kolom "Daftar Seminar"),
proposal → seminar tesis memperbarui data yang SAMA, jadwal per mahasiswa, template CSV sederhana,
data publikasi tersimpan otomatis (tanpa tombol Simpan draf), dan deteksi konflik sinkron sheet v1.
Prasyarat: DB uji dengan migrasi 20261125001300, emulator pgrest_mini di :8787 (siapkan_web_uji.sh).
Data form di bawah adalah data rekaan (bukan data mahasiswa sungguhan)."""
import os, subprocess, re, csv, io
_src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "uji_ui.py")).read()
exec(_src.split("with sync_playwright() as pw:")[0])

PSQL = ["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-Atqc"]
sql = lambda s: subprocess.run(PSQL + [s], check=True, capture_output=True, text=True).stdout.strip()
OUT = "/home/claude/sip/test/shots/"
os.makedirs(OUT, exist_ok=True)
gagal = []
def cek(kond, pesan):
    print(("OK   " if kond else "GAGAL ") + pesan)
    if not kond: gagal.append(pesan)

NIM_ANI, NIM_BUDI, NIM_CITRA = "25/570101/PTK/17101", "25/570102/PTK/17102", "25/570103/PTK/17103"
NIM_LAMA = "24/552989/PTK/16496"          # tesis hasil impor: proposal selesai, status seminar_proposal, pembimbing ABS
for n in (NIM_ANI, NIM_BUDI, NIM_CITRA):
    sql(f"delete from sipintas.tugas_akhir where mahasiswa_id in (select orang_id from core.mahasiswa where nim='{n}')")
    sql(f"delete from sipintas.pendaftaran where kunci_nim='{n}'")
    sql(f"with m as (delete from core.mahasiswa where nim='{n}' returning orang_id) delete from core.orang where id in (select orang_id from m)")
sql(f"delete from sipintas.pendaftaran where kunci_nim='{NIM_LAMA}'")
# kembalikan tesis contoh ke keadaan hasil impor (proposal selesai, belum seminar tesis)
_ta = f"(select t.id from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='{NIM_LAMA}' and t.jenis='tesis')"
sql(f"delete from sipintas.ujian where tugas_akhir_id={_ta} and tahap<>'proposal'")
sql(f"delete from sipintas.publikasi where tugas_akhir_id={_ta}")
sql(f"update sipintas.tugas_akhir set status='seminar_proposal', judul_akhir=null where id={_ta}")

HDR = ["Timestamp", "Email Address", "Score", "Email UGM", "Nama", "NIM lengkap", "Pembimbing ", "Daftar Seminar",
       "Judul Proposal Tesis", "Judul Tesis", "Judul Artikel di Naskah Publikasi"]
BARIS = [
    ["24/11/2026 8:00:00", "ani@gmail.com", "", "ani.uji@mail.ugm.ac.id", "Ani Uji Proposal", NIM_ANI,
     "Dr. Ir. Catur Aries Rokhamana, S.T., M.T., IPU. (CAR)", "Proposal Tesis", "Judul lama Ani", "", ""],
    ["24/11/2026 8:10:00", "ani@gmail.com", "", "ani.uji@mail.ugm.ac.id", "Ani Uji Proposal", NIM_ANI,
     "Dr. Ir. Catur Aries Rokhamana, S.T., M.T., IPU. (CAR)", "Proposal Tesis", "Pemodelan Deformasi Uji Ani", "", ""],
    ["24/11/2026 9:00:00", "budi@gmail.com", "", "budi.uji@mail.ugm.ac.id", "Budi Uji Proposal", NIM_BUDI,
     "Ir. Ruli Andaru, S.T., M.Eng., Ph.D. (RAN)", "Proposal Tesis", "Fotogrametri UAV Uji Budi", "", ""],
    ["25/11/2026 10:00:00", "kenya@gmail.com", "", "kenya@mail.ugm.ac.id", "Kenya Cita Ayudhia", NIM_LAMA,
     "Ir. Abdul Basith, S.T., M.Si., Ph.D. (ABS)", "Tesis", "", "Judul Tesis Kenya (uji)", "Judul Artikel Kenya (uji)"],
    ["25/11/2026 11:00:00", "x@gmail.com", "", "x@mail.ugm.ac.id", "Tanpa Pilihan", "25/570199/PTK/17199",
     "Cecep Pratama, S.Si., M.Si. D.Sc. (CPT)", "", "Judul X", "", ""],
]
buf = io.StringIO(); w = csv.writer(buf); w.writerow(HDR); w.writerows(BARIS)
CSV_FORM = "/tmp/form_tesis_uji.csv"; open(CSV_FORM, "w").write(buf.getvalue())

def proses_semua(a):
    a.click("button:has-text('Pilih semua yang siap')")
    a.locator('.sticky-aksi .btn-primary').click(); a.wait_for_selector("#dialog[open]"); a.click("#dialog .btn-primary")
    a.wait_for_selector("text=Hasil proses", timeout=15000); wait_ready(a)
    return toast_text(a)

with sync_playwright() as pw:
    br = pw.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    a = page_as(br, "afiat@ugm.ac.id", "Afiat")
    a.goto(BASE + "#/tesis/admin"); wait_ready(a)
    cek(a.locator("a:has-text('Pendaftaran seminar')").count() == 1 and a.locator("a:has-text('Jadwal seminar')").count() == 1,
        "admin tesis: tombol Pendaftaran seminar & Jadwal seminar")
    a.click("a:has-text('Pendaftaran seminar')"); wait_ready(a)
    teks = a.inner_text("#app")
    cek("Seminar Tesis" in a.inner_text(".tabs") and "TAHAP = otomatis" in teks and "JENIS = tesis" in teks,
        "kotak masuk tesis: tab Seminar Proposal/Seminar Tesis, petunjuk Apps Script TAHAP = otomatis")

    # --- 1. satu file form → dipilah per tahap dari kolom "Daftar Seminar"
    a.fill("input[aria-label='Hanya respons sejak']", "2026-11-01")
    a.set_input_files("input[aria-label='File CSV']", CSV_FORM)
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(500)
    teks = a.inner_text(".sumber-pendaftaran")
    cek("4 respons siap dimasukkan (Seminar Proposal 3 · Seminar Tesis 1)" in teks and "1 baris tanpa pilihan" in teks,
        "CSV form dipilah: 3 proposal, 1 seminar tesis, 1 tanpa Daftar Seminar dilewati")
    a.click("button:has-text('Masukkan ke kotak masuk')"); print("   toast:", toast_text(a)); a.wait_for_timeout(700)
    r = sql("select string_agg(tahap||':'||count, ',' order by tahap) from (select tahap, count(*) from sipintas.pendaftaran "
            f"where jenis='tesis' and kunci_nim in ('{NIM_ANI}','{NIM_BUDI}','{NIM_LAMA}') group by 1) x")
    cek(r == "akhir:1,proposal:3", "kotak masuk: proposal 3, akhir 1 → " + r)
    r = sql(f"select d.kode_dosen||'|'||p.email from sipintas.pendaftaran p join core.dosen d on d.orang_id=p.pembimbing_id where p.kunci_nim='{NIM_ANI}' limit 1")
    cek(r == "CAR|ani.uji@mail.ugm.ac.id", "pembimbing dropdown “… Rokhamana … (CAR)” dikenali dari kode; email UGM dipakai → " + r)
    r = sql(f"select judul||'|'||judul_artikel from sipintas.pendaftaran where kunci_nim='{NIM_LAMA}'")
    cek(r == "Judul Tesis Kenya (uji)|Judul Artikel Kenya (uji)", "baris Tesis: judul dari kolom Judul Tesis + judul artikel")
    tbl = a.inner_text("table.tabel-pendaftaran tbody")
    cek("Buat data baru" in tbl and "daftar 2×" in tbl, "rencana: buat data baru; pendaftar 2× ditandai")
    shot(a, "t01_kotak_masuk_tesis")

    # --- 2. proses proposal → tesis baru berstatus Seminar Proposal
    print("   proses:", proses_semua(a))
    r = sql(f"select t.status||'|'||d.kode_dosen||'|'||m.jenjang||'|'||t.judul_proposal from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id "
            f"join sipintas.pembimbing pb on pb.tugas_akhir_id=t.id and pb.urutan=1 join core.dosen d on d.orang_id=pb.orang_id where m.nim='{NIM_ANI}' and t.jenis='tesis'")
    cek(r == "seminar_proposal|CAR|S2|Pemodelan Deformasi Uji Ani", "tesis baru dari respons TERBARU: seminar_proposal, CAR, S2 → " + r)
    r = sql(f"select string_agg(status, ',' order by waktu) from sipintas.pendaftaran where kunci_nim='{NIM_ANI}'")
    cek(r == "diabaikan,diproses", "respons lama digantikan, yang terbaru diproses → " + r)

    # --- 3. seminar tesis: memperbarui data proposal yang SAMA
    a.goto(BASE + "#/tesis/admin/pendaftaran?tahap=akhir"); wait_ready(a)
    tbl = a.inner_text("table.tabel-pendaftaran tbody")
    cek("Seminar Proposal → seminar tesis" in tbl and "Artikel: Judul Artikel Kenya" in tbl, "rencana: Seminar Proposal → seminar tesis; judul artikel tampil")
    ta_sebelum = sql(f"select t.id from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='{NIM_LAMA}' and t.jenis='tesis'")
    print("   proses:", proses_semua(a))
    r = sql(f"select t.id||'|'||t.status||'|'||t.judul_akhir||'|'||coalesce(pu.judul,'-') from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id=t.mahasiswa_id "
            f"left join sipintas.publikasi pu on pu.tugas_akhir_id=t.id and pu.ke=1 where m.nim='{NIM_LAMA}' and t.jenis='tesis'")
    cek(r == f"{ta_sebelum}|seminar_akhir|Judul Tesis Kenya (uji)|Judul Artikel Kenya (uji)",
        "tesis yang SAMA → seminar_akhir, judul tesis, judul artikel ke data publikasi")
    hasil = sql(f"select hasil from sipintas.pendaftaran where kunci_nim='{NIM_LAMA}'")
    cek("belum tercatat selesai" not in hasil and ("judul artikel" in hasil or "data publikasi 1 dicatat" in hasil), "hasil proses tanpa peringatan palsu: " + hasil)
    shot(a, "t02_proses_tesis")

    # --- 4. template CSV sederhana (tanpa waktu & Daftar Seminar) di tab proposal
    a.goto(BASE + "#/tesis/admin/pendaftaran?tahap=proposal"); wait_ready(a)
    cek(a.locator("a:has-text('Unduh template')").get_attribute("href").endswith("pendaftaran_tesis.csv"), "template CSV tesis")
    a.fill("textarea[aria-label='Tempel isi CSV']", f"nim;nama;email;dosen_pembimbing;judul_tesis\n{NIM_CITRA};Citra Uji;citra.uji@mail.ugm.ac.id;TAD;Judul Citra Uji")
    a.click("button:has-text('Periksa')"); a.wait_for_timeout(400)
    cek("1 respons siap dimasukkan" in a.inner_text(".sumber-pendaftaran"), "template sederhana terbaca (tanpa timestamp → hari ini)")
    a.click("button:has-text('Masukkan ke kotak masuk')"); toast_text(a); a.wait_for_timeout(600)
    r = sql(f"select p.tahap||'|'||d.kode_dosen||'|'||p.judul from sipintas.pendaftaran p join core.dosen d on d.orang_id=p.pembimbing_id where p.kunci_nim='{NIM_CITRA}'")
    cek(r == "proposal|TAD|Judul Citra Uji", "template: masuk tab proposal, pembimbing kode TAD → " + r)

    # --- 5. jadwal seminar proposal per mahasiswa (bukan per sesi)
    a.goto(BASE + "#/tesis/admin/jadwal?tahap=proposal"); wait_ready(a)
    cek(a.inner_text("h1").strip() == "Jadwal Seminar" and "tanggal" in a.inner_text("table.data thead").lower() and "ruang" in a.inner_text("table.data thead").lower(),
        "halaman Jadwal Seminar tesis: kolom tanggal/jam/ruang per mahasiswa")
    def isi_baris(nama, tgl_, m, s, ruang, ketua, anggota):
        a.fill(f"input[aria-label='Tanggal untuk {nama}']", tgl_); a.dispatch_event(f"input[aria-label='Tanggal untuk {nama}']", "change")
        a.fill(f"input[aria-label='Jam mulai untuk {nama}']", m); a.dispatch_event(f"input[aria-label='Jam mulai untuk {nama}']", "change")
        a.fill(f"input[aria-label='Jam selesai untuk {nama}']", s); a.dispatch_event(f"input[aria-label='Jam selesai untuk {nama}']", "change")
        a.fill(f"input[aria-label='Ruang untuk {nama}']", ruang); a.dispatch_event(f"input[aria-label='Ruang untuk {nama}']", "change")
        idk = lambda k: sql(f"select orang_id from core.dosen where kode_dosen='{k}'")
        a.select_option(f"select[aria-label='Ketua Tim Penguji untuk {nama}']", value=idk(ketua))
        a.select_option(f"select[aria-label='Anggota untuk {nama}']", value=idk(anggota))
    isi_baris("Ani Uji Proposal", "2026-12-01", "09:00", "11:00", "Ruang Sidang 1", "TAD", "HST")
    isi_baris("Budi Uji Proposal", "2026-12-02", "13:00", "15:00", "Ruang Lab CAGE", "IMA", "LSH")
    cek("minimal 6" not in a.inner_text("#app"), "tidak ada peringatan sesi ≥ 6 mahasiswa")
    a.click("button:has-text('Simpan jadwal 2')"); a.wait_for_selector("#dialog[open]"); a.click("#dialog .btn-primary")
    print("   toast:", toast_text(a)); wait_ready(a)
    def jadwal(nim, tahap):
        return sql(f"select u.tanggal||'|'||to_char(u.jam_mulai,'HH24:MI')||'-'||to_char(u.jam_selesai,'HH24:MI')||'|'||u.ruang||'|'||"
                   f"(select string_agg(g.peran||'='||d.kode_dosen, ',' order by g.peran) from sipintas.penguji g join core.dosen d on d.orang_id=g.orang_id where g.ujian_id=u.id) "
                   f"from sipintas.ujian u join sipintas.tugas_akhir t on t.id=u.tugas_akhir_id join core.mahasiswa m on m.orang_id=t.mahasiswa_id "
                   f"where m.nim='{nim}' and u.tahap='{tahap}' and t.jenis='tesis'")
    r = jadwal(NIM_ANI, "proposal")
    cek(r == "2026-12-01|09:00-11:00|Ruang Sidang 1|ketua=TAD,penguji1=HST,penguji2=CAR", "Ani: jadwal sendiri, Pembimbing CAR otomatis Penguji 2 → " + r)
    r = jadwal(NIM_BUDI, "proposal")
    cek(r == "2026-12-02|13:00-15:00|Ruang Lab CAGE|ketua=IMA,penguji1=LSH,penguji2=RAN", "Budi: jadwal berbeda di hari lain → " + r)
    shot(a, "t03_jadwal_per_mahasiswa")

    # --- 6. jadwal seminar tesis → ujian naskah publikasi ikut dibuat
    a.goto(BASE + "#/tesis/admin/jadwal?tahap=akhir"); wait_ready(a)
    isi_baris("Kenya Cita Ayudhia", "2026-12-04", "08:00", "10:00", "Ruang Sidang 2", "TAD", "HST")
    a.click("button:has-text('Simpan jadwal 1')"); a.wait_for_selector("#dialog[open]")
    cek("naskah publikasi dibuat otomatis" in a.inner_text("#dialog"), "dialog menyebut ujian naskah publikasi otomatis")
    a.click("#dialog .btn-primary"); print("   toast:", toast_text(a)); wait_ready(a)
    r1, r2 = jadwal(NIM_LAMA, "akhir"), jadwal(NIM_LAMA, "publikasi")
    cek(r1 == "2026-12-04|08:00-10:00|Ruang Sidang 2|ketua=TAD,penguji1=HST,penguji2=ABS" and r2.split("|")[0] == "2026-12-04" and r2.endswith("ketua=TAD,penguji1=HST,penguji2=ABS"),
        f"seminar tesis + naskah publikasi (jadwal & tim sama): {r1} / {r2}")

    # --- 7. penguji membuka naskah publikasi: judul artikel dari form; data publikasi tersimpan otomatis
    uid = sql(f"select u.id from sipintas.ujian u join sipintas.tugas_akhir t on t.id=u.tugas_akhir_id join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='{NIM_LAMA}' and u.tahap='publikasi'")
    d = page_as(br, "herisutanta@ugm.ac.id", "Heri Sutanta")
    d.goto(BASE + f"#/tesis/nilai/{uid}"); wait_ready(d)
    cek(d.locator("button:has-text('Simpan draf')").count() == 0, "naskah publikasi: dosen tanpa tombol Simpan draf")
    cek(d.input_value("input[placeholder='Judul artikel di naskah publikasi']") == "Judul Artikel Kenya (uji)", "judul artikel dari form tampil di data publikasi")
    kartu = d.locator(".card", has_text="Data publikasi")
    kartu.locator("select").nth(0).select_option("jurnal_sinta_3_4"); kartu.locator("select").nth(1).select_option("diterima")
    d.fill("input[placeholder='Nama jurnal / konferensi']", "Jurnal Geomatika Uji")
    d.fill("#skor-1", "82")
    d.wait_for_timeout(2800)
    r = sql(f"select p.jenis_publikasi||'|'||p.status_publikasi||'|'||p.nama_venue||'|'||(p.diubah_oleh is not null) from sipintas.publikasi p join sipintas.tugas_akhir t on t.id=p.tugas_akhir_id join core.mahasiswa m on m.orang_id=t.mahasiswa_id where m.nim='{NIM_LAMA}'")
    cek(r == "jurnal_sinta_3_4|diterima|Jurnal Geomatika Uji|true", "data publikasi tersimpan otomatis bersama draf nilai → " + r)
    r = sql(f"select p.dikunci||'|'||(select count(*) from sipintas.penilaian_item i where i.penilaian_id=p.id and i.skor is not null) from sipintas.penilaian p where p.ujian_id='{uid}' and p.peran='penguji1'")
    cek(r == "false|2", "draf nilai publikasi (butir 1 + saran butir 10) tersimpan, belum terkunci → " + r)
    d.reload(); wait_ready(d)
    cek(d.input_value("#skor-1") == "82" and d.input_value("input[placeholder='Nama jurnal / konferensi']") == "Jurnal Geomatika Uji", "isian pulih setelah muat ulang")
    shot(d, "t04_publikasi_otomatis")
    br.close()

# --- 8. sinkron sheet v1: data yang sudah disentuh v2 tidak ditimpa (konflik)
cek_sql = "/home/claude/v25/supabase/_impor_lokal/20_sinkron_tesis_cek.sql"
if os.path.exists(cek_sql):
    out = subprocess.run(["psql", "-h", "/tmp", "-p", "54329", "-U", "postgres", "-d", "t", "-At", "-F", "|", "-f", cek_sql], capture_output=True, text=True).stdout
    baris = [l for l in out.splitlines() if l.startswith(NIM_LAMA)]
    cek(baris and "|konflik|" in baris[0] and "konflik status" in baris[0], "sinkron sheet: tesis yang sudah diproses di v2 → konflik, tidak ditimpa: " + (baris[0] if baris else "-"))

errs = [e for e in errors if "404" not in e]
print("console errors:", errs[:5])
print("HASIL:", "LULUS" if not gagal and not errs else f"GAGAL {gagal} {errs[:3]}")
