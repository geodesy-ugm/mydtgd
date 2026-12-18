#!/usr/bin/env python3
"""Bangun _impor_lokal/16_impor_pesanruang.sql dari ekspor tabel lama Pesan Ruang.

Sumber: project Supabase pribadi lama (cpgnrpdyudoqktjuvfma), tabel public.pesanan_ruang.
Cara ekspor (di project LAMA): Table Editor → pesanan_ruang → tombol "Export" → "Export as CSV",
atau SQL Editor: select * from pesanan_ruang order by tanggal; → "Download CSV".
Simpan sebagai supabase/tools/data/pesanan_ruang.csv lalu jalankan:

    python3 supabase/tools/bangun_impor_pesanruang.py [path_csv] [--core core_emails.txt]

Kolom yang dikenali (nama tidak peka huruf besar; kolom lain diabaikan):
    order_id, hari, tanggal, waktu_mulai, waktu_selesai, acara, pic_kegiatan, jumlah_partisipan, ruang,
    email_pic, tipe_pesanan, cc, created_at (opsional), id (opsional)
Pemisah , atau ; (dideteksi otomatis). Tanggal YYYY-MM-DD atau DD/MM/YYYY.

Hasil:
  * _impor_lokal/16_impor_pesanruang.sql (data pribadi: email pemesan & CC — jangan di-upload ke server/Git)
    Aman dijalankan ulang: menghapus dulu baris sumber='impor' dan seri impor, lalu memasukkan ulang.
  * _impor_lokal/laporan_impor_pesanruang.md
  * _impor_lokal/16b_hapus_duplikat_pesanruang.sql (opsional: hapus bentrok lama yang merupakan duplikat persis)
Aturan:
  * Seri berulang/periodik dikelompokkan dari order_id "DTGD-<waktu>-<n>" (awalan sama = satu seri).
  * Ruang yang tidak dikenal → "Lainnya", nama ruang lama ditulis di depan nama acara (dilaporkan).
  * Baris yang bentrok dengan baris lain di sistem lama (ruang + tanggal + jam tumpang-tindih) tetap diimpor, tetapi
    baris yang lebih baru diberi tanda bentrok_lama=true (tidak dijaga constraint) dan muncul di Kelola → Bentrok lama.
  * Baris tanpa tanggal/jam valid, atau jam selesai ≤ jam mulai, dilewati (dilaporkan).
"""
import csv
import io
import re
import sys
import uuid
from collections import defaultdict, Counter
from datetime import date, datetime
from pathlib import Path

AKAR = Path(__file__).resolve().parents[1]
RUANG = ["RS.1", "RS.2", "RS.3", "RS. Lab SK", "Lab. Hidro", "Lab GGGF", "Lab CAGE", "Lab Foto", "Lab Geokom", "1.1",
         "III.1", "III.2", "III.3", "III.4", "III.5", "III.6", "III.7", "R. Pengurus", "R. Bersama", "Lainnya"]
TANPA_CEK = {"Lainnya"}
KUNCI_RUANG = {re.sub(r"[\s.]+", "", r).lower(): r for r in RUANG}
EMAIL_RE = re.compile(r"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$")
HARI = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"]


def q(s):
    if s is None:
        return "null"
    return "'" + str(s).replace("'", "''") + "'"


def arr(xs):
    if not xs:
        return "'{}'::text[]"
    return "array[" + ",".join(q(x) for x in xs) + "]::text[]"


def tgl(s):
    s = (s or "").strip()
    for f in ("%Y-%m-%d", "%d/%m/%Y", "%Y-%m-%dT%H:%M:%S", "%d-%m-%Y"):
        try:
            return datetime.strptime(s[:19] if "T" in s else s, f).date()
        except ValueError:
            pass
    return None


def jam(s):
    m = re.match(r"^\s*(\d{1,2})[:.](\d{2})", s or "")
    if not m:
        return None
    h, mi = int(m.group(1)), int(m.group(2))
    if h > 23 or mi > 59:
        return None
    return f"{h:02d}:{mi:02d}"


def menit(j):
    h, m = j.split(":")
    return int(h) * 60 + int(m)


def baca_csv(path):
    teks = Path(path).read_text(encoding="utf-8-sig")
    contoh = teks[:4096]
    delim = ";" if contoh.count(";") > contoh.count(",") else ","
    rd = csv.DictReader(io.StringIO(teks), delimiter=delim)
    rows = []
    for r in rd:
        rows.append({(k or "").strip().lower(): (v or "").strip() for k, v in r.items()})
    return rows


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    src = Path(args[0]) if args else AKAR / "tools" / "data" / "pesanan_ruang.csv"
    core = set()
    if "--core" in sys.argv:
        core = {l.strip().lower() for l in Path(sys.argv[sys.argv.index("--core") + 1]).read_text().splitlines() if l.strip()}
    rows = baca_csv(src)
    lap = {"lewat": [], "ruang_lain": Counter(), "email_cc_salah": Counter(), "ganda": 0}
    data, seen = [], set()
    for i, r in enumerate(rows, start=2):
        kode = r.get("order_id") or f"LAMA-{r.get('id') or i}"
        if kode in seen:
            lap["ganda"] += 1
            continue
        seen.add(kode)
        t = tgl(r.get("tanggal"))
        m, s = jam(r.get("waktu_mulai")), jam(r.get("waktu_selesai"))
        if not t or not m or not s:
            lap["lewat"].append((i, kode, "tanggal/jam tidak valid", f"{r.get('tanggal')} {r.get('waktu_mulai')}-{r.get('waktu_selesai')}"))
            continue
        if menit(s) <= menit(m):
            lap["lewat"].append((i, kode, "jam selesai ≤ jam mulai", f"{t} {m}-{s} {r.get('ruang')}"))
            continue
        acara = r.get("acara") or "(tanpa nama acara)"
        ruang_asli = r.get("ruang") or ""
        ruang = KUNCI_RUANG.get(re.sub(r"[\s.]+", "", ruang_asli).lower())
        if not ruang:
            lap["ruang_lain"][ruang_asli or "(kosong)"] += 1
            ruang = "Lainnya"
            if ruang_asli:
                acara = f"[{ruang_asli}] {acara}"
        email = (r.get("email_pic") or "").lower() or None
        if email and not EMAIL_RE.match(email):
            email = None
        cc = []
        for e in re.split(r"[,;\s]+", r.get("cc") or ""):
            e = e.strip().lower()
            if not e:
                continue
            if EMAIL_RE.match(e):
                if e not in cc and e != email:
                    cc.append(e)
            else:
                lap["email_cc_salah"][e] += 1
        tipe = (r.get("tipe_pesanan") or "harian").lower()
        if tipe not in ("harian", "berulang", "periodik"):
            tipe = "harian"
        try:
            peserta = int(float(r.get("jumlah_partisipan"))) if r.get("jumlah_partisipan") else None
            if peserta is not None and not (0 <= peserta <= 100000):
                peserta = None
        except ValueError:
            peserta = None
        created = r.get("created_at") or None
        # urutan "siapa duluan" untuk bentrok lama: waktu pemesanan dari order_id (DTGD-<epoch ms>…) lebih tepat daripada
        # created_at (sebagian besar baris dibuat serentak saat migrasi ke Supabase lama, 22 Agu 2026)
        m_ts = re.match(r"^DTGD-(\d{12,14})", kode)
        data.append(dict(kode=kode, tanggal=t, mulai=m, selesai=s, ruang=ruang, acara=acara[:500],
                         pic=(r.get("pic_kegiatan") or email or "-")[:150], peserta=peserta, email=email, cc=cc,
                         tipe=tipe, created=created, urut=(int(m_ts.group(1)) if m_ts else 10**15, created or "", kode, i)))

    # seri
    seri = {}
    for d in data:
        mm = re.match(r"^(DTGD-\d+)-\d+$", d["kode"])
        if d["tipe"] in ("berulang", "periodik") and mm:
            d["seri_kunci"] = mm.group(1)
    grup = defaultdict(list)
    for d in data:
        if d.get("seri_kunci"):
            grup[d["seri_kunci"]].append(d)
    for k, xs in grup.items():
        if len(xs) < 2:
            xs[0]["seri_kunci"] = None
            continue
        sid = str(uuid.uuid5(uuid.NAMESPACE_URL, "pesanruang-seri:" + k))
        mode = Counter(x["tipe"] for x in xs).most_common(1)[0][0]
        hari = sorted({(x["tanggal"].isoweekday() % 7) for x in xs}) if mode == "berulang" else []
        seri[k] = dict(id=sid, mode=mode, awal=min(x["tanggal"] for x in xs), akhir=max(x["tanggal"] for x in xs), hari=hari)
        for x in xs:
            x["seri_id"] = sid

    # bentrok lama: per ruang+tanggal, yang lebih baru ditandai
    per = defaultdict(list)
    for d in data:
        d["bentrok"] = False
        if d["ruang"] not in TANPA_CEK:
            per[(d["ruang"], d["tanggal"])].append(d)
    pasangan = []
    for xs in per.values():
        xs.sort(key=lambda x: x["urut"])
        dijaga = []
        for x in xs:
            lawan = next((y for y in dijaga if menit(x["mulai"]) < menit(y["selesai"]) and menit(x["selesai"]) > menit(y["mulai"])), None)
            if lawan:
                x["bentrok"] = True
                pasangan.append((x, lawan))
            else:
                dijaga.append(x)

    # SQL
    out = AKAR / "_impor_lokal" / "16_impor_pesanruang.sql"
    out.parent.mkdir(exist_ok=True)
    L = ["-- Impor Pesan Ruang dari project Supabase lama (dibuat tools/bangun_impor_pesanruang.py).",
         f"-- Sumber: {src.name} · {len(rows)} baris CSV → {len(data)} agenda, {len(seri)} seri. DATA PRIBADI: jangan di-upload.",
         "-- Jalankan di SQL Editor project mydtgd-core SETELAH migrasi 20261123000200_pesanruang.sql. Aman dijalankan ulang.",
         "begin;",
         "delete from pesanruang.pesanan where sumber = 'impor';",
         "delete from pesanruang.seri s where s.kode_lama is not null and not exists (select 1 from pesanruang.pesanan p where p.seri_id = s.id);"]
    if seri:
        L.append("insert into pesanruang.seri (id, mode, tanggal_awal, tanggal_akhir, hari_ulang, kode_lama) values")
        L.append(",\n".join(f"  ({q(v['id'])}, {q(v['mode'])}, {q(v['awal'])}, {q(v['akhir'])}, '{{{','.join(map(str, v['hari']))}}}'::smallint[], {q(k)})"
                            for k, v in sorted(seri.items())) + ";")
    for i in range(0, len(data), 400):
        blok = data[i:i + 400]
        L.append("insert into pesanruang.pesanan (kode_lama, seri_id, tipe, tanggal, mulai, selesai, ruang_kode, acara, pic, peserta,\n"
                 "  pemilik_id, email_pemilik, cc, bentrok_lama, sumber, dibuat_oleh, created_at)\n"
                 "select v.kode, v.seri::uuid, v.tipe, v.tgl::date, v.mulai::time, v.selesai::time, v.ruang, v.acara, v.pic, v.peserta,\n"
                 "  o.id, v.email, v.cc, v.bl, 'impor', o.id, coalesce(v.dibuat::timestamptz, now())\n"
                 "from (values")
        L.append(",\n".join(
            f"  ({q(d['kode'])}, {q(d.get('seri_id'))}, {q(d['tipe'] if d.get('seri_id') else 'harian')}, {q(d['tanggal'])}, {q(d['mulai'])}, {q(d['selesai'])}, "
            f"{q(d['ruang'])}, {q(d['acara'])}, {q(d['pic'])}, {d['peserta'] if d['peserta'] is not None else 'null::int'}, {q(d['email'])}, "
            f"{arr(d['cc'])}, {'true' if d['bentrok'] else 'false'}, {q(d['created'])})" for d in blok))
        L.append(") v(kode, seri, tipe, tgl, mulai, selesai, ruang, acara, pic, peserta, email, cc, bl, dibuat)\n"
                 "left join core.orang o on o.email = v.email;")
    L.append("commit;")
    L.append("select (select count(*) from pesanruang.pesanan where sumber = 'impor') as agenda_impor,\n"
             "       (select count(*) from pesanruang.seri where kode_lama is not null) as seri_impor,\n"
             "       (select count(*) from pesanruang.pesanan where sumber = 'impor' and bentrok_lama) as bentrok_lama,\n"
             "       (select count(*) from pesanruang.pesanan where sumber = 'impor' and pemilik_id is null) as pemilik_tidak_terdaftar;")
    out.write_text("\n".join(L) + "\n", encoding="utf-8")

    # duplikat persis (acara + jam sama di ruang & tanggal yang sama) = kemungkinan klik ganda / input dua kali di sistem lama
    persis = [(x, y) for x, y in pasangan if x["acara"] == y["acara"] and x["mulai"] == y["mulai"] and x["selesai"] == y["selesai"]]
    beda = [(x, y) for x, y in pasangan if (x, y) not in persis]
    out_b = AKAR / "_impor_lokal" / "16b_hapus_duplikat_pesanruang.sql"
    out_b.write_text(
        "-- OPSIONAL (jalankan SETELAH 16_impor_pesanruang.sql): hapus agenda impor yang menjadi DUPLIKAT PERSIS agenda lain\n"
        "-- (ruang, tanggal, jam mulai-selesai, dan nama acara sama) — sisa input ganda di sistem lama. Bentrok yang berbeda acara\n"
        f"-- TIDAK disentuh (rapikan lewat Kelola → Bentrok data lama). Perkiraan: {len(persis)} baris. Aman dijalankan ulang.\n"
        "begin;\n"
        "with hapus as (\n"
        "  delete from pesanruang.pesanan p\n"
        "  where p.sumber = 'impor' and p.bentrok_lama\n"
        "    and exists (select 1 from pesanruang.pesanan q where q.id <> p.id and not q.bentrok_lama and q.ruang_kode = p.ruang_kode\n"
        "                and q.tanggal = p.tanggal and q.mulai = p.mulai and q.selesai = p.selesai and q.acara = p.acara)\n"
        "  returning p.seri_id)\n"
        "select count(*) as duplikat_dihapus from hapus;\n"
        "delete from pesanruang.seri s where s.kode_lama is not null and not exists (select 1 from pesanruang.pesanan p where p.seri_id = s.id);\n"
        "commit;\n"
        "select count(*) as bentrok_lama_tersisa from pesanruang.pesanan where bentrok_lama;\n", encoding="utf-8")

    # laporan
    tipe = Counter(d["tipe"] if d.get("seri_id") else "harian" for d in data)
    per_ruang = Counter(d["ruang"] for d in data)
    tahun = Counter(d["tanggal"].year for d in data)
    pemesan = Counter(d["email"] or "(kosong)" for d in data)
    R = [f"# Laporan impor Pesan Ruang ({date.today().isoformat()})", "",
         f"Sumber: `{src.name}` — {len(rows)} baris CSV.", "",
         f"* Diimpor: **{len(data)} agenda**, {len(seri)} seri berulang/periodik; order_id ganda dilewati: {lap['ganda']}.",
         f"* Per tipe: " + ", ".join(f"{k} {v}" for k, v in tipe.most_common()),
         f"* Per tahun: " + ", ".join(f"{k}: {v}" for k, v in sorted(tahun.items())),
         f"* Bentrok di sistem lama (ditandai `bentrok_lama`, tetap tampil): **{len(pasangan)}** — {len(persis)} duplikat persis "
         f"(acara & jam sama; bisa dihapus dengan `16b_hapus_duplikat_pesanruang.sql`), {len(beda)} bentrok berbeda acara",
         f"* Baris dilewati: {len(lap['lewat'])}", ""]
    R += ["## Per ruang", "", "| Ruang | Agenda |", "|---|---:|"] + [f"| {k} | {v} |" for k, v in per_ruang.most_common()] + [""]
    R += ["## Pemesan (20 terbanyak)", "", "| Email | Agenda | Terdaftar di core? |", "|---|---:|---|"]
    for e, n in pemesan.most_common(20):
        R.append(f"| {e} | {n} | {'ya' if e in core else ('?' if not core else 'TIDAK')} |")
    R.append("")
    if core:
        luar = sorted({d["email"] for d in data if d["email"] and d["email"] not in core})
        R += ["## Pemesan yang tidak ada di core.orang", "",
              "Agenda mereka tetap diimpor (pemilik dicocokkan lewat email bila kelak terdaftar); saat ini hanya admin yang bisa mengubahnya.", ""]
        R += [f"* {e}" for e in luar] + [""]
    if lap["ruang_lain"]:
        R += ["## Ruang tidak dikenal → Lainnya", ""] + [f"* `{k}`: {v}" for k, v in lap["ruang_lain"].most_common()] + [""]
    if lap["email_cc_salah"]:
        R += ["## Isian CC bukan email (dibuang)", ""] + [f"* `{k}`: {v}" for k, v in lap["email_cc_salah"].most_common(30)] + [""]
    for judul, daftar, ket in (("Bentrok lama — berbeda acara", beda, "Perlu dicek admin (Kelola → Bentrok data lama menampilkan yang ≥ 30 hari lalu)."),
                               ("Bentrok lama — duplikat persis", persis, "Acara & jam sama persis: sisa input ganda. Hapus dengan `16b_hapus_duplikat_pesanruang.sql` (opsional).")):
        if not daftar:
            continue
        R += [f"## {judul}", "", ket, "", "| Tanggal | Ruang | Agenda (ditandai) · pemesan | Bentrok dengan · pemesan |", "|---|---|---|---|"]
        for x, y in sorted(daftar, key=lambda p: (p[0]["tanggal"], p[0]["ruang"]))[:200]:
            R.append(f"| {x['tanggal']} | {x['ruang']} | {x['mulai']}–{x['selesai']} {x['acara'][:50]} · {x['email'] or '-'} | "
                     f"{y['mulai']}–{y['selesai']} {y['acara'][:50]} · {y['email'] or '-'} |")
        R.append("")
    if lap["lewat"]:
        R += ["## Baris dilewati", "", "| Baris CSV | order_id | Alasan | Isi |", "|---:|---|---|---|"]
        R += [f"| {a} | {b} | {c} | {d} |" for a, b, c, d in lap["lewat"][:200]] + [""]
    (AKAR / "_impor_lokal" / "laporan_impor_pesanruang.md").write_text("\n".join(R) + "\n", encoding="utf-8")
    print(f"OK: {len(data)} agenda, {len(seri)} seri, {len(pasangan)} bentrok lama, {len(lap['lewat'])} dilewati → {out}")


if __name__ == "__main__":
    main()
