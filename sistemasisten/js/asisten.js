/* ==========================================================================
   Sistem Asisten v2 — pendaftaran, seleksi, logbook & reviu asisten praktikum/tutor · logbook THL · tracker media
   Departemen Teknik Geodesi FT UGM
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk) — login tunggal (SSO).
     Peran (dosen / mahasiswa / THL / admin / pemantau THL / tim media) dibaca dari database (rpc saya), jadi
     halaman login tiga tombol (dosen/asisten/THL) di versi lama tidak diperlukan lagi.
   * Data dari Supabase schema `sistemasisten` (RLS tanpa akses tabel; semua lewat RPC yang memeriksa hak di database):
     aturan maks. 2 mata kuliah, jadwal bentrok, kuota, logbook tanpa backdate, tolak otomatis saat periode ditutup.
   * Mahasiswa yang tidak terpilih tidak bisa membuka Sistem Asisten setelah periode pendaftaran ditutup (SweetAlert).
   * THL: presensi datang/pulang berbasis lokasi (GPS dibaca browser, diperiksa di database; jam = waktu server). Logbook THL
     terbentuk saat presensi pulang, jadi tidak bisa diisi mundur. Koreksi hanya oleh pemantau THL (Monitor THL).
   * Laporan .docx memakai template lama (template/*.docx) + docxtemplater; daftar hadir THL PDF + tanda tangan digital.
     Pustaka di js/vendor (dimuat hanya saat dibutuhkan).
   * DOM dibangun dengan textContent (tanpa innerHTML dari data) — aman dari XSS.
   ========================================================================== */
(function () {
  "use strict";

  /* ------------------------------------------------------------------ util (sama dengan SIGMA v2) */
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
      h("span", null, `Menampilkan ${awal}–${Math.min(total, st.page * st.size)} dari ${total}`, " · ",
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
  function kolom(kat, seri, nilai, { grouped = false, label = "Grafik", lebar: lebarKat = null } = {}) {
    const n = Math.max(1, kat.length);
    const W = Math.max(760, n * (lebarKat || (grouped ? 96 : 46))), H = 250, L = 34, B = 34, T = 16;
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

  /* ================================================================ SISTEM ASISTEN — state & data */
  let DB = null, me = null, ref = null, mode = null;          // mode "dosen" = pratinjau tampilan dosen oleh admin
  const S = () => DB.schema("sistemasisten");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const TULIS_PRATINJAU = new Set(["daftar", "ubah_pendaftaran", "batal_pendaftaran", "simpan_logbook", "hapus_logbook",
    "simpan_logbook_thl", "hapus_logbook_thl", "simpan_profil_thl", "presensi_datang", "presensi_pulang"]);
  /** Pratinjau asisten/THL hanya mengubah tampilan: aksi tulis tidak dikirim ke server. */
  const rpc = (fn, args) => (pratinjau() && TULIS_PRATINJAU.has(fn)
    ? Promise.reject(new Error("Mode pratinjau: tombol hanya untuk melihat alur, tidak ada data yang disimpan."))
    : q(S().rpc(fn, args || {})));
  /** replaceChildren tanpa menulis "null"/"false" untuk anak bersyarat. */
  const ganti = (el, ...k) => el.replaceChildren(...k.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
  let penjagaKeluar = null;

  const adm = () => !!(me && me.admin) && !mode;
  const sup = () => !!(me && me.superadmin) && !mode;
  const pratinjau = () => mode === "asisten" || mode === "thl";
  const dosenMenu = () => !!me && (mode ? mode === "dosen" : !!(me.dosen || me.admin));
  const mhs = () => !!(me && me.mahasiswa);
  const stM = () => (me && me.status_mhs) || {};
  const mhsMenu = () => (mode ? mode === "asisten" : mhs() && !!stM().boleh_masuk);
  const asisten = () => (mode ? mode === "asisten" : mhs() && !!stM().asisten);
  const thl = () => !!me && (mode ? mode === "thl" : !!me.thl);
  const pemantau = () => !!(me && me.pemantau_thl) && (!mode || !me.admin);
  const media = () => !!(me && me.media) && (!mode || (mode === "dosen" && !me.admin));
  const timMedia = () => !!(me && me.tim_media);
  const periodeAktif = () => (me && me.periode) || null;
  const buka = () => !!(periodeAktif() && periodeAktif().pendaftaran === "buka");
  const hariIniDb = () => (me && me.hari_ini) || hariIni();

  const NILAI = ["A", "A-", "A/B", "B+", "B"];
  const HARI = ["Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];
  const ST = { diterima: ["Diterima", "ok"], menunggu: ["Menunggu keputusan", "warn"], ditolak: ["Tidak diterima", "bad"] };
  const stBadge = (s) => h("span", { class: "badge " + (ST[s] || ["", ""])[1], text: (ST[s] || [s])[0] });
  const jadwal = (k) => (k.hari ? k.hari + (k.jam_mulai ? `, ${k.jam_mulai}–${k.jam_selesai}` : "") : k.jam_mulai ? `${k.jam_mulai}–${k.jam_selesai}` : "Jadwal menyesuaikan");
  const namaDosen = (arr) => (arr || []).map((d) => (typeof d === "string" ? d : d.nama)).filter(Boolean);
  const kodeDosen = (arr) => (arr || []).map((d) => d.kode || "").filter(Boolean).join(", ");
  const waUrl = (hp) => (hp ? "https://wa.me/62" + String(hp).replace(/^0/, "") : null);
  const IK = Object.assign({}, IKON, {
    buku: "M4 19.5A2.5 2.5 0 0 1 6.5 17H20|M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z",
    orang: "M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2|M9 3a4 4 0 1 1 0 8 4 4 0 0 1 0-8z|M23 21v-2a4 4 0 0 0-3-3.87|M16 3.13a4 4 0 0 1 0 7.75",
    jurnal: "M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z|M14 2v6h6|M8 13h8|M8 17h8|M8 9h2",
    centang: "M20 6L9 17l-5-5", silang: "M18 6L6 18|M6 6l12 12", jam: "M12 2a10 10 0 1 1 0 20 10 10 0 0 1 0-20z|M12 6v6l4 2",
    wa: "M21 11.5a8.4 8.4 0 0 1-12.3 7.4L3 21l2.1-5.6A8.4 8.4 0 1 1 21 11.5z", ulang: "M1 4v6h6|M3.5 15a9 9 0 1 0 2.1-9.4L1 10",
    lokasi: "M12 21s7-6.2 7-11a7 7 0 0 0-14 0c0 4.8 7 11 7 11z|M12 7.5a2.5 2.5 0 1 1 0 5 2.5 2.5 0 0 1 0-5z",
    kanban: "M3 3h6v18H3z|M10 3h5v12h-5z|M16 3h5v8h-5z", tutup: "M5 11h14v10H5z|M8 11V7a4 4 0 0 1 8 0v4", bukaKunci: "M5 11h14v10H5z|M8 11V7a4 4 0 0 1 7.9-1",
  });

  async function muatReferensi() { ref = await rpc("referensi"); return ref; }
  const dosenOpsi = () => (ref ? ref.dosen : []);
  const namaPeriode = (id) => ((ref && ref.periode.find((p) => p.id === id)) || {}).nama || "";
  function pilihPeriode(param) {
    const id = param && param.get("p");
    if (id && ref.periode.some((p) => p.id === id)) return id;
    return periodeAktif() ? periodeAktif().id : (ref.periode[0] || {}).id || null;
  }
  function fPeriode(pid, ke) {
    return fSel("Periode", ref.periode.map((p) => [p.id, p.nama + (p.aktif ? " (aktif)" : "")]), pid, (v) => { location.hash = `${ke}?p=${v}`; });
  }
  function hero(judul, teks, aksi, meta) {
    return h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("div", { class: "eyebrow", text: "Sistem Asisten · MyDTGD" }), h("h1", { text: judul }), h("p", { text: teks }),
      aksi && aksi.length ? h("div", { class: "actions" }, aksi) : null,
      meta && meta.length ? h("div", { class: "hero-meta" }, meta) : null);
  }
  function stat(label, nilai, sub, warna, onClick) {
    return h(onClick ? "button" : "div", { class: "stat", type: onClick ? "button" : null, style: { "--accent": warna || "var(--blue-500)" }, on: onClick ? { click: onClick } : null },
      h("span", { text: label }), h("b", { text: nilai }), sub ? h("small", { text: sub }) : null);
  }
  const periodeBadge = () => {
    const p = periodeAktif();
    if (!p) return h("span", { class: "badge", text: "Belum ada periode aktif" });
    return h("span", { class: "badge " + (p.pendaftaran === "buka" ? "gold" : ""), text: `${p.nama} · pendaftaran ${p.pendaftaran === "buka" ? "DIBUKA" : "ditutup"}` });
  };
  const linkBtn = (href, teks, ikon, cls = "btn btn-sm btn-outline") => {
    const u = urlAman(href);
    return u ? h("a", { class: cls, href: u, target: "_blank", rel: "noopener noreferrer" }, ikon ? svg(ikon, 15) : null, teks) : null;
  };
  /** Pesan galat dari RPC; "periode ditutup" → SweetAlert lalu muat ulang profil. */
  async function galat(e) {
    const m = pesanError(e);
    if (/Periode pendaftaran asisten sudah ditutup/i.test(m)) {
      await swal({ icon: "warning", title: "Pendaftaran ditutup", text: "Periode pendaftaran asisten sudah ditutup oleh admin." });
      try { me = await rpc("saya"); } catch (_) { /* abaikan */ }
      renderNav(""); route();
      return;
    }
    toast(m, "bad");
  }
  /** SweetAlert di atas <dialog> modal: popup ditempelkan ke dialog yang sedang terbuka (top layer). */
  function swalFire(opsi) {
    const d = [...document.querySelectorAll("dialog[open]")].pop();
    return window.Swal.fire(Object.assign(d ? { target: d } : {}, opsi));
  }
  function swal(opsi) {
    if (window.Swal) return swalFire(Object.assign({ confirmButtonColor: "#1b5fd1", confirmButtonText: "Mengerti" }, opsi));
    return dialog({ title: opsi.title, body: opsi.text, ok: opsi.confirmButtonText || "OK" });
  }

  /* ----------------------------------------------------------- navigasi & pengguna */
  function renderNav(aktif) {
    const it = [["#/", "Beranda", "beranda"]];
    if (dosenMenu()) it.push(["#/mk", "Daftar MK", "mk"], ["#/pendaftar", "Pendaftar", "pendaftar"]);
    if (dosenMenu() || eksOk()) it.push(["#/monitor", "Monitor Asisten", "monitor"]);
    if (mhsMenu() && !dosenMenu()) {
      it.push(["#/lowongan", "Daftar Asisten", "lowongan"], ["#/status", "Status Pendaftaran", "status"]);
      if (asisten()) it.push(["#/logbook", "Logbook Asisten", "logbook"]);
    }
    if (thl()) it.push(["#/thl", "Presensi THL", "thl"]);
    if (pemantau()) it.push(["#/monitor-thl", "Monitor THL", "monthl"]);
    if (media()) it.push(["#/media", "Tracker Media", "media"]);
    if (adm()) it.push(["#/kelola", "Kelola", "kelola", "Admin"]);
    $("#mainNav").replaceChildren(...it.map(([u, t, k, pill]) => h("a", { href: u, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null },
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
    if (me.superadmin) chips.push(["Superadmin", "gold"]); else if (me.admin) chips.push(["Admin Sistem Asisten", "gold"]);
    if (me.dosen) chips.push(["Dosen" + (me.kode_dosen ? " · " + me.kode_dosen : ""), ""]);
    if (me.mahasiswa) chips.push([asisten() ? "Asisten" : "Mahasiswa", ""]);
    if (me.thl) chips.push([me.tim_media ? "THL · Tim Media" : "THL", ""]);
    if (me.pemantau_thl && !me.admin) chips.push(["Pemantau THL", ""]);
    if (me.eksekutif && me.jabatan && !me.superadmin) chips.push([me.jabatan, "gold"]);
    $("#userRoles").replaceChildren(...chips.map(([t, c]) => h("span", { class: "badge " + c, text: t })));
    const trig = $("#userTrigger"), dd = $("#userDropdown");
    trig.onclick = (e) => { e.stopPropagation(); dd.hidden = !dd.hidden; trig.setAttribute("aria-expanded", String(!dd.hidden)); };
    document.addEventListener("click", (e) => { if (!dd.hidden && !dd.contains(e.target)) { dd.hidden = true; trig.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").onclick = async () => {
      try { sessionStorage.clear(); } catch (_) { /* abaikan */ }
      await MyDTGD.keluar();
      location.replace(MyDTGD.PORTAL);
    };
  }
  const MODE_TEKS = {
    dosen: ["tampilan dosen", "Hanya kelas yang Anda ampu yang tampil; menu Kelola disembunyikan."],
    asisten: ["tampilan mahasiswa/asisten", "Menu Daftar Asisten, Status, dan Logbook seperti yang dilihat mahasiswa. Logbook berisi contoh rekaan; tidak ada yang tersimpan."],
    thl: ["tampilan THL", "Menu Presensi THL seperti yang dilihat THL. Presensi, pekerjaan & logbook berisi contoh rekaan; tidak ada yang tersimpan."],
  };
  function terapkanMode() {
    const a = !!(me && me.admin);
    $("#btnLihatDosen").hidden = !(a && me.dosen) || mode === "dosen";
    $("#btnLihatAsisten").hidden = !a || mode === "asisten";
    $("#btnLihatThl").hidden = !a || mode === "thl";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    if (mode) $("#modeBannerTeks").replaceChildren(h("span", null, h("strong", { text: `Mode pratinjau: ${MODE_TEKS[mode][0]}. ` }),
      MODE_TEKS[mode][1] + " Hak akses akun Anda tidak berubah."));
  }
  function gantiMode(m) {
    mode = m && me.admin ? m : null;
    try { mode ? sessionStorage.setItem("sa.tampilan", mode) : sessionStorage.removeItem("sa.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? `Pratinjau ${MODE_TEKS[mode][0]} aktif.` : "Kembali ke tampilan admin.");
    if (location.hash !== "#/") location.hash = "#/"; else route();
  }

  /* ================================================================ BERANDA */
  async function beranda() {
    renderNav("beranda");
    memuat();
    const r = await rpc("ringkasan");
    const p = periodeAktif();
    const nama = (me.nama_gelar || me.nama || "").trim();
    const aksi = [], kartu = [];
    let teks = "Pendaftaran, seleksi, logbook, dan reviu asisten praktikum & tutor, serta logbook THL Departemen Teknik Geodesi.";
    if (dosenMenu()) {
      aksi.push(h("a", { class: "btn btn-gold", href: "#/mk" }, svg(IK.tambah, 16), "Ajukan kebutuhan asisten"),
        h("a", { class: "btn btn-outline", href: "#/pendaftar" }, "Lihat pendaftar"));
    } else if (mhsMenu()) {
      if (buka()) aksi.push(h("a", { class: "btn btn-gold", href: "#/lowongan" }, svg(IK.pena, 16), "Daftar jadi asisten"));
      if (asisten()) aksi.push(h("a", { class: buka() ? "btn btn-outline" : "btn btn-gold", href: "#/logbook" }, svg(IK.jurnal, 16), "Isi logbook asisten"));
      aksi.push(h("a", { class: "btn btn-outline", href: "#/status" }, "Status pendaftaran"));
    }
    if (thl() && !dosenMenu()) {
      aksi.forEach((b) => { if (b.classList.contains("btn-gold")) b.className = "btn btn-outline"; });   // satu tombol utama saja
      aksi.unshift(h("a", { class: "btn btn-gold", href: "#/thl" }, svg(IK.lokasi, 16), "Presensi THL"));
    }
    if (media()) aksi.push(h("a", { class: "btn btn-outline", href: "#/media" }, "Tracker Media"));
    if (eksOk()) aksi.push(h("a", { class: "btn btn-outline", href: "#/monitor?tab=eksekutif" }, svg(IK.kanban, 16), "Dashboard Eksekutif"));

    const stats = [];
    if (adm()) {
      stats.push(stat("Kelas membuka asisten", angka(r.kelas), `${angka(r.mk)} mata kuliah · kuota ${angka(r.kuota)}`, "var(--blue-500)", () => { location.hash = "#/mk"; }),
        stat("Pendaftar", angka(r.pendaftar), `${angka(r.menunggu)} menunggu keputusan`, "var(--gold-500)", () => { location.hash = "#/pendaftar"; }),
        stat("Asisten diterima", angka(r.diterima), r.kuota ? `${Math.round((r.diterima / r.kuota) * 100)}% dari kuota` : "", "var(--green-600)", () => { location.hash = "#/monitor"; }),
        stat("Logbook 7 hari terakhir", angka(r.logbook_minggu_ini), "entri dari semua asisten", "#7c3aed"));
    } else if (dosenMenu() && r.saya) {
      stats.push(stat("Kelas yang Anda ampu", angka(r.saya.kelas), "membuka asisten/tutor", "var(--blue-500)", () => { location.hash = "#/mk"; }),
        stat("Menunggu keputusan", angka(r.saya.menunggu), "pendaftar di kelas Anda", "var(--gold-500)", () => { location.hash = "#/pendaftar"; }),
        stat("Asisten Anda", angka(r.saya.asisten), "diterima periode ini", "var(--green-600)", () => { location.hash = "#/monitor"; }),
        stat("Belum direviu", angka(r.saya.tanpa_reviu), "reviu di akhir semester", "#7c3aed", () => { location.hash = "#/monitor"; }));
    } else if (mhsMenu()) {
      const s = stM();
      stats.push(stat("Diterima", angka(s.diterima), s.diterima ? "Selamat! Isi logbook tiap pertemuan" : "periode " + (s.periode || "-"), "var(--green-600)"),
        stat("Menunggu keputusan", angka(s.menunggu), "oleh dosen pengampu", "var(--gold-500)"),
        stat("Tidak diterima", angka(s.ditolak), "periode ini", "var(--red-600)"),
        stat("Kelas membuka asisten", angka(r.kelas), `${angka(r.mk)} mata kuliah`, "var(--blue-500)", buka() ? () => { location.hash = "#/lowongan"; } : null));
    }
    if (mhsMenu()) {
      if (buka()) kartu.push(h("div", { class: "notice info" }, h("span", null, h("strong", { text: "Pendaftaran asisten dibuka. " }),
        `Anda boleh mendaftar di maksimal ${ref.pengaturan.maks_mk} mata kuliah berbeda (beberapa kelas pada mata kuliah yang sama dihitung satu). `,
        "Pendaftaran bisa diubah atau dibatalkan selama belum diputuskan dosen. ", linkBtn(ref.pengaturan.ketentuan_url, "Ketentuan & kewajiban asisten", IK.buka, "linkbtn"))));
      else kartu.push(h("div", { class: "notice warn" }, h("span", null, h("strong", { text: "Pendaftaran asisten ditutup. " }),
        asisten() ? "Anda tercatat sebagai asisten — isi logbook pada hari pertemuan (logbook tidak bisa diisi mundur)." : "Hasil seleksi dapat dilihat di Status Pendaftaran.")));
    }
    if (mhs() && !mhsMenu() && thl()) kartu.push(h("div", { class: "notice warn", text: "Periode pendaftaran asisten sudah ditutup; menu asisten tidak tersedia untuk akun Anda." }));

    let perMk = null;
    if (adm() && r.per_mk && r.per_mk.length) {
      perMk = h("div", null, sectionHead(`Rekap per mata kuliah · ${p ? p.nama : ""}`),
        h("div", { class: "card table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Mata kuliah", "Kelas", "Kuota", "Diterima", "Menunggu", "Ditolak", "Keterisian"].map((t, i) => h("th", { class: i ? "num" : null, text: t })))),
          h("tbody", null, r.per_mk.map((x) => h("tr", null, h("td", null, h("b", { text: x.nama_mk }), h("div", { class: "muted small", text: x.kode_mk })),
            h("td", { class: "num", text: x.kelas }), h("td", { class: "num", text: x.kuota }), h("td", { class: "num", text: x.diterima }),
            h("td", { class: "num", text: x.menunggu }), h("td", { class: "num", text: x.ditolak }),
            h("td", { class: "num" }, h("div", { class: "prog" }, h("i", { class: x.diterima >= x.kuota ? "ok" : null, style: { width: Math.min(100, x.kuota ? (x.diterima * 100) / x.kuota : 0) + "%" } })))))))));
    }
    const sapa = `Selamat datang, ${(me.nama || nama).trim().split(/\s+/)[0]}`;   // seragam dengan aplikasi MyDTGD lain
    tampil(hero(sapa, teks, aksi, [periodeBadge()]), kartu.length ? h("div", { class: "stack" }, kartu) : null,
      stats.length ? h("div", { class: "stats" }, stats) : null, perMk);
  }

  /* ================================================================ DAFTAR MK (kebutuhan asisten) */
  async function halamanMk(param) {
    renderNav("mk");
    if (!dosenMenu()) { location.hash = "#/"; return; }
    memuat();
    const pid = pilihPeriode(param);
    const rows = await rpc("daftar_kelas", { p_periode: pid });
    const pAktif = periodeAktif() && pid === periodeAktif().id;
    const st = { cari: "", keb: "", saya: !adm(), page: 1, size: 20 };
    const isi = h("div");
    const gambar = () => {
      const c = st.cari.toLowerCase();
      const f = rows.filter((k) => (!st.keb || k.kebutuhan === st.keb) && (!st.saya || k.pengampu)
        && (!c || `${k.nama_mk} ${k.kode_mk} ${k.kelas} ${namaDosen(k.dosen).join(" ")} ${kodeDosen(k.dosen)}`.toLowerCase().includes(c)));
      const tb = h("tbody", null, potong(f, st).map((k) => h("tr", null,
        h("td", null, h("b", { text: k.nama_mk }), h("div", { class: "muted small", text: `${k.kode_mk}${k.sks ? " · " + k.sks + " SKS" : ""}` }),
          !k.mk_siporto ? h("span", { class: "badge dim", title: "MK kelas ini tidak ditemukan di penawaran SIPORTO semester ini", text: "Belum terhubung SIPORTO" }) : null),
        h("td", null, h("span", { class: "badge " + (k.kebutuhan === "Tutor" ? "gold" : ""), text: k.kebutuhan })),
        h("td", { class: "nowrap" }, h("b", { text: k.kelas })),
        h("td", { class: "nowrap small", text: jadwal(k) }),
        h("td", { class: "small" }, namaDosen(k.dosen).map((n, i) => h("div", { class: i ? "muted" : null, text: `${i + 1}. ${n}` })),
          !k.dosen.length ? h("span", { class: "badge bad", text: "Belum ada pengampu" }) : null),
        h("td", { class: "num", text: k.kuota_kelas ?? "—" }),
        h("td", { class: "num" }, h("b", { text: `${k.diterima}/${k.kuota_asisten}` }), h("div", { class: "muted small", text: `${k.pendaftar} pendaftar` })),
        h("td", null, h("span", { class: "badge " + (k.status === "dibuka" ? "ok" : "dim"), text: k.status === "dibuka" ? "Dibuka" : "Ditutup" })),
        h("td", { class: "row-actions" }, k.bisa_kelola && (pAktif || adm()) ? [
          h("button", { class: "ibtn", type: "button", title: "Ubah", "aria-label": "Ubah kelas", on: { click: () => formKelas(k, pid) } }, svg(IK.pena, 16)),
          h("button", { class: "ibtn danger", type: "button", title: "Hapus", "aria-label": "Hapus kelas", on: { click: async () => {
            if (!(await dialog({ title: "Hapus kelas?", body: `${k.nama_mk} kelas ${k.kelas}`, ok: "Hapus", danger: true }))) return;
            try { await rpc("hapus_kelas", { p_id: k.id }); toast("Kelas dihapus.", "ok"); route(); } catch (e) { galat(e); }
          } } }, svg(IK.hapus, 16))] : null))));
      ganti(isi, f.length ? [h("div", { class: "card table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Mata kuliah", "Kebutuhan", "Kelas", "Jadwal", "Dosen pengampu", "Kuota kelas", "Asisten", "Lowongan", ""].map((t, i) =>
          h("th", { class: i === 5 || i === 6 ? "num" : null, text: t })))), tb)), pager(f.length, st, gambar)]
        : h("div", { class: "empty" }, h("h2", { text: st.saya ? "Belum ada kelas yang Anda ampu" : "Belum ada kelas" }),
          h("p", { class: "muted", text: pAktif ? "Ajukan kebutuhan asisten/tutor untuk mata kuliah yang Anda ampu." : "Tidak ada data pada periode ini." })));
    };
    const tb = h("div", { class: "filters" },
      fPeriode(pid, "#/mk"),
      h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", placeholder: "Nama/kode MK, kelas, dosen…",
        on: { input: debounce((e) => { st.cari = e.target.value; st.page = 1; gambar(); }, 200) } })),
      fSel("Kebutuhan", [["", "Semua"], ["Asisten Praktikum", "Asisten Praktikum"], ["Tutor", "Tutor"]], "", (v) => { st.keb = v; st.page = 1; gambar(); }),
      me.dosen ? h("label", { class: "switch-line", style: { "align-self": "center" } }, h("input", { type: "checkbox", checked: st.saya, on: { change: (e) => { st.saya = e.target.checked; st.page = 1; gambar(); } } }), "Hanya kelas saya") : null);
    tampil(pageHead("Dosen", "Daftar MK yang membuka asisten", `Kebutuhan asisten praktikum & tutor per kelas · ${namaPeriode(pid)}. Mata kuliah bersumber dari penawaran SIPORTO.`,
      h("div", { class: "actions" },
        adm() && mode !== "dosen" ? h("button", { class: "btn btn-outline", type: "button", on: { click: (e) => sinkronSiporto(e.currentTarget, pid) } }, svg(IK.ulang, 16), "Sinkron MK dari SIPORTO") : null,
        pAktif ? h("button", { class: "btn btn-primary", type: "button", on: { click: () => formKelas(null, pid) } }, svg(IK.tambah, 16), "Ajukan kebutuhan asisten") : null)),
    !pAktif ? h("div", { class: "notice warn", text: "Periode lama: hanya bisa dilihat" + (adm() ? " (admin tetap dapat mengubah)." : ".") }) : null, tb, isi);
    gambar();
  }

  // Admin: hubungkan kelas satu periode ke penawaran SIPORTO (kode → MK SIPORTO, nama MK disamakan).
  async function sinkronSiporto(btn, pid) {
    await sibuk(btn, async () => {
      try {
        const r = await rpc("sinkron_mk_siporto", { p_periode: pid });
        const sisa = r.tidak_ada || [];
        const body = h("div", null,
          h("p", { text: `Penawaran SIPORTO ${r.nama_semester} (${r.semester}): ${r.mk_siporto} mata kuliah. ${r.terhubung} dari ${r.kelas} kelas terhubung; ${r.diperbarui} kelas diperbarui.` }),
          sisa.length ? h("div", null, h("p", { class: "muted small", text: "Mata kuliah kelas berikut tidak ada di penawaran SIPORTO (tambahkan di SIPORTO → Kelola → Penawaran & pengampu, lalu sinkron lagi):" }),
            h("ul", { class: "small" }, sisa.map((x) => h("li", { text: `${x.kode_mk} — ${x.nama_mk} (${x.kelas} kelas)` })))) : null);
        await dialog({ title: "Sinkron MK dari SIPORTO", isi: body, ok: "OK" });
        route();
      } catch (e) { galat(e); }
    });
  }

  // Mata kuliah = penawaran SIPORTO pada semester periode (sumber tunggal). Dosen: MK yang ia ampu di atas.
  async function formKelas(k, pid, preset) {
    let sp;
    try { sp = await rpc("mk_siporto", { p_periode: pid }); } catch (e) { galat(e); return; }
    const daftar = sp.mk || [];
    const v = k ? { ...k, dosen: k.dosen.map((d) => d.id), mk_id: k.mk_siporto || "" } : Object.assign({ mk_id: "", kode_mk: "", nama_mk: "", kebutuhan: "Asisten Praktikum", kelas: "", hari: "", jam_mulai: "", jam_selesai: "",
      kuota_kelas: "", kuota_asisten: 2, status: "dibuka", catatan: "", dosen: me.dosen ? [me.id] : [] }, preset || {});
    if (k && !k.mk_siporto) {   // kelas lama: coba cocokkan kode dengan penawaran SIPORTO
      const m = daftar.find((x) => x.kode === k.kode_mk);
      if (m) v.mk_id = m.mk_id;
    }
    const lamaTakTerhubung = !!k && !v.mk_id;
    const bolehPilih = (m) => adm() || m.diampu_saya || !(m.pengampu || []).length;
    let dosenOtomatis = !k;   // dosen pengampu diisi dari SIPORTO sampai pengguna mengubahnya sendiri
    const inp = (label, key, attr = {}) => h("div", { class: "field " + (attr.cls || "") }, h("label", { text: label }),
      h("input", { class: "input", type: attr.type || "text", value: v[key] ?? "", min: attr.min, max: attr.max, step: attr.step,
        placeholder: attr.ph || null, maxlength: attr.maxlength || null, required: attr.req || null,
        on: { input: (e) => { v[key] = e.target.value; } } }), attr.hint ? h("div", { class: "hint", text: attr.hint }) : null);
    const sel = (label, key, opsi) => h("div", { class: "field" }, h("label", { text: label }),
      h("select", { class: "input", on: { change: (e) => { v[key] = e.target.value; } } }, opsi.map(([a, b]) => h("option", { value: a, selected: String(v[key] ?? "") === String(a), text: b }))));
    const dosenBox = h("div", { class: "field span-all" });
    const gambarDosen = () => {
      const opsi = [["", "— pilih dosen —"], ...dosenOpsi().map((d) => [d.id, `${d.kode ? d.kode + " · " : ""}${d.nama}`])];
      ganti(dosenBox, h("label", { text: "Dosen pengampu (urutan 1–5)" }),
        h("div", { class: "grid", style: { gap: "6px" } }, [0, 1, 2, 3, 4].slice(0, Math.max(3, v.dosen.length + 1)).map((i) =>
          h("select", { class: "input", "aria-label": `Dosen pengampu ${i + 1}`, on: { change: (e) => {
            const a = v.dosen.slice(); a[i] = e.target.value; v.dosen = a.filter(Boolean); dosenOtomatis = false; gambarDosen();
          } } }, opsi.map(([a, b]) => h("option", { value: a, selected: v.dosen[i] === a && a !== "", text: b }))))),
        !adm() ? h("div", { class: "hint", text: "Anda harus tercantum sebagai salah satu pengampu." }) : null);
    };
    gambarDosen();
    const elInfo = h("div", { class: "hint" });
    const gambarInfo = () => {
      const m = daftar.find((x) => x.mk_id === v.mk_id);
      if (!m) { ganti(elInfo, lamaTakTerhubung ? `Kelas lama ${v.kode_mk} — ${v.nama_mk}: MK ini tidak ada di penawaran SIPORTO ${sp.nama_semester || ""}. Isian lain tetap bisa diubah; pilih MK dari daftar untuk menghubungkannya.` : ""); return; }
      const peng = (m.pengampu || []).map((p) => p.kode_dosen || p.nama).join(", ");
      ganti(elInfo, `${m.kode} · ${m.sks ?? "?"} SKS · ${m.jenjang} ${m.kurikulum_id.replace(/^S[123]-/, "K")} · pengampu SIPORTO: ${peng || "belum diisi"}`
        + (m.kelas ? ` · sudah ${m.kelas} kelas diajukan` : ""));
    };
    const isiDosenSiporto = () => {
      const m = daftar.find((x) => x.mk_id === v.mk_id);
      if (!dosenOtomatis || !m || !(m.pengampu || []).length) return;
      const ids = m.pengampu.map((p) => p.orang_id).filter((id) => dosenOpsi().some((d) => d.id === id)).slice(0, 5);
      if (ids.length) { v.dosen = ids; gambarDosen(); }
    };
    const grup = (label, xs) => xs.length ? h("optgroup", { label }, xs.map((m) => h("option", { value: m.mk_id, selected: v.mk_id === m.mk_id, disabled: !bolehPilih(m),
      text: `${m.nama} · ${m.kode}${m.sks ? " · " + m.sks + " SKS" : ""}${m.jenjang !== "S1" ? " · " + m.jenjang : ""}${bolehPilih(m) ? "" : " · diampu " + m.pengampu.map((p) => p.kode_dosen || p.nama).join("/")}` }))) : null;
    const pilihMk = h("select", { class: "input", required: true, "aria-label": "Mata kuliah (SIPORTO)", on: { change: (e) => {
      v.mk_id = e.target.value; const m = daftar.find((x) => x.mk_id === v.mk_id);
      v.kode_mk = m ? m.kode : (k ? k.kode_mk : ""); v.nama_mk = m ? m.nama : (k ? k.nama_mk : "");
      gambarInfo(); isiDosenSiporto();
    } } },
      h("option", { value: "", selected: !v.mk_id, text: lamaTakTerhubung ? `(belum terhubung SIPORTO) ${v.kode_mk} — ${v.nama_mk}` : "— pilih mata kuliah —" }),
      me.dosen ? grup("Mata kuliah yang Anda ampu (SIPORTO)", daftar.filter((m) => m.diampu_saya)) : null,
      grup(me.dosen ? "Mata kuliah lain" : `Penawaran SIPORTO ${sp.nama_semester || ""}`, daftar.filter((m) => !(me.dosen && m.diampu_saya) && bolehPilih(m))),
      adm() ? null : grup("Diampu dosen lain (hanya pengampu atau admin)", daftar.filter((m) => !bolehPilih(m))));
    const kosong = !daftar.length;
    const fieldMk = h("div", { class: "field span-all" }, h("label", { text: `Mata kuliah · penawaran SIPORTO ${sp.nama_semester || ""}` }), pilihMk, elInfo);
    gambarInfo();
    const form = h("div", null,
      kosong ? h("div", { class: "notice warn" }, h("span", null, h("strong", { text: "Belum ada penawaran mata kuliah di SIPORTO. " }),
        `Semester ${sp.nama_semester || "periode ini"}${sp.semester ? " (" + sp.semester + ")" : ""} belum diisi. Minta admin SIPORTO mengisi Kelola → Penawaran & pengampu.`)) : null,
      h("div", { class: "form-grid" },
      fieldMk,
      sel("Kebutuhan", "kebutuhan", [["Asisten Praktikum", "Asisten Praktikum"], ["Tutor", "Tutor"]]),
      inp("Kelas", "kelas", { ph: "A / B / IUP", maxlength: 12, req: true }),
      sel("Hari", "hari", [["", "—"], ...HARI.map((x) => [x, x])]),
      inp("Jam mulai", "jam_mulai", { type: "time", step: 300 }),
      inp("Jam selesai", "jam_selesai", { type: "time", step: 300, hint: "Tutor boleh tanpa jam." }),
      inp("Kuota kelas (mahasiswa)", "kuota_kelas", { type: "number", min: 0, max: 500 }),
      inp("Kuota asisten/tutor", "kuota_asisten", { type: "number", min: 0, max: 20, req: true }),
      sel("Lowongan", "status", [["dibuka", "Dibuka"], ["ditutup", "Ditutup"]]),
      dosenBox,
      h("div", { class: "field span-all" }, h("label", { text: "Catatan untuk pendaftar (opsional)" }),
        h("textarea", { class: "input", rows: 2, maxlength: 500, value: v.catatan || "", on: { input: (e) => { v.catatan = e.target.value; } } }))));
    const simpan = async (lagi) => {
      try {
        if (!v.mk_id && !lamaTakTerhubung) { toast("Pilih mata kuliah dari daftar penawaran SIPORTO.", "bad"); return; }
        await rpc("simpan_kelas", { p_id: k ? k.id : null, p: { ...v, periode_id: pid, mk_id: v.mk_id || null, kode_mk: v.mk_id ? "" : v.kode_mk }, p_versi: k ? k.updated_at : null });
        toast(k ? "Kelas diperbarui." : "Kebutuhan asisten tersimpan.", "ok");
        ctl.tutup(true);
        await route();
        if (lagi) await formKelas(null, pid, { mk_id: v.mk_id, kode_mk: v.kode_mk, nama_mk: v.nama_mk, kebutuhan: v.kebutuhan, kuota_kelas: v.kuota_kelas,
          kuota_asisten: v.kuota_asisten, dosen: v.dosen.slice(), kelas: "" });
      } catch (e) { galat(e); }
    };
    const b1 = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    b1.onclick = () => sibuk(b1, () => simpan(false));
    if (kosong && !lamaTakTerhubung) b1.disabled = true;
    const b2 = k ? null : h("button", { class: "btn btn-outline", type: "button", text: "Simpan & tambah kelas lain" });
    if (b2) { b2.onclick = () => sibuk(b2, () => simpan(true)); if (kosong) b2.disabled = true; }
    const ctl = bukaBesar(k ? `${k.nama_mk} · kelas ${k.kelas}` : "Ajukan kebutuhan asisten/tutor", namaPeriode(pid), form,
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), b2, b1].filter(Boolean));
  }

  /* ================================================================ MAHASISWA: lowongan & daftar */
  async function halamanLowongan() {
    renderNav("lowongan");
    if (!mhsMenu()) { location.hash = "#/"; return; }
    memuat();
    const [rows, saya] = await Promise.all([rpc("daftar_kelas"), rpc("pendaftaran_saya")]);
    const aktifMk = new Set(saya.filter((d) => d.status !== "ditolak").map((d) => d.kode_mk));
    const maks = ref.pengaturan.maks_mk;
    const st = { cari: "" };
    const isi = h("div", { class: "mk-grid" });
    const grup = new Map();
    rows.forEach((k) => { if (!grup.has(k.kode_mk)) grup.set(k.kode_mk, []); grup.get(k.kode_mk).push(k); });
    const gambar = () => {
      const c = st.cari.toLowerCase();
      const kartu = [];
      grup.forEach((ks, kode) => {
        const k0 = ks[0];
        if (c && !`${k0.nama_mk} ${kode} ${ks.map((k) => namaDosen(k.dosen).join(" ")).join(" ")}`.toLowerCase().includes(c)) return;
        const penuhMk = !aktifMk.has(kode) && aktifMk.size >= maks;
        kartu.push(h("article", { class: "mk-card" },
          h("div", { class: "mk-head" }, h("div", null, h("span", { class: "badge", text: kode }), " ", h("span", { class: "badge " + (k0.kebutuhan === "Tutor" ? "gold" : ""), text: k0.kebutuhan }),
            h("h3", { text: k0.nama_mk })), aktifMk.has(kode) ? h("span", { class: "badge ok", text: "Sudah didaftar" }) : null),
          h("div", { class: "muted small", text: "Pengampu: " + ([...new Set(ks.flatMap((k) => namaDosen(k.dosen)))].join("; ") || "—") }),
          h("div", { class: "kelas-list" }, ks.map((k) => {
            const penuh = k.diterima >= k.kuota_asisten, tutup = k.status !== "dibuka";
            let aksi;
            if (k.status_saya) aksi = stBadge(k.status_saya);
            else if (!buka()) aksi = h("span", { class: "badge dim", text: "Pendaftaran ditutup" });
            else if (tutup) aksi = h("span", { class: "badge dim", text: "Lowongan ditutup" });
            else if (penuh) aksi = h("span", { class: "badge bad", text: "Kuota penuh" });
            else if (penuhMk) aksi = h("span", { class: "badge dim", title: `Batas ${maks} mata kuliah tercapai`, text: `Batas ${maks} MK` });
            else aksi = h("button", { class: "btn btn-sm btn-primary", type: "button", on: { click: () => formDaftar(k, saya) } }, "Daftar", svg("M5 12h14|M13 5l7 7-7 7", 14));
            return h("div", { class: "kelas-row" + (tutup || penuh ? " redup" : "") },
              h("div", null, h("b", { text: "Kelas " + k.kelas }), h("div", { class: "muted small", text: jadwal(k) }), k.catatan ? h("div", { class: "small", text: k.catatan }) : null),
              h("div", { class: "terisi" }, h("span", { class: "muted small", text: "Terisi" }), h("b", { text: `${k.diterima}/${k.kuota_asisten}` })),
              h("div", { class: "aksi" }, aksi));
          }))));
      });
      ganti(isi, kartu.length ? kartu : h("div", { class: "empty" }, h("h2", { text: rows.length ? "Tidak ada yang cocok" : "Belum ada lowongan" }),
        h("p", { class: "muted", text: rows.length ? "Ubah kata pencarian." : "Belum ada mata kuliah yang membuka asisten/tutor pada periode ini." })));
    };
    tampil(pageHead("Mahasiswa", "Daftar jadi asisten / tutor", `Periode ${periodeAktif() ? periodeAktif().nama : "-"} · terdaftar di ${aktifMk.size} dari maks. ${maks} mata kuliah.`,
      linkBtn(ref.pengaturan.ketentuan_url, "Ketentuan asisten", IK.buka)),
    buka() ? h("div", { class: "notice info" }, `Maksimal ${maks} mata kuliah berbeda; beberapa kelas pada mata kuliah yang sama dihitung satu. `,
      "Jadwal kelas yang didaftar tidak boleh bentrok. Pendaftaran bisa diubah/dibatalkan di menu Status Pendaftaran selama belum diputuskan.")
      : h("div", { class: "notice warn", text: "Periode pendaftaran asisten sudah ditutup." }),
    h("div", { class: "filters" }, h("div", { class: "field grow" }, h("label", { text: "Cari mata kuliah" }),
      h("input", { class: "input", type: "search", placeholder: "Nama/kode MK atau dosen…", on: { input: debounce((e) => { st.cari = e.target.value; gambar(); }, 200) } }))), isi);
    gambar();
  }

  function formNilai(v, praktikum) {
    const sel = (label, key) => h("div", { class: "field" }, h("label", { text: label }),
      h("select", { class: "input", on: { change: (e) => { v[key] = e.target.value; } } },
        [["", "— pilih —"], ...NILAI.map((n) => [n, n])].map(([a, b]) => h("option", { value: a, selected: (v[key] || "") === a, text: b }))));
    return h("div", { class: "form-grid" },
      h("div", { class: "field" }, h("label", { text: "No. HP (WhatsApp)" }), h("input", { class: "input", type: "tel", value: v.no_hp || "", placeholder: "08…",
        on: { input: (e) => { v.no_hp = e.target.value; } } })),
      sel(praktikum ? "Nilai mata kuliah teori sebelumnya" : "Nilai mata kuliah sebelumnya", "nilai_teori"),
      praktikum ? sel("Nilai praktikum sebelumnya", "nilai_praktikum") : null);
  }
  function formDaftar(k, saya) {
    const prak = /praktikum/i.test(k.nama_mk);
    const v = { no_hp: (saya.find((d) => d.no_hp) || {}).no_hp || "", nilai_teori: "", nilai_praktikum: "" };
    const btn = h("button", { class: "btn btn-primary", type: "button" }, "Kirim pendaftaran");
    btn.onclick = () => sibuk(btn, async () => {
      if (!v.no_hp || !v.nilai_teori || (prak && !v.nilai_praktikum)) { toast("Lengkapi nomor HP dan nilai.", "bad"); return; }
      const ok = window.Swal ? (await swalFire({ icon: "question", title: "Konfirmasi pendaftaran", showCancelButton: true, reverseButtons: true,
        confirmButtonText: "Ya, daftar", cancelButtonText: "Batal", confirmButtonColor: "#1b5fd1",
        text: `Daftar sebagai ${k.kebutuhan.toLowerCase()} ${k.nama_mk} kelas ${k.kelas} (${jadwal(k)})?` })).isConfirmed
        : await dialog({ title: "Konfirmasi pendaftaran", body: `${k.nama_mk} kelas ${k.kelas}`, ok: "Ya, daftar" });
      if (!ok) return;
      try { await rpc("daftar", { p_kelas: k.id, p: v }); ctl.tutup(true); toast("Pendaftaran terkirim. Pantau di Status Pendaftaran.", "ok"); route(); } catch (e) { galat(e); }
    }, "Mengirim…");
    const ctl = bukaBesar(`${k.nama_mk} · kelas ${k.kelas}`, `Pendaftaran ${k.kebutuhan.toLowerCase()} · ${jadwal(k)}`,
      h("div", null, h("dl", { class: "kv" }, h("dt", { text: "Nama" }), h("dd", { text: me.nama }), h("dt", { text: "NIM" }), h("dd", { text: (me.mahasiswa || {}).nim || "—" }),
        h("dt", { text: "Email" }), h("dd", { text: me.email }), h("dt", { text: "Pengampu" }), h("dd", { text: namaDosen(k.dosen).join("; ") || "—" })),
      h("div", { style: { "margin-top": "14px" } }, formNilai(v, prak))),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  async function halamanStatus() {
    renderNav("status");
    if (!mhsMenu()) { location.hash = "#/"; return; }
    memuat();
    const rows = await rpc("pendaftaran_saya");
    const kartu = rows.map((d) => {
      const bisa = d.status === "menunggu" && buka();
      return h("article", { class: "status-card s-" + d.status },
        h("div", { class: "mk-head" }, h("div", null, h("span", { class: "badge", text: d.kode_mk }), h("h3", { text: d.nama_mk }),
          h("div", { class: "muted small", text: `Kelas ${d.kelas} · ${jadwal(d)} · ${d.kebutuhan}` })), stBadge(d.status)),
        h("dl", { class: "kv" }, h("dt", { text: "Pengampu" }), h("dd", { text: (d.dosen || []).join("; ") || "—" }),
          h("dt", { text: "No. HP" }), h("dd", { text: d.no_hp || "—" }), h("dt", { text: "Nilai" }), h("dd", { text: [d.nilai_teori, d.nilai_praktikum].filter(Boolean).join(" · ") || "—" }),
          d.alasan ? [h("dt", { text: "Keterangan" }), h("dd", { text: d.alasan })] : null),
        h("div", { class: "actions", style: { "margin-top": "12px" } },
          bisa ? [h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => ubahDaftar(d) } }, svg(IK.pena, 15), "Ubah"),
            h("button", { class: "btn btn-sm btn-ghost danger-text", type: "button", on: { click: async () => {
              const ok = window.Swal ? (await swalFire({ icon: "warning", title: "Batalkan pendaftaran?", text: `${d.nama_mk} kelas ${d.kelas}`, showCancelButton: true,
                reverseButtons: true, confirmButtonText: "Ya, batalkan", cancelButtonText: "Tidak", confirmButtonColor: "#c53030" })).isConfirmed
                : await dialog({ title: "Batalkan pendaftaran?", body: `${d.nama_mk} kelas ${d.kelas}`, ok: "Batalkan", danger: true });
              if (!ok) return;
              try { await rpc("batal_pendaftaran", { p_id: d.id }); toast("Pendaftaran dibatalkan.", "ok"); route(); } catch (e) { galat(e); }
            } } }, svg(IK.hapus, 15), "Batalkan")] : null,
          d.status === "diterima" ? [h("a", { class: "btn btn-sm btn-primary", href: "#/logbook" }, svg(IK.jurnal, 15), "Isi logbook"),
            linkBtn(ref.pengaturan.grup_wa_url, "Grup koordinasi asisten", IK.wa)] : null));
    });
    tampil(pageHead("Mahasiswa", "Status pendaftaran", `Periode ${periodeAktif() ? periodeAktif().nama : "-"}`,
      buka() ? h("a", { class: "btn btn-primary", href: "#/lowongan" }, svg(IK.tambah, 16), "Daftar kelas lain") : null),
    rows.length ? h("div", { class: "mk-grid" }, kartu) : h("div", { class: "empty" }, h("h2", { text: "Belum ada pendaftaran" }),
      h("p", { class: "muted", text: buka() ? "Pilih mata kuliah di menu Daftar Asisten." : "Periode pendaftaran sudah ditutup." })));
    // Pengumuman hasil (sekali per sesi), seperti versi lama
    const putus = rows.filter((d) => d.status !== "menunggu");
    const kunci = "sa.pengumuman." + (periodeAktif() ? periodeAktif().id : "");
    if (putus.length && window.Swal && !sessionStorage.getItem(kunci)) {
      try { sessionStorage.setItem(kunci, "1"); } catch (_) { /* abaikan */ }
      const lolos = putus.filter((d) => d.status === "diterima");
      const isi = h("div", null, putus.map((d) => h("div", { class: "notice " + (d.status === "diterima" ? "ok" : "bad"), style: { "text-align": "left", "margin-bottom": "6px" } },
        h("b", { text: d.status === "diterima" ? "Lolos: " : "Tidak lolos: " }), `${d.nama_mk} (kelas ${d.kelas})`)),
        lolos.length ? h("p", { class: "small", style: { "margin-top": "8px" }, text: "Selamat! Bergabunglah ke grup koordinasi asisten dan isi logbook di setiap pertemuan." }) : null);
      swalFire({ icon: lolos.length ? "success" : "info", title: "Hasil seleksi asisten", html: isi, confirmButtonColor: "#1b5fd1", confirmButtonText: "Tutup",
        showDenyButton: !!(lolos.length && urlAman(ref.pengaturan.grup_wa_url)), denyButtonText: "Buka grup WhatsApp", denyButtonColor: "#15803d" })
        .then((r) => { if (r.isDenied) window.open(ref.pengaturan.grup_wa_url, "_blank", "noopener"); });
    }
  }
  function ubahDaftar(d) {
    const prak = /praktikum/i.test(d.nama_mk);
    const v = { no_hp: d.no_hp, nilai_teori: d.nilai_teori, nilai_praktikum: d.nilai_praktikum };
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan perubahan");
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("ubah_pendaftaran", { p_id: d.id, p: v }); ctl.tutup(true); toast("Pendaftaran diperbarui.", "ok"); route(); } catch (e) { galat(e); }
    });
    const ctl = bukaBesar(`${d.nama_mk} · kelas ${d.kelas}`, "Ubah pendaftaran", formNilai(v, prak),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /* ================================================================ ASISTEN: logbook */
  const mingguKe = (iso) => Math.min(5, Math.ceil(Number(String(iso).slice(8, 10)) / 7));
  const bisaUbahLog = (l) => l.tanggal >= hariIniDb();   // tanggal sudah lewat → tidak bisa diubah/dihapus (cegah kecurangan)
  function tambahHari(iso, n) { const d = new Date(iso + "T00:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); }

  /* ---------- data contoh untuk pratinjau (rekaan, hanya di browser) */
  function tglKe(n) { return tambahHari(hariIniDb(), n); }
  function contohAsisten() {
    const dosen = dosenOpsi().slice(0, 2).map((d) => ({ kode: d.kode, nama: d.nama }));
    const log = (n, materi, cat) => ({ id: "contoh" + n, tanggal: tglKe(n), minggu_ke: mingguKe(tglKe(n)), jam_mulai: "13:00", jam_selesai: "15:30",
      materi, jenis: "Praktikum", jumlah_hadir: 60, link_dokumentasi: "https://drive.google.com/", catatan_dosen: cat, catatan_oleh: cat ? (dosen[0] || {}).nama : null, sumber: "contoh" });
    return [{ pendaftaran_id: "contoh", kode_mk: "TKGD000000", nama_mk: "Praktikum Contoh (pratinjau)", kelas: "A", kebutuhan: "Asisten Praktikum", sks: 1,
      hari: "Rabu", jam_mulai: "13:00", jam_selesai: "15:30", periode: periodeAktif() ? periodeAktif().nama : "", periode_aktif: true, dosen,
      logbook: [log(-14, "Pengenalan alat dan pembagian kelompok", "Dokumentasi sudah sesuai"), log(-7, "Praktik pengukuran lapangan", null), log(0, "Pengolahan data hasil ukuran", null)] }];
  }
  function contohThl() {
    const ket = dosenOpsi()[0] || { kode: "", nama: "Ketua Tim" };
    const pk = { id: "contoh-pk", tahun: Number(hariIniDb().slice(0, 4)), nama: "Pekerjaan Contoh (pratinjau)", media: false, anggota_saya: true,
      dosen: [{ id: ket.id, kode: ket.kode, nama: ket.nama, nip: "-", urutan: 1 }] };
    const log = (n, akt, jm, jp, jam) => ({ id: "contoh" + n, pekerjaan_id: pk.id, tanggal: tglKe(n), jam_masuk: jm, jam_pulang: jp, jumlah_jam: jam, aktivitas: akt, sumber: "presensi" });
    const datang = new Date(Date.now() - 132.5 * 60000);
    return { profil: { nama: me.nama, nama_panggilan: "Contoh", no_hp: null }, pekerjaan: [pk], tanpa_pulang: [],
      sesi: { id: "contoh", pekerjaan_id: pk.id, tanggal: hariIniDb(), masuk_at: datang.toISOString(), jam_masuk: jamWib(datang), area: "di_area", jarak: 18, akurasi: 12 },
      logbook: [log(-3, "Menyusun draf dokumen", "08:00", "16:00", 8), log(-2, "Rapat koordinasi dan revisi dokumen", "09:00", "15:30", 6.5), log(-1, "Input data ke sistem", "08:30", "12:00", 3.5)] };
  }

  async function halamanLogbook(param) {
    renderNav("logbook");
    if (!mhs() && !asisten()) { location.hash = "#/"; return; }
    memuat();
    const pid = pilihPeriode(param);
    let rows = await rpc("asisten_saya", { p_periode: pid });
    if (pratinjau() && !rows.length) rows = contohAsisten();
    const aktif = periodeAktif() && pid === periodeAktif().id;
    const kartu = rows.map((a) => {
      const logs = a.logbook;
      const tb = h("tbody", null, logs.length ? logs.map((l) => h("tr", { class: l.sumber === "impor" ? "impor" : null },
        h("td", { class: "nowrap" }, h("b", { text: tglIndo(l.tanggal, true) }), h("div", { class: "muted small", text: "Minggu ke-" + (l.minggu_ke || "—") })),
        h("td", { class: "nowrap small", text: l.jam_mulai ? `${l.jam_mulai}–${l.jam_selesai}` : "—" }),
        h("td", null, h("div", { text: l.materi }), h("span", { class: "badge", text: l.jenis })),
        h("td", { class: "num", text: l.jumlah_hadir ?? "—" }),
        h("td", null, linkBtn(l.link_dokumentasi, "Buka", IK.tautan, "linkbtn") || h("span", { class: "muted", text: "—" })),
        h("td", { class: "small" }, l.catatan_dosen ? h("div", { class: "catatan-dosen" }, h("b", { text: l.catatan_oleh || "Dosen" }), ": ", l.catatan_dosen) : h("span", { class: "muted", text: "—" })),
        h("td", { class: "row-actions" }, aktif && bisaUbahLog(l) ? [
          h("button", { class: "ibtn", type: "button", title: "Ubah", "aria-label": "Ubah logbook", on: { click: () => formLog(a, l) } }, svg(IK.pena, 16)),
          h("button", { class: "ibtn danger", type: "button", title: "Hapus", "aria-label": "Hapus logbook", on: { click: async () => {
            if (!(await dialog({ title: "Hapus logbook?", body: `${tglIndo(l.tanggal)} · ${l.materi.slice(0, 80)}`, ok: "Hapus", danger: true }))) return;
            try { await rpc("hapus_logbook", { p_id: l.id }); toast("Logbook dihapus.", "ok"); route(); } catch (e) { galat(e); }
          } } }, svg(IK.hapus, 16))] : aktif ? h("span", { class: "muted small", title: "Tanggal sudah lewat", text: "terkunci" }) : null)))
        : h("tr", null, h("td", { colspan: 7, class: "muted", style: { "text-align": "center", padding: "18px" }, text: "Belum ada logbook. Isi pada hari pertemuan." })));
      return h("article", { class: "card" },
        h("div", { class: "mk-head" }, h("div", null, h("span", { class: "badge", text: a.kode_mk }), " ", h("span", { class: "badge " + (a.kebutuhan === "Tutor" ? "gold" : ""), text: a.kebutuhan }),
          h("h3", { text: `${a.nama_mk} · kelas ${a.kelas}` }), h("div", { class: "muted small", text: `${jadwal(a)} · ${namaDosen(a.dosen).join("; ")}` })),
        h("div", { class: "actions" }, aktif ? h("button", { class: "btn btn-sm btn-primary", type: "button", on: { click: () => formLog(a, null) } }, svg(IK.tambah, 15), "Logbook baru") : null,
          h("button", { class: "btn btn-sm btn-outline", type: "button", disabled: !logs.length, on: { click: () => laporanAsisten(a) } }, svg(IK.unduh, 15), "Laporan (.docx)"))),
        h("div", { class: "table-wrap", style: { "margin-top": "12px" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Tanggal", "Jam", "Materi / aktivitas", "Hadir", "Dokumentasi", "Catatan dosen", ""].map((t, i) => h("th", { class: i === 3 ? "num" : null, text: t })))), tb)),
        h("div", { class: "muted small", style: { "margin-top": "8px" }, text: `${logs.length} pertemuan tercatat` }));
    });
    tampil(pageHead("Asisten", "Logbook asisten", "Catat setiap pertemuan pada harinya. Logbook tidak bisa dibuat untuk tanggal yang sudah lewat.",
      fPeriode(pid, "#/logbook")),
    aktif ? h("div", { class: "notice info" }, h("span", null, h("strong", { text: "Aturan baru: " }),
      "logbook hanya bisa dibuat untuk hari ini atau jadwal ke depan. Setelah tanggalnya lewat, logbook terkunci (tidak bisa diubah atau dihapus). Mengisi logbook sekaligus di akhir semester tidak lagi dimungkinkan.")) : null,
    rows.length ? h("div", { class: "grid" }, kartu) : h("div", { class: "empty" }, h("h2", { text: "Belum ada kelas" }),
      h("p", { class: "muted", text: "Anda belum tercatat sebagai asisten pada periode ini." })));
  }

  function formLog(a, l) {
    const hi = hariIniDb();
    const v = l ? { ...l } : { tanggal: hi, minggu_ke: mingguKe(hi), jam_mulai: a.jam_mulai || "", jam_selesai: a.jam_selesai || "", materi: "",
      jenis: a.kebutuhan === "Tutor" ? "Tutor" : "Praktikum", jumlah_hadir: "", link_dokumentasi: "" };
    const tglLama = l && l.tanggal < hi;
    const mg = h("select", { class: "input", on: { change: (e) => { v.minggu_ke = e.target.value; } } }, [1, 2, 3, 4, 5].map((n) => h("option", { value: n, selected: Number(v.minggu_ke) === n, text: n })));
    const f = (label, key, attr = {}) => h("div", { class: "field " + (attr.cls || "") }, h("label", { text: label }),
      h(attr.tag || "input", { class: "input", type: attr.type || "text", value: v[key] ?? "", min: attr.min, step: attr.step, rows: attr.rows, readonly: attr.ro || null,
        placeholder: attr.ph || null, on: { input: (e) => { v[key] = e.target.value; if (key === "tanggal" && e.target.value) { v.minggu_ke = mingguKe(e.target.value); mg.value = v.minggu_ke; } } } }),
      attr.hint ? h("div", { class: "hint", text: attr.hint }) : null);
    const form = h("div", { class: "form-grid" },
      f("Tanggal pertemuan", "tanggal", { type: "date", min: tglLama ? null : hi, ro: tglLama, hint: tglLama ? "Tanggal logbook yang sudah lewat tidak bisa dipindah." : "Hari ini atau ke depan (tidak bisa mundur)." }),
      h("div", { class: "field" }, h("label", { text: "Minggu ke- (dalam bulan)" }), mg),
      f("Jam mulai", "jam_mulai", { type: "time", step: 300 }), f("Jam selesai", "jam_selesai", { type: "time", step: 300 }),
      h("div", { class: "field" }, h("label", { text: "Jenis" }), h("select", { class: "input", on: { change: (e) => { v.jenis = e.target.value; } } },
        ["Praktikum", "Tutor"].map((x) => h("option", { value: x, selected: v.jenis === x, text: x })))),
      f("Jumlah mahasiswa hadir", "jumlah_hadir", { type: "number", min: 0 }),
      f("Materi yang diberikan / aktivitas", "materi", { tag: "textarea", rows: 3, cls: "span-all" }),
      f("Link dokumentasi (Google Drive)", "link_dokumentasi", { type: "url", cls: "span-all", ph: "https://drive.google.com/…",
        hint: "Atur akses link ke \"Siapa saja yang memiliki link\" agar dosen dapat melihat." }));
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), l ? "Simpan perubahan" : "Simpan logbook");
    btn.onclick = () => sibuk(btn, async () => {
      if (!l && v.tanggal < hi) { swal({ icon: "error", title: "Tidak bisa backdate", text: "Logbook hanya bisa dibuat untuk hari ini atau jadwal ke depan." }); return; }
      try {
        await rpc("simpan_logbook", { p_id: l ? l.id : null, p_pendaftaran: a.pendaftaran_id, p: v });
        ctl.tutup(true); toast("Logbook tersimpan.", "ok"); route();
      } catch (e) {
        if (/sudah lewat|backdate/i.test(pesanError(e))) swal({ icon: "error", title: "Tidak bisa backdate", text: pesanError(e) }); else galat(e);
      }
    });
    const ctl = bukaBesar(l ? "Ubah logbook" : "Logbook baru", `${a.nama_mk} · kelas ${a.kelas}`, form,
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /* ---------- laporan .docx (template lama) */
  const vendor = {};
  function muatSkrip(src) {
    if (!vendor[src]) vendor[src] = new Promise((ok, no) => {
      const s = document.createElement("script"); s.src = src; s.onload = ok; s.onerror = () => { delete vendor[src]; no(new Error("Pustaka " + src + " gagal dimuat.")); };
      document.head.append(s);
    });
    return vendor[src];
  }
  async function siapDocx() {
    await Promise.all([muatSkrip("js/vendor/pizzip-3.1.5.min.js"), muatSkrip("js/vendor/FileSaver-2.0.5.min.js")]);
    await muatSkrip("js/vendor/docxtemplater-3.39.0.min.js");
  }
  async function renderDocx(template, data, namaFile) {
    await siapDocx();
    const res = await fetch(template, { cache: "no-cache" });
    if (!res.ok) throw new Error("Template laporan tidak ditemukan.");
    const zip = new window.PizZip(await res.arrayBuffer());
    const doc = new window.docxtemplater(zip, { paragraphLoop: true, linebreaks: true, nullGetter: () => "" });
    doc.render(data);
    const out = doc.getZip().generate({ type: "blob", mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document" });
    window.saveAs(out, namaFile.replace(/[\\/:*?"<>|]+/g, "_"));
  }
  const BLN = BULAN;
  const tglPanjang = (d = new Date()) => `${d.getDate()} ${BLN[d.getMonth()]} ${d.getFullYear()}`;
  const tglIndoPanjang = (iso) => { const [y, m, d] = String(iso).split("-").map(Number); return `${d} ${BLN[m - 1]} ${y}`; };

  function laporanAsisten(a) {
    const logs = a.logbook.slice().sort((x, y) => (x.tanggal + x.jam_mulai).localeCompare(y.tanggal + y.jam_mulai));
    const bulan = [...new Set(logs.map((l) => l.tanggal.slice(0, 7)))];
    const dosen = namaDosen(a.dosen);
    const pilih = {};
    bulan.forEach((b, i) => { pilih[b] = dosen[Math.min(dosen.length - 1, Math.floor((i * dosen.length) / Math.max(1, bulan.length)))] || ""; });
    const isi = h("div", null, h("p", { class: "muted small", text: "Pilih dosen penanda tangan untuk setiap bulan, lalu unduh." }),
      h("div", { class: "table-wrap" }, h("table", { class: "data" }, h("thead", null, h("tr", null, h("th", { text: "Bulan" }), h("th", { class: "num", text: "Pertemuan" }), h("th", { text: "Dosen penanda tangan" }))),
        h("tbody", null, bulan.map((b) => h("tr", null, h("td", { text: `${BLN[Number(b.slice(5)) - 1]} ${b.slice(0, 4)}` }),
          h("td", { class: "num", text: logs.filter((l) => l.tanggal.startsWith(b)).length }),
          h("td", null, h("select", { class: "input", on: { change: (e) => { pilih[b] = e.target.value; } } }, dosen.map((d) => h("option", { value: d, selected: pilih[b] === d, text: d }))))))))));
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.unduh, 16), "Unduh laporan (.docx)");
    btn.onclick = () => sibuk(btn, async () => {
      try {
        await renderDocx("template/Template_Laporan_Asisten.docx", {
          Semester: a.periode, NamaMK: a.nama_mk, SKS: a.sks ?? "-", Dosen1: dosen[0] || "", Dosen2: dosen[1] || "", Dosen3: dosen[2] || "",
          NamaAsisten: me.nama, TanggalHari: tglPanjang(),
          halamanBulan: bulan.map((b) => ({ Bulan: BLN[Number(b.slice(5)) - 1], Tahun: b.slice(0, 4), DosenTTD: pilih[b] || "",
            logs: logs.filter((l) => l.tanggal.startsWith(b)).map((l) => ({ minggu: l.minggu_ke || "", tgl: tglIndoPanjang(l.tanggal),
              jam: l.jam_mulai ? `${l.jam_mulai} - ${l.jam_selesai}` : "", materi: l.materi, jenis: l.jenis === "Praktikum" ? "P" : "T",
              hadir: l.jumlah_hadir ?? "", catatanDosen: l.catatan_dosen || "", catatan: "", ttd: "" })) })),
        }, `Laporan_Asisten_${a.nama_mk}_${a.kelas}_${a.periode}.docx`);
        ctl.tutup(true); toast("Laporan diunduh.", "ok");
      } catch (e) { toast(pesanError(e), "bad"); }
    }, "Menyusun…");
    const ctl = bukaBesar("Laporan semester asisten", `${a.nama_mk} · kelas ${a.kelas}`, isi,
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /* ================================================================ DOSEN: pendaftar */
  async function halamanPendaftar(param) {
    renderNav("pendaftar");
    if (!dosenMenu()) { location.hash = "#/"; return; }
    memuat();
    const pid = pilihPeriode(param);
    let rows = await rpc("pendaftar", { p_periode: pid });
    // Server mengembalikan semua kelas untuk admin; pratinjau dosen menampilkan kelas yang diampu saja (sama dengan dosen biasa).
    if (mode === "dosen") rows = rows.filter((k) => k.pengampu);
    const pAktif = periodeAktif() && pid === periodeAktif().id;
    const bolehPutus = pAktif || adm();
    const st = { cari: "", status: param.get("s") || "", buka: kelasTerbuka };
    const isi = h("div", { class: "grid" });
    const gambar = () => {
      const c = st.cari.toLowerCase();
      const f = rows.filter((k) => !c || `${k.nama_mk} ${k.kode_mk} ${k.kelas} ${k.pendaftar.map((p) => p.nama + " " + (p.nim || "")).join(" ")}`.toLowerCase().includes(c));
      ganti(isi, f.length ? f.map((k) => {
        const ps = k.pendaftar.filter((p) => !st.status || p.status === st.status);
        const dt = k.pendaftar.filter((p) => p.status === "diterima").length, mn = k.pendaftar.filter((p) => p.status === "menunggu").length;
        const det = h("details", { class: "kelas-det", open: mn > 0 || st.buka.has(k.id) || !!c || rows.length <= 3, on: { toggle: (e) => { e.target.open ? st.buka.add(k.id) : st.buka.delete(k.id); } } },
          h("summary", null, h("div", { class: "sum-l" }, h("b", { text: `${k.nama_mk} · kelas ${k.kelas}` }),
            h("span", { class: "muted small", text: `${k.kode_mk} · ${jadwal(k)} · ${kodeDosen(k.dosen) || "—"}` })),
            h("div", { class: "sum-r" }, mn ? h("span", { class: "badge warn", text: `${mn} menunggu` }) : null,
              h("span", { class: "badge " + (dt >= k.kuota_asisten ? "ok" : ""), text: `Diterima ${dt}/${k.kuota_asisten}` }),
              h("span", { class: "badge dim", text: `${k.pendaftar.length} pendaftar` }))),
          ps.length ? h("div", { class: "table-wrap" }, h("table", { class: "data pendaftar" },
            h("thead", null, h("tr", null, ["Mahasiswa", "Nilai", "Kontak", "Pendaftaran lain", "Riwayat & reviu", "Status"].map((t) => h("th", { text: t })))),
            h("tbody", null, ps.map((p) => h("tr", null,
              h("td", null, h("b", { text: p.nama }), h("div", { class: "muted small", text: `${p.nim || "—"}${p.angkatan ? " · angkatan " + p.angkatan : ""}` }),
                p.pernah_asisten ? h("span", { class: "badge gold", text: `Pernah asisten ${p.pernah_asisten}×` }) : h("span", { class: "badge dim", text: "Pertama kali" })),
              h("td", { class: "nowrap" }, h("div", null, h("span", { class: "muted small", text: "T " }), h("b", { text: p.nilai_teori || "—" })),
                p.nilai_praktikum ? h("div", null, h("span", { class: "muted small", text: "P " }), h("b", { text: p.nilai_praktikum })) : null),
              h("td", null, waUrl(p.no_hp) ? h("a", { class: "btn btn-sm btn-outline wa", href: waUrl(p.no_hp), target: "_blank", rel: "noopener noreferrer" }, svg(IK.wa, 14), "WhatsApp") : h("span", { class: "muted", text: "—" }),
                h("div", { class: "muted small email", text: p.email })),
              h("td", { class: "small" }, p.mk_lain.length ? p.mk_lain.map((x) => h("div", null, `${x.nama_mk} (${x.kelas}) `, stBadgeKecil(x.status))) : h("span", { class: "muted", text: "—" })),
              h("td", { class: "small riwayat" }, p.riwayat.length ? p.riwayat.map((r) => h("div", { class: "rw" },
                h("b", { text: `${r.periode} · ${r.nama_mk} (${r.kelas})` }), r.penilaian ? h("span", { class: "badge " + (r.penilaian === "Kurang" ? "bad" : r.penilaian === "Cukup" ? "warn" : "ok"), text: r.penilaian }) : null,
                h("div", { class: "muted", text: `“${r.isi}”${r.oleh ? " — " + r.oleh : ""}` })))
                : h("span", { class: "muted", text: p.pernah_asisten ? "Belum ada reviu" : "Baru pertama kali mendaftar" })),
              h("td", { class: "nowrap" }, stBadge(p.status), p.alasan ? h("div", { class: "muted small", style: { "max-width": "200px", "white-space": "normal" }, text: p.alasan }) : null,
                (k.pengampu || adm()) && bolehPutus ? h("div", { class: "actions", style: { "margin-top": "6px" } },
                  p.status !== "diterima" ? h("button", { class: "btn btn-sm btn-primary", type: "button", on: { click: () => putuskan(p, k, "diterima") } }, svg(IK.centang, 14), "Terima") : null,
                  p.status !== "ditolak" ? h("button", { class: "btn btn-sm btn-outline danger-text", type: "button", on: { click: () => putuskan(p, k, "ditolak") } }, svg(IK.silang, 14), "Tolak") : null,
                  p.status !== "menunggu" ? h("button", { class: "btn btn-sm btn-ghost", type: "button", title: "Batalkan keputusan", on: { click: () => putuskan(p, k, "menunggu") } }, svg(IK.ulang, 14)) : null,
                  adm() ? h("button", { class: "btn btn-sm btn-ghost danger-text", type: "button", title: "Hapus pendaftaran (admin)", on: { click: async () => {
                    if (!(await dialog({ title: "Hapus pendaftaran?", body: `${p.nama} · ${k.nama_mk} ${k.kelas}. Logbook ikut terhapus.`, ok: "Hapus", danger: true }))) return;
                    try { await rpc("hapus_pendaftaran", { p_id: p.id }); toast("Pendaftaran dihapus.", "ok"); route(); } catch (e) { galat(e); }
                  } } }, svg(IK.hapus, 14)) : null) : null)))))) : h("p", { class: "muted", style: { padding: "12px 4px" }, text: k.pendaftar.length ? "Tidak ada pendaftar dengan status ini." : "Belum ada mahasiswa yang mendaftar di kelas ini." }),
          h("div", { class: "actions end", style: { "margin-top": "10px" } },
            h("button", { class: "btn btn-sm btn-outline", type: "button", disabled: !dt, on: { click: () => laporanTerpilih(k) } }, svg(IK.unduh, 15), "Laporan asisten terpilih (.docx)")));
        return h("div", { class: "card" }, det);
      }) : h("div", { class: "empty" }, h("h2", { text: rows.length ? "Tidak ada yang cocok" : "Belum ada kelas" }),
        h("p", { class: "muted", text: rows.length ? "Ubah kata pencarian." : (adm() ? "Belum ada kelas pada periode ini." : "Anda belum tercatat sebagai pengampu kelas yang membuka asisten pada periode ini.") })));
    };
    const total = rows.reduce((x, k) => x + k.pendaftar.length, 0), menunggu = rows.reduce((x, k) => x + k.pendaftar.filter((p) => p.status === "menunggu").length, 0);
    tampil(pageHead(adm() ? "Admin" : "Dosen", "Pendaftar asisten", `${adm() ? "Semua kelas" : "Kelas yang Anda ampu"} · ${namaPeriode(pid)} · ${total} pendaftar, ${menunggu} menunggu keputusan.`,
      h("button", { class: "btn btn-outline", type: "button", disabled: !total, on: { click: () => unduhPendaftar(rows, pid) } }, svg(IK.unduh, 16), "CSV")),
    periodeAktif() && pid === periodeAktif().id && periodeAktif().pendaftaran === "tutup" ? h("div", { class: "notice info", text: "Periode pendaftaran sudah ditutup: pendaftar yang belum diputuskan sudah otomatis ditolak. Keputusan masih bisa diubah bila perlu (selama kuota tersedia)." }) : null,
    h("div", { class: "filters" }, fPeriode(pid, "#/pendaftar"),
      h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", placeholder: "MK, kelas, nama atau NIM…",
        on: { input: debounce((e) => { st.cari = e.target.value; gambar(); }, 200) } })),
      fSel("Status", [["", "Semua"], ["menunggu", "Menunggu"], ["diterima", "Diterima"], ["ditolak", "Tidak diterima"]], st.status, (v) => { st.status = v; gambar(); })), isi);
    gambar();
  }
  const kelasTerbuka = new Set();      // kartu kelas yang dibuka dosen tetap terbuka setelah halaman dimuat ulang
  const stBadgeKecil = (s) => h("span", { class: "badge " + (ST[s] || ["", ""])[1], text: s === "menunggu" ? "menunggu" : s === "diterima" ? "diterima" : "ditolak" });
  async function putuskan(p, k, status) {
    const judul = { diterima: "Terima pendaftar?", ditolak: "Tolak pendaftar?", menunggu: "Batalkan keputusan?" }[status];
    const alasan = h("textarea", { class: "input", rows: 2, placeholder: "Alasan (opsional, terlihat oleh mahasiswa)" });
    if (!(await dialog({ title: judul, body: `${p.nama} · ${k.nama_mk} kelas ${k.kelas}`, ok: status === "diterima" ? "Terima" : status === "ditolak" ? "Tolak" : "Batalkan keputusan",
      danger: status === "ditolak", isi: status === "ditolak" ? h("div", { style: { "margin-top": "10px" } }, alasan) : null }))) return;
    try {
      const r = await rpc("putuskan", { p_id: p.id, p_status: status, p_alasan: status === "ditolak" ? alasan.value : null });
      toast(status === "diterima" ? `${p.nama} diterima.` + (r.ditolak_otomatis ? ` ${r.ditolak_otomatis} pendaftar lain di MK ini otomatis ditolak.` : "") : "Keputusan tersimpan.", "ok");
      route();
    } catch (e) { galat(e); }
  }
  function unduhPendaftar(rows, pid) {
    const b = [["Periode", "Kode MK", "Mata kuliah", "Kelas", "Nama", "NIM", "Email", "No HP", "Nilai teori", "Nilai praktikum", "Status", "Keterangan"].map(csvEsc).join(",")];
    rows.forEach((k) => k.pendaftar.forEach((p) => b.push([namaPeriode(pid), k.kode_mk, k.nama_mk, k.kelas, p.nama, p.nim, p.email, p.no_hp, p.nilai_teori, p.nilai_praktikum, p.status, p.alasan].map(csvEsc).join(","))));
    unduhCsv(`pendaftar_asisten_${namaPeriode(pid).replace(/\W+/g, "_")}.csv`, b);
  }
  async function laporanTerpilih(k) {
    const t = k.pendaftar.filter((p) => p.status === "diterima");
    const ds = namaDosen(k.dosen);
    try {
      await renderDocx("template/Template_Asisten_Terpilih.docx", {
        namaMK: k.nama_mk, kodeMK: k.kode_mk, DosenPengampu1: ds[0] || "", DosenPengampu2: ds[1] || "", DosenPengampu3: ds[2] || "", TanggalHari: tglPanjang(),
        asistenList: t.map((p, i) => ({ No: i + 1, NIM: p.nim || "", NamaAsisten: p.nama, AsistenTutor: k.kebutuhan === "Tutor" ? "Tutor" : "Asisten Praktikum",
          NamaMK: k.nama_mk, Kelas: k.kelas, DosenPengampu1: ds[0] || "", DosenPengampu2: ds[1] || "", DosenPengampu3: ds[2] || "" })),
      }, `Laporan_Terpilih_${k.nama_mk}_${k.kelas}.docx`);
      toast("Laporan diunduh.", "ok");
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ DOSEN: monitor asisten */
  async function halamanMonitor(param) {
    if (param.get("tab") === "eksekutif" || (!dosenMenu() && eksOk())) return halamanEksekutif(param);
    renderNav("monitor");
    if (!dosenMenu()) { location.hash = "#/"; return; }
    memuat();
    const pid = pilihPeriode(param);
    let rows = await rpc("monitor", { p_periode: pid });
    // Server mengembalikan semua kelas untuk admin; pratinjau dosen menampilkan kelas yang diampu saja (sama dengan dosen biasa).
    if (mode === "dosen") rows = rows.filter((k) => k.pengampu);
    const st = { cari: "" };
    const isi = h("div", { class: "mk-grid" });
    const gambar = () => {
      const c = st.cari.toLowerCase();
      const f = rows.filter((k) => !c || `${k.nama_mk} ${k.kode_mk} ${k.kelas} ${k.asisten.map((a) => a.nama).join(" ")}`.toLowerCase().includes(c));
      ganti(isi, f.length ? f.map((k) => h("article", { class: "card" },
        h("div", { class: "mk-head" }, h("div", null, h("span", { class: "badge", text: k.kode_mk }), h("h3", { text: `${k.nama_mk} · kelas ${k.kelas}` }),
          h("div", { class: "muted small", text: `${jadwal(k)} · ${kodeDosen(k.dosen) || "—"}` })), h("span", { class: "badge " + (k.asisten.length >= k.kuota_asisten ? "ok" : "warn"), text: `${k.asisten.length}/${k.kuota_asisten} asisten` })),
        k.asisten.length ? h("div", { class: "asisten-list" }, k.asisten.map((a) => h("div", { class: "asisten-row" },
          h("div", null, h("b", { text: a.nama }), h("div", { class: "muted small", text: `${a.nim || "—"}${a.no_hp ? " · " + a.no_hp : ""}` }),
            h("div", { class: "small" }, h("span", { class: "badge " + (a.jumlah_log ? "" : "warn"), text: `${a.jumlah_log} logbook` }), " ",
              a.log_terakhir ? h("span", { class: "muted", text: "terakhir " + tglIndo(a.log_terakhir, true) }) : null, " ",
              a.log_tanpa_catatan ? h("span", { class: "badge dim", text: `${a.log_tanpa_catatan} tanpa catatan` }) : null,
              a.reviu ? h("span", { class: "badge ok", text: "Reviu: " + (a.reviu.penilaian || "ada") }) : h("span", { class: "badge dim", text: "Belum direviu" }))),
          h("div", { class: "actions" },
            h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => lihatLogbook(a, k) } }, svg(IK.jurnal, 15), "Logbook"),
            k.pengampu || adm() ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formReviu(a, k) } }, svg(IK.pesan, 15), a.reviu ? "Ubah reviu" : "Reviu") : null))))
          : h("p", { class: "muted", style: { "margin-top": "10px" }, text: "Belum ada asisten diterima." }))) : h("div", { class: "empty" }, h("h2", { text: "Belum ada kelas" }),
        h("p", { class: "muted", text: "Tidak ada kelas yang Anda ampu dengan asisten pada periode ini." })));
    };
    tampil(eksOk() ? tabs([["#/monitor" + (param.get("p") ? "?p=" + param.get("p") : ""), "Monitor kelas", "kelas"],
      ["#/monitor?tab=eksekutif" + (param.get("p") ? "&p=" + param.get("p") : ""), "Dashboard Eksekutif", "eks"]], "kelas") : null,
      pageHead(adm() ? "Admin" : "Dosen", "Monitor asisten", `Pantau logbook tiap pertemuan, beri catatan, dan reviu di akhir semester · ${namaPeriode(pid)}.`,
        tombolDataAsisten(() => rows.flatMap((k) => k.asisten.map((a) => ({ ...a, kode_mk: k.kode_mk, nama_mk: k.nama_mk, kelas: k.kelas, kebutuhan: k.kebutuhan }))),
          namaPeriode(pid), (ref && ref.pengaturan && ref.pengaturan.target_pertemuan) || 14)),
      h("div", { class: "notice info", text: "Reviu akhir semester melekat pada mahasiswa dan ditampilkan kepada dosen pengampu bila ia mendaftar asisten lagi di semester berikutnya." }),
      h("div", { class: "filters" }, fPeriode(pid, "#/monitor"), h("div", { class: "field grow" }, h("label", { text: "Cari" }),
        h("input", { class: "input", type: "search", placeholder: "MK, kelas, nama asisten…", on: { input: debounce((e) => { st.cari = e.target.value; gambar(); }, 200) } }))), isi);
    gambar();
  }
  // CSV "Data Asisten": NIM, Nama, MK, Kelas, Status Rekap Logbook (dipakai di Monitor kelas & Dashboard Eksekutif).
  // Status dibandingkan dengan target pertemuan di pengaturan (bawaan 14): Lengkap / Belum lengkap / Belum mengisi.
  function unduhDataAsisten(list, periode, target) {
    const t = Number(target) || 14;
    const status = (n) => (!n ? "Belum mengisi" : n >= t ? "Lengkap" : "Belum lengkap");
    const urut = list.slice().sort((a, b) => `${a.nama_mk} ${a.kelas} ${a.nama}`.localeCompare(`${b.nama_mk} ${b.kelas} ${b.nama}`, "id"));
    const b = [["NIM", "Nama", "Kode MK", "Mata kuliah", "Jenis", "Kelas", "Jumlah logbook", "Target pertemuan", "Status rekap logbook"].map(csvEsc).join(",")];
    urut.forEach((a) => b.push([a.nim || "", a.nama, a.kode_mk, a.nama_mk, a.kebutuhan === "Tutor" ? "Tutor" : "Asisten Praktikum", a.kelas,
      a.jumlah_log || 0, t, `${status(a.jumlah_log)} (${a.jumlah_log || 0}/${t})`].map(csvEsc).join(",")));
    unduhCsv(`Data_Asisten_${String(periode || "").replace(/\W+/g, "_")}.csv`, b);
  }
  const tombolDataAsisten = (ambil, periode, target, kecil) => h("button", { class: "btn btn-outline" + (kecil ? " btn-sm" : ""), type: "button", title: "NIM, nama, MK, kelas, status rekap logbook",
    on: { click: () => { const l = ambil(); if (!l.length) { toast("Belum ada asisten diterima pada periode ini.", "bad"); return; } unduhDataAsisten(l, periode, target); } } },
    svg(IK.unduh, 16), "Unduh CSV Data Asisten");

  async function lihatLogbook(a, k) {
    const tb = h("div", null, h("div", { class: "loading-screen kecil" }, h("span", { class: "spinner" })));
    const ctl = bukaBesar(`Logbook ${a.nama}`, `${k.nama_mk} · kelas ${k.kelas}`, tb, null);
    ctl.dlg.classList.add("dlg-xl");
    try {
      const d = await rpc("logbook_asisten", { p_pendaftaran: a.pendaftaran_id });
      const L = d.logbook;
      ganti(tb, L.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Tanggal", "Jam", "Materi", "Jenis", "Hadir", "Dok.", "Diisi", "Catatan dosen"].map((t) => h("th", { text: t })))),
        h("tbody", null, L.map((l) => {
          const inp = h("input", { class: "input", value: l.catatan_dosen || "", placeholder: "Tulis catatan…", disabled: !d.bisa_catat });
          const b = h("button", { class: "btn btn-sm btn-primary", type: "button", disabled: !d.bisa_catat, title: "Simpan catatan" }, svg(IK.centang, 14));
          b.onclick = () => sibuk(b, async () => { try { await rpc("catatan_logbook", { p_id: l.id, p_catatan: inp.value }); toast("Catatan tersimpan.", "ok"); } catch (e) { galat(e); } }, "…");
          const terlambat = l.sumber === "impor" && l.created_at && l.created_at.slice(0, 10) > tambahHari(l.tanggal, 7);
          return h("tr", null, h("td", { class: "nowrap" }, tglIndo(l.tanggal, true), h("div", { class: "muted small", text: "Mg " + (l.minggu_ke || "—") })),
            h("td", { class: "nowrap small", text: l.jam_mulai ? `${l.jam_mulai}–${l.jam_selesai}` : "—" }), h("td", { text: l.materi }),
            h("td", { text: l.jenis === "Praktikum" ? "P" : "T" }), h("td", { class: "num", text: l.jumlah_hadir ?? "—" }),
            h("td", null, linkBtn(l.link_dokumentasi, "Lihat", IK.mata, "linkbtn") || "—"),
            h("td", { class: "small nowrap" }, l.created_at ? tglIndo(l.created_at, true) : "—", terlambat ? h("div", null, h("span", { class: "badge warn", title: "Diisi lebih dari 7 hari setelah tanggal pertemuan", text: "terlambat" })) : null),
            h("td", null, h("div", { class: "inline-form" }, inp, b)));
        })))) : h("p", { class: "muted", text: "Belum ada logbook." }));
    } catch (e) { ganti(tb, h("div", { class: "notice bad", text: pesanError(e) })); }
  }
  function formReviu(a, k) {
    const v = { isi: a.reviu ? a.reviu.isi : "", penilaian: a.reviu ? a.reviu.penilaian || "" : "" };
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan reviu");
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("simpan_reviu", { p_pendaftaran: a.pendaftaran_id, p_isi: v.isi, p_penilaian: v.penilaian || null }); ctl.tutup(true); toast("Reviu tersimpan.", "ok"); route(); }
      catch (e) { galat(e); }
    });
    const ctl = bukaBesar(`Reviu ${a.nama}`, `${k.nama_mk} · kelas ${k.kelas}`, h("div", { class: "form-grid" },
      h("div", { class: "field span-all" }, h("label", { text: "Penilaian umum" }), h("div", { class: "seg" }, ["Sangat baik", "Baik", "Cukup", "Kurang"].map((x) =>
        h("button", { type: "button", class: v.penilaian === x ? "active" : null, text: x, on: { click: (e) => { v.penilaian = v.penilaian === x ? "" : x;
          e.target.parentNode.querySelectorAll("button").forEach((b) => b.classList.toggle("active", b.textContent === v.penilaian)); } } })))),
      h("div", { class: "field span-all" }, h("label", { text: "Reviu kinerja" }), h("textarea", { class: "input", rows: 5, maxlength: 2000, value: v.isi,
        placeholder: "Kedisiplinan, penguasaan materi, komunikasi, kehadiran… (kosongkan untuk menghapus reviu)", on: { input: (e) => { v.isi = e.target.value; } } }),
        h("div", { class: "hint", text: "Reviu akan tampil kepada dosen pengampu bila mahasiswa ini mendaftar asisten lagi." }))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /* ================================================================ THL: presensi datang/pulang + logbook */
  // Jam datang & pulang memakai waktu server; lokasi dibaca browser hanya saat tombol ditekan dan diperiksa di database
  // (rpc presensi_datang / presensi_pulang). Logbook terbentuk saat presensi pulang, jadi tidak bisa diisi mundur.
  const jamTotal = (rows) => rows.reduce((x, l) => x + Number(l.jumlah_jam || 0), 0);
  const fmtJam = (n) => Number(n || 0).toLocaleString("id-ID", { maximumFractionDigits: 2 });
  const NAMA_HARI = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];
  const hariDari = (iso) => NAMA_HARI[new Date(iso + "T00:00:00").getDay()];
  const jamWib = (d) => d.toLocaleTimeString("en-GB", { timeZone: "Asia/Jakarta", hour: "2-digit", minute: "2-digit" });
  const tglWib = (d) => d.toLocaleDateString("en-CA", { timeZone: "Asia/Jakarta" });
  const teksJarak = (m) => (m === null || m === undefined ? "—" : m < 1000 ? `${Math.round(m)} m` : `${(m / 1000).toLocaleString("id-ID", { maximumFractionDigits: 1 })} km`);
  const ketArea = (r) => (r.area === "luar_area" ? ` (di luar area, ±${teksJarak(r.jarak)})` : r.area === "tanpa_lokasi" ? " (tanpa lokasi)" : "");
  function teksDurasi(ms) {
    const mnt = Math.max(0, Math.floor(ms / 60000)), j = Math.floor(mnt / 60), m = mnt % 60;
    return mnt < 1 ? "baru saja" : [j ? `${j} jam` : "", m ? `${m} menit` : ""].filter(Boolean).join(" ");
  }

  /* ---------- lokasi perangkat */
  const PERANGKAT = /iPhone|iPad|iPod/i.test(navigator.userAgent) ? "ios" : /Android/i.test(navigator.userAgent) ? "android" : "komputer";
  /** Judul & langkah untuk tiap sebab gagal (kunci = hint dari database atau dari posisiPerangkat). */
  const BANTUAN_LOKASI = {
    izin: ["Izinkan akses lokasi dulu", {
      android: "Ketuk ikon di kiri alamat situs → Izin → Lokasi → Izinkan, lalu coba lagi.",
      ios: "Buka Pengaturan iPhone → Privasi & Keamanan → Layanan Lokasi → Safari (atau Chrome) → Saat Menggunakan App, lalu muat ulang halaman ini.",
      komputer: "Klik ikon di kiri alamat situs → izinkan Lokasi, lalu coba lagi. Lebih mudah lewat HP." }],
    lokasi: ["Lokasi tidak terbaca", {
      android: "Nyalakan Lokasi/GPS di HP, dekati jendela atau keluar ruangan sebentar, lalu coba lagi.",
      ios: "Nyalakan Layanan Lokasi di Pengaturan, dekati jendela atau keluar ruangan sebentar, lalu coba lagi.",
      komputer: "Komputer sering tidak punya GPS. Buka Sistem Asisten dari HP untuk presensi." }],
    akurasi: ["Lokasi kurang akurat", {
      android: "Nyalakan GPS dan Akurasi Lokasi (Pengaturan → Lokasi), dekati jendela, lalu coba lagi.",
      ios: "Nyalakan Lokasi Persis untuk Safari (Pengaturan → Privasi & Keamanan → Layanan Lokasi), lalu coba lagi.",
      komputer: "Lokasi komputer biasanya hanya perkiraan. Buka Sistem Asisten dari HP untuk presensi." }],
    area: ["Anda di luar area presensi", "Bila sedang bertugas di luar kampus, minta pemantau THL mencatatkan kehadiran Anda."],
    aman: ["Browser ini tidak bisa membaca lokasi", "Buka MyDTGD lewat Chrome atau Safari versi terbaru, dengan alamat yang diawali https://."],
  };
  /** Posisi perangkat: dipantau sebentar, diambil yang paling akurat; langsung selesai bila sudah ≤ 30 m. */
  function posisiPerangkat(saatDapat) {
    return new Promise((ok, gagal) => {
      const galatLok = (hint, pesan) => Object.assign(new Error(pesan), { hint });
      if (!window.isSecureContext || !navigator.geolocation) { gagal(galatLok("aman", "Akses lokasi tidak tersedia di browser ini.")); return; }
      let baik = null, selesai = false, pantau = null, tunggu = null, batas = null;
      const tutup = (fn, v) => {
        if (selesai) return;
        selesai = true;
        clearTimeout(tunggu); clearTimeout(batas);
        if (pantau !== null) navigator.geolocation.clearWatch(pantau);
        fn(v);
      };
      const habis = () => (baik ? tutup(ok, baik) : tutup(gagal, galatLok("lokasi", "Lokasi perangkat belum terbaca.")));
      batas = setTimeout(habis, 60000);   // termasuk waktu menjawab permintaan izin
      pantau = navigator.geolocation.watchPosition((p) => {
        const akurasi = Math.round(p.coords.accuracy);
        if (!baik || akurasi < baik.akurasi) baik = { lat: p.coords.latitude, lng: p.coords.longitude, akurasi };
        if (saatDapat) saatDapat(baik);
        if (baik.akurasi <= 30) tutup(ok, baik);
        else if (tunggu === null) tunggu = setTimeout(habis, 8000);   // beri waktu GPS menajam
      }, (e) => {
        if (e.code === 1) tutup(gagal, galatLok("izin", "Browser belum diizinkan membaca lokasi perangkat."));
        else habis();
      }, { enableHighAccuracy: true, maximumAge: 0, timeout: 20000 });
      if (selesai) navigator.geolocation.clearWatch(pantau);
    });
  }
  /** Berkas baru sudah terpasang tetapi migrasi 20261231001000 belum dijalankan. */
  const presensiBelumSiap = () => halamanError("Presensi THL sedang disiapkan", "Pembaruan database belum selesai. Coba lagi beberapa saat lagi.");
  async function galatPresensi(e) {
    const b = BANTUAN_LOKASI[e && e.hint];
    if (b) {
      const langkah = typeof b[1] === "string" ? b[1] : b[1][PERANGKAT];
      await swal({ icon: "warning", title: b[0], text: `${pesanError(e)} ${langkah}`, html: h("div", { class: "swal-isi" }, h("p", { text: pesanError(e) }), h("p", { text: langkah })) });
      return;
    }
    toast(pesanError(e), "bad");
    if (/sudah presensi datang|sudah ditutup|tidak ditemukan|diisi mundur/i.test(pesanError(e))) route();   // keadaan di layar sudah basi
  }
  /** Baca lokasi lalu kirim. Bila lokasi tidak diwajibkan, tetap kirim walau GPS gagal (tercatat "tanpa lokasi"). */
  async function denganLokasi(btn, atur, kirim) {
    if (pratinjau()) { toast("Mode pratinjau: tombol hanya untuk melihat alur, tidak ada data yang disimpan.", "bad"); return; }
    let gagal = null;
    await sibuk(btn, async () => {
      try {
        let lok = null;
        try { lok = await posisiPerangkat((p) => { btn.textContent = `Mencari lokasi… ±${teksJarak(p.akurasi)}`; }); }
        catch (e) { if (atur.wajib) throw e; }
        btn.textContent = "Mencatat…";
        await kirim(lok);
      } catch (e) { gagal = e; }
    }, "Mencari lokasi…");
    if (gagal) await galatPresensi(gagal);
  }

  /** Kartu presensi hari ini: belum datang → sedang hadir (isi aktivitas) → selesai. */
  function kartuPresensi(d) {
    const atur = d.presensi || {}, sesi = d.sesi;
    const bisa = d.pekerjaan.filter((p) => (p.aktif !== false && p.anggota_saya !== false) || (sesi && p.id === sesi.pekerjaan_id));
    const namaPk = (id) => (d.pekerjaan.find((p) => p.id === id) || {}).nama || "—";
    const sudah = d.logbook.filter((l) => l.tanggal === d.hari_ini);
    const selisih = (Date.parse(d.sekarang) - Date.now()) || 0;            // jam server, bukan jam HP
    const kini = () => new Date(Date.now() + selisih);
    const jam = h("div", { class: "pre-jam", "aria-hidden": "true" });
    const lama = h("b");
    const pilihPk = (v) => (bisa.length > 1
      ? h("div", { class: "field" }, h("label", { for: "prePekerjaan", text: "Pekerjaan" }),
        h("select", { class: "input", id: "prePekerjaan", on: { change: (e) => { v.pk = e.target.value; } } },
          bisa.map((p) => h("option", { value: p.id, selected: p.id === v.pk, text: p.nama }))))
      : null);
    const aturan = atur.wajib
      ? `Harus berada di ${atur.tempat} (radius ${atur.radius} m). Lokasi hanya dibaca saat tombol ditekan; yang disimpan hanya jaraknya.`
      : "Lokasi sedang tidak diwajibkan, tetapi jarak Anda dari kampus tetap dicatat bila terbaca.";
    let isi;
    if (sesi) {
      const DRAF = "sa-thl-draf", draf = bacaLokal(DRAF);
      const v = { pk: sesi.pekerjaan_id, akt: draf && draf.id === sesi.id ? draf.teks : "" };
      const teks = h("textarea", { class: "input", id: "preAktivitas", rows: 4, maxlength: 3000, value: v.akt,
        placeholder: "Contoh: menyusun borang akreditasi kriteria 4, rapat koordinasi kurikulum",
        on: { input: (e) => { v.akt = e.target.value; simpanLokal(DRAF, { id: sesi.id, teks: v.akt }); } } });
      const btn = h("button", { class: "btn btn-primary pre-btn", type: "button" }, svg(IK.centang, 18), "Presensi pulang");
      btn.onclick = () => {
        if (v.akt.trim().length < 10) { toast("Tuliskan dulu aktivitas hari ini (minimal 10 huruf).", "bad"); teks.focus(); return; }
        denganLokasi(btn, atur, async (lok) => {
          const r = await rpc("presensi_pulang", { p_id: sesi.id, p_aktivitas: v.akt, p_lokasi: lok, p_pekerjaan: v.pk });
          simpanLokal(DRAF, null);
          toast(`Presensi pulang tercatat pukul ${r.jam_pulang} · ${fmtJam(r.jumlah_jam)} jam${ketArea(r)}.`, "ok");
          route();
        });
      };
      isi = [h("div", { class: "pre-status" }, h("span", { class: "badge ok", text: "Sedang hadir" }),
        h("span", null, "Datang pukul ", h("b", { text: sesi.jam_masuk }), " · ", lama, bisa.length > 1 ? null : ` · ${namaPk(sesi.pekerjaan_id)}`,
          sesi.area === "di_area" ? null : h("span", { class: "muted", text: ketArea(sesi) }))),
      pilihPk(v),
      h("div", { class: "field" }, h("label", { for: "preAktivitas", text: "Apa yang Anda kerjakan hari ini?" }), teks,
        h("div", { class: "hint", text: "Isian tersimpan sementara di perangkat ini. Lakukan presensi pulang sebelum hari berganti; bila terlewat, jam kerja hari ini tidak dihitung." })),
      h("div", { class: "pre-aksi" }, btn, h("p", { class: "muted small", text: aturan }))];
    } else {
      const akhir = d.logbook.length ? d.logbook[d.logbook.length - 1].pekerjaan_id : null;
      const v = { pk: (bisa.find((p) => p.id === akhir) || bisa[0] || {}).id };
      const btn = h("button", { class: "btn pre-btn " + (sudah.length ? "btn-outline" : "btn-primary"), type: "button" }, svg(IK.lokasi, 18), sudah.length ? "Presensi datang lagi" : "Presensi datang");
      btn.onclick = () => denganLokasi(btn, atur, async (lok) => {
        const r = await rpc("presensi_datang", { p_pekerjaan: v.pk, p_lokasi: lok });
        toast(`Presensi datang tercatat pukul ${r.jam_masuk}${ketArea(r)}.`, "ok");
        route();
      });
      isi = [sudah.length
        ? h("div", { class: "pre-status" }, h("span", { class: "badge ok", text: "Selesai hari ini" }),
          h("span", { text: `${sudah.map((l) => `${l.jam_masuk}–${l.jam_pulang}`).join(", ")} · ${fmtJam(jamTotal(sudah))} jam` }))
        : h("div", { class: "pre-status" }, h("span", { class: "badge dim", text: "Belum presensi" }), bisa.length > 1 ? null : h("span", { text: bisa[0] ? bisa[0].nama : "" })),
      pilihPk(v),
      h("div", { class: "pre-aksi" }, btn, h("p", { class: "muted small", text: aturan }))];
    }
    const kartu = h("section", { class: "card presensi " + (sesi ? "hadir" : sudah.length ? "selesai" : "belum"), "aria-live": "off", "aria-label": "Presensi hari ini" },
      h("div", null, h("div", { class: "eyebrow", text: "Presensi hari ini" }), h("h2", { text: `${hariDari(d.hari_ini)}, ${tglIndo(d.hari_ini)}` })), jam,
      h("div", { class: "pre-isi" }, isi));
    const detak = () => {
      ganti(jam, jamWib(kini()), h("small", { text: "WIB" }));
      if (sesi) lama.textContent = teksDurasi(kini() - Date.parse(sesi.masuk_at));
    };
    detak();
    const t = setInterval(() => {
      if (!kartu.isConnected) clearInterval(t);
      else if (tglWib(kini()) !== d.hari_ini) { clearInterval(t); route(); }   // hari berganti saat halaman terbuka
      else detak();
    }, 10000);
    return kartu;
  }

  async function halamanThl(param) {
    renderNav("thl");
    if (!thl()) { location.hash = "#/"; return; }
    memuat();
    const tahun = Number(param.get("t")) || Number(hariIniDb().slice(0, 4));
    const d = await rpc("thl_saya", { p_tahun: tahun });
    if (!d.presensi) { presensiBelumSiap(); return; }
    me.hari_ini = d.hari_ini;
    if (pratinjau() && !d.pekerjaan.length) Object.assign(d, contohThl());
    const st = { bulan: param.get("b") || (tahun === Number(hariIniDb().slice(0, 4)) ? hariIniDb().slice(0, 7) : `${tahun}-12`) };
    const isi = h("div", { class: "grid" });
    const opsiBulan = () => Array.from({ length: 12 }, (_, i) => [`${tahun}-${String(i + 1).padStart(2, "0")}`, BLN[i]]);
    const gambar = () => {
      ganti(isi, d.pekerjaan.length ? d.pekerjaan.map((p) => {
        const L = d.logbook.filter((l) => l.pekerjaan_id === p.id && l.tanggal.startsWith(st.bulan));
        return h("article", { class: "card" },
          h("div", { class: "mk-head" }, h("div", null, h("span", { class: "badge", text: String(p.tahun) }), p.media ? h("span", { class: "badge gold", text: "Tim media" }) : null,
            h("h3", { text: p.nama }), h("div", { class: "muted small", text: "PIC: " + (kodeDosen(p.dosen) || "—") + (p.dosen[0] ? ` · Ketua tim: ${p.dosen[0].nama}` : "") })),
            h("div", { class: "actions" },
              h("button", { class: "btn btn-sm btn-outline", type: "button", disabled: !L.length, on: { click: () => laporanThl(p, L, d.profil) } }, svg(IK.unduh, 15), "Laporan bulan ini"))),
          h("div", { class: "table-wrap", style: { "margin-top": "10px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Tanggal", "Datang–pulang", "Aktivitas", "Durasi", ""].map((t, i) => h("th", { class: i === 3 ? "num" : null, text: t })))),
            h("tbody", null, L.length ? L.map((l) => h("tr", null, h("td", { class: "nowrap" }, h("b", { text: tglIndo(l.tanggal, true) }), h("div", { class: "muted small", text: hariDari(l.tanggal) })),
              h("td", { class: "nowrap", text: `${l.jam_masuk}–${l.jam_pulang}` }),
              h("td", { class: "prewrap" }, l.aktivitas, l.dikoreksi ? h("div", { class: "muted small", text: `Dikoreksi pemantau: ${l.alasan_koreksi}` }) : null),
              h("td", { class: "num", text: fmtJam(l.jumlah_jam) + " jam" }),
              h("td", { class: "row-actions" }, l.bisa_ubah ? h("button", { class: "ibtn", type: "button", title: "Perbaiki aktivitas (hanya hari ini)", "aria-label": "Perbaiki aktivitas", on: { click: () => formAktivitasThl(d, l) } }, svg(IK.pena, 16)) : null)))
              : h("tr", null, h("td", { colspan: 5, class: "muted", style: { "text-align": "center", padding: "16px" }, text: "Belum ada logbook bulan ini." }))),
            L.length ? h("tfoot", null, h("tr", null, h("td", { colspan: 3, style: { "text-align": "right" } }, h("b", { text: "Total" })),
              h("td", { class: "num" }, h("b", { text: `${new Set(L.map((l) => l.tanggal)).size} hari · ${fmtJam(jamTotal(L))} jam` })), h("td"))) : null)));
      }) : h("div", { class: "empty" }, h("h2", { text: "Belum terdaftar di pekerjaan THL" }), h("p", { class: "muted", text: "Hubungi pemantau THL agar Anda ditambahkan ke pekerjaan." })));
    };
    const profil = d.profil || {}, lupa = d.tanpa_pulang || [];
    const adaPk = d.sesi || d.pekerjaan.some((p) => p.aktif !== false && p.anggota_saya !== false);
    tampil(pageHead("THL", "Presensi & logbook THL", "Presensi datang saat tiba di kampus, lalu presensi pulang sambil mengisi logbook. Jam tercatat otomatis.",
      h("button", { class: "btn btn-outline", type: "button", on: { click: () => formProfilThl(profil) } }, svg(IK.pena, 16), "Profil THL")),
    adaPk ? kartuPresensi(d) : null,
    lupa.length ? h("div", { class: "notice warn" }, h("span", null, h("strong", { text: "Presensi pulang terlewat: " }),
      lupa.map((x) => `${tglIndo(x.tanggal, true)} (datang ${x.jam_masuk})`).join(", ") + ". Jam kerjanya belum dihitung; minta pemantau THL mengoreksinya.")) : null,
    h("div", { class: "filters" }, fSel("Bulan", opsiBulan(), st.bulan, (v) => { st.bulan = v; gambar(); }),
      fSel("Tahun", [...new Set([tahun, Number(hariIniDb().slice(0, 4)), Number(hariIniDb().slice(0, 4)) - 1])].sort().reverse().map((y) => [y, y]), tahun, (v) => { location.hash = `#/thl?t=${v}`; }),
      h("div", { class: "field grow muted small", style: { "align-self": "center" }, text: `Nama panggilan: ${profil.nama_panggilan || "—"} · HP: ${profil.no_hp || "—"}` })), isi);
    gambar();
  }
  function formProfilThl(p) {
    const v = { nama_panggilan: p.nama_panggilan || "", no_hp: p.no_hp || "" };
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("simpan_profil_thl", { p_nama_panggilan: v.nama_panggilan, p_no_hp: v.no_hp }); ctl.tutup(true); toast("Profil tersimpan.", "ok"); route(); } catch (e) { galat(e); }
    });
    const ctl = bukaBesar("Profil THL", me.nama, h("div", { class: "form-grid" },
      h("div", { class: "field" }, h("label", { text: "Nama panggilan" }), h("input", { class: "input", value: v.nama_panggilan, maxlength: 40, on: { input: (e) => { v.nama_panggilan = e.target.value; } } }),
        h("div", { class: "hint", text: "Ditampilkan di Tracker Media (desainer/copywriter)." })),
      h("div", { class: "field" }, h("label", { text: "No. HP" }), h("input", { class: "input", type: "tel", value: v.no_hp, on: { input: (e) => { v.no_hp = e.target.value; } } }))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }
  /** Perbaiki aktivitas/pekerjaan logbook hari ini. Jam presensi tidak bisa diubah. */
  function formAktivitasThl(d, l) {
    const v = { aktivitas: l.aktivitas, pekerjaan_id: l.pekerjaan_id };
    const pk = d.pekerjaan.filter((p) => p.id === l.pekerjaan_id || (p.aktif !== false && p.anggota_saya !== false));
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("simpan_logbook_thl", { p_id: l.id, p: v }); ctl.tutup(true); toast("Aktivitas tersimpan.", "ok"); route(); } catch (e) { galat(e); }
    });
    const ctl = bukaBesar("Perbaiki aktivitas", `${tglIndo(l.tanggal)} · ${l.jam_masuk}–${l.jam_pulang}`, h("div", { class: "form-grid" },
      pk.length > 1 ? h("div", { class: "field span-all" }, h("label", { text: "Pekerjaan" }), h("select", { class: "input", on: { change: (e) => { v.pekerjaan_id = e.target.value; } } },
        pk.map((p) => h("option", { value: p.id, selected: p.id === v.pekerjaan_id, text: p.nama })))) : null,
      h("div", { class: "field span-all" }, h("label", { text: "Aktivitas" }), h("textarea", { class: "input", rows: 5, maxlength: 3000, value: v.aktivitas, on: { input: (e) => { v.aktivitas = e.target.value; } } }),
        h("div", { class: "hint", text: "Hanya bisa diperbaiki sampai hari ini berakhir. Jam presensi tidak bisa diubah." }))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }
  function laporanThl(p, L, profil) {
    const ketua = p.dosen[0] || {};
    const [y, m] = L[0].tanggal.split("-");
    const bulanNama = BLN[Number(m) - 1];
    let pad = null;
    const kanvas = h("canvas", { class: "ttd-pad", width: 600, height: 220, "aria-label": "Kotak tanda tangan" });
    const bWord = h("button", { class: "btn btn-outline", type: "button" }, svg(IK.unduh, 16), "Word (.docx)");
    const bPdf = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.unduh, 16), "PDF + tanda tangan");
    const total = jamTotal(L);
    bWord.onclick = () => sibuk(bWord, async () => {
      try {
        await renderDocx("template/Template_Laporan_THL.docx", { NamaAsisten: me.nama, NamaPekerjaan: p.nama, Bulan: bulanNama, Tahun: y,
          logs: L.map((l, i) => ({ No: i + 1, Hari: hariDari(l.tanggal), Tanggal: Number(l.tanggal.slice(8)), JamMasuk: l.jam_masuk, JamPulang: l.jam_pulang,
            Jam: fmtJam(l.jumlah_jam), Aktivitas: l.aktivitas })), JumlahHari: new Set(L.map((l) => l.tanggal)).size, JumlahJam: fmtJam(total),
          TanggalHariIni: tglPanjang(), Dosen1: ketua.nama || "", NIP: ketua.nip || "-" }, `Laporan_THL_${p.nama}_${bulanNama}_${y}_${me.nama}.docx`);
        toast("Laporan diunduh.", "ok");
      } catch (e) { toast(pesanError(e), "bad"); }
    }, "Menyusun…");
    bPdf.onclick = () => sibuk(bPdf, async () => {
      if (!pad || pad.isEmpty()) { toast("Tanda tangani dulu di kotak.", "bad"); return; }
      try { await pdfThl(p, L, ketua, bulanNama, y, pad.toDataURL("image/png")); toast("PDF diunduh.", "ok"); } catch (e) { toast(pesanError(e), "bad"); }
    }, "Menyusun…");
    const ctl = bukaBesar(`Laporan ${bulanNama} ${y}`, p.nama, h("div", null,
      h("dl", { class: "kv" }, h("dt", { text: "Jumlah" }), h("dd", { text: `${new Set(L.map((l) => l.tanggal)).size} hari · ${fmtJam(total)} jam` }),
        h("dt", { text: "Ketua tim" }), h("dd", { text: ketua.nama ? `${ketua.nama}${ketua.nip ? " · NIP " + ketua.nip : ""}` : "— (belum diatur)" })),
      h("p", { class: "small", style: { margin: "12px 0 6px" }, text: "Tanda tangan digital (untuk PDF daftar hadir):" }), kanvas,
      h("div", { class: "actions", style: { "margin-top": "6px" } }, h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus tanda tangan", on: { click: () => pad && pad.clear() } }))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => ctl.tutup(true) } }), bWord, bPdf]);
    muatSkrip("js/vendor/signature_pad-4.0.0.umd.min.js").then(() => {
      const r = Math.max(window.devicePixelRatio || 1, 1);
      kanvas.width = kanvas.offsetWidth * r; kanvas.height = kanvas.offsetHeight * r; kanvas.getContext("2d").scale(r, r);
      pad = new window.SignaturePad(kanvas, { penColor: "#0b1f3a" });
    }).catch((e) => toast(pesanError(e), "bad"));
  }
  async function pdfThl(p, L, ketua, bulanNama, y, ttd) {
    await muatSkrip("js/vendor/jspdf-2.5.1.umd.min.js");
    await muatSkrip("js/vendor/jspdf.plugin.autotable-3.5.25.min.js");
    const doc = new window.jspdf.jsPDF("p", "mm", "a4");
    doc.setFont("times", "bold"); doc.setFontSize(14); doc.text("DAFTAR HADIR TENAGA LEPAS", 105, 20, { align: "center" });
    doc.setFont("times", "normal"); doc.setFontSize(12);
    [["Nama", me.nama], ["Instansi/Dept", "Departemen Teknik Geodesi"], ["Pekerjaan", p.nama], ["Periode", `${bulanNama} ${y}`]].forEach(([a, b], i) => {
      doc.text(a, 20, 35 + i * 7); doc.text(": " + b, 55, 35 + i * 7);
    });
    const total = jamTotal(L);
    doc.autoTable({
      startY: 62, margin: { left: 20, right: 20 }, theme: "grid",
      head: [["No", "Hari", "Tgl", "Masuk", "Pulang", "Jam", "Hari", "Tanda Tangan", "Ket."]],
      body: L.map((l, i) => [i + 1, hariDari(l.tanggal), Number(l.tanggal.slice(8)), l.jam_masuk, l.jam_pulang, fmtJam(l.jumlah_jam), "1", "", l.aktivitas]),
      foot: [[{ content: "JUMLAH", colSpan: 5, styles: { halign: "center" } }, fmtJam(total), String(new Set(L.map((l) => l.tanggal)).size), { content: "", colSpan: 2 }]],
      headStyles: { fillColor: [255, 255, 255], textColor: 0, lineColor: 0, lineWidth: 0.2, font: "times", fontStyle: "bold", halign: "center" },
      footStyles: { fillColor: [255, 255, 255], textColor: 0, lineColor: 0, lineWidth: 0.2, font: "times", fontStyle: "bold", halign: "center" },
      styles: { font: "times", fontSize: 9.5, textColor: 0, lineColor: 0, lineWidth: 0.2 },
      columnStyles: { 0: { halign: "center", cellWidth: 9 }, 2: { halign: "center", cellWidth: 9 }, 5: { halign: "center" }, 6: { halign: "center", cellWidth: 9 }, 7: { cellWidth: 24 }, 8: { cellWidth: 48 } },
      didDrawCell: (c) => { if (c.column.index === 7 && c.cell.section === "body") doc.addImage(ttd, "PNG", c.cell.x + c.cell.width / 2 - 9, c.cell.y + c.cell.height / 2 - 3.5, 18, 7); },
    });
    let yy = doc.lastAutoTable.finalY + 15;
    if (yy > 220) { doc.addPage(); yy = 30; }
    doc.text("Mengetahui,", 20, yy); doc.text(`Ketua Tim ${p.nama}`.slice(0, 48), 20, yy + 6);
    doc.text(ketua.nama || "", 20, yy + 40); doc.text("NIP. " + (ketua.nip || "-"), 20, yy + 46);
    doc.text(`Yogyakarta, ${tglPanjang()}`, 125, yy); doc.text("Pembuat Daftar", 125, yy + 6);
    doc.addImage(ttd, "PNG", 122, yy + 9, 55, 26); doc.text(me.nama, 125, yy + 40);
    doc.save(`Daftar_Hadir_THL_${bulanNama}_${y}_${me.nama}.pdf`.replace(/[\\/:*?"<>|]+/g, "_"));
  }

  /* ================================================================ PEMANTAU: monitor THL + presensi + kelola pekerjaan */
  const TITIK_DTGD = { lat: -7.7640957, lng: 110.3726583 };   // Departemen Teknik Geodesi (sama dengan bawaan di database)
  const TANDA_AREA = { luar_area: ["Di luar area", "warn"], tanpa_lokasi: ["Tanpa lokasi", "dim"] };
  const petaUrl = (a) => `https://www.google.com/maps?q=${a.lat},${a.lng}`;
  function jarakM(a, b) {
    const r = Math.PI / 180, x = Math.sin(((b.lat - a.lat) * r) / 2), y = Math.sin(((b.lng - a.lng) * r) / 2);
    return 2 * 6371008.8 * Math.asin(Math.min(1, Math.sqrt(x * x + Math.cos(a.lat * r) * Math.cos(b.lat * r) * y * y)));
  }
  /** Bukti lokasi satu logbook/sesi: jarak saat datang / pulang + tanda bila di luar area. */
  function buktiLokasi(masuk, pulang) {
    const bagian = [masuk, pulang].filter(Boolean);
    if (!bagian.length) return null;
    const teks = bagian.map((b) => (b.jarak === null || b.jarak === undefined ? "—" : teksJarak(b.jarak))).join(" / ");
    const tanda = [...new Set(bagian.map((b) => b.area))].filter((a) => TANDA_AREA[a]);
    return [h("span", { class: "nowrap", title: "Jarak dari titik presensi saat datang / pulang", text: teks }), tanda.map((a) => h("span", { class: "badge " + TANDA_AREA[a][1], text: TANDA_AREA[a][0] }))];
  }
  const buktiLog = (l) => (l.presensi ? buktiLokasi({ area: l.presensi.masuk_area, jarak: l.presensi.masuk_jarak },
    l.presensi.pulang_area ? { area: l.presensi.pulang_area, jarak: l.presensi.pulang_jarak } : null) : null);
  const catatanKoreksi = (l) => (l.alasan_koreksi
    ? h("div", { class: "muted small", text: `${l.sumber === "koreksi" && !l.presensi ? "Dicatat" : "Dikoreksi"} ${l.dikoreksi_oleh || "pemantau"}: ${l.alasan_koreksi}` }) : null);

  async function halamanMonitorThl(param) {
    renderNav("monthl");
    if (!pemantau()) { location.hash = "#/"; return; }
    memuat();
    const tab = param.get("tab") || "presensi";
    const hariParam = /^\d{4}-\d{2}-\d{2}$/.test(param.get("h") || "") ? param.get("h") : null;
    const bulan = (hariParam && tab === "presensi" ? hariParam.slice(0, 7) : param.get("b")) || hariIniDb().slice(0, 7);
    const d = await rpc("thl_monitor", { p_bulan: bulan });
    if (!d.presensi) { presensiBelumSiap(); return; }
    me.hari_ini = d.hari_ini;
    const pk = new Map(d.pekerjaan.map((p) => [p.id, p]));
    const thn = bulan.slice(0, 4);
    const lupa = d.terbuka.filter((s) => !s.hari_ini).length;
    const navTab = tabs([[`#/monitor-thl?b=${bulan}`, "Presensi", "presensi", lupa], [`#/monitor-thl?tab=logbook&b=${bulan}`, "Logbook bulanan", "logbook"],
      [`#/monitor-thl?tab=rekap&b=${bulan}`, `Rekap ${thn}`, "rekap"], [`#/monitor-thl?tab=pekerjaan&b=${bulan}`, "Pekerjaan & anggota", "pekerjaan"]], tab);
    const opsiBulan = Array.from({ length: 24 }, (_, i) => { const dt = new Date(Number(hariIniDb().slice(0, 4)), Number(hariIniDb().slice(5, 7)) - 1 - i, 1);
      return [`${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, "0")}`, `${BLN[dt.getMonth()]} ${dt.getFullYear()}`]; });
    let konten;
    if (tab === "pekerjaan") konten = kelolaPekerjaan(d);
    else if (tab === "presensi") konten = tabPresensi(d, pk, bulan, hariParam);
    else if (tab === "rekap") {
      const bulanTh = Array.from({ length: 12 }, (_, i) => `${thn}-${String(i + 1).padStart(2, "0")}`);
      konten = h("div", { class: "card table-wrap" }, h("table", { class: "data rekap" },
        h("thead", null, h("tr", null, h("th", { text: "THL" }), bulanTh.map((b) => h("th", { class: "num", text: BLN[Number(b.slice(5)) - 1].slice(0, 3) })), h("th", { class: "num", text: "Total" }))),
        h("tbody", null, d.thl.map((t) => { const tot = Object.values(t.rekap || {}).reduce((x, r) => x + Number(r.jam || 0), 0);
          return h("tr", null, h("td", null, h("b", { text: t.nama_panggilan || t.nama }), h("div", { class: "muted small", text: t.nama })),
            bulanTh.map((b) => { const r = (t.rekap || {})[b]; return h("td", { class: "num small" }, r ? [h("b", { text: fmtJam(r.jam) }), h("div", { class: "muted", text: r.hari + " hr" })] : h("span", { class: "muted", text: "—" })); }),
            h("td", { class: "num" }, h("b", { text: fmtJam(tot) })));
        }))), h("p", { class: "muted small", style: { "margin-top": "8px" }, text: "Angka = jam kerja (dan jumlah hari) per bulan dari logbook THL. Hari tanpa presensi pulang belum dihitung." }));
    } else {
      const st = { pk: "" };
      const isi = h("div", { class: "grid" });
      const gambar = () => ganti(isi, d.thl.filter((t) => !st.pk || t.pekerjaan.includes(st.pk)).map((t) => {
        const L = d.logbook.filter((l) => l.orang_id === t.id && (!st.pk || l.pekerjaan_id === st.pk));
        return h("details", { class: "card kelas-det", open: L.length > 0 },
          h("summary", null, h("div", { class: "sum-l" }, h("b", { text: `${t.nama}${t.nama_panggilan ? " (" + t.nama_panggilan + ")" : ""}` }),
            h("span", { class: "muted small", text: `${t.email} · ${t.pekerjaan.map((x) => (pk.get(x) || {}).nama).filter(Boolean).join(", ") || "—"}` })),
            h("div", { class: "sum-r" }, h("span", { class: "badge " + (L.length ? "ok" : "dim"), text: `${new Set(L.map((l) => l.tanggal)).size} hari · ${fmtJam(jamTotal(L))} jam` }))),
          L.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" }, h("thead", null, h("tr", null, ["Tanggal", "Pekerjaan", "Datang–pulang", "Aktivitas", "Durasi", ""].map((x, i) => h("th", { class: i === 4 ? "num" : null, text: x })))),
            h("tbody", null, L.map((l) => h("tr", null, h("td", { class: "nowrap" }, h("b", { text: tglIndo(l.tanggal, true) }), h("div", { class: "muted small", text: hariDari(l.tanggal) })),
              h("td", { class: "small", text: (pk.get(l.pekerjaan_id) || {}).nama || "—" }),
              h("td", null, h("div", { class: "nowrap", text: `${l.jam_masuk}–${l.jam_pulang}` }), h("div", { class: "bukti muted small" }, buktiLog(l))),
              h("td", { class: "prewrap" }, l.aktivitas, catatanKoreksi(l)), h("td", { class: "num", text: fmtJam(l.jumlah_jam) }), h("td", null, aksiLog(d, l)))))))
            : h("p", { class: "muted", style: { padding: "8px 4px" }, text: "Tidak ada logbook bulan ini." }));
      }));
      konten = h("div", null, h("div", { class: "filters" }, fSel("Pekerjaan", [["", "Semua pekerjaan"], ...d.pekerjaan.map((p) => [p.id, `${p.nama} (${p.tahun})`])], "", (v) => { st.pk = v; gambar(); })), isi);
      gambar();
    }
    tampil(pageHead("Pemantau THL", "Monitor THL", "Presensi dan logbook harian seluruh THL, rekap jam per bulan, serta pengelolaan pekerjaan & anggota.",
      tab === "presensi" ? null : fSel("Bulan", opsiBulan, bulan, (v) => { location.hash = `#/monitor-thl?tab=${tab}&b=${v}`; })), navTab, konten);
  }
  const aksiLog = (d, l) => h("div", { class: "row-actions" },
    h("button", { class: "ibtn", type: "button", title: "Koreksi", "aria-label": "Koreksi", on: { click: () => formKoreksi(d, { l }) } }, svg(IK.pena, 16)),
    h("button", { class: "ibtn danger", type: "button", title: "Hapus", "aria-label": "Hapus", on: { click: async () => {
      if (!(await dialog({ title: "Hapus catatan ini?", body: `${tglIndo(l.tanggal)} · ${l.jam_masuk}–${l.jam_pulang} · ${l.aktivitas.slice(0, 80)}`, ok: "Hapus", danger: true }))) return;
      try { await rpc("hapus_logbook_thl", { p_id: l.id }); toast("Catatan dihapus.", "ok"); route(); } catch (e) { galat(e); }
    } } }, svg(IK.hapus, 16)));

  /** Tab Presensi: siapa datang/pulang jam berapa pada satu hari, sesi yang perlu dikoreksi, dan area presensi. */
  function tabPresensi(d, pk, bulan, hariParam) {
    const adaHari = d.logbook.map((l) => l.tanggal).concat(d.terbuka.map((s) => s.tanggal)).sort();
    const hari = hariParam || (bulan === d.hari_ini.slice(0, 7) ? d.hari_ini : adaHari[adaHari.length - 1] || `${bulan}-01`);
    const kini = hari === d.hari_ini, a = d.presensi;
    const nama = (t) => h("td", null, h("b", { text: t.nama_panggilan || t.nama }), h("div", { class: "muted small", text: t.nama }));
    const namaPk = (id) => (pk.get(id) || {}).nama || "—";
    const ke = (iso) => { location.hash = `#/monitor-thl?h=${iso}`; };
    const baris = [], hitung = { hadir: 0, selesai: 0, kosong: 0 };
    d.thl.forEach((t) => {
      const L = d.logbook.filter((l) => l.orang_id === t.id && l.tanggal === hari);
      const S = d.terbuka.filter((s) => s.orang_id === t.id && s.tanggal === hari);
      if (!L.length && !S.length) {
        if (t.pegawai || !t.aktif || !t.pekerjaan.some((x) => (pk.get(x) || {}).aktif)) return;   // tendik media punya presensi sendiri
        hitung.kosong += 1;
        baris.push([3, t.nama, h("tr", { class: "redup" }, nama(t), h("td", { colspan: 5, class: "muted", text: kini ? "Belum presensi" : "Tidak ada presensi" }), h("td"))]);
        return;
      }
      if (S.length) hitung.hadir += 1; else hitung.selesai += 1;
      S.forEach((s) => baris.push([kini ? 0 : 1, s.jam_masuk, h("tr", null, nama(t), h("td", { class: "jam", text: s.jam_masuk }),
        h("td", null, h("span", { class: "badge " + (kini ? "ok" : "warn"), text: kini ? "Sedang hadir" : "Tanpa presensi pulang" })), h("td", { class: "num muted", text: "—" }),
        h("td", { class: "bukti small" }, buktiLokasi(s)), h("td", { class: "small muted", text: namaPk(s.pekerjaan_id) }), h("td", null, aksiSesi(d, s, t)))]));
      L.forEach((l) => baris.push([2, l.jam_masuk, h("tr", null, nama(t), h("td", { class: "jam", text: l.jam_masuk }), h("td", { class: "jam", text: l.jam_pulang }),
        h("td", { class: "num", text: fmtJam(l.jumlah_jam) + " jam" }), h("td", { class: "bukti small" }, buktiLog(l) || h("span", { class: "muted", text: l.sumber === "koreksi" ? "—" : "Isian manual" })),
        h("td", { class: "small prewrap" }, h("div", { class: "muted", text: namaPk(l.pekerjaan_id) }), l.aktivitas, catatanKoreksi(l)), h("td", null, aksiLog(d, l)))]));
    });
    baris.sort((x, y) => x[0] - y[0] || String(x[1]).localeCompare(String(y[1])));
    const lupa = d.terbuka.filter((s) => !s.hari_ini);
    const orang = new Map(d.thl.map((t) => [t.id, t]));
    const maju = tambahHari(hari, 1);
    return h("div", null,
      h("div", { class: "filters" },
        h("button", { class: "ibtn", type: "button", "aria-label": "Hari sebelumnya", title: "Hari sebelumnya", on: { click: () => ke(tambahHari(hari, -1)) } }, svg("M15 18l-6-6 6-6", 16)),
        h("div", { class: "field" }, h("label", { for: "monHari", text: "Tanggal" }), h("input", { class: "input", id: "monHari", type: "date", value: hari, max: d.hari_ini, on: { change: (e) => { if (e.target.value) ke(e.target.value); } } })),
        h("button", { class: "ibtn", type: "button", "aria-label": "Hari berikutnya", title: "Hari berikutnya", disabled: maju > d.hari_ini, on: { click: () => ke(maju) } }, svg("M9 18l6-6-6-6", 16)),
        h("div", { class: "field grow muted small", style: { "align-self": "center" }, text: `${hariDari(hari)}, ${tglIndo(hari)}${kini ? " (hari ini)" : ""}` }),
        h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formKoreksi(d, { tanggal: hari }) } }, svg(IK.tambah, 15), "Catat manual"),
        h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => csvPresensi(d, pk, bulan) } }, svg(IK.unduh, 15), `CSV ${BLN[Number(bulan.slice(5)) - 1]}`)),
      h("div", { class: "stats" },
        kini ? stat("Sedang hadir", angka(hitung.hadir), "sudah datang, belum pulang", "var(--green-600)") : stat("Tanpa presensi pulang", angka(hitung.hadir), "pada hari ini", "var(--amber-600)"),
        stat(kini ? "Sudah pulang" : "Hadir lengkap", angka(hitung.selesai), "logbook terisi", "var(--blue-500)"),
        stat(kini ? "Belum presensi" : "Tidak ada presensi", angka(hitung.kosong), "THL dengan pekerjaan aktif", "var(--ink-300)"),
        stat("Perlu koreksi", angka(lupa.length), `lupa presensi pulang di ${BLN[Number(bulan.slice(5)) - 1]}`, lupa.length ? "var(--amber-600)" : "var(--ink-300)")),
      h("div", { class: "table-wrap" }, h("table", { class: "data presensi-tabel" },
        h("thead", null, h("tr", null, ["THL", "Datang", "Pulang", "Durasi", "Jarak datang / pulang", "Aktivitas", ""].map((x, i) => h("th", { class: i === 3 ? "num" : null, text: x })))),
        h("tbody", null, baris.length ? baris.map((b) => b[2]) : h("tr", null, h("td", { colspan: 7, class: "muted", style: { "text-align": "center", padding: "18px" }, text: "Belum ada THL dengan pekerjaan aktif." }))))),
      lupa.length ? h("div", { class: "card", style: { "margin-top": "16px" } }, h("h2", { text: "Lupa presensi pulang" }),
        h("p", { class: "muted small", style: { "margin-bottom": "10px" }, text: "Jam kerja hari-hari ini belum dihitung. Koreksi dengan jam pulang sebenarnya, atau hapus bila salah tekan." }),
        h("div", { class: "table-wrap" }, h("table", { class: "data" }, h("tbody", null, lupa.map((s) => { const t = orang.get(s.orang_id) || { nama: "—" };
          return h("tr", null, h("td", { class: "nowrap" }, h("b", { text: tglIndo(s.tanggal, true) }), h("div", { class: "muted small", text: hariDari(s.tanggal) })), nama(t),
            h("td", { class: "small", text: namaPk(s.pekerjaan_id) }), h("td", { class: "nowrap", text: `Datang ${s.jam_masuk}` }), h("td", null, aksiSesi(d, s, t)));
        }))))) : null,
      h("div", { class: "notice area-presensi " + (a.wajib ? "info" : "warn") }, svg(IK.lokasi, 18),
        h("span", { class: "grow" }, h("strong", { text: a.wajib ? "Area presensi: " : "Lokasi tidak diwajibkan. " }),
          a.wajib ? `${a.tempat}, radius ${a.radius} m (GPS dengan akurasi lebih buruk dari ${a.akurasi} m ditolak). ` : "Presensi dari mana pun tercatat dan diberi tanda bila di luar area. ",
          h("a", { href: petaUrl(a), target: "_blank", rel: "noopener noreferrer", text: "Lihat titik di peta" })),
        h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formAreaPresensi(a) } }, svg(IK.pena, 15), "Atur area")));
  }
  const aksiSesi = (d, s, t) => h("div", { class: "row-actions" },
    h("button", { class: "ibtn", type: "button", title: "Koreksi: isi jam pulang", "aria-label": `Koreksi presensi ${t.nama}`, on: { click: () => formKoreksi(d, { s }) } }, svg(IK.pena, 16)),
    h("button", { class: "ibtn danger", type: "button", title: "Hapus", "aria-label": `Hapus presensi ${t.nama}`, on: { click: async () => {
      if (!(await dialog({ title: "Hapus presensi ini?", body: `${t.nama} · ${tglIndo(s.tanggal)} · datang ${s.jam_masuk}`, ok: "Hapus", danger: true }))) return;
      try { await rpc("hapus_presensi", { p_id: s.id }); toast("Presensi dihapus.", "ok"); route(); } catch (e) { galat(e); }
    } } }, svg(IK.hapus, 16)));

  function csvPresensi(d, pk, bulan) {
    const orang = new Map(d.thl.map((t) => [t.id, t]));
    const CARA = { presensi: "Presensi lokasi", koreksi: "Dicatat pemantau" };
    const area = (x) => (x === "di_area" ? "Di area" : (TANDA_AREA[x] || [""])[0]);
    const rows = d.logbook.map((l) => { const s = l.presensi || {}; return [l.tanggal, hariDari(l.tanggal), l.orang_id, l.pekerjaan_id, l.jam_masuk, l.jam_pulang, l.jumlah_jam, l.aktivitas,
      CARA[l.sumber] || "Isian manual", s.masuk_jarak, area(s.masuk_area), s.pulang_jarak, area(s.pulang_area), l.alasan_koreksi ? `${l.dikoreksi_oleh || "pemantau"}: ${l.alasan_koreksi}` : ""]; })
      .concat(d.terbuka.map((s) => [s.tanggal, hariDari(s.tanggal), s.orang_id, s.pekerjaan_id, s.jam_masuk, "", "", "", s.hari_ini ? "Sedang hadir" : "Tanpa presensi pulang", s.jarak, area(s.area), "", "", ""]));
    if (!rows.length) { toast("Belum ada presensi atau logbook pada bulan ini.", "bad"); return; }
    rows.sort((x, y) => `${x[0]} ${x[4]}`.localeCompare(`${y[0]} ${y[4]}`));
    unduhCsv(`Presensi_THL_${bulan}.csv`, [["Tanggal", "Hari", "Nama", "Pekerjaan", "Datang", "Pulang", "Durasi (jam)", "Aktivitas", "Cara catat", "Jarak datang (m)", "Area datang", "Jarak pulang (m)", "Area pulang", "Koreksi"].map(csvEsc).join(",")]
      .concat(rows.map((r) => r.map((x, i) => csvEsc(i === 2 ? (orang.get(x) || {}).nama : i === 3 ? (pk.get(x) || {}).nama : x)).join(","))));
  }

  /** Koreksi logbook (l), tutup sesi yang lupa pulang (s), atau catat kehadiran manual (keduanya kosong). */
  function formKoreksi(d, { l = null, s = null, tanggal = null } = {}) {
    const x = l || s || {};
    const v = { orang_id: x.orang_id || "", pekerjaan_id: x.pekerjaan_id || "", tanggal: x.tanggal || tanggal || d.hari_ini, jam_masuk: x.jam_masuk || "08:00",
      jam_pulang: l ? l.jam_pulang : s ? "" : "16:00", aktivitas: l ? l.aktivitas : "", alasan: "" };
    const orang = () => d.thl.find((t) => t.id === v.orang_id);
    const f = (label, key, attr = {}) => h("div", { class: "field " + (attr.cls || "") }, h("label", { text: label }), h(attr.tag || "input", { class: "input", type: attr.type || (attr.tag ? null : "text"), value: v[key],
      max: attr.max, disabled: attr.disabled, rows: attr.rows, list: attr.list, maxlength: attr.maxlength, placeholder: attr.placeholder, on: { input: (e) => { v[key] = e.target.value; } } }), attr.hint ? h("div", { class: "hint", text: attr.hint }) : null);
    const kotakPk = h("div", { class: "field" });
    const gambarPk = () => {
      const t = orang();
      const opsi = d.pekerjaan.filter((p) => p.id === x.pekerjaan_id || (t && t.pekerjaan.includes(p.id)));
      if (!opsi.some((p) => p.id === v.pekerjaan_id)) v.pekerjaan_id = (opsi.find((p) => p.aktif) || opsi[0] || {}).id || "";
      ganti(kotakPk, h("label", { text: "Pekerjaan" }), h("select", { class: "input", disabled: !opsi.length, on: { change: (e) => { v.pekerjaan_id = e.target.value; } } },
        opsi.length ? opsi.map((p) => h("option", { value: p.id, selected: p.id === v.pekerjaan_id, text: `${p.nama} (${p.tahun})` })) : h("option", { value: "", text: "Pilih THL dulu" })));
    };
    gambarPk();
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    btn.onclick = () => {
      if (!v.orang_id) { toast("Pilih THL-nya dulu.", "bad"); return; }
      if (!v.jam_pulang || v.jam_pulang <= v.jam_masuk) { toast("Isi jam pulang yang lebih besar dari jam datang.", "bad"); return; }
      if (!v.aktivitas.trim()) { toast("Aktivitas wajib diisi.", "bad"); return; }
      if (v.alasan.trim().length < 5) { toast("Tuliskan alasan koreksi (minimal 5 huruf).", "bad"); return; }
      sibuk(btn, async () => {
        try { await rpc("koreksi_presensi", { p_logbook: l ? l.id : null, p_presensi: s ? s.id : null, p: v }); ctl.tutup(true); toast("Koreksi tersimpan.", "ok"); route(); } catch (e) { galat(e); }
      });
    };
    const judul = l ? "Koreksi catatan" : s ? "Isi presensi pulang" : "Catat kehadiran manual";
    const ctl = bukaBesar(judul, l || s ? `${(orang() || {}).nama || ""} · ${tglIndo(v.tanggal)}` : "Untuk tugas di luar kampus atau GPS bermasalah", h("div", { class: "form-grid" },
      l || s ? null : h("div", { class: "field" }, h("label", { text: "THL" }), h("select", { class: "input", on: { change: (e) => { v.orang_id = e.target.value; gambarPk(); } } },
        [["", "— pilih THL —"], ...d.thl.filter((t) => t.pekerjaan.length).map((t) => [t.id, t.nama])].map(([a, b]) => h("option", { value: a, text: b })))),
      kotakPk, f("Tanggal", "tanggal", { type: "date", max: d.hari_ini, disabled: !!s }),
      f("Jam datang", "jam_masuk", { type: "time" }), f("Jam pulang", "jam_pulang", { type: "time" }),
      f("Aktivitas", "aktivitas", { tag: "textarea", rows: 3, maxlength: 3000, cls: "span-all" }),
      f("Alasan koreksi", "alasan", { cls: "span-all", list: "alasanKoreksi", maxlength: 300, placeholder: "Mis. lupa presensi pulang", hint: "Terlihat oleh THL yang bersangkutan dan tercatat bersama nama Anda." }),
      h("datalist", { id: "alasanKoreksi" }, ["Lupa presensi pulang", "Bertugas di luar kampus", "GPS atau HP bermasalah", "Salah pilih pekerjaan"].map((t) => h("option", { value: t })))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /** Titik, radius, dan batas akurasi GPS presensi THL. */
  function formAreaPresensi(a) {
    const v = { tempat: a.tempat, titik: `${a.lat}, ${a.lng}`, radius: a.radius, akurasi: a.akurasi, wajib: a.wajib };
    const baca = () => { const m = String(v.titik).match(/^\s*(-?\d{1,3}(?:\.\d+)?)\s*[,;\s]\s*(-?\d{1,3}(?:\.\d+)?)\s*$/); return m ? { lat: Number(m[1]), lng: Number(m[2]) } : null; };
    const info = h("div", { class: "hint", text: "Lintang, bujur. Bisa ditempel langsung dari Google Maps." });
    const inTitik = h("input", { class: "input", value: v.titik, inputmode: "text", on: { input: (e) => { v.titik = e.target.value; } } });
    const setTitik = (t) => { v.titik = `${t.lat.toFixed(7)}, ${t.lng.toFixed(7)}`; inTitik.value = v.titik; };
    const bPosisi = h("button", { class: "btn btn-sm btn-outline", type: "button" }, svg(IK.lokasi, 15), "Pakai posisi saya");
    bPosisi.onclick = () => sibuk(bPosisi, async () => {
      try {
        const p = await posisiPerangkat((x) => { bPosisi.textContent = `Mencari lokasi… ±${teksJarak(x.akurasi)}`; });
        setTitik(p);
        info.textContent = `Posisi Anda: akurasi ±${teksJarak(p.akurasi)}, ${teksJarak(jarakM(p, a))} dari titik yang tersimpan sekarang. Belum disimpan.`;
      } catch (e) { await galatPresensi(e); }
    }, "Mencari lokasi…");
    const bPeta = h("button", { class: "btn btn-sm btn-ghost", type: "button", on: { click: () => { const t = baca(); if (t) window.open(petaUrl(t), "_blank", "noopener"); else toast("Koordinat belum benar. Contoh: -7.7640957, 110.3726583", "bad"); } } }, "Lihat di peta");
    const bAsal = h("button", { class: "btn btn-sm btn-ghost", type: "button", on: { click: () => { setTitik(TITIK_DTGD); info.textContent = "Titik Departemen Teknik Geodesi. Belum disimpan."; } } }, "Titik Departemen");
    const angkaF = (label, key, min, max, hint) => h("div", { class: "field" }, h("label", { text: label }), h("input", { class: "input", type: "number", min, max, step: 10, value: v[key], on: { input: (e) => { v[key] = e.target.value; } } }), h("div", { class: "hint", text: hint }));
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    btn.onclick = () => {
      const t = baca();
      if (!t) { toast("Koordinat belum benar. Contoh: -7.7640957, 110.3726583", "bad"); return; }
      sibuk(btn, async () => {
        try { await rpc("atur_presensi", { p: { tempat: v.tempat, lat: t.lat, lng: t.lng, radius: v.radius, akurasi: v.akurasi, wajib: v.wajib } }); ctl.tutup(true); toast("Area presensi tersimpan.", "ok"); route(); } catch (e) { galat(e); }
      });
    };
    const ctl = bukaBesar("Area presensi THL", "Monitor THL", h("div", { class: "form-grid" },
      h("div", { class: "field span-all" }, h("label", { text: "Nama tempat" }), h("input", { class: "input", value: v.tempat, maxlength: 80, on: { input: (e) => { v.tempat = e.target.value; } } })),
      h("div", { class: "field span-all" }, h("label", { text: "Koordinat titik" }), inTitik, info, h("div", { class: "actions" }, bPosisi, bPeta, bAsal)),
      angkaF("Radius (meter)", "radius", 30, 5000, "Jarak terjauh dari titik yang masih diterima (30–5.000)."),
      angkaF("Batas akurasi GPS (meter)", "akurasi", 20, 1000, "Lokasi yang lebih kabur dari ini ditolak (20–1.000)."),
      h("div", { class: "span-all" }, h("label", { class: "switch-line" }, h("input", { type: "checkbox", checked: v.wajib, on: { change: (e) => { v.wajib = e.target.checked; } } }), "Wajib berada di area"),
        h("p", { class: "muted small", text: "Matikan sementara bila GPS bermasalah: presensi tetap jalan, dan yang di luar area diberi tanda." }))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }
  function kelolaPekerjaan(d) {
    const kartu = d.pekerjaan.map((p) => {
      const ang = d.thl.filter((t) => t.pekerjaan.includes(p.id));
      return h("article", { class: "card" },
        h("div", { class: "mk-head" }, h("div", null, h("span", { class: "badge", text: String(p.tahun) }), p.media ? h("span", { class: "badge gold", text: "Tim media" }) : null,
          p.aktif ? null : h("span", { class: "badge dim", text: "Nonaktif" }), h("h3", { text: p.nama }),
          h("div", { class: "muted small", text: `PIC: ${p.dosen.map((x, i) => (i ? "" : "Ketua ") + (x.kode || x.nama)).join(", ") || "—"} · kebutuhan ${p.kebutuhan ?? "—"} THL` })),
          h("div", { class: "actions" }, h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formPekerjaan(p) } }, svg(IK.pena, 15), "Ubah"),
            h("button", { class: "btn btn-sm btn-primary", type: "button", on: { click: () => formAnggota(p) } }, svg(IK.tambah, 15), "Anggota"))),
        h("div", { class: "chips", style: { "margin-top": "10px" } }, ang.length ? ang.map((t) => h("span", { class: "chip" }, `${t.nama_panggilan || t.nama}`,
          h("button", { class: "x", type: "button", title: "Keluarkan", "aria-label": `Keluarkan ${t.nama}`, text: "×", on: { click: async () => {
            if (!(await dialog({ title: "Keluarkan anggota?", body: `${t.nama} dari ${p.nama}. Logbook lama tetap tersimpan.`, ok: "Keluarkan", danger: true }))) return;
            try { await rpc("atur_anggota_thl", { p_pekerjaan: p.id, p_email: t.email, p_tambah: false }); toast("Anggota dikeluarkan.", "ok"); route(); } catch (e) { galat(e); }
          } } }))) : h("span", { class: "muted small", text: "Belum ada anggota." })));
    });
    return h("div", null, h("div", { class: "actions", style: { "margin-bottom": "12px" } },
      h("button", { class: "btn btn-primary", type: "button", on: { click: () => formPekerjaan(null) } }, svg(IK.tambah, 16), "Pekerjaan baru")), h("div", { class: "mk-grid" }, kartu));
  }
  function formPekerjaan(p) {
    const v = p ? { tahun: p.tahun, nama: p.nama, kebutuhan: p.kebutuhan ?? "", media: p.media, aktif: p.aktif, dosen: p.dosen.map((x) => x.id) }
      : { tahun: Number(hariIniDb().slice(0, 4)), nama: "", kebutuhan: 1, media: false, aktif: true, dosen: [] };
    const box = h("div", { class: "field span-all" });
    const gambar = () => ganti(box, h("label", { text: "Dosen PIC (urutan 1 = Ketua Tim, penanda tangan daftar hadir)" }),
      h("div", { class: "grid", style: { gap: "6px" } }, [0, 1, 2, 3, 4].slice(0, Math.max(2, v.dosen.length + 1)).map((i) => h("select", { class: "input", on: { change: (e) => {
        const a = v.dosen.slice(); a[i] = e.target.value; v.dosen = a.filter(Boolean); gambar(); } } },
        [["", "— pilih dosen —"], ...dosenOpsi().map((x) => [x.id, `${x.kode ? x.kode + " · " : ""}${x.nama}`])].map(([a, b]) => h("option", { value: a, selected: v.dosen[i] === a && a, text: b }))))));
    gambar();
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    btn.onclick = () => sibuk(btn, async () => { try { await rpc("simpan_pekerjaan", { p_id: p ? p.id : null, p: v }); ctl.tutup(true); toast("Pekerjaan tersimpan.", "ok"); route(); } catch (e) { galat(e); } });
    const hapus = p ? h("button", { class: "btn btn-ghost danger-text", type: "button", text: "Hapus", on: { click: async () => {
      if (!(await dialog({ title: "Hapus pekerjaan?", body: p.nama, ok: "Hapus", danger: true }))) return;
      try { await rpc("hapus_pekerjaan", { p_id: p.id }); ctl.tutup(true); toast("Pekerjaan dihapus.", "ok"); route(); } catch (e) { galat(e); }
    } } }) : null;
    const ctl = bukaBesar(p ? "Ubah pekerjaan THL" : "Pekerjaan THL baru", "Monitor THL", h("div", { class: "form-grid" },
      h("div", { class: "field span-all" }, h("label", { text: "Nama pekerjaan" }), h("input", { class: "input", value: v.nama, on: { input: (e) => { v.nama = e.target.value; } } })),
      h("div", { class: "field" }, h("label", { text: "Tahun" }), h("input", { class: "input", type: "number", value: v.tahun, on: { input: (e) => { v.tahun = e.target.value; } } })),
      h("div", { class: "field" }, h("label", { text: "Kebutuhan THL" }), h("input", { class: "input", type: "number", min: 0, value: v.kebutuhan, on: { input: (e) => { v.kebutuhan = e.target.value; } } })),
      h("label", { class: "switch-line" }, h("input", { type: "checkbox", checked: v.media, on: { change: (e) => { v.media = e.target.checked; } } }), "Tim media (anggota membuka Tracker Media)"),
      h("label", { class: "switch-line" }, h("input", { type: "checkbox", checked: v.aktif, on: { change: (e) => { v.aktif = e.target.checked; } } }), "Aktif"), box),
    [hapus, h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn].filter(Boolean));
  }
  function formAnggota(p) {
    const v = { email: "", nama: "", panggilan: "", hp: "" };
    const f = (label, key, type = "text", hint) => h("div", { class: "field" }, h("label", { text: label }), h("input", { class: "input", type, on: { input: (e) => { v[key] = e.target.value; } } }),
      hint ? h("div", { class: "hint", text: hint }) : null);
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.tambah, 16), "Tambahkan");
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("atur_anggota_thl", { p_pekerjaan: p.id, p_email: v.email, p_tambah: true, p_nama: v.nama || null, p_panggilan: v.panggilan || null, p_no_hp: v.hp || null });
        ctl.tutup(true); toast("Anggota ditambahkan.", "ok"); route(); } catch (e) { galat(e); }
    });
    const ctl = bukaBesar("Tambah anggota THL", p.nama, h("div", { class: "form-grid" }, f("Email (akun Google untuk masuk)", "email", "email"),
      f("Nama lengkap", "nama", "text", "Wajib bila email belum terdaftar di MyDTGD."), f("Nama panggilan", "panggilan"), f("No. HP", "hp", "tel")),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /* ================================================================ TRACKER MEDIA */
  const STM = {
    request: ["Request", "dim", 0], desain: ["Desain", "warn", 1], revisi_desain: ["Revisi desain", "bad", 1], revisi: ["Revisi desain & caption", "bad", 1],
    tunggu_copy: ["Menunggu copywriter", "warn", 2], copywrite: ["Copywriting", "warn", 2], revisi_caption: ["Revisi caption", "bad", 2],
    qc: ["QC", "gold", 3], publikasi: ["Siap publikasi", "ok", 4], terbit: ["Terbit", "ok", 5],
  };
  const MEDSOS = [["IG", "Instagram"], ["YT", "YouTube"], ["FB", "Facebook"], ["Tiktok", "TikTok"], ["Website", "Website"], ["Cetak", "Cetak"], ["E-Mail", "E-Mail"]];
  const JENIS = ["Feeds/Berita", "Poster", "Newsletter", "Video Shorts/Reels", "Story", "Website", "Video Dokumenter", "Cover", "Evaluasi Web"];
  const WJ = ["#1b5fd1", "#c53030", "#15803d", "#d97706", "#0e7490", "#334155", "#7c3aed", "#be123c", "#64748b"];
  const stmBadge = (s) => h("span", { class: "badge " + (STM[s] || ["", ""])[1], text: (STM[s] || [s])[0] });
  const namaTim = (arr) => (arr || []).map((x) => x.nama).join(", ");
  function stepper(s) {
    const i = (STM[s] || [0, 0, 0])[2];
    return h("ol", { class: "stepper" }, ["Request", "Desain", "Copywriting", "QC", "Publikasi", "Terbit"].map((t, k) =>
      h("li", { class: k < i ? "done" : k === i ? (s.startsWith("revisi") ? "now bad" : "now") : null, text: t })));
  }
  async function halamanMedia(param) {
    renderNav("media");
    if (!media()) { location.hash = "#/"; return; }
    memuat();
    const tahun = Number(param.get("t")) || Number(hariIniDb().slice(0, 4));
    const d = await rpc("media_data", { p_tahun: tahun });
    const tim = timMedia();
    const st = { cari: "", bulan: "", saya: "", status: "", page: 1, size: 10, pageB: { page: 1, size: 10 }, pageT: { page: 1, size: 10 } };
    const P = d.pesanan;
    const perluSaya = (m) => (tim && (m.status === "request" || m.status === "tunggu_copy" || m.status === "publikasi"
      || (["desain", "revisi_desain", "revisi"].includes(m.status) && m.desainer.some((x) => x.id === me.id))
      || (["copywrite", "revisi_caption"].includes(m.status) && m.copywriter.some((x) => x.id === me.id))))
      || (pemantau() && m.status === "qc");
    const aktifEl = h("div"), terbitEl = h("div"), grafikEl = h("div"), bebanEl = h("div");
    const cocok = (m) => {
      const c = st.cari.toLowerCase();
      if (c && !`${m.judul} ${m.jenis_konten} ${m.pemberi} ${namaTim(m.desainer)} ${namaTim(m.copywriter)}`.toLowerCase().includes(c)) return false;
      if (st.bulan && !m.tanggal.startsWith(st.bulan)) return false;
      if (st.saya === "desain" && !m.desainer.some((x) => x.id === me.id)) return false;
      if (st.saya === "copy" && !m.copywriter.some((x) => x.id === me.id)) return false;
      if (st.saya === "perlu" && !perluSaya(m)) return false;
      if (st.status && m.status !== st.status) return false;
      return true;
    };
    const gambar = () => {
      const f = P.filter(cocok);
      const aktif = f.filter((m) => m.status !== "terbit"), terbit = f.filter((m) => m.status === "terbit");
      ganti(aktifEl, sectionHead(`Pesanan berjalan (${aktif.length})`), aktif.length ? [h("div", { class: "card table-wrap" }, h("table", { class: "data media" },
        h("thead", null, h("tr", null, ["Tgl", "Konten", "Pemberi", "Tim", "Platform", "Status & tindakan"].map((t) => h("th", { text: t })))),
        h("tbody", null, potong(aktif, st).map((m) => h("tr", { class: perluSaya(m) ? "perlu" : null },
          h("td", { class: "nowrap small", text: tglIndo(m.tanggal, true) }),
          h("td", null, h("span", { class: "badge", style: { background: "#eef4fe" }, text: m.jenis_konten }), h("div", null, h("b", { text: m.judul })),
            m.catatan_qc && m.status.startsWith("revisi") ? h("div", { class: "small teks-bad", text: "Catatan QC: " + m.catatan_qc }) : null),
          h("td", { class: "nowrap", text: m.pemberi }),
          h("td", { class: "small" }, m.desainer.length || m.desainer_lama ? h("div", null, svg(IK.gambar, 13), " ", namaTim(m.desainer) || m.desainer_lama) : null,
            m.copywriter.length || m.copywriter_lama ? h("div", null, svg(IK.pena, 13), " ", namaTim(m.copywriter) || m.copywriter_lama) : null),
          h("td", null, m.medsos.map((x) => h("span", { class: "badge dim", text: x }))),
          h("td", null, h("div", { class: "split" }, stmBadge(m.status), h("div", { class: "actions" }, aksiMedia(m))), stepper(m.status))))))), pager(aktif.length, st, gambar)]
        : h("div", { class: "empty kecil" }, h("p", { class: "muted", text: "Tidak ada pesanan berjalan dengan filter ini." })));
      ganti(terbitEl, sectionHead(`Sudah terbit (${terbit.length})`), terbit.length ? [h("div", { class: "card table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Jenis", "Judul", "Tgl publikasi", "Platform", "Tautan", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, potong(terbit, st.pageT).map((m) => h("tr", null, h("td", null, h("span", { class: "badge", text: m.jenis_konten })), h("td", null, h("b", { text: m.judul }),
          h("div", { class: "muted small", text: `${m.pemberi} · ${namaTim(m.desainer) || m.desainer_lama || "—"}` })),
          h("td", { class: "nowrap", text: tglIndo(m.jadwal_publikasi, true) }), h("td", null, m.medsos.map((x) => h("span", { class: "badge dim", text: x }))),
          h("td", null, h("div", { class: "chips" }, m.link_post.map((u, i) => linkBtn(u, `Link ${i + 1}`, IK.tautan, "linkbtn")))),
          h("td", { class: "row-actions" }, h("button", { class: "ibtn", type: "button", title: "Detail", "aria-label": "Detail", on: { click: () => detailMedia(m) } }, svg(IK.mata, 16)))))))),
        pager(terbit.length, st.pageT, gambar)] : h("div", { class: "empty kecil" }, h("p", { class: "muted", text: "Belum ada konten terbit." })));
      gambarGrafik(terbit);
      if (pemantau()) gambarBeban(f);
    };
    function gambarGrafik(terbit) {
      const target = st.bulan ? ref.pengaturan.target_media_bulan : ref.pengaturan.target_media_tahun;
      const pub = terbit.reduce((x, m) => x + Math.max(1, m.medsos.length), 0);
      const perJenis = {}, perMs = {};
      terbit.forEach((m) => { perJenis[m.jenis_konten] = (perJenis[m.jenis_konten] || 0) + 1; m.medsos.forEach((x) => { perMs[x] = (perMs[x] || 0) + 1; }); });
      const lbl = st.bulan ? BLN[Number(st.bulan.slice(5)) - 1] : `Tahun ${tahun}`;
      ganti(grafikEl, sectionHead(`Analitik publikasi · ${lbl}`), h("div", { class: "grid-3" },
        h("div", { class: "card" }, h("h2", null, "Target publikasi ", h("span", { class: "muted", text: `(${target}/${st.bulan ? "bulan" : "tahun"})` })),
          donut([{ l: "Tercapai", v: Math.min(pub, target || pub), c: "#15803d" }, { l: "Sisa target", v: Math.max(0, target - pub), c: "#e5e9f0" }],
            target ? `${Math.round((pub / target) * 100)}%` : angka(pub), `${pub} publikasi (per platform)`)),
        h("div", { class: "card" }, h("h2", { text: "Jenis konten terbit" }), Object.keys(perJenis).length ? barList(Object.entries(perJenis).sort((a, b) => b[1] - a[1])
          .map(([k, v], i) => ({ l: k, parts: [{ v, c: WJ[i % WJ.length] }] }))) : h("p", { class: "muted", text: "Belum ada data." })),
        h("div", { class: "card" }, h("h2", { text: "Distribusi platform" }), Object.keys(perMs).length ? barList(Object.entries(perMs).sort((a, b) => b[1] - a[1])
          .map(([k, v]) => ({ l: (MEDSOS.find((x) => x[0] === k) || [k, k])[1], parts: [{ v, c: "#1b5fd1" }] }))) : h("p", { class: "muted", text: "Belum ada data." }))));
    }
    function gambarBeban(f) {
      const beban = {}, rinci = [];
      f.forEach((m) => {
        m.desainer.forEach((x) => { beban[x.nama] = (beban[x.nama] || 0) + 2; rinci.push({ nama: x.nama, peran: "Desainer", judul: m.judul, status: m.status, bobot: 2 }); });
        m.copywriter.forEach((x) => { beban[x.nama] = (beban[x.nama] || 0) + 1; rinci.push({ nama: x.nama, peran: "Copywriter", judul: m.judul, status: m.status, bobot: 1 }); });
      });
      rinci.sort((a, b) => a.nama.localeCompare(b.nama, "id") || b.bobot - a.bobot);
      const tb = h("div");
      const gambarRinci = () => ganti(tb, h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["No", "THL", "Peran", "Judul konten", "Status", "Bobot"].map((t, i) => h("th", { class: i === 5 || i === 0 ? "num" : null, text: t })))),
        h("tbody", null, potong(rinci, st.pageB).map((r, i) => h("tr", null, h("td", { class: "num", text: (st.pageB.page - 1) * st.pageB.size + i + 1 }), h("td", null, h("b", { text: r.nama })),
          h("td", null, h("span", { class: "badge " + (r.peran === "Desainer" ? "" : "ok"), text: r.peran })), h("td", { text: r.judul }), h("td", null, stmBadge(r.status)),
          h("td", { class: "num", text: r.bobot })))))), pager(rinci.length, st.pageB, gambarRinci));
      gambarRinci();
      ganti(bebanEl, sectionHead("Beban kerja tim media"), h("div", { class: "grid" },
        h("div", { class: "card" }, h("h2", null, "Akumulasi bobot ", h("span", { class: "muted", text: "(desainer 2, copywriter 1)" })),
          Object.keys(beban).length ? barList(Object.entries(beban).sort((a, b) => b[1] - a[1]).map(([k, v]) => ({ l: k, parts: [{ v, c: "#d97706" }] }))) : h("p", { class: "muted", text: "Belum ada data." })),
        h("div", { class: "card" }, h("h2", { text: "Rincian tugas per THL" }), rinci.length ? tb : h("p", { class: "muted", text: "Belum ada data." }))));
    }
    const bulanOpsi = [["", "Semua bulan"], ...BLN.map((b, i) => [`${tahun}-${String(i + 1).padStart(2, "0")}`, b])];
    const tahunOpsi = [...new Set([...(d.tahun_ada || []), tahun, Number(hariIniDb().slice(0, 4))])].sort().reverse().map((y) => [y, y]);
    const perlu = P.filter(perluSaya).length;
    tampil(pageHead("Media", "Tracker Media", "Pesanan desain → desain → copywriting → QC → publikasi. Biasanya dicatat oleh THL tim media.",
      h("button", { class: "btn btn-primary", type: "button", on: { click: () => formPesanan(null) } }, svg(IK.tambah, 16), "Catat pesanan")),
    perlu ? h("div", { class: "notice warn" }, h("span", null, h("b", { text: `${perlu} pesanan perlu tindakan Anda. ` }), h("button", { class: "linkbtn", type: "button", text: "Tampilkan", on: { click: () => { st.saya = "perlu"; st.page = 1; selSaya.value = "perlu"; gambar(); } } }))) : null,
    h("div", { class: "filters" },
      h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", placeholder: "Judul, jenis, pemberi, nama tim…",
        on: { input: debounce((e) => { st.cari = e.target.value; st.page = 1; st.pageT.page = 1; st.pageB.page = 1; gambar(); }, 200) } })),
      fSel("Bulan", bulanOpsi, "", (v) => { st.bulan = v; st.page = 1; st.pageT.page = 1; st.pageB.page = 1; gambar(); }),
      fSel("Tahun", tahunOpsi, tahun, (v) => { location.hash = `#/media?t=${v}`; }),
      fSel("Status", [["", "Semua"], ...Object.entries(STM).map(([k, v]) => [k, v[0]])], "", (v) => { st.status = v; st.page = 1; gambar(); }),
      (() => { const f = fSel("Tampilkan", [["", "Semua pesanan"], ["perlu", "Perlu tindakan saya"], ...(tim ? [["desain", "Desain saya"], ["copy", "Copywriting saya"]] : [])], "", (v) => { st.saya = v; st.page = 1; gambar(); });
        return f; })()),
    aktifEl, terbitEl, grafikEl, pemantau() ? bebanEl : null);
    const selSaya = [...document.querySelectorAll(".filters select")].pop();
    gambar();
  }
  function aksiMedia(m) {
    const saya = (arr) => arr.some((x) => x.id === me.id);
    const tim = timMedia(), out = [];
    const b = (t, fn, cls = "btn btn-sm btn-primary") => h("button", { class: cls, type: "button", text: t, on: { click: fn } });
    const jalan = async (aksi, p, pesan) => { try { await rpc("media_aksi", { p_id: m.id, p_aksi: aksi, p: p || {} }); toast(pesan || "Tersimpan.", "ok"); route(); } catch (e) { galat(e); } };
    out.push(h("button", { class: "ibtn", type: "button", title: "Detail", "aria-label": "Detail pesanan", on: { click: () => detailMedia(m) } }, svg(IK.mata, 16)));
    if (tim && ["request", "desain", "revisi_desain", "revisi"].includes(m.status) && !saya(m.desainer)) out.push(b(m.status === "request" ? "Ambil desain" : "Ikut desain", () => jalan("ambil_desain", null, "Anda tercatat sebagai desainer.")));
    if (["desain", "revisi_desain", "revisi"].includes(m.status) && (saya(m.desainer) || pemantau())) out.push(b("Unggah desain", () => formDesain(m)));
    if (tim && ["tunggu_copy", "copywrite", "revisi_caption"].includes(m.status) && !saya(m.copywriter)) out.push(b(m.status === "tunggu_copy" ? "Ambil copywriting" : "Ikut copywriting", () => jalan("ambil_copy", null, "Anda tercatat sebagai copywriter."), "btn btn-sm btn-outline"));
    if (["copywrite", "revisi_caption"].includes(m.status) && (saya(m.copywriter) || pemantau())) out.push(b("Unggah caption", () => formCaption(m)));
    if (m.status === "qc") out.push(b("Cek QC", () => formQc(m), "btn btn-sm btn-gold"));
    if (m.status === "publikasi") out.push(b("Publikasikan", () => formTerbit(m), "btn btn-sm btn-primary"));
    return out;
  }
  function pilihMedsos(v) {
    return h("div", { class: "chips" }, MEDSOS.map(([k, t]) => h("label", { class: "chip cek-chip" + (v.medsos.includes(k) ? " active" : "") },
      h("input", { type: "checkbox", checked: v.medsos.includes(k), on: { change: (e) => {
        v.medsos = e.target.checked ? [...v.medsos, k] : v.medsos.filter((x) => x !== k); e.target.parentNode.classList.toggle("active", e.target.checked); } } }), t)));
  }
  function formPesanan(m) {
    const v = m ? { tanggal: m.tanggal, pemberi: m.pemberi, jenis_konten: m.jenis_konten, judul: m.judul, detail: m.detail || "", link_dokumentasi: m.link_dokumentasi || "", medsos: m.medsos.slice() }
      : { tanggal: hariIniDb(), pemberi: me.kode_dosen || "", jenis_konten: "Feeds/Berita", judul: "", detail: "", link_dokumentasi: "", medsos: [] };
    const dl = h("datalist", { id: "dlPemberi" }, dosenOpsi().filter((x) => x.kode).map((x) => h("option", { value: x.kode, text: x.nama })));
    const dj = h("datalist", { id: "dlJenis" }, JENIS.map((x) => h("option", { value: x })));
    const f = (label, key, attr = {}) => h("div", { class: "field " + (attr.cls || "") }, h("label", { text: label }),
      h(attr.tag || "input", { class: "input", type: attr.type || "text", value: v[key] ?? "", list: attr.list || null, rows: attr.rows, placeholder: attr.ph || null,
        on: { input: (e) => { v[key] = e.target.value; } } }), attr.hint ? h("div", { class: "hint", text: attr.hint }) : null);
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), m ? "Simpan perubahan" : "Catat pesanan");
    btn.onclick = () => sibuk(btn, async () => { try { await rpc("media_simpan", { p_id: m ? m.id : null, p: v }); ctl.tutup(true); toast("Pesanan tersimpan.", "ok"); route(); } catch (e) { galat(e); } });
    const hapus = m && (pemantau() || (m.status === "request")) ? h("button", { class: "btn btn-ghost danger-text", type: "button", text: "Hapus", on: { click: async () => {
      if (!(await dialog({ title: "Hapus pesanan?", body: m.judul, ok: "Hapus", danger: true }))) return;
      try { await rpc("media_hapus", { p_id: m.id }); ctl.tutup(true); toast("Pesanan dihapus.", "ok"); route(); } catch (e) { galat(e); }
    } } }) : null;
    const ctl = bukaBesar(m ? "Ubah pesanan" : "Catat pesanan desain", "Tracker Media", h("div", null, dl, dj, h("div", { class: "form-grid" },
      f("Tanggal order", "tanggal", { type: "date" }), f("Pemberi tugas (kode dosen/unit)", "pemberi", { list: "dlPemberi", ph: "HST / CPT / Humas…" }),
      f("Jenis konten", "jenis_konten", { list: "dlJenis" }), f("Judul konten", "judul"),
      f("Arahan detail konten", "detail", { tag: "textarea", rows: 4, cls: "span-all", ph: "5W+1H atau tautan Google Docs berisi narasi…" }),
      f("Link dokumentasi (foto/video)", "link_dokumentasi", { type: "url", cls: "span-all", ph: "https://drive.google.com/…" }),
      h("div", { class: "field span-all" }, h("label", { text: "Target platform (opsional)" }), pilihMedsos(v)))),
    [hapus, h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn].filter(Boolean));
  }
  function formDesain(m) {
    const v = { link_desain: m.link_desain || "", medsos: m.medsos.slice(), reviewer: m.reviewer || m.pemberi };
    const ke = { desain: "copywriting", revisi_desain: "QC", revisi: "copywriting" }[m.status];
    const dl = h("datalist", { id: "dlRev" }, dosenOpsi().filter((x) => x.kode).map((x) => h("option", { value: x.kode, text: x.nama })));
    const btn = h("button", { class: "btn btn-primary", type: "button", text: `Kirim ke ${ke}` });
    btn.onclick = () => sibuk(btn, async () => { try { await rpc("media_aksi", { p_id: m.id, p_aksi: "kirim_desain", p: v }); ctl.tutup(true); toast(`Desain dikirim ke ${ke}.`, "ok"); route(); } catch (e) { galat(e); } });
    const ctl = bukaBesar("Unggah desain", m.judul, h("div", { class: "form-grid" }, dl,
      h("div", { class: "field span-all" }, h("label", { text: "Link desain (Canva / Google Drive)" }), h("input", { class: "input", type: "url", value: v.link_desain, on: { input: (e) => { v.link_desain = e.target.value; } } })),
      h("div", { class: "field span-all" }, h("label", { text: "Platform publikasi" }), pilihMedsos(v)),
      h("div", { class: "field" }, h("label", { text: "Reviewer QC (kode dosen)" }), h("input", { class: "input", list: "dlRev", value: v.reviewer, on: { input: (e) => { v.reviewer = e.target.value; } } })),
      m.catatan_qc && m.status.startsWith("revisi") ? h("div", { class: "notice warn span-all", text: "Catatan QC: " + m.catatan_qc }) : null),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }
  function formCaption(m) {
    const v = { caption: m.caption || "" };
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Kirim ke QC" });
    btn.onclick = () => sibuk(btn, async () => { try { await rpc("media_aksi", { p_id: m.id, p_aksi: "kirim_caption", p: v }); ctl.tutup(true); toast("Caption dikirim ke QC.", "ok"); route(); } catch (e) { galat(e); } });
    const ctl = bukaBesar("Unggah caption", m.judul, h("div", null,
      h("div", { class: "actions" }, linkBtn(m.link_desain, "Buka desain", IK.buka), h("span", { class: "muted small", text: "Platform: " + (m.medsos.join(", ") || "—") })),
      m.catatan_qc && m.status.startsWith("revisi") ? h("div", { class: "notice warn", text: "Catatan QC: " + m.catatan_qc }) : null,
      h("div", { class: "field", style: { "margin-top": "10px" } }, h("label", { text: "Narasi caption / link Google Docs" }), h("textarea", { class: "input", rows: 7, value: v.caption, on: { input: (e) => { v.caption = e.target.value; } } }))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }
  function formQc(m) {
    const cat = h("textarea", { class: "input", rows: 3, placeholder: "Catatan revisi (wajib bila meminta revisi)" });
    const jalan = async (hasil, btn) => sibuk(btn, async () => {
      try { await rpc("media_aksi", { p_id: m.id, p_aksi: "qc", p: { hasil, catatan: cat.value } }); ctl.tutup(true); toast(hasil === "lulus" ? "Lolos QC → siap publikasi." : "Dikembalikan untuk revisi.", "ok"); route(); } catch (e) { galat(e); }
    });
    const bl = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.centang, 16), "Lolos QC");
    bl.onclick = () => jalan("lulus", bl);
    const rev = [["revisi_desain", "Revisi desain"], ["revisi_caption", "Revisi caption"], ["revisi", "Revisi keduanya"]].map(([k, t]) => {
      const x = h("button", { class: "btn btn-outline danger-text", type: "button", text: t }); x.onclick = () => jalan(k, x); return x; });
    const ctl = bukaBesar("Review & QC", `${m.judul} · reviewer ${m.reviewer || m.pemberi}`, h("div", null,
      h("div", { class: "actions" }, linkBtn(m.link_desain, "Buka desain", IK.buka), h("span", { class: "muted small", text: "Platform: " + (m.medsos.join(", ") || "—") })),
      h("div", { class: "field", style: { "margin-top": "10px" } }, h("label", { text: "Caption" }), h("div", { class: "pre", text: m.caption || "—" })),
      h("div", { class: "field", style: { "margin-top": "10px" } }, h("label", { text: "Catatan QC" }), cat),
      timMedia() && !pemantau() ? h("p", { class: "muted small", text: "Anda mencatat hasil QC atas nama reviewer." }) : null),
    [...rev, bl]);
  }
  function formTerbit(m) {
    const links = [0, 1, 2, 3, 4].map((i) => h("input", { class: "input", type: "url", placeholder: `Link ${i + 1}${i === 0 && !m.medsos.includes("E-Mail") ? " (wajib)" : " (opsional)"}` }));
    const tgl = h("input", { class: "input", type: "date", value: hariIniDb() });
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Tandai terbit" });
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("media_aksi", { p_id: m.id, p_aksi: "terbitkan", p: { link_post: links.map((x) => x.value.trim()).filter(Boolean), jadwal_publikasi: tgl.value } });
        ctl.tutup(true); toast("Konten terbit.", "ok"); route(); } catch (e) { galat(e); }
    });
    const ctl = bukaBesar("Publikasikan konten", m.judul, h("div", { class: "grid", style: { gap: "8px" } },
      h("div", { class: "actions" }, linkBtn(m.link_desain, "Buka desain final", IK.buka), h("span", { class: "muted small", text: "Platform: " + (m.medsos.join(", ") || "—") })),
      h("div", { class: "pre", text: m.caption || "—" }), links, h("div", { class: "field" }, h("label", { text: "Tanggal publikasi" }), tgl)),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }
  function detailMedia(m) {
    const boleh = m.status !== "terbit" || pemantau();
    const ubah = boleh ? h("button", { class: "btn btn-outline", type: "button", text: "Ubah data pesanan", on: { click: () => { ctl.tutup(true); formPesanan(m); } } }) : null;
    const ctl = bukaBesar(m.judul, `${m.kode} · ${m.jenis_konten}`, h("div", null, h("div", { class: "split" }, stmBadge(m.status), stepper(m.status)),
      h("dl", { class: "kv", style: { "margin-top": "12px" } },
        h("dt", { text: "Tanggal order" }), h("dd", { text: tglIndo(m.tanggal) }), h("dt", { text: "Pemberi tugas" }), h("dd", { text: m.pemberi }),
        h("dt", { text: "Dicatat oleh" }), h("dd", { text: m.pencatat || (m.sumber === "impor" ? "data lama" : "—") }),
        h("dt", { text: "Desainer" }), h("dd", { text: namaTim(m.desainer) || m.desainer_lama || "—" }), h("dt", { text: "Copywriter" }), h("dd", { text: namaTim(m.copywriter) || m.copywriter_lama || "—" }),
        h("dt", { text: "Reviewer QC" }), h("dd", { text: m.reviewer || "—" }), h("dt", { text: "Platform" }), h("dd", { text: m.medsos.join(", ") || "—" }),
        h("dt", { text: "Arahan" }), h("dd", { class: "prewrap", text: m.detail || "—" }),
        h("dt", { text: "Dokumentasi" }), h("dd", null, linkBtn(m.link_dokumentasi, "Buka", IK.buka, "linkbtn") || "—"),
        h("dt", { text: "Desain" }), h("dd", null, linkBtn(m.link_desain, "Buka", IK.buka, "linkbtn") || "—"),
        h("dt", { text: "Caption" }), h("dd", { class: "prewrap", text: m.caption || "—" }),
        m.catatan_qc ? [h("dt", { text: "Catatan QC" }), h("dd", { text: m.catatan_qc })] : null,
        m.status === "terbit" ? [h("dt", { text: "Publikasi" }), h("dd", null, tglIndo(m.jadwal_publikasi), " ", m.link_post.map((u, i) => linkBtn(u, `Link ${i + 1}`, IK.tautan, "linkbtn")))] : null)),
    [ubah, h("button", { class: "btn btn-primary", type: "button", text: "Tutup", on: { click: () => ctl.tutup(true) } })].filter(Boolean));
  }

  /* ================================================================ KELOLA (admin) */
  async function kelola() {
    renderNav("kelola");
    if (!adm()) { location.hash = "#/"; return; }
    memuat();
    await muatReferensi();
    const p = periodeAktif();
    const aksiPeriode = async (aksi, id, judul, body) => {
      if (!(await dialog({ title: judul, body, ok: "Lanjutkan", danger: aksi === "tutup" }))) return;
      try {
        const r = await rpc("atur_periode", { p: { aksi, id } });
        me = await rpc("saya");
        toast(aksi === "tutup" ? `Pendaftaran ditutup. ${r.ditolak_otomatis || 0} pendaftar yang belum diputuskan otomatis ditolak.` : "Periode diperbarui.", "ok");
        route();
      } catch (e) { galat(e); }
    };
    const kartuPeriode = h("div", { class: "card" }, h("h2", { text: "Periode & pendaftaran" }),
      p ? h("div", { class: "periode-aktif" }, h("div", null, h("div", { class: "muted small", text: "Periode aktif" }), h("b", { class: "besar", text: p.nama }),
        h("div", null, h("span", { class: "badge " + (p.pendaftaran === "buka" ? "ok" : "dim"), text: p.pendaftaran === "buka" ? "Pendaftaran DIBUKA" : "Pendaftaran ditutup" }),
          h("span", { class: "muted small", text: p.pendaftaran === "buka" && p.dibuka_at ? " sejak " + tglIndo(p.dibuka_at) : p.ditutup_at ? " sejak " + tglIndo(p.ditutup_at) : "" }))),
      p.pendaftaran === "buka"
        ? h("button", { class: "btn btn-danger", type: "button", on: { click: () => aksiPeriode("tutup", p.id, "Tutup pendaftaran asisten?",
          "Semua pendaftar yang belum diputuskan dosen otomatis ditolak, dan mahasiswa yang tidak diterima tidak bisa lagi membuka Sistem Asisten (asisten terpilih tetap bisa mengisi logbook).") } }, svg(IK.tutup, 16), "Tutup pendaftaran")
        : h("button", { class: "btn btn-primary", type: "button", on: { click: () => aksiPeriode("buka", p.id, "Buka pendaftaran asisten?", `Semua mahasiswa dapat mendaftar asisten untuk ${p.nama}.`) } }, svg(IK.bukaKunci, 16), "Buka pendaftaran"))
        : h("p", { class: "muted", text: "Belum ada periode aktif." }),
      h("div", { class: "table-wrap", style: { "margin-top": "14px" } }, h("table", { class: "data" }, h("thead", null, h("tr", null, ["Periode", "Status", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, ref.periode.map((x) => h("tr", null, h("td", null, h("b", { text: x.nama })), h("td", null, x.aktif ? h("span", { class: "badge gold", text: "Aktif" }) : h("span", { class: "badge dim", text: "Arsip" })),
          h("td", { class: "row-actions" }, x.aktif ? null : h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Jadikan aktif",
            on: { click: () => aksiPeriode("aktifkan", x.id, `Aktifkan ${x.nama}?`, "Periode aktif sekarang menjadi arsip (logbook periode itu tidak bisa diisi lagi), pendaftarannya ditutup.") } }))))))),
      h("div", { class: "actions", style: { "margin-top": "12px" } }, h("button", { class: "btn btn-outline btn-sm", type: "button", on: { click: async () => {
        const i = h("input", { class: "input", placeholder: "Gasal 27/28" });
        if (!(await dialog({ title: "Periode baru", ok: "Buat", isi: h("div", { style: { "margin-top": "8px" } }, i, h("div", { class: "hint", text: "Format: Gasal YY/YY atau Genap YY/YY." })) }))) return;
        try { await rpc("atur_periode", { p: { aksi: "buat", nama: i.value.trim() } }); toast("Periode dibuat. Aktifkan bila semester dimulai.", "ok"); route(); } catch (e) { galat(e); }
      } } }, svg(IK.tambah, 15), "Periode baru")));
    const g = { ...ref.pengaturan };
    const f = (label, key, type = "text", hint) => h("div", { class: "field" + (type === "url" ? " span-all" : "") }, h("label", { text: label }),
      h("input", { class: "input", type, value: g[key] ?? "", on: { input: (e) => { g[key] = e.target.value; } } }), hint ? h("div", { class: "hint", text: hint }) : null);
    const bset = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan pengaturan");
    bset.onclick = () => sibuk(bset, async () => { try { await rpc("simpan_pengaturan", { p: g }); await muatReferensi(); toast("Pengaturan tersimpan.", "ok"); } catch (e) { galat(e); } });
    const kartuSet = h("div", { class: "card" }, h("h2", { text: "Pengaturan" }), h("div", { class: "form-grid" },
      f("Maks. mata kuliah per mahasiswa", "maks_mk", "number", "Kelas berbeda pada MK yang sama dihitung 1."),
      f("Tautan grup WhatsApp asisten", "grup_wa_url", "url"), f("Tautan ketentuan & kewajiban asisten", "ketentuan_url", "url"),
      f("Target publikasi media per bulan", "target_media_bulan", "number"), f("Target publikasi media per tahun", "target_media_tahun", "number"),
      f("Target pertemuan (log) per asisten", "target_pertemuan", "number", "Per semester; bawaan 14. Dipakai Dashboard Eksekutif."),
      f("Minggu UTS dalam masa kuliah", "minggu_uts", "text", "Mis. 8, 9 — tidak dihitung sebagai minggu pertemuan."),
      f("Akhir semester (minggu terakhir)", "minggu_akhir", "number", "Bawaan 2 = minggu 15–16 (pertemuan 13–14). Log susulan yang diisi sejak itu dinilai menumpuk di akhir.")),
    h("div", { class: "actions", style: { "margin-top": "12px" } }, bset));
    const bsin = h("button", { class: "btn btn-outline", type: "button" }, svg(IK.ulang, 16), "Sinkron MK dari SIPORTO");
    bsin.onclick = () => sinkronSiporto(bsin, p ? p.id : null);
    const kartuMk = h("div", { class: "card" }, h("h2", { text: "Mata kuliah (SIPORTO)" }),
      h("p", { class: "muted", text: "Daftar mata kuliah untuk mengajukan kebutuhan asisten diambil dari penawaran SIPORTO pada semester periode "
        + "(Gasal 26/27 → 2026-1, Genap 26/27 → 2026-2), lengkap dengan pengampunya. Dosen hanya dapat mengajukan MK yang ia ampu di SIPORTO "
        + "(atau MK yang belum punya pengampu). Menambah MK/pengampu dilakukan di SIPORTO → Kelola → Penawaran & pengampu." }),
      h("p", { class: "muted small", text: "Sinkron menghubungkan kelas periode aktif ke SIPORTO menurut kode MK dan menyamakan nama MK; kelas yang MK-nya tidak ditawarkan dilaporkan." }),
      h("div", { class: "actions", style: { "margin-top": "12px" } }, bsin));
    const kartuAkses = h("div", { class: "card" }, h("h2", { text: "Hak akses" }), h("dl", { class: "kv" },
      h("dt", { text: "Admin" }), h("dd", { text: "Superadmin + nuri_ana@ugm.ac.id (core.akses level admin, aplikasi sistemasisten)." }),
      h("dt", { text: "Dosen" }), h("dd", { text: "Semua dosen: melihat daftar MK, mengajukan kelas untuk MK yang diampu (menurut SIPORTO), memutuskan pendaftar & memantau asisten kelasnya." }),
      h("dt", { text: "Pemantau THL" }), h("dd", { text: "Admin + core.akses peran_khusus \"pemantau THL\" (cecep.pratama@): Monitor THL & Tracker Media." }),
      h("dt", { text: "Mahasiswa" }), h("dd", { text: "Masuk saat pendaftaran dibuka (maks. 2 MK; yang ditolak tidak dihitung). Setelah ditutup, yang belum diputuskan otomatis ditolak; hanya asisten terpilih yang bisa masuk (logbook)." }),
      h("dt", { text: "THL" }), h("dd", { text: "Anggota pekerjaan THL (diatur di Monitor THL → Pekerjaan & anggota). Anggota pekerjaan Media membuka Tracker Media." })));
    tampil(pageHead("Admin", "Kelola Sistem Asisten", "Periode & buka/tutup pendaftaran, pengaturan, sinkron mata kuliah SIPORTO, dan ringkasan hak akses."),
      h("div", { class: "grid grid-2" }, kartuPeriode, kartuSet, kartuMk, kartuAkses));
  }

  /* ================================================================ RUTE & BOOT */
  let hashSebelum = location.hash;
  async function route() {
    if (penjagaKeluar) {
      const boleh = await penjagaKeluar();
      if (!boleh) { history.replaceState(null, "", hashSebelum); return; }
      penjagaKeluar = null;
    }
    hashSebelum = location.hash;
    const raw = location.hash.replace(/^#\/?/, "");
    const [jalur, qs] = raw.split("?");
    const seg = jalur.split("/").filter(Boolean);
    const param = new URLSearchParams(qs || "");
    document.title = "Sistem Asisten — Asisten Praktikum, Tutor & THL · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    $("#dialogBesar").replaceChildren();
    $("#dialogBesar").classList.remove("dlg-xl");
    try {
      if (!seg.length || seg[0] === "beranda") return await beranda();
      if (seg[0] === "mk") return await halamanMk(param);
      if (seg[0] === "pendaftar") return await halamanPendaftar(param);
      if (seg[0] === "monitor") return await halamanMonitor(param);
      if (seg[0] === "lowongan") return await halamanLowongan();
      if (seg[0] === "status") return await halamanStatus();
      if (seg[0] === "logbook") return await halamanLogbook(param);
      if (seg[0] === "thl") return await halamanThl(param);
      if (seg[0] === "monitor-thl") return await halamanMonitorThl(param);
      if (seg[0] === "media") return await halamanMedia(param);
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
    try { me = await rpc("saya"); }
    catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} tidak terdaftar untuk Sistem Asisten. Sistem ini dipakai dosen, mahasiswa, THL, dan admin Departemen Teknik Geodesi.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    // Mahasiswa saja (bukan dosen/THL/admin/media) yang tidak terpilih setelah periode ditutup → tidak bisa membuka Sistem Asisten.
    const hanyaMhs = me.mahasiswa && !me.dosen && !me.thl && !me.admin && !me.media && !me.pemantau_thl;
    if (hanyaMhs && !stM().boleh_masuk) {
      halamanError("Pendaftaran asisten ditutup", "Periode pendaftaran asisten sudah ditutup dan Anda tidak tercatat sebagai asisten terpilih pada periode ini.",
        h("a", { class: "btn btn-primary", href: "../", text: "Kembali ke portal MyDTGD" }));
      await swal({ icon: "error", title: "Periode pendaftaran sudah ditutup",
        text: `Pendaftaran asisten ${stM().periode || ""} sudah ditutup dan Anda tidak terpilih sebagai asisten. Sistem Asisten akan dibuka kembali pada periode pendaftaran berikutnya.`,
        confirmButtonText: "Kembali ke portal" });
      location.replace(MyDTGD.PORTAL);
      return;
    }
    renderUser(session.user);
    try {
      const m = sessionStorage.getItem("sa.tampilan");
      mode = me.admin && ((m === "dosen" && me.dosen) || m === "asisten" || m === "thl") ? m : null;
    } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatDosen").onclick = () => gantiMode("dosen");
    $("#btnLihatAsisten").onclick = () => gantiMode("asisten");
    $("#btnLihatThl").onclick = () => gantiMode("thl");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat Sistem Asisten…");
    try { await muatReferensi(); }
    catch (e) {
      return halamanError("Tidak dapat memuat Sistem Asisten", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sistemasisten/")); });
    // tautan lama: dashboard.html?page=… diteruskan ke rute baru oleh dashboard.html
    window.addEventListener("hashchange", () => route());
    route();
  }

  /* ================================================================ DASHBOARD EKSEKUTIF (superadmin & pejabat) */
  // Data: rpc eks_data(periode) — kelas & pendaftaran, asisten + hasil pemeriksa logbook (private.sa_disiplin), log per minggu, tren.
  // Pemeriksa logbook dihitung di database (lihat migrasi 20261127000100); di sini hanya agregasi untuk grafik & tabel.
  const eksOk = () => !!(me && me.eksekutif) && !mode;
  const W_EKS = {
    biru: "#1b5fd1", oranye: "#e8710a", aqua: "#0f9fb4", hijau: "#2e8540", kuning: "#d4a106", merah: "#c4314b", abu: "#9aa6b8", ungu: "#7c3aed",
  };
  const ST_DISIPLIN = {
    mencurigakan: ["Mencurigakan", "bad", W_EKS.merah], perlu_dicek: ["Perlu dicek", "warn", W_EKS.kuning],
    wajar: ["Wajar", "ok", W_EKS.hijau], belum: ["Belum mengisi", "dim", W_EKS.abu],
  };
  // bobot 0 = catatan (diperbolehkan) → lencana abu-abu. Kode lama tetap dikenali bila migrasi 20261128000100 belum dijalankan.
  const TEMUAN = {
    menumpuk_akhir: ["Menumpuk di akhir semester", "bad"], diisi_di_muka: ["Diisi di muka", "bad"], isian_berulang: ["Isian berulang", "warn"],
    menumpuk_tengah: ["Menumpuk di tengah (boleh)", "dim"], jarak_rapat: ["Jarak rapat", "dim"], luar_jadwal: ["Luar jadwal", "dim"], jeda_panjang: ["Jeda panjang", "dim"],
    tanggal_sama: ["Tanggal sama", "bad"], diisi_sekaligus: ["Diisi sekaligus", "bad"], diisi_terlambat: ["Diisi terlambat", "bad"],
  };
  const kelasTemuan = (t) => (t.bobot === 0 ? "dim" : t.bobot >= 3 ? "bad" : (TEMUAN[t.kode] || ["", "warn"])[1] === "bad" && t.bobot >= 2 ? "bad" : "warn");
  const LENGKAP = { sesuai: ["Sesuai target", "ok"], kurang: ["Kurang", "warn"], sangat_kurang: ["Sangat kurang", "bad"], belum_waktunya: ["Belum waktunya", "dim"] };
  const TERTIB = { tertib: ["Tertib", "ok", W_EKS.hijau], cukup: ["Cukup", "warn", W_EKS.kuning], kurang: ["Kurang tertib", "bad", W_EKS.merah],
    belum: ["Belum mengisi", "dim", W_EKS.abu], belum_waktunya: ["Belum dinilai", "dim", "#cbd5e1"] };
  const CATATAN_EKS = { dikonfirmasi: ["Dikonfirmasi tidak disiplin", "bad"], wajar: ["Sudah dicek · wajar", "ok"], ditindaklanjuti: ["Sudah ditindaklanjuti", "gold"] };
  const ATURAN_EKS = [
    ["Tertib tiap pekan", "Dari minggu kuliah yang sudah lewat (minggu UTS tidak dihitung), berapa yang punya log yang diisi pada pekan itu — paling lambat 2 hari setelah pekan berakhir. Log yang diisi sebelum pertemuannya tidak dihitung. ≥ 80% = Tertib, 50–79% = Cukup, < 50% = Kurang tertib."],
    ["Menumpuk di akhir semester", "Log susulan yang diisi pada minggu-minggu kuliah terakhir (bawaan 2 minggu: minggu 15–16 = pertemuan 13–14) atau sesudahnya (UAS). Log susulan = diisi lebih dari 3 hari setelah pertemuannya, atau log ke-2 dst. yang diisi pada hari yang sama (Tutor: ke-3 dst.). 3 log atau lebih → Mencurigakan, 2 log → Perlu dicek, 1 log → catatan."],
    ["Diisi di muka", "Tanggal pertemuan 2 hari atau lebih SETELAH waktu pengisian — mengisi pertemuan yang belum terjadi. 3 log atau lebih → Mencurigakan."],
    ["Isian berulang", "Materi yang sama dipakai berulang, atau satu tautan dokumentasi untuk 3 log atau lebih → Perlu dicek."],
    ["Catatan (tidak dinilai)", "Menumpuk di tengah semester (mis. pertemuan 3–5 diisi di minggu 5), jarak antar-praktikum 1–3 hari, di luar hari jadwal, dan jeda ≥ 3 minggu kuliah tanpa log hanya ditampilkan sebagai catatan abu-abu."],
    ["Harapan jumlah log", "Jumlah minggu kuliah (tanpa UTS) yang sudah lewat, maksimal target pertemuan; setelah perkuliahan selesai = target."],
  ];
  const eksSt = { status: "", tertib: "", lengkap: "", jenis: "", temuan: "", tl: "", cari: "", page: 1, size: 20 };
  const pctBulat = (a, b) => (b ? Math.round((a / b) * 100) + "%" : "—");
  const pctTeks = (a, b) => (b ? (Math.round((a / b) * 1000) / 10).toLocaleString("id-ID") + "%" : "—");
  const badgeEks = (map, k) => (map[k] ? h("span", { class: "badge " + map[k][1], text: map[k][0] }) : null);
  const chipTemuan = (t) => h("span", { class: "badge " + kelasTemuan(t), title: t.detail + (t.bobot === 0 ? " — catatan, tidak dinilai" : ""), text: (TEMUAN[t.kode] || [t.label])[0] });
  const labelMinggu = (P, m) => (m <= 0 ? "Pra" : m > P.minggu_total ? "Pasca" : (P.minggu_uts || []).includes(m) ? "UTS" : String(m));
  const judulMinggu = (P, m) => (m <= 0 ? "Sebelum minggu 1" : m > P.minggu_total ? "Setelah masa kuliah (UAS)" : (P.minggu_uts || []).includes(m) ? `Minggu ke-${m} (UTS)`
    : m > P.minggu_total - (P.minggu_akhir || 2) ? `Minggu ke-${m} (akhir semester)` : `Minggu ke-${m}`);
  const namaFile = (x) => x.replace(/[\\/:*?"<>|]+/g, "-").replace(/\s+/g, "_");

  /** Unduh grafik SVG (kolom) sebagai PNG berjudul + sumber. */
  async function unduhPngEks(svgEl, judul, sub, legend, nama) {
    try {
      const vb = svgEl.viewBox.baseVal, w = vb.width, hh = vb.height;
      const atas = 56 + (legend && legend.length ? 22 : 0), bawah = 26;
      const root = s("svg", { xmlns: NS, width: w, height: atas + hh + bawah, viewBox: `0 0 ${w} ${atas + hh + bawah}`, "font-family": "Plus Jakarta Sans, Segoe UI, Arial, sans-serif" });
      root.append(s("rect", { x: 0, y: 0, width: w, height: atas + hh + bawah, fill: "#ffffff" }));
      root.append(s("text", { x: 16, y: 26, "font-size": 16, "font-weight": 800, fill: "#0f172a" }, judul));
      if (sub) root.append(s("text", { x: 16, y: 45, "font-size": 12, fill: "#64748b" }, sub));
      let lx = 16;
      (legend || []).forEach((it) => {
        root.append(s("rect", { x: lx, y: 59, width: 11, height: 11, rx: 2, fill: it.c }), s("text", { x: lx + 16, y: 69, "font-size": 12, fill: "#334155" }, it.l));
        lx += 30 + it.l.length * 6.6;
      });
      const isi = svgEl.cloneNode(true);
      isi.removeAttribute("style"); isi.setAttribute("x", 0); isi.setAttribute("y", atas); isi.setAttribute("width", w); isi.setAttribute("height", hh);
      isi.querySelectorAll(".on").forEach((x) => x.classList.remove("on")); isi.classList.remove("fokus");
      root.append(isi);
      root.append(s("text", { x: 16, y: atas + hh + 17, "font-size": 10, fill: "#64748b" }, `Sistem Asisten · Dashboard Eksekutif · Departemen Teknik Geodesi FT UGM · ${tglIndo(hariIniDb())}`));
      const img = new Image();
      img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(new XMLSerializer().serializeToString(root));
      await img.decode();
      const cv = document.createElement("canvas");
      cv.width = Math.round(w * 2); cv.height = Math.round((atas + hh + bawah) * 2);
      const ctx = cv.getContext("2d");
      ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, cv.width, cv.height);
      ctx.drawImage(img, 0, 0, cv.width, cv.height);
      const blob = await new Promise((res) => cv.toBlob(res, "image/png"));
      const a = h("a", { href: URL.createObjectURL(blob), download: namaFile(nama) + ".png" });
      document.body.append(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    } catch (e) { toast("Gagal membuat gambar: " + pesanError(e), "bad"); }
  }
  const csvBaris = (kepala, rows) => [kepala.map(csvEsc).join(","), ...rows.map((r) => r.map(csvEsc).join(","))];

  /** Kartu grafik: judul, sub, tombol PNG (bila ada SVG kolom) & CSV, isi, catatan. */
  function kartuEks({ judul, sub, isi, csv, png, catatan, cls }) {
    const svgEl = png && isi && isi.querySelector ? isi.querySelector("svg.vbar") : null;
    return h("section", { class: "card eks-card " + (cls || ""), "aria-label": judul },
      h("div", { class: "eks-card-head" },
        h("div", null, h("h3", { text: judul }), sub ? h("p", { class: "muted small", text: sub }) : null),
        h("div", { class: "actions" },
          svgEl ? h("button", { class: "btn btn-outline btn-sm", type: "button", title: "Unduh grafik (PNG)", on: { click: () => unduhPngEks(svgEl, judul, png.sub || sub, png.legend, png.nama || judul) } }, svg(IK.unduh, 14), "PNG") : null,
          csv ? h("button", { class: "btn btn-ghost btn-sm", type: "button", title: "Unduh data (CSV)", text: "CSV", on: { click: csv } }) : null)),
      isi, catatan ? h("p", { class: "muted small eks-cat", text: catatan }) : null);
  }

  async function halamanEksekutif(param) {
    renderNav("monitor");
    if (!eksOk()) { location.hash = dosenMenu() ? "#/monitor" : "#/"; return; }
    memuat("Menyiapkan Dashboard Eksekutif…");
    const D = await rpc("eks_data", { p_periode: param.get("p") || null });
    const P = D.periode;
    const navTab = dosenMenu() ? tabs([["#/monitor", "Monitor kelas", "kelas"], ["#/monitor?tab=eksekutif" + (P ? "&p=" + P.id : ""), "Dashboard Eksekutif", "eks"]], "eks") : null;
    if (!P) { tampil(navTab, h("div", { class: "empty" }, h("h2", { text: "Belum ada periode" }), h("p", { class: "muted", text: "Data asisten akan tampil setelah admin membuat periode." }))); return; }
    const K = D.kelas, A = D.asisten, nm = P.nama;
    const fP = fSel("Periode", D.daftar_periode.map((p) => [p.id, p.nama + (p.aktif ? " (aktif)" : "")]), P.id, (v) => { location.hash = `#/monitor?tab=eksekutif&p=${v}`; });
    const bMasa = h("button", { class: "btn btn-outline btn-sm", type: "button", on: { click: () => formMasaKuliah(P) } }, svg(IK.jam, 15), "Atur masa kuliah");
    const meta = [h("span", { class: "badge gold", text: nm + (P.aktif ? " · aktif" : "") }),
      h("span", { class: "badge", text: P.selesai ? `Perkuliahan selesai (${P.minggu_total} minggu)` : P.minggu_berjalan ? `Minggu ke-${P.minggu_berjalan} dari ${P.minggu_total}` : "Perkuliahan belum dimulai" }),
      h("span", { class: "badge", text: `Masa kuliah ${tglIndo(P.kuliah_mulai, true)} – ${tglIndo(P.kuliah_selesai, true)}` }),
      h("span", { class: "badge", text: `Target ${P.target} pertemuan/asisten` }),
      P.akhir_mulai ? h("span", { class: "badge", text: `Akhir semester sejak ${tglIndo(P.akhir_mulai, true)} (minggu ${P.minggu_total - (P.minggu_akhir || 2) + 1}–${P.minggu_total})` }) : null];
    tampil(navTab,
      hero("Dashboard Eksekutif Asisten", `Serapan kebutuhan asisten, seleksi pendaftar, dan kedisiplinan logbook asisten praktikum & tutor${me.jabatan ? " · " + me.jabatan : ""}.`, null, meta),
      h("div", { class: "filters eks-filter" }, fP, h("div", { class: "field" }, h("label", { text: " " }), h("div", { class: "actions" }, bMasa,
        tombolDataAsisten(() => A, nm, P.target, true)))),
      eksKebutuhan(K, D, nm), eksPendaftaran(K, D, nm), eksDisiplin(A, D, P), eksTren(D));
  }

  /* --------------------------------------------------------------- 1. kebutuhan & serapan */
  function ringkasMk(K) {
    const mk = new Map();
    K.forEach((k) => {
      const x = mk.get(k.kode_mk) || { kode: k.kode_mk, nama: k.nama_mk, kelas: [], keb: new Set(), kuota: 0, terisi: 0, diterima: 0, lamaran: 0, ditolak: 0, menunggu: 0 };
      x.kelas.push(k); x.keb.add(k.kebutuhan);
      x.kuota += k.kuota_asisten; x.terisi += Math.min(k.diterima, k.kuota_asisten); x.diterima += k.diterima;
      x.lamaran += k.diterima + k.ditolak + k.menunggu; x.ditolak += k.ditolak; x.menunggu += k.menunggu;
      mk.set(k.kode_mk, x);
    });
    return [...mk.values()];
  }
  function eksKebutuhan(K, D, nm) {
    const M = ringkasMk(K);
    const kuota = K.reduce((x, k) => x + k.kuota_asisten, 0), terisi = K.reduce((x, k) => x + Math.min(k.diterima, k.kuota_asisten), 0);
    const mkAda = M.filter((m) => m.diterima > 0).length;
    const kelasAda = K.filter((k) => k.diterima > 0).length;
    const per = (keb) => {
      const ks = K.filter((k) => k.kebutuhan === keb), ms = new Map();
      ks.forEach((k) => ms.set(k.kode_mk, (ms.get(k.kode_mk) || 0) + k.diterima));
      return { kelas: ks.length, mk: ms.size, mkAda: [...ms.values()].filter((v) => v > 0).length, kelasPenuh: ks.filter((k) => k.diterima >= k.kuota_asisten && k.kuota_asisten > 0).length,
        kelasSebagian: ks.filter((k) => k.diterima > 0 && k.diterima < k.kuota_asisten).length, kelasKosong: ks.filter((k) => !k.diterima).length,
        kuota: ks.reduce((x, k) => x + k.kuota_asisten, 0), terisi: ks.reduce((x, k) => x + Math.min(k.diterima, k.kuota_asisten), 0) };
    };
    const KEB = [["Asisten Praktikum", W_EKS.biru], ["Tutor", W_EKS.oranye]];
    const R = Object.fromEntries(KEB.map(([k]) => [k, per(k)]));
    const tanpa = M.filter((m) => !m.diterima).sort((a, b) => a.nama.localeCompare(b.nama));
    const legenda = (xs) => h("div", { class: "legend" }, xs.map(([l, c]) => h("span", null, h("i", { style: { background: c } }), l)));
    const grafikMk = h("div", null, barList(KEB.map(([k]) => ({ l: k, sub: `${R[k].mk} MK · ${R[k].kelas} kelas`,
      parts: [{ v: R[k].mkAda, c: W_EKS.hijau, t: "MK berasisten" }, { v: R[k].mk - R[k].mkAda, c: W_EKS.merah, t: "MK tanpa asisten" }] }))),
      legenda([["MK berasisten", W_EKS.hijau], ["MK tanpa asisten", W_EKS.merah]]));
    const grafikKelas = h("div", null, barList(KEB.map(([k]) => ({ l: k, sub: `${R[k].terisi} dari ${R[k].kuota} kursi terisi`,
      parts: [{ v: R[k].kelasPenuh, c: W_EKS.hijau, t: "Kuota terpenuhi" }, { v: R[k].kelasSebagian, c: W_EKS.kuning, t: "Sebagian" }, { v: R[k].kelasKosong, c: W_EKS.merah, t: "Tanpa asisten" }] }))),
      legenda([["Kuota terpenuhi", W_EKS.hijau], ["Sebagian", W_EKS.kuning], ["Tanpa asisten", W_EKS.merah]]));
    const csvMk = () => unduhCsv(`Serapan_asisten_${namaFile(nm)}.csv`, csvBaris(["Kode MK", "Mata kuliah", "Kebutuhan", "Kelas", "Kuota asisten", "Diterima", "Serapan (%)", "Pendaftar (lamaran)"],
      M.map((m) => [m.kode, m.nama, [...m.keb].join(" & "), m.kelas.map((k) => k.kelas).join(" "), m.kuota, m.diterima, m.kuota ? Math.round((m.terisi / m.kuota) * 100) : "", m.lamaran])));
    return h("section", { class: "eks-sec", id: "eks-kebutuhan" },
      sectionHead("Kebutuhan & serapan asisten"),
      h("div", { class: "stats" },
        stat("MK membuka asisten", angka(M.length), `${angka(K.length)} kelas · Praktikum ${R["Asisten Praktikum"].mk} · Tutor ${R.Tutor.mk} MK`, W_EKS.biru),
        stat("Kuota asisten", angka(kuota), `${angka(R["Asisten Praktikum"].kuota)} praktikum · ${angka(R.Tutor.kuota)} tutor`, W_EKS.aqua),
        stat("Serapan kuota", pctTeks(terisi, kuota), `${angka(terisi)} dari ${angka(kuota)} kursi terisi`, terisi >= kuota ? W_EKS.hijau : W_EKS.kuning),
        stat("MK berasisten", angka(mkAda), `${pctTeks(mkAda, M.length)} MK · ${angka(kelasAda)} dari ${angka(K.length)} kelas`, W_EKS.hijau),
        stat("MK tanpa asisten", angka(M.length - mkAda), tanpa.length ? "lihat daftar di bawah" : "semua MK mendapat asisten", M.length - mkAda ? W_EKS.merah : W_EKS.hijau)),
      h("div", { class: "grid-3" },
        kartuEks({ judul: "MK yang akhirnya punya asisten", sub: "Per jenis kebutuhan (satu MK dihitung sekali per jenis)", isi: grafikMk, csv: csvMk }),
        kartuEks({ judul: "Keterisian kuota per kelas", sub: "Jumlah kelas: kuota penuh, sebagian, atau tanpa asisten", isi: grafikKelas }),
        kartuEks({ judul: "Serapan kursi asisten", sub: `${angka(terisi)} dari ${angka(kuota)} kursi`, isi: donut([{ l: "Terisi", v: terisi, c: W_EKS.hijau }, { l: "Kosong", v: Math.max(0, kuota - terisi), c: W_EKS.abu }],
          pctBulat(terisi, kuota), "terisi") })),
      tanpa.length ? kartuEks({ judul: `MK tanpa asisten (${tanpa.length})`, sub: "Tidak ada pendaftar yang diterima di semua kelasnya", cls: "eks-list",
        isi: h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Mata kuliah", "Kebutuhan", "Kelas", "Dosen", "Kuota", "Pendaftar"].map((t, i) => h("th", { class: i >= 4 ? "num" : null, text: t })))),
          h("tbody", null, tanpa.map((m) => h("tr", null, h("td", null, h("b", { text: m.nama }), h("div", { class: "muted small", text: m.kode })),
            h("td", { text: [...m.keb].join(" & ") }), h("td", { text: m.kelas.map((k) => k.kelas).join(", ") }),
            h("td", { class: "small", text: [...new Set(m.kelas.map((k) => k.dosen).filter(Boolean))].join(" · ") || "—" }),
            h("td", { class: "num", text: angka(m.kuota) }), h("td", { class: "num", text: angka(m.lamaran) })))))) }) : null);
  }

  /* --------------------------------------------------------------- 2. pendaftaran */
  function eksPendaftaran(K, D, nm) {
    const M = ringkasMk(K);
    const lamaran = M.reduce((x, m) => x + m.lamaran, 0), dit = K.reduce((x, k) => x + k.diterima, 0);
    const tolakOto = K.reduce((x, k) => x + (k.ditolak_otomatis || 0), 0), tolak = K.reduce((x, k) => x + k.ditolak, 0) - tolakOto;
    const tunggu = K.reduce((x, k) => x + k.menunggu, 0);
    const diminati = M.filter((m) => m.lamaran).sort((a, b) => b.lamaran - a.lamaran || a.nama.localeCompare(b.nama)).slice(0, 10);
    const sepi = M.filter((m) => !m.lamaran).sort((a, b) => a.nama.localeCompare(b.nama));
    const kurang = M.filter((m) => m.lamaran && m.lamaran < m.kuota).sort((a, b) => a.lamaran / a.kuota - b.lamaran / b.kuota);
    const csvP = () => unduhCsv(`Pendaftaran_asisten_${namaFile(nm)}.csv`, csvBaris(["Kode MK", "Mata kuliah", "Kuota", "Lamaran", "Diterima", "Ditolak", "Menunggu", "Lamaran per kursi"],
      M.sort((a, b) => b.lamaran - a.lamaran).map((m) => [m.kode, m.nama, m.kuota, m.lamaran, m.diterima, m.ditolak, m.menunggu, m.kuota ? (m.lamaran / m.kuota).toFixed(2).replace(".", ",") : ""])));
    return h("section", { class: "eks-sec", id: "eks-pendaftaran" },
      sectionHead("Pendaftaran & seleksi"),
      h("div", { class: "stats" },
        stat("Pendaftar", angka(D.pendaftar_unik), `mahasiswa · ${angka(lamaran)} lamaran kelas`, W_EKS.biru),
        stat("Diterima", angka(dit), `${pctTeks(dit, lamaran)} lamaran · ${angka(D.diterima_unik)} mahasiswa`, W_EKS.hijau),
        stat("Ditolak", angka(tolak + tolakOto), `${pctTeks(tolak + tolakOto, lamaran)} · ${angka(tolakOto)} otomatis saat ditutup`, W_EKS.merah),
        stat("Menunggu keputusan", angka(tunggu), tunggu ? "belum diputuskan dosen" : "semua sudah diputuskan", tunggu ? W_EKS.kuning : W_EKS.hijau),
        stat("MK tanpa pendaftar", angka(sepi.length), `${angka(kurang.length)} MK pendaftarnya < kuota`, sepi.length ? W_EKS.merah : W_EKS.hijau)),
      h("div", { class: "chart-grid" },
        kartuEks({ judul: "MK paling banyak pendaftar", sub: "10 teratas · jumlah lamaran per status", csv: csvP,
          isi: diminati.length ? h("div", null, barList(diminati.map((m) => ({ l: m.nama, sub: `${m.kode} · kuota ${m.kuota} · ${(m.kuota ? m.lamaran / m.kuota : 0).toFixed(1).replace(".", ",")} pendaftar/kursi`,
            parts: [{ v: m.diterima, c: W_EKS.hijau, t: "Diterima" }, { v: m.ditolak, c: W_EKS.merah, t: "Ditolak" }, { v: m.menunggu, c: W_EKS.kuning, t: "Menunggu" }] }))),
            h("div", { class: "legend" }, [["Diterima", W_EKS.hijau], ["Ditolak", W_EKS.merah], ["Menunggu", W_EKS.kuning]].map(([l, c]) => h("span", null, h("i", { style: { background: c } }), l))))
            : h("p", { class: "muted", text: "Belum ada pendaftar." }) }),
        kartuEks({ judul: "Status lamaran", sub: `${angka(lamaran)} lamaran kelas`, isi: donut([
          { l: "Diterima", v: dit, c: W_EKS.hijau }, { l: "Ditolak dosen", v: tolak, c: W_EKS.merah },
          { l: "Ditolak otomatis", v: tolakOto, c: "#e48aa0" }, { l: "Menunggu", v: tunggu, c: W_EKS.kuning }], pctBulat(dit, lamaran), "diterima") })),
      sepi.length || kurang.length ? h("div", { class: "grid-3" },
        sepi.length ? kartuEks({ judul: `Tidak ada pendaftar (${sepi.length} MK)`, cls: "eks-list", isi: h("ul", { class: "eks-ul" }, sepi.map((m) =>
          h("li", null, h("b", { text: m.nama }), h("span", { class: "muted small", text: ` · ${m.kode} · ${[...m.keb].join(" & ")} · kelas ${m.kelas.map((k) => k.kelas).join(", ")}` })))) }) : null,
        kurang.length ? kartuEks({ judul: `Pendaftar kurang dari kuota (${kurang.length} MK)`, cls: "eks-list", isi: h("ul", { class: "eks-ul" }, kurang.map((m) =>
          h("li", null, h("b", { text: m.nama }), h("span", { class: "muted small", text: ` · ${m.lamaran} pendaftar untuk ${m.kuota} kursi` })))) }) : null) : null);
  }

  /* --------------------------------------------------------------- 3. kedisiplinan logbook */
  function eksDisiplin(A, D, P) {
    const n = A.length, nm = P.nama;
    const hit = (st) => A.filter((a) => a.status === st).length;
    const tertibKat = (k) => A.filter((a) => a.ketertiban === k).length;
    const tumpukAkhir = A.filter((a) => (a.temuan || []).some((t) => t.kode === "menumpuk_akhir" && t.bobot > 0));
    const sudahNilai = A.filter((a) => a.ketertiban && a.ketertiban !== "belum_waktunya");
    const rata = n ? A.reduce((x, a) => x + a.jumlah_log, 0) / n : 0;
    const harapan = P.harapan ?? (A.length ? A[0].harapan : 0);
    const sesuai = A.filter((a) => a.kelengkapan === "sesuai").length;
    const temuanHit = Object.keys(TEMUAN).map((k) => {
      const xs = A.filter((a) => (a.temuan || []).some((t) => t.kode === k));
      return { k, v: xs.length, nilai: xs.some((a) => a.temuan.some((t) => t.kode === k && t.bobot > 0)) };
    }).filter((x) => x.v);
    const fokus = (k, v) => () => { Object.assign(eksSt, { status: "", tertib: "", temuan: "", page: 1 }, { [k]: v }); gambarTabel(); $("#eks-tabel").scrollIntoView({ behavior: "smooth" }); };
    const mg = D.mingguan || [];
    const grafikMg = kolom(mg.map((w) => ({ k: w.minggu, l: labelMinggu(P, w.minggu), judul: judulMinggu(P, w.minggu) })),
      [{ k: "kegiatan", l: "Menurut tanggal pertemuan", c: W_EKS.biru }, { k: "diisi", l: "Menurut tanggal diisi", c: W_EKS.oranye }],
      (c, sk) => (mg.find((w) => w.minggu === c) || {})[sk] || 0, { grouped: true, label: "Log per minggu perkuliahan", lebar: 56 });
    const maks = Math.min(30, Math.max(P.target + 3, ...A.map((a) => a.jumlah_log)));
    const ember = Array.from({ length: maks + 1 }, (_, i) => i);
    const grafikLog = kolom(ember.map((i) => ({ k: i, l: i === maks && A.some((a) => a.jumlah_log > maks) ? maks + "+" : String(i), judul: `${i === maks ? i + "+" : i} log` })),
      [{ k: "ok", l: `Memenuhi harapan saat ini (≥ ${harapan})`, c: W_EKS.hijau }, { k: "kurang", l: "Di bawah harapan", c: W_EKS.merah }],
      (c, sk) => A.filter((a) => Math.min(a.jumlah_log, maks) === c && (sk === "ok" ? a.jumlah_log >= a.harapan : a.jumlah_log < a.harapan)).length,
      { label: "Sebaran jumlah log per asisten" });
    const perMk = new Map();
    A.forEach((a) => { const x = perMk.get(a.kode_mk) || { l: a.nama_mk, kode: a.kode_mk, st: {} }; x.st[a.status] = (x.st[a.status] || 0) + 1; perMk.set(a.kode_mk, x); });
    const mkRows = [...perMk.values()].sort((a, b) => ((b.st.mencurigakan || 0) * 10 + (b.st.perlu_dicek || 0)) - ((a.st.mencurigakan || 0) * 10 + (a.st.perlu_dicek || 0)) || a.l.localeCompare(b.l));
    const daftarTertib = A.filter((a) => a.ketertiban === "tertib").sort((a, b) => (b.tertib_pct || 0) - (a.tertib_pct || 0) || a.nama.localeCompare(b.nama));
    const daftarTumpuk = tumpukAkhir.slice().sort((a, b) => (b.tumpuk_akhir || 0) - (a.tumpuk_akhir || 0) || a.nama.localeCompare(b.nama));
    const itemAsisten = (a, ket) => h("li", null, h("button", { class: "linkbtn eks-nama", type: "button", text: a.nama, on: { click: () => rincianEks(a, P) } }),
      h("span", { class: "muted small", text: ` · ${a.nama_mk} ${a.kelas} · ${ket}` }));
    const akhirTeks = `minggu ${P.minggu_total - (P.minggu_akhir || 2) + 1}–${P.minggu_total} & sesudahnya`;
    return h("section", { class: "eks-sec", id: "eks-disiplin" },
      sectionHead("Kedisiplinan logbook asisten"),
      h("div", { class: "notice info" }, h("span", null, h("strong", { text: "Pemeriksa otomatis. " }),
        `Dua hal utama: (1) apakah asisten mengisi logbook tertib tiap pekan, dan (2) apakah ia menumpuk logbook di akhir semester (${akhirTeks}). `,
        `Menumpuk di tengah semester diperbolehkan dan hanya dicatat. Minggu UTS (${(P.minggu_uts || []).join(" & ") || "—"}) tidak dihitung. `,
        `Target ${P.target} pertemuan; harapan saat ini ${harapan} log (${P.minggu_kuliah_lewat ?? "?"} minggu kuliah sudah lewat). Hasil pemeriksa adalah penanda untuk dicek, bukan vonis.`)),
      h("div", { class: "stats" },
        stat("Asisten aktif", angka(n), `${angka(n - hit("belum"))} sudah mengisi · ${angka(hit("belum"))} belum`, W_EKS.biru),
        stat("Tertib tiap pekan", angka(tertibKat("tertib")), `${pctTeks(tertibKat("tertib"), sudahNilai.length)} asisten · ≥ 80% pekan tepat waktu`, W_EKS.hijau, fokus("tertib", "tertib")),
        stat("Menumpuk di akhir semester", angka(tumpukAkhir.length), `${pctTeks(tumpukAkhir.length, n)} · ${angka(n - tumpukAkhir.length - hit("belum"))} asisten tidak menumpuk`, W_EKS.merah, fokus("temuan", "menumpuk_akhir")),
        stat("Rata-rata log", angka(rata, 1), `harapan ${harapan} · ${angka(sesuai)} asisten sesuai target`, W_EKS.aqua),
        stat("Mencurigakan", angka(hit("mencurigakan")), `${pctTeks(hit("mencurigakan"), n)} asisten`, W_EKS.merah, fokus("status", "mencurigakan")),
        stat("Perlu dicek", angka(hit("perlu_dicek")), `${pctTeks(hit("perlu_dicek"), n)} asisten`, W_EKS.kuning, fokus("status", "perlu_dicek"))),
      kartuEks({ judul: "Log per minggu perkuliahan", sub: `Biru = minggu pertemuan · oranye = minggu logbook diisi. Oranye yang menjulang di minggu akhir (${akhirTeks}) menandakan logbook ditumpuk di akhir semester.`,
        isi: grafikMg, png: { nama: `Log_per_minggu_${nm}`, sub: nm, legend: [{ l: "Menurut tanggal pertemuan", c: W_EKS.biru }, { l: "Menurut tanggal diisi", c: W_EKS.oranye }] },
        csv: () => unduhCsv(`Log_per_minggu_${namaFile(nm)}.csv`, csvBaris(["Minggu", "Log menurut tanggal pertemuan", "Log menurut tanggal diisi"], mg.map((w) => [judulMinggu(P, w.minggu), w.kegiatan, w.diisi]))),
        catatan: "Tanggal diisi hanya dihitung untuk log yang waktu pengisiannya diketahui (sistem baru & Log-ID lama bercap waktu)." }),
      h("div", { class: "grid-3" },
        kartuEks({ judul: "Tertib tiap pekan", sub: `${angka(sudahNilai.length)} asisten dinilai`, isi: donut(["tertib", "cukup", "kurang", "belum"].map((k) => ({ l: TERTIB[k][0], v: tertibKat(k), c: TERTIB[k][2] })),
          pctBulat(tertibKat("tertib"), sudahNilai.length), "tertib") }),
        kartuEks({ judul: "Status kedisiplinan", sub: `${angka(n)} asisten`, isi: donut(Object.entries(ST_DISIPLIN).map(([k, [l, , c]]) => ({ l, v: hit(k), c })),
          angka(hit("mencurigakan") + hit("perlu_dicek")), "perlu perhatian") }),
        kartuEks({ judul: "Jenis temuan", sub: "Jumlah asisten · abu-abu = catatan, tidak dinilai", isi: temuanHit.length ? barList(temuanHit.sort((a, b) => b.nilai - a.nilai || b.v - a.v).map((x) => ({
          l: TEMUAN[x.k][0], sub: pctTeks(x.v, n) + " asisten", parts: [{ v: x.v, c: !x.nilai ? W_EKS.abu : TEMUAN[x.k][1] === "bad" ? W_EKS.merah : W_EKS.kuning }] }))) : h("p", { class: "muted", text: "Tidak ada temuan." }) })),
      h("div", { class: "grid-3 eks-2" },
        kartuEks({ judul: `Tertib tiap pekan (${daftarTertib.length})`, sub: "Asisten yang ≥ 80% pekan kuliahnya diisi tepat waktu", cls: "eks-list",
          csv: daftarTertib.length ? () => unduhCsv(`Asisten_tertib_${namaFile(nm)}.csv`, csvBaris(["Nama", "NIM", "Mata kuliah", "Kelas", "Pekan tertib", "Pekan kuliah lewat", "Persen"],
            daftarTertib.map((a) => [a.nama, a.nim, a.nama_mk, a.kelas, a.minggu_tertib, a.minggu_kuliah_lewat, a.tertib_pct]))) : null,
          isi: daftarTertib.length ? h("ul", { class: "eks-ul" }, daftarTertib.map((a) => itemAsisten(a, `${a.minggu_tertib}/${a.minggu_kuliah_lewat} pekan (${angka(a.tertib_pct, 0)}%)`)))
            : h("p", { class: "muted", text: "Belum ada asisten yang tertib ≥ 80% pekan." }) }),
        kartuEks({ judul: `Menumpuk di akhir semester (${daftarTumpuk.length})`, sub: `Log susulan diisi pada ${akhirTeks}`, cls: "eks-list",
          csv: daftarTumpuk.length ? () => unduhCsv(`Asisten_menumpuk_akhir_${namaFile(nm)}.csv`, csvBaris(["Nama", "NIM", "Mata kuliah", "Kelas", "Log susulan di akhir", "Jumlah log", "Keterangan"],
            daftarTumpuk.map((a) => [a.nama, a.nim, a.nama_mk, a.kelas, a.tumpuk_akhir, a.jumlah_log, (a.temuan.find((t) => t.kode === "menumpuk_akhir") || {}).detail || ""]))) : null,
          isi: daftarTumpuk.length ? h("ul", { class: "eks-ul" }, daftarTumpuk.map((a) => itemAsisten(a, `${a.tumpuk_akhir} log susulan dari ${a.jumlah_log}`)))
            : h("p", { class: "muted", text: P.minggu_berjalan >= P.minggu_total - (P.minggu_akhir || 2) + 1 || P.selesai ? "Tidak ada asisten yang menumpuk logbook di akhir semester." : "Akhir semester belum tiba." }) })),
      h("div", { class: "grid-3 eks-2" },
        kartuEks({ judul: "Jumlah log per asisten", sub: `Target akhir semester ${P.target} log · harapan saat ini ${harapan}`, isi: grafikLog,
          png: { nama: `Jumlah_log_${nm}`, sub: nm, legend: [{ l: `Memenuhi harapan (≥ ${harapan})`, c: W_EKS.hijau }, { l: "Di bawah harapan", c: W_EKS.merah }] } }),
        mkRows.length ? kartuEks({ judul: "Kedisiplinan per mata kuliah", sub: "Jumlah asisten per status — MK dengan asisten mencurigakan di atas",
          isi: h("div", null, barList(mkRows.map((m) => ({ l: m.l, sub: m.kode, parts: Object.entries(ST_DISIPLIN).map(([k, [t, , c]]) => ({ v: m.st[k] || 0, c, t })) }))),
            h("div", { class: "legend" }, Object.values(ST_DISIPLIN).map(([l, , c]) => h("span", null, h("i", { style: { background: c } }), l)))) }) : null),
      tabelAsistenEks(A, P),
      h("details", { class: "card eks-aturan" }, h("summary", { text: "Cara kerja pemeriksa logbook" }),
        h("p", { class: "muted small", text: "Temuan yang dinilai diberi bobot 1–3; skor ≥ 3 = Mencurigakan, 1–2 = Perlu dicek, 0 = Wajar. Pengaturan minggu UTS, jendela akhir semester, dan target pertemuan ada di Kelola → Pengaturan (admin)." }),
        h("dl", { class: "kv" }, ATURAN_EKS.map(([a, b]) => [h("dt", { text: a }), h("dd", { text: b })]))));
  }

  let gambarTabel = () => {};
  function tabelAsistenEks(A, P) {
    const box = h("div");
    const st = eksSt;
    const ubah = (k) => (v) => { st[k] = v; st.page = 1; gambarTabel(); };
    const fl = h("div", { class: "filters" },
      fSel("Status", [["", "Semua status"], ...Object.entries(ST_DISIPLIN).map(([k, [l]]) => [k, l])], st.status, ubah("status")),
      fSel("Tertib tiap pekan", [["", "Semua"], ...Object.entries(TERTIB).map(([k, [l]]) => [k, l])], st.tertib, ubah("tertib")),
      fSel("Kelengkapan", [["", "Semua"], ...Object.entries(LENGKAP).map(([k, [l]]) => [k, l])], st.lengkap, ubah("lengkap")),
      fSel("Jenis", [["", "Semua"], ["Asisten Praktikum", "Asisten Praktikum"], ["Tutor", "Tutor"]], st.jenis, ubah("jenis")),
      fSel("Temuan", [["", "Semua"], ...Object.entries(TEMUAN).map(([k, [l]]) => [k, l])], st.temuan, ubah("temuan")),
      fSel("Tindak lanjut", [["", "Semua"], ["belum", "Belum dicatat"], ...Object.entries(CATATAN_EKS).map(([k, [l]]) => [k, l])], st.tl, ubah("tl")),
      h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", value: st.cari, placeholder: "Nama, NIM, MK…",
        on: { input: debounce((e) => { st.cari = e.target.value; st.page = 1; gambarTabel(); }, 200) } })));
    const filter = () => {
      const c = st.cari.toLowerCase();
      return A.filter((a) => (!st.status || a.status === st.status) && (!st.tertib || a.ketertiban === st.tertib) && (!st.lengkap || a.kelengkapan === st.lengkap) && (!st.jenis || a.kebutuhan === st.jenis)
        && (!st.temuan || (a.temuan || []).some((t) => t.kode === st.temuan))
        && (!st.tl || (st.tl === "belum" ? !a.catatan : a.catatan && a.catatan.status === st.tl))
        && (!c || `${a.nama} ${a.nim || ""} ${a.nama_mk} ${a.kode_mk}`.toLowerCase().includes(c)));
    };
    const csv = () => unduhCsv(`Kedisiplinan_logbook_${namaFile(P.nama)}.csv`, csvBaris(
      ["Nama", "NIM", "Kode MK", "Mata kuliah", "Kelas", "Jenis", "Jumlah log", "Harapan saat ini", "Target", "Pekan tertib", "Pekan kuliah lewat", "Tertib tiap pekan", "Log susulan di akhir", "Minggu tercakup", "Kelengkapan", "Skor", "Status", "Temuan", "Log terakhir", "Terakhir diisi", "Tindak lanjut", "Catatan"],
      filter().map((a) => [a.nama, a.nim, a.kode_mk, a.nama_mk, a.kelas, a.kebutuhan, a.jumlah_log, a.harapan, P.target, a.minggu_tertib ?? "", a.minggu_kuliah_lewat ?? "",
        (TERTIB[a.ketertiban] || [""])[0], a.tumpuk_akhir ?? "", a.minggu_tercakup,
        (LENGKAP[a.kelengkapan] || [""])[0], a.skor, ST_DISIPLIN[a.status][0], (a.temuan || []).map((t) => `${TEMUAN[t.kode] ? TEMUAN[t.kode][0] : t.kode}${t.bobot === 0 ? " (catatan)" : ""}: ${t.detail}`).join(" | "),
        a.log_terakhir || "", a.diisi_terakhir || "", a.catatan ? CATATAN_EKS[a.catatan.status][0] : "", a.catatan ? a.catatan.catatan || "" : ""])));
    gambarTabel = () => {
      const rows = filter();
      ganti(box, rows.length ? [h("div", { class: "table-wrap" }, h("table", { class: "data eks-asisten" },
        h("thead", null, h("tr", null, ["Asisten", "Mata kuliah", "Log", "Tertib tiap pekan", "Temuan", "Status", "Tindak lanjut"].map((t) => h("th", { text: t })))),
        h("tbody", null, potong(rows, st).map((a) => h("tr", { class: "click", tabindex: 0, on: { click: () => rincianEks(a, P), keydown: (e) => { if (e.key === "Enter") rincianEks(a, P); } } },
          h("td", null, h("b", { text: a.nama }), h("div", { class: "muted small", text: a.nim || a.email })),
          h("td", null, a.nama_mk, h("div", { class: "muted small", text: `${a.kode_mk} · kelas ${a.kelas} · ${a.kebutuhan === "Tutor" ? "Tutor" : "Praktikum"}` })),
          h("td", { class: "nowrap" }, h("b", { text: `${a.jumlah_log}` }), h("span", { class: "muted", text: ` / ${a.harapan}` }), h("div", null, badgeEks(LENGKAP, a.kelengkapan)),
            h("div", { class: "muted small", text: `${a.hari_berbeda} hari · ${a.minggu_tercakup} minggu` })),
          h("td", { class: "nowrap" }, badgeEks(TERTIB, a.ketertiban), a.minggu_kuliah_lewat ? h("div", { class: "muted small", text: `${a.minggu_tertib}/${a.minggu_kuliah_lewat} pekan` }) : null),
          h("td", null, (a.temuan || []).length ? h("div", { class: "chips" }, a.temuan.slice().sort((x, y) => y.bobot - x.bobot).map(chipTemuan)) : h("span", { class: "muted", text: "—" })),
          h("td", null, badgeEks(ST_DISIPLIN, a.status), a.skor ? h("div", { class: "muted small", text: "skor " + a.skor }) : null),
          h("td", null, a.catatan ? [badgeEks(CATATAN_EKS, a.catatan.status), a.catatan.catatan ? h("div", { class: "muted small eks-potong", text: a.catatan.catatan }) : null] : h("span", { class: "muted small", text: "Belum dicatat" }))))))),
        pager(rows.length, st, gambarTabel)] : h("div", { class: "empty" }, h("p", { text: "Tidak ada asisten yang cocok dengan filter." })));
    };
    gambarTabel();
    return h("section", { class: "card eks-card", id: "eks-tabel" },
      h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: "Daftar asisten & hasil pemeriksaan" }),
        h("p", { class: "muted small", text: "Klik baris untuk melihat logbook bertanda dan mencatat tindak lanjut. Urut dari skor tertinggi." })),
        h("div", { class: "actions" }, h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "CSV", title: "Unduh daftar sesuai filter", on: { click: csv } }))),
      fl, box);
  }

  async function rincianEks(a, P) {
    const isi = h("div", null, h("div", { class: "loading-screen kecil" }, h("span", { class: "spinner" })));
    const ctl = bukaBesar(a.nama, `${a.nama_mk} · kelas ${a.kelas} · ${a.kebutuhan}`, isi, null);
    ctl.dlg.classList.add("dlg-xl");
    let d;
    try { d = await rpc("eks_logbook", { p_pendaftaran: a.pendaftaran_id }); }
    catch (e) { ganti(isi, h("div", { class: "notice bad", text: pesanError(e) })); return; }
    const r = d.hasil, L = d.logbook, k = d.kelas;
    const mgT = d.periode.minggu_total;
    const perMg = Array.from({ length: mgT + 2 }, (_, i) => i);
    const mgDiisi = (l) => (l.diisi ? Math.min(mgT + 1, Math.max(0, Math.floor((new Date(l.diisi) - new Date(d.periode.kuliah_mulai + "T00:00:00+07:00")) / 6048e5) + 1)) : null);
    const grafik = kolom(perMg.map((m) => ({ k: m, l: labelMinggu(d.periode, m), judul: judulMinggu(d.periode, m) })),
      [{ k: "keg", l: "Tanggal pertemuan", c: W_EKS.biru }, { k: "isi", l: "Tanggal diisi", c: W_EKS.oranye }],
      (m, sk) => L.filter((l) => (sk === "keg" ? Math.min(mgT + 1, Math.max(0, l.minggu_kuliah)) : mgDiisi(l)) === m).length, { grouped: true, label: "Log per minggu", lebar: 52 });
    const v = { status: d.catatan ? d.catatan.status : "", catatan: d.catatan ? d.catatan.catatan || "" : "" };
    const seg = h("div", { class: "seg" }, Object.entries(CATATAN_EKS).map(([kk, [t]]) => h("button", { type: "button", class: v.status === kk ? "active" : null, text: t,
      on: { click: (e) => { v.status = v.status === kk ? "" : kk; seg.querySelectorAll("button").forEach((b) => b.classList.toggle("active", b === e.target && !!v.status)); } } })));
    const ta = h("textarea", { class: "input", rows: 3, maxlength: 1000, value: v.catatan, placeholder: "Mis. sudah dikonfirmasi ke asisten & dosen pengampu; asisten mengaku mengisi di akhir…", on: { input: (e) => { v.catatan = e.target.value; } } });
    const bSimpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan catatan");
    bSimpan.onclick = () => sibuk(bSimpan, async () => {
      try {
        const c = await rpc("eks_catat", { p_pendaftaran: a.pendaftaran_id, p_status: v.status || null, p_catatan: v.catatan || null });
        a.catatan = c; toast(c ? "Catatan tindak lanjut tersimpan." : "Catatan dihapus.", "ok"); gambarTabel();
      } catch (e) { galat(e); }
    });
    ganti(isi,
      h("div", { class: "eks-ringkas" },
        h("div", null, h("span", { class: "muted small", text: "Status" }), h("div", null, badgeEks(ST_DISIPLIN, r.status), r.skor ? h("span", { class: "muted small", text: " skor " + r.skor }) : null)),
        h("div", null, h("span", { class: "muted small", text: "Jumlah log" }), h("b", { text: `${r.jumlah_log} / ${r.harapan}` }), h("div", null, badgeEks(LENGKAP, r.kelengkapan))),
        h("div", null, h("span", { class: "muted small", text: "Tertib tiap pekan" }), h("b", { text: r.minggu_kuliah_lewat ? `${r.minggu_tertib} / ${r.minggu_kuliah_lewat} pekan` : "—" }),
          h("div", null, badgeEks(TERTIB, r.ketertiban))),
        h("div", null, h("span", { class: "muted small", text: "Susulan di akhir semester" }), h("b", { text: String(r.tumpuk_akhir ?? 0) })),
        h("div", null, h("span", { class: "muted small", text: "Minggu tercakup" }), h("b", { text: `${r.minggu_tercakup} / ${mgT}` })),
        h("div", null, h("span", { class: "muted small", text: "Jadwal kelas" }), h("b", { text: jadwal(k) }), h("div", { class: "muted small", text: k.dosen || "" }))),
      (r.temuan || []).some((t) => t.bobot > 0) ? h("div", { class: "notice warn eks-temuan" }, h("div", null, h("strong", { text: "Temuan pemeriksa" }),
        h("ul", null, r.temuan.filter((t) => t.bobot > 0).map((t) => h("li", null, h("b", { text: (TEMUAN[t.kode] || [t.label])[0] + ": " }), t.detail, h("span", { class: "muted small", text: ` (bobot ${t.bobot})` }))))))
        : h("div", { class: "notice ok", text: L.length ? "Tidak ada pola yang dinilai melanggar pada logbook ini." : "Asisten ini belum mengisi logbook." }),
      (r.temuan || []).some((t) => t.bobot === 0) ? h("div", { class: "notice eks-temuan eks-info" }, h("div", null, h("strong", { text: "Catatan (tidak dinilai)" }),
        h("ul", null, r.temuan.filter((t) => t.bobot === 0).map((t) => h("li", null, h("b", { text: (TEMUAN[t.kode] || [t.label])[0] + ": " }), t.detail))))) : null,
      L.length ? h("div", { class: "eks-mini" }, h("h4", { text: "Log per minggu perkuliahan" }), grafik) : null,
      L.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Tanggal", "Jam", "Materi", "Hadir", "Dok.", "Diisi", "Tanda"].map((t) => h("th", { text: t })))),
        h("tbody", null, L.map((l) => h("tr", { class: l.tanda.some((t) => TEMUAN[t] && TEMUAN[t][1] !== "dim") ? "eks-bertanda" : l.tanda.length ? "eks-catatan" : null },
          h("td", { class: "nowrap" }, h("b", { text: tglIndo(l.tanggal, true) }), h("div", { class: "muted small", text: `${hariDari(l.tanggal)} · ${judulMinggu(d.periode, l.minggu_kuliah).toLowerCase()}` })),
          h("td", { class: "nowrap small", text: l.jam_mulai ? `${l.jam_mulai}–${l.jam_selesai}` : "—" }),
          h("td", null, l.materi, l.catatan_dosen ? h("div", { class: "muted small", text: "Catatan dosen: " + l.catatan_dosen }) : null),
          h("td", { class: "num", text: l.jumlah_hadir ?? "—" }),
          h("td", null, linkBtn(l.link_dokumentasi, "Lihat", IK.mata, "linkbtn") || "—"),
          h("td", { class: "small nowrap" }, l.diisi ? [tglIndo(l.diisi, true), h("div", { class: "muted", text: new Date(l.diisi).toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit", timeZone: "Asia/Jakarta" }) + " WIB" })]
            : h("span", { class: "muted", title: "Data impor tanpa cap waktu pengisian", text: "tidak diketahui" })),
          h("td", null, l.tanda.length ? h("div", { class: "chips" }, l.tanda.map((t) => badgeEks(TEMUAN, t))) : l.diisi ? h("span", { class: "badge ok", text: "Tepat waktu" }) : null)))))) : null,
      h("div", { class: "card eks-catat" }, h("h4", { text: "Catatan tindak lanjut" }),
        h("p", { class: "muted small", text: "Hanya terlihat oleh superadmin & pejabat. Klik status sekali lagi lalu simpan untuk menghapus catatan." }),
        seg, ta, h("div", { class: "actions", style: { "margin-top": "10px" } }, bSimpan,
          d.catatan ? h("span", { class: "muted small", text: `Terakhir: ${d.catatan.oleh || "—"}, ${tglIndo(d.catatan.updated_at, true)}` }) : null)));
  }

  function formMasaKuliah(P) {
    const v = { mulai: P.kuliah_mulai, selesai: P.kuliah_selesai };
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 16), "Simpan");
    btn.onclick = () => sibuk(btn, async () => {
      try { await rpc("atur_masa_kuliah", { p_periode: P.id, p_mulai: v.mulai, p_selesai: v.selesai }); ctl.tutup(true); toast("Masa perkuliahan diperbarui.", "ok"); route(); }
      catch (e) { galat(e); }
    });
    const ctl = bukaBesar("Masa perkuliahan", P.nama, h("div", null,
      h("p", { class: "muted small", style: { "margin-bottom": "12px" }, text: "Dipakai untuk menghitung minggu berjalan, log yang diharapkan, dan pola “menumpuk di akhir”. Bawaan: kalender akademik UGM (Gasal 18 Agustus – 4 Desember, Genap 8 Februari – 4 Juni)." }),
      h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Hari pertama perkuliahan" }), h("input", { class: "input", type: "date", value: v.mulai, on: { input: (e) => { v.mulai = e.target.value; } } })),
        h("div", { class: "field" }, h("label", { text: "Hari terakhir perkuliahan" }), h("input", { class: "input", type: "date", value: v.selesai, on: { input: (e) => { v.selesai = e.target.value; } } })))),
    [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => ctl.tutup(true) } }), btn]);
  }

  /* --------------------------------------------------------------- 4. tren antar-periode */
  function eksTren(D) {
    const T = D.tren || [];
    if (T.length < 2) return null;
    const g = kolom(T.map((t) => ({ k: t.nama, l: t.nama })),
      [{ k: "kuota", l: "Kuota asisten", c: W_EKS.aqua }, { k: "pendaftar", l: "Pendaftar", c: W_EKS.biru }, { k: "diterima", l: "Diterima", c: W_EKS.hijau }],
      (c, sk) => (T.find((t) => t.nama === c) || {})[sk] || 0, { grouped: true, label: "Tren per periode" });
    return h("section", { class: "eks-sec" }, sectionHead("Tren antar-periode"),
      kartuEks({ judul: "Kuota, pendaftar & asisten diterima", sub: "Semua periode di Sistem Asisten", isi: g,
        png: { nama: "Tren_asisten", legend: [{ l: "Kuota asisten", c: W_EKS.aqua }, { l: "Pendaftar", c: W_EKS.biru }, { l: "Diterima", c: W_EKS.hijau }] },
        csv: () => unduhCsv("Tren_asisten.csv", csvBaris(["Periode", "Kelas", "Kuota asisten", "Pendaftar", "Diterima", "Logbook"], T.map((t) => [t.nama, t.kelas, t.kuota, t.pendaftar, t.diterima, t.logbook]))) }));
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
