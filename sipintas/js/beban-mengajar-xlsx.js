/* ==========================================================================
   SIPINTAS — Pembagian Beban Mengajar → Excel (.xlsx)
   --------------------------------------------------------------------------
   Dimuat saat tombol "Unduh Excel" diklik (sipintas-beban-mengajar.js).
   Susunan mengikuti berkas lama: satu lembar per matriks, lalu Matriks-Gab dan
   BM Gabungan. Semua hasil hitung berupa rumus, jadi berkasnya tetap bisa dipakai
   bila angkanya diubah di Excel:
     jumlah dosen pengampu = SUM kolom (termasuk baris dosen luar)
     beban                 = jumlah kelas × angka × SKS ÷ jumlah dosen pengampu
   Baris dosen SAMA di semua lembar, sehingga rujukan antar lembar tidak bergeser.
   Memakai PizZip (js/vendor) dan menulis XML-nya langsung; tanpa pustaka lain.
   ========================================================================== */
(function () {
  "use strict";

  const esc = (t) => String(t ?? "").replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  const kol = (n) => { let s = ""; while (n > 0) { const m = (n - 1) % 26; s = String.fromCharCode(65 + m) + s; n = (n - m - 1) / 26; } return s; };
  const nilai = (v) => { if (!v) return 0; const [a, b] = String(v).split("/"); return Number(a) / Number(b || 1); };
  const jumlah = (xs) => xs.reduce((a, b) => a + b, 0);
  const bulat = (v) => Math.abs(v - Math.round(v)) < 1e-9;
  /** Daftar baris → rentang rumus, mis. [6,7,8,10] → "D6:D8,D10:D10". */
  function rentang(k, baris) {
    const out = [];
    baris.forEach((r) => { const x = out[out.length - 1]; if (x && x[1] === r - 1) x[1] = r; else out.push([r, r]); });
    return out.map(([a, b]) => `${k}${a}:${k}${b}`).join(",");
  }

  /* ------------------------------------------------------------ gaya sel */
  const DES = 164, CACAH = 165;                                     // format angka: dua desimal / apa adanya; nol ditulis "–"
  const FORMAT = `<numFmts count="2"><numFmt numFmtId="${DES}" formatCode="0.00;-0.00;&quot;–&quot;"/><numFmt numFmtId="${CACAH}" formatCode="General;-General;&quot;–&quot;"/></numFmts>`;
  const GAYA = {
    biasa: {},
    judul: { tebal: 1, ukuran: 13 },
    sub: { tebal: 1 },
    catatan: { miring: 1, warna: "FF5B6B80" },
    label: { garis: 1, tebal: 1 },
    sifat: { garis: 1, rata: "center" },
    sks: { garis: 1, rata: "center", tebal: 1, isi: "FFDCE9FD" },
    pengampu: { garis: 1, rata: "center", tebal: 1, isi: "FFDDF3E4" },
    pengampuPecah: { garis: 1, rata: "center", tebal: 1, isi: "FFDDF3E4", angka: 2 },
    kelas: { garis: 1, rata: "center", isi: "FFFFF3C4" },
    kepala: { garis: 1, rata: "center", tebal: 1, isi: "FFF1F4F8", bungkus: 1 },
    tegak: { garis: 1, rata: "center", tebal: 1, isi: "FFF1F4F8", bungkus: 1, putar: 90, bawah: 1 },
    no: { garis: 1, rata: "center" },
    nama: { garis: 1 },
    sel: { garis: 1, rata: "center" },
    pecah: { garis: 1, rata: "center", angka: 2 },
    hasil: { garis: 1, rata: "right", angka: DES },
    cacah: { garis: 1, rata: "right", angka: CACAH },
    total: { garis: 1, rata: "right", angka: DES, tebal: 1 },
    luarNama: { garis: 1, tebal: 1, isi: "FFFFD58A" },
    luar: { garis: 1, rata: "center", tebal: 1, isi: "FFFFD58A" },
    luarPecah: { garis: 1, rata: "center", tebal: 1, isi: "FFFFD58A", angka: 2 },
    luarHasil: { garis: 1, rata: "right", tebal: 1, isi: "FFFFD58A", angka: DES },
    luarCacah: { garis: 1, rata: "right", tebal: 1, isi: "FFFFD58A", angka: CACAH },
    jumlah: { garis: 1, rata: "right", tebal: 1, isi: "FFF1F4F8", angka: DES },
    jumlahCacah: { garis: 1, rata: "right", tebal: 1, isi: "FFF1F4F8", angka: CACAH },
    jumlahNama: { garis: 1, tebal: 1, isi: "FFF1F4F8" },
  };
  const NO_GAYA = Object.fromEntries(Object.keys(GAYA).map((k, i) => [k, i]));

  function gayaXml() {
    const huruf = [], isi = ['<fill><patternFill patternType="none"/></fill>', '<fill><patternFill patternType="gray125"/></fill>'], xf = [];
    const nomor = (daftar, x) => { const i = daftar.indexOf(x); return i >= 0 ? i : daftar.push(x) - 1; };
    Object.values(GAYA).forEach((g) => {
      const f = nomor(huruf, `<font>${g.tebal ? "<b/>" : ""}${g.miring ? "<i/>" : ""}<sz val="${g.ukuran || 11}"/><color rgb="${g.warna || "FF000000"}"/><name val="Calibri"/><family val="2"/></font>`);
      const p = g.isi ? nomor(isi, `<fill><patternFill patternType="solid"><fgColor rgb="${g.isi}"/><bgColor indexed="64"/></patternFill></fill>`) : 0;
      xf.push(`<xf numFmtId="${g.angka || 0}" fontId="${f}" fillId="${p}" borderId="${g.garis ? 1 : 0}" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">`
        + `<alignment vertical="${g.bawah ? "bottom" : "center"}"${g.rata ? ` horizontal="${g.rata}"` : ""}${g.bungkus ? ' wrapText="1"' : ""}${g.putar ? ` textRotation="${g.putar}"` : ""}/></xf>`);
    });
    const sisi = ["left", "right", "top", "bottom"].map((x) => `<${x} style="thin"><color rgb="FFB8C2CF"/></${x}>`).join("");
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">${FORMAT}`
      + `<fonts count="${huruf.length}">${huruf.join("")}</fonts><fills count="${isi.length}">${isi.join("")}</fills>`
      + `<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border>${sisi}<diagonal/></border></borders>`
      + `<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="${xf.length}">${xf.join("")}</cellXfs>`
      + `<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`;
  }

  /* ------------------------------------------------------------ satu lembar */
  /** Penampung lembar: isi(baris, kolom, gaya, nilai, rumus). Nilai = hasil rumus yang ikut disimpan, agar terbaca juga di pratinjau. */
  function Lembar(nama, { lebar, beku }) {
    const baris = new Map(), tinggi = {}, gabung = [];
    const isi = (r, c, gaya, v, f) => { if (!baris.has(r)) baris.set(r, new Map()); baris.get(r).set(c, { gaya, v, f }); };
    const selXml = (r, c, x) => {
      const awal = `<c r="${kol(c)}${r}" s="${NO_GAYA[x.gaya]}"`, f = x.f ? `<f>${esc(x.f)}</f>` : "";
      if (typeof x.v === "number") return `${awal}>${f}<v>${x.v}</v></c>`;
      if (x.f) return `${awal} t="str">${f}<v>${esc(x.v)}</v></c>`;
      if (x.v === null || x.v === undefined || x.v === "") return `${awal}/>`;
      return `${awal} t="inlineStr"><is><t xml:space="preserve">${esc(x.v)}</t></is></c>`;
    };
    const xml = () => {
      const [, k, b] = beku.match(/^([A-Z]+)(\d+)$/), xk = k.charCodeAt(0) - 65;
      return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>`
        + `<sheetViews><sheetView workbookViewId="0" showGridLines="0"><pane xSplit="${xk}" ySplit="${b - 1}" topLeftCell="${beku}" activePane="bottomRight" state="frozen"/><selection pane="bottomRight" activeCell="${beku}" sqref="${beku}"/></sheetView></sheetViews>`
        + `<sheetFormatPr defaultRowHeight="15"/><cols>${lebar.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${w}" customWidth="1"/>`).join("")}</cols><sheetData>`
        + [...baris.keys()].sort((a, c) => a - c).map((r) => `<row r="${r}"${tinggi[r] ? ` ht="${tinggi[r]}" customHeight="1"` : ""}>${[...baris.get(r).keys()].sort((a, c) => a - c).map((c) => selXml(r, c, baris.get(r).get(c))).join("")}</row>`).join("")
        + `</sheetData>${gabung.length ? `<mergeCells count="${gabung.length}">${gabung.map((g) => `<mergeCell ref="${g}"/>`).join("")}</mergeCells>` : ""}`
        + `<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.5" header="0.3" footer="0.3"/><pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="1"/></worksheet>`;
    };
    return { nama, isi, tinggi, gabung, xml };
  }

  /* ------------------------------------------------------------ isi berkas */
  /** d = { semester, label, labelLain, sksNormal, nAktif, dosen:[{id,nama,purna,hitung}], lembar:[{nama,judul,program,kolom:[{nama,sifat,sks,n,luar,ket,isi:Map}]}], lain:{id:[sarjana,semua]}|null } */
  function buat(d) {
    const dosen = [...d.dosen.filter((x) => !x.purna), ...d.dosen.filter((x) => x.purna)];
    let iT = 0, iP = 0;
    dosen.forEach((x) => { x.no = x.purna ? String.fromCharCode(97 + iP++) : ++iT; });
    const M0 = 10, M1 = M0 + dosen.length - 1, ML = M1 + 1;         // baris dosen di lembar matriks; ML = dosen luar
    const G0 = 6, G1 = G0 + dosen.length - 1, GL = G1 + 1;          // baris dosen di Matriks-Gab & BM Gabungan
    const semester = `SEMESTER ${d.label.toUpperCase()}`, buku = [], lebarNama = Math.min(64, Math.max(30, ...dosen.map((x) => x.nama.length * 0.95 + 2)));
    const gayaKelas = (v, awal) => (bulat(v) ? { hasil: "cacah", luarHasil: "luarCacah", jumlah: "jumlahCacah" }[awal] : awal);

    /* ---------- lembar matriks ---------- */
    const mtx = d.lembar.map((l) => {
      const n = l.kolom.length, a = kol(4), z = kol(3 + n), cK = 4 + n, cB = 5 + n;
      const s = Lembar(l.nama, { lebar: [2, 5, lebarNama, ...l.kolom.map(() => 5.6), 9, 11], beku: `D${M0}` });
      s.isi(2, 2, "judul", `MATRIKS BEBAN TUGAS DOSEN · ${l.judul.toUpperCase()}`); s.isi(3, 2, "sub", semester);
      [[5, "SIFAT MATA KULIAH"], [6, "BOBOT SKS"], [7, "Jumlah dosen pengampu"], [8, "Jumlah kelas"]].forEach(([r, t]) => { s.isi(r, 2, "label", ""); s.isi(r, 3, "label", t); });
      s.isi(9, 2, "kepala", "NO"); s.isi(9, 3, "kepala", "NAMA DOSEN"); s.isi(9, cK, "kepala", "Jumlah kelas"); s.isi(9, cB, "kepala", "Beban riil mengajar (SKS)"); s.tinggi[9] = 150;
      const pengampu = l.kolom.map((k) => jumlah(dosen.map((x) => nilai(k.isi.get(x.id)))) + nilai(k.luar));
      l.kolom.forEach((k, j) => {
        const c = 4 + j, h = kol(c);
        s.isi(5, c, "sifat", k.sifat); s.isi(6, c, "sks", Number(k.sks)); s.isi(7, c, bulat(pengampu[j]) ? "pengampu" : "pengampuPecah", pengampu[j], `SUM(${h}${M0}:${h}${ML})`); s.isi(8, c, "kelas", k.n); s.isi(9, c, "tegak", k.nama);
      });
      const hasil = {};
      [...dosen.map((x) => x.id), null].forEach((id, i) => {        // null = baris dosen luar
        const r = M0 + i, luar = id === null, v = l.kolom.map((k) => (luar ? k.luar : k.isi.get(id)) || "");
        s.isi(r, 2, luar ? "luarNama" : "no", luar ? "" : dosen[i].no); s.isi(r, 3, luar ? "luarNama" : "nama", luar ? "Dosen luar" : dosen[i].nama);
        v.forEach((x, j) => { const p = x && x !== "1"; s.isi(r, 4 + j, luar ? (p ? "luarPecah" : "luar") : p ? "pecah" : "sel", x ? nilai(x) : null, x.includes("/") ? x : ""); });
        const kelas = jumlah(l.kolom.map((k, j) => k.n * nilai(v[j]))), beban = jumlah(l.kolom.map((k, j) => (pengampu[j] ? (k.n * nilai(v[j]) * k.sks) / pengampu[j] : 0)));
        s.isi(r, cK, gayaKelas(kelas, luar ? "luarHasil" : "hasil"), kelas, `SUMPRODUCT(${a}$8:${z}$8,${a}${r}:${z}${r})`);
        s.isi(r, cB, luar ? "luarHasil" : "total", beban, `SUMPRODUCT(${a}${r}:${z}${r}*${a}$8:${z}$8*${a}$6:${z}$6/(${a}$7:${z}$7+(${a}$7:${z}$7=0)))`);
        hasil[luar ? "luar" : id] = { kelas, beban };
      });
      const rJ = ML + 1;
      s.isi(rJ, 2, "jumlahNama", ""); s.isi(rJ, 3, "jumlahNama", "Jumlah"); l.kolom.forEach((_, j) => s.isi(rJ, 4 + j, "jumlahNama", ""));
      [[cK, "kelas"], [cB, "beban"]].forEach(([c, f]) => { const v = jumlah(Object.values(hasil).map((x) => x[f])); s.isi(rJ, c, f === "kelas" ? gayaKelas(v, "jumlah") : "jumlah", v, `SUM(${kol(c)}${M0}:${kol(c)}${ML})`); });
      s.isi(rJ + 2, 3, "catatan", "Beban = jumlah kelas × angka dalam matriks × bobot SKS ÷ jumlah dosen pengampu. Pecahan = sebagian pertemuan, misalnya =4/14.");
      l.kolom.filter((k) => k.ket).forEach((k, i) => s.isi(rJ + 3 + i, 3, "catatan", `${k.nama}: ${k.ket}`));
      buku.push(s);
      return { ...l, hasil, kelas: kol(cK), beban: kol(cB) };
    });

    /* ---------- Matriks-Gab ---------- */
    const PROG = [["S1", "S-1"], ["IUP", "IUP"], ["S2", "S-2"], ["MBR", "S-2 MBR"], ["S3", "S-3"]];
    const rinci = mtx.filter((l) => l.program === "S1" || l.program === "IUP");      // kolom per semester; S2, MBR, S3 cukup di kolom prodinya
    const cR = 6 + PROG.length, G = Lembar("Matriks-Gab", { lebar: [2, 5, lebarNama, 9, 8, ...PROG.map(() => 9), ...rinci.map(() => 9)], beku: `D${G0}` });
    G.isi(2, 2, "judul", "MATRIKS BEBAN TUGAS DOSEN TEKNIK GEODESI"); G.isi(3, 2, "sub", semester); G.tinggi[5] = 32;
    ["No", "Nama dosen", "Total (SKS)", "Kelas", ...PROG.map((p) => p[1]), ...rinci.map((l) => l.nama)].forEach((t, i) => G.isi(5, 2 + i, "kepala", t));
    const gab = {};
    [...dosen.map((x) => x.id), "luar"].forEach((id, i) => {
      const r = G0 + i, rm = M0 + i, luar = id === "luar", gy = luar ? "luarHasil" : "hasil", rujuk = (l, k) => `'${l.nama}'!${k}${rm}`;
      const perProg = PROG.map(([p]) => jumlah(mtx.filter((l) => l.program === p).map((l) => l.hasil[id].beban))), kelas = jumlah(mtx.map((l) => l.hasil[id].kelas));
      G.isi(r, 2, luar ? "luarNama" : "no", luar ? "" : dosen[i].no); G.isi(r, 3, luar ? "luarNama" : "nama", luar ? "Dosen luar" : dosen[i].nama);
      G.isi(r, 4, luar ? "luarHasil" : "total", jumlah(perProg), `SUM(F${r}:J${r})`);
      G.isi(r, 5, gayaKelas(kelas, gy), kelas, mtx.map((l) => rujuk(l, l.kelas)).join("+") || "0");
      PROG.forEach(([p], j) => {
        const kolomRinci = rinci.map((l, x) => (l.program === p ? kol(cR + x) + r : "")).filter(Boolean), l = mtx.find((x) => x.program === p);
        G.isi(r, 6 + j, gy, perProg[j], kolomRinci.length ? kolomRinci.join("+") : l ? rujuk(l, l.beban) : "");
      });
      rinci.forEach((l, x) => G.isi(r, cR + x, gy, l.hasil[id].beban, rujuk(l, l.beban)));
      gab[id] = { total: jumlah(perProg), sarjana: perProg[0] + perProg[1], semua: [jumlah(perProg), kelas, ...perProg, ...rinci.map((l) => l.hasil[id].beban)] };
    });
    G.isi(GL + 1, 2, "jumlahNama", ""); G.isi(GL + 1, 3, "jumlahNama", "Jumlah");
    gab.luar.semua.forEach((_, j) => { const k = kol(4 + j), v = jumlah(Object.values(gab).map((x) => x.semua[j])); G.isi(GL + 1, 4 + j, j === 1 ? gayaKelas(v, "jumlah") : "jumlah", v, `SUM(${k}${G0}:${k}${GL})`); });
    const dihitung = dosen.map((x, i) => (x.hitung ? G0 + i : 0)).filter(Boolean), tot = dosen.filter((x) => x.hitung).map((x) => gab[x.id].total);
    if (tot.length) {
      const rg = rentang("D", dihitung), r = GL + 3, normal = d.nAktif * d.sksNormal;
      G.isi(r, 3, "sub", `Dosen tetap (${tot.length} orang)`);
      [["Terendah", Math.min(...tot), `MIN(${rg})`], ["Tertinggi", Math.max(...tot), `MAX(${rg})`], ["Rata-rata", jumlah(tot) / tot.length, `AVERAGE(${rg})`], ["Total", jumlah(tot), `SUM(${rg})`],
        [`Beban normal (${d.nAktif} dosen aktif × ${String(d.sksNormal).replace(".", ",")} SKS)`, normal, `${d.nAktif}*${d.sksNormal}`], ["Kelebihan mengajar", jumlah(tot) - normal, `D${r + 4}-D${r + 5}`]]
        .forEach(([t, v, f], i) => { G.isi(r + 1 + i, 3, "nama", t); G.isi(r + 1 + i, 4, "total", v, f); });
    }
    buku.push(G);

    /* ---------- BM Gabungan ---------- */
    const B = Lembar("BM Gabungan", { lebar: [2, 5, lebarNama, ...Array(6).fill(10)], beku: `D${G0}` }), gasal = d.semester.endsWith("-1");
    B.isi(2, 2, "judul", "BEBAN MENGAJAR DOSEN TEKNIK GEODESI SETAHUN"); B.isi(3, 2, "sub", `TAHUN AKADEMIK ${d.semester.slice(0, 4)}/${+d.semester.slice(0, 4) + 1}`);
    [[2, "No"], [3, "Nama dosen"]].forEach(([c, t]) => { B.isi(4, c, "kepala", t); B.isi(5, c, "kepala", ""); B.gabung.push(`${kol(c)}4:${kol(c)}5`); });
    [[4, "Prodi sarjana saja"], [7, "Semua prodi"]].forEach(([c, t]) => {
      B.isi(4, c, "kepala", t); B.isi(4, c + 1, "kepala", ""); B.isi(4, c + 2, "kepala", ""); B.gabung.push(`${kol(c)}4:${kol(c + 2)}4`);
      ["Gasal", "Genap", "Rerata"].forEach((x, i) => B.isi(5, c + i, "kepala", x));
    });
    const kolomNilai = Array.from({ length: 6 }, () => []);
    dosen.forEach((x, i) => {
      const r = G0 + i;
      B.isi(r, 2, "no", x.no); B.isi(r, 3, "nama", x.nama);
      [[4, gab[x.id].sarjana, `'Matriks-Gab'!F${r}+'Matriks-Gab'!G${r}`, 0], [7, gab[x.id].total, `'Matriks-Gab'!D${r}`, 1]].forEach(([c, ini, f, j]) => {
        const lain = d.lain ? d.lain[x.id][j] : null, cIni = gasal ? c : c + 1, cLain = gasal ? c + 1 : c;
        const rerata = lain === null ? "" : (ini + lain) / 2, rg = `${kol(c)}${r}:${kol(c + 1)}${r}`;
        B.isi(r, cIni, "hasil", ini, f); B.isi(r, cLain, "hasil", lain); B.isi(r, c + 2, "total", rerata, `IF(COUNT(${rg})=2,AVERAGE(${rg}),"")`);
        if (x.hitung) { kolomNilai[cIni - 4].push(ini); if (lain !== null) { kolomNilai[cLain - 4].push(lain); kolomNilai[c - 2].push(rerata); } }
      });
    });
    if (dihitung.length) {
      B.isi(GL, 2, "jumlahNama", ""); B.isi(GL, 3, "jumlahNama", `Rata-rata ${dihitung.length} dosen tetap`);
      kolomNilai.forEach((xs, j) => { const rg = rentang(kol(4 + j), dihitung); B.isi(GL, 4 + j, "jumlah", xs.length ? jumlah(xs) / xs.length : "", `IF(COUNT(${rg})=0,"",AVERAGE(${rg}))`); });
    }
    if (!d.lain) B.isi(GL + 2, 3, "catatan", `Matriks ${d.labelLain} belum ada. Isi kolomnya untuk mendapatkan rerata.`);
    buku.push(B);

    /* ---------- kemas ---------- */
    const zip = new window.PizZip(), X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n', OD = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", RT = "application/vnd.openxmlformats-officedocument.spreadsheetml";
    zip.file("[Content_Types].xml", `${X}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="${RT}.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="${RT}.styles+xml"/>${buku.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="${RT}.worksheet+xml"/>`).join("")}</Types>`);
    zip.file("_rels/.rels", `${X}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="${OD}/officeDocument" Target="xl/workbook.xml"/></Relationships>`);
    zip.file("xl/workbook.xml", `${X}<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="${OD}"><sheets>${buku.map((s, i) => `<sheet name="${esc(s.nama)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join("")}</sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>`);
    zip.file("xl/_rels/workbook.xml.rels", `${X}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${buku.map((_, i) => `<Relationship Id="rId${i + 1}" Type="${OD}/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join("")}<Relationship Id="rId${buku.length + 1}" Type="${OD}/styles" Target="styles.xml"/></Relationships>`);
    zip.file("xl/styles.xml", gayaXml());
    buku.forEach((s, i) => zip.file(`xl/worksheets/sheet${i + 1}.xml`, s.xml()));
    return zip.generate({ type: "blob", mimeType: `${RT}.sheet`, compression: "DEFLATE" });
  }

  window.BebanMengajarXlsx = { buat };
})();
