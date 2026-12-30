/* ==========================================================================
   SIPORTO — PDF Portofolio Mahasiswa
   Tata letak mengikuti assets/template/template_portofolio_mahasiswa.docx (format SIPORTO v1):
     sampul → A. Deskripsi + Tabel 1 → B. Hasil Asesmen: Gambar 1 (radar CPL), Gambar 2 (batang PI), Gambar 3 (BoK).
   Template Word itu acuan bentuk; dokumennya digambar di sini — bila kalimat/kolom template berubah, ubah juga di sini.
   --------------------------------------------------------------------------
   * Logo & grafik digambar sebagai VEKTOR dan isi berkas dikompres: ± 40 KB per mahasiswa, tetap tajam diperbesar
     berapa pun. Jangan menempel grafik dengan doc.addImage(PNG): PNG berlatar transparan disimpan jsPDF tanpa
     kompresi — itulah sebabnya berkas versi sebelumnya ± 9,5 MB.
   * Huruf Times & Helvetica bawaan PDF (tidak disematkan) — teks bisa dicari dan disalin.
   * Dimuat saat dibutuhkan oleh siporto.js, sesudah jsPDF, autotable, dan (bila ada BoK) d3-hierarchy.
   Pakai: await SiportoPdf.mahasiswa(data) → dokumen jsPDF; SiportoPdf.namaBerkas(nim) → "Portofolio_Mahasiswa_497308.pdf"
   data = { nim, nama, jenjang, kurikulum, standar, cpl: [{kode, deskripsi, nilai}], pi: [{kode, nilai}], bok: {bidang: {sub: poin}} }
          (nilai sudah dibulatkan 2 desimal oleh pemanggil — sama dengan angka di layar dan ekspor CSV; null = belum terukur)
   ========================================================================== */
(function () {
  "use strict";
  const W = 210, H = 297, M = 25.4, ISI = W - 2 * M, BAWAH = H - M, TENGAH = W / 2;   // A4, margin 2,54 cm (mm)
  const PT = 25.4 / 72;                                                                  // 1 pt dalam mm
  const PRODI = {
    S1: { program: "Sarjana", nama: "Teknik Geodesi", singkat: "PSPSTGD" },
    S2: { program: "Magister", nama: "Teknik Geomatika", singkat: "PMPSTGM" },
    S3: { program: "Doktor", nama: "Teknik Geomatika", singkat: "PDPSTGM" },
  };
  const BIRU = "#1565c0", BIRU_MUDA = "#d0e0f2", BATANG = "#3f51b5", KUNING = "#ffc107", KISI = "#dedede", KISI_RADAR = "#c5ced8", ABU = "#555555", HITAM = "#000000";
  // warna tetap per bidang BoK (sama dengan versi lama); bidang baru memakai warna cadangan berurutan
  const WARNA_BOK = { "Survei Keteknikan": "#8dd3c7", "Geodesi Geometri & Fisis": "#ffffb3", "Kadaster & Geoinformatika": "#bebada", "Survei Hidrografi": "#fb8072", "Fotogrametri & PJ": "#80b1d3" };
  const WARNA_CADANGAN = ["#fdb462", "#b3de69", "#fccde5", "#bc80bd", "#ccebc5", "#ffed6f", "#d9d9d9"];

  /* ------------------------------------------------------------------ teks */
  const LUAR_LATIN1 = new Set("ŒœŠšŸŽžƒ–—‘’‚“”„†‡•…‰‹›€™");
  const GANTI = { "≥": ">=", "≤": "<=", "−": "-", "‐": "-", "‑": "-", "→": "->" };
  /** Hanya karakter yang dikenal huruf bawaan PDF; satu karakter asing saja membuat jsPDF merusak seluruh baris. */
  const bersih = (t) => [...String(t ?? "").normalize("NFC").replace(/\s+/g, " ").trim()].map((c) => {
    if (GANTI[c]) return GANTI[c];
    if (c < "\u0100" || LUAR_LATIN1.has(c)) return c;
    const dasar = c.normalize("NFD")[0];
    return dasar < "\u0100" ? dasar : "";
  }).join("");
  /** Nama yang tersimpan kapital semua ditulis biasa di dalam kalimat (sampul tetap kapital); singkatan tanpa vokal (MF., MH.) dibiarkan. */
  const namaKalimat = (n) => (n !== n.toUpperCase() ? n : n.split(" ").map((k) => (/[AIUEOY]/.test(k) ? k.toLowerCase().replace(/(^|[.-])(['‘’]?\p{L})/gu, (_, a, b) => a + b.toUpperCase()) : k)).join(" "));
  const SATUAN = ["Nol", "Satu", "Dua", "Tiga", "Empat", "Lima", "Enam", "Tujuh", "Delapan", "Sembilan", "Sepuluh", "Sebelas"];
  const terbilang = (n) => (n < 12 ? SATUAN[n] : n < 20 ? `${SATUAN[n - 10]} Belas` : `${SATUAN[Math.floor(n / 10)]} Puluh${n % 10 ? " " + SATUAN[n % 10] : ""}`);
  const ada = (v) => v !== null && v !== undefined && !Number.isNaN(Number(v));
  function namaBerkas(nim) {
    const m = /^\d{2}\/(\d+)\//.exec(nim || "");           // angkatan/NIU/fakultas/NIF
    return `Portofolio_Mahasiswa_${m ? m[1] : String(nim || "tanpa_NIM").replace(/\W+/g, "_")}.pdf`;
  }

  /** Lebar teks (mm) seperti yang benar-benar tergambar — getTextWidth memperhitungkan kerning yang tidak ikut ditulis ke PDF. */
  const lebarTeks = (doc, t) => doc.getStringUnitWidth(t, { doKerning: false }) * doc.getFontSize() * PT;
  /** Tulis satu baris [{t, gaya, w}] mulai x; `renggang` = tambahan lebar tiap spasi (mm). Spasi asli dipertahankan agar teks bisa dicari. */
  function tulisBaris(doc, kata, x, y, renggang) {
    const spasi = lebarTeks(doc, " ") + renggang;
    if (renggang) doc.internal.write(`${(renggang / PT).toFixed(3)} Tw`);
    for (let i = 0; i < kata.length;) {
      let j = i, lebar = 0;
      while (j < kata.length && kata[j].gaya === kata[i].gaya) { lebar += kata[j].w + spasi; j++; }
      doc.setFont("times", kata[i].gaya);
      doc.text(kata.slice(i, j).map((k) => k.t).join(" ") + (j < kata.length ? " " : ""), x, y);
      x += lebar; i = j;
    }
    if (renggang) doc.internal.write("0 Tw");
  }
  const RENGGANG_MAKS = 7;   // mm
  /** Tulis baris-baris rata kiri-kanan. Baris terakhir — dan baris yang jaraknya akan terlalu renggang — tetap rata kiri. */
  function ratakan(doc, baris, x, y, lebar, tinggi) {
    baris.forEach((b, i) => {
      const sisa = lebar - b.reduce((a, k) => a + k.w, 0) - (b.length - 1) * lebarTeks(doc, " ");
      const renggang = i < baris.length - 1 && b.length > 1 ? sisa / (b.length - 1) : 0;
      tulisBaris(doc, b, x, y + i * tinggi, renggang > RENGGANG_MAKS ? 0 : renggang);
    });
    return y + baris.length * tinggi;
  }
  const ukurKata = (doc, teks, gaya = "normal") => { doc.setFont("times", gaya); return bersih(teks).split(" ").filter(Boolean).map((t) => ({ t, gaya, w: lebarTeks(doc, t) })); };
  /** Paragraf times 12 spasi 1,5. bagian = [teks | [teks, "italic"]]. Mengembalikan y baris berikutnya. */
  function paragraf(doc, bagian, y) {
    doc.setFontSize(12);
    const kata = bagian.flatMap((b) => (Array.isArray(b) ? ukurKata(doc, b[0], b[1]) : ukurKata(doc, b)));
    doc.setFont("times", "normal");
    const spasi = lebarTeks(doc, " "), baris = [[]];
    let isi = 0;
    kata.forEach((k) => {
      if (isi && isi + spasi + k.w > ISI) { baris.push([]); isi = 0; }
      isi += (isi ? spasi : 0) + k.w; baris[baris.length - 1].push(k);
    });
    return ratakan(doc, baris, M, y, ISI, 12 * PT * 1.5);
  }

  /* ------------------------------------------------------------------ halaman */
  let logo = null;   // operator PDF hasil terjemahan assets/logo_ugm.svg
  async function siapkanLogo() {
    if (logo) return;
    const res = await fetch("assets/logo_ugm.svg");
    if (!res.ok) throw new Error("Logo UGM (assets/logo_ugm.svg) tidak dapat dimuat.");
    const el = new DOMParser().parseFromString(await res.text(), "image/svg+xml");
    const [, , lebar, tinggi] = el.documentElement.getAttribute("viewBox").split(/\s+/).map(Number);
    const OP = { M: "m", L: "l", C: "c", Z: "h" };
    logo = { lebar, tinggi, isi: el.querySelector("path").getAttribute("d").replace(/([MLCZ])([^MLCZ]*)/g, (_, op, k) => `${k} ${OP[op]}\n`) };
  }
  function gambarLogo(doc, x, y, lebar) {
    const s = (lebar / PT) / logo.lebar;
    doc.internal.write("q", "0.2 0.192 0.196 rg", `${s.toFixed(6)} 0 0 ${(-s).toFixed(6)} ${(x / PT).toFixed(3)} ${((H - y) / PT).toFixed(3)} cm\n${logo.isi}f*`, "Q");
  }
  function sampul(doc, d, prodi) {
    doc.setFont("times", "bold"); doc.setFontSize(16); doc.setTextColor(HITAM);
    const tengah = (t, y) => doc.text(t, TENGAH, y, { align: "center" });
    tengah("PORTOFOLIO MAHASISWA", 40);
    const nama = doc.splitTextToSize(bersih(d.nama).toUpperCase(), ISI - 4);
    nama.forEach((t, i) => tengah(t, 50 + i * 7));
    tengah(bersih(d.nim), 60 + (nama.length - 1) * 7);
    gambarLogo(doc, TENGAH - 27.5, 85, 55);
    [`Program ${prodi.program} Program Studi ${prodi.nama.toUpperCase()}`, "Departemen TEKNIK GEODESI", "Fakultas TEKNIK", "UNIVERSITAS GADJAH MADA", String(new Date().getFullYear())]
      .forEach((t, i) => tengah(t, 190 + i * 10));
  }
  /** Tabel 1: baris tidak pernah terpotong antarhalaman; kepala tabel diulang. */
  function tabelCpl(doc, d, y) {
    const tengah = (w) => ({ halign: "center", cellWidth: w });
    doc.autoTable({
      startY: y, margin: M, theme: "grid", rowPageBreak: "avoid",
      head: [["No", "SO", "Deskripsi", "Capaian", "Standar"]],
      body: d.cpl.map((c, i) => [i + 1, `SO-${c.kode}`, bersih(c.deskripsi) || "–", ada(c.nilai) ? Number(c.nilai).toFixed(2) : "–", String(d.standar)]),
      styles: { font: "times", fontSize: 12, cellPadding: 2, textColor: 0, lineColor: 0, lineWidth: 0.15 },
      headStyles: { fontStyle: "bold", halign: "center", valign: "middle", fillColor: [240, 240, 240], textColor: 0 },
      columnStyles: { 0: tengah(10.7), 1: tengah(16), 3: tengah(20), 4: tengah(20) },   // sisanya (92,5 mm) kolom Deskripsi: lebar ini paling sedikit menyisakan celah antarkata
      // kolom Deskripsi digambar sendiri supaya rata kiri-kanan tanpa celah kata yang terlalu lebar
      willDrawCell: ({ section, column, cell }) => { if (section === "body" && column.index === 2) { cell.barisTeks = cell.text; cell.text = [""]; } },
      didDrawCell: ({ section, column, cell }) => {
        if (section !== "body" || column.index !== 2) return;
        const fs = 12 * PT;
        ratakan(doc, cell.barisTeks.map((t) => ukurKata(doc, t)), cell.x + 2, cell.y + 2 + fs * 0.85, cell.width - 4, fs * 1.15);
      },
    });
    return doc.lastAutoTable.finalY;
  }

  /* ------------------------------------------------------------------ grafik (vektor) */
  const garis = (doc, warna, tebal, putus) => { doc.setDrawColor(warna); doc.setLineWidth(tebal); doc.setLineDashPattern(putus || [], 0); };
  function poligon(doc, titik, gaya) {
    const [awal, ...sisa] = titik; let [px, py] = awal;
    doc.lines(sisa.map(([x, y]) => { const v = [x - px, y - py]; [px, py] = [x, y]; return v; }), awal[0], awal[1], [1, 1], gaya, true);
  }
  /** Legenda di tengah atas: [{teks, isi, tepi, putus}] */
  function legenda(doc, y, butir) {
    doc.setFont("helvetica", "normal"); doc.setFontSize(9.5);
    const lebar = butir.map((b) => 9 + 2 + lebarTeks(doc, b.teks));
    let x = TENGAH - (lebar.reduce((a, b) => a + b, 0) + 6 * (butir.length - 1)) / 2;
    butir.forEach((b, i) => {
      if (b.isi) doc.setFillColor(b.isi);
      garis(doc, b.tepi, 0.6, b.putus); doc.rect(x, y, 9, 3.4, b.isi ? "FD" : "S");
      doc.setTextColor(ABU); doc.text(b.teks, x + 11, y + 2.9);
      x += lebar[i] + 6;
    });
    garis(doc, HITAM, 0.2);
  }
  function radar(doc, d, y, tinggi) {
    legenda(doc, y, [{ teks: `Standar (${d.standar})`, tepi: KUNING, putus: [1.5, 1] }, { teks: "Nilai CPL", isi: BIRU_MUDA, tepi: BIRU }]);
    const R = (tinggi - 8 - 14) / 2, cx = TENGAH, cy = y + 8 + 7 + R, n = Math.max(3, d.cpl.length);
    const arah = (i) => { const a = -Math.PI / 2 + (2 * Math.PI * i) / n; return [Math.cos(a), Math.sin(a)]; };
    const titik = (i, v) => { const [c, s] = arah(i), r = (R * Math.min(105, Math.max(0, Number(v) || 0))) / 100; return [cx + c * r, cy + s * r]; };
    const nilai = d.cpl.map((c, i) => titik(i, c.nilai));
    doc.setFillColor(BIRU_MUDA); poligon(doc, nilai, "F");
    garis(doc, KISI_RADAR, 0.15);
    for (let g = 10; g <= 100; g += 10) doc.circle(cx, cy, (R * g) / 100, "S");
    d.cpl.forEach((_, i) => doc.line(cx, cy, ...titik(i, 100)));
    doc.setFont("helvetica", "normal"); doc.setFontSize(8); doc.setTextColor(ABU);
    for (let g = 20; g <= 100; g += 20) doc.text(String(g), cx - 1, cy - (R * g) / 100 + 1, { align: "right" });
    garis(doc, BIRU, 0.8); poligon(doc, nilai, "S");
    garis(doc, KUNING, 0.8, [1.8, 1.3]); poligon(doc, d.cpl.map((_, i) => titik(i, d.standar)), "S");
    garis(doc, BIRU, 0.2); doc.setFillColor(BIRU);
    d.cpl.forEach((c, i) => { if (ada(c.nilai)) doc.circle(...nilai[i], 1.15, "F"); });
    doc.setFontSize(10); doc.setTextColor(ABU);
    d.cpl.forEach((c, i) => { const [a, b] = arah(i); doc.text(`CPL ${c.kode}`, cx + a * (R + 3), cy + b * (R + 4.5) + 1.3, { align: a > 0.2 ? "left" : a < -0.2 ? "right" : "center" }); });
  }
  function batang(doc, d, y, tinggi) {
    legenda(doc, y, [{ teks: `Standar (${d.standar})`, tepi: KUNING, putus: [1.5, 1] }, { teks: "Nilai PI", isi: BATANG, tepi: BATANG }]);
    const maks = Math.ceil(Math.max(100, ...d.pi.filter((p) => ada(p.nilai)).map((p) => Number(p.nilai))) / 10) * 10;
    const x0 = M + 8, lebar = ISI - 8, atas = y + 8, dasar = y + tinggi - 6, sy = (v) => dasar - ((dasar - atas) * Math.max(0, v)) / maks;
    doc.setFont("helvetica", "normal"); doc.setFontSize(8); doc.setTextColor(ABU);
    for (let g = 0; g <= maks; g += 10) { garis(doc, g ? KISI : "#9e9e9e", g ? 0.15 : 0.25); doc.line(x0, sy(g), x0 + lebar, sy(g)); doc.text(String(g), x0 - 1.5, sy(g) + 1, { align: "right" }); }
    const langkah = lebar / Math.max(1, d.pi.length), tebal = Math.min(9, langkah * 0.7);
    const xPi = (i) => x0 + langkah * (i + 0.5);
    doc.setFillColor(BATANG);
    d.pi.forEach((p, i) => { if (ada(p.nilai) && Number(p.nilai) > 0) doc.rect(xPi(i) - tebal / 2, sy(p.nilai), tebal, dasar - sy(p.nilai), "F"); });
    doc.setFontSize(Math.min(8, langkah * 1.9));
    d.pi.forEach((p, i) => doc.text(p.kode, xPi(i), dasar + 4, { align: "center" }));
    garis(doc, KUNING, 0.7, [1.8, 1.3]); doc.line(x0, sy(d.standar), x0 + lebar, sy(d.standar)); garis(doc, HITAM, 0.2);
  }

  const campur = (hex, dgn, p) => "#" + [1, 3, 5].map((i) => Math.round(parseInt(hex.slice(i, i + 2), 16) * (1 - p) + dgn * p).toString(16).padStart(2, "0")).join("");
  /** Coba semua cara membagi kata menjadi ≤ maksBaris baris; pilih yang `ukuran(baris[])`-nya (pt huruf yang muat) terbesar. */
  function pasBaris(teks, maksBaris, ukuran) {
    const kata = teks.split(" "); let terbaik = { fs: -Infinity, baris: [teks] };
    for (let pola = 0; pola < 1 << (kata.length - 1); pola++) {
      const baris = [kata[0]];
      for (let i = 1; i < kata.length; i++) { if (pola & (1 << (i - 1))) baris.push(kata[i]); else baris[baris.length - 1] += " " + kata[i]; }
      if (baris.length > maksBaris) continue;
      const fs = ukuran(baris); if (fs > terbaik.fs + 1e-6) terbaik = { fs, baris };
    }
    return terbaik;
  }
  /** Gelembung bersarang (d3.pack). Isi tiap bidang dikecilkan dengan skala yang sama agar judul bidang mendapat tempat di atasnya. */
  function bok(doc, d, y, tinggi) {
    const bidang = Object.entries(d.bok).map(([nama, sub]) => ({ nama, children: Object.entries(sub).filter(([, v]) => v > 0).map(([n, v]) => ({ nama: n, nilai: v })) })).filter((b) => b.children.length);
    const akar = window.d3.hierarchy({ children: bidang }).sum((x) => x.nilai || 0).sort((a, b) => b.value - a.value);
    window.d3.pack().size([tinggi, tinggi]).padding((n) => (n.depth ? 1 : 2.5))(akar);
    const X = TENGAH - tinggi / 2, SKALA = 0.8, TURUN = 0.155;
    let cadangan = 0;
    garis(doc, "#e3e7eb", 0.2); doc.setFillColor("#f8f9fa"); doc.circle(X + akar.x, y + akar.y, akar.r, "FD");
    (akar.children || []).forEach((b) => {
      const warna = WARNA_BOK[b.data.nama] || WARNA_CADANGAN[cadangan++ % WARNA_CADANGAN.length], cx = X + b.x, cy = y + b.y;
      doc.setFillColor(warna); garis(doc, campur(warna, 0, 0.25), 0.3); doc.circle(cx, cy, b.r, "FD");
      garis(doc, "#ffffff", 0.3); doc.setTextColor("#1f2933");
      b.children.forEach((s) => {
        const sx = cx + (s.x - b.x) * SKALA, sy = cy + (s.y - b.y) * SKALA + b.r * TURUN, r = s.r * SKALA;
        doc.setFillColor(campur(warna, 255, 0.55)); doc.circle(sx, sy, r, "FD");             // teks mengganti warna isi → pasang ulang
        // baris ke-i selebar w (em) muat bila (w/2)² + (jarak dari tengah)² ≤ r²
        doc.setFont("helvetica", "normal"); doc.setFontSize(1);
        const muat = pasBaris(bersih(s.data.nama), 4, (baris) => Math.min(8.5, ...baris.map((t, i) => (r * 0.9) / Math.hypot(lebarTeks(doc, t) / 2, (Math.abs(i - (baris.length - 1) / 2) * 1.12 + 0.36) * PT))));
        if (muat.fs < 1.5) return;   // huruf kecil tetap ditulis: vektor, terbaca saat diperbesar
        doc.setFontSize(muat.fs);
        muat.baris.forEach((t, i) => doc.text(t, sx, sy + ((i - (muat.baris.length - 1) / 2) * 1.12 + 0.35) * muat.fs * PT, { align: "center" }));
      });
      // judul bidang di tudung atas lingkaran: ukuran terbesar yang keempat sudut barisnya masih di dalam lingkaran
      doc.setFont("helvetica", "bold"); doc.setFontSize(1);
      const DASAR = 0.67 * b.r, naik = (n, i, fs) => DASAR + (n - 1 - i) * fs * 1.1 * PT;
      const judul = pasBaris(bersih(b.data.nama), 2, (baris) => {
        for (let fs = 9; fs >= 5; fs -= 0.25) if (baris.every((t, i) => Math.hypot((lebarTeks(doc, t) * fs) / 2, naik(baris.length, i, fs) + 0.72 * fs * PT) <= b.r * 0.96)) return fs;
        return -Math.max(...baris.map((t) => lebarTeks(doc, t)));                       // tidak ada yang muat → pilih yang tersempit
      });
      const fs = Math.max(5, judul.fs);
      doc.setFontSize(fs);
      judul.baris.forEach((t, i) => doc.text(t, cx, cy - naik(judul.baris.length, i, fs), { align: "center" }));
    });
    garis(doc, HITAM, 0.2);
  }

  /* ------------------------------------------------------------------ dokumen */
  async function mahasiswa(d) {
    await siapkanLogo();
    const prodi = PRODI[d.jenjang] || PRODI.S1, singkat = prodi.singkat, nama = namaKalimat(bersih(d.nama)), jumlah = `${terbilang(d.cpl.length)} (${d.cpl.length})`;
    const adaBok = Object.values(d.bok || {}).some((s) => Object.values(s).some((v) => v > 0));
    const doc = new window.jspdf.jsPDF({ orientation: "p", unit: "mm", format: "a4", compress: true, putOnlyUsedFonts: true, floatPrecision: 3 });
    doc.setLanguage("id");
    doc.setProperties({ title: `Portofolio Mahasiswa ${nama} (${bersih(d.nim)})`, author: "Departemen Teknik Geodesi FT UGM", creator: "SIPORTO MyDTGD",
      subject: `Capaian CPL ${singkat} menurut ${bersih(d.kurikulum)}, standar ${d.standar}` });
    sampul(doc, d, prodi);

    doc.addPage();
    const judul = (t, y) => { doc.setFont("times", "bold"); doc.setFontSize(12); doc.setTextColor(HITAM); doc.text(t, M, y); return y + 8; };
    let y = judul("A. Deskripsi", M + 4);
    y = paragraf(doc, [`Dokumen ini merupakan portofolio Mahasiswa Program ${prodi.program} Program Studi ${prodi.nama} (${singkat}) Departemen Teknik Geodesi, Fakultas Teknik, Universitas Gadjah Mada atas nama ${nama}. Pada portofolio ini memuat hasil asesmen dan analisis ketercapaian program studi mahasiswa terhadap Capaian Pembelajaran Lulusan (CPL)/`, ["Student Outcome", "italic"],
      `(SO). ${singkat} memiliki ${jumlah} SO yang digunakan dalam pelaksanaan pendidikan. Keseluruhan SO kemudian dilakukan asesmen dan penilaian sehingga diperoleh rangkuman pada dokumen portofolio mahasiswa ${singkat}. Deskripsi untuk masing-masing SO yakni sebagai berikut:`], y);
    doc.setFont("times", "normal"); doc.text("Tabel 1. Ketercapaian skor mahasiswa untuk masing-masing CPL/SO", M, y + 4);
    y = tabelCpl(doc, d, y + 7) + 12;

    // B: judul + kalimat pengantar selalu sehalaman dengan Gambar 1
    const PENGANTAR = 24, KET = 9, T_BATANG = 80, T_BOK = 135;
    if (y + PENGANTAR + 100 + KET > BAWAH) { doc.addPage(); y = M + 4; }
    y = judul("B. Hasil Asesmen", y);
    y = paragraf(doc, [`Hasil asesmen mahasiswa atas nama ${nama} terhadap ${jumlah} CPL/ SO ${singkat} ditunjukkan pada ${adaBok ? "Gambar 1, Gambar 2 dan Gambar 3" : "Gambar 1 dan Gambar 2"} berikut:`], y);
    const gambar = (tinggi, lukis, keterangan) => {
      if (y + tinggi + KET > BAWAH) { doc.addPage(); y = M; }
      lukis(doc, d, y, tinggi); y += tinggi + 6;
      doc.setFont("times", "normal"); doc.setFontSize(12); doc.setTextColor(HITAM); doc.text(keterangan, TENGAH, y, { align: "center" });
      y += 9;
    };
    // tanpa BoK: Gambar 1 dikecilkan sedikit bila dengan begitu Gambar 2 muat di halaman yang sama
    const sisa = BAWAH - y - KET, berdua = sisa - T_BATANG - 15;
    gambar(Math.min(140, !adaBok && berdua >= 100 ? berdua : sisa), radar, `Gambar 1. Radarchart ketercapaian Mahasiswa terhadap CPL/SO ${singkat}`);
    gambar(T_BATANG, batang, `Gambar 2. Barchart ketercapaian Mahasiswa terhadap PI ${singkat}`);
    if (adaBok) gambar(T_BOK, bok, "Gambar 3. Body of Knowledge kemampuan dan profil mahasiswa");
    return doc;
  }

  window.SiportoPdf = { mahasiswa, namaBerkas };
})();
