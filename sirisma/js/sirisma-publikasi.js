/* ==========================================================================
   SIRISMA — Kinerja Publikasi Dosen (dashboard eksekutif) · Departemen Teknik Geodesi FT UGM · 7 Des 2026
   --------------------------------------------------------------------------
   Pengganti Looker/Data Studio "Database Publikasi Geodesi". Data: sirisma.pub_data (hanya pejabat + admin SIRISMA):
   karya hasil fetch bulanan GAS (Scopus, OpenAlex, SINTA Garuda/Buku, Google Scholar) digabung lintas sumber di database,
   ditambah artikel SIRISMA berstatus Published yang tidak ditemukan di sumber mana pun.
   Tab: Rekap tahunan · Per dosen · Daftar karya · Skor SINTA · Sumber data (superadmin: token, ID peneliti, koreksi).
   Grafik SVG sendiri (pola sama dengan Dashboard Eksekutif SIPINTAS): tooltip, Unduh PNG, CSV, tabel data.
   ========================================================================== */
(function () {
  "use strict";

  window.SirismaPublikasi = function (api) {
    const { h, toast, pesanError, q, S, dialog, bukaBesar, angka, tglIndo } = api;
    const me = () => api.me();
    const NS = "http://www.w3.org/2000/svg";

    /* ------------------------------------------------------------ warna & kategori */
    const SERI = ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300"];
    const TINTA = { kuat: "#0f172a", sedang: "#334155", lemah: "#64748b", grid: "#e5e9f0", sumbu: "#cbd5e1" };
    const FONT = "'Plus Jakarta Sans', 'Segoe UI', Roboto, Arial, sans-serif";
    const BIRU = ["#0b3a75", "#1f5fae", "#4f8fdc", "#93bdf0"];          // Q1 → Q4
    const HIJAU = ["#04553f", "#0b7a59", "#15996f", "#3bb88b", "#77d1ae", "#b4e6d2"]; // S1 → S6
    const GRUP = [
      { k: "jint", label: "Jurnal internasional", warna: SERI[0] },
      { k: "jnas", label: "Jurnal nasional", warna: SERI[2] },
      { k: "pros", label: "Prosiding", warna: SERI[1] },
      { k: "buku", label: "Buku & bab buku", warna: SERI[3] },
    ];
    const KAT = [
      { k: "q1", label: "Jurnal internasional Q1", grup: "jint", warna: BIRU[0] },
      { k: "q2", label: "Jurnal internasional Q2", grup: "jint", warna: BIRU[1] },
      { k: "q3", label: "Jurnal internasional Q3", grup: "jint", warna: BIRU[2] },
      { k: "q4", label: "Jurnal internasional Q4", grup: "jint", warna: BIRU[3] },
      { k: "jint_lain", label: "Jurnal internasional non-Q", grup: "jint", warna: "#a9b8cc" },
      { k: "s1", label: "Jurnal nasional Sinta 1", grup: "jnas", warna: HIJAU[0] },
      { k: "s2", label: "Jurnal nasional Sinta 2", grup: "jnas", warna: HIJAU[1] },
      { k: "s3", label: "Jurnal nasional Sinta 3", grup: "jnas", warna: HIJAU[2] },
      { k: "s4", label: "Jurnal nasional Sinta 4", grup: "jnas", warna: HIJAU[3] },
      { k: "s5", label: "Jurnal nasional Sinta 5", grup: "jnas", warna: HIJAU[4] },
      { k: "s6", label: "Jurnal nasional Sinta 6", grup: "jnas", warna: HIJAU[5] },
      { k: "jnas_lain", label: "Jurnal nasional (akreditasi belum terpetakan)", grup: "jnas", warna: "#b7c9c1" },
      { k: "pros_int", label: "Prosiding internasional", grup: "pros", warna: SERI[1] },
      { k: "pros_nas", label: "Prosiding nasional", grup: "pros", warna: "#f4a882" },
      { k: "buku", label: "Buku", grup: "buku", warna: SERI[3] },
      { k: "bab", label: "Bab buku (book chapter)", grup: "buku", warna: "#f5c95c" },
    ];
    const KMAP = Object.fromEntries(KAT.map((k) => [k.k, k]));
    const SUMBER = { scopus: "Scopus", impor_scopus: "Scopus (arsip)", openalex: "OpenAlex", sinta_garuda: "SINTA Garuda", sinta_buku: "SINTA Buku",
      sinta_scopus: "SINTA (Scopus)", scholar: "Google Scholar", impor_scholar: "Scholar (arsip)", sirisma: "SIRISMA" };
    const JENIS = { jurnal: "Jurnal", prosiding: "Prosiding", buku: "Buku", bab_buku: "Bab buku" };
    const PERINGKAT = { q1: "Q1", q2: "Q2", q3: "Q3", q4: "Q4", non_q: "Non-Q", s1: "Sinta 1", s2: "Sinta 2", s3: "Sinta 3", s4: "Sinta 4", s5: "Sinta 5", s6: "Sinta 6", non_sinta: "Non-Sinta" };
    const KATBUKU = { ajar: "Buku ajar", referensi: "Buku referensi", monograf: "Monograf", lainnya: "Buku lainnya" };
    const BULAN = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];
    const PRODI = { S1: "S1 Teknik Geodesi", S2: "S2 Teknik Geomatika", S3: "S3 Teknik Geomatika" };
    const thIni = new Date().getFullYear();

    /* ------------------------------------------------------------ status tampilan */
    const st = Object.assign({ tab: "rekap", tahun: thIni, kbk: "", hb: "", scholar: false, tersembunyi: false, tabel: {},
      cari: "", kat: "", sumber: "", dosen: "", urut: "total", ukuranSkor: "overall", jenjang: "S1", hal: 1, per: 20 },
      (() => { try { return JSON.parse(sessionStorage.getItem("sirisma.pub") || "{}"); } catch (_) { return {}; } })());
    const simpanSt = () => { try { sessionStorage.setItem("sirisma.pub", JSON.stringify(st)); } catch (_) { /* abaikan */ } };

    let D = null, wadah = null, tip = null, ITEM = [], DMAP = {};

    /* ============================================================ data */
    async function muat(dari, sampai) {
      D = await q(S().rpc("pub_data", { p_dari: dari, p_sampai: sampai }));
      DMAP = Object.fromEntries(D.dosen.map((d) => [d.id, d]));
      siapkan();
    }
    function petaSirisma(a) {
      const k = String(a.indeksasi || "");
      if (a.tipe === "buku") return { jenis: "buku", skala: null, peringkat: null, kategori_buku: a.kategori || null };
      if (a.tipe === "prosiding") return { jenis: "prosiding", skala: k === "pros_nas" ? "nasional" : "internasional" };
      if (/^q[1-4]$/.test(k)) return { jenis: "jurnal", skala: "internasional", peringkat: k };
      if (k === "non_q") return { jenis: "jurnal", skala: "internasional", peringkat: "non_q" };
      if (/^sinta[1-6]$/.test(k)) return { jenis: "jurnal", skala: "nasional", peringkat: "s" + k.slice(5) };
      return { jenis: "jurnal", skala: "nasional", peringkat: "non_sinta" };
    }
    function kategori(x) {
      if (x.jenis === "jurnal") {
        if (x.skala === "nasional" || /^s[1-6]$|^non_sinta$/.test(x.peringkat || "")) return /^s[1-6]$/.test(x.peringkat || "") ? x.peringkat : "jnas_lain";
        return /^q[1-4]$/.test(x.peringkat || "") ? x.peringkat : "jint_lain";
      }
      if (x.jenis === "prosiding") return x.skala === "nasional" ? "pros_nas" : "pros_int";
      if (x.jenis === "buku") return "buku";
      return "bab";
    }
    function siapkan() {
      ITEM = D.karya.map((k) => {
        const scholarSaja = (k.sumber || []).every((s) => /scholar/.test(s));
        const x = { ...k, asal: "fetch", hanyaScholar: scholarSaja && !k.sirisma_id };
        // dikonfirmasi SIRISMA tetapi sumber lain hanya Scholar (jenis ditebak dari nama venue) → pakai klasifikasi SIRISMA
        if (scholarSaja && k.sirisma_id && !k.dikoreksi) Object.assign(x, petaSirisma({ tipe: k.sirisma_tipe, indeksasi: k.sirisma_indeksasi, kategori: k.sirisma_kategori }));
        return x;
      });
      D.sirisma.forEach((a) => ITEM.push({ id: "s:" + a.id, judul: a.judul, tahun: a.tahun, tanggal: a.tanggal, venue: a.venue, url: a.url, doi: null,
        sumber: ["sirisma"], dosen: a.dosen || [], asal: "sirisma", sirisma_id: a.id, sitasi: null, scopus: false, ...petaSirisma(a) }));
      ITEM.forEach((x) => { x.kat = kategori(x); x.grup = KMAP[x.kat].grup; x._cari = [x.judul, x.venue, x.doi, ...(x.dosen || []).map((id) => (DMAP[id] || {}).kode)].join(" ").toLowerCase(); });
    }
    const cocokDosen = (x) => {
      if (!st.kbk && !st.hb) return true;
      return (x.dosen || []).some((id) => { const d = DMAP[id]; return d && (!st.kbk || d.kbk === st.kbk) && (!st.hb || d.homebase === st.hb); });
    };
    /** Karya terhitung: Scholar-saja disertakan hanya bila diminta; yang disembunyikan superadmin tidak dihitung. */
    const terhitung = () => ITEM.filter((x) => (st.scholar || !x.hanyaScholar) && !x.disembunyikan && cocokDosen(x));
    const diTahun = (arr, th) => arr.filter((x) => Number(x.tahun) === Number(th));
    const hitungKat = (arr) => { const c = Object.fromEntries(KAT.map((k) => [k.k, 0])); arr.forEach((x) => { c[x.kat]++; }); return c; };
    const hitungGrup = (arr) => { const c = Object.fromEntries(GRUP.map((g) => [g.k, 0])); arr.forEach((x) => { c[x.grup]++; }); return c; };
    const dosenAktif = () => D.dosen.filter((d) => (!st.kbk || d.kbk === st.kbk) && (!st.hb || d.homebase === st.hb));
    const metrikTerakhir = (d) => (d.metrik && d.metrik.length ? d.metrik[d.metrik.length - 1] : null);
    const nilaiTerakhir = (d, f) => { const m = (d.metrik || []).slice().reverse().find((x) => x[f] !== null && x[f] !== undefined); return m ? m[f] : null; };
    const labelBulan = (iso) => { if (!iso) return "—"; const [y, m] = String(iso).split("-").map(Number); return `${BULAN[m - 1]} ${y}`; };

    /* ============================================================ grafik (SVG) */
    function s(tag, attrs, ...kids) {
      const el = document.createElementNS(NS, tag);
      if (attrs) for (const [k, v] of Object.entries(attrs)) if (v !== null && v !== undefined && v !== false) el.setAttribute(k, String(v));
      kids.flat(Infinity).forEach((k) => { if (k !== null && k !== undefined && k !== false) el.append(k instanceof Node ? k : document.createTextNode(String(k))); });
      return el;
    }
    const teks = (x, y, isi, o = {}) => s("text", { x, y, "font-size": o.size || 11, fill: o.fill || TINTA.lemah, "text-anchor": o.anchor || "start",
      "font-weight": o.weight || null, "dominant-baseline": o.base || null, "font-family": FONT }, isi);
    function batang(x, y, w, hh, warna, arah = "atas", r = 4) {
      if (w <= 0 || hh <= 0) return null;
      r = Math.min(r, arah === "atas" ? w / 2 : hh / 2, arah === "atas" ? hh : w);
      const d = arah === "atas"
        ? `M${x},${y + hh}V${y + r}Q${x},${y} ${x + r},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + hh}Z`
        : `M${x},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + hh - r}Q${x + w},${y + hh} ${x + w - r},${y + hh}H${x}Z`;
      return s("path", { d, fill: warna });
    }
    const lebarTeks = (t, ukuran) => String(t).length * ukuran * 0.56;
    const lebarLabel = (labels, ukuran, maks, batas) => Math.round(Math.min(maks, batas, Math.max(70, ...labels.map((l) => lebarTeks(l, ukuran) + 6))));
    function potongLabel(t, lebar, ukuran) {
      t = String(t);
      if (lebarTeks(t, ukuran) <= lebar - 4) return t;
      const n = Math.max(4, Math.floor((lebar - 4) / (ukuran * 0.56)) - 1);
      return t.slice(0, n) + "…";
    }
    function skala(maks) {
      if (!(maks > 0)) return { maks: 4, langkah: 1 };
      const kasar = maks / 4, p = Math.pow(10, Math.floor(Math.log10(kasar)));
      const langkah = Math.max(1, [1, 2, 5, 10].find((m) => m * p >= kasar) * p);
      return { maks: Math.ceil(maks / langkah) * langkah, langkah };
    }
    function legenda(items) {
      return h("div", { class: "eks-legend" }, items.map((it) =>
        h("span", { class: "eks-leg" }, h("i", { style: { background: it.warna } }), it.label, it.nilai !== undefined ? h("b", { text: " " + it.nilai }) : null)));
    }
    function pasangTip(svg) {
      const tampilTip = (e) => {
        const el = e.target.closest && e.target.closest("[data-tip]");
        if (!el || !el.__tip) { tip.hidden = true; svg.querySelectorAll(".eks-hl").forEach((x) => x.classList.remove("eks-hl")); return; }
        svg.querySelectorAll(".eks-hl").forEach((x) => x !== el && x.classList.remove("eks-hl"));
        el.classList.add("eks-hl");
        const t = el.__tip;
        tip.replaceChildren(h("div", { class: "eks-tip-j", text: t.judul }),
          ...t.baris.map(([v, l, w]) => h("div", { class: "eks-tip-r" }, h("i", { style: { background: w || "transparent" } }), h("b", { text: v }), h("span", { text: l }))),
          ...(t.catatan ? [h("div", { class: "eks-tip-c", text: t.catatan })] : []));
        tip.hidden = false;
        const box = wadah.getBoundingClientRect();
        const cx = (e.clientX ?? (el.getBoundingClientRect().left + 10)) - box.left, cy = (e.clientY ?? el.getBoundingClientRect().top) - box.top;
        const tw = tip.offsetWidth, th = tip.offsetHeight;
        tip.style.left = Math.max(4, Math.min(cx + 14, box.width - tw - 4)) + "px";
        tip.style.top = Math.max(4, cy - th - 12) + "px";
      };
      svg.addEventListener("pointermove", tampilTip);
      svg.addEventListener("pointerdown", tampilTip);
      svg.addEventListener("pointerleave", () => { tip.hidden = true; svg.querySelectorAll(".eks-hl").forEach((x) => x.classList.remove("eks-hl")); });
      svg.addEventListener("focusin", (e) => tampilTip(e));
      svg.addEventListener("focusout", () => { tip.hidden = true; });
    }
    function grafikKolom({ kategori: kat, labelKat, seri, mode = "tumpuk", lebar, tinggi = 280, judulTip, satuan = "karya", aria }) {
      const n = kat.length;
      const x0 = 40, x1 = lebar - 10, y0 = 18, y1 = tinggi - 36;
      const maksData = mode === "tumpuk" ? Math.max(0, ...kat.map((_, i) => seri.reduce((a, sr) => a + (sr.nilai[i] || 0), 0))) : Math.max(0, ...seri.flatMap((sr) => sr.nilai));
      const sk = skala(maksData);
      const yv = (v) => y1 - (v / sk.maks) * (y1 - y0);
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      for (let v = 0; v <= sk.maks; v += sk.langkah) {
        svg.append(s("line", { x1: x0, x2: x1, y1: yv(v), y2: yv(v), stroke: v === 0 ? TINTA.sumbu : TINTA.grid, "stroke-width": 1 }));
        svg.append(teks(x0 - 6, yv(v) + 4, angka(v), { anchor: "end" }));
      }
      const band = (x1 - x0) / Math.max(1, n);
      kat.forEach((k, i) => {
        const bx = x0 + i * band;
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" });
        g.append(s("rect", { x: bx, y: y0 - 8, width: band, height: y1 - y0 + 8, fill: "transparent", class: "eks-band" }));
        const tot = seri.reduce((a, sr) => a + (sr.nilai[i] || 0), 0);
        if (mode === "grup") {
          const m = seri.length, bw = Math.max(2, Math.min(26, (band * 0.78 - (m - 1) * 2) / m));
          const mulai = bx + (band - (m * bw + (m - 1) * 2)) / 2;
          seri.forEach((sr, j) => {
            const v = sr.nilai[i] || 0;
            g.append(batang(mulai + j * (bw + 2), yv(v), bw, y1 - yv(v), sr.warna));
            if (v && n * m <= 28) g.append(teks(mulai + j * (bw + 2) + bw / 2, yv(v) - 4, angka(v), { anchor: "middle", fill: TINTA.sedang, size: 10, weight: 600 }));
          });
        } else {
          const bw = Math.max(3, Math.min(46, band * 0.62)), bx2 = bx + (band - bw) / 2;
          let alas = y1;
          const isi = seri.map((sr) => sr.nilai[i] || 0);
          const terakhir = isi.reduce((a, v, j) => (v > 0 ? j : a), -1);
          isi.forEach((v, j) => {
            if (!v) return;
            const hh = (v / sk.maks) * (y1 - y0), gap = j === terakhir ? 0 : 2;
            g.append(j === terakhir ? batang(bx2, alas - hh, bw, hh, seri[j].warna) : s("rect", { x: bx2, y: alas - hh + gap, width: bw, height: Math.max(0, hh - gap), fill: seri[j].warna }));
            alas -= hh;
          });
          if (tot > 0 && n <= 24) g.append(teks(bx + band / 2, alas - 5, angka(tot), { anchor: "middle", fill: TINTA.sedang, size: 10.5, weight: 600 }));
        }
        g.__tip = { judul: judulTip ? judulTip(i) : labelKat(i), baris: seri.filter((sr) => sr.nilai[i]).map((sr) => [angka(sr.nilai[i] || 0), sr.nama, sr.warna]),
          catatan: `Total ${angka(tot)} ${satuan}` };
        svg.append(g);
        svg.append(teks(bx + band / 2, y1 + 16, labelKat(i), { anchor: "middle" }));
      });
      pasangTip(svg);
      return svg;
    }
    function grafikBatangH({ item, lebar, aria, satuan = "karya", onKlik }) {
      const tb = 28, labelW = lebarLabel(item.map((x) => x.label), 12, lebar * 0.5, 280), x0 = labelW + 10, x1 = lebar - 52;
      const tinggi = item.length * tb + 12;
      const tot = item.reduce((a, x) => a + (x.nilai || 0), 0);
      const sk = skala(Math.max(0, ...item.map((x) => x.nilai)));
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      svg.append(s("line", { x1: x0, x2: x0, y1: 4, y2: tinggi - 6, stroke: TINTA.sumbu }));
      item.forEach((it, i) => {
        const y = 6 + i * tb, w = it.nilai ? Math.max(2, (it.nilai / sk.maks) * (x1 - x0)) : 0;
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" + (onKlik ? " eks-klik" : "") + (it.sorot ? " eks-sorot" : ""), "aria-label": `${it.label}: ${it.nilai}` });
        g.append(s("rect", { x: 0, y: y - 2, width: lebar, height: tb, fill: it.sorot ? "rgba(242,183,5,.12)" : "transparent", class: "eks-band" }));
        g.append(teks(labelW, y + tb / 2 - 2, potongLabel(it.label, labelW, 12), { anchor: "end", fill: it.sorot ? TINTA.kuat : TINTA.sedang, size: 12, base: "middle", weight: it.sorot ? 700 : null }));
        g.append(batang(x0, y + 4, w, tb - 12, it.warna, "kanan"));
        g.append(teks(x0 + w + 6, y + tb / 2 - 2, angka(it.nilai), { fill: TINTA.kuat, size: 12, weight: 700, base: "middle" }));
        g.__tip = { judul: it.judul || it.label, baris: [[angka(it.nilai), satuan + (tot && satuan === "karya" ? ` · ${Math.round((it.nilai / tot) * 100)}%` : ""), it.warna]], catatan: it.catatan || null };
        if (onKlik) { g.addEventListener("click", () => onKlik(it)); g.addEventListener("keydown", (e) => { if (e.key === "Enter") onKlik(it); }); }
        svg.append(g);
      });
      pasangTip(svg);
      return svg;
    }
    function grafikTumpukH({ baris, seri, lebar, onKlik, aria }) {
      const tb = 24, labelW = lebarLabel(baris.map((b) => b.label), 11.5, lebar * 0.42, 240), x0 = labelW + 8, x1 = lebar - 40, atas = 22;
      const tinggi = atas + baris.length * tb + 8;
      const sk = skala(Math.max(0, ...baris.map((b) => b.total)));
      const xv = (v) => (v / sk.maks) * (x1 - x0);
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      for (let v = 0; v <= sk.maks; v += sk.langkah) {
        svg.append(s("line", { x1: x0 + xv(v), x2: x0 + xv(v), y1: atas - 4, y2: tinggi - 6, stroke: v === 0 ? TINTA.sumbu : TINTA.grid }));
        svg.append(teks(x0 + xv(v), atas - 9, angka(v), { anchor: "middle" }));
      }
      baris.forEach((b, i) => {
        const y = atas + i * tb;
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" + (onKlik ? " eks-klik" : ""), role: onKlik ? "button" : null, "aria-label": `${b.label}: ${b.total}` });
        g.append(s("rect", { x: 0, y, width: lebar, height: tb, fill: "transparent", class: "eks-band" }));
        g.append(teks(labelW, y + tb / 2, potongLabel(b.label, labelW, 11.5), { anchor: "end", fill: TINTA.sedang, size: 11.5, base: "middle" }));
        let x = x0;
        const terakhir = b.nilai.reduce((a, v, j) => (v > 0 ? j : a), -1);
        b.nilai.forEach((v, j) => {
          if (!v) return;
          const w = xv(v), gap = j === terakhir ? 0 : 2;
          g.append(j === terakhir ? batang(x, y + 4, w, tb - 8, seri[j].warna, "kanan") : s("rect", { x, y: y + 4, width: Math.max(0, w - gap), height: tb - 8, fill: seri[j].warna }));
          x += w;
        });
        g.append(teks(x + 5, y + tb / 2, angka(b.total), { fill: TINTA.kuat, size: 11.5, weight: 700, base: "middle" }));
        g.__tip = { judul: b.judul || b.label, baris: seri.map((sr, j) => [angka(b.nilai[j]), sr.label, sr.warna]).filter((r, j) => b.nilai[j] > 0),
          catatan: `Total ${angka(b.total)} karya${onKlik ? " · klik untuk rincian" : ""}` };
        if (onKlik) { g.addEventListener("click", () => onKlik(b)); g.addEventListener("keydown", (e) => { if (e.key === "Enter") onKlik(b); }); }
        svg.append(g);
      });
      pasangTip(svg);
      return svg;
    }

    /* ============================================================ unduh */
    async function unduhPng(svg, { judul, sub, legend, nama }) {
      try {
        const vb = svg.viewBox.baseVal, w = vb.width, hh = vb.height;
        const barisLeg = []; let cur = [], lx = 16;
        (legend || []).forEach((it) => {
          const lw = 26 + String(it.label + (it.nilai !== undefined ? " " + it.nilai : "")).length * 6.6;
          if (lx + lw > w - 16 && cur.length) { barisLeg.push(cur); cur = []; lx = 16; }
          cur.push({ ...it, x: lx }); lx += lw;
        });
        if (cur.length) barisLeg.push(cur);
        const atas = 58 + barisLeg.length * 20, bawah = 26;
        const root = s("svg", { xmlns: NS, width: w, height: atas + hh + bawah, viewBox: `0 0 ${w} ${atas + hh + bawah}`, "font-family": FONT });
        root.append(s("rect", { x: 0, y: 0, width: w, height: atas + hh + bawah, fill: "#ffffff" }));
        root.append(teks(16, 26, judul, { size: 16, weight: 800, fill: TINTA.kuat }));
        if (sub) root.append(teks(16, 46, sub, { size: 12, fill: TINTA.lemah }));
        barisLeg.forEach((brs, i) => brs.forEach((it) => {
          const y = 58 + i * 20;
          root.append(s("rect", { x: it.x, y: y + 1, width: 11, height: 11, rx: 2, fill: it.warna }));
          root.append(teks(it.x + 16, y + 11, it.label + (it.nilai !== undefined ? " " + it.nilai : ""), { size: 12, fill: TINTA.sedang }));
        }));
        const isi = svg.cloneNode(true);
        isi.removeAttribute("width"); isi.setAttribute("x", 0); isi.setAttribute("y", atas); isi.setAttribute("width", w); isi.setAttribute("height", hh);
        isi.querySelectorAll(".eks-hl").forEach((x) => x.classList.remove("eks-hl"));
        root.append(isi);
        root.append(teks(16, atas + hh + 17, `SIRISMA · Kinerja Publikasi · Departemen Teknik Geodesi FT UGM · data ${tglIndo(D.hari_ini)}`, { size: 10, fill: TINTA.lemah }));
        const str = new XMLSerializer().serializeToString(root);
        const img = new Image();
        img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(str);
        await img.decode();
        const cv = document.createElement("canvas");
        cv.width = Math.round(w * 2); cv.height = Math.round((atas + hh + bawah) * 2);
        const ctx = cv.getContext("2d");
        ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, cv.width, cv.height);
        ctx.drawImage(img, 0, 0, cv.width, cv.height);
        const blob = await new Promise((res) => cv.toBlob(res, "image/png"));
        const a = h("a", { href: URL.createObjectURL(blob), download: `${nama}.png` });
        document.body.append(a); a.click(); a.remove();
        setTimeout(() => URL.revokeObjectURL(a.href), 4000);
      } catch (e) { console.error(e); toast("Gagal membuat gambar: " + pesanError(e), "bad"); }
    }
    function unduhCsv(nama, kepala, baris) {
      const esc = (v) => { const x = v === null || v === undefined ? "" : String(v); return /[",\n;]/.test(x) ? `"${x.replace(/"/g, '""')}"` : x; };
      const isi = [kepala.map(esc).join(",")].concat(baris.map((r) => r.map(esc).join(","))).join("\r\n");
      const a = h("a", { href: URL.createObjectURL(new Blob(["﻿" + isi], { type: "text/csv;charset=utf-8" })), download: nama });
      document.body.append(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    }
    function kartuGrafik({ id, judul, sub, kontrol, gambar, legend, tabel, png, csv, catatan }) {
      const tabelTampil = !!st.tabel[id];
      const boxTabel = h("div", { class: "table-wrap eks-tabel", hidden: !tabelTampil }, tabel ? tabel() : null);
      const btnTabel = tabel ? h("button", { class: "btn btn-ghost btn-sm no-print", type: "button", "aria-pressed": String(tabelTampil), text: tabelTampil ? "Sembunyikan tabel" : "Lihat tabel",
        on: { click: () => { st.tabel[id] = !st.tabel[id]; simpanSt(); boxTabel.hidden = !st.tabel[id]; btnTabel.textContent = st.tabel[id] ? "Sembunyikan tabel" : "Lihat tabel"; btnTabel.setAttribute("aria-pressed", String(!!st.tabel[id])); } } }) : null;
      const svg = gambar && gambar.querySelector ? (gambar.tagName === "svg" ? gambar : gambar.querySelector("svg")) : null;
      return h("section", { class: "card eks-card", "aria-label": judul, "data-kartu": id },
        h("div", { class: "eks-card-head" },
          h("div", null, h("h3", { text: judul }), sub ? h("p", { class: "muted small", text: sub }) : null),
          h("div", { class: "actions no-print" }, kontrol || null,
            png && svg ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh PNG", on: { click: () => unduhPng(svg, { ...png(), legend }) } }) : null,
            csv ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "CSV", on: { click: csv } }) : null,
            btnTabel)),
        legend && legend.length ? legenda(legend) : null,
        gambar ? h("div", { class: "eks-chart" }, gambar) : null,
        catatan ? h("p", { class: "muted small eks-cat", text: catatan }) : null,
        boxTabel);
    }
    function tabelSederhana(kepala, baris, opsi = {}) {
      return h("table", { class: "data eks-data" },
        h("thead", null, h("tr", null, kepala.map((k, i) => h("th", { class: i && opsi.num !== false ? "num" : "", text: k })))),
        h("tbody", null, baris.map((r) => h("tr", { class: r.__kelas || null }, r.map((v, i) => h("td", { class: i && opsi.num !== false ? "num" : "", text: v ?? "—" }))))));
    }
    const lebarIsi = () => Math.max(300, Math.min(1180, (wadah && wadah.clientWidth ? wadah.clientWidth : 900) - 44));
    const namaBerkas = (x) => x.replace(/[\\/:*?"<>|]+/g, "-").replace(/\s+/g, " ").trim();
    const filterTeks = () => [st.kbk ? `KBK ${st.kbk}` : null, st.hb ? `homebase ${st.hb}` : null, st.scholar ? "termasuk temuan Scholar" : null].filter(Boolean).join(" · ");

    /* ============================================================ RENDER */
    async function render(el, paksa) {
      wadah = el;
      const perlu = !D || paksa || st.tahun < D.dari || st.tahun > D.sampai;
      if (perlu) {
        wadah.replaceChildren(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: "Memuat data publikasi…" })));
        const sampai = Math.max(thIni, st.tahun);
        const dari = Math.min(st.tahun, thIni - 5);
        try { await muat(dari, sampai); }
        catch (e) {
          wadah.replaceChildren(h("div", { class: "notice bad", text: "Data publikasi tidak dapat dimuat: " + pesanError(e) }),
            h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: () => render(el, true) } }));
          return;
        }
      }
      gambarUlang();
      if (!wadah.__resize) {
        let t = null, lebarLama = window.innerWidth;
        wadah.__resize = () => { clearTimeout(t); t = setTimeout(() => {
          if (window.innerWidth === lebarLama) return;
          lebarLama = window.innerWidth;
          if (document.body.contains(wadah)) gambarUlang();
        }, 180); };
        window.addEventListener("resize", wadah.__resize);
      }
    }

    function hero() {
      const tahunOps = []; for (let t = thIni; t >= thIni - 5; t--) tahunOps.push(t);
      const lain = h("select", { class: "input pub-tahun-lain", "aria-label": "Tahun lain", on: { change: (e) => { if (e.target.value) { st.tahun = Number(e.target.value); simpanSt(); render(wadah); } } } },
        h("option", { value: "", text: "Tahun lain…" }), Array.from({ length: thIni - 6 - 2009 }, (_, i) => thIni - 6 - i).map((t) => h("option", { value: t, text: t, selected: st.tahun === t })));
      const j = me().jabatan && !me().superadmin ? me().jabatan : me().superadmin ? "Superadmin" : "Admin SIRISMA";
      return h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
        h("div", { class: "eyebrow", text: "KINERJA PUBLIKASI · DASHBOARD EKSEKUTIF" }),
        h("h1", { text: `Publikasi Dosen ${st.tahun}` }),
        h("p", { text: "Rekap jurnal, prosiding, buku, dan bab buku dosen Departemen Teknik Geodesi — dari Scopus, SINTA (Garuda & Buku), OpenAlex, Google Scholar, dan artikel terbit di SIRISMA. Diperbarui otomatis setiap bulan." }),
        h("div", { class: "actions" },
          h("nav", { class: "seg", "aria-label": "Pilih tahun" }, tahunOps.map((t) =>
            h("button", { type: "button", class: st.tahun === t ? "active" : null, "aria-pressed": String(st.tahun === t), text: String(t),
              on: { click: () => { st.tahun = t; st.hal = 1; simpanSt(); render(wadah); } } }))),
          lain),
        h("div", { class: "hero-meta" }, h("span", { class: "badge gold", text: j }), h("span", { class: "badge", text: `${D.dosen.filter((d) => d.aktif).length} dosen dipantau` }),
          h("span", { class: "badge", text: `${angka(D.sinkron.jumlah_karya)} karya di basis data` })));
    }
    function statusSinkron() {
      const log = (D.sinkron.log || []).filter((l) => l.pemicu !== "impor");
      const akhir = log.find((l) => l.status === "selesai" || l.status === "sebagian");
      const jalan = log.find((l) => l.status === "berjalan");
      if (jalan) return h("div", { class: "notice info pub-status" }, h("b", { text: "Pengambilan data sedang berjalan " }), `(${jalan.dosen_selesai}/${jalan.dosen_total} dosen, mulai ${new Date(jalan.mulai).toLocaleString("id-ID")}). Muat ulang beberapa menit lagi.`);
      if (!akhir) return h("div", { class: "notice warn pub-status" }, h("b", { text: "Data masih dari spreadsheet lama (scraping terakhir 17 April 2026). " }),
        me().superadmin ? "Pasang GAS “SIRISMA Publikasi” di akun official lalu tekan Ambil data sekarang di tab Sumber data agar rekap tahun ini lengkap." : "Data terbaru menunggu pengambilan otomatis berikutnya.");
      return h("p", { class: "muted small pub-status" }, `Data terakhir diambil ${new Date(akhir.selesai).toLocaleString("id-ID", { dateStyle: "long", timeStyle: "short" })} WIB`,
        akhir.status === "sebagian" ? " (sebagian sumber gagal — lihat Sumber data)" : "", ` · pengambilan berikutnya otomatis tanggal 1 setiap bulan.`);
    }
    function filterBar() {
      const kbks = Array.from(new Set(D.dosen.map((d) => d.kbk).filter(Boolean))).sort();
      const sel = (label, nilai, opsi, ubah) => h("div", { class: "field" }, h("label", { text: label }),
        h("select", { class: "input", on: { change: (e) => { ubah(e.target.value); st.hal = 1; simpanSt(); gambarUlang(); } } }, opsi.map(([v, t]) => h("option", { value: v, text: t, selected: String(v) === String(nilai) }))));
      return h("div", { class: "filters no-print" },
        sel("KBK", st.kbk, [["", "Semua KBK"], ...kbks.map((k) => [k, k])], (v) => { st.kbk = v; }),
        sel("Homebase", st.hb, [["", "Semua prodi"], ["S1", PRODI.S1], ["S2", PRODI.S2], ["S3", PRODI.S3]], (v) => { st.hb = v; }),
        h("label", { class: "switch", title: "Google Scholar memuat juga laporan, presentasi, dan karya yang belum tentu publikasi" },
          h("input", { type: "checkbox", checked: st.scholar, on: { change: (e) => { st.scholar = e.target.checked; simpanSt(); gambarUlang(); } } }), "Sertakan temuan Google Scholar saja"),
        h("div", { class: "actions", style: { "margin-left": "auto" } },
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Cetak rekap", on: { click: cetak } }),
          h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "↻ Muat ulang", on: { click: () => render(wadah, true) } })));
    }
    function cetak() {
      if (st.tab !== "rekap") { st.tab = "rekap"; simpanSt(); gambarUlang(); }
      document.body.classList.add("cetak-pub");
      setTimeout(() => { window.print(); setTimeout(() => document.body.classList.remove("cetak-pub"), 500); }, 150);
    }

    function gambarUlang() {
      tip = h("div", { class: "eks-tip", role: "tooltip", hidden: true });
      const tabs = [["rekap", "Rekap tahunan"], ["dosen", "Per dosen"], ["karya", "Daftar karya"], ["sinta", "Skor SINTA"]];
      if (me().superadmin) tabs.push(["sumber", "Sumber data"]);
      if (!tabs.some(([k]) => k === st.tab)) st.tab = "rekap";
      const nav = h("div", { class: "tabs no-print", role: "tablist" }, tabs.map(([k, t]) =>
        h("button", { type: "button", role: "tab", class: st.tab === k ? "active" : "", "aria-selected": String(st.tab === k), text: t, dataset: { tab: k },
          on: { click: () => { st.tab = k; simpanSt(); gambarUlang(); } } })));
      let isi;
      try {
        isi = st.tab === "dosen" ? tabDosen() : st.tab === "karya" ? tabKarya() : st.tab === "sinta" ? tabSinta() : st.tab === "sumber" ? tabSumber() : tabRekap();
      } catch (e) { console.error(e); isi = h("div", { class: "notice bad", text: "Gagal menyusun dashboard: " + pesanError(e) }); }
      wadah.replaceChildren(h("div", { class: "eks-root pub-root" }, hero(), statusSinkron(), filterBar(), nav, isi, tip));
    }

    /* ============================================================ TAB: REKAP */
    function tabRekap() {
      const semua = terhitung(), ini = diTahun(semua, st.tahun), lalu = diTahun(semua, st.tahun - 1);
      const k = hitungKat(ini), kl = hitungKat(lalu), g = hitungGrup(ini), gl = hitungGrup(lalu);
      const jumlah = (c, ks) => ks.reduce((a, x) => a + c[x], 0);
      const delta = (a, b) => { const d = a - b; return d === 0 ? "sama" : (d > 0 ? `+${d}` : `−${-d}`); };
      const tile = (nilai, label, sub, warna, ttl) => h("div", { class: "stat", style: warna ? { "--accent": warna, "--accent-ink": warna } : null, title: ttl || null },
        h("b", { text: angka(nilai) }), h("span", { text: label }), sub ? h("small", { class: "eks-delta", text: sub }) : null);
      const q14 = jumlah(k, ["q1", "q2", "q3", "q4"]), s16 = jumlah(k, ["s1", "s2", "s3", "s4", "s5", "s6"]);
      const tambahan = ini.filter((x) => x.asal === "sirisma").length;
      const scopus = ini.filter((x) => x.scopus).length;
      const tiles = h("div", { class: "stats eks-stats pub-stats" },
        tile(ini.length, `Total karya ${st.tahun}`, `${st.tahun - 1}: ${lalu.length} (${delta(ini.length, lalu.length)})`),
        tile(g.jint, "Jurnal internasional", `Q1–Q4: ${q14} · Q1: ${k.q1}`, GRUP[0].warna),
        tile(g.jnas, "Jurnal nasional", `Sinta 1–6: ${s16} · S1–S2: ${k.s1 + k.s2}`, GRUP[1].warna),
        tile(g.pros, "Prosiding", `internasional ${k.pros_int} · nasional ${k.pros_nas}`, GRUP[2].warna),
        tile(g.buku, "Buku & bab buku", `buku ${k.buku} · bab ${k.bab}`, GRUP[3].warna),
        tile(scopus, "Terindeks Scopus", `${ini.length ? Math.round((scopus / ini.length) * 100) : 0}% dari total`),
        tile(tambahan, "Tambahan dari SIRISMA", "terbit di SIRISMA, belum ada di sumber lain", null, "Artikel berstatus Published di SIRISMA yang tidak ditemukan di Scopus, SINTA, OpenAlex, maupun Scholar"));
      const L = lebarIsi();
      const sub = `Tahun ${st.tahun}${filterTeks() ? " · " + filterTeks() : ""}`;

      // 1. per kategori
      const katItem = KAT.map((x) => ({ label: x.label, nilai: k[x.k], warna: x.warna, catatan: `${st.tahun - 1}: ${kl[x.k]}` })).filter((x) => x.nilai || x.catatan !== `${st.tahun - 1}: 0`);
      const kartuKat = kartuGrafik({ id: "kat", judul: "Rekap per kategori publikasi", sub,
        gambar: ini.length ? grafikBatangH({ item: katItem, lebar: L, aria: "Jumlah karya per kategori" }) : h("p", { class: "muted", text: "Belum ada karya pada tahun ini." }),
        png: () => ({ judul: `Rekap publikasi dosen ${st.tahun} per kategori`, sub: "Departemen Teknik Geodesi FT UGM" + (filterTeks() ? " · " + filterTeks() : ""), nama: namaBerkas(`rekap-publikasi-${st.tahun}`) }),
        csv: () => unduhCsv(`rekap-kategori-${st.tahun}.csv`, ["Kategori", String(st.tahun), String(st.tahun - 1)], KAT.map((x) => [x.label, k[x.k], kl[x.k]])),
        tabel: () => {
          const rows = KAT.map((x) => [x.label, angka(k[x.k]), angka(kl[x.k]), ini.length ? `${Math.round((k[x.k] / ini.length) * 100)}%` : "—"]);
          GRUP.forEach((gg) => rows.push(Object.assign([`Subtotal ${gg.label.toLowerCase()}`, angka(g[gg.k]), angka(gl[gg.k]), ini.length ? `${Math.round((g[gg.k] / ini.length) * 100)}%` : "—"], { __kelas: "sub" })));
          rows.push(Object.assign(["Total", angka(ini.length), angka(lalu.length), "100%"], { __kelas: "total" }));
          return tabelSederhana(["Kategori", String(st.tahun), String(st.tahun - 1), "Porsi"], rows);
        } });

      // 2. tren 6 tahun
      const thn = []; for (let t = Math.max(D.dari, st.tahun - 5); t <= Math.min(D.sampai, Math.max(st.tahun, thIni)); t++) thn.push(t);
      const trenSeri = GRUP.map((gg) => ({ nama: gg.label, warna: gg.warna, nilai: thn.map((t) => diTahun(semua, t).filter((x) => x.grup === gg.k).length) }));
      const kartuTren = kartuGrafik({ id: "tren", judul: "Tren per tahun", sub: `${thn[0]}–${thn[thn.length - 1]}${filterTeks() ? " · " + filterTeks() : ""}` + (thn.includes(thIni) ? ` · ${thIni} berjalan` : ""),
        legend: GRUP.map((gg) => ({ label: gg.label, warna: gg.warna })),
        gambar: grafikKolom({ kategori: thn, labelKat: (i) => String(thn[i]), seri: trenSeri, lebar: L, aria: "Tren publikasi per tahun" }),
        png: () => ({ judul: "Tren publikasi dosen per tahun", sub: `Departemen Teknik Geodesi FT UGM · ${thn[0]}–${thn[thn.length - 1]}`, nama: namaBerkas(`tren-publikasi-${thn[0]}-${thn[thn.length - 1]}`) }),
        csv: () => unduhCsv("tren-publikasi.csv", ["Tahun", ...GRUP.map((gg) => gg.label), "Q1–Q4", "Sinta 1–6", "Total"],
          thn.map((t) => { const a = diTahun(semua, t), kk = hitungKat(a), gg = hitungGrup(a); return [t, gg.jint, gg.jnas, gg.pros, gg.buku, jumlah(kk, ["q1", "q2", "q3", "q4"]), jumlah(kk, ["s1", "s2", "s3", "s4", "s5", "s6"]), a.length]; })),
        tabel: () => tabelSederhana(["Tahun", ...GRUP.map((gg) => gg.label), "Q1–Q4", "Total"],
          thn.map((t) => { const a = diTahun(semua, t), kk = hitungKat(a), gg = hitungGrup(a); return [String(t), gg.jint, gg.jnas, gg.pros, gg.buku, jumlah(kk, ["q1", "q2", "q3", "q4"]), a.length].map(String); })) });

      // 3. per bulan
      const adaTgl = ini.filter((x) => x.tanggal && String(x.tanggal).slice(0, 4) === String(st.tahun));
      const blnSeri = GRUP.map((gg) => ({ nama: gg.label, warna: gg.warna, nilai: BULAN.map((_, m) => adaTgl.filter((x) => x.grup === gg.k && Number(String(x.tanggal).slice(5, 7)) === m + 1).length) }));
      const kartuBulan = kartuGrafik({ id: "bulan", judul: `Per bulan terbit ${st.tahun}`, sub: `${adaTgl.length} dari ${ini.length} karya memiliki tanggal terbit`,
        legend: GRUP.map((gg) => ({ label: gg.label, warna: gg.warna })),
        gambar: grafikKolom({ kategori: BULAN, labelKat: (i) => BULAN[i], seri: blnSeri, lebar: L, tinggi: 250, judulTip: (i) => `${BULAN[i]} ${st.tahun}`, aria: "Publikasi per bulan" }),
        png: () => ({ judul: `Publikasi dosen per bulan ${st.tahun}`, sub: "Departemen Teknik Geodesi FT UGM", nama: namaBerkas(`publikasi-per-bulan-${st.tahun}`) }),
        catatan: "Tanggal mengikuti sumber (cover date Scopus / tanggal terbit OpenAlex). Karya yang hanya memiliki tahun tidak digambar di grafik ini." });

      // 4. per KBK & homebase (satu karya dihitung sekali per kelompok)
      const kbks = Array.from(new Set(D.dosen.map((d) => d.kbk).filter(Boolean))).sort();
      const per = (kunci, nilai) => ini.filter((x) => (x.dosen || []).some((id) => (DMAP[id] || {})[kunci] === nilai));
      const kel = [...kbks.map((x) => ["kbk", x, `KBK ${x}`]), ...["S1", "S2", "S3"].map((x) => ["homebase", x, PRODI[x]])];
      const kelSeri = GRUP.map((gg) => ({ nama: gg.label, warna: gg.warna, nilai: kel.map(([kc, v]) => per(kc, v).filter((x) => x.grup === gg.k).length) }));
      const kartuKel = kartuGrafik({ id: "kel", judul: "Per KBK dan prodi homebase dosen", sub: "Satu karya dihitung sekali per kelompok bila ada ≥1 dosen penulis dari kelompok itu",
        legend: GRUP.map((gg) => ({ label: gg.label, warna: gg.warna })),
        gambar: grafikKolom({ kategori: kel, labelKat: (i) => kel[i][2].replace("Teknik ", "T. "), judulTip: (i) => kel[i][2], seri: kelSeri, mode: "tumpuk", lebar: L, tinggi: 250, aria: "Publikasi per KBK dan prodi" }),
        png: () => ({ judul: `Publikasi ${st.tahun} per KBK dan prodi homebase`, sub: "Departemen Teknik Geodesi FT UGM", nama: namaBerkas(`publikasi-kbk-prodi-${st.tahun}`) }),
        tabel: () => tabelSederhana(["Kelompok", ...GRUP.map((gg) => gg.label), "Q1–Q4", "Total"],
          kel.map(([kc, v, l]) => { const a = per(kc, v), kk = hitungKat(a), gg = hitungGrup(a); return [l, gg.jint, gg.jnas, gg.pros, gg.buku, jumlah(kk, ["q1", "q2", "q3", "q4"]), a.length].map(String); })) });

      // 5. karya terbaru
      const terbaru = ini.slice().sort((a, b) => String(b.tanggal || b.tahun).localeCompare(String(a.tanggal || a.tahun))).slice(0, 8);
      const kartuBaru = h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: "Karya terbaru" }), h("p", { class: "muted small", text: "8 karya terakhir pada tahun terpilih" })),
          h("div", { class: "actions no-print" }, h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Semua karya →", on: { click: () => { st.tab = "karya"; simpanSt(); gambarUlang(); } } }))),
        terbaru.length ? h("div", { class: "pub-list" }, terbaru.map(barisKarya)) : h("p", { class: "muted", text: "Belum ada karya." }));

      return h("div", { class: "pub-rekap" },
        h("div", { class: "print-only pub-cetak-head" }, h("h2", { text: `Rekap Publikasi Dosen Departemen Teknik Geodesi FT UGM — ${st.tahun}` }),
          h("p", { text: `Dicetak ${tglIndo(D.hari_ini)} dari SIRISMA · Kinerja Publikasi${filterTeks() ? " · " + filterTeks() : ""}` })),
        tiles, kartuKat, kartuTren, kartuBulan, kartuKel, kartuBaru);
    }

    /* ============================================================ TAB: PER DOSEN */
    function hitungDosen(arr) {
      return dosenAktif().map((d) => {
        const a = arr.filter((x) => (x.dosen || []).includes(d.id));
        const kk = hitungKat(a), gg = hitungGrup(a);
        return { d, a, kk, gg, total: a.length };
      });
    }
    function tabDosen() {
      const ini = diTahun(terhitung(), st.tahun);
      let rows = hitungDosen(ini);
      const kunci = { total: (r) => r.total, jint: (r) => r.gg.jint, q: (r) => r.kk.q1 + r.kk.q2 + r.kk.q3 + r.kk.q4, sinta: (r) => nilaiTerakhir(r.d, "sinta_overall") || 0,
        sinta3: (r) => nilaiTerakhir(r.d, "sinta_3yr") || 0, nama: null };
      rows.sort(st.urut === "nama" ? (a, b) => a.d.nama.localeCompare(b.d.nama) : (a, b) => kunci[st.urut](b) - kunci[st.urut](a) || a.d.nama.localeCompare(b.d.nama));
      const L = lebarIsi();
      const urut = h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { st.urut = e.target.value; simpanSt(); gambarUlang(); } } },
        [["total", "Urut: total karya"], ["jint", "Urut: jurnal internasional"], ["q", "Urut: Q1–Q4"], ["sinta", "Urut: skor SINTA"], ["sinta3", "Urut: SINTA 3 tahun"], ["nama", "Urut: nama"]]
          .map(([v, t]) => h("option", { value: v, text: t, selected: st.urut === v })));
      const kartu = kartuGrafik({ id: "dosen", judul: `Karya per dosen ${st.tahun}`, sub: "Satu karya bersama dihitung untuk setiap dosen penulisnya · klik dosen untuk rincian",
        kontrol: urut, legend: GRUP.map((gg) => ({ label: gg.label, warna: gg.warna })),
        gambar: grafikTumpukH({ baris: rows.map((r) => ({ label: `${r.d.kode || "—"} · ${r.d.nama}`, judul: r.d.nama_gelar, id: r.d.id, total: r.total, nilai: GRUP.map((gg) => r.gg[gg.k]) })),
          seri: GRUP, lebar: L, aria: "Karya per dosen", onKlik: (b) => rincianDosen(b.id) }),
        png: () => ({ judul: `Publikasi per dosen ${st.tahun}`, sub: "Departemen Teknik Geodesi FT UGM" + (filterTeks() ? " · " + filterTeks() : ""), nama: namaBerkas(`publikasi-per-dosen-${st.tahun}`) }),
        csv: () => unduhCsv(`publikasi-per-dosen-${st.tahun}.csv`,
          ["Kode", "Dosen", "KBK", "Homebase", "Total", "Q1", "Q2", "Q3", "Q4", "Int non-Q", "Sinta 1-2", "Sinta 3-6", "Nas lain", "Prosiding int", "Prosiding nas", "Buku", "Bab buku", "SINTA overall", "SINTA 3yr", "h Scopus", "h Scholar"],
          rows.map((r) => [r.d.kode, r.d.nama_gelar, r.d.kbk, r.d.homebase, r.total, r.kk.q1, r.kk.q2, r.kk.q3, r.kk.q4, r.kk.jint_lain, r.kk.s1 + r.kk.s2,
            r.kk.s3 + r.kk.s4 + r.kk.s5 + r.kk.s6, r.kk.jnas_lain, r.kk.pros_int, r.kk.pros_nas, r.kk.buku, r.kk.bab,
            nilaiTerakhir(r.d, "sinta_overall"), nilaiTerakhir(r.d, "sinta_3yr"), nilaiTerakhir(r.d, "scopus_h"), nilaiTerakhir(r.d, "scholar_h")])) });
      const tabel = h("section", { class: "card eks-card" }, h("div", { class: "eks-card-head" }, h("h3", { text: "Tabel kinerja dosen" }),
        h("p", { class: "muted small", text: "Skor SINTA, h-index Scopus & Scholar dari pengambilan terakhir" })),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data pub-tabel-dosen" },
          h("thead", null, h("tr", null, ["Dosen", "KBK", "HB", "Total", "Q1", "Q2", "Q3", "Q4", "Sinta 1–2", "Sinta 3–6", "Prosiding", "Buku/bab", "SINTA", "SINTA 3th", "h Scopus", "h Scholar"]
            .map((x, i) => h("th", { class: i > 2 ? "num" : "", text: x })))),
          h("tbody", null, rows.map((r) => h("tr", { class: "click", tabindex: 0, on: { click: () => rincianDosen(r.d.id), keydown: (e) => { if (e.key === "Enter") rincianDosen(r.d.id); } } },
            h("td", null, h("b", { text: r.d.kode || "—" }), " ", r.d.nama), h("td", { text: r.d.kbk || "—" }), h("td", { text: r.d.homebase || "—" }),
            ...[r.total, r.kk.q1, r.kk.q2, r.kk.q3, r.kk.q4, r.kk.s1 + r.kk.s2, r.kk.s3 + r.kk.s4 + r.kk.s5 + r.kk.s6, r.gg.pros, r.gg.buku,
              nilaiTerakhir(r.d, "sinta_overall"), nilaiTerakhir(r.d, "sinta_3yr"), nilaiTerakhir(r.d, "scopus_h"), nilaiTerakhir(r.d, "scholar_h")]
              .map((v, i) => h("td", { class: "num" + (i === 0 ? " tebal" : ""), text: v === null || v === undefined ? "—" : angka(v) }))))))));
      return h("div", null, kartu, tabel);
    }
    function rincianDosen(id) {
      const d = DMAP[id]; if (!d) return;
      const semua = terhitung().filter((x) => (x.dosen || []).includes(id));
      const ini = diTahun(semua, st.tahun), kk = hitungKat(ini), gg = hitungGrup(ini);
      const thn = []; for (let t = D.dari; t <= D.sampai; t++) thn.push(t);
      const L = Math.min(860, window.innerWidth - 80);
      const m = metrikTerakhir(d) || {};
      const prof = [d.id_sinta ? ["SINTA", `https://sinta.kemdiktisaintek.go.id/authors/profile/${d.id_sinta}`] : null,
        ...(d.id_scopus || []).map((x) => ["Scopus", `https://www.scopus.com/authid/detail.uri?authorId=${x}`]),
        d.id_scholar ? ["Google Scholar", `https://scholar.google.com/citations?user=${d.id_scholar}`] : null,
        ...(d.id_openalex || []).map((x) => ["OpenAlex", `https://openalex.org/${x}`])].filter(Boolean);
      const isi = h("div", { class: "eks-dlg pub-dlg" },
        h("div", { class: "stats" },
          ...[[ini.length, `Karya ${st.tahun}`], [gg.jint, "Jurnal internasional"], [kk.q1 + kk.q2 + kk.q3 + kk.q4, "Q1–Q4"], [gg.jnas, "Jurnal nasional"], [gg.pros, "Prosiding"], [gg.buku, "Buku & bab"],
            [nilaiTerakhir(d, "sinta_overall"), "Skor SINTA"], [nilaiTerakhir(d, "scopus_h"), "h-index Scopus"]]
            .map(([v, l]) => h("div", { class: "stat" }, h("b", { text: v === null || v === undefined ? "—" : angka(v) }), h("span", { text: l })))),
        prof.length ? h("p", { class: "small" }, "Profil: ", prof.map(([l, u], i) => [i ? " · " : "", h("a", { href: u, target: "_blank", rel: "noopener", text: l })])) : null,
        h("h4", { class: "eks-sub", text: "Tren per tahun" }),
        grafikKolom({ kategori: thn, labelKat: (i) => String(thn[i]), seri: GRUP.map((g2) => ({ nama: g2.label, warna: g2.warna, nilai: thn.map((t) => diTahun(semua, t).filter((x) => x.grup === g2.k).length) })),
          lebar: L, tinggi: 220, aria: "Tren karya dosen" }),
        h("h4", { class: "eks-sub", text: `Karya ${st.tahun} (${ini.length})` }),
        ini.length ? h("div", { class: "pub-list" }, ini.map(barisKarya)) : h("p", { class: "muted", text: "Belum ada karya tercatat pada tahun ini." }),
        m.bulan ? h("p", { class: "muted small", text: `Metrik per ${labelBulan(m.bulan)}.` }) : null);
      bukaBesar(d.nama_gelar, `${d.kode || ""} · KBK ${d.kbk || "—"} · homebase ${d.homebase || "—"}`, isi,
        h("button", { class: "btn btn-outline", type: "button", text: "CSV karya", on: { click: () => csvKarya(ini, `karya-${d.kode || "dosen"}-${st.tahun}.csv`) } }));
    }

    /* ============================================================ TAB: DAFTAR KARYA */
    function badgeKat(x) { const kk = KMAP[x.kat]; return h("span", { class: "badge pub-kat", style: { "--kat": kk.warna }, text: kk.label.replace("Jurnal internasional", "Internasional").replace("Jurnal nasional", "Nasional") }); }
    function barisKarya(x) {
      const url = x.doi ? `https://doi.org/${x.doi}` : x.url;
      const sumber = (x.sumber || []).map((s0) => SUMBER[s0] || s0).filter((v, i, a) => a.indexOf(v) === i);
      return h("article", { class: "pub-item" + (x.disembunyikan ? " sembunyi" : "") },
        h("div", { class: "pub-judul" }, url ? h("a", { href: url, target: "_blank", rel: "noopener", text: x.judul }) : h("span", { text: x.judul })),
        h("div", { class: "pub-meta" },
          badgeKat(x),
          x.scopus ? h("span", { class: "badge", text: "Scopus" }) : null,
          x.top10 ? h("span", { class: "badge gold", text: "Top 10%" }) : null,
          x.kategori_buku && x.jenis === "buku" ? h("span", { class: "badge dim", text: KATBUKU[x.kategori_buku] || x.kategori_buku }) : null,
          x.asal === "sirisma" ? h("span", { class: "badge ok", text: "Tambahan dari SIRISMA" }) : x.sirisma_id ? h("span", { class: "badge ok", text: "Tercatat di SIRISMA" }) : null,
          x.dikoreksi ? h("span", { class: "badge warn", text: "Dikoreksi" }) : null,
          x.disembunyikan ? h("span", { class: "badge bad", text: "Disembunyikan" + (x.alasan ? ": " + x.alasan : "") }) : null,
          h("span", { class: "muted small", text: [x.venue, x.tanggal ? tglIndo(x.tanggal, true) : x.tahun, x.sitasi ? `${x.sitasi} sitasi` : null].filter(Boolean).join(" · ") })),
        h("div", { class: "pub-meta small" },
          h("span", { class: "pub-dosen", text: (x.dosen || []).map((id) => (DMAP[id] || {}).kode || "?").join(", ") || "—" }),
          h("span", { class: "muted", text: "Sumber: " + sumber.join(", ") }),
          me().superadmin && x.asal === "fetch" ? h("button", { class: "btn btn-ghost btn-sm no-print", type: "button", text: "Koreksi", on: { click: () => koreksi(x) } }) : null));
    }
    function csvKarya(arr, nama) {
      unduhCsv(nama, ["Tahun", "Tanggal", "Judul", "Jenis", "Kategori", "Venue", "Penerbit", "DOI", "ISBN", "Scopus", "Top 10%", "Sitasi", "Dosen", "Sumber", "SIRISMA"],
        arr.map((x) => [x.tahun, x.tanggal, x.judul, JENIS[x.jenis] || x.jenis, KMAP[x.kat].label, x.venue, x.penerbit, x.doi, x.isbn, x.scopus ? "ya" : "", x.top10 ? "ya" : "",
          x.sitasi, (x.dosen || []).map((id) => (DMAP[id] || {}).kode).join(" "), (x.sumber || []).join(" "), x.asal === "sirisma" ? "tambahan" : x.sirisma_id ? "tercatat" : ""]));
    }
    function tabKarya() {
      let arr = ITEM.filter((x) => Number(x.tahun) === Number(st.tahun) && cocokDosen(x) && (st.scholar || !x.hanyaScholar) && (st.tersembunyi ? true : !x.disembunyikan));
      if (st.kat) arr = arr.filter((x) => (st.kat.startsWith("g:") ? x.grup === st.kat.slice(2) : x.kat === st.kat));
      if (st.sumber) arr = arr.filter((x) => (x.sumber || []).some((s0) => s0.replace("impor_", "").startsWith(st.sumber)));
      if (st.dosen) arr = arr.filter((x) => (x.dosen || []).includes(st.dosen));
      const cari = st.cari.trim().toLowerCase();
      if (cari) arr = arr.filter((x) => x._cari.includes(cari));
      arr.sort((a, b) => String(b.tanggal || b.tahun).localeCompare(String(a.tanggal || a.tahun)) || a.judul.localeCompare(b.judul));
      const pg = { page: st.hal, size: st.per };
      const daftar = h("div", { class: "pub-list" });
      const pagerBox = h("div");
      const gambarDaftar = () => {
        st.hal = pg.page; st.per = pg.size; simpanSt();
        daftar.replaceChildren(...(arr.length ? api.potong(arr, pg).map(barisKarya) : [h("p", { class: "muted", text: "Tidak ada karya yang cocok." })]));
        pagerBox.replaceChildren(api.pager(arr.length, pg, gambarDaftar, [10, 20, 50, 100]));
      };
      gambarDaftar();
      const sel = (label, nilai, opsi, ubah, cls = "") => h("div", { class: "field " + cls }, h("label", { text: label }),
        h("select", { class: "input", on: { change: (e) => { ubah(e.target.value); st.hal = 1; simpanSt(); gambarUlang(); } } }, opsi.map(([v, t]) => h("option", { value: v, text: t, selected: String(v) === String(nilai) }))));
      const inpCari = h("input", { class: "input", type: "search", placeholder: "Judul, jurnal, DOI, kode dosen…", value: st.cari,
        on: { input: api.debounce((e) => { st.cari = e.target.value; st.hal = 1; simpanSt(); const pos = e.target.selectionStart; gambarUlang(); const el = wadah.querySelector(".pub-cari input"); if (el) { el.focus(); el.setSelectionRange(pos, pos); } }, 300) } });
      return h("div", null,
        h("div", { class: "filters no-print pub-filter-karya" },
          h("div", { class: "field grow pub-cari" }, h("label", { text: "Cari" }), inpCari),
          sel("Kategori", st.kat, [["", "Semua kategori"], ...GRUP.map((g2) => ["g:" + g2.k, "— " + g2.label]), ...KAT.map((x) => [x.k, x.label])], (v) => { st.kat = v; }),
          sel("Sumber", st.sumber, [["", "Semua sumber"], ["scopus", "Scopus"], ["sinta", "SINTA"], ["openalex", "OpenAlex"], ["scholar", "Google Scholar"], ["sirisma", "SIRISMA"]], (v) => { st.sumber = v; }),
          sel("Dosen", st.dosen, [["", "Semua dosen"], ...dosenAktif().map((d) => [d.id, `${d.kode || "—"} · ${d.nama}`])], (v) => { st.dosen = v; }),
          me().superadmin ? h("label", { class: "switch" }, h("input", { type: "checkbox", checked: st.tersembunyi, on: { change: (e) => { st.tersembunyi = e.target.checked; simpanSt(); gambarUlang(); } } }), "Tampilkan yang disembunyikan") : null),
        h("section", { class: "card eks-card" },
          h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: `Daftar karya ${st.tahun}` }), h("p", { class: "muted small", text: `${arr.length} karya${filterTeks() ? " · " + filterTeks() : ""}` })),
            h("div", { class: "actions no-print" }, h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh CSV", on: { click: () => csvKarya(arr, `daftar-karya-${st.tahun}.csv`) } }))),
          daftar, pagerBox));
    }

    /* ---------------------------------------------------------- koreksi (superadmin) */
    function koreksi(x) {
      const f = (label, nama, opsi, nilai) => h("div", { class: "field" }, h("label", { text: label }),
        h("select", { class: "input", name: nama }, opsi.map(([v, t]) => h("option", { value: v, text: t, selected: String(v) === String(nilai || "") }))));
      const asal = (v, peta) => `Hasil fetch${v ? ": " + (peta[v] || v) : ""}`;
      const form = h("form", { class: "form-grid pub-koreksi", on: { submit: (e) => e.preventDefault() } },
        h("p", { class: "muted small span-all", text: "Koreksi tidak ditimpa pengambilan data berikutnya. Pilih “Hasil fetch” untuk kembali ke klasifikasi otomatis." }),
        f("Jenis", "jenis", [["", asal(x.jenis, JENIS)], ...Object.entries(JENIS)], x.dikoreksi ? x.jenis : ""),
        f("Skala", "skala", [["", asal(x.skala, { internasional: "Internasional", nasional: "Nasional" })], ["internasional", "Internasional"], ["nasional", "Nasional"]], x.dikoreksi ? x.skala : ""),
        f("Peringkat (jurnal)", "peringkat", [["", asal(x.peringkat, PERINGKAT)], ...Object.entries(PERINGKAT)], x.dikoreksi ? x.peringkat : ""),
        f("Kategori buku", "kategori_buku", [["", asal(x.kategori_buku, KATBUKU)], ...Object.entries(KATBUKU)], x.dikoreksi ? x.kategori_buku : ""),
        h("div", { class: "field" }, h("label", { text: "Tahun" }), h("input", { class: "input", name: "tahun", inputmode: "numeric", placeholder: `Hasil fetch: ${x.tahun || "—"}`, value: x.dikoreksi ? "" : "" })),
        h("div", { class: "field span-all" }, h("label", { class: "cek" }, h("input", { type: "checkbox", name: "sembunyi", checked: !!x.disembunyikan }), " Sembunyikan (bukan karya dosen / duplikat / bukan publikasi)"),
          h("input", { class: "input", name: "alasan", maxlength: 300, placeholder: "Alasan (opsional)", value: x.alasan || "" })),
        h("div", { class: "field span-all" }, h("label", { text: "Atribusi dosen — hapus centang bila bukan penulis" }),
          h("div", { class: "pub-cek-dosen" }, [...(x.dosen || []).map((id) => [id, true]), ...((x.dosen_ditolak || []).map((id) => [id, false]))].map(([id, on]) =>
            h("label", { class: "cek" }, h("input", { type: "checkbox", name: "dosen", value: id, checked: on }), " ", `${(DMAP[id] || {}).kode || "?"} · ${(DMAP[id] || {}).nama || id}`)))));
      const simpan = async () => {
        const fd = new FormData(form);
        const kor = {}; ["jenis", "skala", "peringkat", "kategori_buku", "tahun"].forEach((k0) => { const v = String(fd.get(k0) || "").trim(); if (v) kor[k0] = v; });
        const centang = new Set(fd.getAll("dosen"));
        const semua = [...(x.dosen || []), ...(x.dosen_ditolak || [])];
        const p = { koreksi: kor, disembunyikan: !!fd.get("sembunyi"), alasan: String(fd.get("alasan") || ""),
          tolak_dosen: semua.filter((id) => !centang.has(id)), pulihkan_dosen: semua.filter((id) => centang.has(id)) };
        try {
          await q(S().rpc("pub_koreksi", { p_id: x.id, p }));
          toast("Koreksi disimpan.", "ok");
          dlg.tutup(true);
          await render(wadah, true);
        } catch (e) { toast(pesanError(e), "bad"); }
      };
      const dlg = bukaBesar(x.judul, "Koreksi karya · superadmin", form, [
        h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => dlg.tutup(true) } }),
        h("button", { class: "btn btn-primary", type: "button", text: "Simpan koreksi", on: { click: simpan } })]);
    }

    /* ============================================================ TAB: SKOR SINTA */
    function tabSinta() {
      const L = lebarIsi();
      const ds = dosenAktif().filter((d) => d.aktif);
      const f = st.ukuranSkor === "3yr" ? "sinta_3yr" : "sinta_overall";
      const baris = ds.map((d) => ({ d, v: nilaiTerakhir(d, f), awal: (d.metrik || []).find((m) => m[f] !== null && m[f] !== undefined) }))
        .filter((r) => r.v !== null).sort((a, b) => b.v - a.v);
      const segUkuran = h("div", { class: "eks-seg", role: "group" }, [["overall", "Overall"], ["3yr", "3 tahun"]].map(([k0, t]) =>
        h("button", { type: "button", class: st.ukuranSkor === k0 ? "active" : "", "aria-pressed": String(st.ukuranSkor === k0), text: t, on: { click: () => { st.ukuranSkor = k0; simpanSt(); gambarUlang(); } } })));
      const totalSkor = baris.reduce((a, r) => a + r.v, 0);
      const kartuDosen = kartuGrafik({ id: "sintadosen", judul: `Skor SINTA dosen (${st.ukuranSkor === "3yr" ? "3 tahun" : "overall"})`,
        sub: `Total ${angka(totalSkor)} · ${baris.length} dosen · pengambilan terakhir`, kontrol: segUkuran,
        gambar: baris.length ? grafikBatangH({ item: baris.map((r) => ({ label: `${r.d.kode} · ${r.d.nama}`, judul: r.d.nama_gelar, nilai: r.v, warna: SERI[0], satuan: "skor",
          catatan: r.awal && r.awal.bulan ? `Sejak ${labelBulan(r.awal.bulan)}: ${r.v - r.awal[f] >= 0 ? "+" : ""}${angka(r.v - r.awal[f])}` : null })), lebar: L, satuan: "skor", aria: "Skor SINTA dosen", onKlik: (it) => { const r = baris.find((b) => `${b.d.kode} · ${b.d.nama}` === it.label); if (r) rincianDosen(r.d.id); } })
          : h("p", { class: "muted", text: "Belum ada skor SINTA." }),
        png: () => ({ judul: `Skor SINTA dosen (${st.ukuranSkor === "3yr" ? "3 tahun" : "overall"})`, sub: "Departemen Teknik Geodesi FT UGM", nama: namaBerkas(`skor-sinta-dosen-${st.ukuranSkor}`) }),
        csv: () => unduhCsv("skor-sinta-dosen.csv", ["Kode", "Dosen", "SINTA overall", "SINTA 3yr", "Affil", "Affil 3yr", "h Scopus", "Dokumen Scopus", "Sitasi Scopus", "h Scholar", "i10 Scholar", "Sitasi Scholar", "Per bulan"],
          ds.map((d) => { const m = metrikTerakhir(d) || {}; return [d.kode, d.nama_gelar, nilaiTerakhir(d, "sinta_overall"), nilaiTerakhir(d, "sinta_3yr"), nilaiTerakhir(d, "affil_overall"), nilaiTerakhir(d, "affil_3yr"),
            nilaiTerakhir(d, "scopus_h"), nilaiTerakhir(d, "scopus_dokumen"), nilaiTerakhir(d, "scopus_sitasi"), nilaiTerakhir(d, "scholar_h"), nilaiTerakhir(d, "scholar_i10"), nilaiTerakhir(d, "scholar_sitasi"), m.bulan]; })) });
      const jj = st.jenjang;
      const pr = D.prodi.filter((p) => p.jenjang === jj).sort((a, b) => (st.ukuranSkor === "3yr" ? b.skor_3yr - a.skor_3yr : b.skor_overall - a.skor_overall));
      const segJ = h("div", { class: "eks-seg", role: "group" }, ["S1", "S2", "S3"].map((x) =>
        h("button", { type: "button", class: jj === x ? "active" : "", "aria-pressed": String(jj === x), text: x, on: { click: () => { st.jenjang = x; simpanSt(); gambarUlang(); } } })));
      const ugm = pr.find((p) => p.ugm);
      const kartuProdi = kartuGrafik({ id: "sintaprodi", judul: `Skor SINTA prodi ${jj} — pembanding nasional`, kontrol: segJ,
        sub: ugm ? `UGM peringkat ${pr.indexOf(ugm) + 1} dari ${pr.length} (${st.ukuranSkor === "3yr" ? "3 tahun" : "overall"}) · per ${tglIndo(ugm.per_tanggal)}` : "",
        gambar: pr.length ? grafikBatangH({ item: pr.map((p) => ({ label: `${p.universitas.replace("Universitas ", "U. ").replace("Institut Teknologi ", "IT ")}`, judul: `${p.universitas} — ${p.prodi}`, sorot: p.ugm,
          nilai: st.ukuranSkor === "3yr" ? p.skor_3yr : p.skor_overall, warna: p.ugm ? "#f2b705" : "#93bdf0" })), lebar: L, satuan: "skor", aria: "Skor SINTA prodi" })
          : h("p", { class: "muted", text: "Belum ada data prodi." }),
        png: () => ({ judul: `Skor SINTA prodi ${jj} (${st.ukuranSkor === "3yr" ? "3 tahun" : "overall"})`, sub: "Pembanding prodi geodesi/geomatika nasional", nama: namaBerkas(`skor-sinta-prodi-${jj}`) }),
        tabel: () => tabelSederhana(["Universitas", "Prodi", "Overall", "3 tahun", "Produktivitas", "Per tanggal"],
          pr.map((p) => Object.assign([p.universitas, p.prodi, angka(p.skor_overall), angka(p.skor_3yr), p.produktivitas === null ? "—" : angka(p.produktivitas), tglIndo(p.per_tanggal, true)], { __kelas: p.ugm ? "sorot" : null })), { num: false }) });
      return h("div", null, kartuDosen, kartuProdi);
    }

    /* ============================================================ TAB: SUMBER DATA (superadmin) */
    function tabSumber() {
      const sk = D.sinkron;
      const kontak = sk.kontak_terakhir_at ? new Date(sk.kontak_terakhir_at).toLocaleString("id-ID") : "belum pernah";
      const tahunSel = h("select", { class: "input", "aria-label": "Tahun mulai pengambilan", on: { change: async (e) => {
        try { await q(S().rpc("pub_atur", { p: { tahun_mulai: e.target.value || null } })); toast("Tahun mulai disimpan.", "ok"); render(wadah, true); } catch (err) { toast(pesanError(err), "bad"); }
      } } }, h("option", { value: "", text: `Otomatis (tahun lalu: ${thIni - 1})`, selected: !sk.tahun_mulai_atur }),
        Array.from({ length: thIni - 2014 }, (_, i) => thIni - i).map((t) => h("option", { value: t, text: `Sejak ${t}`, selected: sk.tahun_mulai_atur === t })));
      const btnAmbil = h("button", { class: "btn btn-primary", type: "button", disabled: !sk.token_ada, text: sk.diminta_at ? "Menunggu GAS…" : "Ambil data sekarang",
        on: { click: async () => {
          try { await q(S().rpc("pub_minta_ambil")); toast("Permintaan dikirim. GAS memeriksa permintaan setiap 15 menit.", "ok"); render(wadah, true); } catch (e) { toast(pesanError(e), "bad"); }
        } } });
      const btnToken = h("button", { class: "btn btn-outline", type: "button", text: sk.token_ada ? "Buat token baru" : "Buat token GAS", on: { click: buatToken } });
      const status = h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: "Pengambilan data otomatis (GAS)" }),
          h("p", { class: "muted small", text: "GAS “SIRISMA Publikasi” di akun official geodesi@ugm.ac.id · bulanan (tanggal 1, 02.00 WIB) + permintaan manual" }))),
        h("dl", { class: "kv pub-kv" },
          h("dt", { text: "Token GAS" }), h("dd", { text: sk.token_ada ? `ada (dibuat ${new Date(sk.token_dibuat_at).toLocaleString("id-ID")})` : "belum dibuat" }),
          h("dt", { text: "Kontak terakhir GAS" }), h("dd", { text: `${kontak}${sk.versi_gas ? " · " + sk.versi_gas : ""}` }),
          h("dt", { text: "Permintaan manual" }), h("dd", { text: sk.diminta_at ? `menunggu sejak ${new Date(sk.diminta_at).toLocaleString("id-ID")} (${sk.diminta_oleh || "—"})` : "tidak ada" }),
          h("dt", { text: "Karya di basis data" }), h("dd", { text: angka(sk.jumlah_karya) })),
        h("div", { class: "actions" }, h("div", { class: "field" }, h("label", { text: "Ambil karya sejak" }), tahunSel), btnAmbil, btnToken),
        !sk.token_ada ? h("div", { class: "notice warn", text: "Buat token, simpan sebagai Script Property PUB_TOKEN di GAS, lalu jalankan cekKoneksi() dan pasangPemicu()." }) : null);
      const log = h("section", { class: "card eks-card" }, h("h3", { text: "Riwayat pengambilan" }),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" },
          h("thead", null, h("tr", null, ["#", "Mulai", "Pemicu", "Status", "Dosen", "Baru", "Diperbarui", "Item per sumber", "Catatan"].map((x) => h("th", { text: x })))),
          h("tbody", null, (sk.log || []).map((l) => h("tr", null,
            h("td", { text: String(l.id) }), h("td", { text: new Date(l.mulai).toLocaleString("id-ID", { dateStyle: "medium", timeStyle: "short" }) }),
            h("td", { text: l.pemicu }), h("td", null, h("span", { class: "badge " + (l.status === "selesai" ? "ok" : l.status === "berjalan" ? "" : l.status === "sebagian" ? "warn" : "bad"), text: l.status })),
            h("td", { text: `${l.dosen_selesai}/${l.dosen_total}` }), h("td", { class: "num", text: angka(l.karya_baru) }), h("td", { class: "num", text: angka(l.karya_diperbarui) }),
            h("td", { class: "small", text: Object.entries(l.per_sumber || {}).map(([k0, v]) => `${SUMBER[k0] || k0} ${v}`).join(" · ") || "—" }),
            h("td", { class: "small" }, l.catatan || "", (l.galat || []).length ? h("details", null, h("summary", { text: `${l.galat.length} galat` }), h("ul", { class: "pub-galat" }, l.galat.slice(0, 50).map((g0) => h("li", { text: g0 })))) : null)))))));
      const ds = D.dosen.slice().sort((a, b) => String(a.kode || "~").localeCompare(String(b.kode || "~")));
      const idTabel = h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: "Identitas peneliti dosen" }),
          h("p", { class: "muted small", text: "ID OpenAlex ditemukan otomatis lewat DOI; tolak ID yang bukan milik dosen agar tidak ditambahkan lagi." }))),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" },
          h("thead", null, h("tr", null, ["Dosen", "SINTA", "Scopus", "Scholar", "OpenAlex", "Status", ""].map((x) => h("th", { text: x })))),
          h("tbody", null, ds.map((d) => h("tr", null,
            h("td", null, h("b", { text: d.kode || "—" }), " ", d.nama),
            h("td", { class: "small", text: d.id_sinta || "—" }), h("td", { class: "small", text: (d.id_scopus || []).join(", ") || "—" }),
            h("td", { class: "small", text: d.id_scholar || "—" }), h("td", { class: "small", text: (d.id_openalex || []).join(", ") || "—" }),
            h("td", null, h("span", { class: "badge " + (d.aktif ? "ok" : "dim"), text: d.aktif ? "Di-fetch" : "Tidak di-fetch" })),
            h("td", null, h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Ubah", on: { click: () => ubahDosen(d) } }))))))));
      return h("div", null, status, log, idTabel);
    }
    async function buatToken() {
      const ok = await dialog({ title: "Buat token GAS baru?", ok: "Buat token", body: "Token lama langsung tidak berlaku. Simpan token baru sebagai Script Property PUB_TOKEN di GAS “SIRISMA Publikasi”." });
      if (!ok) return;
      try {
        const tok = await q(S().rpc("pub_buat_token"));
        const f = h("input", { class: "input", readonly: true, value: tok, "aria-label": "Token" });
        const dlg = document.getElementById("dialog");
        dlg.replaceChildren(h("div", { class: "dlg-body" }, h("h2", { text: "Token GAS publikasi" }),
          h("p", { text: "Token hanya ditampilkan sekali. Simpan sebagai Script Property PUB_TOKEN di project GAS “SIRISMA Publikasi” (akun geodesi@ugm.ac.id), lalu jalankan cekKoneksi()." }), f),
          h("div", { class: "dlg-foot" },
            h("button", { class: "btn btn-outline", type: "button", text: "Salin", on: { click: async () => { try { await navigator.clipboard.writeText(tok); toast("Token disalin.", "ok"); } catch (_) { f.select(); } } } }),
            h("button", { class: "btn btn-primary", type: "button", text: "Selesai", on: { click: () => { dlg.close(); render(wadah, true); } } })));
        dlg.showModal(); f.select();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    function ubahDosen(d) {
      const inp = (label, nama, nilai, ph, bantu) => h("div", { class: "field" }, h("label", { text: label }), h("input", { class: "input", name: nama, value: nilai || "", placeholder: ph || "" }),
        bantu ? h("small", { class: "muted", text: bantu }) : null);
      const form = h("form", { class: "form-grid", on: { submit: (e) => e.preventDefault() } },
        inp("ID SINTA", "id_sinta", d.id_sinta, "mis. 6923945", "Angka di URL sinta…/authors/profile/<ID>"),
        inp("ID Scopus (pisahkan koma)", "id_scopus", (d.id_scopus || []).join(", "), "mis. 58730229200", "Author ID di Scopus; boleh lebih dari satu profil"),
        inp("ID Google Scholar", "id_scholar", d.id_scholar, "12 karakter", "Parameter user= di URL profil Scholar"),
        inp("ORCID", "orcid", d.orcid, "0000-0000-0000-0000"),
        inp("ID OpenAlex (pisahkan koma)", "id_openalex", (d.id_openalex || []).join(", "), "A5…", "Ditemukan otomatis; hapus yang salah dan masukkan ke kolom tolak"),
        inp("OpenAlex ditolak (pisahkan koma)", "openalex_tolak", (d.openalex_tolak || []).join(", "), "A5…", "ID ini tidak akan ditambahkan lagi oleh GAS"),
        h("div", { class: "field span-all" }, h("label", { class: "cek" }, h("input", { type: "checkbox", name: "aktif", checked: d.aktif !== false }), " Di-fetch setiap bulan (hapus centang untuk dosen pensiun/pindah)")),
        h("div", { class: "field span-all" }, h("label", { text: "Catatan" }), h("input", { class: "input", name: "catatan", maxlength: 500, value: d.catatan || "" })));
      const daftar = (v) => String(v || "").split(/[\s,;]+/).map((x) => x.trim()).filter(Boolean);
      const simpan = async () => {
        const fd = new FormData(form);
        const p = { id_sinta: fd.get("id_sinta"), id_scopus: daftar(fd.get("id_scopus")), id_scholar: fd.get("id_scholar"), orcid: fd.get("orcid"),
          id_openalex: daftar(fd.get("id_openalex")), openalex_tolak: daftar(fd.get("openalex_tolak")), aktif: !!fd.get("aktif"), catatan: fd.get("catatan") };
        try { await q(S().rpc("pub_simpan_dosen", { p_orang: d.id, p })); toast("Identitas peneliti disimpan.", "ok"); dlg.tutup(true); render(wadah, true); }
        catch (e) { toast(pesanError(e), "bad"); }
      };
      const dlg = bukaBesar(d.nama_gelar, `${d.kode || ""} · identitas peneliti`, form, [
        h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => dlg.tutup(true) } }),
        h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } })]);
    }

    return { render };
  };
})();
