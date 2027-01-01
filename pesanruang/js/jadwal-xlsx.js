/* ==========================================================================
   Simulasi Jadwal — penulis berkas Excel (.xlsx) kecil tanpa pustaka
   --------------------------------------------------------------------------
   Dimuat saat tombol "Unduh Excel" diklik. Lembar = { nama, lebar: [..], baris: [[sel, …], …], gabung: ["A1:B1"],
   tinggi: { nomor baris: poin }, beku: "D3", putus: [nomor baris terakhir tiap halaman cetak] }; sel = null | teks | angka | { v, g } dengan g = nama gaya di GAYA.
   Berkas zip ditulis tanpa kompresi (metode 0), jadi tidak perlu pustaka kompresi.
   ========================================================================== */
(function () {
  "use strict";
  const esc = (t) => String(t ?? "").replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  const kol = (n) => { let s = ""; for (; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + ((n - 1) % 26)) + s; return s; };
  const WARNA = { k0: "ECEFF3", k12: "FFF0BD", k34: "CFE0FC", k56: "FFD8AE", k78: "F9CDEE", kiup: "CDEED6", ks2: "BFEFF3", kmbr: "D6E6EA", ks3: "DCD5F8" };
  const GAYA = { biasa: {}, judul: { tebal: 1, ukuran: 14 }, catatan: { warna: "64748B", bungkus: 0 }, kepala: { tebal: 1, warna: "FFFFFF", isi: "0B1F3A", garis: 1, tengah: 1, bungkus: 1 }, hari: { tebal: 1, isi: "F2B705", garis: 1, tengah: 1, bungkus: 1, putar: 90 },
    ruang: { tebal: 1, garis: 1 }, sel: { garis: 1, bungkus: 1 }, tengah: { garis: 1, tengah: 1, bungkus: 1 }, kosong: { garis: 1 }, mati: { garis: 1, isi: "F1F3F6", warna: "64748B", tengah: 1, bungkus: 1 }, salah: { garis: 1, isi: "FDE2E2", warna: "B42318", tengah: 1, bungkus: 1, tebal: 1 } };
  Object.entries(WARNA).forEach(([k, isi]) => { GAYA[k] = { garis: 1, tengah: 1, bungkus: 1, isi, ukuran: 9, tebal: 1 }; });
  const NO = Object.fromEntries(Object.keys(GAYA).map((k, i) => [k, i]));

  function styles() {
    const font = [], isi = ['<fill><patternFill patternType="none"/></fill>', '<fill><patternFill patternType="gray125"/></fill>'], garis = ["<border><left/><right/><top/><bottom/><diagonal/></border>", ["left", "right", "top", "bottom"].reduce((s, x) => `${s}<${x} style="thin"><color rgb="FFB8C2D0"/></${x}>`, "<border>") + "<diagonal/></border>"], xf = [];
    const daftar = (xs, x) => { const i = xs.indexOf(x); return i >= 0 ? i : xs.push(x) - 1; };
    Object.values(GAYA).forEach((g) => {
      const f = daftar(font, `<font>${g.tebal ? "<b/>" : ""}<sz val="${g.ukuran || 10}"/><color rgb="FF${g.warna || "1C2536"}"/><name val="Calibri"/><family val="2"/></font>`);
      const i = g.isi ? daftar(isi, `<fill><patternFill patternType="solid"><fgColor rgb="FF${g.isi}"/><bgColor indexed="64"/></patternFill></fill>`) : 0;
      xf.push(`<xf numFmtId="0" fontId="${f}" fillId="${i}" borderId="${g.garis ? 1 : 0}" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"${g.tengah ? ' horizontal="center"' : ""}${g.bungkus ? ' wrapText="1"' : ""}${g.putar ? ` textRotation="${g.putar}"` : ""}/></xf>`);
    });
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="${font.length}">${font.join("")}</fonts><fills count="${isi.length}">${isi.join("")}</fills><borders count="2">${garis.join("")}</borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="${xf.length}">${xf.join("")}</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`;
  }
  function lembar(s) {
    const baris = s.baris.map((xs, r) => `<row r="${r + 1}"${s.tinggi && s.tinggi[r + 1] ? ` ht="${s.tinggi[r + 1]}" customHeight="1"` : ""}>${xs.map((x, c) => {
      if (x == null) return "";
      const o = typeof x === "object" ? x : { v: x }, a = `r="${kol(c + 1)}${r + 1}" s="${NO[o.g || "biasa"]}"`;
      return o.v == null || o.v === "" ? `<c ${a}/>` : typeof o.v === "number" ? `<c ${a}><v>${o.v}</v></c>` : `<c ${a} t="inlineStr"><is><t xml:space="preserve">${esc(o.v)}</t></is></c>`;
    }).join("")}</row>`).join("");
    const b = s.beku && /^([A-Z]+)(\d+)$/.exec(s.beku), x = b ? [...b[1]].reduce((n, ch) => n * 26 + ch.charCodeAt(0) - 64, 0) - 1 : 0, y = b ? Number(b[2]) - 1 : 0;
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><sheetViews><sheetView workbookViewId="0" showGridLines="0">${b ? `<pane${x ? ` xSplit="${x}"` : ""}${y ? ` ySplit="${y}"` : ""} topLeftCell="${s.beku}" activePane="${x && y ? "bottomRight" : x ? "topRight" : "bottomLeft"}" state="frozen"/>` : ""}</sheetView></sheetViews><sheetFormatPr defaultRowHeight="15"/><cols>${s.lebar.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${w}" customWidth="1"/>`).join("")}</cols><sheetData>${baris}</sheetData>${s.saring ? `<autoFilter ref="${s.saring}"/>` : ""}${s.gabung && s.gabung.length ? `<mergeCells count="${s.gabung.length}">${s.gabung.map((g) => `<mergeCell ref="${g}"/>`).join("")}</mergeCells>` : ""}<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.5" header="0.3" footer="0.3"/><pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>${s.putus && s.putus.length ? `<rowBreaks count="${s.putus.length}" manualBreakCount="${s.putus.length}">${s.putus.map((r) => `<brk id="${r}" max="16383" man="1"/>`).join("")}</rowBreaks>` : ""}</worksheet>`;
  }

  /* ------------------------------------------------------------------ zip tanpa kompresi */
  const TABEL = (() => { const t = new Uint32Array(256); for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } return t; })();
  const crc = (b) => { let c = 0xffffffff; for (let i = 0; i < b.length; i++) c = TABEL[(c ^ b[i]) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  function zip(berkas) {
    const enc = new TextEncoder(), bagian = [], pusat = []; let pos = 0;
    const d = new Date(), tgl = ((d.getFullYear() - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate(), jam = (d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1);
    const tulis = (ukuran, isi) => { const v = new DataView(new ArrayBuffer(ukuran)); isi.forEach(([o, n, x]) => (n === 2 ? v.setUint16(o, x, true) : v.setUint32(o, x, true))); return new Uint8Array(v.buffer); };
    Object.entries(berkas).forEach(([nama, teks]) => {
      const n = enc.encode(nama), b = enc.encode(teks), c = crc(b);
      bagian.push(tulis(30, [[0, 4, 0x04034b50], [4, 2, 20], [6, 2, 0x0800], [8, 2, 0], [10, 2, jam], [12, 2, tgl], [14, 4, c], [18, 4, b.length], [22, 4, b.length], [26, 2, n.length], [28, 2, 0]]), n, b);
      pusat.push(tulis(46, [[0, 4, 0x02014b50], [4, 2, 20], [6, 2, 20], [8, 2, 0x0800], [10, 2, 0], [12, 2, jam], [14, 2, tgl], [16, 4, c], [20, 4, b.length], [24, 4, b.length], [28, 2, n.length], [30, 2, 0], [32, 2, 0], [34, 2, 0], [36, 2, 0], [38, 4, 0], [42, 4, pos]]), n);
      pos += 30 + n.length + b.length;
    });
    const besar = pusat.reduce((n, x) => n + x.length, 0), jumlah = Object.keys(berkas).length;
    return new Blob([...bagian, ...pusat, tulis(22, [[0, 4, 0x06054b50], [8, 2, jumlah], [10, 2, jumlah], [12, 4, besar], [16, 4, pos]])], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" });
  }

  function buat(daftar) {
    const X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>', O = "http://schemas.openxmlformats.org", n = daftar.map((_, i) => i + 1);
    const nama = daftar.map((s) => s.nama.replace(/[\\/?*[\]:]/g, " ").slice(0, 31));
    return zip({
      "[Content_Types].xml": `${X}<Types xmlns="${O}/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${n.map((i) => `<Override PartName="/xl/worksheets/sheet${i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join("")}</Types>`,
      "_rels/.rels": `${X}<Relationships xmlns="${O}/package/2006/relationships"><Relationship Id="rId1" Type="${O}/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
      "xl/workbook.xml": `${X}<workbook xmlns="${O}/spreadsheetml/2006/main" xmlns:r="${O}/officeDocument/2006/relationships"><sheets>${n.map((i) => `<sheet name="${esc(nama[i - 1])}" sheetId="${i}" r:id="rId${i}"/>`).join("")}</sheets>${daftar.some((s) => s.saring) ? `<definedNames>${daftar.map((s, i) => (s.saring ? `<definedName name="_xlnm._FilterDatabase" localSheetId="${i}" hidden="1">'${esc(nama[i])}'!${s.saring.replace(/([A-Z]+)(\d+)/g, "$$$1$$$2")}</definedName>` : "")).join("")}</definedNames>` : ""}</workbook>`,
      "xl/_rels/workbook.xml.rels": `${X}<Relationships xmlns="${O}/package/2006/relationships">${n.map((i) => `<Relationship Id="rId${i}" Type="${O}/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i}.xml"/>`).join("")}<Relationship Id="rId${n.length + 1}" Type="${O}/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`,
      "xl/styles.xml": styles(),
      ...Object.fromEntries(daftar.map((s, i) => [`xl/worksheets/sheet${i + 1}.xml`, lembar(s)])),
    });
  }
  window.JadwalXlsx = { buat, kol };
})();
