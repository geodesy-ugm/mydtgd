/* ==========================================================================
   SIPINTAS — Statistik Skripsi (tab Dashboard Eksekutif, khusus superadmin)
   --------------------------------------------------------------------------
   Pengganti tabel rekap "Statistik Ujian Skripsi Per Tahun.xlsx". Tiga tampilan:
     1. Ringkasan    — ujian per bulan (4 tahun, bulanan & kumulatif), angkatan pada tahun ke-4,
                       angkatan × tahun ujian, Lab/KBK, dan daftar yang perlu diperiksa.
     2. Per dosen    — jumlah membimbing & menguji per dosen + rinciannya.
     3. Daftar ujian — satu baris per mahasiswa; Lab/KBK bisa ditetapkan di sini.
   Cara hitung (sama dengan Excel, tanpa rentang sel yang salah):
     satu mahasiswa = satu ujian; tahun & bulan dari tanggal seminar akhir;
     "tahun ke-4" = ujian pada tahun angkatan + 4; belum ujian = jumlah mahasiswa − yang sudah ujian.
   Data: RPC sipintas.ss_data (migrasi 20261230000400; memeriksa superadmin di server) — baris dari
     SIPINTAS, dan arsip Excel untuk tahun sebelum SIPINTAS. Ujian yang tanggalnya belum lewat tidak dihitung.
   Dipanggil dari sipintas-eksekutif.js dengan alat bantu grafiknya (api.eks). DOM dibangun dengan textContent.
   ========================================================================== */
(function () {
  "use strict";

  const KBK = [
    { id: "SP", nama: "Survei Keteknikan", kelompok: "Geodesi" },
    { id: "HID", nama: "Survei Hidrografi", kelompok: "Geodesi" },
    { id: "GGGF", nama: "Geodesi Geometri & Geodesi Fisis", kelompok: "Geodesi" },
    { id: "FPJ", nama: "Fotogrametri & Penginderaan Jauh", kelompok: "Geoinformatika" },
    { id: "GIIG", nama: "Kadaster & Teknik Geoinformatika", kelompok: "Geoinformatika" },
  ];
  const TEPAT = 4;                                                  // tahun ke-4: angkatan 2022 → ujian 2026
  const RAMPA = ["#86b6ef", "#4f90e0", "#2463b8", "#0d366b"];       // tahun lama → tahun terpilih (ordinal satu hue, tervalidasi)
  const persen = (a, b, des = 1) => (b ? ((a / b) * 100).toLocaleString("id-ID", { minimumFractionDigits: des, maximumFractionDigits: des }) + "%" : "");
  const des1 = (v) => Number(v || 0).toLocaleString("id-ID", { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const jumlah = (xs) => xs.reduce((a, b) => a + b, 0);

  window.SipintasStatistikSkripsi = function (api) {
    const { h, toast, pesanError, q, SP, tgl } = api;
    const { kartuGrafik, grafikKolom, grafikTumpukH, segmen, pilih, lebarIsi, namaBerkas, unduhCsv, s, teks, skala, pasangTip, SERI, TINTA, BULAN, BULAN_PANJANG } = api.eks;

    /* ============================================================ status tampilan & data */
    const st = Object.assign({ th: 0, tampilan: "ringkas", mode: "bulan", urut: "banyak", kbk: "", ang: "", urutD: "lama" },
      (() => { try { return JSON.parse(sessionStorage.getItem("sipintas.ss") || "{}"); } catch (_) { return {}; } })());
    const simpanSt = () => { try { sessionStorage.setItem("sipintas.ss", JSON.stringify(st)); } catch (_) { /* abaikan */ } };
    let D = null, dimuatAt = 0, akar = null, cari = "";

    async function ambil() {
      const raw = await q(SP().rpc("ss_data")), dosen = new Map(raw.dosen.map((d, i) => [d.id, { ...d, urut: i }]));
      raw.baris.forEach((b) => {
        [b.pb, b.p1, b.p2].forEach((id) => { if (id && !dosen.has(id)) dosen.set(id, { id, kode: id.slice(2), nama: id.slice(2), gelar: `${id.slice(2)} (tidak ada di Pengguna & Akses)`, urut: 999, asing: true }); });
        b.nanti = !!b.t && b.t > raw.hari_ini;                      // sudah dijadwalkan, belum dihitung
      });
      D = { ...raw, dosen, angkatan: new Map(raw.angkatan.map((g) => [g.a, g])) }; dimuatAt = Date.now();
      if (!tahunPilih().includes(st.th)) st.th = tahunAda().pop() || tahunPilih().pop() || 0;       // bawaan: tahun terakhir yang sudah ada ujiannya
    }
    async function muat() {
      const el = akar;
      el.replaceChildren(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: "Memuat statistik skripsi…" })));
      try { await ambil(); }
      catch (e) {
        const belum = /PGRST202|Could not find the function|schema cache/i.test(`${e && e.code} ${e && e.message}`);
        el.replaceChildren(h("div", { class: "notice " + (belum ? "warn" : "bad"), text: belum
          ? "Fitur ini belum aktif di database. Jalankan migrasi 20261230000400_statistik_skripsi.sql di SQL Editor Supabase, lalu muat ulang."
          : "Statistik tidak dapat dimuat: " + pesanError(e) }),
          h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: muat } }));
        return;
      }
      if (el === akar) gambar();
    }

    /* ============================================================ hitungan */
    const sah = () => D.baris.filter((b) => !b.nanti);
    const yang = (th) => sah().filter((b) => b.th === th);
    const tahunDari = (xs) => [...new Set(xs.map((b) => b.th))].sort((a, b) => a - b);
    const tahunAda = () => tahunDari(sah()), tahunPilih = () => tahunDari(D.baris);      // sudah ada ujian; termasuk yang baru terjadwal
    const kbkOf = (b) => b.k || b.kp || "";
    const dsn = (id) => D.dosen.get(id) || { kode: "–", nama: "–", gelar: "Belum tercatat" };
    const perBulan = (xs) => { const n = Array(12).fill(0); xs.forEach((b) => { if (b.bl) n[b.bl - 1]++; }); return n; };
    const tahunKini = () => +D.hari_ini.slice(0, 4);
    /** Bulan terakhir yang sudah berjalan (0–11); tahun lalu = Desember. */
    const sampaiBulan = (th) => (th === tahunKini() ? +D.hari_ini.slice(5, 7) - 1 : 11);
    /** Jumlah ujian tahun sebelumnya sebagai pembanding; tahun berjalan dibanding sampai tanggal yang sama. null = tidak ada data. */
    function sebelumnya(th) {
      if (!tahunAda().includes(th - 1)) return null;
      const xs = yang(th - 1), [, bl, tg] = D.hari_ini.split("-");
      return th < tahunKini() ? xs.length : xs.filter((b) => (b.t ? b.t.slice(5) <= `${bl}-${tg}` : b.bl && b.bl < +bl)).length;
    }
    const kumulatif = (n, th) => { let a = 0; return n.map((v, i) => { a += v; return i > sampaiBulan(th) ? null : a; }); };
    /** Bulan ujian tercatat untuk (hampir) semua baris tahun itu? Di Excel, 2022 sebagian besar tanpa tanggal. */
    const adaBulan = (th) => { const xs = yang(th); return xs.length > 0 && xs.filter((b) => b.bl).length >= xs.length * 0.9; };
    const deret = () => [3, 2, 1, 0].map((n) => st.th - n).filter(adaBulan);
    const warnaTahun = (i, n) => RAMPA[RAMPA.length - n + i];
    /** Jumlah ujian angkatan a pada tahun th (termasuk rekap tahun tanpa daftar nama). */
    const sel = (a, th) => sah().filter((b) => b.a === a && b.th === th).length + jumlah(D.rekap.filter((r) => r.a === a && r.th === th).map((r) => r.n));
    /** Angkatan yang sudah sampai tahun ke-4 pada tahun terpilih: sudah & belum ujian (hanya yang jumlah mahasiswanya diisi). */
    function posisiAngkatan() {
      const th0 = Math.min(...D.rekap.map((r) => r.th), ...tahunAda()), ths = []; for (let t = th0; t <= st.th; t++) ths.push(t);
      const angs = new Set([...D.rekap.map((r) => r.a), ...sah().filter((b) => b.th <= st.th).map((b) => b.a)]);
      D.angkatan.forEach((_, a) => { if (a + TEPAT <= st.th) angs.add(a); });
      return { ths, baris: [...angs].sort((x, y) => x - y).map((a) => {
        const n = ths.map((t) => sel(a, t)), total = jumlah(n), g = D.angkatan.get(a);
        return { a, n, total, mhs: g ? g.n : null, belum: g ? Math.max(0, g.n - total) : null };
      }) };
    }

    /* ============================================================ kerangka */
    /** Data dibaca ulang setelah 5 menit (sama dengan dashboard), agar perubahan di SIPINTAS → Skripsi ikut. */
    function tampil() { akar = h("div", { class: "ss" }); if (D && Date.now() - dimuatAt < 5 * 60 * 1000) gambar(); else muat(); return akar; }
    const btn = (t, kelas, klik, lain) => h("button", { class: "btn " + kelas, type: "button", text: t, on: { click: klik }, ...(lain || {}) });
    function gambar() {
      if (!st.th) { akar.replaceChildren(h("div", { class: "empty" }, h("h3", { text: "Belum ada ujian skripsi" }), h("p", { class: "muted", text: "Statistik terisi begitu seminar akhir skripsi di SIPINTAS bertanggal." }))); return; }
      const ubah = (k, v) => { st[k] = v; simpanSt(); gambar(); };
      const ada = tahunAda(), xs = D.baris.filter((b) => b.th === st.th), n = (f) => xs.filter(f).length, sip = n((b) => !b.nanti && b.s === "sipintas"), ars = n((b) => !b.nanti && b.s === "arsip"), nanti = n((b) => b.nanti);
      const bilah = h("div", { class: "toolbar eks-filter ss-bilah" },
        pilih(st.th, tahunPilih().reverse().map((t) => [t, `Tahun ${t}${ada.includes(t) ? "" : " (terjadwal)"}`]), (v) => { st.kbk = st.ang = ""; ubah("th", +v); }, "Tahun ujian"),
        segmen(st.tampilan, [["ringkas", "Ringkasan"], ["dosen", "Per dosen"], ["daftar", "Daftar ujian"]], (v) => ubah("tampilan", v), "Tampilan"),
        h("span", { class: "muted small ss-sumber", text: `Sumber ${st.th}: ${[sip ? `${sip} dari SIPINTAS` : "", ars ? `${ars} dari arsip Excel` : "", nanti ? `${nanti} terjadwal (belum dihitung)` : ""].filter(Boolean).join(" · ")}` }));
      akar.replaceChildren(bilah, st.tampilan === "daftar" ? tampilDaftar() : !ada.includes(st.th) ? belumAda(nanti) : st.tampilan === "dosen" ? tampilDosen() : tampilRingkas());
    }
    const belumAda = (nanti) => h("div", { class: "empty" }, h("h3", { text: `Belum ada ujian skripsi pada ${st.th}` }), h("p", { class: "muted", text: `${nanti} ujian sudah dijadwalkan dan dihitung setelah tanggalnya lewat.` }),
      btn("Lihat daftar ujian", "btn-outline", () => { st.tampilan = "daftar"; simpanSt(); gambar(); }));
    const ubin = (nilai, label, kecil, kelas = "") => h("div", { class: "stat " + kelas }, h("b", { text: nilai }), h("span", { text: label }), kecil ? h("small", { class: "eks-delta", text: kecil }) : null);
    const kepalaKartu = (judul, sub, ...aksi) => h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: judul }), sub ? h("p", { class: "muted small", text: sub }) : null), h("div", { class: "actions" }, aksi));
    const tdN = (v, kelas = "") => h("td", { class: "num" + kelas + (v ? "" : " ss-nol"), text: v === null || v === undefined ? "" : v || "–" });

    /* ============================================================ 1. RINGKASAN */
    function tampilRingkas() {
      const th = st.th, xs = yang(th), a4 = th - TEPAT, n4 = xs.filter((b) => b.a === a4).length, mhs = (D.angkatan.get(a4) || {}).n;
      const lalu = sebelumnya(th), beda = xs.length - lalu, pembanding = `${th - 1}${th === tahunKini() ? " pada tanggal yang sama" : ""}`, bl = perBulan(xs), puncak = Math.max(...bl);
      const pos = posisiAngkatan(), belum = pos.baris.filter((r) => r.belum), nBelum = jumlah(belum.map((r) => r.belum)), b4 = pos.baris.find((r) => r.a === a4);
      const stats = h("div", { class: "stats eks-stats" },
        ubin(xs.length, `ujian skripsi ${th}`, lalu === null ? "" : beda ? `${Math.abs(beda)} ${beda > 0 ? "lebih banyak" : "lebih sedikit"} dari ${pembanding} (${lalu})` : `sama dengan ${pembanding}`),
        ubin(mhs ? persen(n4, mhs) : n4, `angkatan ${a4} sudah ujian`, mhs ? `${n4} dari ${mhs} mahasiswa, tahun ke\u2011${TEPAT}` : "jumlah mahasiswanya belum diisi", "ok"),
        !pos.baris.some((r) => r.mhs) ? ubin("–", "mahasiswa belum ujian", "jumlah mahasiswa per angkatan belum diisi") : ubin(nBelum, "mahasiswa belum ujian", belum.length ? (b4 && b4.belum ? `${b4.belum} angkatan ${a4}, ${nBelum - b4.belum} angkatan sebelumnya` : `angkatan ${belum.map((r) => r.a).join(", ")}`) : "semua angkatan sudah ujian", nBelum ? "warn" : ""),
        ubin(persen(n4, xs.length), `peserta ujian dari angkatan ${a4}`, `${xs.length - n4} ujian oleh angkatan sebelumnya`),
        puncak && adaBulan(th) ? ubin(BULAN_PANJANG[bl.indexOf(puncak)], "bulan terbanyak", `${puncak} ujian`) : null);
      return h("div", null, stats, kartuBulan(), kartuTepat(), kartuMatriks(pos), kartuKbk(), kartuPeriksa());
    }

    /** Tabel mendatar Jan–Des (sejajar dengan sumbu grafik). grup = [{ judul, baris: [{ label, nilai[12], akhir[], utama }] }]. */
    function tabelBulan(kepala, grup, kolom) {
      return h("table", { class: "data eks-data ss-bulan" },
        h("thead", null, h("tr", null, h("th", { text: kepala }), BULAN.map((b) => h("th", { class: "num", text: b })), kolom.map((k) => h("th", { class: "num ss-akhir", text: k })))),
        h("tbody", null, grup.flatMap((g) => [h("tr", { class: "ss-seksi" }, h("td", { colspan: 13 + kolom.length }, h("span", { text: g.judul }))),
          ...g.baris.map((r) => h("tr", { class: r.utama ? "ss-utama" : "" }, h("td", { text: r.label }), r.nilai.map((v) => tdN(v)), kolom.map((_, i) => h("td", { class: "num ss-akhir", text: r.akhir ? r.akhir[i] ?? "" : "" }))))])));
    }
    /** Garis kumulatif Jan–Des. nilai null = belum terjadi (garis berhenti). Hanya seri terpilih yang diberi angka di ujungnya. */
    function grafikGaris({ seri, lebar, fmt, persentase = false, aria }) {
      const tinggi = 300, x0 = 46, x1 = lebar - 58, y0 = 18, y1 = tinggi - 40, band = (x1 - x0) / 12, setiap = band < 28 ? 3 : 1, cx = (i) => x0 + band * (i + 0.5);
      const maks = Math.max(0, ...seri.flatMap((r) => r.nilai.filter((v) => v !== null))), sk = persentase && maks <= 100 ? { maks: 100, langkah: 25 } : skala(maks), yv = (v) => y1 - (v / sk.maks) * (y1 - y0);
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      for (let v = 0; v <= sk.maks; v += sk.langkah) {
        svg.append(s("line", { x1: x0, x2: x1, y1: yv(v), y2: yv(v), stroke: v === 0 ? TINTA.sumbu : TINTA.grid, "stroke-width": 1 }), teks(x0 - 6, yv(v) + 4, fmt(v, 0), { anchor: "end" }));
      }
      BULAN.forEach((b, i) => {
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" });
        g.append(s("rect", { x: x0 + i * band, y: y0 - 8, width: band, height: y1 - y0 + 8, fill: "transparent", class: "eks-band" }));
        g.__tip = { judul: BULAN_PANJANG[i], baris: seri.filter((r) => r.nilai[i] !== null).map((r) => [fmt(r.nilai[i]), r.nama, r.warna]).reverse() };
        svg.append(g); if (i % setiap === 0) svg.append(teks(cx(i), y1 + 16, b, { anchor: "middle" }));
      });
      seri.forEach((r) => {
        const p = r.nilai.map((v, i) => (v === null ? null : [cx(i), yv(v)])).filter(Boolean); if (!p.length) return;
        const [ux, uy] = p[p.length - 1];
        svg.append(s("path", { d: "M" + p.map((x) => x.map((v) => Math.round(v * 10) / 10).join(",")).join("L"), fill: "none", stroke: r.warna, "stroke-width": r.utama ? 3 : 2, "stroke-linejoin": "round", "stroke-linecap": "round", "pointer-events": "none" }),
          s("circle", { cx: ux, cy: uy, r: r.utama ? 5 : 4, fill: r.warna, stroke: "#fff", "stroke-width": 2, "pointer-events": "none" }));
        if (r.utama) svg.append(teks(ux + 10, uy, fmt(r.nilai[p.length - 1]), { fill: TINTA.kuat, size: 12.5, weight: 800, base: "middle" }));
      });
      pasangTip(svg);
      return svg;
    }
    const kosongBulan = () => { const mulai = tahunAda().find(adaBulan); return h("div", { class: "notice info", text: `Sebagian besar ujian ${st.th} tidak bertanggal di Excel${mulai ? `, jadi grafik per bulan tersedia mulai ${mulai}` : ""}.` }); };

    /** Ujian skripsi per bulan, sampai empat tahun terakhir. */
    function kartuBulan() {
      const ths = deret(); if (!ths.includes(st.th)) return kosongBulan();
      const d = ths.map((th) => { const n = perBulan(yang(th)); return { th, n, kum: kumulatif(n, th), total: yang(th).length }; }), kum = st.mode === "kum";
      const seri = d.map((x, i) => ({ nama: String(x.th), warna: warnaTahun(i, d.length), nilai: kum ? x.kum : x.n, utama: x.th === st.th })), lebar = lebarIsi();
      const selisih = (x) => { const y = sebelumnya(x.th), v = x.total - y; return y === null ? "" : v > 0 ? `+${v}` : v < 0 ? `−${-v}` : "0"; };
      const judul = `Ujian skripsi per bulan${kum ? " (kumulatif)" : ""}`, sub = `${ths[0]}${ths.length > 1 ? `–${st.th}` : ""} · menurut tanggal seminar akhir`;
      return kartuGrafik({
        id: "ss-bulan", judul, sub, kontrol: segmen(st.mode, [["bulan", "Per bulan"], ["kum", "Kumulatif"]], (v) => { st.mode = v; simpanSt(); gambar(); }, "Bentuk grafik"),
        gambar: kum ? grafikGaris({ seri, lebar, fmt: (v) => String(v), aria: judul })
          : grafikKolom({ kategori: BULAN, labelKat: (i, p) => (p ? BULAN_PANJANG : BULAN)[i], seri, lebar, aria: judul }),
        legend: seri.map((x, i) => ({ label: x.nama, warna: x.warna, nilai: d[i].total })), tabelAwal: true,
        tabel: () => tabelBulan("Tahun", [
          { judul: "Ujian per bulan", baris: d.map((x) => ({ label: x.th, nilai: x.n.map((v, i) => (i > sampaiBulan(x.th) ? null : v)), akhir: [x.total, selisih(x)], utama: x.th === st.th })) },
          { judul: "Kumulatif", baris: d.map((x) => ({ label: x.th, nilai: x.kum, utama: x.th === st.th })) }], ["Jumlah", "Selisih"]),
        png: () => ({ judul, sub, nama: namaBerkas(`${judul} ${st.th}`) }),
        csv: () => unduhCsv(namaBerkas(`Ujian skripsi per bulan ${ths[0]}-${st.th}.csv`), ["Bulan", ...ths, ...ths.map((t) => `Kumulatif ${t}`)], BULAN_PANJANG.map((b, i) => [b, ...d.map((x) => x.n[i]), ...d.map((x) => x.kum[i])])),
        catatan: `Selisih = dibanding tahun sebelumnya${st.th === tahunKini() ? ` (${st.th} masih berjalan: dibanding sampai tanggal yang sama)` : ""}. Mahasiswa yang mengulang ujian dihitung sekali, pada tanggal ujian terakhir.`,
      });
    }

    /** Ujian angkatan pada tahun ke-4-nya, per bulan dan kumulatif (persen dari jumlah mahasiswa angkatan). */
    function kartuTepat() {
      const ths = deret(); if (!ths.includes(st.th)) return null;
      const d = ths.map((th) => { const a = th - TEPAT, n = perBulan(yang(th).filter((b) => b.a === a)), g = D.angkatan.get(a); return { th, a, n, kum: kumulatif(n, th), total: jumlah(n), mhs: g ? g.n : null }; });
      const pakaiPersen = d.every((x) => x.mhs), lebar = lebarIsi();
      const seri = d.map((x, i) => ({ nama: `Angkatan ${x.a} (ujian ${x.th})`, warna: warnaTahun(i, d.length), nilai: x.kum.map((v) => (v === null ? null : pakaiPersen ? (v / x.mhs) * 100 : v)), utama: x.th === st.th }));
      const judul = `Angkatan pada tahun ke-${TEPAT}`, sub = `Ujian pada tahun masuk + ${TEPAT}, kumulatif${pakaiPersen ? " dalam persen dari jumlah mahasiswa angkatannya" : ""}`;
      return kartuGrafik({
        id: "ss-tepat", judul, sub,
        gambar: grafikGaris({ seri, lebar, persentase: pakaiPersen, aria: judul, fmt: (v, des) => (pakaiPersen ? `${Number(v).toLocaleString("id-ID", { maximumFractionDigits: des ?? 1 })}%` : String(v)) }),
        legend: seri.map((x, i) => ({ label: x.nama, warna: x.warna, nilai: pakaiPersen ? persen(d[i].total, d[i].mhs) : d[i].total })), tabelAwal: true,
        tabel: () => tabelBulan("Angkatan", [
          { judul: "Ujian per bulan", baris: d.map((x) => ({ label: `${x.a} (${x.th})`, nilai: x.n.map((v, i) => (i > sampaiBulan(x.th) ? null : v)), akhir: [x.total, x.mhs, persen(x.total, x.mhs)], utama: x.th === st.th })) },
          { judul: "Kumulatif", baris: d.map((x) => ({ label: `${x.a} (${x.th})`, nilai: x.kum, utama: x.th === st.th })) }], ["Jumlah", "Mahasiswa", "Persen"]),
        png: () => ({ judul, sub, nama: namaBerkas(`Angkatan tahun ke-${TEPAT} per bulan ${st.th}`) }),
        csv: () => unduhCsv(namaBerkas(`Angkatan tahun ke-${TEPAT} per bulan ${st.th}.csv`), ["Bulan", ...d.map((x) => `Angkatan ${x.a}`), ...d.map((x) => `Kumulatif ${x.a}`)], BULAN_PANJANG.map((b, i) => [b, ...d.map((x) => x.n[i]), ...d.map((x) => x.kum[i])])),
      });
    }

    /** Angkatan × tahun ujian + jumlah mahasiswa, persen sudah ujian, dan yang belum. */
    function kartuMatriks({ ths, baris }) {
      const perTahun = ths.map((_, i) => jumlah(baris.map((r) => r.n[i]))), tepat = ths.map((t, i) => (baris.find((r) => r.a === t - TEPAT) || { n: [] }).n[i] || 0);
      const tanpa = baris.filter((r) => r.mhs === null).map((r) => r.a), lama = tanpa.filter((a) => a + TEPAT < ths[0]), kosong = tanpa.filter((a) => a + TEPAT >= ths[0]);
      const kelas = (a, t, v) => (t === a + TEPAT ? " ss-tepat" : v ? " ss-ada" : t < a + TEPAT ? " ss-belum" : "");
      const csv = () => unduhCsv(namaBerkas(`Angkatan x tahun ujian ${st.th}.csv`), ["Angkatan", ...ths, "Total ujian", "Jumlah mahasiswa", "Belum ujian"], baris.map((r) => [r.a, ...r.n, r.total, r.mhs, r.belum]));
      return h("section", { class: "card eks-card", "aria-label": "Angkatan menurut tahun ujian" },
        kepalaKartu("Angkatan menurut tahun ujian", `Jumlah mahasiswa yang ujian; hijau = pada tahun ke-${TEPAT}`, btn("Jumlah mahasiswa", "btn-outline btn-sm", dialogAngkatan, { title: "Isi atau ubah jumlah mahasiswa per angkatan" }), btn("CSV", "btn-ghost btn-sm", csv, { title: "Unduh data (CSV)" })),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data ss-matriks" },
          h("thead", null, h("tr", null, h("th", { text: "Angkatan" }), ths.map((t) => h("th", { class: "num" + (t === st.th ? " ss-kini" : ""), text: t })), ["Total ujian", "Mahasiswa", "Sudah ujian", "Belum ujian"].map((t, i) => h("th", { class: "num" + (i ? "" : " ss-akhir"), text: t })))),
          h("tbody", null, baris.map((r) => h("tr", null, h("td", null, h("b", { text: r.a })), r.n.map((v, i) => h("td", { class: "num" + kelas(r.a, ths[i], v), title: ths[i] === r.a + TEPAT ? `Tahun ke-${TEPAT} angkatan ${r.a}` : null, text: v || (ths[i] < r.a + TEPAT ? "" : "–") })),
            h("td", { class: "num ss-akhir" }, h("b", { text: r.total })), h("td", { class: "num", text: r.mhs ?? "" }), h("td", { class: "num", text: r.mhs ? persen(Math.min(r.total, r.mhs), r.mhs) : "" }), h("td", { class: "num" + (r.belum ? " ss-sisa" : ""), text: r.belum === null ? "" : r.belum || "–" }))),
            h("tr", { class: "ss-jml" }, h("td", { text: "Jumlah ujian" }), perTahun.map((v) => h("td", { class: "num", text: v })), h("td", { class: "num ss-akhir", text: jumlah(perTahun) }), h("td"), h("td"), h("td", { class: "num", text: jumlah(baris.map((r) => r.belum || 0)) || "–" })),
            h("tr", { class: "ss-jml" }, h("td", { text: `Dari angkatan tahun ke-${TEPAT}` }), perTahun.map((v, i) => h("td", { class: "num", text: persen(tepat[i], v) })), h("td", { class: "ss-akhir" }), h("td"), h("td"), h("td"))))),
        h("p", { class: "muted small eks-cat", text: [D.rekap.length ? `Tahun ${[...new Set(D.rekap.map((r) => r.th))].join(", ")} hanya punya jumlah per angkatan, tanpa daftar nama.` : "",
          lama.length ? `Angkatan ${lama.join(", ")} sebagian sudah ujian sebelum ${ths[0]}, jadi persen dan sisanya tidak dihitung.` : "", kosong.length ? `Jumlah mahasiswa angkatan ${kosong.join(", ")} belum diisi.` : ""].filter(Boolean).join(" ") }));
    }

    /** Lab/KBK per tahun. */
    function kartuKbk() {
      const ths = tahunAda().filter((t) => t <= st.th && t > st.th - 6), n = (t, k) => yang(t).filter((b) => kbkOf(b) === k).length, tanpa = ths.some((t) => n(t, ""));
      const daftar = [...KBK.map((k, i) => ({ ...k, warna: SERI[i] })), ...(tanpa ? [{ id: "", nama: "Belum diisi", warna: "#94a3b8" }] : [])], label = (k) => k.id || k.nama;
      const seri = daftar.map((k) => ({ nama: label(k), warna: k.warna })), kira = yang(st.th).filter((b) => !b.k && b.kp).length, tot = yang(st.th).length;
      const kelompok = ["Geodesi", "Geoinformatika"].map((g) => [g, KBK.filter((k) => k.kelompok === g).map((k) => k.id)]), judul = "Lab/KBK skripsi";
      return kartuGrafik({
        id: "ss-kbk", judul, sub: `Jumlah ujian per tahun · ${KBK.map((k) => k.id).join(", ")}`,
        gambar: grafikTumpukH({ baris: ths.slice().reverse().map((t) => ({ id: t, label: String(t), judul: `Tahun ${t}`, nilai: daftar.map((k) => n(t, k.id)), total: yang(t).length })), seri, lebar: lebarIsi(), aria: judul, satuan: "ujian" }),
        legend: daftar.map((k) => ({ label: k.id ? `${k.id} · ${k.nama}` : k.nama, warna: k.warna })), tabelAwal: true,
        tabel: () => h("table", { class: "data eks-data ss-kbk-tabel" }, h("thead", null, h("tr", null, h("th", { text: "Lab/KBK" }), ths.map((t) => h("th", { class: "num" + (t === st.th ? " ss-kini" : ""), text: t })), h("th", { class: "num ss-akhir", text: `Persen ${st.th}` }))),
          h("tbody", null, daftar.map((k) => h("tr", null, h("td", null, h("b", { text: label(k) }), k.id ? h("span", { class: "muted small", text: " " + k.nama }) : null), ths.map((t) => tdN(n(t, k.id))), h("td", { class: "num ss-akhir", text: persen(n(st.th, k.id), tot) }))),
            h("tr", { class: "ss-jml" }, h("td", { text: "Jumlah" }), ths.map((t) => h("td", { class: "num", text: yang(t).length })), h("td", { class: "ss-akhir" })),
            kelompok.map(([g, ids]) => h("tr", null, h("td", null, `KBK ${g}`, h("span", { class: "muted small", text: ` ${ids.join(" + ")}` })), ths.map((t) => tdN(jumlah(ids.map((k) => n(t, k))))), h("td", { class: "num ss-akhir", text: persen(jumlah(ids.map((k) => n(st.th, k))), tot) }))))),
        png: () => ({ judul: "Lab/KBK skripsi per tahun", sub: `${ths[0]}–${st.th} · jumlah ujian`, nama: namaBerkas(`Lab KBK skripsi ${st.th}`) }),
        csv: () => unduhCsv(namaBerkas(`Lab KBK skripsi ${ths[0]}-${st.th}.csv`), ["Lab/KBK", "Nama", ...ths], daftar.map((k) => [label(k), k.nama, ...ths.map((t) => n(t, k.id))])),
        catatan: kira ? `${kira} ujian ${st.th} belum punya Lab/KBK, jadi dihitung menurut lab pembimbingnya. Tetapkan di Daftar ujian.` : "",
      });
    }

    /* ------------------------------------------------------------ yang perlu diperiksa */
    function periksa() {
      const xs = yang(st.th), out = [], bln = (t, bl, th) => (t ? tgl(t) : bl ? `${BULAN_PANJANG[bl - 1]} ${th}` : `tahun ${th}`), taruh = (judul, ys, teksnya, aksi) => { if (ys.length) out.push({ judul, xs: ys, teks: teksnya, aksi }); };
      taruh("Lab/KBK belum diisi, memakai perkiraan dari lab pembimbing", xs.filter((b) => !b.k), (b) => `${b.n}: ${b.kp || "tidak diketahui"}`, ["Tetapkan di Daftar ujian", () => { st.tampilan = "daftar"; st.kbk = "kira"; st.ang = ""; simpanSt(); gambar(); }]);
      const angs = [...new Set([...xs.map((b) => b.a), st.th - TEPAT])].filter((a) => a >= Math.min(...D.angkatan.keys(), st.th - TEPAT) && !D.angkatan.has(a));
      taruh("Jumlah mahasiswa angkatan belum diisi", angs, (a) => `Angkatan ${a}`, ["Isi jumlah mahasiswa", dialogAngkatan]);
      taruh("Yang sudah ujian lebih banyak dari jumlah mahasiswanya", posisiAngkatan().baris.filter((r) => r.mhs && r.total > r.mhs), (r) => `Angkatan ${r.a}: ${r.total} sudah ujian, jumlah mahasiswa ${r.mhs}`, ["Perbaiki jumlah mahasiswa", dialogAngkatan]);
      if (xs.some((b) => b.s === "sipintas")) taruh("Belum punya tanggal seminar akhir di SIPINTAS, masih dibaca dari Excel", xs.filter((b) => b.s === "arsip"), (b) => `${b.n} (${bln(b.t, b.bl, b.th)})`);
      const beda = xs.filter((b) => b.x);
      taruh("Bulan ujian berbeda dengan Excel; yang dihitung tanggal SIPINTAS", beda.filter((b) => b.x.th !== b.th || (b.x.bl && b.x.bl !== b.bl)), (b) => `${b.n}: Excel ${bln(b.x.t, b.x.bl, b.x.th)}, SIPINTAS ${tgl(b.t)}`);
      const pj = (o) => [o.p1, o.p2].map((x) => dsn(x).kode).sort().join(" & ");
      taruh("Pembimbing atau penguji berbeda dengan Excel; yang dihitung data SIPINTAS", beda.filter((b) => b.x.pb !== b.pb || pj(b.x) !== pj(b)),
        (b) => `${b.n}: ${[b.x.pb !== b.pb ? `pembimbing Excel ${dsn(b.x.pb).kode}, SIPINTAS ${dsn(b.pb).kode}` : "", pj(b.x) !== pj(b) ? `penguji Excel ${pj(b.x)}, SIPINTAS ${pj(b)}` : ""].filter(Boolean).join("; ")}`);
      taruh("Angkatan berbeda dengan Excel; yang dihitung angkatan menurut NIM", beda.filter((b) => b.x.a !== b.a), (b) => `${b.n}: Excel ${b.x.a}, NIM ${b.a}`);
      taruh("Kode dosen yang tidak ada di Pengguna & Akses; namanya tampil setelah dosen dengan kode itu ditambahkan", [...new Set(xs.flatMap((b) => [b.pb, b.p1, b.p2]).filter((id) => id && dsn(id).asing))], (id) => dsn(id).kode);
      return out;
    }
    function kartuPeriksa() {
      const out = periksa(); if (!out.length) return null;
      return h("details", { class: "card eks-card ss-periksa" }, h("summary", null, h("b", { text: `Perlu diperiksa ${st.th}` }), h("span", { class: "badge warn", text: `${out.length} hal` })),
        out.map((x) => h("div", { class: "ss-periksa-grup" }, h("h4", { text: `${x.judul} (${x.xs.length})` }), x.aksi ? btn(x.aksi[0], "btn-ghost btn-sm", x.aksi[1]) : null, h("ul", null, x.xs.map((y) => h("li", { text: x.teks(y) }))))));
    }

    /* ============================================================ 2. PER DOSEN */
    function hitungDosen(th) {
      const M = new Map(), tambah = (id, k, b) => { if (!id) return; if (!M.has(id)) M.set(id, { d: dsn(id), id, pb: 0, pj: 0, rinci: [] }); const r = M.get(id); r[k]++; r.rinci.push({ b, peran: k }); };
      yang(th).forEach((b) => { tambah(b.pb, "pb", b); tambah(b.p1, "pj", b); tambah(b.p2, "pj", b); });
      return M;
    }
    function tampilDosen() {
      const M = hitungDosen(st.th), xs = [...M.values()], tot = (r) => r.pb + r.pj, n = xs.length || 1;
      xs.sort((a, b) => (st.urut === "nama" ? a.d.nama.localeCompare(b.d.nama, "id") : st.urut === "excel" ? a.d.urut - b.d.urut : tot(b) - tot(a) || b.pb - a.pb || a.d.urut - b.d.urut));
      const jPb = jumlah(xs.map((r) => r.pb)), jPj = jumlah(xs.map((r) => r.pj)), maks = xs.slice().sort((a, b) => tot(b) - tot(a))[0], kode = (d) => (d.asing ? d.kode : `${d.nama}${d.kode ? ` (${d.kode})` : ""}`);
      const nol = st.th < tahunKini() - 1 ? [] : [...D.dosen.values()].filter((d) => d.status === "Aktif" && !M.has(d.id)), seri = [{ nama: "Pembimbing", warna: SERI[0] }, { nama: "Penguji", warna: SERI[1] }], judul = `Membimbing dan menguji skripsi ${st.th}`;
      const stats = h("div", { class: "stats eks-stats" }, ubin(xs.length, "dosen terlibat", `${yang(st.th).length} ujian`), ubin(des1(jPb / n), "rata-rata membimbing", `${jPb} mahasiswa`), ubin(des1(jPj / n), "rata-rata menguji", `${jPj} penugasan`),
        ubin(des1((jPb + jPj) / n), "rata-rata per dosen", "membimbing + menguji"), maks ? ubin(tot(maks), "terbanyak", maks.d.nama, "warn") : null);
      const kartu = kartuGrafik({
        id: "ss-dosen", judul, sub: "Jumlah mahasiswa; klik batang untuk rincian",
        kontrol: pilih(st.urut, [["banyak", "Urut: terbanyak"], ["excel", "Urut: seperti di Excel"], ["nama", "Urut: nama"]], (v) => { st.urut = v; simpanSt(); gambar(); }, "Urutkan"),
        gambar: grafikTumpukH({ baris: xs.map((r) => ({ id: r.id, label: kode(r.d), judul: r.d.gelar, nilai: [r.pb, r.pj], total: tot(r) })), seri, lebar: lebarIsi(), aria: judul, onKlik: (x) => dialogDosen(x.id) }),
        legend: seri.map((x) => ({ label: x.nama, warna: x.warna })), tabelAwal: true,
        tabel: () => h("table", { class: "data eks-data ss-dosen" }, h("thead", null, h("tr", null, ["No", "Dosen", "Pembimbing", "Penguji", "Jumlah"].map((t, i) => h("th", { class: i === 1 ? "" : "num", text: t })))),
          h("tbody", null, xs.map((r, i) => h("tr", { class: "click", tabindex: 0, on: { click: () => dialogDosen(r.id), keydown: (e) => e.key === "Enter" && dialogDosen(r.id) } }, h("td", { class: "num muted", text: i + 1 }), h("td", { title: r.d.gelar }, h("b", { text: r.d.nama }), r.d.kode && !r.d.asing ? h("span", { class: "muted small", text: " " + r.d.kode }) : null), tdN(r.pb), tdN(r.pj), h("td", { class: "num" }, h("b", { text: tot(r) })))),
            h("tr", { class: "ss-jml" }, h("td"), h("td", { text: "Jumlah" }), [jPb, jPj, jPb + jPj].map((v) => h("td", { class: "num", text: v }))), h("tr", { class: "ss-jml" }, h("td"), h("td", { text: `Rata-rata ${xs.length} dosen` }), [jPb, jPj, jPb + jPj].map((v) => h("td", { class: "num", text: des1(v / n) }))))),
        png: () => ({ judul, sub: "Jumlah mahasiswa", nama: namaBerkas(judul) }),
        csv: () => unduhCsv(namaBerkas(`${judul}.csv`), ["No", "Kode", "Dosen", "Pembimbing", "Penguji", "Jumlah"], xs.map((r, i) => [i + 1, r.d.kode, r.d.gelar, r.pb, r.pj, tot(r)])),
        catatan: nol.length ? `Dosen aktif tanpa penugasan tahun ini: ${nol.map((d) => d.nama).join(", ")}.` : "",
      });
      return h("div", null, stats, kartu);
    }
    function dialogDosen(id) {
      const d = dsn(id), per = tahunAda().map((t) => { const r = hitungDosen(t).get(id); return [t, r ? r.pb : 0, r ? r.pj : 0]; }), rinci = (hitungDosen(st.th).get(id) || { rinci: [] }).rinci;
      bukaDialog({ eyebrow: `Skripsi ${st.th}`, judul: d.gelar, isi: h("div", { class: "ss-isi" },
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data ss-kecil" }, h("thead", null, h("tr", null, h("th", { text: "Per tahun" }), per.map(([t]) => h("th", { class: "num" + (t === st.th ? " ss-kini" : ""), text: t })))),
          h("tbody", null, [["Pembimbing", (x) => x[1]], ["Penguji", (x) => x[2]], ["Jumlah", (x) => x[1] + x[2]]].map(([t, f]) => h("tr", { class: t === "Jumlah" ? "ss-jml" : "" }, h("td", { text: t }), per.map((x) => tdN(f(x)))))))),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" }, h("thead", null, h("tr", null, ["Peran", "Mahasiswa", "Angkatan", "Lab/KBK", "Tanggal"].map((t) => h("th", { text: t })))),
          h("tbody", null, rinci.sort((x, y) => (x.peran === y.peran ? 0 : x.peran === "pb" ? -1 : 1)).map(({ b, peran }) => h("tr", null, h("td", { text: peran === "pb" ? "Pembimbing" : "Penguji" }), h("td", null, h("b", { text: b.n }), h("div", { class: "muted small", text: b.j || "" })), h("td", { text: b.a }), h("td", { text: kbkOf(b) || "–" }), h("td", { class: "nowrap", text: tanggalnya(b) }))))))),
        kaki: (tutup) => [btn("Tutup", "btn-primary", tutup)] });
    }

    /* ============================================================ 3. DAFTAR UJIAN */
    const tanggalnya = (b) => (b.t ? tgl(b.t) : b.bl ? `${BULAN_PANJANG[b.bl - 1]} ${b.th}` : String(b.th));
    function tampilDaftar() {
      const semua = D.baris.filter((b) => b.th === st.th), angs = [...new Set(semua.map((b) => b.a))].sort((a, b) => b - a), tbody = h("tbody"), info = h("span", { class: "muted small" });
      const cocok = () => {
        const xs = semua.filter((b) => (!st.ang || b.a === +st.ang) && (!st.kbk || (st.kbk === "kira" ? !b.k : kbkOf(b) === st.kbk))
          && (!cari || [b.n, b.j, b.a, ...[b.pb, b.p1, b.p2].flatMap((x) => [dsn(x).kode, dsn(x).nama])].join(" ").toLowerCase().includes(cari)));
        return st.urutD === "nama" ? xs.sort((a, b) => a.n.localeCompare(b.n, "id")) : st.urutD === "baru" ? xs.reverse() : xs;
      };
      const isi = () => {
        const xs = cocok(); info.textContent = `${xs.length} dari ${semua.length} mahasiswa`;
        tbody.replaceChildren(...(xs.length ? xs.map((b, i) => h("tr", { class: b.nanti ? "ss-nanti" : "" }, h("td", { class: "num muted", text: i + 1 }), h("td", { class: "nowrap" }, tanggalnya(b), b.nanti ? h("div", null, h("span", { class: "badge info", text: "terjadwal" })) : null),
          h("td", { class: "ss-mhs" }, h("b", { text: b.n }), h("div", { class: "muted small", text: `Angkatan ${b.a}${b.s === "arsip" ? " · dari Excel" : ""}` })), h("td", null, pilihKbk(b)),
          [b.pb, b.p1, b.p2].map((x) => h("td", { title: dsn(x).gelar, text: dsn(x).kode || dsn(x).nama })), h("td", { class: "small ss-judul", text: b.j || "–" }))) : [h("tr", null, h("td", { colspan: 8, class: "muted", text: "Tidak ada yang cocok." }))]));
      };
      const ubah = (k) => (v) => { st[k] = v; simpanSt(); isi(); };
      const csv = () => unduhCsv(namaBerkas(`Daftar ujian skripsi ${st.th}.csv`), ["No", "Tanggal", "Nama", "Angkatan", "Lab/KBK", "Pembimbing", "Penguji 1", "Penguji 2", "Judul", "Sumber"],
        cocok().map((b, i) => [i + 1, b.t || (b.bl ? `${b.th}-${String(b.bl).padStart(2, "0")}` : b.th), b.n, b.a, kbkOf(b), ...[b.pb, b.p1, b.p2].map((x) => dsn(x).kode || dsn(x).nama), b.j || "", b.nanti ? "SIPINTAS (terjadwal)" : b.s === "arsip" ? "Excel" : "SIPINTAS"]));
      isi();
      return h("section", { class: "card eks-card" },
        kepalaKartu(`Daftar ujian skripsi ${st.th}`, "Nama, dosen, tanggal, dan judul mengikuti SIPINTAS → Skripsi. Yang diatur di sini hanya Lab/KBK.", btn("CSV", "btn-ghost btn-sm", csv, { title: "Unduh daftar (CSV)" })),
        h("div", { class: "toolbar ss-saring" }, h("input", { class: "input grow", type: "search", value: cari, placeholder: "Cari nama, judul, atau dosen…", "aria-label": "Cari", on: { input: (e) => { cari = e.target.value.trim().toLowerCase(); isi(); } } }),
          pilih(st.kbk, [["", "Semua Lab/KBK"], ...KBK.map((k) => [k.id, k.id]), ["kira", "Belum diisi (perkiraan)"]], ubah("kbk"), "Lab/KBK"), pilih(st.ang, [["", "Semua angkatan"], ...angs.map((a) => [a, `Angkatan ${a}`])], ubah("ang"), "Angkatan"),
          pilih(st.urutD, [["lama", "Urut: tanggal terlama"], ["baru", "Urut: tanggal terbaru"], ["nama", "Urut: nama"]], ubah("urutD"), "Urutkan"), info),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data ss-daftar" }, h("thead", null, h("tr", null, ["No", "Tanggal", "Mahasiswa", "Lab/KBK", "Pemb.", "P1", "P2", "Judul"].map((t, i) => h("th", { class: i ? "" : "num", text: t })))), tbody)));
    }
    /** Pilihan Lab/KBK satu baris; langsung tersimpan. */
    function pilihKbk(b) {
      const el = h("select", { class: "input ss-pilih" + (b.k ? "" : " ss-kira"), "aria-label": `Lab/KBK ${b.n}`, title: b.k ? (KBK.find((k) => k.id === b.k) || {}).nama : "Belum diisi. Perkiraan dari lab pembimbing.", on: { change: async () => {
        el.disabled = true;
        try { await q(SP().rpc("ss_atur_kbk", { p_id: b.id, p_kbk: el.value })); b.k = el.value || b.k; el.replaceWith(pilihKbk(b)); toast(`Lab/KBK ${b.n}: ${b.k}.`, "ok"); }
        catch (e) { toast("Lab/KBK belum tersimpan: " + pesanError(e), "bad"); el.value = b.k || ""; el.disabled = false; }
      } } }, b.k ? null : h("option", { value: "", text: b.kp ? `${b.kp} ?` : "Pilih…", selected: true }), KBK.map((k) => h("option", { value: k.id, text: k.id, selected: b.k === k.id })));
      return el;
    }

    /* ============================================================ dialog */
    function bukaDialog({ eyebrow, judul, isi, kaki }) {
      const dlg = document.getElementById("dialog"), tutup = () => { dlg.classList.remove("dlg-lebar"); dlg.close(); };
      if (dlg.open) dlg.close();
      dlg.classList.add("dlg-lebar");
      dlg.replaceChildren(h("div", { class: "dlg-body" }, h("div", null, eyebrow ? h("p", { class: "eyebrow", text: eyebrow }) : null, h("h2", { text: judul })), isi), h("div", { class: "dlg-foot" }, kaki(tutup)));
      dlg.oncancel = () => dlg.classList.remove("dlg-lebar");
      dlg.showModal();
    }
    /** Jumlah mahasiswa per angkatan: penyebut persentase dan "belum ujian". */
    function dialogAngkatan() {
      const kini = tahunKini(), awal = Math.min(...D.angkatan.keys(), kini - TEPAT), angs = []; for (let a = Math.max(kini - TEPAT + 1, ...D.angkatan.keys()); a >= awal; a--) angs.push(a);
      const sudah = (a) => sah().filter((b) => b.a === a).length + jumlah(D.rekap.filter((r) => r.a === a).map((r) => r.n));
      const brs = angs.map((a) => { const g = D.angkatan.get(a) || {}; return { a, g, n: h("input", { class: "input", inputmode: "numeric", maxlength: 4, value: g.n ?? "", placeholder: "–", "aria-label": `Jumlah mahasiswa ${a}` }), c: h("input", { class: "input", maxlength: 200, value: g.c || "", "aria-label": `Catatan ${a}` }) }; });
      const simpan = (tutup) => async (e) => {
        const ubah = brs.filter((x) => x.n.value.trim() !== String(x.g.n ?? "") || (x.n.value.trim() && x.c.value.trim() !== (x.g.c || "")));
        const salah = ubah.find((x) => x.n.value.trim() && !(/^\d{1,4}$/.test(x.n.value.trim()) && +x.n.value > 0)); if (salah) { toast(`Jumlah mahasiswa angkatan ${salah.a} harus berupa angka.`, "bad"); return salah.n.focus(); }
        if (!ubah.length) return tutup();
        e.target.disabled = true;
        try { await q(SP().rpc("ss_atur_angkatan", { p: ubah.map((x) => ({ a: x.a, n: x.n.value.trim() || null, c: x.c.value.trim() })) })); tutup(); await ambil(); gambar(); toast("Jumlah mahasiswa tersimpan.", "ok"); }
        catch (err) { toast(pesanError(err), "bad"); e.target.disabled = false; }
      };
      bukaDialog({ eyebrow: "Statistik Skripsi", judul: "Jumlah mahasiswa per angkatan", isi: h("div", { class: "ss-isi" }, h("p", { class: "muted", text: "Isi jumlah mahasiswa S1 yang masih aktif sampai sidang (tanpa yang keluar atau pindah). Dipakai untuk menghitung persen sudah ujian dan jumlah yang belum." }),
        h("div", { class: "table-wrap" }, h("table", { class: "data ss-form" }, h("thead", null, h("tr", null, ["Angkatan", "Jumlah mahasiswa", "Sudah ujian", "Catatan"].map((t, i) => h("th", { class: i === 2 ? "num" : "", text: t })))), h("tbody", null, brs.map((x) => h("tr", null, h("td", null, h("b", { text: x.a })), h("td", null, x.n), h("td", { class: "num", text: sudah(x.a) || "–" }), h("td", null, x.c))))))),
        kaki: (tutup) => [btn("Batal", "btn-outline", tutup), btn("Simpan", "btn-primary", simpan(tutup))] });
    }

    /* ============================================================ antarmuka untuk sipintas-eksekutif.js */
    return { tampil, info: () => "Khusus superadmin · ujian dari SIPINTAS → Skripsi · tahun sebelumnya dari arsip Excel", muatUlang: muat };
  };
})();
