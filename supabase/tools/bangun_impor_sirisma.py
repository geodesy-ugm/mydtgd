#!/usr/bin/env python3
"""Bangun SQL impor SIRISMA dari spreadsheet lama (folder Drive SIRISMA).

Masukan (disalin dari Google Sheets 22 Nov 2026):
  tools/data/sirisma_artikel.json  — "Database RISMA" Sheet1 (48 artikel; kolom timeline per indeks kolom)
  tools/data/sirisma_hub.json      — "Database Jurnal DTGD" sheet Jurnal (144) & Prosiding (8) + "Database Publikasi
                                     Geodesi" sheet DataSintaProdi (23 prodi; skor dasar S1/S2/S3 UGM)
Keluaran: migrations/20261122001300_impor_sirisma.sql (+ ringkasan di stdout, JSON pemeriksaan di /tmp/sirisma_impor.json)

Aturan impor artikel:
  * Record ID → artikel.kode_lama (unik; baris yang sudah ada TIDAK ditimpa → aman dijalankan ulang).
  * Rencana Submit Jurnal/Prosiding/Buku → tipe; Target Indeksasi → kode sirisma.indeksasi
    (Q1–Q4, Non-Q, Sinta 1–6, Non-Sinta, Internasional/Nasional (prosiding), Buku Ajar/Referensi/Monograf).
  * Status Terkini → kode status_ref per tipe (buku memakai alur prosiding tanpa "Presented").
  * Daftar Penulis "CLV, RAN*" → penulis dosen (kode → core.dosen; * = corresponding author). Kode lama yang berbeda
    dengan core: MAA → IMA (I Made Andi Arsana), MSF → MFN (Maritsa).  Mahasiswa (NIU) → core.mahasiswa (bila tidak
    ditemukan: penulis mahasiswa dengan NIU saja).  Penulis Luar "a|b" + Afiliasi "x|y" → penulis eksternal ("-" → kosong).
  * Urutan penulis lama TIDAK tersimpan (hanya kode internal, NIU, dan nama luar di kolom terpisah). Urutan impor:
    dosen (sesuai daftar) → mahasiswa → eksternal; untuk sumber "SIPINTAS/ Skripsi": mahasiswa dulu (penulis pertama).
    Artikel dengan >1 penulis ditandai urutan_dicek = false → lencana "Periksa urutan penulis" untuk pemilik.
  * Email PIC → pemilik bila dosen; bila bukan dosen (THL pengisi: rakha, krishna) → corresponding author internal,
    selain itu dosen pertama. Email asli disimpan di dicatat_oleh.
  * Kolom timeline (Tgl Draft … Tgl Published) → sirisma.riwayat (hanya kolom yang sesuai tipe artikel). Bila status
    terkini tidak punya tanggal → tanggal input. Published: tanggal_terbit = Tgl Published (atau tanggal terakhir).
  * Sumber "SIPINTAS/ Skripsi" → sumber 'skripsi' + tugas_akhir_id = skripsi mahasiswa tsb (bila ada). Artikel ber-sumber
    SIRISMA/kosong yang judulnya SAMA dengan judul skripsi/tesis mahasiswa penulisnya juga ditautkan (endorse lama tanpa label;
    No 2 "Evaluasi Akurasi Pemantauan Deformasi Vertikal … PT Adaro" = skripsi NIU 498584).
  * Kolom Estimasi Skor SINTA TIDAK diimpor (dihitung ulang dari sirisma.indeksasi + peran tiap dosen).
  * Judul diawali penomoran ("11.<tab>Analysis …") dibersihkan.
"""
import json, os, re, sys
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
SRC_A = os.path.join(HERE, "data", "sirisma_artikel.json")
SRC_H = os.path.join(HERE, "data", "sirisma_hub.json")
OUT = os.path.join(HERE, "..", "migrations", "20261122001300_impor_sirisma.sql")
DUMP = os.environ.get("SIRISMA_DUMP", "/tmp/sirisma_impor.json")

TIPE = {"Jurnal": "jurnal", "Prosiding": "prosiding", "Buku": "buku"}
INDEKS = {
    "Q1": "q1", "Q2": "q2", "Q3": "q3", "Q4": "q4", "Non-Q": "non_q",
    "Sinta 1": "sinta1", "Sinta 2": "sinta2", "Sinta 3": "sinta3", "Sinta 4": "sinta4", "Sinta 5": "sinta5", "Sinta 6": "sinta6",
    "Non-Sinta": "non_sinta", "Internasional": "pros_int", "Prosiding Internasional": "pros_int",
    "Nasional": "pros_nas", "Prosiding Nasional": "pros_nas",
    "Buku Ajar": "buku_ajar", "Buku Referensi": "buku_referensi", "Buku Monograf": "buku_monograf",
}
TIPE_INDEKS = {"q1": "jurnal", "q2": "jurnal", "q3": "jurnal", "q4": "jurnal", "non_q": "jurnal", "sinta1": "jurnal", "sinta2": "jurnal",
               "sinta3": "jurnal", "sinta4": "jurnal", "sinta5": "jurnal", "sinta6": "jurnal", "non_sinta": "jurnal",
               "pros_int": "prosiding", "pros_nas": "prosiding", "buku_ajar": "buku", "buku_referensi": "buku", "buku_monograf": "buku"}
STATUS = {
    "jurnal": {"Draft": "draft", "Draft Ready": "draft_ready", "Submitted": "submitted", "On Review Round 1": "review1",
               "Revision Round 1": "revisi1", "Revision Round 1 Submitted": "revisi1_submit", "On Review Round 2": "review2",
               "Revision Round 2": "revisi2", "Revision Round 2 Submitted": "revisi2_submit", "Accepted": "accepted",
               "Copyediting/ Proofread": "proofread", "Published": "published"},
    "prosiding": {"Draft": "draft", "Draft Ready": "draft_ready", "Submitted": "submitted", "On Review": "review", "Revision": "revisi",
                  "Revision Submitted": "revisi_submit", "Accepted": "accepted", "Presented": "presented", "Published": "published"},
}
STATUS["buku"] = {k: v for k, v in STATUS["prosiding"].items() if v != "presented"}
# indeks kolom timeline (0-based) → kode status
TL_JURNAL = dict(zip(range(15, 27), ["draft", "draft_ready", "submitted", "review1", "revisi1", "revisi1_submit", "review2",
                                      "revisi2", "revisi2_submit", "accepted", "proofread", "published"]))
TL_PROS = dict(zip(range(27, 36), ["draft", "draft_ready", "submitted", "review", "revisi", "revisi_submit", "accepted",
                                    "presented", "published"]))
ALIAS_KODE = {"MAA": "IMA", "MSF": "MFN"}
SUMBER = {"": "sirisma", "SIRISMA": "sirisma", "SIPINTAS/ Skripsi": "skripsi", "SIPINTAS/ Tesis": "tesis"}


def ts(s):
    """'21/04/2026 08:13:58' / '02/06/2026 9:52:04' → '2026-04-21 08:13:58+07'."""
    s = (s or "").strip()
    if not s:
        return None
    d = datetime.strptime(s, "%d/%m/%Y %H:%M:%S")
    return d.strftime("%Y-%m-%d %H:%M:%S") + "+07"


def bersih(s):
    s = re.sub(r"\s+", " ", (s or "").replace("\t", " ")).strip()
    return s


def daftar(s, sep):
    return [bersih(x) for x in (s or "").split(sep) if bersih(x)]


def artikel(r, catatan):
    tipe = TIPE[r["tipe"]]
    ind = INDEKS[r["indeks"]]
    if TIPE_INDEKS[ind] != tipe:
        raise SystemExit(f"No {r['no']}: indeksasi {r['indeks']} tidak cocok dengan tipe {tipe}")
    st = STATUS[tipe].get(r["status"])
    if not st:
        raise SystemExit(f"No {r['no']}: status {r['status']!r} tidak dikenal untuk {tipe}")
    judul = bersih(r["judul"])
    judul2 = re.sub(r"^\d{1,3}\.\s+", "", judul)
    if judul2 != judul:
        catatan.append(f"No {r['no']}: penomoran di awal judul dihapus ({judul[:12]!r}…)")
    sumber = SUMBER[r["sumber"].strip()]
    dibuat = ts(r["tgl"])

    # penulis
    dosen = []
    for k in daftar(r["penulis"], ","):
        kor = k.endswith("*")
        kode = k.rstrip("*").strip().upper()
        if kode in ALIAS_KODE:
            catatan.append(f"No {r['no']}: kode {kode} → {ALIAS_KODE[kode]}")
            kode = ALIAS_KODE[kode]
        dosen.append({"jenis": "dosen", "kode": kode, "korespondensi": kor})
    mhs = [{"jenis": "mahasiswa", "niu": n} for n in daftar(r["mhs"], ",")]
    nama_l, afil_l = daftar(r["luar"], "|"), (r["afil"] or "").split("|")
    if r["afil"] and len(afil_l) != len(nama_l):
        catatan.append(f"No {r['no']}: jumlah afiliasi ({len(afil_l)}) ≠ jumlah penulis luar ({len(nama_l)})")
    luar = []
    for i, n in enumerate(nama_l):
        a = bersih(afil_l[i]) if i < len(afil_l) else ""
        luar.append({"jenis": "eksternal", "nama": n, "afiliasi": None if a in ("", "-") else a})
    penulis = (mhs + dosen + luar) if sumber in ("skripsi", "tesis") else (dosen + mhs + luar)

    # riwayat
    peta = TL_JURNAL if tipe == "jurnal" else TL_PROS
    riw = []
    for kol, tgl in (r.get("tl") or {}).items():
        kol = int(kol)
        if kol not in peta:
            catatan.append(f"No {r['no']}: tanggal di kolom timeline tipe lain diabaikan ({kol}: {tgl})")
            continue
        kd = peta[kol]
        if tipe == "buku" and kd == "presented":
            continue
        riw.append({"status": kd, "tanggal": ts(tgl)})
    riw.sort(key=lambda x: x["tanggal"])
    if not any(x["status"] == st for x in riw):
        riw.append({"status": st, "tanggal": dibuat})
        riw.sort(key=lambda x: x["tanggal"])
    terbit = None
    if st == "published":
        pub = [x["tanggal"] for x in riw if x["status"] == "published"]
        terbit = (pub[-1] if pub else riw[-1]["tanggal"])[:10]
    # status terkini terakhir di riwayat: bila tanggal status terkini lebih awal dari status lain, catat
    if riw[-1]["status"] != st:
        catatan.append(f"No {r['no']}: status terkini {r['status']} lebih awal dari tanggal timeline lain (riwayat dipertahankan)")

    return {
        "kode_lama": r["id"], "no": r["no"], "judul": judul2, "tipe": tipe, "indeksasi": ind,
        "venue": bersih(r["venue"]) or None, "tahun_target": int(r["tahun"]), "status": st,
        "url_publikasi": bersih(r["url"]) or None, "tanggal_terbit": terbit, "catatan": (r["catatan"] or "").strip() or None,
        "sumber": sumber, "dicatat_oleh": r["email"].strip().lower(), "created_at": dibuat,
        "urutan_dicek": len(penulis) <= 1, "penulis": penulis, "riwayat": riw, "skor_lama": r.get("skor") or None,
    }


def angka(s):
    s = (s or "").strip().replace(",", ".")
    try:
        return float(s) if s not in ("", "-") else None
    except ValueError:
        return None


def jurnal(r):
    ind, sjr, nama, negara, pub, h, bayar, apc, k, l = r
    url, cat = None, []
    for v in (k, l):
        v = (v or "").strip()
        if not v:
            continue
        if re.match(r"^https?://\S+$", v) and not url:
            url = v
        else:
            cat.append(v)
    return {"indeksasi": ind.strip() or None, "sjr": angka(sjr), "nama": bersih(nama), "negara": bersih(negara) or None,
            "publisher": bersih(pub) or None, "h_index": int(h) if (h or "").strip().isdigit() else None,
            "pembayaran": bersih(bayar) or None, "apc": bersih(apc) or None, "url": url, "catatan": "; ".join(cat) or None}


def main():
    A = json.load(open(SRC_A, encoding="utf-8"))["baris"]
    H = json.load(open(SRC_H, encoding="utf-8"))
    catatan = []
    art = [artikel(r, catatan) for r in A]
    jur = [jurnal(r) for r in H["jurnal"]]
    kon = [{"lingkup": r[0], "batas_akhir": r[1] or None, "nama": bersih(r[2]), "negara": bersih(r[3]) or None,
            "publisher": bersih(r[4]) or None, "biaya": bersih(r[5]) or None, "url": r[6].strip() or None} for r in H["konferensi"]]
    sin = [{"universitas": r[0], "prodi": r[1], "jenjang": r[2], "skor_overall": r[3], "skor_3yr": r[4], "produktivitas": r[5],
            "produktivitas_3yr": r[6], "url": r[7]} for r in H["sinta_prodi"]]
    judul = {}
    for a in art:
        judul.setdefault(a["judul"].lower(), []).append(a["no"])
    for j, nos in judul.items():
        if len(nos) > 1:
            catatan.append(f"Judul sama di No {', '.join(map(str, nos))} — kemungkinan duplikat (dibiarkan; pemilik dapat menghapus salah satu)")

    data = {"artikel": art, "jurnal": jur, "konferensi": kon, "sinta_prodi": sin}
    payload = json.dumps(data, ensure_ascii=False)
    assert "$sirisma$" not in payload
    sql = f"""-- MyDTGD v2.0 — SIRISMA · impor dari spreadsheet lama (dibuat otomatis oleh tools/bangun_impor_sirisma.py)
-- Sumber: "Database RISMA" ({len(art)} artikel), "Database Jurnal DTGD" (Jurnal {len(jur)}, Prosiding {len(kon)}),
--         "Database Publikasi Geodesi" sheet DataSintaProdi ({len(sin)} prodi).
-- Jalankan SETELAH 20261122001200_sirisma.sql. Aman dijalankan ulang: artikel yang sudah ada (kode_lama sama) tidak
-- ditimpa; jurnal & konferensi hanya diimpor bila tabelnya masih kosong; skor prodi yang sudah ada tidak ditimpa.
-- Kode dosen/NIU/email yang tidak dikenal dilaporkan sebagai NOTICE (lihat tab Messages di SQL Editor).
begin;
select set_config('sirisma.impor', 'on', true);

do $impor$
declare
  d      jsonb := $sirisma${payload}$sirisma$::jsonb;
  r      jsonb;
  p      jsonb;
  v_id   uuid;
  v_org  uuid;
  v_ta   uuid;
  v_sumber text;
  v_pem  uuid;
  v_i    int;
  v_nama text;
  v_n    int := 0;
  v_lewat int := 0;
begin
  -- ===== artikel
  for r in select value from jsonb_array_elements(d -> 'artikel') loop
    if exists (select 1 from sirisma.artikel a where a.kode_lama = r ->> 'kode_lama') then
      v_lewat := v_lewat + 1; continue;
    end if;
    v_ta := null; v_sumber := null;
    if r ->> 'sumber' in ('skripsi','tesis') then
      select t.id into v_ta
      from jsonb_array_elements(r -> 'penulis') x
      join core.mahasiswa m on m.niu = x.value ->> 'niu'
      join sipintas.tugas_akhir t on t.mahasiswa_id = m.orang_id and t.jenis = r ->> 'sumber'
      where x.value ->> 'jenis' = 'mahasiswa' and not exists (select 1 from sirisma.artikel a where a.tugas_akhir_id = t.id)
      limit 1;
      if v_ta is null then raise notice 'SIRISMA No %: % mahasiswa tidak ditemukan di SIPINTAS — artikel tidak ditautkan.', r ->> 'no', r ->> 'sumber'; end if;
    elsif jsonb_path_exists(r -> 'penulis', '$[*] ? (@.jenis == "mahasiswa")') then
      -- artikel "SIRISMA" yang judulnya sama dengan judul skripsi/tesis mahasiswa penulisnya = endorse lama tanpa label
      select t.id, t.jenis into v_ta, v_sumber
      from jsonb_array_elements(r -> 'penulis') x
      join core.mahasiswa m on m.niu = x.value ->> 'niu'
      join sipintas.tugas_akhir t on t.mahasiswa_id = m.orang_id and t.jenis in ('skripsi','tesis')
      where x.value ->> 'jenis' = 'mahasiswa'
        and lower(regexp_replace(r ->> 'judul', '\\W', '', 'g')) in (lower(regexp_replace(coalesce(t.judul_akhir, ''), '\\W', '', 'g')),
                                                                   lower(regexp_replace(coalesce(t.judul_proposal, ''), '\\W', '', 'g')))
        and not exists (select 1 from sirisma.artikel a where a.tugas_akhir_id = t.id)
      limit 1;
      if v_ta is not null then
        raise notice 'SIRISMA No %: judul sama dengan % mahasiswa penulis — ditautkan sebagai endorse %.', r ->> 'no', v_sumber, v_sumber;
      end if;
    end if;
    -- pemilik: pengisi bila dosen; selain itu corresponding author internal; selain itu dosen pertama
    v_pem := null;
    select o.id into v_pem from core.orang o join core.dosen d2 on d2.orang_id = o.id where o.email = r ->> 'dicatat_oleh';
    if v_pem is null then
      select d2.orang_id into v_pem
      from jsonb_array_elements(r -> 'penulis') with ordinality x(value, n)
      join core.dosen d2 on d2.kode_dosen = x.value ->> 'kode'
      where x.value ->> 'jenis' = 'dosen'
      order by coalesce((x.value ->> 'korespondensi')::boolean, false) desc, x.n limit 1;
    end if;
    insert into sirisma.artikel (kode_lama, judul, tipe, indeksasi, venue, tahun_target, status, url_publikasi, tanggal_terbit,
                                 catatan, sumber, tugas_akhir_id, dicatat_oleh, urutan_dicek, pemilik_id, dibuat_oleh, created_at, updated_at)
    values (r ->> 'kode_lama', r ->> 'judul', r ->> 'tipe', r ->> 'indeksasi', r ->> 'venue', (r ->> 'tahun_target')::smallint,
            r ->> 'status', r ->> 'url_publikasi', (r ->> 'tanggal_terbit')::date, r ->> 'catatan', coalesce(v_sumber, r ->> 'sumber'), v_ta,
            r ->> 'dicatat_oleh', (r ->> 'urutan_dicek')::boolean, v_pem, v_pem, (r ->> 'created_at')::timestamptz,
            (select max((x.value ->> 'tanggal')::timestamptz) from jsonb_array_elements(r -> 'riwayat') x))
    returning id into v_id;
    v_i := 0;
    for p in select value from jsonb_array_elements(r -> 'penulis') loop
      v_i := v_i + 1;
      if p ->> 'jenis' = 'dosen' then
        select d2.orang_id, o.nama into v_org, v_nama from core.dosen d2 join core.orang o on o.id = d2.orang_id
        where d2.kode_dosen = p ->> 'kode';
        if v_org is null then
          raise notice 'SIRISMA No %: kode dosen % tidak dikenal — dicatat sebagai penulis eksternal.', r ->> 'no', p ->> 'kode';
          insert into sirisma.penulis (artikel_id, urutan, jenis, nama, afiliasi)
          values (v_id, v_i, 'eksternal', 'Kode ' || (p ->> 'kode'), 'Departemen Teknik Geodesi FT UGM');
        elsif exists (select 1 from sirisma.penulis x where x.artikel_id = v_id and x.orang_id = v_org) then
          v_i := v_i - 1;
        else
          insert into sirisma.penulis (artikel_id, urutan, jenis, orang_id, nama, korespondensi)
          values (v_id, v_i, 'dosen', v_org, v_nama, coalesce((p ->> 'korespondensi')::boolean, false));
        end if;
      elsif p ->> 'jenis' = 'mahasiswa' then
        select m.orang_id, o.nama into v_org, v_nama from core.mahasiswa m join core.orang o on o.id = m.orang_id
        where m.niu = p ->> 'niu' order by m.angkatan desc nulls last limit 1;
        if v_org is null then
          raise notice 'SIRISMA No %: NIU % tidak ada di core.mahasiswa — disimpan dengan NIU saja.', r ->> 'no', p ->> 'niu';
          insert into sirisma.penulis (artikel_id, urutan, jenis, niu, nama) values (v_id, v_i, 'mahasiswa', p ->> 'niu', 'Mahasiswa NIU ' || (p ->> 'niu'));
        elsif exists (select 1 from sirisma.penulis x where x.artikel_id = v_id and x.orang_id = v_org) then
          v_i := v_i - 1;
        else
          insert into sirisma.penulis (artikel_id, urutan, jenis, orang_id, nama) values (v_id, v_i, 'mahasiswa', v_org, v_nama);
        end if;
      else
        insert into sirisma.penulis (artikel_id, urutan, jenis, nama, afiliasi) values (v_id, v_i, 'eksternal', p ->> 'nama', p ->> 'afiliasi');
      end if;
    end loop;
    insert into sirisma.riwayat (artikel_id, status, tanggal, sumber)
    select v_id, x.value ->> 'status', (x.value ->> 'tanggal')::timestamptz, 'impor_sheet' from jsonb_array_elements(r -> 'riwayat') x;
    v_n := v_n + 1;
  end loop;
  raise notice 'SIRISMA: % artikel diimpor, % sudah ada (dilewati).', v_n, v_lewat;

  -- ===== Jurnal & Event Hub (hanya bila masih kosong)
  if not exists (select 1 from sirisma.jurnal) then
    insert into sirisma.jurnal (lingkup, indeksasi, sjr, h_index, nama, negara, publisher, pembayaran, apc, url, catatan)
    select 'Internasional', x.value ->> 'indeksasi', (x.value ->> 'sjr')::numeric, (x.value ->> 'h_index')::int, x.value ->> 'nama',
           x.value ->> 'negara', x.value ->> 'publisher', x.value ->> 'pembayaran', x.value ->> 'apc', x.value ->> 'url', x.value ->> 'catatan'
    from jsonb_array_elements(d -> 'jurnal') with ordinality x(value, n) order by x.n;
  end if;
  if not exists (select 1 from sirisma.konferensi) then
    insert into sirisma.konferensi (lingkup, batas_akhir, nama, negara, publisher, biaya, url)
    select x.value ->> 'lingkup', (x.value ->> 'batas_akhir')::date, x.value ->> 'nama', x.value ->> 'negara', x.value ->> 'publisher',
           x.value ->> 'biaya', x.value ->> 'url'
    from jsonb_array_elements(d -> 'konferensi') x;
  end if;
  insert into sirisma.sinta_prodi (universitas, prodi, jenjang, skor_overall, skor_3yr, produktivitas, produktivitas_3yr, url, per_tanggal)
  select x.value ->> 'universitas', x.value ->> 'prodi', x.value ->> 'jenjang', (x.value ->> 'skor_overall')::int, (x.value ->> 'skor_3yr')::int,
         (x.value ->> 'produktivitas')::int, (x.value ->> 'produktivitas_3yr')::int, x.value ->> 'url', date '2026-11-22'
  from jsonb_array_elements(d -> 'sinta_prodi') x
  on conflict (universitas, prodi, jenjang) do nothing;
end $impor$;

commit;
"""
    open(OUT, "w", encoding="utf-8").write(sql)
    json.dump(data, open(DUMP, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(f"Artikel {len(art)} · Jurnal {len(jur)} · Konferensi {len(kon)} · SINTA prodi {len(sin)}")
    print("Tipe:", {t: sum(a['tipe'] == t for a in art) for t in TIPE.values()},
          "· Published:", sum(a['status'] == 'published' for a in art),
          "· Sumber:", {s: sum(a['sumber'] == s for a in art) for s in ('sirisma', 'skripsi')})
    print("Perlu cek urutan penulis:", sum(not a['urutan_dicek'] for a in art))
    for c in catatan:
        print(" -", c)
    print("→", os.path.relpath(OUT))


if __name__ == "__main__":
    main()
