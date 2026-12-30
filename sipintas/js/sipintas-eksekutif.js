/* ==========================================================================
   SIPINTAS — Dashboard Eksekutif (tab Beranda, khusus pejabat)
   --------------------------------------------------------------------------
   * Akses: sipintas.saya().eksekutif — pejabat dari tab Akses spreadsheet
     Autentifikasi (aplikasi "eksekutif", disinkronkan GAS) + superadmin.
     Keamanan sesungguhnya di RPC sipintas.eks_data() (SECURITY DEFINER,
     memeriksa private.is_eksekutif(); tidak memuat nilai).
   * Tampilan (tab):
     1. Progres Tugas Akhir — status saat ini (batang/donat), kegiatan per bulan,
        posisi mahasiswa di akhir bulan, perbandingan dua bulan. Unduh PNG/CSV.
     2. Beban Dosen — per semester: bimbingan skripsi/tesis/disertasi (aktif,
        sudah seminar proposal, sudah seminar akhir, lulus; per angkatan),
        KP, PRGG, KK, dan beban menguji. Rincian per dosen + tren semester.
     3. Khusus superadmin, modul terpisah yang memakai alat bantu grafik dari file ini:
        Pembagian Beban Mengajar (sipintas-beban-mengajar.js) dan Statistik Skripsi (sipintas-statistik-skripsi.js).
   * Grafik = SVG buatan sendiri (tanpa pustaka): warna kategori tetap
     (palet tervalidasi CVD), teks memakai warna tinta, tooltip per kategori,
     tabel data untuk setiap grafik. DOM dibangun dengan textContent.
   ========================================================================== */
(function () {
  "use strict";

  window.SipintasEksekutif = function (api) {
    const { h, toast, pesanError, q, SP, tgl } = api;
    const flags = api.flags;
    const NS = "http://www.w3.org/2000/svg";

    /* ------------------------------------------------------------ warna */
    // Palet kategori tervalidasi (urutan tetap, tidak diputar): biru, oranye, aqua, kuning, magenta, hijau
    const SERI = ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300"];
    const NETRAL = "#94a3b8";
    // Rampa ordinal satu hue (biru 250 → 450 → 650): tahap awal → akhir
    const ORD3 = ["#86b6ef", "#2a78d6", "#104281"];
    const TINTA = { kuat: "#0f172a", sedang: "#334155", lemah: "#64748b", grid: "#e5e9f0", sumbu: "#cbd5e1" };
    const FONT = "'Plus Jakarta Sans', 'Segoe UI', Roboto, Arial, sans-serif";

    /* ------------------------------------------------------------ konfigurasi per jenis */
    const TONGGAK = {
      skripsi: { m1: "proposal", m2: "akhir", l1: "Seminar proposal", l2: "Seminar akhir", pra: "Pra-proposal" },
      tesis: { m1: "proposal", m2: "akhir", l1: "Seminar proposal", l2: "Seminar tesis", pra: "Pra-proposal" },
      disertasi: { m1: "komprehensif", m2: "tertutup", l1: "Ujian komprehensif", l2: "Ujian tertutup", pra: "Pra-komprehensif" },
    };
    const JENIS_TA = ["skripsi", "tesis", "disertasi"];
    const BULAN = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];
    const BULAN_PANJANG = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];

    /* ------------------------------------------------------------ status tampilan (sessionStorage) */
    const st = Object.assign({
      tab: "progres", jenis: "skripsi", angkatan: "", rentang: "12", dari: "", sampai: "", bentuk: "batang",
      bandingA: "", bandingB: "", sem: "", angkatanB: "", peranPb: "semua", urut: "total", cari: "", semuaDosen: false, tabel: {},
      seri: ["skripsi", "tesis", "disertasi", "kp", "prgg", "kk"],
    }, (() => { try { return JSON.parse(sessionStorage.getItem("sipintas.eks") || "{}"); } catch (_) { return {}; } })());
    const simpanSt = () => { try { sessionStorage.setItem("sipintas.eks", JSON.stringify(st)); } catch (_) { /* abaikan */ } };

    let D = null, dimuatAt = 0, wadah = null, tip = null;

    /* ============================================================ util tanggal */
    const ym = (d) => String(d).slice(0, 7);
    const hariAkhir = (b) => { const [y, m] = b.split("-").map(Number); return `${b}-${String(new Date(Date.UTC(y, m, 0)).getUTCDate()).padStart(2, "0")}`; };
    const tambahBulan = (b, n) => { const [y, m] = b.split("-").map(Number); const t = new Date(Date.UTC(y, m - 1 + n, 1)); return `${t.getUTCFullYear()}-${String(t.getUTCMonth() + 1).padStart(2, "0")}`; };
    const daftarBulan = (a, b) => { const out = []; for (let x = a; x <= b && out.length < 240; x = tambahBulan(x, 1)) out.push(x); return out; };
    const labelBulan = (b, panjang) => { const [y, m] = b.split("-").map(Number); return `${(panjang ? BULAN_PANJANG : BULAN)[m - 1]} ${y}`; };
    const minTgl = (a, b) => (a < b ? a : b);
    // Semester akademik: gasal 1 Agu – 31 Jan, genap 1 Feb – 31 Jul
    function semDari(d) {
      const y = +d.slice(0, 4), m = +d.slice(5, 7);
      return m >= 8 ? `${y}-1` : m === 1 ? `${y - 1}-1` : `${y - 1}-2`;
    }
    function rentangSem(k) {
      const [t, g] = k.split("-").map(Number);
      return g === 1 ? [`${t}-08-01`, `${t + 1}-01-31`] : [`${t + 1}-02-01`, `${t + 1}-07-31`];
    }
    const labelSem = (k) => { const [t, g] = k.split("-").map(Number); return `${t}/${t + 1} ${g === 1 ? "Gasal" : "Genap"}`; };
    const semSebelum = (k) => { const [t, g] = k.split("-").map(Number); return g === 2 ? `${t}-1` : `${t - 1}-2`; };
    const angka = (n) => Number(n || 0).toLocaleString("id-ID");

    /* ============================================================ data */
    async function muat(paksa) {
      if (D && !paksa && Date.now() - dimuatAt < 5 * 60 * 1000) return D;
      const raw = await q(SP().rpc("eks_data"));
      const dosen = new Map((raw.dosen || []).map((d) => [d.id, d]));
      const hariIni = raw.hari_ini;
      (raw.ta || []).forEach((t) => {
        t.p = t.p || []; t.u = t.u || [];
        const tg = TONGGAK[t.j];
        const pertama = (tahap) => t.u.filter((u) => u[0] === tahap && u[1] <= hariIni).map((u) => u[1]).sort()[0] || null;
        t.t1 = pertama(tg.m1); t.t2 = pertama(tg.m2);
        t.m = t.m || hariIni;
      });
      D = { ...raw, dosenMap: dosen, hariIni };
      dimuatAt = Date.now();
      return D;
    }
    const namaDosen = (id) => { const d = D.dosenMap.get(id); return d ? d.nama : "(tidak dikenal)"; };
    const namaPendek = (id) => { const d = D.dosenMap.get(id); return d ? `${d.pendek}${d.kode ? " (" + d.kode + ")" : ""}` : "?"; };

    /* ============================================================ SVG kecil */
    function s(tag, attrs, ...kids) {
      const el = document.createElementNS(NS, tag);
      if (attrs) for (const [k, v] of Object.entries(attrs)) if (v !== null && v !== undefined && v !== false) el.setAttribute(k, String(v));
      kids.flat(Infinity).forEach((k) => { if (k !== null && k !== undefined && k !== false) el.append(k instanceof Node ? k : document.createTextNode(String(k))); });
      return el;
    }
    const teks = (x, y, isi, o = {}) => s("text", { x, y, "font-size": o.size || 11, fill: o.fill || TINTA.lemah, "text-anchor": o.anchor || "start",
      "font-weight": o.weight || null, "dominant-baseline": o.base || null, "font-family": FONT }, isi);
    /** Batang dengan ujung data membulat 4px (ujung lain menempel sumbu). arah: "atas" | "kanan". */
    function batang(x, y, w, hh, warna, arah = "atas", r = 4) {
      if (w <= 0 || hh <= 0) return null;
      r = Math.min(r, arah === "atas" ? w / 2 : hh / 2, arah === "atas" ? hh : w);
      const d = arah === "atas"
        ? `M${x},${y + hh}V${y + r}Q${x},${y} ${x + r},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + hh}Z`
        : `M${x},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + hh - r}Q${x + w},${y + hh} ${x + w - r},${y + hh}H${x}Z`;
      return s("path", { d, fill: warna });
    }
    // Perkiraan lebar teks (≈0,56 × ukuran huruf per karakter) untuk kolom label & pemotongan "…"
    const lebarTeks = (t, ukuran) => String(t).length * ukuran * 0.56;
    const lebarLabel = (labels, ukuran, maks, batas) => Math.round(Math.min(maks, batas, Math.max(70, ...labels.map((l) => lebarTeks(l, ukuran) + 6))));
    function potongLabel(t, lebar, ukuran) {
      t = String(t);
      if (lebarTeks(t, ukuran) <= lebar - 4) return t;
      const n = Math.max(4, Math.floor((lebar - 4) / (ukuran * 0.56)) - 1);
      return t.slice(0, n) + "…";
    }
    function skala(maks, tik = 4) {
      if (!(maks > 0)) return { maks: 4, langkah: 1 };
      const kasar = maks / tik, p = Math.pow(10, Math.floor(Math.log10(kasar)));
      const langkah = Math.max(1, [1, 2, 5, 10].find((m) => m * p >= kasar) * p);
      return { maks: Math.ceil(maks / langkah) * langkah, langkah };
    }
    function legenda(items) {
      return h("div", { class: "eks-legend" }, items.map((it) =>
        h("span", { class: "eks-leg" }, h("i", { style: { background: it.warna } }), it.label, it.nilai !== undefined ? h("b", { text: " " + it.nilai }) : null)));
    }
    /** Tooltip: elemen dengan __tip = { judul, baris: [[nilai, label, warna]] } */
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
      svg.addEventListener("pointerleave", () => { tip.hidden = true; svg.querySelectorAll(".eks-hl").forEach((x) => x.classList.remove("eks-hl")); });
      svg.addEventListener("focusin", (e) => tampilTip(e));
      svg.addEventListener("focusout", () => { tip.hidden = true; });
    }

    /** Kolom vertikal per kategori (bulan): mode "grup" atau "tumpuk". Seri dengan utama: true diberi angka (mode grup). */
    function grafikKolom({ kategori, labelKat, seri, mode = "grup", lebar, tinggi = 300, judulTip, total = true, aria }) {
      const n = kategori.length;
      const x0 = 40, x1 = lebar - 10, y0 = 18, y1 = tinggi - 40;
      const maksData = mode === "tumpuk"
        ? Math.max(0, ...kategori.map((_, i) => seri.reduce((a, sr) => a + (sr.nilai[i] || 0), 0)))
        : Math.max(0, ...seri.flatMap((sr) => sr.nilai));
      const sk = skala(maksData);
      const yv = (v) => y1 - (v / sk.maks) * (y1 - y0);
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      for (let v = 0; v <= sk.maks; v += sk.langkah) {
        svg.append(s("line", { x1: x0, x2: x1, y1: yv(v), y2: yv(v), stroke: v === 0 ? TINTA.sumbu : TINTA.grid, "stroke-width": 1 }));
        svg.append(teks(x0 - 6, yv(v) + 4, angka(v), { anchor: "end" }));
      }
      const band = (x1 - x0) / Math.max(1, n);
      const setiap = Math.max(1, Math.ceil(n / Math.max(1, Math.floor((x1 - x0) / 54))));
      kategori.forEach((k, i) => {
        const bx = x0 + i * band;
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" });
        g.append(s("rect", { x: bx, y: y0 - 8, width: band, height: y1 - y0 + 8, fill: "transparent", class: "eks-band" }));
        if (mode === "grup") {
          const m = seri.length, bw = Math.max(2, Math.min(26, (band * 0.78 - (m - 1) * 2) / m));
          const mulai = bx + (band - (m * bw + (m - 1) * 2)) / 2;
          seri.forEach((sr, j) => {
            const v = sr.nilai[i] || 0, x = mulai + j * (bw + 2);
            g.append(batang(x, yv(v), bw, y1 - yv(v), sr.warna));
            if (sr.utama && v && bw >= 12) g.append(teks(x + bw / 2, yv(v) - 5, angka(v), { anchor: "middle", fill: TINTA.kuat, size: 11, weight: 700 }));   // seri yang disorot: angka di ujung batang
          });
        } else {
          const bw = Math.max(3, Math.min(42, band * 0.62)), bx2 = bx + (band - bw) / 2;
          let alas = y1; const tot = seri.reduce((a, sr) => a + (sr.nilai[i] || 0), 0);
          const isi = seri.map((sr) => sr.nilai[i] || 0);
          const terakhir = isi.reduce((a, v, j) => (v > 0 ? j : a), -1);
          isi.forEach((v, j) => {
            if (!v) return;
            const hh = (v / sk.maks) * (y1 - y0);
            const gap = j === terakhir ? 0 : 2;
            g.append(j === terakhir ? batang(bx2, alas - hh, bw, hh, seri[j].warna) : s("rect", { x: bx2, y: alas - hh + gap, width: bw, height: Math.max(0, hh - gap), fill: seri[j].warna }));
            alas -= hh;
          });
          if (total && tot > 0 && n <= 24) g.append(teks(bx + band / 2, alas - 5, angka(tot), { anchor: "middle", fill: TINTA.sedang, size: 10.5, weight: 600 }));
        }
        g.__tip = { judul: judulTip ? judulTip(i) : labelKat(i, true), baris: seri.map((sr) => [angka(sr.nilai[i] || 0), sr.nama, sr.warna]),
          catatan: mode === "tumpuk" ? `Total ${angka(seri.reduce((a, sr) => a + (sr.nilai[i] || 0), 0))}` : null };
        svg.append(g);
        if (i % setiap === 0) svg.append(teks(bx + band / 2, y1 + 16, labelKat(i), { anchor: "middle" }));
      });
      pasangTip(svg);
      return svg;
    }

    /** Batang horizontal satu nilai per kategori (status saat ini). */
    function grafikBatangH({ item, lebar, onKlik, aria, dipilih }) {
      const tb = 30, labelW = lebarLabel(item.map((x) => x.label), 12, lebar * 0.5, 230), x0 = labelW + 10, x1 = lebar - 46;
      const tinggi = item.length * tb + 12;
      const sk = skala(Math.max(0, ...item.map((x) => x.nilai)));
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      svg.append(s("line", { x1: x0, x2: x0, y1: 4, y2: tinggi - 6, stroke: TINTA.sumbu }));
      item.forEach((it, i) => {
        const y = 6 + i * tb, w = it.nilai ? Math.max(2, (it.nilai / sk.maks) * (x1 - x0)) : 0;
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" + (onKlik ? " eks-klik" : "") + (dipilih === it.key ? " eks-pilih" : ""),
          role: onKlik ? "button" : null, "aria-label": `${it.label}: ${it.nilai}` });
        g.append(s("rect", { x: 0, y: y - 2, width: lebar, height: tb, fill: "transparent", class: "eks-band" }));
        g.append(teks(labelW, y + tb / 2 - 2, potongLabel(it.label, labelW, 12), { anchor: "end", fill: TINTA.sedang, size: 12, base: "middle" }));
        g.append(batang(x0, y + 4, w, tb - 12, it.warna, "kanan"));
        g.append(teks(x0 + w + 6, y + tb / 2 - 2, angka(it.nilai), { fill: TINTA.kuat, size: 12, weight: 700, base: "middle" }));
        g.__tip = { judul: it.label, baris: [[angka(it.nilai), "mahasiswa", it.warna]], catatan: onKlik ? "Klik untuk melihat daftar mahasiswa" : null };
        if (onKlik) { g.addEventListener("click", () => onKlik(it)); g.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onKlik(it); } }); }
        svg.append(g);
      });
      pasangTip(svg);
      return svg;
    }

    /** Donat (status saat ini) — celah 2px antar irisan, total di tengah. */
    function grafikDonat({ item, lebar, onKlik, aria }) {
      const tot = item.reduce((a, x) => a + x.nilai, 0);
      const ukuran = Math.min(300, lebar), cx = lebar / 2, cy = ukuran / 2, R = ukuran / 2 - 8, r = R - 46;
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${ukuran}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      let a0 = -Math.PI / 2;
      const titik = (rad, a) => [cx + rad * Math.cos(a), cy + rad * Math.sin(a)];
      item.filter((x) => x.nilai > 0).forEach((it) => {
        const sudut = (it.nilai / tot) * Math.PI * 2, a1 = a0 + sudut;
        const besar = sudut > Math.PI ? 1 : 0;
        let d;
        if (sudut >= Math.PI * 2 - 1e-6) {
          d = `M${cx - R},${cy}A${R},${R} 0 1 1 ${cx + R},${cy}A${R},${R} 0 1 1 ${cx - R},${cy}M${cx - r},${cy}A${r},${r} 0 1 0 ${cx + r},${cy}A${r},${r} 0 1 0 ${cx - r},${cy}Z`;
        } else {
          const [p1x, p1y] = titik(R, a0), [p2x, p2y] = titik(R, a1), [p3x, p3y] = titik(r, a1), [p4x, p4y] = titik(r, a0);
          d = `M${p1x},${p1y}A${R},${R} 0 ${besar} 1 ${p2x},${p2y}L${p3x},${p3y}A${r},${r} 0 ${besar} 0 ${p4x},${p4y}Z`;
        }
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" + (onKlik ? " eks-klik" : ""), role: onKlik ? "button" : null, "aria-label": `${it.label}: ${it.nilai}` });
        g.append(s("path", { d, fill: it.warna, stroke: "#ffffff", "stroke-width": 2, "fill-rule": "evenodd" }));
        g.__tip = { judul: it.label, baris: [[angka(it.nilai), `mahasiswa · ${Math.round((it.nilai / tot) * 100)}%`, it.warna]], catatan: onKlik ? "Klik untuk melihat daftar mahasiswa" : null };
        if (onKlik) g.addEventListener("click", () => onKlik(it));
        svg.append(g);
        a0 = a1;
      });
      svg.append(teks(cx, cy - 4, angka(tot), { anchor: "middle", fill: TINTA.kuat, size: 28, weight: 800 }));
      svg.append(teks(cx, cy + 18, "mahasiswa", { anchor: "middle", fill: TINTA.lemah, size: 12 }));
      pasangTip(svg);
      return svg;
    }

    /** Batang horizontal bertumpuk per dosen. fmt/satuan = format & satuan angka; garis = { nilai, label } garis acuan (mis. beban normal). */
    function grafikTumpukH({ baris, seri, lebar, onKlik, aria, fmt = angka, satuan = "mahasiswa", garis = null, tik = 4 }) {
      const tb = 24, labelW = lebarLabel(baris.map((b) => b.label), 11.5, lebar * 0.42, 220), x0 = labelW + 8, x1 = lebar - 40, atas = 22;
      const tinggi = atas + baris.length * tb + (garis ? 24 : 8);
      const sk = skala(Math.max(garis ? garis.nilai : 0, ...baris.map((b) => b.total)), tik);
      const angkaTotal = [], xv = (v) => (v / sk.maks) * (x1 - x0);
      const svg = s("svg", { viewBox: `0 0 ${lebar} ${tinggi}`, width: "100%", role: "img", "aria-label": aria, class: "eks-svg" });
      for (let v = 0; v <= sk.maks; v += sk.langkah) {
        svg.append(s("line", { x1: x0 + xv(v), x2: x0 + xv(v), y1: atas - 4, y2: atas + baris.length * tb + 2, stroke: v === 0 ? TINTA.sumbu : TINTA.grid }));
        svg.append(teks(x0 + xv(v), atas - 9, angka(v), { anchor: "middle" }));
      }
      baris.forEach((b, i) => {
        const y = atas + i * tb;
        const g = s("g", { "data-tip": "", tabindex: 0, class: "eks-hit" + (onKlik ? " eks-klik" : ""), role: onKlik ? "button" : null, "aria-label": `${b.label}: ${fmt(b.total)}` });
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
        const total = teks(x + 5, y + tb / 2, fmt(b.total), { fill: TINTA.kuat, size: 11.5, weight: 700, base: "middle" });
        if (garis) { Object.entries({ "paint-order": "stroke", stroke: "#fff", "stroke-width": 4, "pointer-events": "none" }).forEach(([k, v]) => total.setAttribute(k, v)); angkaTotal.push(total); }
        else g.append(total);
        g.__tip = { judul: b.judul || b.label, baris: seri.map((sr, j) => [fmt(b.nilai[j]), sr.nama, sr.warna]).filter((r, j) => b.nilai[j] > 0),
          catatan: `Total ${fmt(b.total)} ${satuan}${garis ? ` · ${garis.label}` : ""}${onKlik ? " · klik untuk rincian" : ""}` };
        if (onKlik) { g.addEventListener("click", () => onKlik(b)); g.addEventListener("keydown", (e) => { if (e.key === "Enter") onKlik(b); }); }
        svg.append(g);
      });
      if (garis) {
        const gx = x0 + xv(garis.nilai), dasar = atas + baris.length * tb + 2;
        svg.append(s("line", { x1: gx, x2: gx, y1: atas - 4, y2: dasar, stroke: TINTA.lemah, "stroke-width": 1.5, "stroke-dasharray": "6 4", "pointer-events": "none" }));
        svg.append(...angkaTotal);                       // angka di atas garis, tidak tertimpa
        svg.append(teks(gx, dasar + 14, garis.label, { anchor: "middle", fill: TINTA.sedang, size: 11, weight: 600 }));
      }
      pasangTip(svg);
      return svg;
    }

    /* ============================================================ unduh */
    async function unduhPng(svg, { judul, sub, legend, nama }) {
      try {
        const vb = svg.viewBox.baseVal, w = vb.width, hh = vb.height;
        // legenda dibungkus beberapa baris bila perlu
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
        root.append(teks(16, atas + hh + 17, `SIPINTAS · Dashboard Eksekutif · Departemen Teknik Geodesi FT UGM · data ${tgl(D.hariIni)}`, { size: 10, fill: TINTA.lemah }));
        const str = new XMLSerializer().serializeToString(root);
        const img = new Image();
        img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(str);
        await img.decode();
        const skala2 = 2, cv = document.createElement("canvas");
        cv.width = Math.round(w * skala2); cv.height = Math.round((atas + hh + bawah) * skala2);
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
    const namaBerkas = (x) => x.replace(/[\\/:*?"<>|]+/g, "-").replace(/\s+/g, " ").trim();

    /** Kartu grafik: judul, aksi (unduh PNG, tabel), isi grafik, legenda, tabel data (dapat ditampilkan). */
    function kartuGrafik({ id, judul, sub, kontrol, gambar, legend, tabel, tabelAwal = false, png, csv, catatan }) {
      const tabelTampil = st.tabel[id] ?? tabelAwal;
      const boxTabel = h("div", { class: "table-wrap eks-tabel", hidden: !tabelTampil }, tabel ? tabel() : null);
      const btnTabel = tabel ? h("button", { class: "btn btn-ghost btn-sm", type: "button", "aria-pressed": String(tabelTampil), text: tabelTampil ? "Sembunyikan tabel" : "Lihat tabel",
        on: { click: () => { st.tabel[id] = !(st.tabel[id] ?? tabelAwal); simpanSt(); boxTabel.hidden = !st.tabel[id]; btnTabel.textContent = st.tabel[id] ? "Sembunyikan tabel" : "Lihat tabel"; btnTabel.setAttribute("aria-pressed", String(!!st.tabel[id])); } } }) : null;
      const svg = gambar && gambar.querySelector ? (gambar.tagName === "svg" ? gambar : gambar.querySelector("svg")) : null;
      return h("section", { class: "card eks-card", "aria-label": judul },
        h("div", { class: "eks-card-head" },
          h("div", null, h("h3", { text: judul }), sub ? h("p", { class: "muted small", text: sub }) : null),
          h("div", { class: "actions" }, kontrol || null,
            png && svg ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh PNG", title: "Unduh grafik sebagai gambar",
              on: { click: () => unduhPng(svg, { ...png(), legend }) } }) : null,
            csv ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "CSV", title: "Unduh data (CSV)", on: { click: csv } }) : null,
            btnTabel)),
        legend && legend.length ? legenda(legend) : null,
        h("div", { class: "eks-chart" }, gambar),
        catatan ? h("p", { class: "muted small eks-cat", text: catatan }) : null,
        boxTabel);
    }
    function tabelSederhana(kepala, baris, opsi = {}) {
      return h("table", { class: "data eks-data" },
        h("thead", null, h("tr", null, kepala.map((k, i) => h("th", { class: i && opsi.num !== false ? "num" : "", text: k })))),
        h("tbody", null, baris.map((r) => h("tr", null, r.map((v, i) => h("td", { class: i && opsi.num !== false ? "num" : "", text: v ?? "—" }))))));
    }
    function segmen(nilai, opsi, onUbah, label) {
      return h("div", { class: "eks-seg", role: "group", "aria-label": label }, opsi.map(([k, t]) =>
        h("button", { type: "button", class: nilai === k ? "active" : "", "aria-pressed": String(nilai === k), text: t, on: { click: () => onUbah(k) } })));
    }
    const pilih = (nilai, opsi, onUbah, label) => h("select", { class: "input", "aria-label": label, on: { change: (e) => onUbah(e.target.value) } },
      opsi.map(([k, t]) => h("option", { value: k, text: t, selected: String(nilai) === String(k) })));
    const lebarIsi = () => Math.max(300, Math.min(1180, (wadah && wadah.clientWidth ? wadah.clientWidth : 900) - 44));

    /* ============================================================ RENDER */
    // Tab khusus superadmin: modul terpisah { tampil, info, muatUlang }. Server memeriksa lagi (private.bm_cek, private.ss_cek);
    // tidak tampil dalam pratinjau dosen biasa.
    const alat = { kartuGrafik, grafikKolom, grafikTumpukH, segmen, pilih, lebarIsi, namaBerkas, unduhCsv, s, teks, skala, pasangTip, SERI, TINTA, BULAN, BULAN_PANJANG };
    const modul = (buat) => (buat && flags().me.superadmin ? buat({ ...api, eks: alat }) : null);
    const KHUSUS = [["mengajar", "Pembagian Beban Mengajar", modul(window.SipintasBebanMengajar)], ["statistik", "Statistik Skripsi", modul(window.SipintasStatistikSkripsi)]].filter((x) => x[2]);
    async function render(el, paksa) {
      wadah = el;
      wadah.replaceChildren(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: "Memuat dashboard…" })));
      try { await muat(paksa); }
      catch (e) {
        wadah.replaceChildren(h("div", { class: "notice bad", text: "Dashboard tidak dapat dimuat: " + pesanError(e) }),
          h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: () => render(el, true) } }));
        return;
      }
      if (api.basi && api.basi()) return;
      gambarUlang();
      if (!wadah.__resize) {
        let t = null;
        let lebarLama = window.innerWidth;   // hanya bila lebar berubah (tinggi berubah mis. saat keyboard ponsel muncul → abaikan)
        wadah.__resize = () => { clearTimeout(t); t = setTimeout(() => {
          if (window.innerWidth === lebarLama) return;
          lebarLama = window.innerWidth;
          if (document.body.contains(wadah)) gambarUlang();
        }, 180); };
        window.addEventListener("resize", wadah.__resize);
      }
    }

    function gambarUlang() {
      tip = h("div", { class: "eks-tip", role: "tooltip", hidden: true });
      const khusus = flags().modeDosen ? [] : KHUSUS, M = (khusus.find((x) => x[0] === st.tab) || [])[2];
      if (!M && !["progres", "dosen"].includes(st.tab)) st.tab = "progres";
      const tabs = h("div", { class: "tabs", role: "tablist" },
        [["progres", "Progres Tugas Akhir"], ["dosen", "Beban Dosen"], ...khusus].map(([k, t]) =>
          h("button", { type: "button", role: "tab", class: st.tab === k ? "active" : "", "aria-selected": String(st.tab === k), text: t,
            on: { click: () => { st.tab = k; simpanSt(); gambarUlang(); } } })));
      const muatUlang = h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "↻ Muat ulang data", on: { click: () => (M ? M.muatUlang() : render(wadah, true)) } });
      const info = h("div", { class: "eks-info" },
        h("span", { class: "muted small", text: M ? M.info() : `Data per ${tgl(D.hariIni)} pukul ${new Date(D.dibuat).toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" })} WIB · tanpa nilai mahasiswa · hanya untuk pejabat yang diberi akses.` }),
        muatUlang);
      let isi;
      try { isi = M ? M.tampil() : st.tab === "dosen" ? tampilDosen() : tampilProgres(); }
      catch (e) { console.error(e); isi = h("div", { class: "notice bad", text: "Gagal menyusun dashboard: " + pesanError(e) }); }
      wadah.replaceChildren(...[info, tabs, isi, flags().me.superadmin && !M ? panelAkses() : null, tip].filter(Boolean));
    }

    /* ------------------------------------------------------------ PROGRES TA */
    function tampilProgres() {
      const J = st.jenis, tg = TONGGAK[J], cfg = api.JENIS_CFG[J], STATUS = cfg.STATUS;
      const semua = D.ta.filter((t) => t.j === J);
      const daftarAngk = [...new Set(semua.map((t) => t.a).filter(Boolean))].sort((a, b) => b - a);
      if (st.angkatan && !daftarAngk.includes(+st.angkatan)) st.angkatan = "";
      const rows = semua.filter((t) => !st.angkatan || t.a === +st.angkatan);
      const bulanIni = ym(D.hariIni);
      // rentang bulan
      const awalData = rows.reduce((m, t) => minTgl(m, ym(t.m)), bulanIni);
      let b0, b1 = bulanIni;
      if (st.rentang === "kustom" && st.dari && st.sampai) { b0 = minTgl(st.dari, st.sampai); b1 = st.dari > st.sampai ? st.dari : st.sampai; }
      else if (st.rentang === "semua") b0 = awalData;
      else b0 = tambahBulan(bulanIni, -(+st.rentang || 12) + 1);
      const bulan = daftarBulan(b0, b1);

      // kegiatan per bulan & posisi akhir bulan
      const ev = (b) => {
        let e1 = 0, e2 = 0, lulus = 0;
        rows.forEach((t) => {
          t.u.forEach(([tahap, d]) => { if (d <= D.hariIni && ym(d) === b) { if (tahap === tg.m1) e1++; else if (tahap === tg.m2) e2++; } });
          if (t.s === "selesai" && t.x && ym(t.x) === b) lulus++;
        });
        return [e1, e2, lulus];
      };
      const posisi = (b) => {
        const cut = minTgl(hariAkhir(b), D.hariIni);
        let pra = 0, p1 = 0, p2 = 0, lulusKum = 0;
        rows.forEach((t) => {
          if (t.m > cut) return;
          if (t.x && t.x <= cut) { if (t.s === "selesai") lulusKum++; return; }
          if (t.t2 && t.t2 <= cut) p2++; else if (t.t1 && t.t1 <= cut) p1++; else pra++;
        });
        return [pra, p1, p2, lulusKum];
      };
      const EV = bulan.map(ev), POS = bulan.map(posisi);
      const evIni = ev(bulanIni), evLalu = ev(tambahBulan(bulanIni, -1));

      // --- filter (satu baris di atas semua grafik)
      const ubah = (k, v) => { st[k] = v; simpanSt(); gambarUlang(); };
      const fDari = h("input", { class: "input", type: "month", value: st.dari || b0, "aria-label": "Dari bulan", on: { change: (e) => { st.dari = e.target.value; st.rentang = "kustom"; simpanSt(); gambarUlang(); } } });
      const fSampai = h("input", { class: "input", type: "month", value: st.sampai || b1, "aria-label": "Sampai bulan", on: { change: (e) => { st.sampai = e.target.value; st.rentang = "kustom"; simpanSt(); gambarUlang(); } } });
      const filter = h("div", { class: "toolbar eks-filter" },
        segmen(J, JENIS_TA.map((j) => [j, api.JENIS_CFG[j].nama]), (v) => ubah("jenis", v), "Jenis tugas akhir"),
        pilih(st.angkatan, [["", "Semua angkatan"], ...daftarAngk.map((a) => [a, "Angkatan " + a])], (v) => ubah("angkatan", v), "Angkatan"),
        pilih(st.rentang, [["6", "6 bulan terakhir"], ["12", "12 bulan terakhir"], ["24", "24 bulan terakhir"], ["semua", "Sejak data pertama"], ["kustom", "Rentang khusus…"]],
          (v) => { if (v === "kustom") { st.dari = st.dari || b0; st.sampai = st.sampai || b1; } ubah("rentang", v); }, "Rentang bulan"),
        st.rentang === "kustom" ? h("span", { class: "eks-rentang" }, fDari, h("span", { class: "muted", text: "s.d." }), fSampai) : null);

      // --- angka utama
      const berjalan = rows.filter((t) => !["selesai", "batal"].includes(t.s)).length;
      const pra = rows.filter((t) => t.s === "bimbingan").length;
      const delta = (a, b) => { const d = a - b; return d === 0 ? "sama dengan bulan lalu" : `${d > 0 ? "▲" : "▼"} ${Math.abs(d)} dari bulan lalu (${b})`; };
      const ubin = (nilai, label, ket, kelas = "") => h("div", { class: "stat " + kelas }, h("b", { text: angka(nilai) }), h("span", { text: label }), ket ? h("small", { class: "eks-delta", text: ket }) : null);
      const stats = h("div", { class: "stats eks-stats" },
        ubin(berjalan, `${cfg.nama} sedang berjalan`, st.angkatan ? "Angkatan " + st.angkatan : "semua angkatan"),
        ubin(pra, `Bimbingan ${tg.pra.toLowerCase()}`, pra ? null : "belum diunggah admin"),
        ubin(evIni[0], `${tg.l1} bulan ini`, delta(evIni[0], evLalu[0])),
        ubin(evIni[1], `${tg.l2} bulan ini`, delta(evIni[1], evLalu[1])),
        ubin(evIni[2], "Lulus bulan ini", delta(evIni[2], evLalu[2]), "ok"));

      const lebar = lebarIsi();
      const subFilter = `${cfg.nama}${st.angkatan ? " · angkatan " + st.angkatan : " · semua angkatan"}`;

      // --- 1. status saat ini — hanya mahasiswa yang masih berjalan. Selesai & Batal tidak digambar
      //     (jumlahnya terus bertambah tiap tahun sehingga batang tahap lain tenggelam); lulus per bulan ada di grafik Kegiatan.
      const urutStatus = Object.keys(STATUS).filter((k) => !["selesai", "batal"].includes(k));
      const itemStatus = urutStatus.map((k, i) => ({ key: k, label: STATUS[k], nilai: rows.filter((t) => t.s === k).length, warna: st.bentuk === "donat" ? SERI[i % SERI.length] : SERI[0] }));
      const totBerjalan = itemStatus.reduce((a, x) => a + x.nilai, 0);
      const nSelesai = rows.filter((t) => t.s === "selesai").length, nBatal = rows.filter((t) => t.s === "batal").length;
      const daftarBox = h("div", { class: "eks-drill" });
      let statusPilih = null;
      const tampilDaftar = (it) => {
        statusPilih = statusPilih === it.key ? null : it.key;
        if (!statusPilih) { daftarBox.replaceChildren(); return; }
        const list = rows.filter((t) => t.s === it.key).sort((a, b) => String(a.n).localeCompare(String(b.n), "id"));
        daftarBox.replaceChildren(daftarMahasiswa(`${it.label} — ${list.length} mahasiswa`, list, J, () => { statusPilih = null; daftarBox.replaceChildren(); }));
        daftarBox.scrollIntoView({ behavior: "smooth", block: "start" });
      };
      const gStatus = st.bentuk === "donat"
        ? grafikDonat({ item: itemStatus, lebar: Math.min(lebar, 560), onKlik: tampilDaftar, aria: `Status ${cfg.nama} saat ini` })
        : grafikBatangH({ item: itemStatus, lebar, onKlik: tampilDaftar, aria: `Status ${cfg.nama} saat ini` });
      const kartuStatus = kartuGrafik({
        id: "status", judul: `Status ${cfg.kecil} saat ini`, sub: `${subFilter} · mahasiswa yang masih berjalan · klik batang/irisan untuk daftar mahasiswa`,
        kontrol: segmen(st.bentuk, [["batang", "Batang"], ["donat", "Donat"]], (v) => ubah("bentuk", v), "Bentuk grafik"),
        gambar: gStatus,
        legend: st.bentuk === "donat" ? itemStatus.filter((x) => x.nilai).map((x) => ({ label: x.label, warna: x.warna, nilai: x.nilai })) : null,
        png: () => ({ judul: `Status ${cfg.kecil} saat ini`, sub: `${subFilter} · per ${tgl(D.hariIni)}`, nama: namaBerkas(`Status ${cfg.nama} ${D.hariIni}`) }),
        csv: () => unduhCsv(namaBerkas(`Status ${cfg.nama} ${D.hariIni}.csv`), ["Status", "Jumlah mahasiswa"], itemStatus.map((x) => [x.label, x.nilai])),
        tabel: () => tabelSederhana(["Status", "Jumlah", "Persen dari yang berjalan"], [...itemStatus.map((x) => [x.label, angka(x.nilai), totBerjalan ? Math.round((x.nilai / totBerjalan) * 100) + "%" : "—"]),
          ["Jumlah berjalan", angka(totBerjalan), totBerjalan ? "100%" : "—"]]),
        catatan: `Tidak digambar: ${STATUS.selesai} ${angka(nSelesai)}${nBatal ? ` · ${STATUS.batal} ${angka(nBatal)}` : ""} mahasiswa (kumulatif). Kelulusan per bulan ada di grafik “Kegiatan per bulan”.`,
      });

      // --- 2. kegiatan per bulan
      const seriEv = [{ nama: tg.l1, warna: SERI[0], nilai: EV.map((x) => x[0]) }, { nama: tg.l2, warna: SERI[1], nilai: EV.map((x) => x[1]) },
        { nama: "Lulus", warna: SERI[2], nilai: EV.map((x) => x[2]) }];
      const kartuEv = kartuGrafik({
        id: "kegiatan", judul: "Kegiatan per bulan", sub: `${subFilter} · ${labelBulan(b0, true)} – ${labelBulan(b1, true)} · ujian yang sudah berlangsung (termasuk ujian ulang)`,
        gambar: grafikKolom({ kategori: bulan, labelKat: (i, p) => labelBulan(bulan[i], p), seri: seriEv, mode: "grup", lebar, aria: "Kegiatan per bulan" }),
        legend: seriEv.map((x) => ({ label: x.nama, warna: x.warna })),
        png: () => ({ judul: `Kegiatan ${cfg.kecil} per bulan`, sub: `${subFilter} · ${labelBulan(b0, true)} – ${labelBulan(b1, true)}`, nama: namaBerkas(`Kegiatan ${cfg.nama} per bulan ${b0} sd ${b1}`) }),
        csv: () => unduhCsv(namaBerkas(`Kegiatan ${cfg.nama} per bulan ${b0} sd ${b1}.csv`), ["Bulan", tg.l1, tg.l2, "Lulus"], bulan.map((b, i) => [b, ...EV[i]])),
        tabel: () => tabelSederhana(["Bulan", tg.l1, "Δ", tg.l2, "Δ", "Lulus", "Δ"], bulan.map((b, i) => {
          const p = i ? EV[i - 1] : null, d = (k) => (p ? (EV[i][k] - p[k] > 0 ? "+" : "") + (EV[i][k] - p[k]) : "—");
          return [labelBulan(b, true), angka(EV[i][0]), d(0), angka(EV[i][1]), d(1), angka(EV[i][2]), d(2)];
        })),
      });

      // --- 3. posisi akhir bulan (ordinal, bertumpuk)
      const seriPos = [{ nama: tg.pra, warna: ORD3[0], nilai: POS.map((x) => x[0]) }, { nama: `Sudah ${tg.l1.toLowerCase()}`, warna: ORD3[1], nilai: POS.map((x) => x[1]) },
        { nama: `Sudah ${tg.l2.toLowerCase()} (belum lulus)`, warna: ORD3[2], nilai: POS.map((x) => x[2]) }];
      const kartuPos = kartuGrafik({
        id: "posisi", judul: "Posisi mahasiswa di akhir bulan", sub: `${subFilter} · mahasiswa yang masih berjalan pada akhir tiap bulan, menurut tahap yang sudah dilalui`,
        gambar: grafikKolom({ kategori: bulan, labelKat: (i, p) => labelBulan(bulan[i], p), seri: seriPos, mode: "tumpuk", lebar, aria: "Posisi mahasiswa di akhir bulan",
          judulTip: (i) => `Akhir ${labelBulan(bulan[i], true)}` }),
        legend: seriPos.map((x) => ({ label: x.nama, warna: x.warna })),
        png: () => ({ judul: `Posisi mahasiswa ${cfg.kecil} di akhir bulan`, sub: `${subFilter} · ${labelBulan(b0, true)} – ${labelBulan(b1, true)}`, nama: namaBerkas(`Posisi ${cfg.nama} akhir bulan ${b0} sd ${b1}`) }),
        csv: () => unduhCsv(namaBerkas(`Posisi ${cfg.nama} akhir bulan ${b0} sd ${b1}.csv`), ["Bulan", ...seriPos.map((x) => x.nama), "Total berjalan", "Lulus kumulatif"],
          bulan.map((b, i) => [b, POS[i][0], POS[i][1], POS[i][2], POS[i][0] + POS[i][1] + POS[i][2], POS[i][3]])),
        tabel: () => tabelSederhana(["Akhir bulan", ...seriPos.map((x) => x.nama), "Total berjalan", "Lulus kumulatif"],
          bulan.map((b, i) => [labelBulan(b, true), angka(POS[i][0]), angka(POS[i][1]), angka(POS[i][2]), angka(POS[i][0] + POS[i][1] + POS[i][2]), angka(POS[i][3])])),
        catatan: "Tahap ditentukan dari tanggal ujian yang tercatat; mahasiswa dihitung sejak tanggal mulai bimbingan sampai tanggal lulus/berhenti.",
      });

      // --- 4. bandingkan dua bulan
      const semuaBulan = daftarBulan(awalData, bulanIni).reverse();
      if (!st.bandingB || !semuaBulan.includes(st.bandingB)) st.bandingB = bulanIni;
      if (!st.bandingA || !semuaBulan.includes(st.bandingA)) st.bandingA = tambahBulan(st.bandingB, -1) >= awalData ? tambahBulan(st.bandingB, -1) : st.bandingB;
      const eA = ev(st.bandingA), eB = ev(st.bandingB), pA = posisi(st.bandingA), pB = posisi(st.bandingB);
      const brsBanding = [[tg.l1, eA[0], eB[0]], [tg.l2, eA[1], eB[1]], ["Lulus", eA[2], eB[2]],
        [`Berjalan: ${tg.pra.toLowerCase()}`, pA[0], pB[0]], [`Berjalan: sudah ${tg.l1.toLowerCase()}`, pA[1], pB[1]],
        [`Berjalan: sudah ${tg.l2.toLowerCase()}`, pA[2], pB[2]], ["Total berjalan (akhir bulan)", pA[0] + pA[1] + pA[2], pB[0] + pB[1] + pB[2]]];
      const opsiBulan = semuaBulan.map((b) => [b, labelBulan(b, true)]);
      const kartuBanding = h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" },
          h("div", null, h("h3", { text: "Bandingkan dua bulan" }), h("p", { class: "muted small", text: subFilter })),
          h("div", { class: "actions" },
            pilih(st.bandingA, opsiBulan, (v) => ubah("bandingA", v), "Bulan pembanding"), h("span", { class: "muted", text: "vs" }),
            pilih(st.bandingB, opsiBulan, (v) => ubah("bandingB", v), "Bulan utama"))),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" },
          h("thead", null, h("tr", null, h("th", { text: "Ukuran" }), h("th", { class: "num", text: labelBulan(st.bandingA, true) }),
            h("th", { class: "num", text: labelBulan(st.bandingB, true) }), h("th", { class: "num", text: "Selisih" }))),
          h("tbody", null, brsBanding.map(([l, a, b]) => h("tr", null, h("td", { text: l }), h("td", { class: "num", text: angka(a) }), h("td", { class: "num", text: angka(b) }),
            h("td", { class: "num" }, h("span", { class: "eks-selisih " + (b > a ? "naik" : b < a ? "turun" : ""), text: b === a ? "0" : `${b > a ? "▲ +" : "▼ −"}${Math.abs(b - a)}` }))))))));

      const catatanBimbingan = !semua.some((t) => t.s === "bimbingan")
        ? h("div", { class: "notice info" }, h("span", null, `Belum ada data bimbingan ${tg.pra.toLowerCase()} untuk ${cfg.kecil}. Admin ${cfg.kecil} dapat mengunggahnya lewat `,
          h("b", { text: `Admin ${cfg.nama} → Unggah bimbingan (CSV)` }), " agar grafik dan beban dosen lengkap sejak mahasiswa mendapat pembimbing."))
        : null;

      return h("div", null, filter, catatanBimbingan, stats, h("div", { class: "eks-grid" }, kartuStatus, daftarBox), kartuEv, kartuPos, kartuBanding);
    }

    /** Tabel daftar mahasiswa (drill-down): tanpa nilai. */
    function daftarMahasiswa(judul, list, J, tutup, peranDosen) {
      const tg = TONGGAK[J] || TONGGAK.skripsi;
      const BATAS = 60; let semua = false;
      const tbody = h("tbody");
      const isi = () => tbody.replaceChildren(...(semua ? list : list.slice(0, BATAS)).map((t) => h("tr", null,
        h("td", null, h("div", { style: { fontWeight: 700 }, text: t.n }), h("div", { class: "muted small", text: t.nim })),
        h("td", { class: "num", text: t.a || "—" }),
        peranDosen ? h("td", { class: "small", text: peranDosen(t) }) : null,
        h("td", { class: "small", text: t.p.map((id, i) => `${i + 1}. ${namaPendek(id)}`).join("\n") || "—", style: { whiteSpace: "pre-line" } }),
        h("td", { class: "small", text: (api.cfgOf(t.j).STATUS || {})[t.s] || t.s }),
        h("td", { class: "small nowrap", text: tgl(t.m) }),
        h("td", { class: "small nowrap", text: t.t1 ? tgl(t.t1) : "—" }),
        h("td", { class: "small nowrap", text: t.t2 ? tgl(t.t2) : "—" }),
        h("td", { class: "small nowrap", text: t.x ? tgl(t.x) : "—" }))));
      isi();
      const lagi = list.length > BATAS ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: `Tampilkan semua (${list.length})`, on: { click: (e) => { semua = true; isi(); e.target.remove(); } } }) : null;
      return h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" }, h("h3", { text: judul }),
          h("div", { class: "actions" },
            h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "CSV", on: { click: () => unduhCsv(namaBerkas(judul + ".csv"),
              ["Nama", "NIM", "Angkatan", "Jenis", "Pembimbing", "Status", "Mulai bimbingan", tg.l1, tg.l2, "Lulus/berhenti"],
              list.map((t) => [t.n, t.nim, t.a, t.j, t.p.map((id) => namaDosen(id)).join("; "), (api.cfgOf(t.j).STATUS || {})[t.s] || t.s, t.m, t.t1, t.t2, t.x])) } }),
            tutup ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Tutup", on: { click: tutup } }) : null)),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" },
          h("thead", null, h("tr", null, ["Mahasiswa", "Angk.", ...(peranDosen ? ["Peran"] : []), "Pembimbing", "Status", "Mulai", tg.l1, tg.l2, "Lulus/berhenti"]
            .map((x, i) => h("th", { class: i === 1 ? "num" : "", text: x })))), tbody)), lagi);
    }

    /* ------------------------------------------------------------ BEBAN DOSEN */
    function daftarSemester() {
      const tglSemua = [...D.ta.map((t) => t.m), ...D.kp.map((x) => x.m), ...D.prgg.map((x) => x.m), ...D.kk.map((x) => x.m)].filter(Boolean);
      const awal = semDari(tglSemua.reduce((m, d) => minTgl(m, d), D.hariIni) < "2022-08-01" ? "2022-08-01" : tglSemua.reduce((m, d) => minTgl(m, d), D.hariIni));
      let akhir = semDari(D.hariIni);
      const maksJadwal = [...D.kp.map((x) => x.m), ...D.prgg.map((x) => x.m), ...D.kk.map((x) => x.m)].filter(Boolean).sort().pop();
      if (maksJadwal && semDari(maksJadwal) > akhir) akhir = semDari(maksJadwal);
      const out = []; let k = akhir;
      while (k >= awal && out.length < 30) { out.push(k); k = semSebelum(k); }
      return out;
    }

    /** Hitung beban semua dosen untuk satu semester. Kembalian: Map id → beban. */
    function hitungBeban(semK, opsi = {}) {
      const [a, b] = rentangSem(semK), cut = minTgl(b, D.hariIni);
      const angk = opsi.angkatan ? +opsi.angkatan : null, utama = opsi.peranPb === "utama";
      const peta = new Map();
      const ambil = (id) => {
        if (!peta.has(id)) peta.set(id, {
          id, ta: Object.fromEntries(JENIS_TA.map((j) => [j, { aktif: 0, s1: 0, s2: 0, lulus: 0, utama: 0, angk: {}, daftar: [] }])),
          kp: { kel: 0, mhs: 0, daftar: [] }, prgg: { kel: 0, mhs: 0, daftar: [] }, prggUji: { kel: 0, mhs: 0, daftar: [] }, kk: { kel: 0, mhs: 0, daftar: [] },
          uji: Object.fromEntries(JENIS_TA.map((j) => [j, 0])),
        });
        return peta.get(id);
      };
      D.ta.forEach((t) => {
        if (angk && t.a !== angk) return;
        if (!(t.m <= b && (!t.x || t.x >= a))) return;
        const s1 = !!(t.t1 && t.t1 <= cut), s2 = !!(t.t2 && t.t2 <= cut), lulus = t.s === "selesai" && t.x && t.x >= a && t.x <= b;
        t.p.forEach((id, i) => {
          if (!id || (utama && i > 0)) return;
          const r = ambil(id).ta[t.j];
          r.aktif++; if (s1) r.s1++; if (s2) r.s2++; if (lulus) r.lulus++; if (i === 0) r.utama++;
          const ka = t.a || "?";
          r.angk[ka] = r.angk[ka] || { aktif: 0, s1: 0, s2: 0, lulus: 0 };
          r.angk[ka].aktif++; if (s1) r.angk[ka].s1++; if (s2) r.angk[ka].s2++; if (lulus) r.angk[ka].lulus++;
          r.daftar.push({ t, urutan: i });
        });
      });
      const tumpang = (x) => x.m && x.s && x.m <= b && x.s >= a;
      D.kp.forEach((x) => { if (x.g && tumpang(x)) { const r = ambil(x.g).kp; r.kel++; r.mhs += x.n; r.daftar.push(x); } });
      D.prgg.forEach((x) => {
        if (!x.g || !tumpang(x)) return;
        const r = x.peran === "pembimbing" ? ambil(x.g).prgg : ambil(x.g).prggUji;
        r.kel++; r.mhs += x.n; r.daftar.push(x);
      });
      D.kk.forEach((x) => { if (x.g && tumpang(x)) { const r = ambil(x.g).kk; r.kel++; r.mhs += x.n; r.daftar.push(x); } });
      D.uji.forEach((u) => { if (u.d >= a && u.d <= b) (u.g || []).forEach((id) => { if (id) ambil(id).uji[u.j]++; }); });
      peta.forEach((r) => {
        r.totalTA = JENIS_TA.reduce((s0, j) => s0 + r.ta[j].aktif, 0);
        r.total = r.totalTA + r.kp.mhs + r.prgg.mhs + r.kk.mhs;
        r.totalUji = JENIS_TA.reduce((s0, j) => s0 + r.uji[j], 0);
      });
      return peta;
    }

    const SERI_BEBAN = [
      { k: "skripsi", nama: "Skripsi", warna: SERI[0], v: (r) => r.ta.skripsi.aktif },
      { k: "tesis", nama: "Tesis", warna: SERI[1], v: (r) => r.ta.tesis.aktif },
      { k: "disertasi", nama: "Disertasi", warna: SERI[2], v: (r) => r.ta.disertasi.aktif },
      { k: "kp", nama: "KP", warna: SERI[3], v: (r) => r.kp.mhs },
      { k: "prgg", nama: "PRGG (pembimbing)", warna: SERI[4], v: (r) => r.prgg.mhs },
      { k: "kk", nama: "Kemah Kerja", warna: SERI[5], v: (r) => r.kk.mhs },
    ];

    function tampilDosen() {
      const sems = daftarSemester();
      if (!st.sem || !sems.includes(st.sem)) st.sem = semDari(D.hariIni);
      const daftarAngk = [...new Set(D.ta.map((t) => t.a).filter(Boolean))].sort((x, y) => y - x);
      const ubah = (k, v) => { st[k] = v; simpanSt(); gambarUlang(); };
      const beban = hitungBeban(st.sem, { angkatan: st.angkatanB, peranPb: st.peranPb });
      // Jenis beban yang dihitung (grafik, total, urutan). Warna tetap mengikuti jenisnya.
      if (!Array.isArray(st.seri) || !st.seri.length) st.seri = SERI_BEBAN.map((x) => x.k);
      const AKTIF = SERI_BEBAN.filter((x) => st.seri.includes(x.k));
      const totalAktif = (r) => AKTIF.reduce((s0, x) => s0 + x.v(r), 0);
      beban.forEach((r) => { r.total = totalAktif(r); });
      const [a, b] = rentangSem(st.sem);
      const cari = st.cari.toLowerCase();
      let baris = [...beban.values()].filter((r) => st.semuaDosen || r.total > 0 || (st.seri.includes("skripsi") && r.totalUji > 0) || (st.seri.includes("prgg") && r.prggUji.kel > 0))
        .filter((r) => !cari || `${namaDosen(r.id)} ${(D.dosenMap.get(r.id) || {}).kode || ""}`.toLowerCase().includes(cari));
      if (st.semuaDosen) D.dosen.filter((d) => d.dosen && (d.status || "Aktif") === "Aktif" && !beban.has(d.id)).forEach((d) => {
        if (!cari || `${d.nama} ${d.kode || ""}`.toLowerCase().includes(cari)) baris.push(hitungBebanKosong(d.id));
      });
      const KUNCI_URUT = {
        total: (r) => r.total, nama: null, skripsi: (r) => r.ta.skripsi.aktif, tesis: (r) => r.ta.tesis.aktif, disertasi: (r) => r.ta.disertasi.aktif,
        kp: (r) => r.kp.mhs, prgg: (r) => r.prgg.mhs + r.prggUji.mhs, kk: (r) => r.kk.mhs, uji: (r) => r.totalUji,
      };
      const fk = KUNCI_URUT[st.urut];
      baris.sort((x, y) => (fk ? fk(y) - fk(x) : 0) || String(namaDosen(x.id)).localeCompare(String(namaDosen(y.id)), "id"));

      const filter = h("div", { class: "toolbar eks-filter" },
        pilih(st.sem, sems.map((k) => [k, labelSem(k) + (k === semDari(D.hariIni) ? " (berjalan)" : "")]), (v) => ubah("sem", v), "Semester"),
        pilih(st.angkatanB, [["", "Semua angkatan (TA)"], ...daftarAngk.map((x) => [x, "Angkatan " + x])], (v) => ubah("angkatanB", v), "Angkatan mahasiswa tugas akhir"),
        segmen(st.peranPb, [["semua", "Utama + pendamping"], ["utama", "Pembimbing utama saja"]], (v) => ubah("peranPb", v), "Peran pembimbing"),
        pilih(st.urut, [["total", "Urut: total bimbingan"], ["nama", "Urut: nama"], ["skripsi", "Urut: skripsi"], ["tesis", "Urut: tesis"], ["disertasi", "Urut: disertasi"],
          ["kp", "Urut: KP"], ["prgg", "Urut: PRGG"], ["kk", "Urut: Kemah Kerja"], ["uji", "Urut: menguji"]], (v) => ubah("urut", v), "Urutkan"),
        h("input", { class: "input", type: "search", placeholder: "Cari dosen…", value: st.cari, "aria-label": "Cari dosen",
          on: { change: (e) => ubah("cari", e.target.value.trim()) } }),
        h("label", { class: "eks-cek" }, h("input", { type: "checkbox", checked: st.semuaDosen, on: { change: (e) => ubah("semuaDosen", e.target.checked) } }), " Tampilkan dosen tanpa beban"),
        h("div", { class: "eks-chips", role: "group", "aria-label": "Jenis beban yang dihitung" }, h("span", { class: "muted small", text: "Hitung:" }),
          SERI_BEBAN.map((x) => {
            const on = st.seri.includes(x.k);
            return h("button", { type: "button", class: "eks-chip" + (on ? " on" : ""), "aria-pressed": String(on), title: on ? "Klik untuk tidak menghitung" : "Klik untuk menghitung",
              on: { click: () => { const baru = on ? st.seri.filter((k) => k !== x.k) : [...st.seri, x.k]; if (!baru.length) return toast("Pilih minimal satu jenis beban.", "bad"); ubah("seri", SERI_BEBAN.map((y) => y.k).filter((k) => baru.includes(k))); } } },
              h("i", { style: { background: on ? x.warna : "transparent", borderColor: x.warna } }), x.nama);
          })));

      const berbeban = baris.filter((r) => r.total > 0);
      const totTA = berbeban.reduce((s0, r) => s0 + r.totalTA, 0);
      const maks = berbeban.reduce((m, r) => (r.total > m.total ? r : m), { total: 0 });
      const rata = berbeban.length ? (berbeban.reduce((s0, r) => s0 + r.total, 0) / berbeban.length) : 0;
      const stats = h("div", { class: "stats eks-stats" },
        h("div", { class: "stat" }, h("b", { text: angka(berbeban.length) }), h("span", { text: "Dosen membimbing" }), h("small", { class: "eks-delta", text: labelSem(st.sem) })),
        h("div", { class: "stat" }, h("b", { text: rata.toLocaleString("id-ID", { maximumFractionDigits: 1 }) }), h("span", { text: "Rata-rata mahasiswa bimbingan / dosen" })),
        h("div", { class: "stat warn" }, h("b", { text: angka(maks.total) }), h("span", { text: "Beban tertinggi" }), maks.id ? h("small", { class: "eks-delta", text: namaPendek(maks.id) }) : null),
        h("div", { class: "stat" }, h("b", { text: angka(totTA) }), h("span", { text: "Bimbingan TA aktif (dosen × mahasiswa)" })),
        h("div", { class: "stat" }, h("b", { text: angka(baris.reduce((s0, r) => s0 + r.totalUji, 0)) }), h("span", { text: "Penugasan menguji TA" })));

      const lebar = lebarIsi();
      const subSem = `${labelSem(st.sem)} (${tgl(a)} – ${tgl(b)})${st.angkatanB ? " · TA angkatan " + st.angkatanB : ""}${st.peranPb === "utama" ? " · pembimbing utama saja" : ""}`;
      const brsGrafik = baris.filter((r) => r.total > 0).map((r) => ({ id: r.id, label: namaPendek(r.id), judul: namaDosen(r.id), nilai: AKTIF.map((sb) => sb.v(r)), total: r.total }));
      const ketSeri = AKTIF.length === SERI_BEBAN.length ? "" : " · dihitung: " + AKTIF.map((x) => x.nama).join(", ");
      const kartuGrafikDosen = brsGrafik.length ? kartuGrafik({
        id: "beban", judul: "Mahasiswa bimbingan per dosen", sub: `${subSem}${ketSeri} · jumlah mahasiswa; klik nama dosen untuk rincian`,
        gambar: grafikTumpukH({ baris: brsGrafik, seri: AKTIF, lebar, onKlik: (x) => rincianDosen(x.id), aria: "Beban bimbingan per dosen" }),
        legend: AKTIF.map((x) => ({ label: x.nama, warna: x.warna })),
        png: () => ({ judul: "Beban bimbingan dosen", sub: subSem + ketSeri, nama: namaBerkas(`Beban bimbingan dosen ${labelSem(st.sem)}`) }),
        catatan: "Skripsi/tesis/disertasi: mahasiswa yang bimbingannya berjalan pada semester ini (mulai bimbingan ≤ akhir semester dan belum lulus sebelum awal semester). KP & PRGG: kelompok yang pelaksanaannya beririsan dengan semester. Kemah Kerja: hanya semester pelaksanaan KK.",
      }) : h("div", { class: "notice info", text: `Belum ada data bimbingan untuk ${labelSem(st.sem)}.` });

      // tabel utama
      const kol = [
        ["Dosen", null], ["Skripsi", "skripsi"], ["Tesis", "tesis"], ["Disertasi", "disertasi"], ["KP", "kp"], ["PRGG", "prgg"], ["Kemah Kerja", "kk"], ["Menguji TA", "uji"], ["Total", "total"],
      ];
      const sel = (r, j) => {
        const x = r.ta[j];
        if (!x.aktif) return h("td", { class: "num muted", text: "—" });
        const tg = TONGGAK[j];
        const angkT = Object.entries(x.angk).sort((p, q2) => String(p[0]).localeCompare(String(q2[0]))).map(([k, v]) => `${String(k).slice(-2)}: ${v.aktif}`).join(" · ");
        return h("td", { class: "num", title: `${x.aktif} aktif · ${x.s1} sudah ${tg.l1.toLowerCase()} · ${x.s2} sudah ${tg.l2.toLowerCase()} · ${x.lulus} lulus semester ini · ${x.utama} sebagai pembimbing utama` },
          h("b", { text: angka(x.aktif) }),
          h("div", { class: "eks-mini", text: `${x.s1} prop · ${x.s2} akhir · ${x.lulus} lulus` }),
          angkT ? h("div", { class: "eks-mini muted", text: "angk. " + angkT }) : null);
      };
      const selKel = (x, label = "kel") => x.kel ? h("td", { class: "num" }, h("b", { text: angka(x.mhs) }), h("div", { class: "eks-mini", text: `${x.kel} ${label}` })) : h("td", { class: "num muted", text: "—" });
      const tbody = h("tbody", null, baris.map((r) => h("tr", { class: "click", tabindex: 0, on: { click: () => rincianDosen(r.id), keydown: (e) => e.key === "Enter" && rincianDosen(r.id) } },
        h("td", null, h("div", { style: { fontWeight: 700 }, text: namaDosen(r.id) }), h("div", { class: "muted small", text: (D.dosenMap.get(r.id) || {}).kode || ((D.dosenMap.get(r.id) || {}).status || "") })),
        sel(r, "skripsi"), sel(r, "tesis"), sel(r, "disertasi"), selKel(r.kp),
        r.prgg.kel || r.prggUji.kel ? h("td", { class: "num" }, h("b", { text: angka(r.prgg.mhs) }), h("div", { class: "eks-mini", text: `${r.prgg.kel} kel bimbing · ${r.prggUji.kel} kel uji` })) : h("td", { class: "num muted", text: "—" }),
        selKel(r.kk), h("td", { class: "num", title: JENIS_TA.map((j) => `${api.JENIS_CFG[j].nama} ${r.uji[j]}`).join(" · "), text: r.totalUji ? angka(r.totalUji) : "—" }),
        h("td", { class: "num" }, h("b", { text: angka(r.total) })))));
      const csvDosen = () => unduhCsv(namaBerkas(`Beban dosen ${labelSem(st.sem)}.csv`),
        ["Dosen", "Kode", ...JENIS_TA.flatMap((j) => [`${api.JENIS_CFG[j].nama} aktif`, `${api.JENIS_CFG[j].nama} sudah ${TONGGAK[j].l1.toLowerCase()}`, `${api.JENIS_CFG[j].nama} sudah ${TONGGAK[j].l2.toLowerCase()}`, `${api.JENIS_CFG[j].nama} lulus`]),
          "KP kelompok", "KP mahasiswa", "PRGG kelompok dibimbing", "PRGG mahasiswa dibimbing", "PRGG kelompok diuji", "KK kelompok", "KK mahasiswa", "Menguji skripsi", "Menguji tesis", "Menguji disertasi", "Total mahasiswa bimbingan"],
        baris.map((r) => [namaDosen(r.id), (D.dosenMap.get(r.id) || {}).kode || "", ...JENIS_TA.flatMap((j) => [r.ta[j].aktif, r.ta[j].s1, r.ta[j].s2, r.ta[j].lulus]),
          r.kp.kel, r.kp.mhs, r.prgg.kel, r.prgg.mhs, r.prggUji.kel, r.kk.kel, r.kk.mhs, r.uji.skripsi, r.uji.tesis, r.uji.disertasi, r.total]));
      const kartuTabel = h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" },
          h("div", null, h("h3", { text: "Rincian beban per dosen" }), h("p", { class: "muted small", text: `${subSem}${ketSeri} · ${baris.length} dosen · klik baris untuk rincian & tren per semester` })),
          h("div", { class: "actions" }, h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh CSV", on: { click: csvDosen } }))),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data eks-beban" },
          h("thead", null, h("tr", null, kol.map(([t, k]) => h("th", { class: k ? "num" : "", text: t })))), tbody)),
        h("p", { class: "muted small eks-cat", text: "Angka tebal = jumlah mahasiswa. “prop/akhir” = sudah seminar proposal / seminar akhir (disertasi: komprehensif / ujian tertutup) per akhir semester; “angk.” = sebaran angkatan. PRGG dihitung per mata kuliah (PRGG I semester gasal, PRGG II semester genap). Menguji = jumlah ujian TA pada semester ini sebagai penguji (bukan slot pembimbing)." }));
      return h("div", null, filter, stats, kartuGrafikDosen, kartuTabel);
    }
    function hitungBebanKosong(id) {
      return { id, ta: Object.fromEntries(JENIS_TA.map((j) => [j, { aktif: 0, s1: 0, s2: 0, lulus: 0, utama: 0, angk: {}, daftar: [] }])),
        kp: { kel: 0, mhs: 0, daftar: [] }, prgg: { kel: 0, mhs: 0, daftar: [] }, prggUji: { kel: 0, mhs: 0, daftar: [] }, kk: { kel: 0, mhs: 0, daftar: [] },
        uji: { skripsi: 0, tesis: 0, disertasi: 0 }, totalTA: 0, total: 0, totalUji: 0 };
    }

    /** Dialog rincian satu dosen: per angkatan, daftar bimbingan, kelompok KP/PRGG/KK, tren 6 semester. */
    function rincianDosen(id) {
      const opsi = { angkatan: st.angkatanB, peranPb: st.peranPb };
      const r = hitungBeban(st.sem, opsi).get(id) || hitungBebanKosong(id);
      const sems = daftarSemester().filter((k) => k <= semDari(D.hariIni) || k === st.sem).slice(0, 8).reverse();
      const tren = sems.map((k) => ({ k, r: hitungBeban(k, opsi).get(id) || hitungBebanKosong(id) }));
      const dlg = document.getElementById("dialog");
      const tutup = () => { dlg.close(); dlg.classList.remove("dlg-lebar"); };
      const blokTA = JENIS_TA.filter((j) => r.ta[j].aktif).map((j) => {
        const x = r.ta[j], tg = TONGGAK[j], cfg = api.JENIS_CFG[j];
        const angk = Object.entries(x.angk).sort((p, q2) => String(q2[0]).localeCompare(String(p[0])));
        return h("div", null,
          h("h3", { class: "eks-sub", text: `${cfg.nama}: ${x.aktif} mahasiswa (${x.utama} sebagai ${cfg.labelPb[0].toLowerCase()})` }),
          h("div", { class: "table-wrap" }, tabelSederhana(["Angkatan", "Aktif", `Sudah ${tg.l1.toLowerCase()}`, `Sudah ${tg.l2.toLowerCase()}`, "Lulus semester ini"],
            [...angk.map(([k, v]) => [k, angka(v.aktif), angka(v.s1), angka(v.s2), angka(v.lulus)]), ["Jumlah", angka(x.aktif), angka(x.s1), angka(x.s2), angka(x.lulus)]])),
          daftarMahasiswa(`Daftar mahasiswa ${cfg.kecil} — ${namaDosen(id)} — ${labelSem(st.sem)}`,
            x.daftar.map((d) => d.t).sort((p, q2) => String(p.n).localeCompare(String(q2.n), "id")), j, null,
            (t) => cfg.labelPb[t.p.indexOf(id)] || "—"));
      });
      const blokKel = (judul, x, kolom) => x.kel ? h("div", null, h("h3", { class: "eks-sub", text: `${judul}: ${x.kel} kelompok, ${x.mhs} mahasiswa` }),
        h("div", { class: "table-wrap" }, tabelSederhana(kolom.map((k) => k[0]), x.daftar.slice().sort((p, q2) => String(p.pid).localeCompare(String(q2.pid)) || p.k - q2.k).map((d) => kolom.map((k) => k[1](d)))))) : null;
      const kolomTren = [["Semester", (t) => labelSem(t.k)], ...SERI_BEBAN.map((sb) => [sb.nama, (t) => angka(sb.v(t.r))]), ["PRGG diuji (kel.)", (t) => angka(t.r.prggUji.kel)],
        ["Menguji TA", (t) => angka(t.r.totalUji)], ["Total", (t) => angka(t.r.total)]];
      const lebar = Math.min(860, window.innerWidth - 80);
      const gTren = grafikKolom({ kategori: tren.map((t) => t.k), labelKat: (i) => labelSem(tren[i].k).replace(/^(\d{4})\/\d{2}(\d{2})/, "$1/$2"),
        seri: SERI_BEBAN.map((sb) => ({ nama: sb.nama, warna: sb.warna, nilai: tren.map((t) => sb.v(t.r)) })), mode: "tumpuk", lebar, tinggi: 240,
        judulTip: (i) => labelSem(tren[i].k), aria: "Tren beban per semester" });
      const isiDlg = h("div", { class: "dlg-body eks-dlg" },
        h("div", { class: "split" }, h("div", null, h("p", { class: "eyebrow", text: `Rincian beban · ${labelSem(st.sem)}` }), h("h2", { text: namaDosen(id) })),
          h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Tutup", on: { click: tutup } })),
        h("div", { class: "stats eks-stats" }, SERI_BEBAN.map((sb) => h("div", { class: "stat" }, h("b", { text: angka(sb.v(r)) }), h("span", { text: sb.nama }))),
          h("div", { class: "stat" }, h("b", { text: angka(r.totalUji) }), h("span", { text: "Menguji TA" }))),
        h("section", null, h("div", { class: "split" }, h("h3", { class: "eks-sub", text: "Tren beban per semester (mahasiswa)" }),
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh PNG",
            on: { click: () => unduhPng(gTren, { judul: `Tren beban bimbingan — ${namaDosen(id)}`, sub: "Jumlah mahasiswa per semester", legend: SERI_BEBAN.map((x) => ({ label: x.nama, warna: x.warna })), nama: namaBerkas(`Tren beban ${namaDosen(id)}`) }) } })),
          legenda(SERI_BEBAN.map((x) => ({ label: x.nama, warna: x.warna }))), h("div", { class: "eks-chart" }, gTren),
          h("div", { class: "table-wrap" }, tabelSederhana(kolomTren.map((k) => k[0]), tren.slice().reverse().map((t) => kolomTren.map((k) => k[1](t)))))),
        blokTA.length ? blokTA : h("p", { class: "muted", text: "Tidak ada bimbingan skripsi/tesis/disertasi pada semester ini." }),
        blokKel("Kerja Praktik", r.kp, [["Periode", (d) => d.pid], ["Kelompok", (d) => d.k], ["Mahasiswa", (d) => d.n], ["Pelaksanaan", (d) => `${tgl(d.m)} – ${tgl(d.s)}`]]),
        blokKel("PRGG (pembimbing)", r.prgg, [["Periode", (d) => d.pid], ["Mata kuliah", (d) => d.mk], ["Kelompok", (d) => d.k], ["Mahasiswa", (d) => d.n]]),
        blokKel("PRGG (penguji)", r.prggUji, [["Periode", (d) => d.pid], ["Mata kuliah", (d) => d.mk], ["Kelompok", (d) => d.k], ["Peran", (d) => d.peran === "penguji1" ? "Penguji 1" : "Penguji 2"], ["Mahasiswa", (d) => d.n]]),
        blokKel("Kemah Kerja", r.kk, [["Periode", (d) => d.pid], ["Kelompok", (d) => d.k], ["Komponen dinilai", (d) => (d.komp || []).join(", ")], ["Mahasiswa", (d) => d.n]]));
      dlg.classList.add("dlg-lebar");
      dlg.replaceChildren(isiDlg, h("div", { class: "dlg-foot" }, h("button", { class: "btn btn-primary", type: "button", text: "Tutup", on: { click: tutup } })));
      dlg.oncancel = () => dlg.classList.remove("dlg-lebar");
      const tipLama = tip;
      tip = h("div", { class: "eks-tip", role: "tooltip", hidden: true });
      isiDlg.style.position = "relative"; isiDlg.append(tip);
      const wadahLama = wadah; wadah = isiDlg;
      dlg.addEventListener("close", () => { tip = tipLama; wadah = wadahLama; }, { once: true });
      dlg.showModal();
    }

    /* ------------------------------------------------------------ superadmin: pengaturan akses */
    function panelAkses() {
      const isi = h("div", { class: "eks-akses-isi" }, h("p", { class: "muted small", text: "Memuat…" }));
      const det = h("details", { class: "card eks-akses" }, h("summary", null, h("b", { text: "Pengaturan akses Dashboard Eksekutif" }), h("span", { class: "muted small", text: " · khusus superadmin" })), isi);
      det.addEventListener("toggle", async () => {
        if (!det.open || det.__dimuat) return;
        det.__dimuat = true;
        try { isi.replaceChildren(...isiAkses(await q(SP().rpc("eks_status")), isi).filter(Boolean)); }
        catch (e) { isi.replaceChildren(h("div", { class: "notice bad", text: pesanError(e) })); }
      });
      return det;
    }
    function isiAkses(s0, isi) {
      const buatToken = async () => {
        const ok = await api.dialog({ title: "Buat token sinkron baru?", ok: "Buat token",
          body: "Token lama langsung tidak berlaku. Salin token baru ke Script property EKS_TOKEN di GAS MyDTGD Auth." });
        if (!ok) return;
        try {
          const tok = await q(SP().rpc("eks_buat_token"));
          const f = h("input", { class: "input", readonly: true, value: tok, "aria-label": "Token" });
          const dlg = document.getElementById("dialog");
          dlg.replaceChildren(h("div", { class: "dlg-body" }, h("h2", { text: "Token sinkron eksekutif" }),
            h("p", { text: "Token hanya ditampilkan sekali. Simpan sebagai Script property EKS_TOKEN di project GAS “MyDTGD Auth”, lalu jalankan sinkronEksekutif()." }), f),
            h("div", { class: "dlg-foot" },
              h("button", { class: "btn btn-outline", type: "button", text: "Salin", on: { click: async () => { try { await navigator.clipboard.writeText(tok); toast("Token disalin.", "ok"); } catch (_) { f.select(); } } } }),
              h("button", { class: "btn btn-primary", type: "button", text: "Selesai", on: { click: () => dlg.close() } })));
          dlg.showModal(); f.select();
          isi.replaceChildren(...isiAkses(await q(SP().rpc("eks_status")), isi).filter(Boolean));
        } catch (e) { toast(pesanError(e), "bad"); }
      };
      return [
        h("p", { class: "small" }, "Pejabat diatur superadmin di portal: ", h("a", { href: "../pengguna/#/pejabat", text: "Pengguna & Akses → Pejabat" }),
          " (jabatan dan akhir masa jabatan). Sinkron dari spreadsheet Autentifikasi sudah dihentikan sejak 26 Nov 2026. Superadmin selalu punya akses."),
        h("dl", { class: "kv" },
          h("dt", { text: "Jumlah pejabat" }), h("dd", { text: String(s0.daftar.length) })),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" },
          h("thead", null, h("tr", null, ["Pejabat", "Jabatan", "Berlaku sampai", "Status"].map((x) => h("th", { text: x })))),
          h("tbody", null, s0.daftar.length ? s0.daftar.map((d) => h("tr", null,
            h("td", null, h("div", { style: { fontWeight: 700 }, text: d.nama || "—" }), h("div", { class: "muted small", text: d.email })),
            h("td", { text: d.jabatan || "—" }), h("td", { text: d.berlaku_sampai ? tgl(d.berlaku_sampai) : "tanpa batas" }),
            h("td", null, h("span", { class: "badge " + (d.aktif ? "ok" : d.terdaftar ? "dim" : "warn"), text: d.aktif ? "Aktif" : d.terdaftar ? "Berakhir" : "Belum terdaftar" }))))
            : [h("tr", null, h("td", { colspan: 4, class: "muted", text: "Belum ada pejabat." }))]))),
        h("div", { class: "actions end" }, h("a", { class: "btn btn-outline btn-sm", href: "../pengguna/#/pejabat", text: "Kelola pejabat" })),
      ];
    }

    return { render };
  };
})();
