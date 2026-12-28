/* ==========================================================================
   SIGMA v2 — Sistem Informasi Geodesi Manajemen Broadcast & Angket · Departemen Teknik Geodesi FT UGM
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk).
   * Data dari Supabase schema `sigma` (RLS + RPC). Semua penulisan lewat RPC yang memeriksa hak di database.
   * Admin (superadmin): tambah/ubah/hapus/impor alumni, non-alumni (mitra), pengguna lulusan; berhenti berlangganan; milis.
   * Pengirim (THL dll., level pengguna): melihat data, membuat newsletter, mengirim broadcast, melihat riwayat.
   * Pengiriman: broadcast + antrean per penerima di database → GAS "SIGMA Pengirim" di akun official mengambil antrean
     (bertoken), mengirim dengan MailApp sesuai kuota harian, melapor balik. Riwayat berhalaman di server.
   * Draf newsletter disimpan di database (bukan file Drive) → pratinjau langsung. Gambar: tautan Drive/https atau unggah
     ke folder Drive official lewat GAS (akses diperiksa ke Supabase dengan token sesi).
   * DOM dibangun dengan textContent; HTML newsletter dibersihkan (daftar putih) dan dipratinjau di iframe sandbox.
   ========================================================================== */
(function () {
  "use strict";

  /* ------------------------------------------------------------------ util */
  const $ = (s, r = document) => r.querySelector(s);
  function h(tag, attrs, ...kids) {
    const el = document.createElement(tag);
    if (attrs) {
      for (const [k, v] of Object.entries(attrs)) {
        if (v === null || v === undefined || v === false) continue;
        if (k === "class") el.className = v;
        else if (k === "text") el.textContent = v;
        else if (k === "on") Object.entries(v).forEach(([ev, fn]) => el.addEventListener(ev, fn));
        else if (k === "dataset") Object.assign(el.dataset, v);
        else if (k === "style" && typeof v === "object") Object.entries(v).forEach(([p, x]) => el.style.setProperty(p, x));
        else if (k === "value") el.value = v;
        else if (k in el && typeof v !== "string") el[k] = v;
        else el.setAttribute(k, v === true ? "" : v);
      }
    }
    for (const kid of kids.flat(Infinity)) {
      if (kid === null || kid === undefined || kid === false) continue;
      el.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
    }
    return el;
  }
  const NS = "http://www.w3.org/2000/svg";
  function s(tag, attrs, ...kids) {
    const el = document.createElementNS(NS, tag);
    Object.entries(attrs || {}).forEach(([k, v]) => { if (v !== null && v !== undefined) el.setAttribute(k, String(v)); });
    kids.flat().forEach((k) => { if (k !== null && k !== undefined) el.append(k instanceof Node ? k : document.createTextNode(String(k))); });
    return el;
  }
  const svg = (path, size = 18) => {
    const e = s("svg", { viewBox: "0 0 24 24", width: size, height: size, fill: "none", stroke: "currentColor", "stroke-width": 2,
      "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true" });
    path.split("|").forEach((d) => e.append(s("path", { d })));
    return e;
  };
  const IKON = {
    buka: "M14 3h7v7|M10 14L21 3|M21 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5",
    pena: "M12 20h9|M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z",
    unduh: "M12 3v12|M7 10l5 5 5-5|M5 21h14",
    tambah: "M12 5v14|M5 12h14",
    simpan: "M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z|M17 21v-8H7v8|M7 3v5h8",
    hapus: "M3 6h18|M8 6V4h8v2|M19 6l-1 14H6L5 6",
    tameng: "M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z",
    pesan: "M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z",
    nilai: "M9 11l3 3L22 4|M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11",
    tempel: "M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2|M9 2h6v4H9z",
    gambar: "M3 5h18v14H3z|M3 16l5-5 4 4 3-3 6 6|M15 9h.01",
    gembok: "M5 11h14v10H5z|M8 11V7a4 4 0 0 1 8 0v4",
    kirim: "M22 2L11 13|M22 2l-7 20-4-9-9-4z",
    unggah: "M12 21V9|M7 14l5-5 5 5|M5 3h14",
    mata: "M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z|M12 9a3 3 0 1 1 0 6 3 3 0 0 1 0-6z",
    tautan: "M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7|M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7",
    surat: "M4 4h16v16H4z|M4 6l8 7 8-7",
  };

  function toast(msg, type = "") {
    const t = h("div", { class: "toast " + type, role: "status", text: msg });
    $("#toastZone").append(t);
    setTimeout(() => t.remove(), type === "bad" ? 7000 : 4000);
  }
  function pesanError(e) {
    const m = (e && (e.message || e.details || e.hint)) || String(e);
    if (/JWT|session/i.test(m)) return "Sesi Anda berakhir. Silakan masuk kembali dari portal.";
    if (/Failed to fetch|NetworkError/i.test(m)) return "Tidak dapat terhubung ke server. Periksa koneksi internet Anda.";
    return m;
  }
  function dialog({ title, body, ok = "Lanjutkan", danger = false, catatan = null, isi = null }) {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const btnOk = h("button", { class: "btn " + (danger ? "btn-danger" : "btn-primary"), type: "button", text: ok });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: title }), body ? h("p", { text: body }) : null, isi,
          catatan ? h("div", { class: "notice warn", text: catatan }) : null),
        h("div", { class: "dlg-foot" }, btnNo, btnOk));
      const close = (v) => { dlg.close(); resolve(v); };
      btnNo.onclick = () => close(false);
      btnOk.onclick = () => close(true);
      dlg.oncancel = () => resolve(false);
      dlg.showModal();
      btnOk.focus();
    });
  }
  /** Dialog lebar (formulir/detail). `sebelumTutup` → false membatalkan tutup. */
  function bukaBesar(judul, subjudul, isi, kaki, sebelumTutup) {
    const dlg = $("#dialogBesar");
    const x = h("button", { class: "dlg-x", type: "button", "aria-label": "Tutup", text: "×" });
    dlg.replaceChildren(...[
      h("div", { class: "dlg-body" },
        h("div", { class: "dlg-head" }, h("div", null, subjudul ? h("div", { class: "eyebrow", text: subjudul }) : null, h("h2", { text: judul })), x),
        isi),
      kaki ? h("div", { class: "dlg-foot" }, kaki) : null].filter(Boolean));   // replaceChildren(null) menulis teks "null"
    const tutup = async (paksa) => {
      if (!paksa && sebelumTutup && !(await sebelumTutup())) return;
      if (dlg.open) dlg.close();
    };
    x.onclick = () => tutup();
    dlg.oncancel = (e) => { e.preventDefault(); tutup(); };
    if (!dlg.open) dlg.showModal();
    dlg.querySelector(".dlg-body").scrollTop = 0;
    return { dlg, tutup };
  }
  /** Tombol dengan status sibuk selama aksi async. */
  async function sibuk(btn, fn, teks = "Menyimpan…") {
    const asal = Array.from(btn.childNodes);
    btn.disabled = true; btn.replaceChildren(teks);
    try { return await fn(); } finally { btn.disabled = false; btn.replaceChildren(...asal); }
  }

  const BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
  function tglIndo(v, pendek = false) {
    if (!v) return "—";
    const d = new Date(String(v).length === 10 ? v + "T00:00:00" : v);
    if (Number.isNaN(d.getTime())) return "—";
    return d.toLocaleDateString("id-ID", { day: "numeric", month: pendek ? "short" : "long", year: "numeric" });
  }
  const hariIni = () => { const d = new Date(); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 10); };
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();
  const urlAman = (u) => (typeof u === "string" && /^https?:\/\/[^\s<>"]+$/.test(u.trim()) ? u.trim() : null);
  const angka = (v, d = 0) => (v === null || v === undefined || v === "" ? "—" : Number(v).toLocaleString("id-ID", { maximumFractionDigits: d }));
  const csvEsc = (v) => `"${String(v === null || v === undefined ? "" : v).replace(/"/g, '""')}"`;
  function unduhCsv(nama, baris) {
    const blob = new Blob(["﻿" + baris.join("\r\n")], { type: "text/csv;charset=utf-8" });
    const a = h("a", { href: URL.createObjectURL(blob), download: nama });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  }
  function debounce(fn, ms) { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); }; }
  const simpanLokal = (k, v) => { try { v === null ? localStorage.removeItem(k) : localStorage.setItem(k, JSON.stringify(v)); } catch (_) { /* abaikan */ } };
  const bacaLokal = (k) => { try { return JSON.parse(localStorage.getItem(k) || "null"); } catch (_) { return null; } };

  /* ----------------------------------------------------------- tampilan umum */
  /* ----------------------------------------------------------- tampilan umum */
  const app = () => $("#app");
  function tampil(...nodes) {
    app().replaceChildren(...nodes.flat().filter(Boolean));
    document.body.classList.remove("is-loading");
  }
  function memuat(teks = "Memuat…") { tampil(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: teks }))); }
  function halamanError(judul, pesan, ...aksi) {
    tampil(h("div", { class: "empty" }, h("h2", { text: judul }), h("p", { class: "muted", style: { "margin-top": "6px" }, text: pesan }),
      aksi.length ? h("div", { class: "actions", style: { "justify-content": "center", "margin-top": "16px" } }, aksi) : null));
  }
  function pageHead(eyebrow, judul, desk, ...aksi) {
    return h("div", { class: "page-head" },
      h("div", null, h("div", { class: "eyebrow", text: eyebrow }), h("h1", { text: judul }), desk ? h("p", { class: "muted", style: { "margin-top": "4px" }, text: desk }) : null),
      aksi.length ? h("div", { class: "actions" }, aksi) : null);
  }
  function fSel(label, opsi, nilai, onChange, cls = "") {
    return h("div", { class: "field " + cls }, h("label", { text: label }),
      h("select", { class: "input", on: { change: (e) => onChange(e.target.value) } },
        opsi.map(([v, t]) => h("option", { value: v, selected: String(v) === String(nilai), text: t }))));
  }
  function pager(total, st, onChange, sizes = [10, 20, 50, 100]) {
    const pages = Math.max(1, Math.ceil(total / st.size));
    if (st.page > pages) st.page = pages;
    const btn = (t, p, dis, act) => h("button", { type: "button", text: t, disabled: dis, class: act ? "active" : null, on: { click: () => { st.page = p; onChange(); } } });
    const nums = [];
    for (let p = 1; p <= pages; p++) {
      if (p === 1 || p === pages || Math.abs(p - st.page) <= 1) nums.push(btn(String(p), p, false, p === st.page));
      else if (nums.length && nums[nums.length - 1].className !== "gap") nums.push(h("span", { class: "gap", text: "…" }));
    }
    const awal = total ? (st.page - 1) * st.size + 1 : 0;
    return h("div", { class: "pager" },
      h("span", { class: "info" }, `Menampilkan ${awal}–${Math.min(total, st.page * st.size)} dari ${total}`,
        h("select", { "aria-label": "Jumlah per halaman", on: { change: (e) => { st.size = Number(e.target.value); st.page = 1; onChange(); } } },
          sizes.map((z) => h("option", { value: z, selected: z === st.size, text: z + " / halaman" })))),
      pages > 1 ? h("div", { class: "pages" }, btn("‹", st.page - 1, st.page === 1), nums, btn("›", st.page + 1, st.page === pages)) : null);
  }
  const potong = (rows, st) => rows.slice((st.page - 1) * st.size, st.page * st.size);
  function tabs(items, aktif) {
    return h("nav", { class: "tabs", "aria-label": "Sub-menu" }, items.filter(Boolean).map(([href, t, k, n]) =>
      h("a", { href, class: k === aktif ? "active" : null, "aria-current": k === aktif ? "page" : null }, t, n ? h("span", { class: "count", text: String(n) }) : null)));
  }
  function sectionHead(judul, ...aksi) {
    return h("div", { class: "section-head" }, h("h2", { text: judul }), aksi.length ? h("div", { class: "actions" }, aksi) : null);
  }

  /* ================================================================ GRAFIK (SVG, tanpa pustaka) — interaktif */
  // Tooltip bersama: muncul saat kursor di atas elemen grafik, elemen lain diredupkan (sorotan).
  // Sentuh (ponsel): ketuk untuk menampilkan, ketuk di luar untuk menutup.
  function elTip() {
    let t = document.getElementById("tip");
    if (!t) { t = h("div", { id: "tip", class: "tip", role: "tooltip", hidden: true }); document.body.append(t); }
    return t;
  }
  /** Isi tooltip: judul, baris [{l, v, c, tebal}], catatan kaki. */
  function isiTip(judul, baris, kaki) {
    return [h("div", { class: "tip-judul", text: judul }),
      baris && baris.length ? h("div", { class: "tip-baris" }, baris.map((b) => h("div", { class: "tip-row" + (b.tebal ? " tebal" : "") },
        b.c ? h("i", { style: { background: b.c } }) : h("i", { class: "kosong" }), h("span", { text: b.l }), h("b", { text: b.v })))) : null,
      kaki ? h("div", { class: "tip-kaki", text: kaki }) : null].filter(Boolean);
  }
  let tipAktif = null;
  function tutupTip() {
    const t = document.getElementById("tip");
    if (t) t.hidden = true;
    if (tipAktif) { tipAktif.keluar(); tipAktif = null; }
  }
  document.addEventListener("pointerdown", (e) => { if (tipAktif && !tipAktif.el.contains(e.target)) tutupTip(); });
  window.addEventListener("scroll", () => { if (tipAktif && tipAktif.sentuh) tutupTip(); }, { passive: true });
  /** Pasang tooltip + sorotan pada `el`. isi() → node tooltip; masuk()/keluar() → sorot / lepas sorotan. */
  function pasangTip(el, isi, masuk, keluar) {
    const letak = (x, y) => {
      const t = elTip(), r = t.getBoundingClientRect();
      t.style.left = Math.max(8, Math.min(x + 14, innerWidth - r.width - 8)) + "px";
      t.style.top = (y + 14 + r.height > innerHeight - 8 ? Math.max(8, y - r.height - 12) : y + 14) + "px";
    };
    const tampilkan = (e, sentuh) => {
      if (tipAktif && tipAktif.el !== el) tutupTip();
      const t = elTip();
      t.replaceChildren(...isi());
      t.hidden = false;
      letak(e.clientX, e.clientY);
      if (masuk) masuk();
      tipAktif = { el, keluar: keluar || (() => {}), sentuh };
    };
    el.addEventListener("pointerenter", (e) => { if (e.pointerType !== "touch") tampilkan(e, false); });
    el.addEventListener("pointermove", (e) => { if (e.pointerType !== "touch" && tipAktif && tipAktif.el === el) letak(e.clientX, e.clientY); });
    el.addEventListener("pointerleave", (e) => { if (e.pointerType !== "touch" && tipAktif && tipAktif.el === el) tutupTip(); });
    el.addEventListener("pointerdown", (e) => { if (e.pointerType === "touch") { e.stopPropagation(); tampilkan(e, true); } });
  }
  const persen = (v, tot) => (tot ? `${Math.round((v / tot) * 1000) / 10}%`.replace(".", ",") : "—");

  function donut(segs, pusatTeks, pusatSub) {
    const tot = segs.reduce((x, sg) => x + sg.v, 0) || 1;
    const R = 15.9155, K = 2 * Math.PI * R;
    let off = 0;
    const box = s("svg", { viewBox: "0 0 42 42", role: "img", "aria-label": segs.map((sg) => `${sg.l} ${sg.v}`).join(", ") },
      s("circle", { cx: 21, cy: 21, r: R, fill: "none", stroke: "#e5e9f0", "stroke-width": 6 }));
    const pB = h("b", { text: pusatTeks }), pS = h("span", { text: pusatSub });
    const legend = h("div", { class: "legend" });
    const lepas = () => { box.classList.remove("fokus"); box.querySelectorAll(".seg.on").forEach((c) => c.classList.remove("on")); legend.querySelectorAll(".on").forEach((c) => c.classList.remove("on")); pB.textContent = pusatTeks; pS.textContent = pusatSub; };
    segs.forEach((sg) => {
      if (!sg.v) return;
      const f = sg.v / tot;
      const c = s("circle", { class: "seg", cx: 21, cy: 21, r: R, fill: "none", stroke: sg.c, "stroke-width": 6, "stroke-dasharray": `${f * K} ${K - f * K}`, "stroke-dashoffset": -off * K });
      const lg = h("span", { class: "lg" }, h("i", { style: { background: sg.c } }), `${sg.l} ${sg.v} (${Math.round(f * 100)}%)`);
      const sorot = () => { box.classList.add("fokus"); c.classList.add("on"); lg.classList.add("on"); pB.textContent = angka(sg.v); pS.textContent = persen(sg.v, tot); };
      const tip = () => isiTip(sg.l, [{ l: "Jumlah", v: angka(sg.v), c: sg.c }, { l: "Porsi", v: persen(sg.v, tot) }]);
      pasangTip(c, tip, sorot, lepas);
      pasangTip(lg, tip, sorot, lepas);
      box.append(c); legend.append(lg);
      off += f;
    });
    return h("div", { class: "donut-box" }, h("div", { class: "donut" }, box, h("div", { class: "pusat" }, h("div", null, pB, pS))), legend);
  }
  /** Bar horizontal: rows = [{l, sub, parts:[{v,c,t}]}]. */
  function barList(rows, maks) {
    const mx = maks || Math.max(1, ...rows.map((r) => r.parts.reduce((x, p) => x + p.v, 0)));
    const totSemua = rows.reduce((x, r) => x + r.parts.reduce((y, p) => y + p.v, 0), 0);
    const list = h("div", { class: "blist interaktif" });
    rows.forEach((r) => {
      const tot = r.parts.reduce((x, p) => x + p.v, 0);
      const row = h("div", { class: "brow" },
        h("div", { class: "lb" }, r.l, r.sub ? h("small", { text: r.sub }) : null),
        h("div", { class: "tr", role: "img", "aria-label": `${r.l}: ${tot}` }, r.parts.map((p) => p.v ? h("i", { style: { width: (p.v * 100) / mx + "%", background: p.c } }) : null)),
        h("div", { class: "n", text: angka(tot) }));
      pasangTip(row, () => isiTip(r.l, [...(r.parts.length > 1 ? r.parts.filter((p) => p.v).map((p) => ({ l: p.t || "", v: angka(p.v), c: p.c })) : []),
        { l: r.parts.length > 1 ? "Total" : "Jumlah", v: angka(tot), c: r.parts.length > 1 ? null : r.parts[0].c, tebal: true }], `${persen(tot, totSemua)} dari seluruh baris`),
        () => { list.classList.add("fokus"); row.classList.add("on"); }, () => { list.classList.remove("fokus"); row.classList.remove("on"); });
      list.append(row);
    });
    return list;
  }
  /** Kolom vertikal. kat = [{k, l, judul?}], seri = [{k, l, c}], nilai(katK, seriK). grouped: seri berdampingan (bukan bertumpuk).
   *  Arahkan kursor ke satu kolom → kolom tersorot + tooltip rincian per seri. */
  function kolom(kat, seri, nilai, { grouped = false, label = "Grafik" } = {}) {
    const n = Math.max(1, kat.length);
    const W = Math.max(760, n * (grouped ? 96 : 46)), H = 250, L = 34, B = 34, T = 16;
    const tot = (k) => seri.reduce((x, sr) => x + (nilai(k, sr.k) || 0), 0);
    const puncak = Math.max(1, ...kat.map((c) => (grouped ? Math.max(...seri.map((sr) => nilai(c.k, sr.k) || 0)) : tot(c.k))));
    const mx = Math.max(4, Math.ceil(puncak / 4) * 4);
    const el = s("svg", { class: "vbar interaktif", viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": label, style: `min-width:${W > 1000 ? W : 0}px` });
    for (let g = 0; g <= 4; g++) {
      const y = H - B - ((H - B - T) * g) / 4;
      el.append(s("line", { x1: L, x2: W - 6, y1: y, y2: y, stroke: "#e5e9f0" }), s("text", { x: L - 6, y: y + 4, "text-anchor": "end", "font-size": 11, fill: "#64748b" }, Math.round((mx * g) / 4)));
    }
    const lebar = (W - L - 10) / n;
    const semuaTot = kat.reduce((x, c) => x + tot(c.k), 0);
    kat.forEach((c, i) => {
      const x = L + 4 + i * lebar;
      const g = s("g", { class: "kol" });
      g.append(s("rect", { class: "hit", x: x, y: T - 6, width: lebar, height: H - B - T + 6, fill: "transparent" }));
      if (grouped) {
        const bw = Math.min(26, (lebar - 12) / seri.length);
        seri.forEach((sr, j) => {
          const v = nilai(c.k, sr.k) || 0;
          const hh = ((H - B - T) * v) / mx;
          const bx = x + (lebar - bw * seri.length) / 2 + j * bw;
          g.append(s("rect", { class: "bar", x: bx + 1, y: H - B - hh, width: bw - 2, height: hh, rx: 3, fill: sr.c }));
          if (v) g.append(s("text", { x: bx + bw / 2, y: H - B - hh - 4, "text-anchor": "middle", "font-size": 10, fill: "#334155", "font-weight": 700 }, v));
        });
      } else {
        let y = H - B;
        seri.forEach((sr) => {
          const v = nilai(c.k, sr.k) || 0;
          if (!v) return;
          const hh = ((H - B - T) * v) / mx;
          y -= hh;
          g.append(s("rect", { class: "bar", x: x + 5, y, width: Math.max(4, lebar - 10), height: hh, rx: 3, fill: sr.c }));
        });
        const t = tot(c.k);
        if (t) g.append(s("text", { x: x + lebar / 2, y: y - 4, "text-anchor": "middle", "font-size": 10, fill: "#334155", "font-weight": 700 }, t));
      }
      g.append(s("text", { x: x + lebar / 2, y: H - 12, "text-anchor": "middle", "font-size": 10.5, fill: "#64748b" }, c.l));
      const t = tot(c.k);
      pasangTip(g, () => isiTip(c.judul || c.l,
        [...seri.map((sr) => ({ l: sr.l, v: angka(nilai(c.k, sr.k) || 0), c: sr.c })).filter((b) => grouped || b.v !== "0"),
          ...(grouped || seri.length < 2 ? [] : [{ l: "Total", v: angka(t), tebal: true }])],
        t ? (grouped ? null : `${persen(t, semuaTot)} dari total rentang`) : "Tidak ada data"),
        () => { el.classList.add("fokus"); g.classList.add("on"); }, () => { el.classList.remove("fokus"); g.classList.remove("on"); });
      el.append(g);
    });
    return h("div", null, h("div", { class: "vbar-wrap" }, el),
      h("div", { class: "legend" }, seri.map((sr) => h("span", null, h("i", { style: { background: sr.c } }), sr.l))));
  }

  /* ================================================================ SIGMA — state & data */
  let DB = null, me = null, mode = null;          // mode "pengguna" = pratinjau tampilan pengirim (THL) oleh admin
  const S = () => DB.schema("sigma");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const adm = () => !!(me && me.admin) && !mode;
  const sup = () => !!(me && me.superadmin) && !mode;
  const D = { set: null, prov: [], milis: [], berhenti: null, alumni: null, mitra: null, pengguna: null, nl: null, gas: null };
  let penjagaKeluar = null;
  /** replaceChildren tanpa menulis "null"/"false" untuk anak bersyarat. */
  const ganti = (el, ...k) => el.replaceChildren(...k.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));                        // fungsi async → false membatalkan pindah halaman (formulir belum disimpan)

  // Sama dengan private.sg_email_ok di database.
  const EMAIL_RE = /^[a-z0-9!#$%&'*+/=?^_`{|}~-]+(\.[a-z0-9!#$%&'*+/=?^_`{|}~-]+)*@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,24}$/;
  const emailOk = (e) => !!e && e.length <= 254 && EMAIL_RE.test(e);
  const esc = (v) => String(v === null || v === undefined ? "" : v).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

  async function ambilSemua(tabel, urut = "nama") {
    const out = [], N = 1000;
    for (let i = 0; i < 40; i++) {
      const rows = await q(S().from(tabel).select("*").order(urut).order("id").range(i * N, i * N + N - 1));
      const ada = new Set(out.map((r) => r.id)), baru = rows.filter((r) => !ada.has(r.id));
      out.push(...baru);
      if (rows.length < N || !baru.length) break;
    }
    return out;
  }
  async function muatReferensi() {
    const [set, prov, milis] = await Promise.all([
      q(S().from("pengaturan").select("*").maybeSingle()),
      q(S().from("provinsi").select("*").order("urutan")),
      q(S().from("milis").select("*").order("urutan")),
    ]);
    D.set = set; D.prov = prov; D.milis = milis;
  }
  async function berhentiSet(paksa) {
    if (!D.berhenti || paksa) {
      const rows = [], N = 1000;
      for (let i = 0; i < 40; i++) {
        const r = await q(S().from("berhenti").select("*").order("created_at", { ascending: false }).order("email").range(i * N, i * N + N - 1));
        rows.push(...r); if (r.length < N) break;
      }
      D.berhenti = { rows, set: new Set(rows.map((r) => r.email)) };
    }
    return D.berhenti;
  }
  const TABEL = { alumni: "alumni", mitra: "mitra", pengguna: "pengguna_lulusan" };
  async function kontak(jenis, paksa) {
    if (!D[jenis] || paksa) {
      const [rows, b] = await Promise.all([ambilSemua(TABEL[jenis], jenis === "alumni" ? "angkatan" : "nama"), berhentiSet(paksa)]);
      D[jenis] = rows.map((r) => ({ ...r, _st: statusKontak(r, b.set),
        _cari: [r.nama, r.email, r.niu, r.instansi, r.pic_nama, r.lokasi, r.kategori, r.kelompok].filter(Boolean).join(" ").toLowerCase() }));
    }
    return D[jenis];
  }
  function statusKontak(r, setB) {
    if (!r.email) return "tanpa_email";
    if (!emailOk(r.email)) return "email_bermasalah";
    if (setB.has(r.email)) return "berhenti";
    if (!r.aktif) return "nonaktif";
    return "aktif";
  }
  const ST_KONTAK = {
    aktif: ["Aktif", "ok"], berhenti: ["Berhenti berlangganan", "bad"], nonaktif: ["Tidak aktif", "dim"],
    email_bermasalah: ["Email bermasalah", "warn"], tanpa_email: ["Tanpa email", "dim"],
  };
  const stKontakBadge = (st) => h("span", { class: "badge " + ST_KONTAK[st][1], text: ST_KONTAK[st][0] });
  async function newsletterList(paksa) {
    if (!D.nl || paksa) D.nl = await q(S().rpc("daftar_newsletter"));
    return D.nl;
  }
  async function statusGas() {
    try { D.gas = await q(S().rpc("status_gas")); } catch (_) { D.gas = null; }
    return D.gas;
  }
  /** Bangunkan GAS pengirim agar antrean segera diproses (tanpa menunggu pemicu 10 menit). */
  async function pingGas(url) {
    const u = url || (D.set && D.set.gas_url);
    if (!u) return false;
    try {
      await fetch(u, { method: "POST", mode: "no-cors", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ aksi: "proses" }) });
      return true;
    } catch (_) { return false; }
  }
  const relatif = (iso) => {
    if (!iso) return "belum pernah";
    const m = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
    if (m < 1) return "baru saja";
    if (m < 60) return `${m} menit lalu`;
    if (m < 60 * 24) return `${Math.round(m / 60)} jam lalu`;
    return `${Math.round(m / 1440)} hari lalu`;
  };
  const waktuIndo = (v) => (v ? new Date(v).toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—");
  const lokasiOpsi = (rows) => [...new Set(rows.map((r) => r.lokasi).filter(Boolean))].sort((a, b) => a.localeCompare(b, "id"));

  /* ================================================================ tampilan umum (SIGMA) */
  const STATUS_BC = {
    antre: ["Dalam antrean", "warn"], dikirim: ["Sedang dikirim", "warn"], selesai: ["Selesai", "ok"],
    dibatalkan: ["Dibatalkan", "dim"], arsip: ["Log lama", "dim"],
  };
  const statusBcBadge = (st) => h("span", { class: "badge " + ((STATUS_BC[st] || [])[1] || ""), text: (STATUS_BC[st] || [st])[0] });
  const MODE = { personal: "Personal (1 email per penerima)", bcc: "BCC massal", milis: "Milis (Google Group)" };
  const MODE_PENDEK = { personal: "Personal", bcc: "BCC", milis: "Milis" };
  const TEMPLATE = { pengumuman: "Pengumuman", informasi: "Informasi (2 kolom)", survei: "Survei/Angket", undangan: "Undangan acara",
    profil: "Profil", promosi: "Promosi", lama: "Draf lama (HTML)" };
  function hero(judul, teks, aksi, meta) {
    return h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("div", { class: "eyebrow", text: "SIGMA · MyDTGD" }), h("h1", { text: judul }), h("p", { text: teks }),
      aksi && aksi.length ? h("div", { class: "actions" }, aksi) : null,
      meta && meta.length ? h("div", { class: "hero-meta" }, meta) : null);
  }
  function stat(label, nilai, sub, warna, onClick) {
    return h(onClick ? "button" : "div", { class: "stat", type: onClick ? "button" : null, style: { "--accent": warna || "var(--blue-500)" }, on: onClick ? { click: onClick } : null },
      h("span", { text: label }), h("b", { text: nilai }), sub ? h("small", { text: sub }) : null);
  }

  /* ----------------------------------------------------------- navigasi & pengguna */
  function renderNav(aktif) {
    const items = [["#/", "Beranda", "beranda"], ["#/data/alumni", "Database", "data"], ["#/newsletter", "Newsletter", "newsletter"],
      ["#/kirim", "Kirim Broadcast", "kirim"], ["#/riwayat", "Riwayat", "riwayat"]];
    if (adm()) items.push(["#/kelola", "Kelola", "kelola", "Admin"]);
    $("#mainNav").replaceChildren(...items.map(([u, t, k, pill]) => h("a", { href: u, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null },
      t, pill ? h("span", { class: "pill", text: pill }) : null)));
  }
  function renderUser(user) {
    const meta = user.user_metadata || {};
    const nama = me.nama || meta.full_name || user.email;
    $("#userName").textContent = nama.split(" ")[0];
    $("#userFull").textContent = me.nama_gelar || nama;
    $("#userEmail").textContent = me.email;
    const av = $("#userAvatar");
    const url = meta.avatar_url || meta.picture;
    if (url && /^https:\/\//.test(url)) av.style.backgroundImage = `url("${url.replace(/"/g, "")}")`;
    else av.textContent = inisial(nama);
    const chips = [];
    if (me.superadmin) chips.push(["Superadmin", "gold"]);
    else if (me.admin) chips.push(["Admin SIGMA", "gold"]);
    else chips.push(["Pengirim broadcast", ""]);
    if (me.dosen) chips.push(["Dosen", ""]);
    if (me.tendik) chips.push(["Tendik", ""]);
    if (me.thl) chips.push(["THL", ""]);
    $("#userRoles").replaceChildren(...chips.map(([t, c]) => h("span", { class: "badge " + c, text: t })));
    const trig = $("#userTrigger"), dd = $("#userDropdown");
    trig.onclick = (e) => { e.stopPropagation(); dd.hidden = !dd.hidden; trig.setAttribute("aria-expanded", String(!dd.hidden)); };
    document.addEventListener("click", (e) => { if (!dd.hidden && !dd.contains(e.target)) { dd.hidden = true; trig.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").onclick = async () => {
      try { sessionStorage.removeItem("mydtgd.portal.session"); sessionStorage.removeItem("user"); } catch (_) { /* abaikan */ }
      await MyDTGD.keluar();
      location.replace(MyDTGD.PORTAL);
    };
  }
  function terapkanMode() {
    $("#btnLihatPengguna").hidden = !(me && me.admin) || mode === "pengguna";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    $("#modeBannerTeks").replaceChildren(h("span", null, h("strong", { text: "Mode pratinjau: tampilan pengirim (THL). " }),
      "Tombol tambah/ubah/hapus/impor data, unduh CSV, dan menu Kelola disembunyikan. Hak akses akun Anda tidak berubah."));
  }
  function gantiMode(m) {
    mode = m && me.admin ? m : null;
    try { mode ? sessionStorage.setItem("sigma.tampilan", mode) : sessionStorage.removeItem("sigma.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? "Pratinjau tampilan pengirim (THL) aktif." : "Kembali ke tampilan admin.");
    if (location.hash !== "#/") location.hash = "#/"; else route();
  }

  /* ================================================================ PETA CHOROPLETH (SVG, tanpa pustaka & tanpa ubin peta) */
  // Batas 33 provinsi: Natural Earth 1:10m (domain publik), disederhanakan → assets/provinsi-indonesia.geojson (±70 KB).
  // Provinsi pemekaran yang belum ada di batas tersebut digabung ke induknya (rincian tampil di tooltip).
  const INDUK_PETA = { "Kalimantan Utara": "Kalimantan Timur", "Papua Tengah": "Papua", "Papua Pegunungan": "Papua",
    "Papua Selatan": "Papua", "Papua Barat Daya": "Papua Barat" };
  const RAMP = ["#cde2fb", "#86b6ef", "#3987e5", "#1c5cab", "#0d366b"];   // satu hue (biru), terang → gelap
  let geoJanji = null;
  function muatGeo() {
    if (!geoJanji) geoJanji = fetch("assets/provinsi-indonesia.geojson", { cache: "force-cache" })
      .then((r) => { if (!r.ok) throw new Error("Batas provinsi tidak termuat."); return r.json(); })
      .catch((e) => { geoJanji = null; throw e; });
    return geoJanji;
  }
  /** Batas kelas: 5 kelas bilangan bulat dari 1..maks (kelas ganda dibuang bila maks kecil). */
  function kelasPeta(maks) {
    const b = [];
    for (let k = 1; k <= 5; k++) b.push(Math.max(1, Math.ceil((maks * k) / 5)));
    const unik = [...new Set(b)];
    return unik.map((atas, i) => ({ dari: i ? unik[i - 1] + 1 : 1, sampai: atas, c: RAMP[Math.round((i * (RAMP.length - 1)) / Math.max(1, unik.length - 1))] }));
  }
  function petaSebaran(el, lok) {
    const data = {};          // nama poligon → {n, rinci:[[nama, n]]}
    lok.filter((x) => x.provinsi).forEach((x) => {
      const k = INDUK_PETA[x.lokasi] || x.lokasi;
      const d = data[k] || (data[k] = { n: 0, rinci: [] });
      d.n += x.jumlah; d.rinci.push([x.lokasi, x.jumlah]);
    });
    const totProv = Object.values(data).reduce((a, d) => a + d.n, 0);
    const maks = Math.max(1, ...Object.values(data).map((d) => d.n));
    const kelas = kelasPeta(maks);
    const warna = (n) => (!n ? "#eef1f5" : (kelas.find((k) => n <= k.sampai) || kelas[kelas.length - 1]).c);
    muatGeo().then((geo) => {
      if (!el.isConnected) return;
      const B = [94.8, 141.2, -11.2, 6.2], W = 1000, K = W / (B[1] - B[0]), H = Math.round((B[3] - B[2]) * K);
      const xy = (c) => `${((c[0] - B[0]) * K).toFixed(1)},${((B[3] - c[1]) * K).toFixed(1)}`;
      const jalur = (g) => (g.type === "Polygon" ? [g.coordinates] : g.coordinates)
        .map((poly) => poly.map((ring) => "M" + ring.map(xy).join("L") + "Z").join("")).join("");
      const svgEl = s("svg", { class: "choro interaktif", viewBox: `0 0 ${W} ${H}`, role: "img",
        "aria-label": "Peta choropleth jumlah alumni per provinsi" });
      geo.features.forEach((f) => {
        const nm = f.properties.nama, d = data[nm], n = d ? d.n : 0;
        const pth = s("path", { d: jalur(f.geometry), fill: warna(n), class: "prov" + (n ? "" : " kosong") });
        pasangTip(pth, () => isiTip(nm, [
          { l: "Alumni", v: angka(n), c: warna(n), tebal: true },
          ...(d && d.rinci.length > 1 || (d && d.rinci[0][0] !== nm) ? d.rinci.map(([a, b]) => ({ l: a, v: angka(b) })) : []),
        ], n ? `${persen(n, totProv)} dari alumni berlokasi di Indonesia` : "Belum ada alumni tercatat"),
        () => { svgEl.classList.add("fokus"); pth.classList.add("on"); pth.parentNode.append(pth); },
        () => { svgEl.classList.remove("fokus"); pth.classList.remove("on"); });
        svgEl.append(pth);
      });
      ganti(el, svgEl,
        h("div", { class: "choro-legend" }, h("span", { class: "muted small", text: "Jumlah alumni:" }),
          h("span", { class: "lg" }, h("i", { style: { background: "#eef1f5" } }), "0"),
          kelas.map((k) => h("span", { class: "lg" }, h("i", { style: { background: k.c } }), k.dari === k.sampai ? String(k.dari) : `${k.dari}–${k.sampai}`))),
        h("p", { class: "muted small", style: { "margin-top": "6px" },
          text: "Batas 33 provinsi (Natural Earth); Kalimantan Utara digabung ke Kalimantan Timur dan provinsi pemekaran Papua ke induknya — rinciannya muncul saat kursor diarahkan." }));
    }).catch(() => {
      if (!el.isConnected) return;
      el.classList.add("peta-gagal");
      ganti(el, h("p", { class: "muted small", text: "Peta tidak dapat dimuat. Rincian per provinsi tetap tersedia di samping." }));
    });
  }

  /* ================================================================ BERANDA */
  async function beranda() {
    renderNav("beranda");
    memuat("Memuat ringkasan…");
    const [st, rw] = await Promise.all([q(S().rpc("statistik")), q(S().rpc("riwayat", { p_halaman: 1, p_ukuran: 6 })).catch(() => null)]);
    const a = st.alumni, g = st.gas || {};
    const gasHidup = g.kontak_at && Date.now() - new Date(g.kontak_at).getTime() < 3 * 3600 * 1000;
    const meta = [
      h("span", { class: "badge " + (gasHidup ? "gold" : ""), text: gasHidup ? `Pengirim aktif · kontak ${relatif(g.kontak_at)}` : (g.token_ada ? `Pengirim belum melapor (${relatif(g.kontak_at)})` : "Pengirim GAS belum dihubungkan") }),
      g.kuota_sisa !== null && g.kuota_sisa !== undefined ? h("span", { class: "badge", text: `Sisa kuota email hari ini: ${angka(g.kuota_sisa)}` }) : null,
      st.antre ? h("span", { class: "badge gold", text: `${angka(st.antre)} email dalam antrean` }) : null,
    ].filter(Boolean);
    const persenLok = a.total ? Math.round(((a.total - a.tanpa_lokasi) / a.total) * 1000) / 10 : 0;
    const peta = h("div", { class: "peta" }, h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
    const lokAda = st.per_lokasi || [];
    const warnaDekade = "var(--blue-500)";
    tampil(
      hero(`Selamat datang, ${(me.nama || "").split(" ")[0] || "Rekan"}`, "Sistem Informasi Geodesi Manajemen Broadcast & Angket — kelola database alumni, mitra, dan pengguna lulusan, susun newsletter, lalu kirim broadcast/survei terjadwal dari akun resmi departemen.",
        [h("a", { class: "btn btn-gold", href: "#/newsletter/baru" }, svg(IKON.tambah, 16), "Buat newsletter"),
         h("a", { class: "btn btn-outline", href: "#/kirim" }, svg(IKON.kirim, 16), "Kirim broadcast")], meta),
      h("div", { class: "stats" },
        stat("Alumni terdata", angka(a.total), `angkatan ${a.angkatan_min || "—"}–${a.angkatan_maks || "—"}`, "var(--blue-500)", () => { location.hash = "#/data/alumni"; }),
        stat("Alumni bisa dikirimi", angka(a.bisa_dikirim), `${persen(a.bisa_dikirim, a.total)} dari alumni`, "var(--green-600)", () => { location.hash = "#/data/alumni?st=aktif"; }),
        stat("Non-alumni (mitra)", angka(st.mitra.total), `${angka(st.mitra.bisa_dikirim)} bisa dikirimi`, "#7c3aed", () => { location.hash = "#/data/mitra"; }),
        stat("Pengguna lulusan", angka(st.pengguna.total), `${angka(st.pengguna.bisa_dikirim)} bisa dikirimi`, "#0e7490", () => { location.hash = "#/data/pengguna"; }),
        stat("Broadcast bulan ini", angka(st.broadcast.bulan_ini), `${angka(st.broadcast.total)} sepanjang waktu`, "var(--gold-500)", () => { location.hash = "#/riwayat"; }),
        stat("Berhenti berlangganan", angka(st.berhenti), "tidak akan dikirimi lagi", "var(--red-600)", () => { location.hash = "#/data/berhenti"; })),
      sectionHead("Sebaran alumni"),
      h("div", { class: "chart-grid" },
        h("div", { class: "card" }, h("h2", null, "Peta domisili ", h("span", { class: "muted", text: `· lokasi terisi ${angka(a.total - a.tanpa_lokasi)} dari ${angka(a.total)} alumni (${String(persenLok).replace(".", ",")}%)` })),
          peta,
          a.tanpa_lokasi > a.total * 0.5 ? h("div", { class: "notice warn", style: { "margin-top": "12px" } },
            h("strong", { text: "Sebagian besar alumni belum punya data lokasi. " }),
            "Peta akan lebih bermakna setelah kolom Lokasi diisi (impor CSV atau survei pemutakhiran data alumni).") : null),
        h("div", { class: "card" }, h("h2", { text: "Provinsi / lokasi terbanyak" }),
          lokAda.length ? barList(lokAda.slice(0, 12).map((x) => ({ l: x.lokasi, sub: x.provinsi ? null : "di luar daftar provinsi", parts: [{ v: x.jumlah, c: "#1c5cab" }] })))
            : h("p", { class: "muted", text: "Belum ada alumni dengan lokasi." }))),
      h("div", { class: "grid dua-kolom", style: { "margin-top": "16px" } },
        h("div", { class: "card" }, h("h2", { text: "Alumni per dekade angkatan (tahun masuk)" }),
          (st.per_dekade || []).length ? kolom(st.per_dekade.map((x) => ({ k: x.dekade, l: `${x.dekade}-an`, judul: `Angkatan ${x.dekade}–${x.dekade + 9}` })),
            [{ k: "n", l: "Alumni", c: warnaDekade }], (k) => (st.per_dekade.find((x) => x.dekade === k) || {}).masuk || 0, { label: "Alumni per dekade angkatan" })
            : h("p", { class: "muted", text: "Belum ada data angkatan." })),
        h("div", { class: "card" }, h("h2", { text: "Kualitas data alumni" }),
          donut([
            { l: "Bisa dikirimi", v: a.bisa_dikirim, c: "var(--green-600)" },
            { l: "Berhenti berlangganan", v: a.berhenti, c: "var(--red-600)" },
            { l: "Tidak aktif", v: Math.max(0, a.total - a.aktif - a.berhenti), c: "#94a3b8" },
            { l: "Email bermasalah", v: a.email_bermasalah, c: "var(--amber-600)" },
            { l: "Tanpa email", v: a.tanpa_email, c: "#cbd5e1" },
          ], angka(a.total), "alumni"),
          a.email_bermasalah ? h("p", { class: "small", style: { "margin-top": "10px" } },
            h("a", { href: "#/data/alumni?st=email_bermasalah", text: `Perbaiki ${angka(a.email_bermasalah)} email bermasalah →` }),
            h("span", { class: "muted", text: " (mis. “gmail,com”, tanpa .com) — di sistem lama satu email salah menggagalkan 50 penerima sekaligus." })) : null)),
      sectionHead("Broadcast terbaru", h("a", { class: "btn btn-outline btn-sm", href: "#/riwayat", text: "Semua riwayat" })),
      rw && rw.baris.length ? h("div", { class: "card kartu-tabel" }, h("div", { class: "table-wrap" }, tabelRiwayat(rw.baris, true)))
        : h("div", { class: "empty" }, h("p", { class: "muted", text: "Belum ada broadcast." })));
    petaSebaran(peta, lokAda);
  }

  /* ================================================================ DATABASE */
  const UI_DATA = {};   // state per jenis (filter, halaman)
  function stData(jenis) {
    if (!UI_DATA[jenis]) UI_DATA[jenis] = { cari: "", st: "", lok: "", ang1: "", ang2: "", lus1: "", lus2: "", kat: "", lin: "", urut: "nama", page: 1, size: 20 };
    return UI_DATA[jenis];
  }
  const JUDUL_DATA = { alumni: "Alumni", mitra: "Non-alumni (mitra)", pengguna: "Pengguna lulusan", berhenti: "Berhenti berlangganan" };
  // Kategori non-alumni. Kategori lain yang sudah ada di data tetap ikut menjadi pilihan.
  // "Kolega Luar Negeri" dipisah saat mengirim: punya kelompok penerima sendiri dan tidak ikut kelompok Non-alumni.
  const KOLEGA = "Kolega Luar Negeri";
  const KATEGORI_MITRA = [KOLEGA, "Lainnya", "Mahasiswa", "Sekolah", "Siswa", "Umum"];
  const kategoriOpsi = (rows) => [...new Set([...KATEGORI_MITRA, ...rows.map((r) => r.kategori).filter(Boolean)])].sort((a, b) => a.localeCompare(b, "id"));
  /** Samakan penulisan dengan kategori yang sudah ada ("kolega luar  negeri" → "Kolega Luar Negeri") agar tidak pecah jadi dua. */
  const kategoriBaku = (v, rows) => {
    const x = String(v || "").replace(/\s+/g, " ").trim();
    return kategoriOpsi(rows).find((k) => k.toLowerCase() === x.toLowerCase()) || x;
  };
  async function halamanData(jenis, param) {
    renderNav("data");
    if (!["alumni", "mitra", "pengguna", "berhenti"].includes(jenis)) { location.hash = "#/data/alumni"; return; }
    memuat("Memuat database…");
    const tabNav = tabs([["#/data/alumni", "Alumni", "alumni"], ["#/data/mitra", "Non-alumni (mitra)", "mitra"],
      ["#/data/pengguna", "Pengguna lulusan", "pengguna"], ["#/data/berhenti", "Berhenti berlangganan", "berhenti"]], jenis);
    if (jenis === "berhenti") return halamanBerhenti(tabNav);
    const rows = await kontak(jenis);
    const st = stData(jenis);
    if (param.get("st")) { st.st = param.get("st"); st.page = 1; }
    const lokasi = lokasiOpsi(rows);
    const host = h("div");
    const desk = {
      alumni: "Alumni S1 Teknik Geodesi UGM (NIU, angkatan = tahun masuk, tahun lulus, email, lokasi domisili).",
      mitra: "Sekolah, siswa, perguruan tinggi, instansi, swasta, lembaga beasiswa, dan kolega luar negeri — dibedakan lewat kolom Kategori.",
      pengguna: "Pengguna lulusan (atasan/instansi tempat alumni bekerja) — sasaran survei pengguna lulusan.",
    }[jenis];
    const aksi = [];
    if (adm()) {
      aksi.push(h("button", { class: "btn btn-outline", type: "button", on: { click: () => dialogImpor(jenis) } }, svg(IKON.unggah, 16), "Impor CSV"));
      aksi.push(h("button", { class: "btn btn-primary", type: "button", on: { click: () => formKontak(jenis, null) } }, svg(IKON.tambah, 16), "Tambah"));
    }
    const render = () => {
      const cari = st.cari.trim().toLowerCase();
      let f = rows.filter((r) => (!cari || r._cari.includes(cari))
        && (!st.st || (st.st === "aktif" ? r._st === "aktif" : r._st === st.st))
        && (!st.lok || (st.lok === "__kosong" ? !r.lokasi : r.lokasi === st.lok))
        && (!st.ang1 || (r.angkatan && r.angkatan >= Number(st.ang1))) && (!st.ang2 || (r.angkatan && r.angkatan <= Number(st.ang2)))
        && (!st.lus1 || (r.tahun_lulus && r.tahun_lulus >= Number(st.lus1))) && (!st.lus2 || (r.tahun_lulus && r.tahun_lulus <= Number(st.lus2)))
        && (!st.kat || (jenis === "pengguna" ? (st.kat === "__kosong" ? !r.kelompok : r.kelompok === st.kat) : r.kategori === st.kat)) && (!st.lin || r.lingkup === st.lin));
      const ur = st.urut;
      f = f.slice().sort((x, y) => {
        if (ur === "angkatan") return (x.angkatan || 9999) - (y.angkatan || 9999) || String(x.nama).localeCompare(String(y.nama), "id");
        if (ur === "angkatan_desc") return (y.angkatan || 0) - (x.angkatan || 0) || String(x.nama).localeCompare(String(y.nama), "id");
        if (ur === "niu") return (Number(x.niu) || 0) - (Number(y.niu) || 0);
        if (ur === "baru") return String(y.updated_at).localeCompare(String(x.updated_at));
        return String(x.nama).localeCompare(String(y.nama), "id");
      });
      const hitung = {};
      rows.forEach((r) => { hitung[r._st] = (hitung[r._st] || 0) + 1; });
      const kolomDef = {
        alumni: [["NIU", (r) => r.niu || "—", "nowrap"], ["Nama", (r) => h("b", { text: r.nama })], ["Angkatan", (r) => r.angkatan || "—", "num"],
          ["Lulus", (r) => r.tahun_lulus || "—", "num"], ["Email", (r) => r.email || "—", "email"], ["Lokasi", (r) => r.lokasi || "—"]],
        mitra: [["Kategori", (r) => h("span", { class: "badge " + (r.kategori === KOLEGA ? "" : "dim"), text: r.kategori })], ["Nama", (r) => h("div", null, h("b", { text: r.nama }),
          r.pic_nama ? h("div", { class: "muted small", text: `${r.pic_nama}${r.pic_jabatan ? " · " + r.pic_jabatan : ""}` }) : null)],
          ["Email", (r) => r.email || "—", "email"], ["Lingkup", (r) => r.lingkup, "nowrap"], ["Lokasi", (r) => r.lokasi || "—"], ["Program", (r) => r.program || "—"]],
        pengguna: [["Nama", (r) => h("b", { text: r.nama })], ["Angkatan", (r) => r.angkatan || "—", "num"], ["Email", (r) => r.email || "—", "email"],
          ["Instansi", (r) => r.instansi || "—"], ["Kelompok survei", (r) => (r.kelompok ? h("span", { class: "badge dim", text: r.kelompok }) : "—")], ["Lokasi", (r) => r.lokasi || "—"]],
      }[jenis];
      const tbl = h("table", { class: "data" },
        h("thead", null, h("tr", null, kolomDef.map(([t, , c]) => h("th", { class: c === "num" ? "num" : null, text: t })), h("th", { text: "Status" }))),
        h("tbody", null, potong(f, st).map((r) => h("tr", { class: "click", tabindex: "0", on: { click: () => formKontak(jenis, r), keydown: (e) => { if (e.key === "Enter") formKontak(jenis, r); } } },
          kolomDef.map(([, fn, c]) => h("td", { class: c || null }, fn(r))), h("td", null, stKontakBadge(r._st))))));
      const filterLokasi = fSel("Lokasi", [["", "Semua lokasi"], ["__kosong", "(belum diisi)"], ...lokasi.map((l) => [l, l])], st.lok, (v) => { st.lok = v; st.page = 1; render(); });
      const inpTahun = (label, k1, k2) => h("div", { class: "field" }, h("label", { text: label }), h("div", { class: "rentang" },
        h("input", { class: "input", type: "number", min: 1940, max: 2100, placeholder: "dari", value: st[k1], "aria-label": label + " dari",
          on: { change: (e) => { st[k1] = e.target.value; st.page = 1; render(); } } }),
        h("span", { text: "–" }),
        h("input", { class: "input", type: "number", min: 1940, max: 2100, placeholder: "sampai", value: st[k2], "aria-label": label + " sampai",
          on: { change: (e) => { st[k2] = e.target.value; st.page = 1; render(); } } })));
      const inpCari = h("input", { class: "input", type: "search", placeholder: "Cari nama, email, NIU, instansi…", value: st.cari, "aria-label": "Cari",
        on: { input: debounce((e) => { st.cari = e.target.value; st.page = 1; render(); setTimeout(() => { const i = host.querySelector("input[type=search]"); if (i) { i.focus(); i.setSelectionRange(i.value.length, i.value.length); } }); }, 250) } });
      ganti(host, 
        h("div", { class: "tagbar" }, h("span", { class: "label", text: "Status:" }),
          [["", "Semua", rows.length], ["aktif", "Bisa dikirimi", hitung.aktif], ["berhenti", "Berhenti", hitung.berhenti], ["nonaktif", "Tidak aktif", hitung.nonaktif],
            ["email_bermasalah", "Email bermasalah", hitung.email_bermasalah], ["tanpa_email", "Tanpa email", hitung.tanpa_email]]
            .filter(([k, , n]) => !k || n).map(([k, t, n]) => h("button", { type: "button", class: "chip" + (st.st === k ? " active" : ""),
              on: { click: () => { st.st = k; st.page = 1; render(); } } }, `${t} · ${angka(n || 0)}`))),
        h("div", { class: "card toolbar-card" }, h("div", { class: "toolbar" },
          h("div", { class: "field grow" }, h("label", { text: "Cari" }), inpCari),
          jenis === "alumni" ? inpTahun("Angkatan", "ang1", "ang2") : null,
          jenis === "alumni" ? inpTahun("Tahun lulus", "lus1", "lus2") : null,
          jenis === "pengguna" ? inpTahun("Angkatan", "ang1", "ang2") : null,
          jenis === "pengguna" ? fSel("Kelompok survei", [["", "Semua"], ["__kosong", "(tanpa kelompok)"], ...[...new Set(rows.map((r) => r.kelompok).filter(Boolean))].sort().map((k) => [k, k])],
            st.kat, (v) => { st.kat = v; st.page = 1; render(); }) : null,
          jenis === "mitra" ? fSel("Kategori", [["", "Semua kategori"], ...kategoriOpsi(rows).map((k) => [k, `${k} (${angka(rows.filter((r) => r.kategori === k).length)})`])], st.kat, (v) => { st.kat = v; st.page = 1; render(); }) : null,
          jenis === "mitra" ? fSel("Lingkup", [["", "Semua"], ["Dalam Negeri", "Dalam Negeri"], ["Luar Negeri", "Luar Negeri"]], st.lin, (v) => { st.lin = v; st.page = 1; render(); }) : null,
          filterLokasi,
          fSel("Urutkan", [["nama", "Nama A–Z"], ...(jenis !== "mitra" ? [["angkatan", "Angkatan terlama"], ["angkatan_desc", "Angkatan terbaru"]] : []),
            ...(jenis === "alumni" ? [["niu", "NIU"]] : []), ["baru", "Terakhir diubah"]], st.urut, (v) => { st.urut = v; render(); }),
          h("div", { class: "actions aksi" }, h("button", { class: "btn btn-ghost", type: "button", text: "Reset",
            on: { click: () => { Object.assign(st, { cari: "", st: "", lok: "", ang1: "", ang2: "", lus1: "", lus2: "", kat: "", lin: "", urut: "nama", page: 1 }); render(); } } }),
          adm() ? h("button", { class: "btn btn-outline", type: "button",
            on: { click: () => unduhKontak(jenis, f) } }, svg(IKON.unduh, 16), `CSV (${angka(f.length)})`) : null))),
        h("div", { class: "card kartu-tabel" }, f.length ? h("div", { class: "table-wrap" }, tbl) : h("div", { class: "empty" }, h("p", { class: "muted", text: "Tidak ada data yang cocok dengan filter." })),
          pager(f.length, st, render, [20, 50, 100, 200])));
    };
    tampil(pageHead("Database penerima", JUDUL_DATA[jenis], desk, ...aksi), tabNav,
      !adm() ? h("div", { class: "notice info", style: { "margin-bottom": "14px" }, text: "Anda dapat melihat data penerima. Penambahan, perubahan, penghapusan, dan impor data dilakukan admin SIGMA." }) : null,
      host);
    render();
  }
  function unduhKontak(jenis, rows) {
    const kol = {
      alumni: [["NIU", "niu"], ["Nama", "nama"], ["Tahun Masuk", "angkatan"], ["Tahun Lulus", "tahun_lulus"], ["Email", "email"], ["Lokasi", "lokasi"], ["Instansi", "instansi"]],
      mitra: [["Kategori", "kategori"], ["Nama", "nama"], ["Email", "email"], ["Lingkup Wilayah", "lingkup"], ["Lokasi Spesifik", "lokasi"], ["Rekomendasi Program", "program"], ["Nama PIC", "pic_nama"], ["Jabatan PIC", "pic_jabatan"]],
      pengguna: [["Nama", "nama"], ["Angkatan", "angkatan"], ["Email", "email"], ["Instansi", "instansi"], ["Kelompok", "kelompok"], ["Lokasi", "lokasi"]],
    }[jenis];
    unduhCsv(`SIGMA_${jenis}_${hariIni()}.csv`, [[...kol.map((k) => k[0]), "Status", "Catatan"].map(csvEsc).join(","),
      ...rows.map((r) => [...kol.map((k) => r[k[1]]), ST_KONTAK[r._st][0], r.catatan].map(csvEsc).join(","))]);
  }

  /** Formulir tambah/ubah (admin) atau rincian hanya-baca (pengirim). */
  function formKontak(jenis, r) {
    const bisa = adm();
    const v = { ...(r || { aktif: true, lingkup: "Dalam Negeri" }) };
    if (!r && jenis === "mitra") {                    // baris baru mengikuti kategori yang sedang difilter
      v.kategori = stData("mitra").kat || "Lainnya";
      if (v.kategori === KOLEGA) v.lingkup = "Luar Negeri";
    }
    const fld = (label, k, attr = {}, cls = "") => h("div", { class: "field " + cls }, h("label", { text: label }),
      h(attr.textarea ? "textarea" : "input", { class: "input", value: v[k] === null || v[k] === undefined ? "" : String(v[k]), readonly: !bisa, rows: attr.textarea ? 2 : null,
        type: attr.type || "text", list: attr.list || null, placeholder: attr.ph || null, on: { input: (e) => { v[k] = e.target.value; } } }));
    const dlProv = h("datalist", { id: "dlProv" }, D.prov.map((p) => h("option", { value: p.nama })));
    const selLingkup = h("select", { class: "input", disabled: !bisa, on: { change: (e) => { v.lingkup = e.target.value; } } },
      ["Dalam Negeri", "Luar Negeri"].map((x) => h("option", { value: x, selected: v.lingkup === x, text: x })));
    const inpKategori = h("input", { class: "input", hidden: true, maxlength: 80, placeholder: "Nama kategori baru", "aria-label": "Nama kategori baru", on: { input: (e) => { v.kategori = e.target.value; } } });
    const selKategori = h("select", { class: "input", disabled: !bisa, on: { change: (e) => {
      const baru = e.target.value === "__baru";
      inpKategori.hidden = !baru;
      v.kategori = baru ? inpKategori.value : e.target.value;
      if (baru) inpKategori.focus();
      if (v.kategori === KOLEGA) { v.lingkup = "Luar Negeri"; selLingkup.value = v.lingkup; }
    } } }, kategoriOpsi([...(D.mitra || []), v]).map((k) => h("option", { value: k, selected: k === v.kategori, text: k })), bisa ? h("option", { value: "__baru", text: "+ Kategori baru…" }) : null);
    const isian = {
      alumni: [fld("NIU", "niu", { ph: "mis. 12345" }), fld("Nama lengkap", "nama", {}, "span-all"), fld("Angkatan (tahun masuk)", "angkatan", { type: "number" }),
        fld("Tahun lulus", "tahun_lulus", { type: "number" }), fld("Email", "email", { type: "email" }, "span-all"), fld("Lokasi / provinsi domisili", "lokasi", { list: "dlProv" }),
        fld("Instansi", "instansi")],
      mitra: [fld("Nama (orang atau instansi)", "nama", {}, "span-all"), h("div", { class: "field" }, h("label", { text: "Kategori" }), selKategori, inpKategori), fld("Email", "email", { type: "email" }),
        h("div", { class: "field" }, h("label", { text: "Lingkup" }), selLingkup),
        fld("Lokasi spesifik / institusi", "lokasi", { list: "dlProv" }), fld("Rekomendasi program", "program", { ph: "S1 / S2 / IUP …" }),
        fld("Nama PIC/kontak", "pic_nama"), fld("Jabatan PIC", "pic_jabatan")],
      pengguna: [fld("Nama", "nama", {}, "span-all"), fld("Angkatan", "angkatan", { type: "number" }), fld("Email", "email", { type: "email" }),
        fld("Instansi", "instansi", {}, "span-all"), fld("Lokasi", "lokasi", { list: "dlProv" }),
        fld("Kelompok survei", "kelompok", { list: "dlKel", ph: "mis. S1 - Tracer Study" })],
    }[jenis];
    const dlKel = h("datalist", { id: "dlKel" }, [...new Set((D.pengguna || []).map((m) => m.kelompok).filter(Boolean))].map((k) => h("option", { value: k })));
    const cekAktif = h("label", { class: "switch-line" }, h("input", { type: "checkbox", checked: v.aktif !== false, disabled: !bisa, on: { change: (e) => { v.aktif = e.target.checked; } } }),
      h("span", { text: "Aktif — boleh dikirimi broadcast" }));
    const berhenti = r && r.email && D.berhenti && D.berhenti.set.has(r.email);
    const isi = h("div", null,
      r ? h("div", { class: "split", style: { "margin-bottom": "12px" } }, stKontakBadge(r._st), h("span", { class: "muted small", text: `Diubah ${waktuIndo(r.updated_at)}` })) : null,
      r && r._st === "email_bermasalah" ? h("div", { class: "notice warn", style: { "margin-bottom": "12px" }, text: "Format email tidak valid sehingga tidak akan dikirimi. Periksa salah ketik seperti koma, spasi, atau domain tanpa .com." }) : null,
      berhenti ? h("div", { class: "notice bad", style: { "margin-bottom": "12px" }, text: "Email ini berhenti berlangganan — tidak akan dikirimi broadcast mode personal/BCC dari daftar mana pun." }) : null,
      h("div", { class: "form-grid" }, isian, h("div", { class: "field span-all" }, cekAktif), fld("Catatan", "catatan", { textarea: true }, "span-all")), dlProv, dlKel);
    if (!bisa) {
      bukaBesar(r ? r.nama : "Data", JUDUL_DATA[jenis], isi, null);
      return;
    }
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan");
    const kaki = [
      r ? h("button", { class: "btn btn-ghost danger-text", type: "button", on: { click: async () => {
        if (!(await dialog({ title: "Hapus data ini?", body: `${r.nama}${r.email ? " · " + r.email : ""} akan dihapus permanen dari database ${JUDUL_DATA[jenis].toLowerCase()}.`, ok: "Hapus", danger: true }))) return;
        try { await q(S().rpc("hapus_kontak", { p_jenis: jenis, p_id: r.id })); toast("Data dihapus.", "ok"); D[jenis] = null; ctl.tutup(true); route(); }
        catch (e) { toast(pesanError(e), "bad"); }
      } } }, svg(IKON.hapus, 16), "Hapus") : null,
      r && r.email && emailOk(r.email) ? h("button", { class: "btn btn-ghost", type: "button", text: berhenti ? "Aktifkan langganan lagi" : "Tandai berhenti berlangganan",
        on: { click: async () => {
          try {
            await q(S().rpc("atur_berhenti", { p_email: r.email, p_berhenti: !berhenti, p_alasan: berhenti ? null : "Ditandai admin" }));
            toast(berhenti ? "Email kembali berlangganan. Aktifkan baris bila perlu." : "Email ditandai berhenti berlangganan.", "ok");
            D.berhenti = null; D.alumni = null; D.mitra = null; D.pengguna = null; ctl.tutup(true); route();
          } catch (e) { toast(pesanError(e), "bad"); }
        } } }) : null,
      h("span", { style: { flex: 1 } }),
      h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btnSimpan].filter(Boolean);
    const ctl = bukaBesar(r ? `Ubah: ${r.nama}` : `Tambah ${JUDUL_DATA[jenis].toLowerCase()}`, JUDUL_DATA[jenis], isi, kaki);
    btnSimpan.onclick = () => sibuk(btnSimpan, async () => {
      const em = String(v.email || "").trim().toLowerCase().replace(/\s+/g, "");
      if (em && !emailOk(em)) { toast(`Format email "${em}" tidak valid.`, "bad"); return; }
      if (jenis === "mitra") v.kategori = kategoriBaku(v.kategori, D.mitra || []);
      try {
        await q(S().rpc("simpan_kontak", { p_jenis: jenis, p_id: r ? r.id : null, p: { ...v, email: em }, p_versi: r ? r.updated_at : null }));
        toast("Tersimpan.", "ok"); D[jenis] = null; ctl.tutup(true); route();
      } catch (e) { toast(pesanError(e), "bad"); }
    });
  }

  /* ----------------------------------------------------------- impor CSV (admin) */
  function parseCsv(teks) {
    const t = teks.replace(/^﻿/, "");
    const baris1 = t.split(/\r?\n/, 1)[0] || "";
    const sep = (baris1.match(/;/g) || []).length > (baris1.match(/,/g) || []).length ? ";" : (baris1.includes("\t") ? "\t" : ",");
    const rows = []; let row = [], sel = "", kutip = false;
    for (let i = 0; i < t.length; i++) {
      const c = t[i];
      if (kutip) {
        if (c === '"') { if (t[i + 1] === '"') { sel += '"'; i++; } else kutip = false; } else sel += c;
      } else if (c === '"') kutip = true;
      else if (c === sep) { row.push(sel); sel = ""; }
      else if (c === "\n" || c === "\r") { if (c === "\r" && t[i + 1] === "\n") i++; row.push(sel); rows.push(row); row = []; sel = ""; }
      else sel += c;
    }
    if (sel !== "" || row.length) { row.push(sel); rows.push(row); }
    return rows.filter((r) => r.some((x) => String(x).trim() !== ""));
  }
  const ALIAS = {
    niu: ["niu"], nama: ["nama", "nama lengkap", "nama alumni", "nama instansi", "instansi/sekolah"], angkatan: ["angkatan", "tahun masuk", "th masuk"],
    tahun_lulus: ["tahun lulus", "lulus", "th lulus"], email: ["email", "e-mail", "alamat email", "surel"], lokasi: ["lokasi", "lokasi spesifik", "provinsi", "domisili"],
    instansi: ["instansi", "tempat kerja"], kategori: ["kategori"], lingkup: ["lingkup", "lingkup wilayah"], program: ["program", "rekomendasi program"],
    pic_nama: ["nama pic", "nama pic/ kontak", "nama pic/kontak", "pic", "kontak"], pic_jabatan: ["jabatan pic", "jabatan"], catatan: ["catatan"],
    kelompok: ["kelompok", "kelompok survei", "segmen"],
  };
  const KOLOM_IMPOR = { alumni: ["niu", "nama", "angkatan", "tahun_lulus", "email", "lokasi", "instansi"],
    mitra: ["kategori", "nama", "email", "lingkup", "lokasi", "program", "pic_nama", "pic_jabatan"], pengguna: ["nama", "angkatan", "email", "instansi", "lokasi", "kelompok"] };
  /** Teks CSV: UTF-8; berkas Excel "CSV (Comma delimited)" yang bukan UTF-8 dibaca sebagai Windows-1252 agar nama seperti "Jürgen" tidak rusak. */
  async function bacaTeksCsv(f) {
    const isi = await f.arrayBuffer();
    try { return new TextDecoder("utf-8", { fatal: true }).decode(isi); } catch (_) { return new TextDecoder("windows-1252").decode(isi); }
  }
  /** Jumlah baris CSV yang sudah ada di database — aturan cocok sama dengan sigma.impor_kontak. */
  function hitungSudahAda(jenis, data, rows) {
    const nm = (x) => String(x || "").replace(/\s+/g, " ").trim().toLowerCase(), em = (x) => String(x || "").replace(/\s+/g, "").toLowerCase();
    const email = new Set(rows.map((r) => r.email).filter(Boolean)), nama = new Set(rows.map((r) => nm(r.nama)));
    const niu = new Set(rows.filter((r) => r.niu).map((r) => `${r.niu}|${nm(r.nama)}`));
    let ada = 0;
    data.forEach((x) => {
      const e = em(x.email), n = nm(x.nama), k = String(x.niu || "").replace(/\D/g, "");
      if (jenis === "alumni" ? (k && niu.has(`${k}|${n}`)) || (e && email.has(e)) : (e ? email.has(e) : nama.has(n))) { ada++; return; }
      if (e) email.add(e);
      if (k) niu.add(`${k}|${n}`);
      nama.add(n);
    });
    return ada;
  }
  function dialogImpor(jenis) {
    const inp = h("input", { type: "file", accept: ".csv,text/csv", class: "input", "aria-label": "Berkas CSV" });
    const pratinjau = h("div");
    const cekTimpa = h("input", { type: "checkbox", on: { change: () => tampilkan() } });
    const rowsAda = D[jenis] || [];
    // Non-alumni: seluruh baris CSV bisa dimasukkan ke satu kategori, apa pun isi kolom Kategori-nya.
    const selKat = jenis === "mitra" ? h("select", { class: "input", on: { change: () => tampilkan() } },
      h("option", { value: "", text: "Sesuai kolom Kategori di CSV" }), kategoriOpsi(rowsAda).map((k) => h("option", { value: k, text: k }))) : null;
    let mentah = null, data = null, kolomAda = [];
    const btnImpor = h("button", { class: "btn btn-primary", type: "button", disabled: true }, svg(IKON.unggah, 16), "Impor");
    inp.onchange = async () => {
      const f = inp.files[0]; if (!f) return;
      if (f.size > 5 * 1024 * 1024) { toast("Berkas terlalu besar (maks. 5 MB).", "bad"); return; }
      mentah = null; data = null; btnImpor.disabled = true;
      const rows = parseCsv(await bacaTeksCsv(f));
      if (rows.length < 2) { ganti(pratinjau, h("div", { class: "notice warn", text: "CSV kosong atau tanpa baris data." })); return; }
      const head = rows[0].map((x) => String(x).trim().toLowerCase());
      const peta = {};
      KOLOM_IMPOR[jenis].forEach((k) => {
        const i = head.findIndex((x) => ALIAS[k].includes(x));
        if (i >= 0 && !(k === "instansi" && jenis === "mitra")) peta[k] = i;
      });
      if (jenis === "mitra" && peta.nama === undefined) { const i = head.indexOf("nama"); if (i >= 0) peta.nama = i; }
      if (peta.nama === undefined) { ganti(pratinjau, h("div", { class: "notice bad", text: "Kolom Nama tidak ditemukan. Gunakan baris judul seperti template." })); return; }
      mentah = rows.slice(1).map((r) => Object.fromEntries(Object.entries(peta).map(([k, i]) => [k, String(r[i] || "").trim()]))).filter((x) => x.nama);
      kolomAda = Object.keys(peta);
      tampilkan();
    };
    function tampilkan() {
      if (!mentah) return;
      const kol = selKat && selKat.value && !kolomAda.includes("kategori") ? ["kategori", ...kolomAda] : kolomAda;
      data = jenis !== "mitra" ? mentah : mentah.map((x) => {
        const kategori = selKat.value || kategoriBaku(x.kategori, rowsAda);
        return { ...x, kategori, lingkup: x.lingkup || (kategori === KOLEGA ? "Luar Negeri" : "") };
      });
      const salah = data.filter((x) => x.email && !emailOk(x.email.toLowerCase().replace(/\s+/g, "")));
      const ada = hitungSudahAda(jenis, data, rowsAda), baru = data.length - ada;
      ganti(pratinjau,
        h("div", { class: "notice info" }, `${angka(data.length)} baris terbaca: ${angka(baru)} baru, ${angka(ada)} sudah ada di database. Kolom dikenali: ${kolomAda.join(", ")}.`),
        ada ? h("div", { class: "notice " + (cekTimpa.checked ? "ok" : "warn"), text: cekTimpa.checked ? `${angka(ada)} baris yang sudah ada akan diperbarui dengan isi CSV${selKat && selKat.value ? ` dan masuk kategori ${selKat.value}` : ""}.`
          : `${angka(ada)} baris yang sudah ada akan dilewati. Centang “Perbarui data yang sudah ada” bila isinya (termasuk kategori) ingin diganti.` }) : null,
        salah.length ? h("div", { class: "notice warn" }, `${salah.length} email formatnya salah (tetap disimpan, tidak dikirimi): `,
          salah.slice(0, 5).map((x) => x.email).join(", "), salah.length > 5 ? " …" : "") : null,
        h("div", { class: "table-wrap", style: { "max-height": "220px" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, kol.map((k) => h("th", { text: k })))),
          h("tbody", null, data.slice(0, 8).map((x) => h("tr", null, kol.map((k) => h("td", { text: x[k] || "" }))))))));
      btnImpor.disabled = !data.length;
    }
    const template = () => {
      const kol = { alumni: "NIU,Nama,Tahun Masuk,Tahun Lulus,Email,Lokasi,Instansi\n12345,Fulan bin Fulan,2018,2022,fulan@gmail.com,Daerah Istimewa Yogyakarta,PT Contoh",
        mitra: "Kategori,Nama,Email,Lingkup Wilayah,Lokasi Spesifik,Rekomendasi Program,Nama PIC,Jabatan PIC\nSekolah,SMAN Contoh,info@sman.sch.id,Dalam Negeri,Jawa Tengah,S1,Ibu Contoh,Guru BK\nKolega Luar Negeri,Prof. Contoh Kolega,nama@example.edu,Luar Negeri,Contoh University,,,",
        pengguna: "Nama,Angkatan,Email,Instansi,Lokasi,Kelompok\nBapak Contoh,1995,contoh@instansi.go.id,Badan Informasi Geospasial,Jawa Barat,S1 - Tracer Study" }[jenis];
      unduhCsv(`Template_SIGMA_${jenis}.csv`, [kol]);
    };
    const ctl = bukaBesar(`Impor CSV — ${JUDUL_DATA[jenis]}`, "Admin",
      h("div", { class: "grid", style: { gap: "12px" } },
        h("p", { class: "muted small" }, "Baris pertama = judul kolom (urutan bebas; pemisah koma atau titik koma). ",
          jenis === "alumni" ? "Alumni dicocokkan dengan NIU (atau email bila NIU kosong)." : "Data dicocokkan dengan email (atau nama bila email kosong).",
          " ", h("button", { class: "linkbtn", type: "button", text: "Unduh template", on: { click: template } })),
        inp,
        selKat ? h("div", { class: "field" }, h("label", { text: "Masukkan sebagai kategori" }), selKat) : null,
        h("label", { class: "switch-line" }, cekTimpa, h("span", { text: "Perbarui data yang sudah ada (kolom kosong di CSV tidak menimpa). Bila tidak dicentang, baris yang sudah ada dilewati." })),
        pratinjau),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btnImpor]);
    btnImpor.onclick = () => sibuk(btnImpor, async () => {
      let tot = { ditambah: 0, diperbarui: 0, dilewati: 0, catatan: [] };
      try {
        for (let i = 0; i < data.length; i += 1000) {
          const r = await q(S().rpc("impor_kontak", { p_jenis: jenis, p_baris: data.slice(i, i + 1000), p_timpa: cekTimpa.checked }));
          tot.ditambah += r.ditambah; tot.diperbarui += r.diperbarui; tot.dilewati += r.dilewati; tot.catatan.push(...(r.catatan || []));
        }
      } catch (e) { toast(pesanError(e), "bad"); return; }
      D[jenis] = null;
      ctl.tutup(true);
      await dialog({ title: "Impor selesai", body: `${tot.ditambah} ditambah, ${tot.diperbarui} diperbarui, ${tot.dilewati} dilewati.`, ok: "OK",
        isi: tot.catatan.length ? h("div", { class: "pre small muted", style: { "max-height": "200px", overflow: "auto", "margin-top": "8px" }, text: tot.catatan.slice(0, 50).join("\n") }) : null });
      route();
    }, "Mengimpor…");
  }

  /* ----------------------------------------------------------- berhenti berlangganan */
  async function halamanBerhenti(tabNav) {
    const b = await berhentiSet(true);
    const st = stData("berhenti");
    const host = h("div");
    const SUMBER = { tautan: "Tautan di email", formulir: "Formulir publik", admin: "Admin", impor: "Impor data lama" };
    const render = () => {
      const c = st.cari.trim().toLowerCase();
      const f = b.rows.filter((r) => !c || r.email.includes(c) || String(r.alasan || "").toLowerCase().includes(c));
      ganti(host, 
        h("div", { class: "card toolbar-card" }, h("div", { class: "toolbar" },
          h("div", { class: "field grow" }, h("label", { text: "Cari email" }), h("input", { class: "input", type: "search", value: st.cari,
            on: { change: (e) => { st.cari = e.target.value; st.page = 1; render(); } } })),
          adm() ? h("div", { class: "actions aksi" }, h("button", { class: "btn btn-primary", type: "button", on: { click: tambah } }, svg(IKON.tambah, 16), "Tambah email")) : null)),
        h("div", { class: "card kartu-tabel" },
          f.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, h("th", { text: "Email" }), h("th", { text: "Sumber" }), h("th", { text: "Alasan" }), h("th", { text: "Sejak" }), adm() ? h("th", { text: "" }) : null)),
            h("tbody", null, potong(f, st).map((r) => h("tr", null, h("td", { class: "email", text: r.email }), h("td", { text: SUMBER[r.sumber] || r.sumber }),
              h("td", { text: r.alasan || "—" }), h("td", { class: "nowrap", text: tglIndo(r.created_at, true) }),
              adm() ? h("td", null, h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Aktifkan lagi", on: { click: async () => {
                if (!(await dialog({ title: "Aktifkan langganan lagi?", body: `${r.email} akan bisa dikirimi broadcast lagi (baris data yang tidak aktif tetap perlu diaktifkan manual).`, ok: "Aktifkan" }))) return;
                try { await q(S().rpc("atur_berhenti", { p_email: r.email, p_berhenti: false })); toast("Diaktifkan.", "ok"); D.alumni = D.mitra = D.pengguna = null; route(); }
                catch (e) { toast(pesanError(e), "bad"); }
              } } })) : null)))))
            : h("div", { class: "empty" }, h("p", { class: "muted", text: "Belum ada email yang berhenti berlangganan." })),
          pager(f.length, st, render)));
    };
    const tambah = async () => {
      const inp = h("input", { class: "input", type: "email", placeholder: "nama@contoh.com" });
      const al = h("input", { class: "input", placeholder: "Alasan (opsional)" });
      if (!(await dialog({ title: "Tandai berhenti berlangganan", ok: "Simpan", isi: h("div", { class: "grid", style: { gap: "8px", "margin-top": "8px" } }, inp, al) }))) return;
      try { await q(S().rpc("atur_berhenti", { p_email: inp.value, p_berhenti: true, p_alasan: al.value })); toast("Tersimpan.", "ok"); D.alumni = D.mitra = D.pengguna = null; route(); }
      catch (e) { toast(pesanError(e), "bad"); }
    };
    tampil(pageHead("Database penerima", "Berhenti berlangganan",
      "Email di sini tidak pernah dikirimi broadcast mode personal/BCC dari daftar mana pun. Penerima bisa berhenti sendiri lewat tautan di setiap email."),
      tabNav, host);
    render();
  }

  /* ================================================================ NEWSLETTER — daftar */
  const UI_NL = { cari: "", bulan: "", page: 1, size: 10 };
  async function halamanNewsletter() {
    renderNav("newsletter");
    memuat("Memuat newsletter…");
    const rows = await newsletterList(true);
    const host = h("div");
    const st = UI_NL;
    const render = () => {
      const c = st.cari.trim().toLowerCase();
      const f = rows.filter((r) => (!c || r.judul.toLowerCase().includes(c)) && (!st.bulan || String(r.updated_at).slice(0, 7) === st.bulan));
      ganti(host, 
        h("div", { class: "card toolbar-card" }, h("div", { class: "toolbar" },
          h("div", { class: "field grow" }, h("label", { text: "Cari judul" }), h("input", { class: "input", type: "search", value: st.cari,
            on: { input: debounce((e) => { st.cari = e.target.value; st.page = 1; render(); host.querySelector("input[type=search]").focus(); }, 300) } })),
          h("div", { class: "field" }, h("label", { text: "Bulan diubah" }), h("input", { class: "input", type: "month", value: st.bulan,
            on: { change: (e) => { st.bulan = e.target.value; st.page = 1; render(); } } })))),
        f.length ? h("div", { class: "nl-list" }, potong(f, st).map(kartuNewsletter))
          : h("div", { class: "empty" }, h("p", { class: "muted", text: rows.length ? "Tidak ada newsletter yang cocok." : "Belum ada newsletter. Buat yang pertama!" })),
        pager(f.length, st, render, [10, 20, 50]));
    };
    tampil(pageHead("Newsletter", "Draf newsletter", "Draf tersimpan di database (bukan lagi file di Google Drive) sehingga pratinjau langsung muncul. Semua pengirim dapat memakai dan mengubah draf.",
      h("a", { class: "btn btn-primary", href: "#/newsletter/baru" }, svg(IKON.tambah, 16), "Buat newsletter")), host);
    render();
  }
  function kartuNewsletter(r) {
    const bolehHapus = adm() || r.dibuat_oleh === me.id;
    return h("article", { class: "nl-card" },
      h("div", { class: "nl-top" }, h("span", { class: "badge dim", text: TEMPLATE[r.template] || r.template }),
        r.personalisasi ? h("span", { class: "badge", text: "Sapaan nama" }) : null,
        r.sumber === "impor_drive" ? h("span", { class: "badge dim", text: "Dari Drive lama" }) : null,
        r.dikirim ? h("span", { class: "badge ok", text: `Dikirim ${r.dikirim}×` }) : null),
      h("h3", { text: r.judul }),
      h("div", { class: "muted small", text: `Diubah ${waktuIndo(r.updated_at)}${r.pengubah ? " oleh " + r.pengubah : ""}${r.terakhir_dikirim ? " · terakhir dikirim " + tglIndo(r.terakhir_dikirim, true) : ""}` }),
      h("div", { class: "actions", style: { "margin-top": "10px" } },
        h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => pratinjauNewsletter(r) } }, svg(IKON.mata, 15), "Pratinjau"),
        r.template !== "lama" ? h("a", { class: "btn btn-sm btn-outline", href: `#/newsletter/${r.id}` }, svg(IKON.pena, 15), "Ubah") : null,
        r.template !== "lama" ? h("a", { class: "btn btn-sm btn-ghost", href: `#/newsletter/baru?dari=${r.id}`, text: "Duplikat" }) : null,
        h("a", { class: "btn btn-sm btn-primary", href: `#/kirim/${r.id}` }, svg(IKON.kirim, 15), "Kirim"),
        bolehHapus ? h("button", { class: "btn btn-sm btn-ghost danger-text", type: "button", on: { click: async () => {
          if (!(await dialog({ title: "Hapus newsletter?", body: `“${r.judul}” akan dihapus. Riwayat broadcast yang sudah terkirim tetap menyimpan salinannya.`, ok: "Hapus", danger: true }))) return;
          try { await q(S().rpc("hapus_newsletter", { p_id: r.id })); toast("Newsletter dihapus.", "ok"); route(); } catch (e) { toast(pesanError(e), "bad"); }
        } } }, svg(IKON.hapus, 15)) : null));
  }
  async function ambilHtml(id) {
    const r = await q(S().from("newsletter").select("id,judul,html,isian,template,personalisasi,updated_at").eq("id", id).maybeSingle());
    if (!r) throw new Error("Newsletter tidak ditemukan.");
    return r;
  }
  /** iframe pratinjau tanpa skrip (sandbox). */
  function iframeEmail(html, tinggi = "70vh") {
    const fr = h("iframe", { class: "email-frame", title: "Pratinjau email", sandbox: "allow-popups allow-popups-to-escape-sandbox", style: { height: tinggi } });
    fr.srcdoc = html;
    return fr;
  }
  function htmlPratinjau(html) {
    return String(html || "")
      .replace(/\{\{NAMA_PENERIMA\}\}/g, '<span style="background:#fff4cc;padding:0 4px;border-radius:3px">Budi Santoso (contoh)</span>')
      .replace(/\{\{TAUTAN_BERHENTI\}\}/g, (D.set ? D.set.url_publik : "./") + "berhenti.html");
  }
  async function pratinjauNewsletter(r) {
    try {
      const n = await ambilHtml(r.id);
      const lebar = h("div", { class: "seg", style: { "margin-bottom": "10px" } });
      const fr = iframeEmail(htmlPratinjau(n.html));
      const atur = (w, b) => { fr.style.width = w; lebar.querySelectorAll("button").forEach((x) => x.classList.toggle("active", x === b)); };
      const b1 = h("button", { type: "button", class: "active", text: "Desktop", on: { click: () => atur("100%", b1) } });
      const b2 = h("button", { type: "button", text: "Ponsel", on: { click: () => atur("390px", b2) } });
      lebar.append(b1, b2);
      bukaBesar(n.judul, "Pratinjau newsletter", h("div", null, lebar, h("div", { class: "frame-box" }, fr)),
        [h("a", { class: "btn btn-primary", href: `#/kirim/${n.id}` }, svg(IKON.kirim, 16), "Kirim newsletter ini")]);
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ NEWSLETTER — penyusun */
  const RAW_TEMPLATE = {};
  async function muatTemplate(t) {
    if (!RAW_TEMPLATE[t]) {
      const res = await fetch(`template/template_${t}.html`, { cache: "no-cache" });
      if (!res.ok) throw new Error(`Template ${t} tidak ditemukan.`);
      // Server web dapat menyisipkan skrip analitik (gtag.js "GTAG 4 UGM-wide") ke file HTML yang dikirimnya.
      // Skrip tidak berjalan di email & ditolak database → dibuang sebelum dipakai sebagai template.
      RAW_TEMPLATE[t] = (await res.text())
        .replace(/<script\b[\s\S]*?<\/script\s*>/gi, "")
        .replace(/<!--[\s\S]*?-->/g, "");
    }
    return RAW_TEMPLATE[t];
  }
  // Pembersih HTML isi paragraf (daftar putih) — juga dipakai untuk teks tempelan dari Word/Docs.
  const IZIN = { P: [], BR: [], B: [], STRONG: [], I: [], EM: [], U: [], UL: [], OL: [], LI: [], A: ["href"], IMG: ["src", "alt", "width"],
    DIV: [], SPAN: [], H3: [], H4: [], BLOCKQUOTE: [], HR: [], SMALL: [], SUB: [], SUP: [] };
  const BUANG = ["SCRIPT", "STYLE", "IFRAME", "OBJECT", "EMBED", "FORM", "INPUT", "BUTTON", "SELECT", "TEXTAREA", "SVG", "MATH", "NOSCRIPT",
    "TEMPLATE", "META", "LINK", "TITLE", "HEAD", "VIDEO", "AUDIO", "CANVAS", "FRAME", "FRAMESET", "BASE"];
  function bersihkanHtml(html) {
    const doc = new DOMParser().parseFromString(`<div id="akar">${html || ""}</div>`, "text/html");
    const akar = doc.getElementById("akar");
    const jalan = (node) => {
      for (const c of Array.from(node.childNodes)) {
        if (c.nodeType === 3) continue;
        if (c.nodeType !== 1) { c.remove(); continue; }
        const tag = c.tagName;
        if (BUANG.includes(tag)) { c.remove(); continue; }
        if (!(tag in IZIN)) { jalan(c); c.replaceWith(...Array.from(c.childNodes)); continue; }
        for (const at of Array.from(c.attributes)) if (!IZIN[tag].includes(at.name)) c.removeAttribute(at.name);
        if (tag === "A") {
          const u = c.getAttribute("href") || "";
          const ok = urlAman(u) || (/^mailto:[^\s<>"]+$/i.test(u) ? u : null);
          if (ok) { c.setAttribute("href", ok); c.setAttribute("target", "_blank"); c.setAttribute("style", "color:#156082;"); } else c.removeAttribute("href");
        }
        if (tag === "IMG") {
          const u = urlAman(c.getAttribute("src") || "");
          if (!u || !u.startsWith("https://")) { c.remove(); continue; }
          c.setAttribute("style", "max-width:100%;height:auto;display:block;margin:10px auto;border:0;");
        }
        jalan(c);
      }
    };
    jalan(akar);
    return akar.innerHTML.replace(/<p><br><\/p>$/g, "").trim();
  }
  /** Tautan Google Drive → tautan gambar langsung (file harus "Siapa saja yang memiliki link"). */
  function gambarDrive(u) {
    const v = String(u || "").trim();
    const m = v.match(/\/file\/d\/([A-Za-z0-9_-]{10,})/) || v.match(/[?&]id=([A-Za-z0-9_-]{10,})/);
    if (m && /drive\.google\.com|docs\.google\.com/.test(v)) return `https://drive.google.com/thumbnail?id=${m[1]}&sz=w1200`;
    return v;
  }
  const ISIAN_KOSONG = { templateType: "pengumuman", judul: "", subjudul: "", paragraf: "", usePersonalisasi: false, sapaan: "Yth.", btnTeks: "", btnLink: "",
    k1_gambar: "", k1_judul: "", k1_teks: "", k1_link: "", k2_gambar: "", k2_judul: "", k2_teks: "", k2_link: "", waktu: "", lokasi: "", fotoProfil: "", gambarPromo: "" };
  /** Rakit HTML email dari isian. pratinjau = tampilkan contoh nama & tautan berhenti. */
  function rakitHtml(raw, v, pratinjau) {
    const base = (D.set && D.set.url_publik) || new URL("./", location.href).href;
    const aset = (f) => base + "template/" + f;
    const teks = (x, cadangan) => esc(String(x || "").trim() || cadangan);
    const url = (x, cadangan = "#") => { const u = urlAman(gambarDrive(x)); return u ? esc(u) : cadangan; };
    let par = bersihkanHtml(v.paragraf) || (pratinjau ? "<p style='color:#94a3b8'>Isi paragraf utama…</p>" : "");
    if (v.usePersonalisasi) {
      const nama = pratinjau ? "<span style='background:#fff4cc;padding:0 4px;border-radius:3px'>Budi Santoso (contoh)</span>" : "{{NAMA_PENERIMA}}";
      par = `<div style="font-size:15px;color:#333;margin-bottom:12px;font-weight:bold;">${teks(v.sapaan, "Yth.")} ${nama},</div>` + par;
    }
    const tombol = String(v.btnTeks || "").trim()
      ? `<table border="0" cellpadding="0" cellspacing="0" width="100%" style="margin-top:30px;"><tr><td align="center"><a href="${url(v.btnLink)}" target="_blank" style="background-color:#0d6efd;color:#ffffff;text-decoration:none;padding:12px 25px;border-radius:5px;font-weight:bold;display:inline-block;">${teks(v.btnTeks, "")}</a></td></tr></table>`
      : "";
    const ganti = {
      COVER_IMAGE: esc(aset("cover_newsletter.png")), GAMBAR_AKREDITASI: esc(aset("akreditasi.png")),
      ICON_WEB: esc(aset("website.png")), ICON_IG: esc(aset("instagram.png")), ICON_YT: esc(aset("youtube.png")), ICON_MAIL: esc(aset("email.png")),
      JUDUL: teks(v.judul, pratinjau ? "Judul Newsletter" : ""), SUBJUDUL: teks(v.subjudul, pratinjau ? "Sub-judul newsletter…" : ""), PARAGRAF_UTAMA: par, TOMBOL_AKSI: tombol,
      GAMBAR_KOLOM_1: url(v.k1_gambar, "https://placehold.co/300x140?text=Gambar+1"), JUDUL_KOLOM_1: teks(v.k1_judul, "Judul Artikel 1"),
      TEKS_KOLOM_1: teks(v.k1_teks, "Deskripsi singkat…"), LINK_KOLOM_1: url(v.k1_link),
      GAMBAR_KOLOM_2: url(v.k2_gambar, "https://placehold.co/300x140?text=Gambar+2"), JUDUL_KOLOM_2: teks(v.k2_judul, "Judul Artikel 2"),
      TEKS_KOLOM_2: teks(v.k2_teks, "Deskripsi singkat…"), LINK_KOLOM_2: url(v.k2_link),
      WAKTU_ACARA: teks(v.waktu, "TBA"), LOKASI_ACARA: teks(v.lokasi, "TBA"),
      FOTO_PROFIL: url(v.fotoProfil, "https://placehold.co/150x150?text=Profil"), GAMBAR_PROMO: url(v.gambarPromo, "https://placehold.co/300x300?text=Promo"),
      TAHUN: String(new Date().getFullYear()),
      TAUTAN_BERHENTI: pratinjau ? esc(base + "berhenti.html") : "{{TAUTAN_BERHENTI}}",
    };
    return raw.replace(/\{\{([A-Z_0-9]+)\}\}/g, (m, k) => (k in ganti ? ganti[k] : m));
  }
  /** Kompres gambar di browser (JPEG, sisi terpanjang ≤ 1600 px). → {data (base64 tanpa awalan), mime} */
  function kompresGambar(file) {
    return new Promise((ok, gagal) => {
      if (!/^image\/(jpeg|png|webp|gif)$/.test(file.type)) { gagal(new Error("Format gambar harus JPG, PNG, WebP, atau GIF.")); return; }
      if (file.size > 15 * 1024 * 1024) { gagal(new Error("Gambar terlalu besar (maks. 15 MB).")); return; }
      const img = new Image();
      img.onload = () => {
        const sk = Math.min(1, 1600 / Math.max(img.width, img.height));
        const c = document.createElement("canvas");
        c.width = Math.round(img.width * sk); c.height = Math.round(img.height * sk);
        const g = c.getContext("2d"); g.fillStyle = "#fff"; g.fillRect(0, 0, c.width, c.height); g.drawImage(img, 0, 0, c.width, c.height);
        URL.revokeObjectURL(img.src);
        ok({ data: c.toDataURL("image/jpeg", 0.85).split(",")[1], mime: "image/jpeg" });
      };
      img.onerror = () => gagal(new Error("Gambar tidak dapat dibaca."));
      img.src = URL.createObjectURL(file);
    });
  }
  /** Unggah ke folder Drive official lewat GAS pengirim (akses diperiksa GAS ke Supabase dengan token sesi Anda). */
  async function unggahGambar(file) {
    if (!D.set || !D.set.gas_url) throw new Error("Unggah belum tersedia (URL GAS belum diatur admin). Tempel tautan gambar Google Drive/https.");
    const { data: sesi } = await DB.auth.getSession();
    const tok = sesi && sesi.session && sesi.session.access_token;
    if (!tok) throw new Error("Sesi berakhir. Muat ulang halaman.");
    const g = await kompresGambar(file);
    const res = await fetch(D.set.gas_url, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" },
      body: JSON.stringify({ aksi: "unggah", access_token: tok, nama: file.name.replace(/[^\w.\- ]+/g, "_").slice(0, 80), mime: g.mime, data: g.data }) });
    const j = await res.json();
    if (!j || j.status !== "ok" || !urlAman(j.url)) throw new Error((j && j.message) || "Unggah gagal.");
    return j.url;
  }
  /** Tombol pilih gambar: tautan (Drive/https) atau unggah. onDapat(url). */
  async function pilihGambar(onDapat) {
    const inpUrl = h("input", { class: "input", type: "url", placeholder: "https://drive.google.com/file/d/… atau https://…/gambar.jpg" });
    const inpFile = h("input", { class: "input", type: "file", accept: "image/*" });
    const ada = !!(D.set && D.set.gas_url);
    const isi = h("div", { class: "grid", style: { gap: "10px", "margin-top": "8px" } },
      h("div", { class: "field" }, h("label", { text: "Tautan gambar" }), inpUrl,
        h("div", { class: "hint", text: "Google Drive: atur berbagi file ke “Siapa saja yang memiliki link — Pelihat”." })),
      ada ? h("div", { class: "field" }, h("label", { text: "…atau unggah dari perangkat (disimpan di folder Drive official Geodesi)" }), inpFile) : null);
    if (!(await dialog({ title: "Sisipkan gambar", ok: "Sisipkan", isi }))) return;
    try {
      let u = null;
      if (inpFile.files && inpFile.files[0]) { toast("Mengunggah gambar…"); u = await unggahGambar(inpFile.files[0]); }
      else u = urlAman(gambarDrive(inpUrl.value));
      if (!u || !u.startsWith("https://")) { toast("Tautan gambar harus diawali https://", "bad"); return; }
      onDapat(u);
    } catch (e) { toast(pesanError(e), "bad"); }
  }
  /** Editor teks kaya ringan (contenteditable + daftar putih). */
  function editorKaya(awal, onUbah) {
    const ed = h("div", { class: "rte-isi", contenteditable: "true", role: "textbox", "aria-multiline": "true", "aria-label": "Isi paragraf utama" });
    ed.innerHTML = bersihkanHtml(awal);
    const cmd = (c, v = null) => { ed.focus(); document.execCommand(c, false, v); onUbah(); };
    const tb = (label, judul, fn) => h("button", { type: "button", class: "rte-btn", title: judul, "aria-label": judul, on: { mousedown: (e) => e.preventDefault(), click: fn } }, label);
    let simpanRange = null;
    const ingat = () => { const s = window.getSelection(); if (s.rangeCount && ed.contains(s.anchorNode)) simpanRange = s.getRangeAt(0).cloneRange(); };
    const pulihkan = () => { if (simpanRange) { const s = window.getSelection(); s.removeAllRanges(); s.addRange(simpanRange); } };
    ed.addEventListener("keyup", ingat); ed.addEventListener("mouseup", ingat); ed.addEventListener("blur", ingat);
    ed.addEventListener("input", onUbah);
    ed.addEventListener("paste", (e) => {
      e.preventDefault();
      const cd = e.clipboardData;
      const htmlTempel = cd.getData("text/html");
      const isi = htmlTempel ? bersihkanHtml(htmlTempel) : esc(cd.getData("text/plain")).replace(/\r?\n/g, "<br>");
      document.execCommand("insertHTML", false, isi);
      onUbah();
    });
    const bar = h("div", { class: "rte-bar", role: "toolbar", "aria-label": "Format teks" },
      tb(h("b", { text: "B" }), "Tebal", () => cmd("bold")), tb(h("i", { text: "I" }), "Miring", () => cmd("italic")),
      tb(h("u", { text: "U" }), "Garis bawah", () => cmd("underline")), h("span", { class: "rte-sep" }),
      tb("• Daftar", "Daftar berbutir", () => cmd("insertUnorderedList")), tb("1. Daftar", "Daftar bernomor", () => cmd("insertOrderedList")),
      h("span", { class: "rte-sep" }),
      tb(svg(IKON.tautan, 15), "Sisipkan tautan", async () => {
        ingat();
        const inp = h("input", { class: "input", type: "url", placeholder: "https://…" });
        if (!(await dialog({ title: "Sisipkan tautan", ok: "Sisipkan", isi: h("div", { style: { "margin-top": "8px" } }, inp, h("p", { class: "muted small", style: { "margin-top": "6px" }, text: "Blok teksnya dulu; tanpa blok, alamat tautan disisipkan sebagai teks." })) }))) return;
        const u = urlAman(inp.value);
        if (!u) { toast("Tautan harus diawali https:// atau http://", "bad"); return; }
        pulihkan(); ed.focus();
        const s = window.getSelection();
        if (s.rangeCount && !s.isCollapsed) document.execCommand("createLink", false, u);
        else document.execCommand("insertHTML", false, `<a href="${esc(u)}">${esc(u)}</a>`);
        onUbah();
      }),
      tb(svg(IKON.gambar, 15), "Sisipkan gambar", () => { ingat(); pilihGambar((u) => { pulihkan(); ed.focus(); document.execCommand("insertHTML", false, `<img src="${esc(u)}" alt="">`); onUbah(); }); }),
      h("span", { class: "rte-sep" }),
      tb("Hapus format", "Hapus format", () => cmd("removeFormat")));
    return { el: h("div", { class: "rte" }, bar, ed), nilai: () => bersihkanHtml(ed.innerHTML) };
  }

  async function penyusun(id, param) {
    renderNav("newsletter");
    memuat("Menyiapkan penyusun newsletter…");
    let asal = null;
    const dari = param.get("dari");
    if (id) asal = await ambilHtml(id);
    else if (dari) { const d = await ambilHtml(dari); asal = { ...d, id: null, judul: "Salinan — " + d.judul }; }
    if (asal && asal.template === "lama") {
      halamanError("Draf lama tidak bisa diubah lewat formulir", "Draf ini berasal dari file HTML di Drive tanpa data formulir. Anda tetap bisa melihat pratinjau dan mengirimnya, atau membuat newsletter baru.",
        h("a", { class: "btn btn-primary", href: "#/newsletter", text: "Kembali" }));
      return;
    }
    const v = { ...ISIAN_KOSONG, ...((asal && asal.isian) || {}) };
    if (asal) { v.judul = asal.judul || v.judul; v.templateType = asal.template || v.templateType; v.usePersonalisasi = !!asal.personalisasi || !!v.usePersonalisasi; }
    let versi = asal && asal.id ? asal.updated_at : null;
    let nlId = asal && asal.id ? asal.id : null;
    let kotor = false;
    for (const t of Object.keys(TEMPLATE).filter((x) => x !== "lama")) await muatTemplate(t);

    const fr = h("iframe", { class: "email-frame", title: "Pratinjau langsung", sandbox: "allow-popups allow-popups-to-escape-sandbox" });
    const perbarui = debounce(() => { fr.srcdoc = rakitHtml(RAW_TEMPLATE[v.templateType], { ...v, paragraf: ed.nilai() }, true); }, 200);
    const ubah = () => { kotor = true; perbarui(); };
    const ed = editorKaya(v.paragraf, ubah);
    const inp = (label, k, attr = {}, cls = "") => h("div", { class: "field " + cls }, h("label", { text: label }),
      h(attr.textarea ? "textarea" : "input", { class: "input", value: v[k] || "", type: attr.type || "text", placeholder: attr.ph || null, rows: attr.textarea ? 3 : null,
        maxlength: attr.max || null, on: { input: (e) => { v[k] = e.target.value; ubah(); } } }),
      attr.hint ? h("div", { class: "hint", text: attr.hint }) : null);
    const inpGambar = (label, k) => {
      const i = h("input", { class: "input", value: v[k] || "", type: "url", placeholder: "Tautan Drive/https", on: { input: (e) => { v[k] = e.target.value; ubah(); } } });
      return h("div", { class: "field" }, h("label", { text: label }), h("div", { class: "rentang" }, i,
        h("button", { class: "btn btn-outline btn-sm", type: "button", title: "Pilih / unggah gambar", on: { click: () => pilihGambar((u) => { v[k] = u; i.value = u; ubah(); }) } }, svg(IKON.gambar, 15))));
    };
    const bagian = h("div", { class: "penyusun-bagian" });
    const renderBagian = () => {
      const t = v.templateType;
      ganti(bagian, 
        t !== "informasi" ? h("div", { class: "form-grid" }, inp("Teks tombol aksi (opsional)", "btnTeks", { ph: "mis. Isi Survei" }), inp("Tautan tombol", "btnLink", { type: "url", ph: "https://…" })) : null,
        t === "informasi" ? h("div", { class: "form-grid" },
          h("div", { class: "span-all subjudul-form", text: "Kolom 1" }), inpGambar("Gambar kolom 1", "k1_gambar"), inp("Judul kolom 1", "k1_judul"),
          inp("Teks kolom 1", "k1_teks", { textarea: true }), inp("Tautan kolom 1", "k1_link", { type: "url" }),
          h("div", { class: "span-all subjudul-form", text: "Kolom 2" }), inpGambar("Gambar kolom 2", "k2_gambar"), inp("Judul kolom 2", "k2_judul"),
          inp("Teks kolom 2", "k2_teks", { textarea: true }), inp("Tautan kolom 2", "k2_link", { type: "url" })) : null,
        t === "undangan" ? h("div", { class: "form-grid" }, inp("Waktu acara", "waktu", { ph: "Senin, 1 Desember 2026 · 09.00 WIB" }), inp("Lokasi acara", "lokasi", { ph: "Ruang Sidang / Zoom" })) : null,
        t === "profil" ? h("div", { class: "form-grid" }, inpGambar("Foto profil", "fotoProfil")) : null,
        t === "promosi" ? h("div", { class: "form-grid" }, inpGambar("Gambar promosi (poster)", "gambarPromo")) : null);
    };
    const selTemplate = h("select", { class: "input", on: { change: (e) => { v.templateType = e.target.value; renderBagian(); ubah(); } } },
      Object.entries(TEMPLATE).filter(([k]) => k !== "lama").map(([k, t]) => h("option", { value: k, selected: k === v.templateType, text: t })));
    const cekNama = h("input", { type: "checkbox", checked: !!v.usePersonalisasi, on: { change: (e) => { v.usePersonalisasi = e.target.checked; sapaan.hidden = !e.target.checked; ubah(); } } });
    const sapaan = h("div", { class: "field", hidden: !v.usePersonalisasi }, h("label", { text: "Sapaan" }),
      h("input", { class: "input", value: v.sapaan || "Yth.", maxlength: 40, on: { input: (e) => { v.sapaan = e.target.value; ubah(); } } }),
      h("div", { class: "hint", text: "Muncul sebagai “Yth. <nama penerima>,” — hanya pada mode kirim Personal. Mode BCC/milis memakai “Bapak/Ibu”." }));

    const simpan = async (diam) => {
      const isiPar = ed.nilai();
      if (!String(v.judul || "").trim()) { toast("Judul (subjek email) wajib diisi.", "bad"); return null; }
      const isian = { ...v, paragraf: isiPar };
      const html = rakitHtml(RAW_TEMPLATE[v.templateType], isian, false);
      try {
        const r = await q(S().rpc("simpan_newsletter", { p_id: nlId, p: { judul: v.judul, template: v.templateType, isian, html, personalisasi: !!v.usePersonalisasi }, p_versi: versi }));
        nlId = r.id; versi = r.updated_at; kotor = false; D.nl = null;
        if (!diam) toast("Newsletter tersimpan.", "ok");
        if (!id) history.replaceState(null, "", `#/newsletter/${nlId}`);
        return nlId;
      } catch (e) { toast(pesanError(e), "bad"); return null; }
    };
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan draf");
    btnSimpan.onclick = () => sibuk(btnSimpan, () => simpan(false));
    const btnKirim = h("button", { class: "btn btn-gold", type: "button" }, svg(IKON.kirim, 16), "Simpan & kirim…");
    btnKirim.onclick = () => sibuk(btnKirim, async () => { const x = await simpan(true); if (x) { penjagaKeluar = null; location.hash = `#/kirim/${x}`; } });
    const btnUji = h("button", { class: "btn btn-outline", type: "button" }, svg(IKON.surat, 16), "Kirim uji ke email saya");
    btnUji.onclick = () => sibuk(btnUji, async () => {
      const x = await simpan(true); if (!x) return;
      try {
        const r = await q(S().rpc("buat_broadcast", { p_newsletter: x, p_mode: "personal", p_sasaran: { kelompok: "manual", email: [me.email] }, p_jadwal: null,
          p_ringkasan: `Kirim uji ke ${me.email}` }));
        const ok = await pingGas(r.gas_url);
        toast(ok ? `Email uji diantrekan ke ${me.email}. Periksa kotak masuk dalam 1–2 menit.` : `Email uji diantrekan ke ${me.email} (akan dikirim pada putaran GAS berikutnya, ≤ 10 menit).`, "ok");
      } catch (e) { toast(pesanError(e), "bad"); }
    }, "Mengantrekan…");
    const lebarSeg = h("div", { class: "seg" });
    const b1 = h("button", { type: "button", class: "active", text: "Desktop", on: { click: () => { fr.style.width = "100%"; b1.classList.add("active"); b2.classList.remove("active"); } } });
    const b2 = h("button", { type: "button", text: "Ponsel", on: { click: () => { fr.style.width = "390px"; b2.classList.add("active"); b1.classList.remove("active"); } } });
    lebarSeg.append(b1, b2);

    tampil(
      h("a", { class: "back", href: "#/newsletter", text: "← Semua newsletter" }),
      pageHead("Newsletter", nlId ? "Ubah newsletter" : "Buat newsletter", "Isi formulir di kiri; pratinjau di kanan diperbarui otomatis. Gambar header, akreditasi, dan ikon diambil dari server departemen."),
      h("div", { class: "penyusun" },
        h("div", { class: "card penyusun-form" },
          h("div", { class: "form-grid" },
            h("div", { class: "field" }, h("label", { text: "Template" }), selTemplate),
            h("div", { class: "field field-cek" }, h("label", { class: "switch-line" }, cekNama, h("span", { text: "Sapaan nama penerima" }))),
            h("div", { class: "span-all" }, sapaan),
            inp("Judul (juga subjek email)", "judul", { max: 200 }, "span-all"),
            inp("Sub-judul", "subjudul", { max: 300 }, "span-all"),
            h("div", { class: "field span-all" }, h("label", { text: "Isi paragraf utama" }), ed.el,
              h("div", { class: "hint", text: "Tempel dari Word/Google Docs diperbolehkan — format dibersihkan otomatis. Gambar: tautan Drive (Siapa saja dengan link) atau unggah." }))),
          bagian,
          h("div", { class: "actions", style: { "margin-top": "16px" } }, btnSimpan, btnKirim, btnUji)),
        h("div", { class: "card penyusun-pratinjau" }, h("div", { class: "split", style: { "margin-bottom": "10px" } }, h("h2", { style: { margin: 0 }, text: "Pratinjau" }), lebarSeg),
          h("div", { class: "frame-box" }, fr))));
    renderBagian();
    fr.srcdoc = rakitHtml(RAW_TEMPLATE[v.templateType], { ...v, paragraf: ed.nilai() }, true);
    penjagaKeluar = async () => !kotor || dialog({ title: "Tinggalkan tanpa menyimpan?", body: "Perubahan newsletter belum disimpan.", ok: "Tinggalkan", danger: true });
    window.onbeforeunload = () => (kotor ? "Perubahan belum disimpan." : undefined);
  }

  /* ================================================================ KIRIM BROADCAST */
  const K = { nl: "", mode: "personal", kel: "alumni", ang1: "", ang2: "", lus1: "", lus2: "", lok: [], kosongLok: false, kat: [], lin: [], prog: [], segmen: [],
    jenis: ["dosen", "tendik"], manual: "", milis: [], waktu: "sekarang", jadwal: "" };
  function sasaranDariK() {
    if (K.mode === "milis") return { kelompok: "milis", milis: K.milis };
    if (K.kel === "alumni") return { kelompok: "alumni", angkatan_dari: K.ang1 || null, angkatan_sampai: K.ang2 || null, lulus_dari: K.lus1 || null,
      lulus_sampai: K.lus2 || null, lokasi: K.lok, kosong_lokasi: K.kosongLok };
    // Non-alumni tanpa pilihan kategori = semua kategori KECUALI kolega luar negeri (daftar kosong di server berarti semua).
    if (K.kel === "mitra") return { kelompok: "mitra", kategori: K.kat.length ? K.kat : kategoriOpsi(D.mitra || []).filter((k) => k !== KOLEGA), lingkup: K.lin, lokasi: K.lok, program: K.prog };
    if (K.kel === "kolega") return { kelompok: "mitra", kategori: [KOLEGA], lokasi: K.lok };
    if (K.kel === "pengguna") return { kelompok: "pengguna", angkatan_dari: K.ang1 || null, angkatan_sampai: K.ang2 || null, lokasi: K.lok, kelompok_survei: K.segmen };
    if (K.kel === "internal") return { kelompok: "internal", jenis: K.jenis };
    return { kelompok: "manual", email: K.manual.split(/[\s,;]+/).map((x) => x.trim().toLowerCase()).filter(Boolean) };
  }
  function ringkasanK() {
    if (K.mode === "milis") return "Milis: " + K.milis.map((e) => (D.milis.find((m) => m.email === e) || { label: e }).label).join(", ");
    const r = (a, b) => (a && b ? `${a}–${b}` : a ? `≥ ${a}` : b ? `≤ ${b}` : "");
    const lok = [...K.lok, ...(K.kosongLok ? ["(lokasi kosong)"] : [])];
    const bag = {
      alumni: ["Alumni", r(K.ang1, K.ang2) && "angkatan " + r(K.ang1, K.ang2), r(K.lus1, K.lus2) && "lulus " + r(K.lus1, K.lus2), lok.length && lok.join(", ")],
      mitra: ["Non-alumni", K.kat.length && K.kat.join(", "), K.lin.length && K.lin.join(", "), K.lok.length && K.lok.join(", "), K.prog.length && "program " + K.prog.join(", ")],
      kolega: ["Kolega luar negeri", K.lok.length && K.lok.join(", ")],
      pengguna: ["Pengguna lulusan", K.segmen.length && K.segmen.join(", "), r(K.ang1, K.ang2) && "angkatan " + r(K.ang1, K.ang2), K.lok.length && K.lok.join(", ")],
      internal: ["Internal DTGD", K.jenis.length === 2 || !K.jenis.length ? "dosen & tendik" : K.jenis[0]],
      manual: ["Daftar email manual"],
    }[K.kel];
    return bag.filter(Boolean).join(" · ") || "Semua";
  }
  function multiPilih(judul, opsi, terpilih, onUbah, ekstra) {
    const ringkas = h("span", { class: "muted small" });
    const set = () => { ringkas.textContent = terpilih.length ? `${terpilih.length} dipilih` : "semua"; };
    set();
    return h("details", { class: "multi" }, h("summary", null, h("b", { text: judul }), " ", ringkas),
      h("div", { class: "multi-isi" }, ekstra || null, opsi.length ? opsi.map(([v, t]) => h("label", { class: "cek" },
        h("input", { type: "checkbox", checked: terpilih.includes(v), on: { change: (e) => {
          if (e.target.checked) terpilih.push(v); else terpilih.splice(terpilih.indexOf(v), 1);
          set(); onUbah();
        } } }), h("span", { text: t }))) : h("p", { class: "muted small", text: "Tidak ada pilihan." })));
  }
  async function halamanKirim(nlId) {
    renderNav("kirim");
    memuat("Menyiapkan pengiriman…");
    const [nl, gas] = await Promise.all([newsletterList(true), statusGas()]);
    if (nlId) K.nl = nlId;
    if (K.nl && !nl.some((x) => x.id === K.nl)) K.nl = "";
    if (!nl.length) {
      halamanError("Belum ada newsletter", "Buat newsletter dulu, lalu kirim dari sini.", h("a", { class: "btn btn-primary", href: "#/newsletter/baru", text: "Buat newsletter" }));
      return;
    }
    const boxPratinjau = h("div", { class: "kirim-pratinjau" });
    const boxSasaran = h("div");
    const boxHitung = h("div", { class: "hitung" });
    const btnKirim = h("button", { class: "btn btn-gold btn-lg", type: "button", disabled: true }, svg(IKON.kirim, 18), "Kirim broadcast…");
    let hasil = null, nomor = 0;
    const hitung = debounce(async () => {
      const n = ++nomor;
      ganti(boxHitung, h("div", { class: "muted small" }, h("span", { class: "spinner kecil" }), " Menghitung penerima…"));
      btnKirim.disabled = true;
      try {
        if (K.mode === "milis" && !K.milis.length) { hasil = null; ganti(boxHitung, h("p", { class: "muted", text: "Pilih minimal satu milis." })); return; }
        const r = await q(S().rpc("hitung_sasaran", { p_sasaran: sasaranDariK() }));
        if (n !== nomor) return;
        hasil = r;
        const lewati = [["berhenti", "berhenti berlangganan"], ["nonaktif", "tidak aktif"], ["email_bermasalah", "email bermasalah"], ["tanpa_email", "tanpa email"], ["duplikat", "email ganda"]]
          .filter(([k]) => r[k]).map(([k, t]) => `${angka(r[k])} ${t}`);
        const kuota = gas && gas.kuota_sisa !== null && gas.kuota_sisa !== undefined ? gas.kuota_sisa : null;
        const pakaiKuota = K.mode === "milis" ? r.kirim : r.kirim;
        ganti(boxHitung, 
          h("div", { class: "hitung-angka" }, h("b", { text: angka(r.kirim) }), h("span", { text: K.mode === "milis" ? " milis tujuan" : " penerima akan dikirimi" })),
          lewati.length ? h("p", { class: "muted small", text: `Dilewati: ${lewati.join(" · ")}.` }) : null,
          r.contoh.length ? h("p", { class: "small" }, h("span", { class: "muted", text: "Contoh: " }), r.contoh.slice(0, 5).map((x) => x.nama || x.email).join(", "), r.kirim > 5 ? " …" : "") : null,
          r.bermasalah.length ? h("details", { class: "small" }, h("summary", { text: `Lihat ${r.email_bermasalah} email bermasalah` }),
            h("div", { class: "muted", text: r.bermasalah.map((x) => `${x.nama}: ${x.email}`).join(" · ") })) : null,
          K.mode !== "milis" && kuota !== null && pakaiKuota > kuota ? h("div", { class: "notice warn", style: { "margin-top": "8px" } },
            `Sisa kuota email hari ini ±${angka(kuota)}. ${angka(Math.max(0, kuota))} dikirim hari ini, sisanya otomatis dilanjutkan esok hari (antrean tidak hilang).`) : null);
        btnKirim.disabled = !r.kirim || !K.nl;
      } catch (e) { if (n === nomor) ganti(boxHitung, h("div", { class: "notice bad", text: pesanError(e) })); }
    }, 350);
    const muatPratinjau = async () => {
      ganti(boxPratinjau, );
      if (!K.nl) return;
      try {
        const n = await ambilHtml(K.nl);
        if (n.id !== K.nl) return;
        ganti(boxPratinjau, h("div", { class: "frame-box kecil" }, iframeEmail(htmlPratinjau(n.html), "360px")),
          h("p", { class: "muted small", style: { "margin-top": "6px" } }, n.personalisasi ? "Memakai sapaan nama — paling cocok dengan mode Personal." : "Tanpa sapaan nama.",
            " ", h("a", { href: `#/newsletter/${n.id}`, text: "Ubah newsletter" })));
      } catch (e) { ganti(boxPratinjau, h("div", { class: "notice bad", text: pesanError(e) })); }
    };
    const renderSasaran = async () => {
      if (K.mode === "milis") {
        ganti(boxSasaran, h("div", { class: "grid", style: { gap: "6px" } }, D.milis.filter((m) => m.aktif).map((m) => h("label", { class: "cek" },
          h("input", { type: "checkbox", checked: K.milis.includes(m.email), on: { change: (e) => { if (e.target.checked) K.milis.push(m.email); else K.milis.splice(K.milis.indexOf(m.email), 1); hitung(); } } }),
          h("span", null, h("b", { text: m.label }), h("span", { class: "muted", text: " · " + m.email })))),
          h("p", { class: "muted small", text: "Satu email dikirim ke alamat milis (Google Group); distribusi ke anggota dilakukan Google, tidak memakai kuota per penerima. Pastikan akun official adalah anggota/pengelola milis tersebut." })));
        hitung(); return;
      }
      const preset = (t, a1, a2) => h("button", { type: "button", class: "chip" + (K.ang1 === a1 && K.ang2 === a2 ? " active" : ""), text: t,
        on: { click: () => { K.ang1 = a1; K.ang2 = a2; renderSasaran(); } } });
      const rentang = (label, k1, k2) => h("div", { class: "field" }, h("label", { text: label }), h("div", { class: "rentang" },
        h("input", { class: "input", type: "number", min: 1940, max: 2100, value: K[k1], placeholder: "dari", on: { change: (e) => { K[k1] = e.target.value; renderSasaran(); } } }), h("span", { text: "–" }),
        h("input", { class: "input", type: "number", min: 1940, max: 2100, value: K[k2], placeholder: "sampai", on: { change: (e) => { K[k2] = e.target.value; renderSasaran(); } } })));
      let isi = [];
      if (K.kel === "alumni") {
        const rows = await kontak("alumni");
        isi = [h("div", { class: "tagbar cepat" }, h("span", { class: "label", text: "Cepat:" }),
          preset("Semua", "", ""), preset("Senior (< 1990)", "", "1989"), preset("Produktif (1990–2010)", "1990", "2010"), preset("Muda (> 2010)", "2011", "")),
          h("div", { class: "form-grid" }, rentang("Angkatan (tahun masuk)", "ang1", "ang2"), rentang("Tahun lulus", "lus1", "lus2")),
          multiPilih("Lokasi", lokasiOpsi(rows).map((l) => [l, l]), K.lok, hitung,
            h("label", { class: "cek" }, h("input", { type: "checkbox", checked: K.kosongLok, on: { change: (e) => { K.kosongLok = e.target.checked; hitung(); } } }), h("span", { text: "(lokasi belum diisi)" })))];
      } else if (K.kel === "mitra") {
        const rows = (await kontak("mitra")).filter((r) => r.kategori !== KOLEGA);
        const uniq = (k) => [...new Set(rows.map((r) => r[k]).filter(Boolean))].sort().map((x) => [x, x]);
        isi = [h("p", { class: "hint", text: "Kolega luar negeri tidak termasuk di sini; pilih kelompok “Kolega luar negeri” untuk mengirimi mereka." }),
          multiPilih("Kategori", uniq("kategori"), K.kat, hitung), multiPilih("Lingkup", [["Dalam Negeri", "Dalam Negeri"], ["Luar Negeri", "Luar Negeri"]], K.lin, hitung),
          multiPilih("Lokasi spesifik", uniq("lokasi"), K.lok, hitung), multiPilih("Rekomendasi program", uniq("program"), K.prog, hitung)];
      } else if (K.kel === "kolega") {
        const rows = (await kontak("mitra")).filter((r) => r.kategori === KOLEGA);
        isi = [rows.length ? multiPilih("Institusi / lokasi", lokasiOpsi(rows).map((l) => [l, l]), K.lok, hitung)
          : h("div", { class: "notice info", text: "Belum ada data berkategori Kolega Luar Negeri. Admin menambahkannya di Database → Non-alumni (Tambah atau Impor CSV)." })];
      } else if (K.kel === "pengguna") {
        const rows = await kontak("pengguna");
        isi = [multiPilih("Kelompok survei", [...new Set(rows.map((r) => r.kelompok).filter(Boolean))].sort().map((x) => [x, x]), K.segmen, hitung),
          h("div", { class: "form-grid", style: { "margin-top": "10px" } }, rentang("Angkatan alumni", "ang1", "ang2")), multiPilih("Lokasi", lokasiOpsi(rows).map((l) => [l, l]), K.lok, hitung)];
      } else if (K.kel === "internal") {
        isi = [h("div", { class: "grid", style: { gap: "6px" } }, [["dosen", "Dosen aktif"], ["tendik", "Tendik aktif"]].map(([k, t]) => h("label", { class: "cek" },
          h("input", { type: "checkbox", checked: K.jenis.includes(k), on: { change: (e) => { if (e.target.checked) K.jenis.push(k); else K.jenis.splice(K.jenis.indexOf(k), 1); hitung(); } } }), h("span", { text: t })))),
          h("p", { class: "muted small", text: "Diambil dari data orang MyDTGD (core), bukan sheet DosenTendik lama." })];
      } else {
        isi = [h("div", { class: "field" }, h("label", { text: "Alamat email (pisahkan dengan koma/baris baru, maks. 50)" }),
          h("textarea", { class: "input", rows: 4, value: K.manual, on: { input: (e) => { K.manual = e.target.value; hitung(); } } }))];
      }
      ganti(boxSasaran, fSel("Kelompok penerima", [["alumni", "Alumni"], ["mitra", "Non-alumni (mitra)"], ["kolega", "Kolega luar negeri"], ["pengguna", "Pengguna lulusan"],
        ["internal", "Internal DTGD (dosen/tendik)"], ["manual", "Daftar email manual"]], K.kel, (x) => { K.kel = x; K.lok = []; K.segmen = []; K.kat = []; K.lin = []; K.prog = []; K.kosongLok = false; K.ang1 = K.ang2 = K.lus1 = K.lus2 = ""; renderSasaran(); }), ...isi);
      hitung();
    };
    const radioMode = h("div", { class: "pilih-mode" }, [["personal", "Personal", "Satu email per penerima, dengan sapaan nama & tautan berhenti berlangganan pribadi. Memakai 1 kuota per penerima."],
      ["bcc", "BCC massal", `Per ${D.set ? D.set.ukuran_bcc : 50} penerima dalam satu email (BCC), tanpa nama. Lebih cepat; kuota tetap dihitung per penerima.`],
      ["milis", "Milis", "Ke Google Group departemen (dosen, tendik, mahasiswa, alumni). Instan, tanpa batas kuota per penerima."]].map(([k, t, d]) =>
      h("label", { class: "mode-opsi" + (K.mode === k ? " on" : "") }, h("input", { type: "radio", name: "mode", value: k, checked: K.mode === k, on: { change: () => {
        K.mode = k; radioMode.querySelectorAll(".mode-opsi").forEach((x) => x.classList.toggle("on", x.querySelector("input").checked)); renderSasaran();
      } } }), h("b", { text: t }), h("span", { class: "muted small", text: d }))));
    const inpJadwal = h("input", { class: "input", type: "datetime-local", value: K.jadwal, hidden: K.waktu !== "jadwal", on: { change: (e) => { K.jadwal = e.target.value; } } });
    const radioWaktu = h("div", { class: "radio-row" }, [["sekarang", "Kirim sekarang"], ["jadwal", "Jadwalkan"]].map(([k, t]) => h("label", null,
      h("input", { type: "radio", name: "waktu", value: k, checked: K.waktu === k, on: { change: () => { K.waktu = k; inpJadwal.hidden = k !== "jadwal"; } } }), h("span", { text: t }))));
    const selNl = h("select", { class: "input", on: { change: (e) => { K.nl = e.target.value; muatPratinjau(); hitung(); } } },
      h("option", { value: "", text: "— pilih newsletter —" }), nl.map((n) => h("option", { value: n.id, selected: n.id === K.nl, text: `${n.judul} · ${tglIndo(n.updated_at, true)}` })));
    const gasHidup = gas && gas.kontak_at && Date.now() - new Date(gas.kontak_at).getTime() < 3 * 3600 * 1000;
    tampil(pageHead("Broadcast", "Kirim broadcast", "Penerima dihitung di server dari filter; email yang berhenti berlangganan, tidak aktif, atau formatnya salah dilewati otomatis."),
      !gasHidup ? h("div", { class: "notice warn", style: { "margin-bottom": "14px" } }, gas && gas.token_ada
        ? `GAS pengirim terakhir melapor ${relatif(gas.kontak_at)}. Broadcast tetap masuk antrean dan terkirim begitu GAS berjalan lagi.`
        : "GAS pengirim belum dihubungkan (admin: Kelola → Pengirim). Broadcast tetap bisa dibuat dan akan terkirim setelah GAS aktif.") : null,
      h("div", { class: "kirim-grid" },
        h("div", null,
          h("div", { class: "card" }, h("h2", { text: "1 · Newsletter" }), selNl, boxPratinjau),
          h("div", { class: "card" }, h("h2", { text: "2 · Mode pengiriman" }), radioMode)),
        h("div", null,
          h("div", { class: "card" }, h("h2", { text: "3 · Penerima" }), boxSasaran),
          h("div", { class: "card" }, h("h2", { text: "4 · Waktu" }), radioWaktu, inpJadwal),
          h("div", { class: "card kirim-ringkas" }, boxHitung, h("div", { class: "actions", style: { "margin-top": "12px" } }, btnKirim)))));
    muatPratinjau();
    renderSasaran();
    btnKirim.onclick = async () => {
      if (!hasil || !hasil.kirim) return;
      let jadwal = null;
      if (K.waktu === "jadwal") {
        if (!K.jadwal) { toast("Pilih tanggal & jam jadwal.", "bad"); return; }
        jadwal = new Date(K.jadwal);
        if (Number.isNaN(jadwal.getTime()) || jadwal < new Date(Date.now() - 60000)) { toast("Jadwal harus di masa depan.", "bad"); return; }
      }
      const n = nl.find((x) => x.id === K.nl);
      const ok = await dialog({ title: "Kirim broadcast?", ok: jadwal ? "Jadwalkan" : "Kirim sekarang",
        isi: h("dl", { class: "kv", style: { "margin-top": "10px" } },
          h("dt", { text: "Newsletter" }), h("dd", { text: n ? n.judul : "—" }),
          h("dt", { text: "Mode" }), h("dd", { text: MODE[K.mode] }),
          h("dt", { text: "Penerima" }), h("dd", { text: `${angka(hasil.kirim)} — ${ringkasanK()}` }),
          h("dt", { text: "Waktu" }), h("dd", { text: jadwal ? waktuIndo(jadwal) : "Sekarang" })),
        catatan: n && n.personalisasi && K.mode !== "personal" ? "Newsletter ini memakai sapaan nama; pada mode BCC/milis sapaan menjadi “Bapak/Ibu”." : null });
      if (!ok) return;
      await sibuk(btnKirim, async () => {
        try {
          const r = await q(S().rpc("buat_broadcast", { p_newsletter: K.nl, p_mode: K.mode, p_sasaran: sasaranDariK(),
            p_jadwal: jadwal ? jadwal.toISOString() : null, p_ringkasan: ringkasanK() }));
          if (!jadwal) await pingGas(r.gas_url);
          toast(jadwal ? `Broadcast dijadwalkan untuk ${angka(r.jumlah)} penerima.` : `Broadcast ke ${angka(r.jumlah)} penerima masuk antrean pengiriman.`, "ok");
          location.hash = `#/riwayat?id=${r.id}`;
        } catch (e) { toast(pesanError(e), "bad"); }
      }, "Mengantrekan…");
    };
  }

  /* ================================================================ RIWAYAT (berhalaman di server) */
  const UI_RW = { cari: "", status: "", bulan: "", page: 1, size: 20 };
  function progres(r) {
    const tot = r.jumlah || (r.terkirim + r.gagal + r.antre + r.dibatalkan) || 0;
    if (r.status === "arsip") return h("span", { class: "small", text: r.status_lama || "—" });
    const w = (v) => (tot ? (v * 100) / tot + "%" : "0");
    return h("div", { class: "prog-bc", title: `Terkirim ${r.terkirim} · gagal ${r.gagal} · antre ${r.antre} · dibatalkan ${r.dibatalkan}` },
      h("div", { class: "prog-bar" }, h("i", { class: "ok", style: { width: w(r.terkirim) } }), h("i", { class: "bad", style: { width: w(r.gagal) } }),
        h("i", { class: "antre", style: { width: w(r.antre) } })),
      h("span", { class: "small" }, h("b", { text: angka(r.terkirim) }), ` / ${angka(tot)}`, r.gagal ? h("span", { class: "teks-bad", text: ` · ${r.gagal} gagal` }) : null,
        r.antre ? h("span", { class: "muted", text: ` · ${r.antre} antre` }) : null));
  }
  function tabelRiwayat(baris, ringkas) {
    return h("table", { class: "data" },
      h("thead", null, h("tr", null, h("th", { text: "Waktu" }), h("th", { text: "Subjek" }), ringkas ? null : h("th", { text: "Penerima" }),
        h("th", { text: "Progres" }), h("th", { text: "Status" }))),
      h("tbody", null, baris.map((r) => h("tr", { class: "click", tabindex: "0", on: { click: () => rincianBroadcast(r), keydown: (e) => { if (e.key === "Enter") rincianBroadcast(r); } } },
        h("td", { class: "nowrap" }, waktuIndo(r.status === "antre" && new Date(r.jadwal) > new Date() ? r.jadwal : r.created_at),
          r.status === "antre" && new Date(r.jadwal) > new Date() ? h("div", { class: "muted small", text: "terjadwal" }) : null),
        h("td", null, h("b", { text: r.subjek }), h("div", { class: "muted small", text: [r.mode ? MODE_PENDEK[r.mode] : null, r.pembuat].filter(Boolean).join(" · ") })),
        ringkas ? null : h("td", { class: "small", text: r.ringkasan || "—" }),
        h("td", null, progres(r)), h("td", null, statusBcBadge(r.status))))));
  }
  let timerRiwayat = null;
  async function halamanRiwayat(param) {
    renderNav("riwayat");
    const st = UI_RW;
    const host = h("div");
    const muat = async (diam) => {
      if (!diam) ganti(host, h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
      const r = await q(S().rpc("riwayat", { p_halaman: st.page, p_ukuran: st.size, p_cari: st.cari, p_status: st.status, p_bulan: st.bulan }));
      if (!host.isConnected) return;
      ganti(host, 
        r.baris.length ? h("div", { class: "card kartu-tabel" }, h("div", { class: "table-wrap" }, tabelRiwayat(r.baris, false)),
          pager(r.total, st, () => muat(false), [10, 20, 50, 100]))
          : h("div", { class: "empty" }, h("p", { class: "muted", text: "Tidak ada broadcast yang cocok." })));
      clearTimeout(timerRiwayat);
      if (r.baris.some((x) => x.status === "antre" || x.status === "dikirim")) timerRiwayat = setTimeout(() => { if (host.isConnected && !$("#dialogBesar").open) muat(true); }, 20000);
    };
    tampil(pageHead("Broadcast", "Riwayat & antrean", "Semua pengiriman, terbaru di atas. Klik baris untuk melihat penerima, mengirim ulang yang gagal, atau membatalkan antrean."),
      h("div", { class: "card toolbar-card" }, h("div", { class: "toolbar" },
        h("div", { class: "field grow" }, h("label", { text: "Cari subjek / sasaran" }), h("input", { class: "input", type: "search", value: st.cari,
          on: { change: (e) => { st.cari = e.target.value; st.page = 1; muat(); } } })),
        fSel("Status", [["", "Semua"], ["berjalan", "Berjalan / terjadwal"], ["selesai", "Selesai"], ["gagal", "Ada yang gagal"], ["dibatalkan", "Dibatalkan"], ["arsip", "Log lama"]],
          st.status, (v) => { st.status = v; st.page = 1; muat(); }),
        h("div", { class: "field" }, h("label", { text: "Bulan" }), h("input", { class: "input", type: "month", value: st.bulan,
          on: { change: (e) => { st.bulan = e.target.value; st.page = 1; muat(); } } })),
        h("div", { class: "actions aksi" }, h("button", { class: "btn btn-outline", type: "button", text: "Muat ulang", on: { click: () => muat() } })))),
      host);
    await muat();
    const id = param.get("id");
    if (id) {
      const r = (await q(S().rpc("riwayat", { p_halaman: 1, p_ukuran: 5 }))).baris.find((x) => x.id === id);
      if (r) rincianBroadcast(r);
    }
  }
  async function rincianBroadcast(r) {
    const st = { page: 1, size: 50, status: "", cari: "" };
    const tabel = h("div");
    const info = h("div");
    let data = null;
    const muatP = async () => {
      data = await q(S().rpc("rincian_broadcast", { p_id: r.id, p_halaman: st.page, p_ukuran: st.size, p_status: st.status, p_cari: st.cari }));
      ganti(tabel, 
        data.penerima.length ? h("div", { class: "table-wrap", style: { "max-height": "46vh" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", { text: "Penerima" }), h("th", { text: "Sumber" }), h("th", { text: "Status" }), h("th", { text: "Waktu / keterangan" }))),
          h("tbody", null, data.penerima.map((p) => h("tr", null, h("td", null, h("b", { text: p.nama || "—" }), h("div", { class: "muted small email", text: p.email })),
            h("td", { class: "small", text: p.sumber || "—" }),
            h("td", null, h("span", { class: "badge " + ({ terkirim: "ok", gagal: "bad", antre: "warn", proses: "warn", dibatalkan: "dim" }[p.status] || ""), text: p.status })),
            h("td", { class: "small", text: p.status === "gagal" ? p.galat || "Gagal" : waktuIndo(p.dikirim_at) })))))) :
          h("p", { class: "muted", style: { padding: "10px 0" }, text: r.status === "arsip" ? "Log lama tidak menyimpan daftar penerima per orang." : "Tidak ada penerima pada filter ini." }),
        pager(data.total, st, muatP, [50, 100, 200]));
    };
    const aksi = [];
    const bolehUbah = adm() || r.dibuat_oleh === me.id;
    if (bolehUbah && (r.status === "antre" || r.status === "dikirim")) aksi.push(h("button", { class: "btn btn-ghost danger-text", type: "button", text: "Batalkan sisa antrean", on: { click: async () => {
      if (!(await dialog({ title: "Batalkan broadcast?", body: `${r.antre} penerima yang belum dikirimi akan dibatalkan. Yang sudah terkirim tidak terpengaruh.`, ok: "Batalkan", danger: true }))) return;
      try { const x = await q(S().rpc("batalkan_broadcast", { p_id: r.id })); toast(`${x.dibatalkan} penerima dibatalkan.`, "ok"); ctl.tutup(true); route(); } catch (e) { toast(pesanError(e), "bad"); }
    } } }));
    if (bolehUbah && r.gagal && r.status !== "arsip") aksi.push(h("button", { class: "btn btn-outline", type: "button", text: `Kirim ulang ${r.gagal} yang gagal`, on: { click: async () => {
      try { const x = await q(S().rpc("kirim_ulang_gagal", { p_id: r.id })); await pingGas(x.gas_url); toast(`${x.diantrekan} penerima diantrekan ulang.`, "ok"); ctl.tutup(true); route(); }
      catch (e) { toast(pesanError(e), "bad"); }
    } } }));
    if ((r.status === "antre" || r.status === "dikirim") && D.set && D.set.gas_url) aksi.push(h("button", { class: "btn btn-outline", type: "button", text: "Proses sekarang", on: { click: async () => {
      await pingGas(); toast("GAS pengirim dibangunkan. Muat ulang dalam 1 menit untuk melihat progres.");
    } } }));
    if (r.ada_html) aksi.push(h("button", { class: "btn btn-primary", type: "button", on: { click: () => {
      bukaBesar(r.subjek, "Salinan yang dikirim", h("div", { class: "frame-box" }, iframeEmail(htmlPratinjau(data && data.html))), null);
    } } }, svg(IKON.mata, 16), "Lihat email"));
    ganti(info, h("dl", { class: "kv" },
      h("dt", { text: "Status" }), h("dd", null, statusBcBadge(r.status), r.status_lama ? h("span", { class: "small muted", text: " " + r.status_lama }) : null),
      h("dt", { text: "Mode" }), h("dd", { text: r.mode ? MODE[r.mode] : "—" }),
      h("dt", { text: "Sasaran" }), h("dd", { text: r.ringkasan || "—" }),
      h("dt", { text: "Dibuat" }), h("dd", { text: `${waktuIndo(r.created_at)}${r.pembuat ? " oleh " + r.pembuat : ""}` }),
      r.jadwal && new Date(r.jadwal) - new Date(r.created_at) > 120000 ? [h("dt", { text: "Jadwal" }), h("dd", { text: waktuIndo(r.jadwal) })] : null,
      r.selesai_at ? [h("dt", { text: "Selesai" }), h("dd", { text: waktuIndo(r.selesai_at) })] : null),
      r.status !== "arsip" ? h("div", { style: { margin: "12px 0" } }, progres(r)) : null);
    const filt = h("div", { class: "toolbar", style: { margin: "10px 0" } },
      fSel("Status penerima", [["", "Semua"], ["terkirim", "Terkirim"], ["gagal", "Gagal"], ["antre", "Antre/proses"], ["dibatalkan", "Dibatalkan"]], st.status, (v) => { st.status = v; st.page = 1; muatP(); }),
      h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", on: { change: (e) => { st.cari = e.target.value; st.page = 1; muatP(); } } })));
    const ctl = bukaBesar(r.subjek, "Rincian broadcast", h("div", null, info, r.status === "arsip" ? null : filt, tabel,
      r.jumlah_gagal_lama ? h("div", { class: "notice warn", style: { "margin-top": "10px" }, id: "gagalLama" }) : null), aksi.length ? aksi : null);
    try {
      await muatP();
      if (r.jumlah_gagal_lama) { const el = ctl.dlg.querySelector("#gagalLama"); if (el) el.textContent = `Email gagal (log lama, ${data.gagal_lama.length}): ${data.gagal_lama.join(", ")}`; }
    } catch (e) { ganti(tabel, h("div", { class: "notice bad", text: pesanError(e) })); }
  }

  /* ================================================================ KELOLA */
  async function kelola() {
    renderNav("kelola");
    if (!adm()) { location.hash = "#/"; return; }
    memuat();
    await Promise.all([muatReferensi(), statusGas()]);
    const g = D.gas || {}, s = D.set;
    const kartuGas = h("div", { class: "card" }, h("h2", { text: "Pengirim (GAS akun official)" }),
      h("dl", { class: "kv" },
        h("dt", { text: "Token" }), h("dd", { text: g.token_ada ? `Ada · dibuat ${waktuIndo(g.token_dibuat_at)}${g.token_dibuat_oleh ? " oleh " + g.token_dibuat_oleh : ""}` : "Belum dibuat" }),
        h("dt", { text: "Kontak terakhir" }), h("dd", { text: g.kontak_at ? `${waktuIndo(g.kontak_at)} (${relatif(g.kontak_at)})` : "Belum pernah" }),
        h("dt", { text: "Sisa kuota hari ini" }), h("dd", { text: g.kuota_sisa !== null && g.kuota_sisa !== undefined ? angka(g.kuota_sisa) : "—" }),
        h("dt", { text: "Versi GAS" }), h("dd", { text: g.versi || "—" }),
        g.galat ? [h("dt", { text: "Galat terakhir" }), h("dd", { class: "teks-bad", text: g.galat })] : null),
      sup() ? h("div", { class: "actions", style: { "margin-top": "12px" } }, h("button", { class: "btn btn-outline", type: "button", text: g.token_ada ? "Buat token baru (ganti)" : "Buat token GAS",
        on: { click: async () => {
          if (g.token_ada && !(await dialog({ title: "Ganti token?", body: "Token lama langsung tidak berlaku. GAS harus diperbarui dengan token baru di Script Properties (SIGMA_TOKEN).", ok: "Ganti", danger: true }))) return;
          try {
            const t = await q(S().rpc("buat_token_gas"));
            await dialog({ title: "Token GAS SIGMA", ok: "Sudah saya salin", isi: h("div", null,
              h("p", { class: "small", style: { "margin-top": "8px" }, text: "Salin ke GAS SIGMA Pengirim → Project Settings → Script Properties → SIGMA_TOKEN. Token hanya ditampilkan sekali." }),
              h("input", { class: "input mono", readonly: true, value: t, on: { focus: (e) => e.target.select() } })) });
            route();
          } catch (e) { toast(pesanError(e), "bad"); }
        } } })) : null);
    const v = { ...s };
    const f = (label, k, attr = {}) => h("div", { class: "field " + (attr.cls || "") }, h("label", { text: label }),
      h("input", { class: "input", value: v[k] === null || v[k] === undefined ? "" : String(v[k]), type: attr.type || "text", readonly: !sup(),
        on: { input: (e) => { v[k] = e.target.value; } } }), attr.hint ? h("div", { class: "hint", text: attr.hint }) : null);
    const btnSet = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan pengaturan");
    btnSet.onclick = () => sibuk(btnSet, async () => {
      try { D.set = await q(S().rpc("simpan_pengaturan", { p: v })); toast("Pengaturan tersimpan.", "ok"); } catch (e) { toast(pesanError(e), "bad"); }
    });
    const kartuSet = h("div", { class: "card" }, h("h2", { text: "Pengaturan pengirim" }),
      h("div", { class: "form-grid" },
        f("URL publik folder SIGMA", "url_publik", { cls: "span-all", hint: "Dipakai untuk gambar template & halaman berhenti berlangganan di email. Contoh: https://sms.ft.ugm.ac.id/dtgd/sigma/" }),
        f("URL web app GAS pengirim", "gas_url", { cls: "span-all", hint: "https://script.google.com/macros/s/…/exec — untuk tombol “Kirim sekarang” & unggah gambar." }),
        f("Nama pengirim", "nama_pengirim"), f("Balas ke (reply-to)", "balas_ke", { type: "email" }),
        f("Alamat “To” mode BCC", "alamat_to", { type: "email" }), f("Penerima per email BCC", "ukuran_bcc", { type: "number" })),
      sup() ? h("div", { class: "actions", style: { "margin-top": "12px" } }, btnSet) : h("p", { class: "muted small", style: { "margin-top": "8px" }, text: "Hanya superadmin yang dapat mengubah." }));
    const kartuMilis = h("div", { class: "card" }, h("h2", { text: "Milis (Google Group)" }),
      h("div", { class: "blist" }, D.milis.map((m) => h("div", { class: "split" }, h("span", null, h("b", { text: m.label }), h("span", { class: "muted small", text: " · " + m.email }),
        m.aktif ? null : h("span", { class: "badge dim", text: "nonaktif" })),
        h("span", { class: "actions" },
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: m.aktif ? "Nonaktifkan" : "Aktifkan", on: { click: async () => {
            try { await q(S().rpc("simpan_milis", { p_email: m.email, p_label: m.label, p_urutan: m.urutan, p_aktif: !m.aktif })); route(); } catch (e) { toast(pesanError(e), "bad"); }
          } } }),
          h("button", { class: "btn btn-sm btn-ghost danger-text", type: "button", text: "Hapus", on: { click: async () => {
            if (!(await dialog({ title: "Hapus milis?", body: m.email, ok: "Hapus", danger: true }))) return;
            try { await q(S().rpc("hapus_milis", { p_email: m.email })); route(); } catch (e) { toast(pesanError(e), "bad"); }
          } } }))))),
      h("div", { class: "actions", style: { "margin-top": "12px" } }, h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Tambah milis", on: { click: async () => {
        const e = h("input", { class: "input", type: "email", placeholder: "nama.grup@ugm.ac.id" }), l = h("input", { class: "input", placeholder: "Label, mis. Alumni S2" });
        if (!(await dialog({ title: "Tambah milis", ok: "Simpan", isi: h("div", { class: "grid", style: { gap: "8px", "margin-top": "8px" } }, e, l) }))) return;
        try { await q(S().rpc("simpan_milis", { p_email: e.value, p_label: l.value, p_urutan: 50, p_aktif: true })); route(); } catch (x) { toast(pesanError(x), "bad"); }
      } } })));
    const kartuAkses = h("div", { class: "card" }, h("h2", { text: "Hak akses" }), h("dl", { class: "kv" },
      h("dt", { text: "Admin" }), h("dd", { text: "Superadmin (Calvin). Admin lain dapat ditambahkan lewat core.akses (aplikasi sigma, level admin)." }),
      h("dt", { text: "Pengirim" }), h("dd", { text: "Level pengguna di core.akses (aplikasi sigma): melihat data, membuat newsletter, mengirim broadcast, melihat riwayat. Awal: 6 THL + Cecep + Hilmiyati + akun official (dari Autentifikasi SIGMA lama)." }),
      h("dt", { text: "Unduh CSV data" }), h("dd", { text: "Admin saja (data pribadi alumni)." }),
      h("dt", { text: "Berhenti berlangganan" }), h("dd", { text: "Penerima sendiri (tautan di email / formulir publik berhenti.html) atau admin." })));
    tampil(pageHead("Admin", "Kelola SIGMA", "Pengirim GAS, pengaturan email, milis, dan ringkasan hak akses."),
      h("div", { class: "grid dua-kolom" }, kartuGas, kartuSet, kartuMilis, kartuAkses));
  }

  /* ================================================================ RUTE & BOOT */
  let hashSebelum = location.hash;
  async function route() {
    if (penjagaKeluar) {
      const boleh = await penjagaKeluar();
      if (!boleh) { history.replaceState(null, "", hashSebelum); return; }
      penjagaKeluar = null; window.onbeforeunload = null;
    }
    hashSebelum = location.hash;
    clearTimeout(timerRiwayat);
    const raw = location.hash.replace(/^#\/?/, "");
    const [jalur, qs] = raw.split("?");
    const seg = jalur.split("/").filter(Boolean);
    const param = new URLSearchParams(qs || "");
    document.title = "SIGMA — Broadcast & Survei · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    $("#dialogBesar").replaceChildren();
    try {
      if (!seg.length || seg[0] === "beranda") return await beranda();
      if (seg[0] === "data") return await halamanData(seg[1] || "alumni", param);
      if (seg[0] === "newsletter") {
        if (!seg[1]) return await halamanNewsletter();
        return await penyusun(seg[1] === "baru" ? null : seg[1], param);
      }
      if (seg[0] === "kirim") return await halamanKirim(seg[1] || null);
      if (seg[0] === "riwayat") return await halamanRiwayat(param);
      if (seg[0] === "kelola") return await kelola();
      location.hash = "#/";
    } catch (e) {
      halamanError("Terjadi kesalahan", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
  }

  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !window.MyDTGD.db) return halamanError("Modul tidak termuat", "Periksa koneksi internet lalu muat ulang halaman.");
    DB = MyDTGD.db;
    const session = await MyDTGD.wajibMasuk();
    try { me = await q(S().rpc("saya")); }
    catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} belum terdaftar untuk SIGMA. SIGMA dipakai admin dan pengirim broadcast (THL) Departemen Teknik Geodesi; hubungi admin bila Anda memerlukan akses.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try { mode = me.admin && sessionStorage.getItem("sigma.tampilan") === "pengguna" ? "pengguna" : null; } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatPengguna").onclick = () => gantiMode("pengguna");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat SIGMA…");
    try { await muatReferensi(); }
    catch (e) {
      return halamanError("Tidak dapat memuat SIGMA", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sigma/")); });
    window.addEventListener("hashchange", () => route());
    route();
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
