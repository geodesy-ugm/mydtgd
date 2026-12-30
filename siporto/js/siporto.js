/* ==========================================================================
   SIPORTO v2 — Sistem Portofolio Berbasis OBE · Departemen Teknik Geodesi FT UGM
   Portofolio mata kuliah (per kelas), portofolio mahasiswa, portofolio program studi, time series (prodi & MK)
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk) — login tunggal (SSO).
     Peran (dosen / admin SIPORTO / superadmin) dibaca dari database (rpc saya).
   * Data dari Supabase schema `siporto` (RLS tanpa akses tabel; semua lewat RPC yang memeriksa hak di database).
   * RUMUS dihitung DATABASE (private.sp_hitung) — sama persis dengan buatPorto.js lama:
       item = rerata(skor/maks×100) mahasiswa yang terisi; CPMK/CPL/PI = rerata item pembentuknya (tanpa bobot);
       PI mahasiswa = rerata (skor/maks×100) item PI tsb (tidak ada → 0); CPL mahasiswa = rerata gabungan nilai PI;
       prodi = rerata nilai kelas; evaluasi < 60 Kurang, < 70 Cukup, < 80 Baik, ≥ 80 Sangat Baik; standar 70.
   * Kurikulum: S1-2021 (CPL a–k), S1-2026 (CPL a–j), S2-2021, S3-2021. Rekap/time series/portofolio mahasiswa
     memakai "lensa" kurikulum; nilai dari kurikulum lain dikonversi lewat padanan PI (Kelola → Kurikulum).
   * Grafik SVG tanpa pustaka; DOCX (docx), PDF (jsPDF) & BoK (d3-hierarchy) dari js/vendor — dimuat saat dibutuhkan.
     PDF portofolio mahasiswa digambar js/pdf-mahasiswa.js (format assets/template/template_portofolio_mahasiswa.docx);
     banyak mahasiswa sekaligus dikemas dalam ZIP (pizzip).
   * DOM dibangun dengan textContent (tanpa innerHTML dari data) — aman dari XSS.
   ========================================================================== */
(function () {
  "use strict";


  /* ------------------------------------------------------------------ util (sama dengan Sistem Asisten v2) */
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

  function tglIndo(v, pendek = false) {
    if (!v) return "—";
    const d = new Date(String(v).length === 10 ? v + "T00:00:00" : v);
    if (Number.isNaN(d.getTime())) return "—";
    return d.toLocaleDateString("id-ID", { day: "numeric", month: pendek ? "short" : "long", year: "numeric" });
  }
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();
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


  /* ================================================================ GRAFIK NILAI 0–100 (garis standar) & RADAR */
  const WARNA = ["#2f74e6", "#f2b705", "#15803d", "#c2410c", "#7c3aed", "#0891b2", "#be185d", "#475569", "#65a30d", "#b91c1c"];
  /** Bulatkan 2 desimal persis seperti database (numeric): galat biner dibuang dulu, mis. 91,41499999999999 → 91,415 → 91,42. */
  const n2 = (v) => (v === null || v === undefined || v === "" ? null : Math.round(Number((Number(v) * 100).toFixed(6))) / 100);
  const fmt2 = (v) => (v === null || v === undefined || v === "" || Number.isNaN(Number(v)) ? "—" : n2(v).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 }));
  function evaluasi(v) {
    if (v === null || v === undefined) return "—";
    return v < 60 ? "Kurang" : v < 70 ? "Cukup" : v < 80 ? "Baik" : "Sangat Baik";
  }
  const stdr = () => Number((me && me.standar) || 70);
  const curiga = (v) => v !== null && v !== undefined && (Number(v) > 100 || Number(v) < 0);
  const heat = (v) => curiga(v)
    ? h("span", { class: "heat curiga", title: "Nilai di luar 0–100 — perlu diperiksa/dihitung ulang", text: "⚠ " + fmt2(v) })
    : h("span", { class: "heat " + (v === null || v === undefined ? "na" : v < stdr() ? "no" : "ok"), text: fmt2(v) });
  const evBadge = (v) => h("span", { class: "badge " + (v === null || v === undefined ? "dim" : v < 60 ? "bad" : v < stdr() ? "warn" : "ok"), text: evaluasi(v) });

  /** Batang vertikal skala 0–100 + garis standar. kat=[{k,l,judul?}], seri=[{k,l,c}], nilai(katK, seriK) → angka|null. */
  function grafikNilai(kat, seri, nilai, { label = "Grafik capaian", tinggi = 260, tampilAngka = true } = {}) {
    const n = Math.max(1, kat.length), m = Math.max(1, seri.length);
    const lebarKat = Math.max(m * 18 + 14, kat.length > 24 ? 30 : 46);
    const W = Math.max(640, n * lebarKat + 50), H = tinggi, L = 36, B = 30, T = 18;
    let puncak = 100;
    kat.forEach((c) => seri.forEach((sr) => { const v = nilai(c.k, sr.k); if (v > puncak) puncak = v; }));
    const mx = Math.ceil(puncak / 10) * 10;
    const y = (v) => H - B - ((H - B - T) * Math.max(0, v)) / mx;
    const el = s("svg", { class: "vbar interaktif", viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": label, "font-family": "Plus Jakarta Sans, Arial, sans-serif" });
    el.append(s("rect", { x: 0, y: 0, width: W, height: H, fill: "#ffffff" }));
    for (let g = 0; g <= mx; g += 20) {
      el.append(s("line", { x1: L, x2: W - 6, y1: y(g), y2: y(g), stroke: "#e5e9f0" }),
        s("text", { x: L - 6, y: y(g) + 4, "text-anchor": "end", "font-size": 11, fill: "#64748b" }, g));
    }
    const lebar = (W - L - 10) / n;
    kat.forEach((c, i) => {
      const x = L + 4 + i * lebar;
      const g = s("g", { class: "kol" });
      g.append(s("rect", { class: "hit", x, y: T - 6, width: lebar, height: H - B - T + 6, fill: "transparent" }));
      const bw = Math.min(28, (lebar - 8) / m);
      seri.forEach((sr, j) => {
        const v = nilai(c.k, sr.k);
        if (v === null || v === undefined) return;
        const bx = x + (lebar - bw * m) / 2 + j * bw;
        g.append(s("rect", { class: "bar", x: bx + 1, y: y(v), width: Math.max(2, bw - 2), height: H - B - y(v), rx: 3, fill: v < stdr() && m === 1 ? "#e85d5d" : sr.c }));
        if (tampilAngka && bw >= 16) g.append(s("text", { x: bx + bw / 2, y: y(v) - 4, "text-anchor": "middle", "font-size": 9.5, fill: "#334155", "font-weight": 700 }, Math.round(v * 10) / 10));
      });
      g.append(s("text", { x: x + lebar / 2, y: H - 10, "text-anchor": "middle", "font-size": kat.length > 30 ? 9.5 : 11, fill: "#475569", "font-weight": 600 }, c.l));
      pasangTip(g, () => isiTip(c.judul || c.l, seri.map((sr) => ({ l: sr.l, v: fmt2(nilai(c.k, sr.k)), c: sr.c })), `Standar ${fmt2(stdr())}`),
        () => { el.classList.add("fokus"); g.classList.add("on"); }, () => { el.classList.remove("fokus"); g.classList.remove("on"); });
      el.append(g);
    });
    el.append(s("line", { x1: L, x2: W - 6, y1: y(stdr()), y2: y(stdr()), stroke: "#f2b705", "stroke-width": 2, "stroke-dasharray": "6 5" }));
    el.append(s("text", { x: W - 8, y: y(stdr()) - 5, "text-anchor": "end", "font-size": 10.5, fill: "#b45309", "font-weight": 700 }, `Standar ${stdr()}`));
    return h("div", null, h("div", { class: "vbar-wrap" }, el),
      seri.length > 1 ? h("div", { class: "legend" }, seri.map((sr) => h("span", null, h("i", { style: { background: sr.c } }), sr.l))) : null);
  }

  /** Radar CPL: labels=[{k,l}], seri=[{l,c,nilai:{k:v}}]. */
  function radar(labels, seri, { label = "Radar CPL", ukuran = 420 } = {}) {
    const W = ukuran, C = W / 2, R = W / 2 - 52, n = Math.max(3, labels.length);
    const sudut = (i) => -Math.PI / 2 + (2 * Math.PI * i) / n;
    const titik = (i, v) => [C + Math.cos(sudut(i)) * R * Math.min(1.2, Math.max(0, v) / 100), C + Math.sin(sudut(i)) * R * Math.min(1.2, Math.max(0, v) / 100)];
    const el = s("svg", { class: "radar", viewBox: `0 0 ${W} ${W}`, role: "img", "aria-label": label, "font-family": "Plus Jakarta Sans, Arial, sans-serif" });
    el.append(s("rect", { x: 0, y: 0, width: W, height: W, fill: "#ffffff" }));
    [20, 40, 60, 80, 100].forEach((g) => {
      el.append(s("polygon", { points: labels.map((_, i) => titik(i, g).join(",")).join(" "), fill: "none", stroke: "#e5e9f0" }));
      el.append(s("text", { x: C + 3, y: C - (R * g) / 100 + 10, "font-size": 9, fill: "#94a3b8" }, g));
    });
    labels.forEach((lb, i) => {
      const [x, y] = titik(i, 100);
      el.append(s("line", { x1: C, y1: C, x2: x, y2: y, stroke: "#e5e9f0" }));
      const [tx, ty] = titik(i, 117);
      el.append(s("text", { x: tx, y: ty + 4, "text-anchor": "middle", "font-size": 12, "font-weight": 700, fill: "#334155" }, lb.l));
    });
    el.append(s("polygon", { points: labels.map((_, i) => titik(i, stdr()).join(",")).join(" "), fill: "none", stroke: "#f2b705", "stroke-width": 2, "stroke-dasharray": "6 5" }));
    seri.forEach((sr) => {
      const pts = labels.map((lb, i) => titik(i, Number(sr.nilai[lb.k] || 0)).join(",")).join(" ");
      const g = s("g", { class: "seri" });
      g.append(s("polygon", { points: pts, fill: sr.c, "fill-opacity": seri.length > 1 ? 0.08 : 0.18, stroke: sr.c, "stroke-width": 2 }));
      labels.forEach((lb, i) => {
        const v = sr.nilai[lb.k];
        if (v === null || v === undefined) return;
        const [x, y] = titik(i, Number(v));
        const c = s("circle", { cx: x, cy: y, r: 4, fill: sr.c });
        pasangTip(c, () => isiTip(`${lb.judul || lb.l}`, [{ l: sr.l, v: fmt2(v), c: sr.c }], `Standar ${stdr()}`));
        g.append(c);
      });
      el.append(g);
    });
    return h("div", { class: "radar-box" }, el,
      h("div", { class: "legend" }, seri.map((sr) => h("span", null, h("i", { style: { background: sr.c } }), sr.l)),
        h("span", null, h("i", { style: { background: "#f2b705" } }), `Standar ${stdr()}`)));
  }

  /** SVG → PNG (ArrayBuffer) untuk DOCX/PDF. */
  async function svgKePng(svgEl, lebar = 1200) {
    const vb = svgEl.viewBox.baseVal;
    const w = lebar, hgt = Math.round((lebar * vb.height) / vb.width);
    const salin = svgEl.cloneNode(true);
    salin.setAttribute("width", w); salin.setAttribute("height", hgt);
    salin.setAttribute("xmlns", "http://www.w3.org/2000/svg");
    const url = URL.createObjectURL(new Blob([new XMLSerializer().serializeToString(salin)], { type: "image/svg+xml;charset=utf-8" }));
    try {
      const img = await new Promise((ok, gagal) => { const i = new Image(); i.onload = () => ok(i); i.onerror = gagal; i.src = url; });
      const cv = document.createElement("canvas"); cv.width = w; cv.height = hgt;
      const ctx = cv.getContext("2d"); ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, w, hgt); ctx.drawImage(img, 0, 0, w, hgt);
      const dataUrl = cv.toDataURL("image/png");
      const bin = atob(dataUrl.split(",")[1]); const buf = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) buf[i] = bin.charCodeAt(i);
      return { buf: buf.buffer, w, h: hgt, dataUrl };
    } finally { URL.revokeObjectURL(url); }
  }
  function unduhSvg(svgEl, nama) {
    svgKePng(svgEl).then((p) => { const a = h("a", { href: p.dataUrl, download: nama + ".png" }); document.body.append(a); a.click(); a.remove(); });
  }
  const btnPng = (wrap, nama) => h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => { const sv = wrap.querySelector("svg"); if (sv) unduhSvg(sv, nama); } } }, svg(IKON.unduh, 14), "PNG");

  /* ================================================================ CSV */
  function uraiCsv(teks) {
    teks = String(teks || "").replace(/^﻿/, "");
    const baris1 = teks.split(/\r?\n/)[0] || "";
    const sep = (baris1.match(/;/g) || []).length > (baris1.match(/,/g) || []).length ? ";" : ",";
    const rows = []; let row = [], cell = "", kutip = false;
    for (let i = 0; i < teks.length; i++) {
      const c = teks[i];
      if (kutip) {
        if (c === '"') { if (teks[i + 1] === '"') { cell += '"'; i++; } else kutip = false; } else cell += c;
      } else if (c === '"') kutip = true;
      else if (c === sep) { row.push(cell); cell = ""; }
      else if (c === "\n" || c === "\r") { if (c === "\r" && teks[i + 1] === "\n") i++; row.push(cell); rows.push(row); row = []; cell = ""; }
      else cell += c;
    }
    if (cell !== "" || row.length) { row.push(cell); rows.push(row); }
    return { sep, rows: rows.filter((r) => r.some((x) => String(x).trim() !== "")) };
  }
  const bacaFile = (f) => new Promise((ok, gagal) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = gagal; r.readAsText(f); });
  function pilihFile(accept = ".csv,text/csv") {
    return new Promise((ok) => { const i = h("input", { type: "file", accept }); i.onchange = () => ok(i.files[0] || null); i.click(); });
  }
  const unduhTeks = (nama, isi, tipe = "text/csv;charset=utf-8") => {
    const a = h("a", { href: URL.createObjectURL(new Blob([isi], { type: tipe })), download: nama });
    document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  };
  const angkaCsv = (v) => { const t = String(v === null || v === undefined ? "" : v).trim().replace(",", "."); if (t === "") return null; const x = Number(t); return Number.isFinite(x) ? x : NaN; };
  /** "1:a1,a2; 2:b1" (juga "1:b4, 2:g3", "3:e3;k2", "4;g1") → [{nomor, pi:[...]}] */
  function uraiPemetaan(t) {
    const out = new Map(); let cur = null;
    (String(t || "").toLowerCase().match(/\d+|[a-z]\d+/g) || []).forEach((tok) => {
      if (/^\d+$/.test(tok)) { cur = Number(tok); if (!out.has(cur)) out.set(cur, []); }
      else if (cur !== null && !out.get(cur).includes(tok)) out.get(cur).push(tok);
    });
    return [...out].map(([nomor, pi]) => ({ nomor, pi }));
  }
  const uraiDaftar = (t) => String(t || "").split(/[;,]/).map((x) => x.trim()).filter(Boolean);
  function uraiPiMk(t) {
    return uraiDaftar(t).map((x) => { const m = x.toLowerCase().match(/^([a-z]\d+)\s*(?::\s*(\d))?$/); return m ? { pi: m[1], tingkat: m[2] ? Number(m[2]) : null } : { pi: x.toLowerCase(), tingkat: null }; });
  }
  /** "Bidang > Sub: 100; Bidang2 > Sub2: 50" → [{bidang, sub, bobot}] */
  function uraiBok(t) {
    return String(t || "").split(";").map((x) => x.trim()).filter(Boolean).map((x) => {
      const m = x.match(/^(.+?)\s*>\s*(.+?)\s*:\s*([\d.,]+)$/);
      return m ? { bidang: m[1].trim(), sub: m[2].trim(), bobot: Number(m[3].replace(",", ".")) } : { bidang: x, sub: "", bobot: null };
    });
  }
  const tulisPemetaan = (cpmk) => (cpmk || []).map((c) => `${c.nomor}:${(c.pi || []).join(",")}`).join("; ");
  const tulisPiMk = (pi) => (pi || []).map((p) => (p.tingkat ? `${p.pi}:${p.tingkat}` : p.pi)).join(", ");
  const tulisBok = (b) => (b || []).map((x) => `${x.bidang} > ${x.sub}: ${x.bobot}`).join("; ");

  /* ================================================================ SIPORTO — state & data */
  let DB = null, me = null, ref = null, mode = null;          // mode "dosen" = pratinjau tampilan dosen oleh admin
  const S = () => DB.schema("siporto");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const rpc = (fn, args) => q(S().rpc(fn, args || {}));
  const ganti = (el, ...k) => el.replaceChildren(...k.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
  let penjagaKeluar = null;

  const adm = () => !!(me && me.admin) && !mode;
  const IK = Object.assign({}, IKON, {
    buku: "M4 19.5A2.5 2.5 0 0 1 6.5 17H20|M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z",
    grafik: "M3 3v18h18|M7 16l4-6 4 3 5-7",
    orang: "M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2|M9 3a4 4 0 1 1 0 8 4 4 0 0 1 0-8z",
    kalk: "M4 2h16v20H4z|M8 6h8|M8 10h2|M14 10h2|M8 14h2|M14 14h2|M8 18h8",
    bintang: "M12 2l3 6.5 7 .8-5.2 4.8 1.5 7-6.3-3.6-6.3 3.6 1.5-7L2 9.3l7-.8z",
    centang: "M20 6L9 17l-5-5", silang: "M18 6L6 18|M6 6l12 12", ulang: "M1 4v6h6|M3.5 15a9 9 0 1 0 2.1-9.4L1 10",
    ai: "M12 3l1.8 4.2L18 9l-4.2 1.8L12 15l-1.8-4.2L6 9l4.2-1.8z|M19 14l.9 2.1L22 17l-2.1.9L19 20l-.9-2.1L16 17l2.1-.9z",
  });
  const kur = (id) => (ref && ref.kurikulum.find((k) => k.id === id)) || null;
  const kurJenjang = (j) => (ref ? ref.kurikulum.filter((k) => k.jenjang === j) : []);
  const labelSem = (s) => { const m = /^(\d{4})-([12])$/.exec(s || ""); return m ? `${m[2] === "1" ? "Gasal" : "Genap"} ${m[1]}/${Number(m[1]) + 1}` : s || "—"; };
  /** "Genap 2025/2026 (Jan–Jul 2026)" — memperjelas bahwa Genap berlangsung di tahun kalender berikutnya. */
  const BLN = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];
  const rentangSem = (x) => { if (!x || !x.mulai || !x.selesai) return ""; const a = new Date(x.mulai + "T00:00:00"), b = new Date(x.selesai + "T00:00:00");
    return a.getFullYear() === b.getFullYear() ? `${BLN[a.getMonth()]}–${BLN[b.getMonth()]} ${b.getFullYear()}` : `${BLN[a.getMonth()]} ${a.getFullYear()}–${BLN[b.getMonth()]} ${b.getFullYear()}`; };
  const labelSemBulan = (s) => { const m = /^(\d{4})-([12])$/.exec(s || ""); if (!m) return labelSem(s);
    const r = rentangSem(ref && (ref.semester || []).find((x) => x.kode === s)) || (m[2] === "1" ? "Agu–Des " + m[1] : "Jan–Jul " + (Number(m[1]) + 1));
    return `${labelSem(s)} (${r})`; };
  const semDibuka = (s) => adm() || ((me && me.semester_buka) || [me && me.semester_aktif]).includes(s);
  const semSebelum = (s) => (s.endsWith("-2") ? s.slice(0, 4) + "-1" : `${Number(s.slice(0, 4)) - 1}-2`);
  const semBerikut = (s) => (s.endsWith("-1") ? s.slice(0, 4) + "-2" : `${Number(s.slice(0, 4)) + 1}-1`);
  const JENJANG = ["S1", "S2", "S3"];
  const NAMA_PRODI = { S1: "Sarjana Teknik Geodesi", S2: "Magister Teknik Geomatika", S3: "Doktor Teknik Geomatika" };
  const SINGKAT_PRODI = { S1: "PSPSTGD", S2: "PMPSTGM", S3: "PDPSTGM" };
  const TIPE = ["TUGAS", "KUIS", "LAPORAN", "UTS", "UAS", "PROJECT"];
  const namaDosen = (arr) => (arr || []).map((d) => d.nama).filter(Boolean);
  const kodeDosen = (arr) => (arr || []).map((d) => d.kode || d.nama).filter(Boolean).join(", ");

  async function muatReferensi() { ref = await rpc("referensi"); return ref; }
  function hero(judul, teks, aksi, meta) {
    return h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("div", { class: "eyebrow", text: "SIPORTO · MyDTGD" }), h("h1", { text: judul }), h("p", { text: teks }),
      aksi && aksi.length ? h("div", { class: "actions" }, aksi) : null,
      meta && meta.length ? h("div", { class: "hero-meta" }, meta) : null);
  }
  function stat(label, nilai, sub, warna, onClick) {
    return h(onClick ? "button" : "div", { class: "stat", type: onClick ? "button" : null, style: { "--accent": warna || "var(--blue-500)" }, on: onClick ? { click: onClick } : null },
      h("span", { text: label }), h("b", { text: nilai }), sub ? h("small", { text: sub }) : null);
  }
  async function galat(e) { toast(pesanError(e), "bad"); }
  function swalFire(opsi) {
    const d = [...document.querySelectorAll("dialog[open]")].pop();
    return window.Swal.fire(Object.assign(d ? { target: d } : {}, opsi));
  }
  function swal(opsi) {
    if (window.Swal) return swalFire(Object.assign({ confirmButtonColor: "#1b5fd1", confirmButtonText: "Mengerti" }, opsi));
    return dialog({ title: opsi.title, body: opsi.text, isi: opsi.html || null, ok: opsi.confirmButtonText || "OK" });
  }
  const skrip = new Map();   // src → janji muat; yang gagal dibuang supaya bisa dicoba lagi tanpa memuat ulang halaman
  function muatSkrip(src) {
    if (!skrip.has(src)) skrip.set(src, new Promise((ok, gagal) => {
      const sc = h("script", { src }); sc.onload = ok;
      sc.onerror = () => { sc.remove(); skrip.delete(src); gagal(new Error(`Gagal memuat ${src} — periksa koneksi internet lalu coba lagi.`)); };
      document.head.append(sc);
    }));
    return skrip.get(src);
  }
  const fInput = (label, attrs, hint) => h("div", { class: "field" }, h("label", { text: label }), h("input", Object.assign({ class: "input" }, attrs)), hint ? h("div", { class: "hint", text: hint }) : null);

  /* ----------------------------------------------------------- navigasi & pengguna */
  function renderNav(aktif) {
    const it = [["#/", "Beranda", "beranda"], ["#/buat", "Buat Portofolio", "buat", null, "Buat portofolio mata kuliah (per kelas)"],
      ["#/porto", "Portofolio MK", "porto", null, "Portofolio mata kuliah per kelas"], ["#/prodi", "Prodi", "prodi", null, "Portofolio program studi (rekap CPL & PI)"],
      ["#/mahasiswa", "Mahasiswa", "mahasiswa", null, "Portofolio mahasiswa"], ["#/tren", "Time Series", "tren", null, "Time series prodi & mata kuliah"]];
    if (adm()) it.push(["#/kelola", "Kelola", "kelola", "Admin", "Katalog MK, penawaran, kurikulum (admin)"]);
    $("#mainNav").replaceChildren(...it.map(([u, t, k, pill, judul]) => h("a", { href: u, title: judul || null, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null },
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
    if (me.superadmin) chips.push(["Superadmin", "gold"]); else if (me.admin) chips.push(["Admin SIPORTO", "gold"]);
    if (me.dosen) chips.push(["Dosen" + (me.kode_dosen ? " · " + me.kode_dosen : ""), ""]);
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
  function terapkanMode() {
    const a = !!(me && me.admin);
    $("#btnLihatDosen").hidden = !(a && me.dosen) || mode === "dosen";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    if (mode) $("#modeBannerTeks").replaceChildren(h("span", null, h("strong", { text: "Mode pratinjau: tampilan dosen. " }),
      "Beranda hanya menampilkan mata kuliah yang Anda ampu dan menu Kelola disembunyikan. Hak akses akun Anda tidak berubah."));
  }
  function gantiMode(m) {
    mode = m && me.admin ? m : null;
    try { mode ? sessionStorage.setItem("sp.tampilan", mode) : sessionStorage.removeItem("sp.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? "Pratinjau tampilan dosen aktif." : "Kembali ke tampilan admin.");
    if (location.hash !== "#/") location.hash = "#/"; else route();
  }

  /* ================================================================ BERANDA */
  const stBeranda = { sem: null, jen: "S1", cari: "", belum: { page: 1, size: 10 }, sudah: { page: 1, size: 10 }, dBelum: { page: 1, size: 10 }, dSudah: { page: 1, size: 10 }, urutDosen: 0 };
  function donutProgres(rows, judul, sub) {
    const s1 = rows.filter((r) => r.sudah).length, b1 = rows.length - s1;
    const pct = rows.length ? Math.round((s1 / rows.length) * 100) + "%" : "—";
    return h("div", { class: "card donut-card" }, h("h3", { text: judul }), sub ? h("p", { class: "muted small", text: sub }) : null,
      donut([{ l: "Sudah", v: s1, c: "#15803d" }, { l: "Belum", v: b1, c: "#cbd5e1" }], pct, `${s1} dari ${rows.length} MK`));
  }
  function progresBlok(rows, judul, sub) {
    const total = donutProgres(rows, judul, sub); total.classList.add("utama");
    return h("div", { class: "progres-grid" }, total, JENJANG.map((j) => donutProgres(rows.filter((r) => r.jenjang === j), `Prodi ${j}`, NAMA_PRODI[j])));
  }
  function tabelMk(rows, st, { sudah, dosenKolom, onUlang }) {
    const box = h("div");
    const gambar = () => {
      const pot = potong(rows, st);
      const tb = h("tbody", null, pot.length ? pot.map((r, i) => h("tr", null,
        h("td", { class: "num", text: (st.page - 1) * st.size + i + 1 }),
        h("td", { class: "mono nowrap", text: r.kode }),
        h("td", null, h("b", { text: r.nama }), h("div", { class: "muted small", text: `${r.jenjang} · ${r.kurikulum_id}${r.sks ? " · " + r.sks + " SKS" : ""}` })),
        dosenKolom ? h("td", { class: "small" }, namaDosen(r.dosen).length ? namaDosen(r.dosen).map((n) => h("div", { text: n })) : h("span", { class: "muted", text: "Belum ada pengampu" })) : null,
        h("td", null, sudah
          ? h("div", { class: "chips" }, r.kelas.map((k) => h("a", { class: "chip" + (k.kelas === "IUP" ? "" : " active"), href: `#/porto/${k.id}`, text: `Kelas ${k.kelas}` })))
          : h("div", { class: "chips" }, r.kelas.map((k) => h("a", { class: "chip", href: `#/porto/${k.id}`, title: "Kelas IUP tidak dihitung sebagai selesai", text: `Kelas ${k.kelas}` })),
            semDibuka(stBeranda.sem) && (adm() || r.saya || !(r.dosen || []).length) ? h("a", { class: "btn btn-sm btn-gold", href: `#/buat?sem=${stBeranda.sem}&pen=${r.penawaran_id}` }, svg(IK.tambah, 14), "Buat") : null)))) :
        h("tr", null, h("td", { colspan: dosenKolom ? 5 : 4, class: "muted center", text: sudah ? "Belum ada portofolio yang selesai." : "Semua mata kuliah sudah dibuat portofolionya." })));
      const th = ["No", "Kode", "Mata kuliah", dosenKolom ? "Dosen pengampu" : null, sudah ? "Kelas selesai" : "Aksi"].filter(Boolean);
      ganti(box, h("div", { class: "card table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, th.map((t) => t === "Dosen pengampu" && onUlang
          ? h("th", { class: "click", title: "Urutkan berdasarkan dosen", on: { click: onUlang } }, t + (stBeranda.urutDosen ? (stBeranda.urutDosen > 0 ? " ▲" : " ▼") : " ↕"))
          : h("th", { class: t === "No" ? "num" : null, text: t })))), tb)),
        pager(rows.length, st, gambar));
    };
    gambar();
    return box;
  }
  async function beranda() {
    renderNav("beranda");
    memuat();
    stBeranda.sem = stBeranda.sem || me.semester_aktif;
    const semua = adm();
    const r = await rpc("beranda", { p_semester: stBeranda.sem, p_sebagai_dosen: !!mode });
    const rows = r.rows || [];
    const saya = rows.filter((x) => x.saya);
    const nama = (me.nama || "").trim().split(/\s+/)[0];
    const aksi = [h("a", { class: "btn btn-gold", href: "#/buat" }, svg(IK.tambah, 16), "Buat portofolio"),
      h("a", { class: "btn btn-outline", href: "#/porto" }, "Portofolio kelas"), h("a", { class: "btn btn-outline", href: "#/prodi" }, "Portofolio prodi")];
    const head = hero(`Selamat datang, ${nama}`, "Portofolio mata kuliah berbasis OBE: rencana asesmen, capaian CPMK, CPL, dan PI per kelas, rekap program studi, portofolio mahasiswa, dan time series.",
      aksi, [h("span", { class: "badge gold", text: `Semester aktif: ${labelSem(me.semester_aktif)}` })]);
    const filter = h("div", { class: "filters card" },
      fSel("Semester", ref.semester.map((s) => [s.kode, labelSemBulan(s.kode) + (s.kode === me.semester_aktif ? " · aktif" : "")]), stBeranda.sem, (v) => { stBeranda.sem = v; beranda(); }),
      h("div", { class: "field" }, h("label", { text: "Jenjang" }), h("div", { class: "seg" }, JENJANG.map((j) =>
        h("button", { type: "button", class: stBeranda.jen === j ? "active" : null, text: j, on: { click: () => { stBeranda.jen = j; Object.values(stBeranda).forEach((x) => { if (x && x.page) x.page = 1; }); beranda(); } } })))),
      h("div", { class: "field grow" }, h("label", { text: "Cari mata kuliah" }),
        h("input", { class: "input", type: "search", placeholder: "Nama atau kode MK…", value: stBeranda.cari,
          on: { input: debounce((e) => { stBeranda.cari = e.target.value; [stBeranda.belum, stBeranda.sudah, stBeranda.dBelum, stBeranda.dSudah].forEach((x) => { x.page = 1; }); isiTabel(); }, 250) } })));
    const wadahSaya = h("div"), wadahDept = h("div");
    function saring(arr, sudah) {
      const c = stBeranda.cari.trim().toLowerCase();
      let x = arr.filter((r) => r.jenjang === stBeranda.jen && !!r.sudah === sudah && (!c || r.nama.toLowerCase().includes(c) || r.kode.toLowerCase().includes(c)));
      if (stBeranda.urutDosen) x = [...x].sort((a, b) => stBeranda.urutDosen * kodeDosen(a.dosen).localeCompare(kodeDosen(b.dosen)));
      return x;
    }
    function isiTabel() {
      ganti(wadahSaya, sectionHead(`Mata kuliah yang Anda ampu · ${stBeranda.jen} · ${labelSem(stBeranda.sem)}`),
        saya.length ? [h("h3", { class: "sub-judul bad-text", text: "Belum dibuat portofolionya" }), tabelMk(saring(saya, false), stBeranda.belum, { sudah: false, dosenKolom: true }),
          h("h3", { class: "sub-judul ok-text", text: "Sudah dibuat portofolionya" }), tabelMk(saring(saya, true), stBeranda.sudah, { sudah: true, dosenKolom: true })]
          : h("div", { class: "notice info", text: "Belum ada mata kuliah yang tercatat Anda ampu pada semester ini. Buka Buat Portofolio → \"MK tidak ada di daftar?\" untuk mengambil mata kuliah, atau hubungi admin SIPORTO." }));
      if (semua) {
        const ul = () => { stBeranda.urutDosen = stBeranda.urutDosen === 1 ? -1 : stBeranda.urutDosen === -1 ? 0 : 1; isiTabel(); };
        ganti(wadahDept, sectionHead(`Seluruh mata kuliah departemen · ${stBeranda.jen} · ${labelSem(stBeranda.sem)}`),
          h("h3", { class: "sub-judul bad-text", text: "Belum dibuat portofolionya" }), tabelMk(saring(rows, false), stBeranda.dBelum, { sudah: false, dosenKolom: true, onUlang: ul }),
          h("h3", { class: "sub-judul ok-text", text: "Sudah dibuat portofolionya" }), tabelMk(saring(rows, true), stBeranda.dSudah, { sudah: true, dosenKolom: true, onUlang: ul }));
      }
    }
    isiTabel();
    tampil(head, filter,
      sectionHead("Progres portofolio Anda"), progresBlok(saya, "Total progres Anda", `Mata kuliah yang Anda ampu · ${labelSem(stBeranda.sem)}`),
      semua ? [h("div", { class: "notice info mode-admin" }, h("span", null, h("strong", { text: "Mode administrator. " }), "Anda melihat progres seluruh departemen (S1, S2, S3).")),
        sectionHead("Progres departemen"), progresBlok(rows, "Progres departemen", `Seluruh MK yang ditawarkan · ${labelSem(stBeranda.sem)}`)] : null,
      wadahSaya, wadahDept,
      h("p", { class: "muted small", style: { "margin-top": "12px" }, text: "Mata kuliah dihitung sudah bila ada portofolio kelas reguler (bukan IUP). Bila satu MK diampu lebih dari satu dosen, portofolio yang dibuat salah satu dosen membuat MK tercatat sudah untuk semua pengampunya." }));
  }

  /* ================================================================ HASIL (tabel + grafik CPMK/CPL/PI) */
  function grafikCapaian(jenis, hasil, kurId) {
    const k = kur(kurId);
    const peta = new Map((hasil[jenis] || []).map((x) => [String(x.kode), n2(x.nilai)]));
    let kat;
    if (jenis === "cpmk") kat = (hasil.cpmk || []).map((x) => ({ k: String(x.kode), l: `CPMK ${x.kode}` }));
    else if (jenis === "cpl") kat = (k ? k.cpl : []).filter((c) => peta.has(c.kode)).map((c) => ({ k: c.kode, l: "CPL " + c.kode, judul: `CPL ${c.kode}${c.deskripsi ? " — " + c.deskripsi.slice(0, 90) : ""}` }));
    else kat = (k ? k.pi : []).filter((p) => peta.has(p.kode)).map((p) => ({ k: p.kode, l: "PI " + p.kode, judul: `PI ${p.kode}${p.deskripsi ? " — " + p.deskripsi.slice(0, 90) : ""}` }));
    if (!kat.length) kat = [...peta.keys()].map((x) => ({ k: x, l: x }));
    return grafikNilai(kat, [{ k: "v", l: "Capaian", c: jenis === "cpmk" ? "#2f74e6" : jenis === "cpl" ? "#0891b2" : "#be185d" }], (kk) => (peta.has(kk) ? peta.get(kk) : null),
      { label: `Grafik capaian ${jenis.toUpperCase()}`, tampilAngka: jenis !== "pi" });
  }
  function tabelCapaian(jenis, hasil) {
    const rows = hasil[jenis] || [];
    const th = jenis === "cpmk" ? ["CPMK", "Bobot", "Standar", "Capaian", "Evaluasi"] : [jenis.toUpperCase(), "Capaian", "Evaluasi"];
    return h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
      h("thead", null, h("tr", null, th.map((t, i) => h("th", { class: i ? "num" : null, text: t })))),
      h("tbody", null, rows.length ? rows.map((r) => h("tr", null,
        h("td", { text: (jenis === "cpmk" ? "CPMK " : jenis === "cpl" ? "CPL " : "") + r.kode }),
        jenis === "cpmk" ? [h("td", { class: "num", text: fmt2(r.bobot) + "%" }), h("td", { class: "num", text: stdr() })] : null,
        h("td", { class: "num" }, heat(n2(r.nilai))), h("td", { class: "num" }, evBadge(n2(r.nilai))))) :
        h("tr", null, h("td", { colspan: th.length, class: "muted center", text: "Tidak ada data" })))));
  }
  function blokHasil(hasil, kurId, judulPrefix = "") {
    const out = [];
    [["cpmk", "Performa CPMK"], ["cpl", "Capaian CPL"], ["pi", "Capaian PI"]].forEach(([j, t]) => {
      if (j === "cpmk" && !(hasil.cpmk || []).length) return;
      const g = grafikCapaian(j, hasil, kurId);
      out.push(h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: judulPrefix + t }), btnPng(g, `${t.replace(/\s/g, "_")}`)),
        h("div", { class: "hasil-grid" }, tabelCapaian(j, hasil), g)));
    });
    return out;
  }

  /* ================================================================ BUAT PORTOFOLIO */
  const DRAF = "siporto.draf.v2";
  let F = null;
  function formBaru(p) {
    return { penawaran_id: p ? p.penawaran_id : null, kelas: "A", jumlah_cpmk: p && p.jumlah_cpmk ? p.jumlah_cpmk : null,
      cpl: p ? [...(p.cpl || [])] : [], bobot: { TUGAS: "", KUIS: "", LAPORAN: "", UTS: "", UAS: "", PROJECT: "" },
      asesmen: [], mahasiswa: [], file: null, jumlah_mhs: "", hasil: null, evaluasi: "", rencana: "", ganti: false,
      nama_beda: [], nim_curiga: [],     // perlu diperiksa: NIM tercatat atas nama lain · NIM belum dikenal tetapi mirip (lihat tanyaNim)
      nama_ganti: [], nim_tetap: [] };   // sudah dipastikan dosen: nama tercatat diperbarui · NIM di file dipertahankan
  }
  const simpanDraf = debounce(() => { if (F) { const { hasil, ...x } = F; simpanLokal(DRAF, Object.assign({}, x, { sem: stBuat.sem, waktu: Date.now() })); } }, 400);
  const stBuat = { sem: null, daftar: [], pen: null };
  const piMkSet = (p) => new Set([...(p.cpmk || []).flatMap((c) => c.pi || []), ...(p.pi || []).map((x) => x.pi)]);

  async function halamanBuat(param) {
    renderNav("buat");
    memuat("Memuat daftar mata kuliah…");
    stBuat.sem = param.get("sem") || stBuat.sem || me.semester_aktif;
    if (!semDibuka(stBuat.sem)) stBuat.sem = me.semester_aktif;
    stBuat.daftar = await rpc("mk_pilihan", { p_semester: stBuat.sem });
    const penParam = param.get("pen");
    const dari = param.get("dari");
    let pen = stBuat.daftar.find((x) => x.penawaran_id === penParam) || null;
    const draf = bacaLokal(DRAF);
    if (dari) {
      const d = await rpc("porto_detail", { p_id: dari });
      pen = stBuat.daftar.find((x) => x.penawaran_id === d.penawaran_id) || null;
      if (!pen) { stBuat.sem = d.semester; stBuat.daftar = await rpc("mk_pilihan", { p_semester: d.semester }); pen = stBuat.daftar.find((x) => x.penawaran_id === d.penawaran_id) || null; }
      if (!pen) return halamanError("Tidak dapat mengganti", "Anda tidak dapat mengubah portofolio ini (bukan pengampu/semester sudah lewat).", h("a", { class: "btn btn-primary", href: `#/porto/${dari}`, text: "Kembali" }));
      F = formBaru(pen);
      Object.assign(F, { kelas: d.kelas, jumlah_cpmk: d.jumlah_cpmk || F.jumlah_cpmk, cpl: d.cpl && d.cpl.length ? d.cpl : F.cpl, ganti: true,
        bobot: Object.assign(F.bobot, d.bobot_kategori || {}), evaluasi: d.evaluasi || "", rencana: d.rencana || "",
        asesmen: (d.asesmen || []).map((a) => ({ cpmk: a.cpmk, tipe: a.tipe, deskripsi: a.deskripsi, bobot: a.bobot, maks: a.maks, cpl: a.cpl, pi: a.pi })),
        mahasiswa: (d.mahasiswa || []).filter((m) => m.skor).map((m) => ({ nim: m.nim, nama: m.nama, skor: m.skor })) });
    } else if (pen && (!F || F.penawaran_id !== pen.penawaran_id)) {
      F = draf && draf.penawaran_id === pen.penawaran_id ? Object.assign(formBaru(pen), draf) : formBaru(pen);
      if (param.get("kelas")) F.kelas = param.get("kelas");
    } else if (!pen && !F && draf && draf.penawaran_id) {
      if (draf.sem && draf.sem !== stBuat.sem) { stBuat.sem = draf.sem; stBuat.daftar = await rpc("mk_pilihan", { p_semester: stBuat.sem }); }
      pen = stBuat.daftar.find((x) => x.penawaran_id === draf.penawaran_id) || null;
      if (pen) { F = Object.assign(formBaru(pen), draf); toast("Draf terakhir dipulihkan dari browser ini."); }
    } else if (F && F.penawaran_id) {
      pen = stBuat.daftar.find((x) => x.penawaran_id === F.penawaran_id) || null;
    }
    if (!pen) F = null;
    stBuat.pen = pen;
    gambarBuat();
  }

  function semesterPilihanBuat() {
    const akt = me.semester_aktif;
    if (adm()) return ref.semester.map((s) => [s.kode, labelSemBulan(s.kode) + (s.kode === akt ? " · aktif" : "")]);
    return (me.semester_buka || [akt]).map((s) => [s, labelSemBulan(s) + (s === akt ? " · aktif" : "")]);
  }

  function gambarBuat() {
    const pen = stBuat.pen;
    const pilihMk = h("select", { class: "input", on: { change: (e) => { const p = stBuat.daftar.find((x) => x.penawaran_id === e.target.value) || null; stBuat.pen = p;
      const draf = bacaLokal(DRAF); F = p ? (draf && draf.penawaran_id === p.penawaran_id ? Object.assign(formBaru(p), draf) : formBaru(p)) : null; gambarBuat(); } } },
      h("option", { value: "", text: stBuat.daftar.length ? "— pilih mata kuliah —" : "Belum ada MK yang bisa Anda isi pada semester ini" }),
      JENJANG.map((j) => { const xs = stBuat.daftar.filter((x) => x.jenjang === j); return xs.length ? h("optgroup", { label: `${j} · ${NAMA_PRODI[j]}` },
        xs.map((x) => h("option", { value: x.penawaran_id, selected: pen && pen.penawaran_id === x.penawaran_id, text: `${x.kode} — ${x.nama}${x.kelas_ada.length ? " (" + x.kelas_ada.map((k) => k.kelas).join(", ") + " ada)" : ""}` }))) : null; }));
    const kepala = h("div", { class: "card" },
      h("div", { class: "form-grid" },
        fSel("Semester", semesterPilihanBuat(), stBuat.sem, (v) => { location.hash = `#/buat?sem=${v}`; }),
        h("div", { class: "field span-2" }, h("label", { text: "Mata kuliah" }), pilihMk,
          h("div", { class: "hint" }, "MK tidak ada di daftar? ", h("button", { class: "linkbtn", type: "button", text: "Ambil dari katalog", on: { click: () => ambilMk() } }))),
        F ? h("div", { class: "field" }, h("label", { text: "Kelas" }),
          h("div", { class: "inline-form" },
            h("select", { class: "input", on: { change: (e) => { F.kelas = e.target.value; simpanDraf(); } } },
              ["A", "B", "C", "D", "IUP"].map((k) => h("option", { value: k, selected: F.kelas === k, text: k === "IUP" ? "IUP" : "Kelas " + k }))),
            h("button", { class: "btn btn-outline", type: "button", on: { click: (e) => sibuk(e.currentTarget, cekKelas, "…") } }, "Cek"))) : null),
      pen ? infoPemetaan(pen) : null);
    if (!pen || !F) {
      tampil(pageHead("Portofolio mata kuliah", "Buat portofolio", "Pilih semester dan mata kuliah yang Anda ampu."), kepala, tautanReferensi());
      return;
    }
    const wadahAs = h("div"), wadahRing = h("div"), wadahNilai = h("div"), wadahHasil = h("div"), wadahAi = h("div");
    const k = kur(pen.kurikulum_id);
    // ---------- CPMK & CPL
    const cplChips = h("div", { class: "chips" }, k.cpl.map((c) => h("button", { type: "button", class: "chip" + (F.cpl.includes(c.kode) ? " active" : ""), title: c.deskripsi || "",
      text: c.kode, on: { click: (e) => { F.cpl = F.cpl.includes(c.kode) ? F.cpl.filter((x) => x !== c.kode) : [...F.cpl, c.kode].sort(); e.currentTarget.classList.toggle("active"); gambarAsesmen(); simpanDraf(); } } })));
    const kartuCpl = h("div", { class: "card" }, h("h2", { text: "CPMK & CPL mata kuliah" }),
      h("div", { class: "form-grid" },
        fInput("Jumlah CPMK", { type: "number", min: 1, max: 30, value: F.jumlah_cpmk || "", on: { input: (e) => { F.jumlah_cpmk = Number(e.target.value) || null; gambarAsesmen(); simpanDraf(); } } }),
        h("div", { class: "field span-3" }, h("label", { text: `CPL mata kuliah (${k.nama})` }), cplChips,
          h("div", { class: "hint", text: "Terisi otomatis dari katalog MK. Klik untuk menambah/mengurangi." }))));
    // ---------- bobot kategori
    const totKat = () => TIPE.reduce((x, t) => x + (Number(F.bobot[t]) || 0), 0);
    const infoKat = h("small", { class: "fw" });
    const tulisInfoKat = () => { const t = Math.round(totKat() * 100) / 100; infoKat.className = t === 100 ? "ok-text" : "bad-text"; infoKat.textContent = `Total bobot kategori: ${t}%${t === 100 ? " ✓" : " (harus 100% bila dipakai)"}`; };
    tulisInfoKat();
    const kartuKat = h("details", { class: "card det", open: true }, h("summary", null, h("b", { text: "Pengaturan total bobot kategori (%)" }), h("span", { class: "muted small", text: " — bobot tiap baris dihitung otomatis: maks ÷ Σ maks tipe × bobot kategori" })),
      h("div", { class: "kat-grid" }, TIPE.map((t) => h("label", { class: "kat" }, h("span", { text: t }),
        h("input", { class: "input", type: "number", min: 0, max: 100, step: "any", value: F.bobot[t] || "", on: { input: (e) => { F.bobot[t] = e.target.value; tulisInfoKat(); hitungBobot(); simpanDraf(); } } })))),
      infoKat);
    function hitungBobot() {
      const tot = {}; F.asesmen.forEach((a) => { tot[a.tipe] = (tot[a.tipe] || 0) + (Number(a.maks) || 0); });
      F.asesmen.forEach((a) => { const kw = Number(F.bobot[a.tipe]) || 0; if (kw > 0 && tot[a.tipe] > 0) a.bobot = Math.round(((Number(a.maks) || 0) / tot[a.tipe]) * kw * 100) / 100; });
      wadahAs.querySelectorAll("input[data-bobot]").forEach((inp) => { inp.value = F.asesmen[Number(inp.dataset.bobot)].bobot ?? ""; });
      tulisTotal(); gambarRingkas();
    }
    const infoTotal = h("div", { class: "total-bobot" });
    const tulisTotal = () => { const t = Math.round(F.asesmen.reduce((x, a) => x + (Number(a.bobot) || 0), 0) * 100) / 100; infoTotal.className = "total-bobot " + (Math.abs(t - 100) < 0.01 ? "ok-text" : "bad-text"); infoTotal.textContent = Math.abs(t - 100) < 0.01 ? "✓ Total bobot rencana asesmen 100%" : `Total bobot: ${t}% (harus 100%)`; };
    // ---------- tabel asesmen
    const piMk = piMkSet(pen);
    function opsiCpmk(a) {
      const n = Number(F.jumlah_cpmk) || 0;
      let boleh = null;
      if (a.pi && (pen.cpmk || []).length) { const xs = pen.cpmk.filter((c) => (c.pi || []).includes(a.pi)).map((c) => c.nomor); if (xs.length) boleh = xs; }
      const out = []; for (let i = 1; i <= n; i++) if (!boleh || boleh.includes(i)) out.push(i);
      return out;
    }
    function barisAs(a, i) {
      const selCpmk = h("select", { class: "input", "aria-label": "CPMK", on: { change: (e) => { a.cpmk = Number(e.target.value); gambarRingkas(); simpanDraf(); } } });
      const isiCpmk = () => { const xs = opsiCpmk(a); if (!xs.includes(Number(a.cpmk))) a.cpmk = xs[0] || null; ganti(selCpmk, xs.map((n) => h("option", { value: n, selected: Number(a.cpmk) === n, text: "CPMK " + n }))); };
      const selPi = h("select", { class: "input", "aria-label": "PI", on: { change: (e) => { a.pi = e.target.value; isiCpmk(); gambarRingkas(); simpanDraf(); } } });
      const isiPi = () => { const xs = k.pi.filter((p) => p.cpl === a.cpl); if (!xs.some((p) => p.kode === a.pi)) a.pi = "";
        ganti(selPi, h("option", { value: "", text: "—" }), xs.map((p) => h("option", { value: p.kode, selected: a.pi === p.kode, title: p.deskripsi || "", text: p.kode + (piMk.has(p.kode) ? " ★" : "") }))); };
      const selCpl = h("select", { class: "input", "aria-label": "CPL", on: { change: (e) => { a.cpl = e.target.value; isiPi(); isiCpmk(); gambarRingkas(); simpanDraf(); } } },
        h("option", { value: "", text: "—" }), F.cpl.map((c) => h("option", { value: c, selected: a.cpl === c, text: c })));
      if (a.cpl && !F.cpl.includes(a.cpl)) a.cpl = "";
      isiPi(); isiCpmk();
      return h("tr", null,
        h("td", { class: "num muted", text: i + 1 }), h("td", null, selCpmk),
        h("td", null, h("select", { class: "input", "aria-label": "Tipe", on: { change: (e) => { a.tipe = e.target.value; hitungBobot(); simpanDraf(); } } }, TIPE.map((t) => h("option", { value: t, selected: a.tipe === t, text: t })))),
        h("td", null, h("input", { class: "input", maxlength: 40, value: a.deskripsi || "", placeholder: "Tugas_1", "aria-label": "Deskripsi", on: { input: (e) => { a.deskripsi = e.target.value; simpanDraf(); } } })),
        h("td", null, h("input", { class: "input num", type: "number", step: "any", min: 0, max: 100, value: a.bobot ?? "", dataset: { bobot: String(i) }, "aria-label": "Bobot", on: { input: (e) => { a.bobot = e.target.value === "" ? null : Number(e.target.value); tulisTotal(); simpanDraf(); } } })),
        h("td", null, h("input", { class: "input num", type: "number", step: "any", min: 1, value: a.maks ?? 100, "aria-label": "Nilai maksimal", on: { input: (e) => { a.maks = Number(e.target.value) || null; hitungBobot(); simpanDraf(); } } })),
        h("td", null, selCpl), h("td", null, selPi),
        h("td", null, h("button", { class: "ibtn danger", type: "button", title: "Hapus baris", "aria-label": "Hapus baris", on: { click: () => { F.asesmen.splice(i, 1); hitungBobot(); gambarAsesmen(); simpanDraf(); } } }, svg(IK.hapus, 15))));
    }
    function gambarAsesmen() {
      ganti(wadahAs, h("div", { class: "table-wrap" }, h("table", { class: "data as-table" },
        h("thead", null, h("tr", null, ["#", "CPMK", "Tipe", "Deskripsi (unik)", "Bobot %", "Maks", "CPL", "PI", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, F.asesmen.length ? F.asesmen.map(barisAs) : h("tr", null, h("td", { colspan: 9, class: "muted center", text: "Belum ada baris. Isi jumlah CPMK lalu tambah baris atau gunakan Batch." }))))),
        infoTotal);
      tulisTotal(); gambarRingkas();
    }
    function tambahBaris(tipe = "TUGAS", deskripsi = "") {
      if (!F.jumlah_cpmk) { toast("Isi jumlah CPMK terlebih dahulu.", "bad"); return false; }
      F.asesmen.push({ cpmk: 1, tipe, deskripsi, bobot: null, maks: 100, cpl: F.cpl.length === 1 ? F.cpl[0] : "", pi: "" });
      return true;
    }
    async function batch() {
      if (!F.jumlah_cpmk) return toast("Isi jumlah CPMK terlebih dahulu.", "bad");
      const ins = {}; const isi = h("div", { class: "kat-grid" }, TIPE.map((t) => h("label", { class: "kat" }, h("span", { text: t }), ins[t] = h("input", { class: "input", type: "number", min: 0, max: 50, placeholder: "0" }))));
      if (!(await dialog({ title: "Tambah baris sekaligus", body: "Jumlah baris per tipe asesmen. Deskripsi otomatis (Tugas_1, Kuis_1, UTS_1, …) — ubah bila perlu.", ok: "Tambahkan", isi }))) return;
      let n = 0;
      TIPE.forEach((t) => { const pre = t === "UTS" || t === "UAS" ? t : t[0] + t.slice(1).toLowerCase(); const sudah = F.asesmen.filter((a) => a.tipe === t).length;
        for (let i = 1; i <= (Number(ins[t].value) || 0); i++) if (tambahBaris(t, `${pre}_${sudah + i}`)) n++; });
      hitungBobot(); gambarAsesmen(); simpanDraf(); if (n) toast(`${n} baris ditambahkan.`, "ok");
    }
    function gambarRingkas() {
      const nCpmk = Number(F.jumlah_cpmk) || 0, cpmk = {}, cpl = {}, pi = {};
      for (let i = 1; i <= nCpmk; i++) cpmk[i] = 0;
      F.cpl.forEach((c) => { cpl[c] = 0; k.pi.filter((p) => p.cpl === c && piMk.has(p.kode)).forEach((p) => { pi[p.kode] = 0; }); });
      F.asesmen.forEach((a) => { if (a.cpmk) cpmk[a.cpmk] = (cpmk[a.cpmk] || 0) + 1; if (a.cpl) cpl[a.cpl] = (cpl[a.cpl] || 0) + 1; if (a.pi) pi[a.pi] = (pi[a.pi] || 0) + 1; });
      const daftar = (o, pre) => { const ks = Object.keys(o).sort((x, y) => x.localeCompare(y, undefined, { numeric: true })); return ks.length
        ? h("ul", { class: "ringkas" }, ks.map((x) => h("li", null, `${pre} ${x}: `, h("b", { class: o[x] ? "ok-text" : "bad-text", text: `${o[x]} komponen` })))) : h("p", { class: "muted small", text: "Belum ada data" }); };
      ganti(wadahRing, h("div", { class: "grid-3 ringkas-grid" }, h("div", null, h("h4", { text: "Komponen per CPMK" }), daftar(cpmk, "CPMK")),
        h("div", null, h("h4", { text: "Komponen per CPL" }), daftar(cpl, "CPL")), h("div", null, h("h4", { text: "Komponen per PI (★ = PI RPKPS)" }), daftar(pi, "PI"))));
    }
    const kartuAs = h("div", { class: "card" },
      h("div", { class: "card-head" }, h("div", null, h("h2", { text: "Rencana asesmen" }), h("p", { class: "muted small", text: "Deskripsi harus unik (dipakai sebagai judul kolom form nilai). ★ = PI yang dipetakan RPKPS mata kuliah ini." })),
        h("div", { class: "actions" },
          h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: batch } }, svg(IK.tambah, 14), "Batch"),
          h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => { if (tambahBaris()) { hitungBobot(); gambarAsesmen(); simpanDraf(); } } } }, svg(IK.tambah, 14), "Baris"),
          h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: simpanTemplate } }, svg(IK.unduh, 14), "Simpan template"),
          h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: muatTemplate } }, svg(IK.unggah, 14), "Muat template"))),
      kartuKat, wadahAs, h("details", { class: "det", open: true }, h("summary", null, h("b", { text: "Rangkuman komponen rencana asesmen" })), wadahRing));
    // ---------- nilai mahasiswa
    function gambarNilai() {
      const n = F.mahasiswa.length, a = F.nama_beda.length, b = F.nim_curiga.length;
      ganti(wadahNilai,
        h("div", { class: "form-grid" },
          fInput("Jumlah mahasiswa (untuk form kosong)", { type: "number", min: 1, max: 500, value: F.jumlah_mhs || "", on: { input: (e) => { F.jumlah_mhs = e.target.value; simpanDraf(); } } }),
          h("div", { class: "field span-3 actions end" },
            h("button", { class: "btn btn-outline", type: "button", on: { click: unduhForm } }, svg(IK.unduh, 15), "1. Unduh form nilai (CSV)"),
            h("button", { class: "btn btn-primary", type: "button", on: { click: unggahNilai } }, svg(IK.unggah, 15), "2. Unggah nilai (CSV)"),
            h("button", { class: "btn btn-gold", type: "button", on: { click: (e) => sibuk(e.currentTarget, hitung, "Menghitung…") } }, svg(IK.kalk, 15), "3. Hitung capaian"))),
        n ? h("div", { class: "notice ok" }, h("span", null, h("strong", { text: `${n} mahasiswa` }), ` terbaca${F.file ? " dari " + F.file : ""} · ${F.asesmen.length} item nilai. `,
          h("button", { class: "linkbtn", type: "button", text: "Lihat nilai", on: { click: lihatNilai } })))
          : h("p", { class: "muted small", text: "Form nilai berisi kolom No, NIM, Nama, dan satu kolom per item asesmen dengan judul \"Deskripsi/PI\". Pemisah koma atau titik koma diterima. NIM wajib diisi." }),
        a + b ? h("div", { class: "notice warn" }, h("span", null, h("strong", { text: `${a + b} NIM perlu diperiksa.` }),
          !b ? " Sudah tercatat atas nama lain. " : !a ? " Belum dikenal, tetapi mirip mahasiswa yang sudah tercatat. " : ` ${a} tercatat atas nama lain, ${b} belum dikenal tetapi mirip mahasiswa yang sudah tercatat. `,
          h("button", { class: "linkbtn", type: "button", text: "Periksa NIM", on: { click: async () => { if ((await tanyaNim("Nanti saja", true)) === "bersih") toast("Semua NIM sudah sesuai.", "ok"); } } }))) : null);
    }
    function unduhForm() {
      const masalah = cekAsesmen(); if (masalah) return toast(masalah, "bad");
      const n = Number(F.jumlah_mhs) || F.mahasiswa.length;
      if (!n) return toast("Isi jumlah mahasiswa terlebih dahulu.", "bad");
      const head = ["No", "NIM", "Nama", ...F.asesmen.map((a) => `${a.deskripsi.trim()}/${a.pi}`)];
      const rows = [head.join(",")];
      for (let i = 0; i < n; i++) { const m = F.mahasiswa[i]; rows.push([i + 1, m ? m.nim : "", m ? `"${m.nama.replace(/"/g, '""')}"` : "", ...F.asesmen.map((_, j) => (m && m.skor[j + 1] !== undefined && m.skor[j + 1] !== null ? m.skor[j + 1] : ""))].join(",")); }
      unduhTeks(`form_nilai_${pen.nama.replace(/\s+/g, "_")}_${F.kelas}.csv`, "﻿" + rows.join("\r\n"));
    }
    function cekAsesmen() {
      if (!F.jumlah_cpmk) return "Isi jumlah CPMK.";
      if (!F.asesmen.length) return "Rencana asesmen masih kosong.";
      const d = new Set();
      for (const [i, a] of F.asesmen.entries()) {
        if (!a.deskripsi || !a.deskripsi.trim()) return `Baris ${i + 1}: deskripsi wajib diisi.`;
        if (/[,;/"]/.test(a.deskripsi)) return `Baris ${i + 1}: deskripsi tidak boleh memuat koma, titik koma, garis miring, atau kutip.`;
        const key = a.deskripsi.trim().toLowerCase(); if (d.has(key)) return `Baris ${i + 1}: deskripsi "${a.deskripsi}" ganda — harus unik.`; d.add(key);
        if (!a.cpl || !a.pi) return `Baris ${i + 1}: pilih CPL dan PI.`;
        if (!a.maks || a.maks <= 0) return `Baris ${i + 1}: nilai maksimal harus > 0.`;
      }
      return null;
    }
    async function unggahNilai() {
      const masalah = cekAsesmen(); if (masalah) return toast(masalah, "bad");
      const f = await pilihFile(); if (!f) return;
      const { rows } = uraiCsv(await bacaFile(f));
      if (rows.length < 2) return toast("File kosong.", "bad");
      const head = rows[0].map((x) => String(x).trim().toLowerCase());
      const iNim = head.indexOf("nim"), iNama = head.indexOf("nama");
      if (iNim < 0 || iNama < 0) return swal({ icon: "error", title: "Kolom NIM/Nama tidak ada", text: "Gunakan form dari tombol \"1. Unduh form nilai\"." });
      const idx = F.asesmen.map((a) => head.indexOf(`${a.deskripsi.trim()}/${a.pi}`.toLowerCase()));
      const hilang = F.asesmen.filter((_, j) => idx[j] < 0).map((a) => `${a.deskripsi}/${a.pi}`);
      if (hilang.length) return swal({ icon: "error", title: "Kolom nilai tidak cocok", text: `Kolom berikut tidak ada di file: ${hilang.join(", ")}. Judul kolom harus sama dengan "Deskripsi/PI" pada rencana asesmen.` });
      const mhs = [], galatList = [], lebih = [];
      rows.slice(1).forEach((r, n) => {
        const nim = String(r[iNim] || "").trim(), nama = String(r[iNama] || "").trim();
        const skor = {}; let ada = false;
        F.asesmen.forEach((a, j) => { const v = angkaCsv(r[idx[j]]); if (v === null) return; ada = true;
          if (Number.isNaN(v) || v < 0) galatList.push(`Baris ${n + 2} (${nim || "-"}): nilai "${r[idx[j]]}" untuk ${a.deskripsi} tidak valid.`); else { skor[j + 1] = v; if (v > a.maks) lebih.push(`${nim} ${a.deskripsi}: ${v} > ${a.maks}`); } });
        if (!nim && !ada && !nama) return;
        if (!nim) { galatList.push(`Baris ${n + 2}: NIM kosong.`); return; }
        mhs.push({ nim, nama, skor });
      });
      if (galatList.length) return swal({ icon: "error", title: "Ada nilai yang perlu diperbaiki", text: galatList.slice(0, 8).join(" · ") + (galatList.length > 8 ? ` · dan ${galatList.length - 8} lainnya` : "") });
      F.mahasiswa = mhs; F.file = f.name; F.hasil = null; F.nama_beda = []; F.nim_curiga = []; F.nama_ganti = []; F.nim_tetap = []; gambarNilai(); ganti(wadahHasil); simpanDraf();
      toast(`${mhs.length} mahasiswa terbaca.`, "ok");
      if (lebih.length) await swal({ icon: "warning", title: "Nilai melebihi maksimal", text: `${lebih.length} nilai melebihi nilai maksimal (mis. ${lebih.slice(0, 3).join("; ")}). Tetap dihitung apa adanya — periksa bila tidak disengaja.` });
      await tanyaNim("Nanti saja", true);
    }
    // ---------- periksa NIM & nama: NIM yang tercatat atas nama lain, dan NIM belum dikenal tetapi mirip → dosen memilih yang benar
    /** Periksa di server lalu tanya dosen. → "bersih" (tidak ada yang perlu ditanyakan), "beres" (sudah dipilih), "gagal" (tidak bisa diperiksa;
     *  tidak menghalangi unggah/simpan), atau false (ditunda dosen). */
    async function tanyaNim(teksBatal, kabari) {
      const isian = F, args = { p_penawaran: pen.penawaran_id, p_mahasiswa: F.mahasiswa.map((m) => ({ nim: m.nim, nama: m.nama })) };
      let gagal = null;
      const [beda, mirip] = await Promise.all(["cek_nama", "cek_nim"].map((fn) => rpc(fn, args).catch((e) => { gagal = e; return null; })));
      if (F !== isian) return false;   // formulir sudah diganti selama menunggu
      if (gagal && kabari) toast("NIM belum bisa diperiksa: " + pesanError(gagal), "bad");
      if (beda) F.nama_beda = beda.filter((x) => !F.nama_ganti.includes(x.nim));   // yang gagal diperiksa: daftar terakhir tetap berlaku
      if (mirip) F.nim_curiga = mirip.filter((x) => !F.nim_tetap.includes(x.nim));
      gambarNilai(); simpanDraf();
      return F.nama_beda.length + F.nim_curiga.length ? dialogNim(teksBatal) : gagal ? "gagal" : "bersih";
    }
    function dialogNim(teksBatal) {
      const beda = F.nama_beda, mirip = F.nim_curiga, ditanya = new Set([...beda, ...mirip].map((x) => x.i));
      const nimLain = new Set(F.mahasiswa.filter((_, i) => !ditanya.has(i)).map((m) => String(m.nim).toUpperCase().replace(/\s/g, "")));   // baris yang tidak ditanyakan
      const pilihan = new Map();   // urutan baris → { jenis: "nim" | "nama" | "baru" | "tetap", nim, nama }
      const sekaligus = { nim: [], nama: [], baru: [], mirip: [] };   // radio yang ikut tombol "pilih sekaligus"
      const terap = h("button", { class: "btn btn-primary", type: "button", text: "Terapkan", disabled: true });
      const nanti = h("button", { class: "btn btn-outline", type: "button", text: teksBatal });
      const galatNim = h("div", { class: "notice bad", role: "alert", hidden: true });
      const opsi = (x, nilai, isi, ket, grup, mati) => {
        const r = h("input", { type: "radio", name: "nim" + x.i, disabled: !!mati, on: { change: () => { pilihan.set(x.i, nilai); galatNim.hidden = true; terap.disabled = pilihan.size < ditanya.size; } } });
        if (grup && !mati) sekaligus[grup].push(r);
        return h("label", { class: "nim-opsi" + (mati ? " mati" : "") }, r, h("span", null, isi, h("small", { text: ket })));
      };
      /** Pilihan memakai NIM mahasiswa tercatat `m`; tidak bisa dipilih bila NIM itu dipakai baris lain yang sudah benar. */
      const opsiNim = (x, m, isi, grup, ket = "") => { const ada = nimLain.has(m.nim);
        return opsi(x, { jenis: "nim", nim: m.nim, nama: m.nama }, isi, ada ? "NIM ini sudah ada di baris lain file Anda. Bila orangnya sama, hapus salah satu barisnya lalu unggah ulang."
          : ket + [m.mk ? `Tercatat di ${m.mk} mata kuliah` : "Belum punya nilai di SIPORTO", m.induk ? "terdaftar di data mahasiswa MyDTGD" : null].filter(Boolean).join(" · "), grup, ada); };
      const mono = (isi) => h("span", { class: "mono" }, isi), tebal = (teks) => h("b", { text: teks });
      const sorot = (nim, acuan) => { const a = acuan.split("/"); return nim.split("/").flatMap((x, j) => [j ? "/" : "", x === a[j] ? x : h("mark", { text: x })]); };
      const kotak = (x, tambahan, isi) => h("fieldset", { class: "nim-cek" }, h("legend", null, "Di file: ", mono(x.nim), " ", tebal(x.nama || "(tanpa nama)"), tambahan), isi);
      const barisBeda = beda.map((x) => kotak(x, [" · tercatat atas nama ", tebal(x.tercatat)], [
        x.mirip.map((m) => opsiNim(x, m, ["Ganti NIM dengan ", mono(m.nim), " ", tebal(m.nama)], x.mirip.length === 1 ? "nim" : null, "Nama di file sudah benar, NIM-nya yang keliru. ")),
        opsi(x, { jenis: "nama", nim: x.nim, nama: x.tercatat }, ["Pakai nama tercatat ", tebal(x.tercatat)], "NIM di file sudah benar, namanya yang keliru.", "nama"),
        opsi(x, { jenis: "baru", nim: x.nim, nama: x.nama }, ["Perbarui nama tercatat jadi ", tebal(x.nama)], "NIM dan nama di file sudah benar. Nama di semua portofolio mahasiswa ini ikut berubah.", "baru")]));
      const barisMirip = mirip.map((x) => { const pasti = x.mirip.filter((m) => m.nama_sama).length === 1;
        return kotak(x, null, [
          x.mirip.map((m) => opsiNim(x, m, ["Ganti dengan ", mono(sorot(m.nim, x.nim)), " ", tebal(m.nama), m.nama_sama ? null : h("span", { class: "badge warn", text: "nama berbeda" })], pasti && m.nama_sama ? "mirip" : null)),
          opsi(x, { jenis: "tetap", nim: x.nim }, ["Tetap pakai ", mono(x.nim)], "NIM di file sudah benar, atau ini memang mahasiswa lain.")]); });
      const pilihSemua = (grup, teks) => sekaligus[grup].length > 1 ? h("button", { class: "linkbtn", type: "button", text: teks(sekaligus[grup].length), on: { click: () => sekaligus[grup].forEach((r) => r.click()) } }) : null;
      const bergeser = beda.length >= 3 && beda.length >= F.mahasiswa.length * 0.2;
      return new Promise((selesai) => {
        const { dlg, tutup } = bukaBesar("Periksa NIM mahasiswa", `${pen.nama} · kelas ${F.kelas}`, h("div", { class: "nim-daftar" },
          beda.length ? h("section", null, h("h3", { text: "Nama di file berbeda dari pemilik NIM" }),
            h("p", { text: "NIM berikut sudah tercatat atas nama lain. Pilih mana yang benar, karena nilainya masuk ke pemilik NIM." }),
            bergeser ? h("div", { class: "notice bad" }, h("span", null, h("strong", { text: `${beda.length} dari ${F.mahasiswa.length} nama tidak cocok.` }),
              " Biasanya karena kolom NIM dan Nama bergeser di file. Bila begitu, tutup dialog ini, perbaiki file, lalu unggah ulang.")) : null,
            beda.length > 1 ? h("div", { class: "nim-semua" }, h("span", { class: "muted small", text: "Untuk semua:" }), pilihSemua("nim", (n) => `Ganti NIM sesuai nama (${n})`),
              pilihSemua("nama", (n) => `Pakai nama tercatat (${n})`), pilihSemua("baru", (n) => `Perbarui nama tercatat (${n})`)) : null, barisBeda) : null,
          mirip.length ? h("section", null, h("h3", { text: "NIM belum dikenal, tetapi mirip" }),
            h("p", { text: "NIM berikut mirip mahasiswa yang sudah tercatat. Kemungkinan salah ketik. Pilih yang benar supaya nilai mahasiswa tidak terpecah ke dua NIM." }),
            pilihSemua("mirip", (n) => `Pilih NIM tercatat untuk ${n} mahasiswa yang namanya sama`), barisMirip) : null,
          galatNim, h("p", { class: "muted small", text: "Ragu? Cocokkan dulu dengan SIMASTER. Bila tidak ada pilihan yang benar, tutup dialog ini, perbaiki file, lalu unggah ulang. Isian Anda tersimpan sebagai draf." })), [nanti, terap]);
        let hasil = false;
        dlg.addEventListener("close", () => selesai(hasil), { once: true });
        nanti.onclick = () => tutup();
        terap.onclick = async () => {
          const dipakai = [...pilihan.values()].map((p) => p.nim), ganda = dipakai.find((nim, j) => dipakai.indexOf(nim) !== j);
          if (ganda) {
            galatNim.textContent = `NIM ${ganda} dipakai untuk ${dipakai.filter((nim) => nim === ganda).length} baris. Satu mahasiswa hanya boleh satu baris.`;
            galatNim.hidden = false; galatNim.scrollIntoView({ block: "nearest" }); return;
          }
          const jml = { nim: 0, nama: 0, baru: 0, tetap: 0 };
          pilihan.forEach((p) => { jml[p.jenis] += 1; });
          if (jml.baru > 2 && !(await dialog({ title: `Perbarui ${jml.baru} nama tercatat?`, ok: "Perbarui", danger: true,
            body: `${jml.baru} nama tercatat akan diganti dengan nama di file, di semua portofolio mereka. Lanjutkan hanya bila NIM dan nama di file sudah sama dengan SIMASTER.` }))) return;
          pilihan.forEach((p, i) => { if (p.jenis === "baru") F.nama_ganti.push(p.nim); else if (p.jenis === "tetap") F.nim_tetap.push(p.nim); else Object.assign(F.mahasiswa[i], { nim: p.nim, nama: p.nama }); });
          F.nama_beda = []; F.nim_curiga = []; hasil = "beres";
          gambarNilai(); simpanDraf(); tutup(true);
          toast(([jml.nim && `${jml.nim} NIM diganti dengan yang sudah tercatat`, jml.nama && `${jml.nama} nama mengikuti yang tercatat`,
            jml.baru && `${jml.baru} nama tercatat diperbarui saat disimpan`].filter(Boolean).join(", ") || "NIM di file dipertahankan") + ".", "ok");
        };
      });
    }
    function lihatNilai() {
      bukaBesar("Nilai mahasiswa", pen.nama + " · kelas " + F.kelas, h("div", { class: "table-wrap tinggi" }, h("table", { class: "data compact" },
        h("thead", null, h("tr", null, h("th", { text: "NIM" }), h("th", { text: "Nama" }), F.asesmen.map((a) => h("th", { class: "num", text: `${a.deskripsi}/${a.pi}` })))),
        h("tbody", null, F.mahasiswa.map((m) => h("tr", null, h("td", { class: "mono nowrap", text: m.nim }), h("td", { text: m.nama }), F.asesmen.map((_, j) => h("td", { class: "num", text: m.skor[j + 1] ?? "" }))))))));
    }
    const payload = () => ({ jumlah_cpmk: F.jumlah_cpmk, cpl: F.cpl, bobot_kategori: F.bobot, evaluasi: F.evaluasi, rencana: F.rencana, ganti_nama: F.nama_ganti,
      asesmen: F.asesmen.map((a) => ({ cpmk: Number(a.cpmk), tipe: a.tipe, deskripsi: (a.deskripsi || "").trim(), bobot: Number(a.bobot) || 0, maks: Number(a.maks), cpl: a.cpl, pi: a.pi })),
      mahasiswa: F.mahasiswa.map((m) => ({ nim: m.nim, nama: m.nama, skor: m.skor })) });
    async function hitung() {
      const masalah = cekAsesmen(); if (masalah) return toast(masalah, "bad");
      if (!F.mahasiswa.length) return toast("Unggah nilai mahasiswa terlebih dahulu.", "bad");
      try { F.hasil = await rpc("hitung_porto", { p_penawaran: pen.penawaran_id, p: payload() }); } catch (e) { return galat(e); }
      gambarHasil(); wadahHasil.scrollIntoView({ behavior: "smooth", block: "start" });
    }
    function gambarHasil() {
      if (!F.hasil) { ganti(wadahHasil); return; }
      ganti(wadahHasil, sectionHead("Hasil kalkulasi (dihitung database)"), blokHasil(F.hasil, pen.kurikulum_id));
      gambarAi();
    }
    // ---------- AI (opsional)
    function gambarAi() {
      ganti(wadahAi, F.hasil ? kartuAi(pen, k, F, () => { taEv.value = F.evaluasi; taRe.value = F.rencana; simpanDraf(); }) : null);
    }
    const taEv = h("textarea", { class: "input", rows: 5, value: F.evaluasi || "", on: { input: (e) => { F.evaluasi = e.target.value; simpanDraf(); } } });
    const taRe = h("textarea", { class: "input", rows: 5, value: F.rencana || "", on: { input: (e) => { F.rencana = e.target.value; simpanDraf(); } } });
    taEv.value = F.evaluasi || ""; taRe.value = F.rencana || "";
    const kartuNarasi = h("div", { class: "card" }, h("h2", { text: "Evaluasi & rencana pengembangan" }),
      h("div", { class: "field" }, h("label", { text: "A. Evaluasi hasil pembelajaran" }), taEv),
      h("div", { class: "field" }, h("label", { text: "B. Rencana pengembangan" }), taRe));
    async function simpan(btn) {
      const masalah = cekAsesmen(); if (masalah) return toast(masalah, "bad");
      if (!F.mahasiswa.length) return toast("Unggah nilai mahasiswa terlebih dahulu.", "bad");
      if (!(await sibuk(btn, () => tanyaNim("Batal simpan"), "Memeriksa NIM…"))) return toast("Belum disimpan. Periksa NIM-nya dulu.", "bad");
      let gantiOk = F.ganti;
      try {
        const c = await rpc("cek_porto", { p_penawaran: pen.penawaran_id, p_kelas: F.kelas });
        if (c.ada && !gantiOk) {
          if (!(await dialog({ title: `Portofolio kelas ${F.kelas} sudah ada`, body: `Dibuat ${c.pembuat || (c.sumber === "sistem" ? "di SIPORTO" : "dari data lama")} — ${tglIndo(c.updated_at)}. Ganti dengan isian ini? Rencana asesmen, nilai, dan capaian lama diganti.`, ok: "Ganti", danger: true }))) return;
          gantiOk = true;
        } else if (!c.ada) {
          if (!(await dialog({ title: "Simpan portofolio?", body: `${pen.kode} ${pen.nama} · kelas ${F.kelas} · ${labelSem(stBuat.sem)} · ${F.mahasiswa.length} mahasiswa. Capaian dihitung ulang oleh database.`, ok: "Simpan" }))) return;
        }
        const r = await sibuk(btn, () => rpc("simpan_porto", { p_penawaran: pen.penawaran_id, p_kelas: F.kelas, p: payload(), p_ganti: gantiOk }));
        simpanLokal(DRAF, null); F = null;
        await swal({ icon: "success", title: "Portofolio tersimpan", text: "Capaian CPMK, CPL, PI kelas dan PI tiap mahasiswa sudah tersimpan." });
        location.hash = `#/porto/${r.id}`;
      } catch (e) { galat(e); }
    }
    async function unduhDocxForm() {
      if (!F.hasil) return toast("Klik \"3. Hitung capaian\" terlebih dahulu.", "bad");
      await docxPortoMk({ mk: { kode: pen.kode, nama: pen.nama, jenjang: pen.jenjang, kurikulum_id: pen.kurikulum_id }, kelas: F.kelas, semester: stBuat.sem,
        dosen: pen.dosen, asesmen: payload().asesmen, capaian: F.hasil, evaluasi: F.evaluasi, rencana: F.rencana });
    }
    function simpanTemplate() {
      const rows = [["JENJANG", pen.jenjang], ["MATA_KULIAH", pen.nama], ["JUMLAH_CPMK", F.jumlah_cpmk || ""], ["CPL", ...F.cpl], ["CPMK", "TIPE", "DESKRIPSI", "BOBOT", "MAKSIMAL", "CPL", "PI"],
        ...F.asesmen.map((a) => [a.cpmk, a.tipe, a.deskripsi, a.bobot ?? "", a.maks, a.cpl, a.pi])];
      unduhTeks(`template_${pen.nama.replace(/\s+/g, "_")}.csv`, rows.map((r) => r.join(",")).join("\n"));
    }
    async function muatTemplate() {
      const f = await pilihFile(); if (!f) return;
      const { rows } = uraiCsv(await bacaFile(f));
      const cari = (k0) => rows.find((r) => String(r[0]).trim().toUpperCase() === k0);
      const iHead = rows.findIndex((r) => String(r[0]).trim().toUpperCase() === "CPMK" && String(r[1]).trim().toUpperCase() === "TIPE");
      if (iHead < 0) return toast("Format template tidak dikenal.", "bad");
      const jml = cari("JUMLAH_CPMK"); if (jml && Number(jml[1])) F.jumlah_cpmk = Number(jml[1]);
      const cpl = cari("CPL"); if (cpl) F.cpl = cpl.slice(1).map((x) => String(x).trim().toLowerCase()).filter((x) => k.cpl.some((c) => c.kode === x));
      F.asesmen = rows.slice(iHead + 1).filter((r) => String(r[0]).trim()).map((r) => ({ cpmk: Number(r[0]), tipe: TIPE.includes(String(r[1]).trim().toUpperCase()) ? String(r[1]).trim().toUpperCase() : "TUGAS",
        deskripsi: String(r[2] || "").trim(), bobot: angkaCsv(r[3]), maks: angkaCsv(r[4]) || 100, cpl: String(r[5] || "").trim().toLowerCase(), pi: String(r[6] || "").trim().toLowerCase() }));
      F.hasil = null; simpanDraf(); gambarBuat(); toast("Template dimuat.", "ok");
    }
    gambarAsesmen(); gambarNilai(); gambarHasil();
    tampil(pageHead("Portofolio mata kuliah", F.ganti ? "Ganti portofolio" : "Buat portofolio", `${pen.kode} ${pen.nama} · ${labelSem(stBuat.sem)}`,
      h("button", { class: "btn btn-outline", type: "button", on: { click: async () => { if (await dialog({ title: "Kosongkan formulir?", body: "Rencana asesmen, nilai, dan hasil di formulir ini dihapus (data tersimpan di server tidak berubah).", ok: "Kosongkan", danger: true })) { simpanLokal(DRAF, null); F = formBaru(pen); gambarBuat(); } } } }, svg(IK.ulang, 15), "Reset form")),
      kepala, kartuCpl, kartuAs,
      h("div", { class: "card" }, h("h2", { text: "Nilai mahasiswa" }), wadahNilai),
      wadahHasil, wadahAi, kartuNarasi,
      h("div", { class: "savebar" }, h("div", { class: "wrap actions end" },
        h("span", { class: "muted small", text: "Draf tersimpan otomatis di browser ini." }),
        h("button", { class: "btn btn-outline", type: "button", on: { click: (e) => sibuk(e.currentTarget, unduhDocxForm, "Menyusun…") } }, svg(IK.unduh, 15), "Unduh DOCX"),
        h("button", { class: "btn btn-primary", type: "button", on: { click: (e) => simpan(e.currentTarget) } }, svg(IK.simpan, 15), F.ganti ? "Simpan perubahan" : "Simpan portofolio"))));
  }
  async function cekKelas() {
    const pen = stBuat.pen; if (!pen || !F) return;
    try {
      const c = await rpc("cek_porto", { p_penawaran: pen.penawaran_id, p_kelas: F.kelas });
      if (c.ada) swal({ icon: "warning", title: "Portofolio sudah ada", text: `Portofolio ${pen.kode} ${pen.nama} kelas ${F.kelas} (${labelSem(stBuat.sem)}) sudah tercatat${c.pembuat ? " oleh " + c.pembuat : c.sumber !== "sistem" ? " dari data lama" : ""}. Menyimpan lagi akan menggantinya.` });
      else swal({ icon: "success", title: "Belum ada portofolio", text: `Portofolio ${pen.kode} ${pen.nama} kelas ${F.kelas} untuk ${labelSem(stBuat.sem)} belum ada. Silakan lanjutkan.` });
    } catch (e) { galat(e); }
  }
  function infoPemetaan(pen) {
    const k = kur(pen.kurikulum_id);
    const desk = (kode) => ((k && k.pi.find((p) => p.kode === kode)) || {}).deskripsi || "";
    return h("div", { class: "info-pemetaan" },
      h("div", { class: "muted small" }, h("b", { text: `${pen.kode} ${pen.nama}` }), ` · ${pen.jenjang} · ${k ? k.nama : pen.kurikulum_id}`,
        pen.sks ? ` · ${pen.sks} SKS` : "", " · Pengampu: ", namaDosen(pen.dosen).join("; ") || "—"),
      (pen.cpmk || []).length ? h("ul", { class: "cpmk-list" }, pen.cpmk.map((c) => h("li", null, h("b", { text: `CPMK ${c.nomor}` }), " → ",
        (c.pi || []).map((p, i) => [i ? ", " : "", h("span", { class: "pi-tag", title: desk(p), text: p })]))))
        : (pen.pi || []).length ? h("p", { class: "small" }, "PI mata kuliah (peta kurikulum; angka = tingkat): ", pen.pi.map((p, i) => [i ? ", " : "", h("span", { class: "pi-tag", title: desk(p.pi), text: p.pi + (p.tingkat ? ":" + p.tingkat : "") })]))
          : h("p", { class: "muted small", text: "Belum ada pemetaan CPMK–PI untuk mata kuliah ini di katalog." }));
  }
  function tautanReferensi() {
    const L = [["Template RPKPS (baru)", "https://drive.google.com/drive/folders/1ag3HJs5qA8oxGiXChU3iXuPaPKibbWd8"],
      ["Basisdata RPKPS S1", "https://docs.google.com/spreadsheets/d/1k0fT4Xq_DxciS0LIzynbmjU6bwp4LM0V_L5bD917yBo/edit"],
      ["Peta kurikulum S1 (2021)", "https://docs.google.com/spreadsheets/d/1bGLwJS37uzSJFAzyYarP0eGzbNK8EkoO/edit"],
      ["Peta kurikulum 2026", "https://docs.google.com/spreadsheets/d/1Mp6spGgmIYFCV6sBX520WDQ6K0pTY-Hz/edit"],
      ["Unggah portofolio (Drive)", "http://ugm.id/Portofolio2024"], ["Pembagian tugas RPKPS & portofolio", "http://ugm.id/PembagianRPKPSPortofolio"]];
    return h("details", { class: "card det" }, h("summary", null, h("b", { text: "Tautan RPKPS & referensi" })),
      h("div", { class: "chips" }, L.map(([t, u]) => h("a", { class: "chip", href: u, target: "_blank", rel: "noopener noreferrer", text: t }))));
  }
  async function ambilMk() {
    let kat;
    try { kat = await rpc("katalog_mk", {}); } catch (e) { return galat(e); }
    const cari = h("input", { class: "input", type: "search", placeholder: "Cari nama/kode MK…" });
    const list = h("div", { class: "pilih-list" });
    let dipilih = null;
    const gambar = () => { const c = cari.value.trim().toLowerCase();
      ganti(list, kat.filter((m) => !c || m.nama.toLowerCase().includes(c) || m.kode.toLowerCase().includes(c)).slice(0, 60).map((m) =>
        h("button", { type: "button", class: "pilih-item" + (dipilih === m ? " on" : ""), on: { click: () => { dipilih = m; gambar(); } } },
          h("b", { text: `${m.kode} — ${m.nama}` }), h("small", { text: `${m.jenjang} · ${m.kurikulum_id}${m.sks ? " · " + m.sks + " SKS" : ""}${m.semester ? " · smt " + m.semester : ""}` })))); };
    cari.oninput = gambar; gambar();
    const ok = await dialog({ title: "Ambil mata kuliah dari katalog", body: `Mata kuliah ditambahkan ke penawaran ${labelSem(stBuat.sem)} dan Anda tercatat sebagai pengampu (bila belum ada pengampu).`, ok: "Ambil", isi: h("div", null, cari, list) });
    if (!ok || !dipilih) return;
    try { const id = await rpc("ambil_mk", { p_semester: stBuat.sem, p_mk_id: dipilih.id }); toast("Mata kuliah ditambahkan.", "ok"); location.hash = `#/buat?sem=${stBuat.sem}&pen=${id}`; }
    catch (e) { galat(e); }
  }

  /* ================================================================ AI (opsional, kunci Gemini milik dosen di browser) */
  function kartuAi(pen, k, isi, setelah) {
    const desk = {};
    const cpmkPi = {};
    (isi.asesmen || []).forEach((a) => { if (a.cpmk && a.pi) (cpmkPi[a.cpmk] = cpmkPi[a.cpmk] || new Set()).add(a.pi); });
    const wadah = h("div", { hidden: true });
    const setuju = h("input", { type: "checkbox" });
    const tabel = h("div", { hidden: true });
    const n = Number(isi.jumlah_cpmk) || 0;
    ganti(tabel, h("div", { class: "table-wrap" }, h("table", { class: "data compact" }, h("thead", null, h("tr", null, h("th", { text: "CPMK" }), h("th", { text: "Deskripsi CPMK" }), h("th", { text: "PI" }))),
      h("tbody", null, Array.from({ length: n }, (_, i) => i + 1).map((c) => h("tr", null, h("td", { class: "nowrap", text: "CPMK " + c }),
        h("td", null, h("textarea", { class: "input", rows: 2, placeholder: `Deskripsi CPMK ${c}…`, on: { input: (e) => { desk[c] = e.target.value; } } })),
        h("td", { class: "mono", text: cpmkPi[c] ? [...cpmkPi[c]].sort().join(", ") : "—" })))))),
      h("div", { class: "actions end" }, h("button", { class: "btn btn-primary", type: "button", on: { click: (e) => sibuk(e.currentTarget, jalan, "Gemini sedang menyusun…") } }, svg(IK.ai, 15), "Susun draf")));
    setuju.onchange = () => { tabel.hidden = !setuju.checked; };
    async function jalan() {
      let key = null; try { key = localStorage.getItem("gemini_api_key"); } catch (_) { /* abaikan */ }
      if (!key && window.Swal) {
        const { value } = await swalFire({ title: "API key Gemini", html: "Masukkan API key dari Google AI Studio.<br><small>Disimpan hanya di browser ini.</small>", input: "password", showCancelButton: true, confirmButtonText: "Simpan & lanjut" });
        if (!value) return; key = value.trim(); try { localStorage.setItem("gemini_api_key", key); } catch (_) { /* abaikan */ }
      }
      if (!key) return;
      for (let c = 1; c <= n; c++) if (!(desk[c] || "").trim()) return toast("Isi deskripsi semua CPMK.", "bad");
      const nilai = new Map((isi.hasil.cpmk || []).map((x) => [String(x.kode), x.nilai]));
      const konteks = Array.from({ length: n }, (_, i) => i + 1).map((c) => `CPMK ${c}: ${desk[c]}\n- Target PI: ${cpmkPi[c] ? [...cpmkPi[c]].map((p) => `[${p}: ${((k.pi.find((x) => x.kode === p) || {}).deskripsi || "")}]`).join(" ") : "-"}\n- Rata-rata nilai kelas: ${nilai.get(String(c)) ?? 0}/100`).join("\n");
      const prompt = `Anda adalah Pakar Kurikulum dan Evaluasi Pembelajaran Teknik Geodesi/Geomatika di perguruan tinggi.\nRumuskan "Evaluasi Hasil Pembelajaran" dan "Rencana Pengembangan" untuk mata kuliah: ${pen.nama}. Standar performa ${stdr()}.\n\nData capaian kelas per CPMK:\n${konteks}\n\n1. Evaluasi: analisis CPMK yang kuat dan lemah (di bawah/dekat standar) beserta akar masalah kompetensinya, 1–2 paragraf padat.\n2. Rencana pengembangan: rekomendasi pedagogik/teknis spesifik untuk semester berikutnya, 1–2 paragraf padat.\n3. KEMBALIKAN HANYA JSON: {"evaluasi": "...", "rencana": "..."}`;
      try {
        const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent?key=${encodeURIComponent(key)}`,
          { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ contents: [{ parts: [{ text: prompt }] }], generationConfig: { temperature: 0.3 } }) });
        const d = await res.json();
        if (!res.ok) { if (res.status === 400 || res.status === 403) try { localStorage.removeItem("gemini_api_key"); } catch (_) { /* abaikan */ } throw new Error((d.error && d.error.message) || "Gagal menghubungi Gemini."); }
        const t = d.candidates[0].content.parts[0].text.replace(/```json|```/g, "").trim();
        const o = JSON.parse(t);
        isi.evaluasi = o.evaluasi || ""; isi.rencana = o.rencana || ""; setelah();
        toast("Draf tersusun — periksa dan sesuaikan sebelum disimpan.", "ok");
      } catch (e) { swal({ icon: "error", title: "Gagal menyusun draf", text: e.message }); }
    }
    return h("div", { class: "card ai-card" },
      h("label", { class: "cek" }, h("input", { type: "checkbox", on: { change: (e) => { wadah.hidden = !e.target.checked; } } }), h("b", null, svg(IK.ai, 15), " Gunakan Gemini untuk menyusun draf evaluasi & rencana pengembangan (opsional)")),
      ganti(wadah, h("div", { class: "notice warn" }, h("label", { class: "cek" }, setuju, h("span", { text: "AI dapat menghasilkan informasi yang tidak akurat. Saya mengerti hasilnya hanya draf awal yang harus saya periksa. Nilai mahasiswa tidak dikirim ke Gemini — hanya deskripsi CPMK & rerata kelas." }))), tabel) || wadah);
  }

  /* ================================================================ DOCX */
  async function siapDocx() { await muatSkrip("js/vendor/docx-8.5.0.umd.js"); return window.docx; }
  async function logoBuf() { try { return await (await fetch("assets/logo_ugm_transparan.png")).arrayBuffer(); } catch (_) { return null; } }
  function unduhBlob(blob, nama) { const a = h("a", { href: URL.createObjectURL(blob), download: nama }); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 60000); }
  /** d = {mk:{kode,nama,jenjang,kurikulum_id}, kelas, semester, dosen[], asesmen[], capaian{cpmk,cpl,pi}, evaluasi, rencana} */
  async function docxPortoMk(d) {
    const D = await siapDocx();
    const { Document, Packer, Paragraph, TextRun, Table, TableRow, TableCell, WidthType, AlignmentType, ImageRun } = D;
    const sel = (t, head = false, tengah = false) => new TableCell({ shading: head ? { fill: "F1F5F9" } : undefined, margins: { top: 80, bottom: 80, left: 120, right: 120 },
      children: [new Paragraph({ alignment: tengah ? AlignmentType.CENTER : AlignmentType.LEFT, children: [new TextRun({ text: String(t ?? ""), bold: head })] })] });
    const tabel = (head, rows) => new Table({ width: { size: 100, type: WidthType.PERCENTAGE }, rows: [new TableRow({ tableHeader: true, children: head.map((x) => sel(x, true, true)) }), ...rows.map((r) => new TableRow({ children: r.map((x, i) => sel(x, false, i > 0)) }))] });
    const p = (t, o = {}) => new Paragraph(Object.assign({ children: [new TextRun(Object.assign({ text: t }, o.run || {}))] }, o.para || {}));
    const judul = (t, size = 24, o = {}) => p(t, { run: { bold: true, size }, para: Object.assign({ alignment: AlignmentType.CENTER }, o) });
    const gambar = async (jenis) => { const wrap = grafikCapaian(jenis, d.capaian, d.mk.kurikulum_id); const sv = wrap.querySelector("svg"); const g = await svgKePng(sv, 1400);
      return new Paragraph({ alignment: AlignmentType.CENTER, children: [new ImageRun({ data: g.buf, transformation: { width: 580, height: Math.round((580 * g.h) / g.w) } })] }); };
    const logo = await logoBuf();
    const dosen = namaDosen(d.dosen);
    const para = (t) => String(t || "-").split(/\n+/).filter((x) => x.trim()).map((x) => p(x, { para: { alignment: AlignmentType.JUSTIFIED } }));
    const ch = [
      judul("PORTOFOLIO", 52), judul(d.mk.nama.toUpperCase(), 36), judul(`Kelas: ${d.kelas}`, 32), p(""),
      ...(logo ? [new Paragraph({ alignment: AlignmentType.CENTER, children: [new ImageRun({ data: logo, transformation: { width: 220, height: 220 } })] })] : []), p(""),
      p("Oleh:", { run: { italics: true }, para: { alignment: AlignmentType.CENTER } }),
      ...(dosen.length ? dosen : ["-"]).map((n) => judul(n, 24)), p(""),
      judul(`Program Studi ${NAMA_PRODI[d.mk.jenjang] || d.mk.jenjang}`, 30), judul("Departemen Teknik Geodesi", 30), judul("Fakultas Teknik", 30), judul("Universitas Gadjah Mada", 30),
      judul(labelSem(d.semester), 30, { spacing: { before: 200 } }),
      judul("RENCANA KEGIATAN PEMBELAJARAN SEMESTER", 36, { pageBreakBefore: true }),
      p("(Halaman ini diisi dengan RPKPS mata kuliah)", { run: { italics: true }, para: { alignment: AlignmentType.CENTER } }),
      judul("Rencana Asesmen / Assessment Plan", 32, { pageBreakBefore: true }), p(""),
      tabel(["CPMK", "Tipe", "Deskripsi", "Bobot (%)", "Maks", "CPL", "PI"], (d.asesmen || []).map((a) => [a.cpmk, a.tipe, a.deskripsi, fmt2(a.bobot), a.maks, a.cpl, a.pi])),
      judul("COURSE ASSESSMENT", 32, { pageBreakBefore: true }), p(""),
      p("A. Evaluasi Hasil Pembelajaran", { run: { bold: true } }), ...para(d.evaluasi), p(""),
    ];
    if ((d.capaian.cpmk || []).length) ch.push(p("CO/CPMK Performance", { run: { bold: true } }), tabel(["CPMK", "Bobot", "Standar", "Capaian", "Evaluasi"], d.capaian.cpmk.map((r) => ["CPMK " + r.kode, fmt2(r.bobot) + "%", stdr(), fmt2(r.nilai), evaluasi(n2(r.nilai))])), await gambar("cpmk"));
    ch.push(p("Capaian PLO/ELO/SO/CPL/LG", { run: { bold: true }, para: { pageBreakBefore: true } }), tabel(["CPL", "Performance", "Evaluasi"], (d.capaian.cpl || []).map((r) => ["CPL " + r.kode, fmt2(r.nilai), evaluasi(n2(r.nilai))])), await gambar("cpl"),
      p("Capaian PI", { run: { bold: true }, para: { pageBreakBefore: true } }), tabel(["PI", "Performance", "Evaluasi"], (d.capaian.pi || []).map((r) => [r.kode, fmt2(r.nilai), evaluasi(n2(r.nilai))])), await gambar("pi"), p(""),
      p("B. Rencana Pengembangan", { run: { bold: true } }), ...para(d.rencana), p(""), p("C. Lampiran", { run: { bold: true } }));
    const doc = new Document({ styles: { default: { document: { run: { font: "Calibri", size: 24, color: "000000" }, paragraph: { spacing: { line: 360 } } } } },
      sections: [{ properties: { page: { margin: { top: 1440, bottom: 1440, left: 1440, right: 1440 } } }, children: ch }] });
    unduhBlob(await Packer.toBlob(doc), `Portofolio_${d.mk.nama.replace(/\s+/g, "_")}_${d.kelas}_${d.semester}.docx`);
  }

  /* ================================================================ PORTOFOLIO KELAS — daftar & detail */
  const stPorto = { sem: "", jen: "", cari: "", page: { page: 1, size: 20 } };
  async function halamanPorto() {
    renderNav("porto");
    memuat();
    const rows = await rpc("daftar_porto", { p_semester: stPorto.sem || null, p_jenjang: stPorto.jen || null, p_sebagai_dosen: !!mode });
    const wadah = h("div");
    const gambar = () => {
      const c = stPorto.cari.trim().toLowerCase();
      const xs = rows.filter((r) => !c || r.nama.toLowerCase().includes(c) || r.kode.toLowerCase().includes(c) || (r.dosen || []).join(" ").toLowerCase().includes(c));
      const pot = potong(xs, stPorto.page);
      ganti(wadah, h("div", { class: "card table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Semester", "Mata kuliah", "Kelas", "Dosen", "Mhs", "Rerata CPL", "Sumber"].map((t, i) => h("th", { class: i === 4 || i === 5 ? "num" : null, text: t })))),
        h("tbody", null, pot.length ? pot.map((r) => { const v = Object.values(r.cpl || {}).map(Number); const rata = v.length ? v.reduce((a, b) => a + b, 0) / v.length : null;
          return h("tr", { class: "click", on: { click: () => { location.hash = `#/porto/${r.id}`; } } },
            h("td", { class: "nowrap", text: labelSem(r.semester) }), h("td", null, h("b", { text: r.nama }), h("div", { class: "muted small mono", text: `${r.kode} · ${r.kurikulum_id}` })),
            h("td", { text: r.kelas }), h("td", { class: "small", text: (r.dosen || []).join(", ") || "—" }), h("td", { class: "num", text: r.jumlah_mahasiswa ?? "—" }),
            h("td", { class: "num" }, heat(n2(rata))), h("td", null, h("span", { class: "badge " + (r.sumber === "sistem" ? "ok" : "dim"), text: r.sumber === "sistem" ? "SIPORTO v2" : r.sumber === "impor" ? "Data lama" : "Data lama (nilai mhs)" }))); })
          : h("tr", null, h("td", { colspan: 7, class: "muted center", text: adm() ? "Tidak ada portofolio." : "Belum ada portofolio untuk mata kuliah yang Anda ampu." }))))), pager(xs.length, stPorto.page, gambar));
    };
    gambar();
    tampil(pageHead("Portofolio mata kuliah", "Portofolio kelas", adm() ? "Seluruh portofolio kelas (data lama dan SIPORTO v2). Klik baris untuk detail, unduh DOCX, atau ganti nilai."
      : "Portofolio kelas mata kuliah yang Anda ampu (data lama dan SIPORTO v2). Klik baris untuk detail, unduh DOCX, atau ganti nilai."),
      h("div", { class: "filters card" },
        fSel("Semester", [["", "Semua semester"], ...ref.semester.map((s) => [s.kode, labelSemBulan(s.kode)])], stPorto.sem, (v) => { stPorto.sem = v; stPorto.page.page = 1; halamanPorto(); }),
        fSel("Jenjang", [["", "Semua"], ...JENJANG.map((j) => [j, j])], stPorto.jen, (v) => { stPorto.jen = v; stPorto.page.page = 1; halamanPorto(); }),
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", value: stPorto.cari, placeholder: "MK, kode, atau kode dosen…", on: { input: debounce((e) => { stPorto.cari = e.target.value; stPorto.page.page = 1; gambar(); }, 250) } }))),
      wadah);
  }
  async function halamanPortoDetail(id) {
    renderNav("porto");
    memuat();
    const d = await rpc("porto_detail", { p_id: id });
    const k = kur(d.mk.kurikulum_id);
    const taEv = h("textarea", { class: "input", rows: 5, disabled: !d.boleh_ubah }); taEv.value = d.evaluasi || "";
    const taRe = h("textarea", { class: "input", rows: 5, disabled: !d.boleh_ubah }); taRe.value = d.rencana || "";
    const aksi = [h("button", { class: "btn btn-gold", type: "button", on: { click: (e) => sibuk(e.currentTarget, () => docxPortoMk({ mk: d.mk, kelas: d.kelas, semester: d.semester, dosen: d.dosen, asesmen: d.asesmen, capaian: d.capaian, evaluasi: taEv.value, rencana: taRe.value }), "Menyusun…") } }, svg(IK.unduh, 15), "Unduh DOCX")];
    if (d.boleh_ubah) aksi.push(h("a", { class: "btn btn-outline", href: `#/buat?dari=${d.id}` }, svg(IK.pena, 15), d.sumber === "sistem" ? "Ganti nilai/asesmen" : "Buat ulang di SIPORTO v2"));
    if (d.boleh_hapus) aksi.push(h("button", { class: "btn btn-danger", type: "button", on: { click: async () => {
      if (!(await dialog({ title: "Hapus portofolio?", body: `${d.mk.nama} kelas ${d.kelas} (${d.label_semester}) beserta nilai PI ${d.jumlah_nilai_mhs} mahasiswa akan dihapus permanen.`, ok: "Hapus", danger: true }))) return;
      try { await rpc("hapus_porto", { p_id: d.id }); toast("Portofolio dihapus.", "ok"); location.hash = "#/porto"; } catch (e) { galat(e); } } } }, svg(IK.hapus, 15), "Hapus"));
    const info = h("div", { class: "card" }, h("dl", { class: "kv" },
      h("dt", { text: "Mata kuliah" }), h("dd", { text: `${d.mk.kode} — ${d.mk.nama}${d.mk.sks ? " (" + d.mk.sks + " SKS)" : ""}` }),
      h("dt", { text: "Kurikulum" }), h("dd", { text: k ? k.nama : d.mk.kurikulum_id }),
      h("dt", { text: "Semester · kelas" }), h("dd", { text: `${d.label_semester} · ${d.kelas}` }),
      h("dt", { text: "Dosen pengampu" }), h("dd", { text: namaDosen(d.dosen).join("; ") || "—" }),
      h("dt", { text: "Mahasiswa" }), h("dd", { text: String(d.jumlah_mahasiswa ?? d.jumlah_nilai_mhs) }),
      h("dt", { text: "Sumber" }), h("dd", { text: d.sumber === "sistem" ? `SIPORTO v2 · ${d.pembuat || "-"} · ${tglIndo(d.updated_at)}${d.versi > 1 ? " · versi " + d.versi : ""}` : d.sumber === "impor" ? "Data lama (spreadsheet Portofolio Prodi)" : "Data lama — capaian kelas dihitung dari rerata nilai mahasiswa (tidak ada di sheet Portofolio Prodi)" })));
    const bagAs = (d.asesmen || []).length ? h("div", { class: "card" }, h("h2", { text: "Rencana asesmen" }), h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
      h("thead", null, h("tr", null, ["#", "CPMK", "Tipe", "Deskripsi", "Bobot %", "Maks", "CPL", "PI"].map((t) => h("th", { text: t })))),
      h("tbody", null, d.asesmen.map((a) => h("tr", null, [a.urutan, a.cpmk, a.tipe, a.deskripsi, fmt2(a.bobot), a.maks, a.cpl, a.pi].map((x) => h("td", { text: x })))))))) : null;
    let bagMhs = null;
    if (d.mahasiswa && d.mahasiswa.length) {
      const pis = [...new Set(d.mahasiswa.flatMap((m) => Object.keys(m.pi || {})))].sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
      bagMhs = h("details", { class: "card det" }, h("summary", null, h("b", { text: `Capaian PI per mahasiswa (${d.mahasiswa.length})` }), h("span", { class: "muted small", text: " — hanya terlihat oleh pengampu & admin" })),
        h("div", { class: "actions end" }, h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => unduhCsv(`pi_mahasiswa_${d.mk.kode}_${d.kelas}_${d.semester}.csv`,
          [["NIM", "Nama", ...pis].map(csvEsc).join(","), ...d.mahasiswa.map((m) => [m.nim, m.nama, ...pis.map((p) => m.pi[p] ?? "")].map(csvEsc).join(","))]) } }, svg(IK.unduh, 14), "CSV")),
        h("div", { class: "table-wrap tinggi" }, h("table", { class: "data compact" }, h("thead", null, h("tr", null, h("th", { text: "NIM" }), h("th", { text: "Nama" }), pis.map((p) => h("th", { class: "num", text: p })))),
          h("tbody", null, d.mahasiswa.map((m) => h("tr", null, h("td", { class: "mono nowrap", text: m.nim }), h("td", { text: m.nama }), pis.map((p) => h("td", { class: "num" }, heat(n2(m.pi[p]))))))))));
    }
    const narasi = h("div", { class: "card" }, h("h2", { text: "Evaluasi & rencana pengembangan" }),
      h("div", { class: "field" }, h("label", { text: "A. Evaluasi hasil pembelajaran" }), taEv), h("div", { class: "field" }, h("label", { text: "B. Rencana pengembangan" }), taRe),
      d.boleh_ubah ? h("div", { class: "actions end" }, h("button", { class: "btn btn-primary", type: "button", on: { click: (e) => sibuk(e.currentTarget, async () => {
        try { await rpc("simpan_narasi", { p_id: d.id, p_evaluasi: taEv.value, p_rencana: taRe.value }); toast("Tersimpan.", "ok"); } catch (er) { galat(er); } }) } }, svg(IK.simpan, 15), "Simpan teks")) : null);
    tampil(h("a", { class: "back", href: "#/porto", text: "← Portofolio kelas" }),
      pageHead(`Portofolio kelas · ${d.label_semester}`, `${d.mk.nama} — kelas ${d.kelas}`, null, ...aksi),
      info, blokHasil(d.capaian, d.mk.kurikulum_id), bagAs, bagMhs, narasi);
  }

  /* ================================================================ PORTOFOLIO PRODI (rekap) */
  const stProdi = { jen: "S1", tahun: null, per: "", lensa: "", data: null };
  const tahunPilihan = () => { const ys = new Set(ref.semester.map((s) => Number(s.kode.slice(0, 4)))); ys.add(Number(me.semester_aktif.slice(0, 4))); return [...ys].sort((a, b) => b - a); };
  const opsiLensa = (jen) => kurJenjang(jen).map((k) => [k.id, `${k.nama} (CPL ${k.cpl.map((c) => c.kode).join("")})`]);
  async function halamanProdi() {
    renderNav("prodi");
    stProdi.tahun = stProdi.tahun || Number((ref.semester.find((s) => s.kode < me.semester_aktif) || { kode: me.semester_aktif }).kode.slice(0, 4));
    const wadah = h("div");
    const muat = async () => {
      ganti(wadah, h("div", { class: "loading-screen kecil" }, h("span", { class: "spinner" }), h("p", { text: "Menghitung rekap…" })));
      try { stProdi.data = await rpc("rekap_prodi", { p_jenjang: stProdi.jen, p_tahun: stProdi.tahun, p_lensa: stProdi.lensa || null, p_semester: stProdi.per ? `${stProdi.tahun}-${stProdi.per}` : null }); } catch (e) { galat(e); ganti(wadah); return; }
      gambarRekap(wadah);
    };
    tampil(pageHead("Portofolio program studi", "Rekapitulasi capaian CPL & PI", "Rerata capaian kelas (tiap kelas berbobot sama) per tahun akademik (Gasal + Genap) atau per semester. Genap berlangsung Jan–Jul tahun berikutnya (Genap 2025/2026 = Jan–Jul 2026). Dasar penyusunan portofolio prodi."),
      h("div", { class: "filters card" },
        fSel("Jenjang", JENJANG.map((j) => [j, `${j} · ${NAMA_PRODI[j]}`]), stProdi.jen, (v) => { stProdi.jen = v; stProdi.lensa = ""; halamanProdi(); }),
        fSel("Tahun akademik", tahunPilihan().map((y) => [y, `${y}/${y + 1}`]), stProdi.tahun, (v) => { stProdi.tahun = Number(v); halamanProdi(); }),
        fSel("Periode", [["", `Setahun (Gasal + Genap)`], ["1", `Gasal ${stProdi.tahun}/${stProdi.tahun + 1} (Agu–Des ${stProdi.tahun})`], ["2", `Genap ${stProdi.tahun}/${stProdi.tahun + 1} (Jan–Jul ${stProdi.tahun + 1})`]], stProdi.per, (v) => { stProdi.per = v; muat(); }),
        fSel("Lensa kurikulum", [["", "Otomatis (kurikulum terbaru tahun itu)"], ...opsiLensa(stProdi.jen)], stProdi.lensa, (v) => { stProdi.lensa = v; muat(); })),
      wadah);
    muat();
  }
  function gambarRekap(wadah) {
    const d = stProdi.data, k = kur(d.lensa);
    if (!d.rows.length) { ganti(wadah, h("div", { class: "empty" }, h("h2", { text: "Belum ada portofolio" }), h("p", { class: "muted", text: `Tidak ada portofolio kelas ${d.jenjang} pada ${d.semester ? "semester" : "tahun akademik"} ${d.label}.` }))); return; }
    const cplLbl = k.cpl.map((c) => ({ k: c.kode, l: c.kode, judul: `CPL ${c.kode}${c.deskripsi ? " — " + c.deskripsi.slice(0, 80) : ""}` }));
    const rad = radar(cplLbl, [{ l: "Rerata capaian", c: "#2f74e6", nilai: d.rata.cpl }]);
    const bar = grafikNilai(k.pi.map((p) => ({ k: p.kode, l: p.kode, judul: `PI ${p.kode}` })), [{ k: "v", l: "Rerata PI", c: "#15803d" }], (kk) => (d.rata.pi[kk] ?? null), { tampilAngka: false });
    const tbl = (jenis, kodes) => {
      const st = { page: 1, size: 20 }, box = h("div");
      const gm = () => ganti(box, h("div", { class: "table-wrap" }, h("table", { class: "data compact sticky1" },
        h("thead", null, h("tr", null, h("th", { text: "Mata kuliah" }), h("th", { text: "Kelas" }), h("th", { text: "Smt" }), kodes.map((x) => h("th", { class: "num", text: x })))),
        h("tbody", null, potong(d.rows, st).map((r) => h("tr", null, h("td", null, h("b", { text: r.nama }), r.kurikulum_id !== d.lensa ? h("span", { class: "badge dim", title: "Dikonversi lewat padanan PI", text: r.kurikulum_id }) : null,
          r.sumber === "impor_mhs" ? h("span", { class: "badge warn", title: "Capaian kelas dihitung dari rerata nilai mahasiswa (baris prodi lama tidak ada)", text: "dari nilai mhs" }) : null,
          r.curiga ? h("span", { class: "badge bad", title: "Ada nilai PI mahasiswa di luar 0–100 di kelas ini (Kelola → Nilai > 100)", text: `⚠ ${r.curiga} nilai > 100` }) : null),
          h("td", { text: r.kelas }), h("td", { class: "nowrap", title: labelSemBulan(r.semester), text: r.semester.endsWith("1") ? "Gasal" : "Genap" }), kodes.map((x) => h("td", { class: "num" }, r[jenis][x] !== undefined ? heat(n2(r[jenis][x])) : ""))))),
        h("tfoot", null, h("tr", null, h("td", { colspan: 3, text: "Rerata capaian" }), kodes.map((x) => h("td", { class: "num" }, heat(n2(d.rata[jenis][x])))))))), pager(d.rows.length, st, gm));
      gm(); return box;
    };
    const ringkas = h("div", { class: "stats" }, stat("Kelas", angka(d.rows.length), `${d.jenjang} · ${d.label}`),
      stat("CPL di bawah standar", angka(k.cpl.filter((c) => d.rata.cpl[c.kode] !== undefined && d.rata.cpl[c.kode] < stdr()).length), `dari ${k.cpl.length} CPL`, "var(--red-600)"),
      stat("PI di bawah standar", angka(k.pi.filter((p) => d.rata.pi[p.kode] !== undefined && d.rata.pi[p.kode] < stdr()).length), `dari ${k.pi.length} PI`, "var(--gold-500)"),
      stat("Lensa kurikulum", d.lensa, d.n_konversi ? `${d.n_konversi} kelas dikonversi` : "tanpa konversi", "#7c3aed"));
    const narasi = { analisis: "", rencana: "", kesimpulan: "" };
    const ta = {}; ["analisis", "rencana", "kesimpulan"].forEach((x) => { ta[x] = h("textarea", { class: "input", rows: 4, on: { input: (e) => { narasi[x] = e.target.value; } } }); });
    ganti(wadah, ringkas,
      d.rows.some((r) => r.curiga) ? h("div", { class: "notice warn", text: `${d.rows.filter((r) => r.curiga).length} kelas memuat nilai PI mahasiswa di luar 0–100 (ditandai ⚠). Rekap tetap memakai nilai apa adanya sampai dikoreksi.` }) : null,
      d.n_konversi ? h("div", { class: "notice info", text: `${d.n_konversi} kelas berasal dari kurikulum lain dan dikonversi ke CPL/PI ${d.lensa} memakai padanan PI (Kelola → Kurikulum).` }) : null,
      h("div", { class: "grid-2" }, h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: "Rekapitulasi capaian CPL" }), btnPng(rad, `CPL_${d.jenjang}_${d.label.replace(/[\s/]+/g, "_")}`)), rad,
        h("table", { class: "data compact" }, h("tbody", null, k.cpl.map((c) => h("tr", null, h("td", { class: "nowrap", text: "CPL " + c.kode }), h("td", { class: "small", text: c.deskripsi || "" }), h("td", { class: "num" }, heat(n2(d.rata.cpl[c.kode])))))))),
        h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: "Rekapitulasi capaian PI" }), btnPng(bar, `PI_${d.jenjang}_${d.label.replace(/[\s/]+/g, "_")}`)), bar)),
      sectionHead("Capaian CPL per kelas"), tbl("cpl", k.cpl.map((c) => c.kode)),
      sectionHead("Capaian PI per kelas"), tbl("pi", k.pi.map((p) => p.kode)),
      h("div", { class: "card" }, h("h2", { text: "Narasi portofolio prodi (untuk DOCX)" }),
        h("div", { class: "field" }, h("label", { text: "C. Analisis" }), ta.analisis), h("div", { class: "field" }, h("label", { text: "D. Rencana tindak lanjut" }), ta.rencana),
        h("div", { class: "field" }, h("label", { text: "E. Kesimpulan" }), ta.kesimpulan),
        h("div", { class: "actions end" },
          h("button", { class: "btn btn-outline", type: "button", on: { click: (e) => sibuk(e.currentTarget, () => aiProdi(d, k, narasi, ta), "Gemini sedang menyusun…") } }, svg(IK.ai, 15), "Draf dengan Gemini (opsional)"),
          h("button", { class: "btn btn-gold", type: "button", on: { click: (e) => sibuk(e.currentTarget, () => docxProdi(d, k, rad, bar, narasi), "Menyusun…") } }, svg(IK.unduh, 15), "Unduh portofolio prodi (DOCX)"))));
  }
  async function aiProdi(d, k, narasi, ta) {
    let key = null; try { key = localStorage.getItem("gemini_api_key"); } catch (_) { /* abaikan */ }
    if (!key && window.Swal) { const { value } = await swalFire({ title: "API key Gemini", html: "Masukkan API key dari Google AI Studio.<br><small>Disimpan hanya di browser ini.</small>", input: "password", showCancelButton: true }); if (!value) return; key = value.trim(); try { localStorage.setItem("gemini_api_key", key); } catch (_) { /* abaikan */ } }
    if (!key) return;
    if (!(await dialog({ title: "Gunakan Gemini?", body: "AI dapat keliru — hasilnya hanya draf yang wajib Anda periksa. Yang dikirim: deskripsi & rerata CPL prodi (tanpa data mahasiswa).", ok: "Lanjutkan" }))) return;
    const ctx = k.cpl.map((c) => `CPL ${c.kode} (${c.deskripsi || "-"}): ${d.rata.cpl[c.kode] ?? "-"}`).join("\n");
    const prompt = `Anda pakar penjaminan mutu & kurikulum OBE Teknik Geodesi/Geomatika. Program studi ${NAMA_PRODI[d.jenjang]}, ${d.semester ? "semester" : "tahun akademik"} ${d.label}, standar ${stdr()}.\nRerata capaian CPL:\n${ctx}\n\nSusun: (1) analisis capaian (CPL kuat & lemah, penyebab), (2) rencana tindak lanjut konkret, (3) kesimpulan singkat. KEMBALIKAN HANYA JSON {"analisis":"...","rencana":"...","kesimpulan":"..."}`;
    try {
      const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent?key=${encodeURIComponent(key)}`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ contents: [{ parts: [{ text: prompt }] }], generationConfig: { temperature: 0.3 } }) });
      const j = await res.json(); if (!res.ok) throw new Error((j.error && j.error.message) || "Gagal menghubungi Gemini.");
      const o = JSON.parse(j.candidates[0].content.parts[0].text.replace(/```json|```/g, "").trim());
      ["analisis", "rencana", "kesimpulan"].forEach((x) => { narasi[x] = o[x] || ""; ta[x].value = narasi[x]; });
      toast("Draf tersusun — periksa sebelum diunduh.", "ok");
    } catch (e) { swal({ icon: "error", title: "Gagal", text: e.message }); }
  }
  async function docxProdi(d, k, rad, bar, narasi) {
    const D = await siapDocx();
    const { Document, Packer, Paragraph, TextRun, Table, TableRow, TableCell, WidthType, AlignmentType, ImageRun } = D;
    const sel = (t, head = false, tengah = false) => new TableCell({ shading: head ? { fill: "F0F0F0" } : undefined, margins: { top: 80, bottom: 80, left: 100, right: 100 }, children: [new Paragraph({ alignment: tengah ? AlignmentType.CENTER : AlignmentType.LEFT, children: [new TextRun({ text: String(t ?? ""), bold: head })] })] });
    const p = (t, o = {}) => new Paragraph(Object.assign({ children: [new TextRun(Object.assign({ text: t }, o.run || {}))] }, o.para || {}));
    const img = async (wrap, lebar) => { const g = await svgKePng(wrap.querySelector("svg"), 1400); return new Paragraph({ alignment: AlignmentType.CENTER, children: [new ImageRun({ data: g.buf, transformation: { width: lebar, height: Math.round((lebar * g.h) / g.w) } })] }); };
    const logo = await logoBuf();
    const para = (t) => String(t || "-").split(/\n+/).filter((x) => x.trim()).map((x) => p(x, { para: { alignment: AlignmentType.JUSTIFIED } }));
    const tingkat = { S1: "Sarjana", S2: "Magister", S3: "Doktor" }[d.jenjang];
    const ch = [
      p("PORTOFOLIO PROGRAM STUDI", { run: { bold: true, size: 40 }, para: { alignment: AlignmentType.CENTER } }),
      p(`Program Studi ${NAMA_PRODI[d.jenjang]} (${SINGKAT_PRODI[d.jenjang]})`, { run: { bold: true, size: 30 }, para: { alignment: AlignmentType.CENTER } }), p(""),
      ...(logo ? [new Paragraph({ alignment: AlignmentType.CENTER, children: [new ImageRun({ data: logo, transformation: { width: 210, height: 210 } })] })] : []), p(""),
      ...["Departemen Teknik Geodesi", "Fakultas Teknik", "Universitas Gadjah Mada", d.semester ? `Semester ${d.label}` : `Tahun Akademik ${d.label}`].map((t) => p(t, { run: { bold: true, size: 28 }, para: { alignment: AlignmentType.CENTER } })),
      p("A. Deskripsi", { run: { bold: true }, para: { pageBreakBefore: true } }),
      p(`Program Studi ${tingkat} ${NAMA_PRODI[d.jenjang].replace(/^(Sarjana|Magister|Doktor) /, "")} memiliki ${k.cpl.length} Capaian Pembelajaran Lulusan (CPL/SO) dengan ${k.pi.length} Performance Indicator (PI) pada ${k.nama}. Portofolio ini merangkum capaian ${d.rows.length} kelas pada ${d.semester ? "semester" : "tahun akademik"} ${d.label}; capaian prodi adalah rerata capaian kelas.`, { para: { alignment: AlignmentType.JUSTIFIED } }),
      p("B. Hasil Asesmen", { run: { bold: true } }), await img(rad, 430), await img(bar, 580),
      new Table({ width: { size: 100, type: WidthType.PERCENTAGE }, rows: [new TableRow({ tableHeader: true, children: ["No", "CPL/SO", "Deskripsi", "Capaian", "Standar"].map((x) => sel(x, true, true)) }),
        ...k.cpl.map((c, i) => new TableRow({ children: [sel(i + 1, false, true), sel(c.kode, false, true), sel(c.deskripsi || ""), sel(fmt2(d.rata.cpl[c.kode]), false, true), sel(stdr(), false, true)] }))] }),
      p(""), p("C. Analisis", { run: { bold: true } }), ...para(narasi.analisis), p("D. Rencana Tindak Lanjut", { run: { bold: true } }), ...para(narasi.rencana),
      p("E. Kesimpulan", { run: { bold: true } }), ...para(narasi.kesimpulan)];
    const doc = new Document({ styles: { default: { document: { run: { font: "Times New Roman", size: 24 }, paragraph: { spacing: { line: 360 } } } } }, sections: [{ properties: { page: { margin: { top: 1440, bottom: 1440, left: 1440, right: 1440 } } }, children: ch }] });
    unduhBlob(await Packer.toBlob(doc), `Portofolio_Prodi_${d.jenjang}_${d.label.replace(/[\s/]+/g, "_")}.docx`);
  }

  /* ================================================================ PORTOFOLIO MAHASISWA */
  const stMhs = { jen: "S1", daftar: null, nim: null, lensa: "", data: null, pilih: new Set(), cari: "", angk: "", page: { page: 1, size: 20 }, lensaEkspor: "" };
  /** Kurikulum bawaan satu angkatan: aturan private.sp_kurikulum_mhs (Kelola → Kurikulum → "Mulai angkatan"); angkatan yang lebih tua
   *  dari semua kurikulum memakai kurikulum tertua. */
  function lensaBawaan(jen, angkatan) {
    const xs = [...kurJenjang(jen)].sort((a, b) => (b.angkatan_mulai || 0) - (a.angkatan_mulai || 0) || b.tahun - a.tahun);
    return xs.find((k) => !k.angkatan_mulai || k.angkatan_mulai <= angkatan) || xs[xs.length - 1];
  }
  async function halamanMahasiswa(param) {
    renderNav("mahasiswa");
    if (param.get("nim") && param.get("nim") !== stMhs.nim) { stMhs.nim = param.get("nim"); stMhs.lensa = ""; }
    memuat();
    if (!stMhs.daftar || stMhs.daftar.jen !== stMhs.jen) stMhs.daftar = { jen: stMhs.jen, rows: await rpc("daftar_mahasiswa", { p_jenjang: stMhs.jen }) };
    const cari = h("input", { class: "input", type: "search", placeholder: "Ketik NIM atau nama…", autocomplete: "off" });
    const saran = h("div", { class: "saran", hidden: true });
    cari.oninput = () => { const c = cari.value.trim().toLowerCase(); if (c.length < 2) { saran.hidden = true; return; }
      const xs = stMhs.daftar.rows.filter((m) => m.nim.toLowerCase().includes(c) || m.nama.toLowerCase().includes(c)).slice(0, 12);
      ganti(saran, xs.map((m) => h("button", { type: "button", class: "pilih-item", on: { click: () => { saran.hidden = true; stMhs.nim = m.nim; stMhs.lensa = ""; muatMhs(); } } }, h("b", { text: m.nim }), h("small", { text: `${m.nama} · ${m.mk} kelas` }))));
      saran.hidden = !xs.length; };
    cari.addEventListener("blur", () => setTimeout(() => { saran.hidden = true; }, 200));
    const wadah = h("div"), wadahEkspor = h("div");
    async function muatMhs() {
      ganti(wadah, h("div", { class: "loading-screen kecil" }, h("span", { class: "spinner" }), h("p", { text: "Memuat portofolio mahasiswa…" })));
      const r = stMhs.daftar.rows.find((x) => x.nim === stMhs.nim);
      try { stMhs.data = await rpc("portofolio_mahasiswa", { p_nim: stMhs.nim, p_lensa: stMhs.lensa || (r ? lensaBawaan(stMhs.jen, r.angkatan).id : null) }); } catch (e) { galat(e); ganti(wadah); return; }
      gambarMhs(wadah, muatMhs);
    }
    tampil(pageHead("Portofolio mahasiswa", "Capaian individu mahasiswa", "PI per mata kuliah, CPL (rerata gabungan nilai PI), dan dominasi Body of Knowledge. Termasuk nilai PI skripsi/tesis dari SIPINTAS."),
      h("div", { class: "filters card" },
        fSel("Jenjang", JENJANG.map((j) => [j, `${j} · ${NAMA_PRODI[j]}`]), stMhs.jen, (v) => { stMhs.jen = v; stMhs.nim = null; stMhs.data = null; stMhs.pilih.clear(); halamanMahasiswa(new URLSearchParams()); }),
        h("div", { class: "field grow cari-wrap" }, h("label", { text: `Cari mahasiswa (${angka(stMhs.daftar.rows.length)} mahasiswa ${stMhs.jen})` }), cari, saran)),
      wadah, wadahEkspor);
    gambarEkspor(wadahEkspor);
    if (stMhs.nim) muatMhs();
  }
  /** Hitungan portofolio satu mahasiswa dari hasil rpc portofolio_mahasiswa — dipakai halaman, PDF satuan, dan ZIP. */
  function hitungMhs(d) {
    const k = kur(d.lensa);
    const rows = d.rows.filter((r) => Object.keys(r.pi || {}).length);   // baris tanpa PI padanan dilaporkan lewat tanpa_padanan
    // PI: rerata per PI atas baris MK yang terisi
    const rataPi = {}; k.pi.forEach(({ kode: p }) => { const v = rows.map((r) => r.pi[p]).filter((x) => x !== undefined && x !== null).map(Number); if (v.length) rataPi[p] = v.reduce((a, b) => a + b, 0) / v.length; });
    // CPL: rerata gabungan seluruh nilai PI milik CPL tsb (rumus rekapMahasiswa.js lama)
    const cplDari = (rs) => { const o = {}; k.cpl.forEach((c) => { const v = []; rs.forEach((r) => k.pi.filter((p) => p.cpl === c.kode).forEach((p) => { if (r.pi[p.kode] !== undefined && r.pi[p.kode] !== null) v.push(Number(r.pi[p.kode])); })); if (v.length) o[c.kode] = v.reduce((a, b) => a + b, 0) / v.length; }); return o; };
    // BoK: Σ (rerata PI di MK × SKS × bobot%)
    const bokMk = new Map(); (d.bok || []).forEach((b) => { if (!bokMk.has(b.mk_id)) bokMk.set(b.mk_id, []); bokMk.get(b.mk_id).push(b); });
    const bok = {};
    rows.forEach((r) => { const v = Object.values(r.pi).map(Number); if (!v.length) return; const base = (v.reduce((a, b) => a + b, 0) / v.length) * (Number(r.sks) || 0);
      (bokMk.get(r.mk_id) || []).forEach((b) => { bok[b.bidang] = bok[b.bidang] || {}; bok[b.bidang][b.sub] = (bok[b.bidang][b.sub] || 0) + base * (Number(b.bobot) / 100); }); });
    return { k, rows, rataPi, rataCpl: cplDari(rows), cplDari, bok };
  }
  function gambarMhs(wadah, muatUlang) {
    const d = stMhs.data, t = hitungMhs(d), { k, rows, rataPi, rataCpl, cplDari, bok } = t, piK = k.pi.map((p) => p.kode);
    if (!rows.length) { ganti(wadah, h("div", { class: "empty" }, h("h2", { text: d.mahasiswa.nama }), h("p", { class: "muted", text: "Belum ada nilai PI untuk mahasiswa ini." }))); return; }
    const rad = radar(k.cpl.map((c) => ({ k: c.kode, l: c.kode, judul: `CPL ${c.kode}` })), [{ l: "CPL mahasiswa", c: "#1565c0", nilai: rataCpl }]);
    const bar = grafikNilai(k.pi.map((p) => ({ k: p.kode, l: p.kode })), [{ k: "v", l: "PI", c: "#3f51b5" }], (kk) => (rataPi[kk] ?? null), { tampilAngka: false });
    const tabelNilai = (kodes, ambil, foot) => h("div", { class: "table-wrap tinggi" }, h("table", { class: "data compact sticky1" },
      h("thead", null, h("tr", null, h("th", { text: "Mata kuliah" }), h("th", { text: "Kelas" }), h("th", { text: "Semester" }), kodes.map((x) => h("th", { class: "num", text: x })))),
      h("tbody", null, rows.map((r) => { const v = ambil(r); return h("tr", null, h("td", null, h("b", { text: r.nama }), r.sumber === "sipintas" ? h("span", { class: "badge ok", text: "SIPINTAS" }) : null,
        r.kurikulum_id !== d.lensa ? h("span", { class: "badge dim", text: r.kurikulum_id }) : null), h("td", { text: r.kelas }), h("td", { class: "nowrap", text: labelSem(r.semester) }),
        kodes.map((x) => h("td", { class: "num" }, v[x] !== undefined && v[x] !== null ? heat(n2(v[x])) : ""))); })),
      h("tfoot", null, h("tr", null, h("td", { colspan: 3, text: "Rata-rata" }), kodes.map((x) => h("td", { class: "num" }, foot[x] !== undefined ? heat(n2(foot[x])) : ""))))));
    const bokBox = h("div", { class: "bok-box" });
    gambarBok(bokBox, bok);
    ganti(wadah,
      h("div", { class: "card mhs-head" }, h("div", null, h("div", { class: "eyebrow", text: `${d.mahasiswa.jenjang || stMhs.jen} · angkatan ${d.mahasiswa.angkatan || "-"}` }), h("h2", { text: d.mahasiswa.nama }), h("div", { class: "mono", text: d.mahasiswa.nim })),
        h("div", { class: "actions" }, fSel("Lensa kurikulum", opsiLensa(stMhs.jen), d.lensa, (v) => { stMhs.lensa = v; muatUlang(); }),
          h("button", { class: "btn btn-gold", type: "button", on: { click: (e) => sibuk(e.currentTarget, () => pdfMhs(d, t), "Menyusun…") } }, svg(IK.unduh, 15), "Unduh PDF"))),
      rows.some((r) => Object.values(r.pi).some(curiga)) ? h("div", { class: "notice warn", text: `${rows.reduce((n, r) => n + Object.values(r.pi).filter(curiga).length, 0)} nilai PI di luar 0–100 (ditandai ⚠) — perlu dihitung ulang/dikoreksi admin.` }) : null,
      d.tanpa_padanan ? h("div", { class: "notice warn", text: `${d.tanpa_padanan} nilai PI tidak punya padanan di ${d.lensa} sehingga tidak ikut dihitung.` }) : null,
      h("div", { class: "stats" }, stat("Mata kuliah", angka(rows.length), "dengan nilai PI"), stat("Rerata CPL", fmt2(Object.values(rataCpl).length ? Object.values(rataCpl).reduce((a, b) => a + b, 0) / Object.values(rataCpl).length : null), `lensa ${d.lensa}`, "#1565c0"),
        stat("CPL di bawah standar", angka(Object.values(rataCpl).filter((v) => v < stdr()).length), `dari ${Object.keys(rataCpl).length} CPL terukur`, "var(--red-600)")),
      h("div", { class: "grid-2" }, h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: "Capaian CPL mahasiswa" }), btnPng(rad, `CPL_${d.mahasiswa.nim.replace(/\//g, "_")}`)), rad),
        h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: "Capaian PI mahasiswa" }), btnPng(bar, `PI_${d.mahasiswa.nim.replace(/\//g, "_")}`)), bar)),
      sectionHead("Capaian CPL per mata kuliah"), tabelNilai(k.cpl.map((c) => c.kode), (r) => cplDari([r]), rataCpl),
      sectionHead("Capaian PI per mata kuliah"), tabelNilai(piK, (r) => r.pi, rataPi),
      sectionHead("Body of Knowledge (BoK) dominan"), h("div", { class: "card" }, h("p", { class: "muted small", text: "Akumulasi rerata nilai PI × SKS × bobot BoK mata kuliah. Gelembung besar = bidang yang paling dikuasai." }), bokBox));
  }
  async function gambarBok(box, bok) {
    const bidang = Object.keys(bok);
    if (!bidang.length) { ganti(box, h("p", { class: "muted", text: "Belum ada pemetaan BoK untuk mata kuliah mahasiswa ini." })); return; }
    try { await muatSkrip("js/vendor/d3-hierarchy-3.1.2.min.js"); } catch (e) { ganti(box, h("p", { class: "muted", text: "Pustaka BoK gagal dimuat." })); return; }
    const W = 720, root = window.d3.hierarchy({ name: "BoK", children: bidang.map((b) => ({ name: b, children: Object.entries(bok[b]).filter(([, v]) => v > 0).map(([sub, v]) => ({ name: sub, value: v })) })) })
      .sum((x) => x.value || 0).sort((a, b) => b.value - a.value);
    window.d3.pack().size([W, W]).padding(8)(root);
    const el = s("svg", { viewBox: `0 0 ${W} ${W}`, class: "bok", role: "img", "aria-label": "Body of Knowledge", "font-family": "Plus Jakarta Sans, Arial, sans-serif" });
    el.append(s("rect", { x: 0, y: 0, width: W, height: W, fill: "#fff" }));
    const warna = new Map(bidang.map((b, i) => [b, WARNA[i % WARNA.length]]));
    root.descendants().forEach((n) => {
      if (n.depth === 0) { el.append(s("circle", { cx: n.x, cy: n.y, r: n.r, fill: "#f8fafc", stroke: "#e5e9f0" })); return; }
      const c = warna.get(n.depth === 1 ? n.data.name : n.parent.data.name);
      const lingk = s("circle", { cx: n.x, cy: n.y, r: n.r, fill: c, "fill-opacity": n.depth === 1 ? 0.12 : 0.75, stroke: c });
      pasangTip(lingk, () => isiTip(n.depth === 1 ? n.data.name : `${n.parent.data.name} › ${n.data.name}`, [{ l: "Poin", v: angka(n.value, 1), c }], `${persen(n.value, root.value)} dari total`));
      el.append(lingk);
      if (n.depth === 2 && n.r > 16) el.append(s("text", { x: n.x, y: n.y + 4, "text-anchor": "middle", "font-size": Math.min(n.r / 3.4, 12), fill: "#fff", "font-weight": 700, "pointer-events": "none" }, n.data.name.length > 16 ? n.data.name.slice(0, 14) + "…" : n.data.name));
      if (n.depth === 1) el.append(s("text", { x: n.x, y: n.y - n.r + 16, "text-anchor": "middle", "font-size": 13, fill: c, "font-weight": 800, "pointer-events": "none" }, n.data.name));
    });
    const daftar = bidang.map((b) => [b, Object.values(bok[b]).reduce((x, y) => x + y, 0)]).sort((a, b) => b[1] - a[1]);
    ganti(box, h("div", { class: "bok-grid" }, el, h("div", null, h("h4", { text: "Peringkat bidang" }), barList(daftar.map(([b, v]) => ({ l: b, parts: [{ v: Math.round(v), c: warna.get(b) }] }))))));
  }
  async function muatPdf() {
    for (const src of ["js/vendor/jspdf-2.5.1.umd.min.js", "js/vendor/jspdf.plugin.autotable-3.5.25.min.js", "js/vendor/d3-hierarchy-3.1.2.min.js", "js/pdf-mahasiswa.js"]) await muatSkrip(src);
    return window.SiportoPdf;
  }
  /** Dokumen PDF (jsPDF) satu mahasiswa, format template_portofolio_mahasiswa.docx — digambar js/pdf-mahasiswa.js. t = hitungMhs(d). */
  async function susunPdf(d, { k, rataPi, rataCpl, bok }) {
    const S = await muatPdf(), m = d.mahasiswa;
    return S.mahasiswa({ nim: m.nim, nama: m.nama, jenjang: m.jenjang || k.jenjang, kurikulum: `${k.nama} (${k.id})`, standar: stdr(), bok,
      cpl: k.cpl.map((c) => ({ kode: c.kode, deskripsi: c.deskripsi, nilai: n2(rataCpl[c.kode]) })), pi: k.pi.map((p) => ({ kode: p.kode, nilai: n2(rataPi[p.kode]) })) });
  }
  async function pdfMhs(d, t) {
    try { (await susunPdf(d, t)).save(window.SiportoPdf.namaBerkas(d.mahasiswa.nim)); } catch (e) { galat(e); }
  }

  /* ----------------------------------------------------------- PDF banyak mahasiswa (ZIP) */
  const jeda = (ms) => new Promise((ok) => setTimeout(ok, ms));
  /** Coba sampai 3 kali untuk gangguan jaringan sesaat; penolakan dari database (punya kode) tidak diulang. */
  async function ulangi(fn) {
    for (let n = 0; ; n++) { try { return await fn(); } catch (e) { if (n === 2 || e.code) throw e; await jeda(n ? 2000 : 600); } }
  }
  /** Jendela kemajuan; hanya bisa ditutup dengan Batalkan. Kembali: { batal, maju(), teks(t), tutup() }. */
  function kemajuan(judul, total) {
    const dlg = $("#dialog"), bar = h("progress", { max: total, value: 0, "aria-label": judul }), ket = h("p", { class: "muted", text: `0 dari ${angka(total)} mahasiswa` });
    const btn = h("button", { class: "btn btn-outline", type: "button", text: "Batalkan" });
    const jaga = (e) => { e.preventDefault(); e.returnValue = ""; };          // tab ditutup saat proses → browser bertanya dulu
    const st = { batal: false, maju() { bar.value += 1; ket.textContent = `${angka(bar.value)} dari ${angka(total)} mahasiswa`; }, teks(x) { ket.textContent = x; },
      tutup() { window.removeEventListener("beforeunload", jaga); if (dlg.open) dlg.close(); } };
    const batalkan = () => { st.batal = true; btn.disabled = true; btn.textContent = "Membatalkan…"; };
    btn.onclick = batalkan; dlg.oncancel = (e) => { e.preventDefault(); batalkan(); };
    window.addEventListener("beforeunload", jaga);
    dlg.replaceChildren(h("div", { class: "dlg-body kemajuan" }, h("h2", { text: judul }), bar, ket, h("p", { class: "muted small", text: "Biarkan halaman ini terbuka sampai ZIP terunduh." })), h("div", { class: "dlg-foot" }, btn));
    dlg.showModal();
    return st;
  }
  /** Unduh PDF mahasiswa `rs` (baris daftar_mahasiswa) dalam satu ZIP. lensa "" → kurikulum bawaan tiap mahasiswa.
   *  Kembali: NIM yang gagal (untuk dicoba lagi), atau null bila dibatalkan/tidak jadi. */
  async function zipMhs(rs, lensa) {
    const prog = kemajuan("Menyusun PDF portofolio", rs.length), jadi = [], kosong = [], gagal = [];
    try {
      await muatPdf(); await muatSkrip("js/vendor/pizzip-3.1.5.min.js");
      let i = 0;
      await Promise.all(Array.from({ length: 5 }, async () => {               // 5 permintaan data berjalan bersamaan
        while (i < rs.length && !prog.batal) {
          const r = rs[i++];
          try {
            const d = await ulangi(() => rpc("portofolio_mahasiswa", { p_nim: r.nim, p_lensa: lensa || lensaBawaan(stMhs.jen, r.angkatan).id })), t = hitungMhs(d);
            if (t.rows.length) jadi.push({ r, lensa: d.lensa, isi: (await susunPdf(d, t)).output("arraybuffer") }); else kosong.push(r);
          } catch (e) { gagal.push(r); if (gagal.length >= 10 && !jadi.length) throw e; }   // semuanya gagal → jangan diteruskan
          prog.maju();
        }
      }));
      if (prog.batal) { toast("Dibatalkan. Tidak ada berkas yang diunduh."); return null; }
      if (!jadi.length) { prog.tutup(); swal({ icon: "warning", title: "Tidak ada PDF yang dibuat", text: gagal.length ? "Data mahasiswa gagal dimuat. Periksa koneksi internet lalu coba lagi." : "Mahasiswa terpilih belum punya nilai PI pada kurikulum ini." }); return gagal.map((r) => r.nim); }
      prog.teks("Mengemas ZIP…"); await jeda(30);
      const angkatan = [...new Set(jadi.map((x) => x.r.angkatan))], kurikulum = [...new Set(jadi.map((x) => x.lensa))];
      // NIU ganda (NIM salah ketik): nama biasa untuk NIM dengan kelas terbanyak, sisanya ditambah NIM supaya tidak saling menimpa
      const dipakai = new Map(), ganda = [];
      jadi.sort((a, b) => b.r.mk - a.r.mk || a.r.nim.localeCompare(b.r.nim)).forEach((x) => {
        x.nama = window.SiportoPdf.namaBerkas(x.r.nim);
        if (dipakai.has(x.nama)) { ganda.push(`${dipakai.get(x.nama)} dan ${x.r.nim}`); x.nama = x.nama.replace(/\.pdf$/, `_NIM_${x.r.nim.replace(/\//g, "-")}.pdf`); } else dipakai.set(x.nama, x.r.nim);
      });
      const zip = new window.PizZip();
      jadi.sort((a, b) => a.r.angkatan - b.r.angkatan || a.nama.localeCompare(b.nama)).forEach((x) => zip.file((angkatan.length > 1 ? `Angkatan_${x.r.angkatan}/` : "") + x.nama, x.isi));
      const blob = zip.generate({ type: "blob", mimeType: "application/zip" });   // tanpa kompresi ulang: isi PDF sudah dikompres
      const nama = ["Portofolio_Mahasiswa", stMhs.jen, angkatan.length === 1 ? `Angkatan_${angkatan[0]}` : null, kurikulum.length === 1 ? "K" + kur(kurikulum[0]).tahun : null].filter(Boolean).join("_") + ".zip";
      unduhBlob(blob, nama);
      prog.tutup();   // sebelum swal(): dialog SweetAlert menempel pada <dialog> yang terbuka dan akan ikut tertutup
      const berkas = `${nama} (${angka(blob.size / 1048576, 1)} MB)`;
      const daftar = (judul, xs, ket) => (xs.length ? h("div", null, h("b", { text: judul }), h("ul", null, xs.slice(0, 10).map((x) => h("li", { text: x })), xs.length > 10 ? h("li", { text: `dan ${angka(xs.length - 10)} lainnya` }) : null), h("p", { class: "muted small", text: ket })) : null);
      const orang = (r) => `${r.nim} · ${r.nama}`;
      if (!gagal.length && !kosong.length && !ganda.length) toast(`${angka(jadi.length)} PDF diunduh: ${berkas}`, "ok");
      else swal({ icon: gagal.length ? "warning" : "success", title: `${angka(jadi.length)} PDF diunduh${gagal.length ? `, ${angka(gagal.length)} gagal` : ""}`,
        html: h("div", { class: "zip-ringkas" }, h("p", { text: berkas }),
          daftar(`${angka(gagal.length)} gagal dimuat`, gagal.map(orang), "Tetap terpilih di daftar. Klik Unduh PDF (ZIP) lagi untuk mencoba yang gagal saja."),
          daftar(`${angka(kosong.length)} dilewati (tanpa nilai PI pada kurikulum ini)`, kosong.map(orang), "Tidak ada PDF untuk mahasiswa ini."),
          daftar("NIU ganda", ganda, "Satu mahasiswa tercatat dengan dua NIM. PDF yang kelasnya lebih sedikit diberi tambahan NIM pada nama berkasnya.")) });
      return gagal.map((r) => r.nim);
    } catch (e) { prog.batal = true; galat(e); return null; } finally { prog.tutup(); }
  }
  /** Panel unduh banyak mahasiswa: PDF (ZIP) atau CPL (CSV). */
  function gambarEkspor(wadah) {
    const rows = stMhs.daftar.rows;
    const angks = [...new Set(rows.map((r) => r.angkatan))].sort((a, b) => b - a);
    const box = h("div"), pilihan = h("div", { class: "pilih-info", role: "status" });
    const saring = () => rows.filter((r) => (!stMhs.angk || String(r.angkatan) === stMhs.angk) && (!stMhs.cari || r.nim.toLowerCase().includes(stMhs.cari) || r.nama.toLowerCase().includes(stMhs.cari)));
    const terpilih = () => rows.filter((r) => stMhs.pilih.has(r.nim));
    const pilih = (xs, ya) => { xs.forEach((r) => (ya ? stMhs.pilih.add(r.nim) : stMhs.pilih.delete(r.nim))); gm(); };
    const info = (xs) => ganti(pilihan, h("span", null, h("b", { text: angka(stMhs.pilih.size) }), " mahasiswa terpilih"),
      h("button", { class: "linkbtn", type: "button", text: `Pilih semua hasil saringan (${angka(xs.length)})`, on: { click: () => pilih(xs, true) } }),
      stMhs.pilih.size ? h("button", { class: "linkbtn", type: "button", text: "Kosongkan", on: { click: () => { stMhs.pilih.clear(); gm(); } } }) : null);
    const gm = () => { const xs = saring(); const pot = potong(xs, stMhs.page); info(xs);
      ganti(box, h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
        h("thead", null, h("tr", null, h("th", null, h("input", { type: "checkbox", "aria-label": "Pilih semua hasil saringan", checked: xs.length && xs.every((r) => stMhs.pilih.has(r.nim)), on: { change: (e) => pilih(xs, e.target.checked) } })),
          ["NIM", "Nama", "Angkatan", "Kelas MK", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, pot.map((r) => h("tr", null, h("td", null, h("input", { type: "checkbox", "aria-label": `Pilih ${r.nama}`, checked: stMhs.pilih.has(r.nim), on: { change: (e) => { e.target.checked ? stMhs.pilih.add(r.nim) : stMhs.pilih.delete(r.nim); info(xs); } } })),
          h("td", { class: "mono nowrap", text: r.nim }), h("td", { text: r.nama }), h("td", { text: r.angkatan }), h("td", { class: "num", text: r.mk }),
          h("td", null, h("button", { class: "linkbtn", type: "button", text: "Lihat", on: { click: () => { stMhs.nim = r.nim; stMhs.lensa = ""; const tuju = `#/mahasiswa?nim=${encodeURIComponent(r.nim)}`; if (location.hash === tuju) route(); else location.hash = tuju; } } }))))))),
        pager(xs.length, stMhs.page, gm)); };
    gm();
    if (stMhs.lensaEkspor && (kur(stMhs.lensaEkspor) || {}).jenjang !== stMhs.jen) stMhs.lensaEkspor = "";
    const bawaan = [...new Set(angks.map((a) => lensaBawaan(stMhs.jen, a)))];
    ganti(wadah, h("details", { class: "card det", open: !stMhs.nim }, h("summary", null, h("b", { text: "Unduh banyak mahasiswa (PDF atau CSV)" })),
      h("div", { class: "filters" },
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", placeholder: "NIM atau nama", value: stMhs.cari, on: { input: debounce((e) => { stMhs.cari = e.target.value.trim().toLowerCase(); stMhs.page.page = 1; gm(); }, 250) } })),
        fSel("Angkatan", [["", "Semua"], ...angks.map((a) => [String(a), String(a)])], stMhs.angk, (v) => { stMhs.angk = v; stMhs.page.page = 1; gm(); }),
        fSel("Lensa kurikulum", [["", bawaan.length === 1 ? `Bawaan · Kurikulum ${bawaan[0].tahun}` : "Bawaan tiap angkatan"], ...opsiLensa(stMhs.jen)], stMhs.lensaEkspor, (v) => { stMhs.lensaEkspor = v; })),
      h("div", { class: "pilih-bar" }, pilihan, h("div", { class: "actions" },
        h("button", { class: "btn btn-outline", type: "button", on: { click: (e) => sibuk(e.currentTarget, eksporCsv, "Menghitung…") } }, svg(IK.unduh, 15), "CPL (CSV)"),
        h("button", { class: "btn btn-gold", type: "button", on: { click: (e) => sibuk(e.currentTarget, eksporZip, "Menyusun…") } }, svg(IK.unduh, 15), "Unduh PDF (ZIP)"))),
      box));
    async function eksporZip() {
      const rs = terpilih();
      if (!rs.length) return toast("Pilih mahasiswa terlebih dahulu.", "bad");
      const gagal = await zipMhs(rs, stMhs.lensaEkspor);
      if (gagal && gagal.length) { stMhs.pilih = new Set(gagal); gm(); }
    }
    async function eksporCsv() {
      const rs = terpilih();
      if (!rs.length) return toast("Pilih mahasiswa terlebih dahulu.", "bad");
      const lensa = stMhs.lensaEkspor ? [stMhs.lensaEkspor] : [...new Set(rs.map((r) => lensaBawaan(stMhs.jen, r.angkatan).id))];
      if (lensa.length > 1) return toast("Mahasiswa terpilih memakai kurikulum bawaan yang berbeda. Pilih lensa kurikulum dulu.", "bad");
      try {
        const hasil = await rpc("ekspor_cpl", { p_nims: rs.map((r) => r.nim), p_lensa: lensa[0] });
        const cpl = kur(lensa[0]).cpl.map((c) => c.kode), peta = new Map(hasil.map((x) => [x.nim, x]));
        const baris = [["No", "NIM", "Nama", ...cpl.map((c) => "CPL " + c)].map(csvEsc).join(",")];
        rs.map((r) => r.nim).sort().forEach((nim, i) => { const x = peta.get(nim) || { nama: (rows.find((r) => r.nim === nim) || {}).nama, cpl: {} }; baris.push([i + 1, nim, x.nama, ...cpl.map((c) => (x.cpl[c] !== undefined ? Number(x.cpl[c]).toFixed(2) : ""))].map(csvEsc).join(",")); });
        unduhCsv(`CPL_mahasiswa_${stMhs.jen}_${lensa[0]}.csv`, baris);
      } catch (e) { galat(e); }
    }
  }

  /* ================================================================ TIME SERIES */
  const stTren = { tab: "prodi", jen: "S1", awal: null, akhir: null, lensa: "", mk: null, per: "tahun" };
  async function halamanTren(param) {
    renderNav("tren");
    stTren.tab = param.get("t") === "mk" ? "mk" : "prodi";
    const ys = tahunPilihan();
    stTren.akhir = stTren.akhir || ys[0]; stTren.awal = stTren.awal || ys[ys.length - 1];
    const wadah = h("div");
    const tab = tabs([["#/tren", "Time series prodi", "prodi"], ["#/tren?t=mk", "Time series mata kuliah", "mk"]], stTren.tab);
    const umum = [fSel("Jenjang", JENJANG.map((j) => [j, j]), stTren.jen, (v) => { stTren.jen = v; stTren.lensa = ""; stTren.mk = null; halamanTren(param); }),
      fSel("Tahun awal", ys.map((y) => [y, `${y}/${y + 1}`]), stTren.awal, (v) => { stTren.awal = Number(v); }),
      fSel("Tahun akhir", ys.map((y) => [y, `${y}/${y + 1}`]), stTren.akhir, (v) => { stTren.akhir = Number(v); }),
      fSel("Lensa kurikulum", [["", stTren.tab === "mk" ? "Kurikulum MK" : "Otomatis (terbaru)"], ...opsiLensa(stTren.jen)], stTren.lensa, (v) => { stTren.lensa = v; }),
      stTren.tab === "prodi" ? fSel("Per", [["tahun", "Tahun akademik (Gasal + Genap)"], ["semester", "Semester"]], stTren.per, (v) => { stTren.per = v; }) : null];
    let pilihMk = null;
    if (stTren.tab === "mk") {
      const kat = await rpc("katalog_mk", { p_jenjang: stTren.jen });
      pilihMk = h("div", { class: "field grow" }, h("label", { text: "Mata kuliah" }), h("select", { class: "input", on: { change: (e) => { stTren.mk = e.target.value || null; } } },
        h("option", { value: "", text: "— pilih —" }), kat.map((m) => h("option", { value: m.id, selected: stTren.mk === m.id, text: `${m.nama} (${m.kode} · ${m.kurikulum_id})` }))));
    }
    const tampilkan = async () => {
      if (stTren.awal > stTren.akhir) return toast("Tahun awal melebihi tahun akhir.", "bad");
      ganti(wadah, h("div", { class: "loading-screen kecil" }, h("span", { class: "spinner" }), h("p", { text: "Menghitung tren…" })));
      try {
        if (stTren.tab === "prodi") {
          const d = await rpc("tren_prodi", { p_jenjang: stTren.jen, p_awal: stTren.awal, p_akhir: stTren.akhir, p_lensa: stTren.lensa || null, p_per: stTren.per });
          const k = kur(d.lensa);
          if (!d.periode.length) return ganti(wadah, h("div", { class: "empty" }, h("p", { text: "Tidak ada data pada rentang tersebut." })));
          const seri = d.periode.map((t, i) => ({ k: t.kode, l: t.label, c: WARNA[i % WARNA.length] }));
          const peta = new Map(d.periode.map((t) => [t.kode, t.cpl || {}]));
          const g = grafikNilai(k.cpl.map((c) => ({ k: c.kode, l: "CPL " + c.kode })), seri, (c, t) => (peta.get(t)[c] ?? null), { tampilAngka: seri.length <= 3 });
          const r = radar(k.cpl.map((c) => ({ k: c.kode, l: c.kode })), seri.map((sr) => ({ l: sr.l, c: sr.c, nilai: peta.get(sr.k) })));
          ganti(wadah, h("div", { class: "notice info", text: `Lensa ${k.nama}. ${d.periode.map((t) => `${t.label}: ${t.kelas} kelas`).join(" · ")}` }),
            h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: `Tren CPL ${stTren.jen}` }), btnPng(g, `Tren_CPL_${stTren.jen}`)), g),
            h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: d.per === "semester" ? "Radar per semester" : "Radar per tahun akademik" }), btnPng(r, `Radar_CPL_${stTren.jen}`)), r));
        } else {
          if (!stTren.mk) { ganti(wadah, h("div", { class: "notice warn", text: "Pilih mata kuliah." })); return; }
          const d = await rpc("tren_mk", { p_mk_id: stTren.mk, p_awal: stTren.awal, p_akhir: stTren.akhir, p_lensa: stTren.lensa || null });
          const k = kur(d.lensa);
          if (!d.semester.length) return ganti(wadah, h("div", { class: "empty" }, h("p", { text: "Tidak ada portofolio mata kuliah ini pada rentang tersebut." })));
          const seri = d.semester.map((t, i) => ({ k: t.semester, l: t.label, c: WARNA[i % WARNA.length] }));
          const peta = new Map(d.semester.map((t) => [t.semester, t.cpl || {}]));
          const dipakai = k.cpl.filter((c) => d.semester.some((t) => (t.cpl || {})[c.kode] !== undefined));
          const g = grafikNilai(dipakai.map((c) => ({ k: c.kode, l: "CPL " + c.kode })), seri, (c, t) => (peta.get(t)[c] ?? null), { tampilAngka: seri.length <= 4 });
          ganti(wadah, d.mk.length > 1 ? h("div", { class: "notice info", text: `Termasuk mata kuliah padanan: ${d.mk.map((m) => `${m.kode} ${m.nama} (${m.kurikulum_id})`).join("; ")}.` }) : null,
            h("div", { class: "card" }, h("div", { class: "card-head" }, h("h3", { text: "Tren CPL mata kuliah per semester" }), btnPng(g, "Tren_CPL_MK")), g));
        }
      } catch (e) { galat(e); ganti(wadah); }
    };
    tampil(pageHead("Time series", stTren.tab === "prodi" ? "Tren capaian CPL program studi" : "Tren capaian CPL mata kuliah", "Rerata capaian kelas per tahun akademik / semester. Lintas kurikulum dikonversi memakai padanan PI."),
      tab, h("div", { class: "filters card" }, umum, pilihMk, h("div", { class: "field" }, h("label", { text: " " }), h("button", { class: "btn btn-primary", type: "button", on: { click: (e) => sibuk(e.currentTarget, tampilkan, "Memuat…") } }, svg(IK.grafik, 15), "Tampilkan tren"))),
      wadah);
  }

  /* ================================================================ KELOLA (admin) */
  const stKelola = { tab: "umum", kur: null, sem: null, cari: "", page: { page: 1, size: 20 } };
  async function halamanKelola(param) {
    renderNav("kelola");
    if (!adm()) { location.hash = "#/"; return; }
    stKelola.tab = ["umum", "mk", "penawaran", "kurikulum", "nilai"].includes(param.get("tab")) ? param.get("tab") : "umum";
    const tab = tabs([["#/kelola?tab=umum", "Semester & pengaturan", "umum"], ["#/kelola?tab=mk", "Mata kuliah", "mk"], ["#/kelola?tab=penawaran", "Penawaran & pengampu", "penawaran"], ["#/kelola?tab=kurikulum", "Kurikulum, CPL & PI", "kurikulum"], ["#/kelola?tab=nilai", "Nilai > 100", "nilai"]], stKelola.tab);
    memuat();
    const isi = stKelola.tab === "mk" ? await kelolaMk() : stKelola.tab === "penawaran" ? await kelolaPenawaran() : stKelola.tab === "kurikulum" ? kelolaKurikulum() : stKelola.tab === "nilai" ? await kelolaNilai() : kelolaUmum();
    tampil(pageHead("Admin SIPORTO", "Kelola", "Katalog mata kuliah (sumber tunggal MK untuk sistem lain), penawaran semester, kurikulum, dan pengaturan."), tab, isi);
  }
  function kelolaUmum() {
    const akt = me.semester_aktif;
    const semua = ref.semester.map((y) => y.kode);           // urut terbaru dulu
    const v = { semester_aktif: akt, standar: me.standar, semester_buka: (me.semester_buka || []).filter((y) => y !== akt) };
    const chips = h("div", { class: "chips" });
    const gmChips = () => ganti(chips, semua.filter((y) => y !== v.semester_aktif).slice(0, 12).map((y) => h("label", { class: "chip cek-chip" + (v.semester_buka.includes(y) ? " active" : "") },
      h("input", { type: "checkbox", checked: v.semester_buka.includes(y), on: { change: (e) => { v.semester_buka = e.target.checked ? [...v.semester_buka, y] : v.semester_buka.filter((z) => z !== y); gmChips(); } } }),
      labelSemBulan(y))));
    gmChips();
    const kartuAtur = h("div", { class: "card" }, h("h2", { text: "Semester aktif & pembukaan" }),
      h("p", { class: "muted", text: "Semester aktif menentukan beranda default dan selalu dibuka untuk pembuatan portofolio oleh dosen. Semester lain hanya bisa diisi dosen bila dibuka di bawah. Admin dapat mengisi semester mana pun." }),
      h("div", { class: "form-grid" }, fSel("Semester aktif", semua.map((y) => [y, labelSemBulan(y)]), akt, (y) => { v.semester_aktif = y; v.semester_buka = v.semester_buka.filter((z) => z !== y); gmChips(); }),
        fInput("Standar capaian", { type: "number", min: 0, max: 100, value: me.standar, on: { input: (e) => { v.standar = e.target.value; } } })),
      h("div", { class: "field", style: { "margin-top": "14px" } }, h("label", { text: "Semester lain yang dibuka untuk dosen (membuat/mengganti portofolio)" }), chips,
        h("div", { class: "hint", text: "Kosongkan bila hanya semester aktif yang dibuka (bawaan)." })),
      h("div", { class: "actions end" }, h("button", { class: "btn btn-primary", type: "button", on: { click: (e) => sibuk(e.currentTarget, async () => {
        try { await rpc("simpan_pengaturan", { p: v }); me = await rpc("saya"); await muatReferensi(); toast("Pengaturan tersimpan.", "ok"); route(); } catch (er) { galat(er); } }) } }, svg(IK.simpan, 15), "Simpan")));
    const tglId = (t) => (t ? tglIndo(t, true) : "—");
    const kartuSem = h("div", { class: "card" },
      h("div", { class: "card-head" }, h("div", null, h("h2", { text: "Daftar semester" }),
        h("p", { class: "muted small", text: "Kode 2026-1 = Gasal 2026/2027, 2026-2 = Genap 2026/2027. Semester yang sudah punya penawaran MK tidak bisa dihapus; mengganti kode ikut memindahkan penawaran & portofolionya." })),
        h("button", { class: "btn btn-primary", type: "button", on: { click: () => formSemester(null) } }, svg(IK.tambah, 15), "Tambah semester")),
      h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
        h("thead", null, h("tr", null, ["Semester", "Kode", "Mulai", "Selesai", "Penawaran MK", "Portofolio", "Catatan", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, ref.semester.map((y) => h("tr", { class: "click", on: { click: () => formSemester(y) } },
          h("td", null, h("b", { text: labelSem(y.kode) }), y.kode === akt ? h("span", { class: "badge ok", text: "aktif" }) : (me.semester_buka || []).includes(y.kode) ? h("span", { class: "badge", text: "dibuka" }) : null),
          h("td", { class: "mono", text: y.kode }), h("td", { class: "nowrap", text: tglId(y.mulai) }), h("td", { class: "nowrap", text: tglId(y.selesai) }),
          h("td", { class: "num", text: y.penawaran }), h("td", { class: "num", text: y.portofolio }), h("td", { class: "small", text: y.catatan || "" }), h("td", null, svg(IK.pena, 14))))))));
    return h("div", null, kartuAtur, kartuSem);
  }
  function formSemester(y) {
    const v = y ? { kode: y.kode, mulai: y.mulai || "", selesai: y.selesai || "", catatan: y.catatan || "" } : { kode: semBerikut(ref.semester.length ? ref.semester[0].kode : me.semester_aktif), mulai: "", selesai: "", catatan: "" };
    const info = h("div", { class: "hint", text: labelSem(v.kode) });
    const isi = h("div", { class: "form-grid" },
      fInput("Kode semester", { value: v.kode, maxlength: 6, placeholder: "2026-1", on: { input: (e) => { v.kode = e.target.value.trim(); info.textContent = /^\d{4}-[12]$/.test(v.kode) ? labelSem(v.kode) : "Format YYYY-1 (Gasal) atau YYYY-2 (Genap)"; } } }),
      h("div", { class: "field" }, h("label", { text: "Nama" }), info),
      fInput("Tanggal mulai", { type: "date", value: v.mulai, on: { input: (e) => { v.mulai = e.target.value; } } }, y ? null : "Kosong = bawaan (Gasal 1 Agu, Genap 1 Jan)"),
      fInput("Tanggal selesai", { type: "date", value: v.selesai, on: { input: (e) => { v.selesai = e.target.value; } } }, y ? null : "Kosong = bawaan (Gasal 31 Des, Genap 31 Jul)"),
      h("div", { class: "span-2" }, fInput("Catatan", { value: v.catatan, maxlength: 500, on: { input: (e) => { v.catatan = e.target.value; } } })));
    const simpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 15), "Simpan");
    const hapus = y ? h("button", { class: "btn btn-danger", type: "button", disabled: y.penawaran > 0 || y.kode === me.semester_aktif,
      title: y.kode === me.semester_aktif ? "Semester aktif tidak bisa dihapus" : y.penawaran ? "Sudah ada penawaran MK" : "" }, svg(IK.hapus, 15), "Hapus") : null;
    const ctl = bukaBesar(y ? `Ubah ${labelSem(y.kode)}` : "Tambah semester", "Semester", isi, [hapus, h("span", { class: "grow" }), simpan].filter(Boolean));
    simpan.onclick = () => sibuk(simpan, async () => {
      if (y && v.kode !== y.kode && (y.penawaran || y.portofolio) && !(await dialog({ title: "Ganti kode semester?", body: `${y.penawaran} penawaran MK dan ${y.portofolio} portofolio ikut pindah dari ${labelSem(y.kode)} ke ${labelSem(v.kode)}.`, ok: "Ganti" }))) return;
      try { await rpc("simpan_semester", { p_kode_lama: y ? y.kode : null, p: v }); ctl.tutup(true); me = await rpc("saya"); await muatReferensi(); toast("Semester tersimpan.", "ok"); route(); } catch (e) { galat(e); } });
    if (hapus) hapus.onclick = async () => { if (!(await dialog({ title: `Hapus ${labelSem(y.kode)}?`, body: "Semester dihapus dari daftar.", ok: "Hapus", danger: true }))) return;
      try { await rpc("hapus_semester", { p_kode: y.kode }); ctl.tutup(true); me = await rpc("saya"); await muatReferensi(); toast("Semester dihapus.", "ok"); route(); } catch (e) { galat(e); } };
  }
  /* Nilai di luar 0–100 (hasil impor lama) — ditandai, dikoreksi admin (tercatat nilai lama → baru). */
  const stNilai = { jen: "", page: { page: 1, size: 25 } };
  const HEAD_KOREKSI = ["portofolio_id", "semester", "jenjang", "kode_mk", "mata_kuliah", "kelas", "nim", "nama", "jenis", "kode", "nilai", "nilai_baru", "catatan"];
  async function kelolaNilai() {
    const rows = await rpc("nilai_curiga", { p_jenjang: stNilai.jen || null });
    const box = h("div");
    const koreksi = async (data) => {
      const r = await rpc("koreksi_nilai", { p_rows: data });
      if (r.galat.length) swal({ icon: r.dikoreksi ? "warning" : "error", title: `${r.dikoreksi} nilai dikoreksi, ${r.galat.length} gagal`, text: r.galat.slice(0, 6).map((g) => `Baris ${g.baris}: ${g.pesan}`).join(" · ") });
      else toast(`${r.dikoreksi} nilai dikoreksi.`, "ok");
      route();
    };
    const gm = () => ganti(box, h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
      h("thead", null, h("tr", null, ["Semester", "Mata kuliah", "Kelas", "Mahasiswa", "PI", "Nilai", "Nilai baru", ""].map((t) => h("th", { text: t })))),
      h("tbody", null, rows.length ? potong(rows, stNilai.page).map((r) => {
        const inp = h("input", { class: "input", type: "number", min: 0, max: 100, step: "any", style: { width: "96px" }, "aria-label": "Nilai baru" });
        return h("tr", null, h("td", { class: "nowrap", text: labelSem(r.semester) }), h("td", null, h("a", { href: `#/porto/${r.portofolio_id}`, text: r.nama }), h("div", { class: "muted small", text: `${r.jenjang} · ${r.kode_mk}${r.sumber !== "sistem" ? " · data lama" : ""}` })),
          h("td", { text: r.kelas }), h("td", null, r.nim ? [h("div", { class: "mono", text: r.nim }), h("div", { class: "small", text: r.nama_mhs || "" })] : h("i", { text: "capaian kelas" })),
          h("td", { class: "mono", text: (r.jenis === "pi" ? "" : r.jenis.toUpperCase() + " ") + r.kode }), h("td", null, heat(n2(r.nilai))), h("td", null, inp),
          h("td", null, h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Simpan", on: { click: (e) => {
            if (inp.value === "") return toast("Isi nilai baru (0–100).", "bad");
            sibuk(e.currentTarget, () => koreksi([{ portofolio_id: r.portofolio_id, nim: r.nim, jenis: r.jenis, kode: r.kode, nilai: inp.value }]));
          } } })));
      }) : h("tr", null, h("td", { colspan: 8, class: "muted center", text: "Tidak ada nilai di luar 0–100." }))))), pager(rows.length, stNilai.page, gm));
    gm();
    const unduh = () => unduhCsv(`nilai_di_luar_0-100${stNilai.jen ? "_" + stNilai.jen : ""}.csv`, [HEAD_KOREKSI.map(csvEsc).join(";"),
      ...rows.map((r) => [r.portofolio_id, r.semester, r.jenjang, r.kode_mk, r.nama, r.kelas, r.nim || "", r.nama_mhs || "", r.jenis, r.kode, r.nilai, "", ""].map(csvEsc).join(";"))]);
    const unggah = async () => {
      const f = await pilihFile(); if (!f) return;
      const { rows: rr } = uraiCsv(await bacaFile(f));
      const head = (rr[0] || []).map((x) => String(x).trim().toLowerCase());
      const ix = (k) => head.indexOf(k);
      if (ix("portofolio_id") < 0 || ix("nilai_baru") < 0 || ix("kode") < 0) return swal({ icon: "error", title: "Kolom tidak cocok", text: "Gunakan CSV dari tombol Unduh CSV (kolom portofolio_id, nim, jenis, kode, nilai_baru)." });
      const data = rr.slice(1).filter((r) => String(r[ix("nilai_baru")] || "").trim() !== "").map((r) => ({ portofolio_id: String(r[ix("portofolio_id")]).trim(),
        nim: ix("nim") >= 0 ? String(r[ix("nim")] || "").trim() : "", jenis: ix("jenis") >= 0 ? String(r[ix("jenis")] || "pi").trim() : "pi", kode: String(r[ix("kode")]).trim(),
        nilai: String(r[ix("nilai_baru")]).trim(), catatan: ix("catatan") >= 0 ? String(r[ix("catatan")] || "").trim() : null }));
      if (!data.length) return toast("Tidak ada baris dengan kolom nilai_baru terisi.", "bad");
      if (!(await dialog({ title: `Koreksi ${data.length} nilai?`, body: "Nilai lama diganti nilai baru (0–100) dan tercatat di log koreksi. Capaian kelas lain tidak dihitung ulang otomatis.", ok: "Koreksi" }))) return;
      await koreksi(data);
    };
    return h("div", null,
      h("div", { class: "notice warn" }, h("span", null, h("strong", { text: `${rows.length} nilai di luar 0–100. ` }),
        "Sebagian besar berasal dari data lama (skor melebihi nilai maksimal). Nilai tetap dipakai apa adanya di rekap sampai dikoreksi; di semua tabel ditandai ⚠. Koreksi satu per satu di tabel, atau unduh CSV → isi kolom nilai_baru → unggah.")),
      h("div", { class: "filters card" }, fSel("Jenjang", [["", "Semua"], ...JENJANG.map((j) => [j, j])], stNilai.jen, (y) => { stNilai.jen = y; stNilai.page.page = 1; route(); }),
        h("div", { class: "field" }, h("label", { text: "\u00a0" }), h("div", { class: "actions" },
          h("button", { class: "btn btn-outline", type: "button", on: { click: unduh } }, svg(IK.unduh, 15), "Unduh CSV"),
          h("button", { class: "btn btn-gold", type: "button", on: { click: unggah } }, svg(IK.unggah, 15), "Unggah koreksi (CSV)")))),
      box);
  }
  const HEAD_MK = ["kode", "nama", "nama_en", "sks", "semester", "sifat", "klasifikasi", "jumlah_cpmk", "cpl", "pemetaan_cpmk_pi", "pi_mk", "kode_lama", "bok", "catatan"];
  const mkDariBaris = (o) => ({ kode: (o.kode || "").trim(), nama: (o.nama || "").trim(), nama_en: o.nama_en || null, sks: o.sks === "" ? null : o.sks, semester: o.semester === "" ? null : o.semester,
    sifat: (o.sifat || "").trim().toUpperCase() || null, klasifikasi: o.klasifikasi || null, jumlah_cpmk: o.jumlah_cpmk === "" ? null : o.jumlah_cpmk, cpl: uraiDaftar(o.cpl).map((x) => x.toLowerCase()),
    cpmk: uraiPemetaan(o.pemetaan_cpmk_pi), pi: uraiPiMk(o.pi_mk), kode_lama: uraiDaftar(o.kode_lama).map((x) => x.toUpperCase()), bok: uraiBok(o.bok), catatan: o.catatan || null });
  async function kelolaMk() {
    stKelola.kur = stKelola.kur && kur(stKelola.kur) ? stKelola.kur : (ref.kurikulum.find((k) => k.jenjang === "S1" && k.tahun === Math.max(...kurJenjang("S1").map((x) => x.tahun))) || ref.kurikulum[0]).id;
    const rows = await rpc("mk_admin", { p_kurikulum: stKelola.kur });
    const box = h("div");
    const gm = () => { const c = stKelola.cari.toLowerCase(); const xs = rows.filter((m) => !c || m.nama.toLowerCase().includes(c) || m.kode.toLowerCase().includes(c));
      ganti(box, h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
        h("thead", null, h("tr", null, ["Kode", "Nama", "SKS", "Smt", "CPL", "CPMK", "PI", "Padanan lama", "Dipakai", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, potong(xs, stKelola.page).map((m) => h("tr", { class: "click" + (m.aktif ? "" : " redup"), on: { click: () => formMk(m) } },
          h("td", { class: "mono nowrap", text: m.kode }), h("td", null, h("b", { text: m.nama }), m.aktif ? null : h("span", { class: "badge dim", text: "nonaktif" }), m.catatan ? h("div", { class: "muted small", text: m.catatan }) : null),
          h("td", { text: m.sks ?? "" }), h("td", { text: m.semester ?? "" }), h("td", { class: "mono", text: (m.cpl || []).join(",") }), h("td", { class: "num", text: m.cpmk.length || "" }),
          h("td", { class: "num", text: m.pi.length || "" }), h("td", { class: "small mono", text: m.lama.map((l) => l.kode).join(", ") }),
          h("td", { class: "small", text: `${m.dipakai} smt · ${m.portofolio} porto` }), h("td", null, svg(IK.pena, 14))))))), pager(xs.length, stKelola.page, gm)); };
    gm();
    return h("div", null,
      h("div", { class: "filters card" }, fSel("Kurikulum", ref.kurikulum.map((k) => [k.id, `${k.nama} (${k.jumlah_mk} MK)`]), stKelola.kur, (v) => { stKelola.kur = v; stKelola.page.page = 1; route(); }),
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", value: stKelola.cari, on: { input: debounce((e) => { stKelola.cari = e.target.value; stKelola.page.page = 1; gm(); }, 250) } })),
        h("div", { class: "field" }, h("label", { text: " " }), h("div", { class: "actions" },
          h("button", { class: "btn btn-primary", type: "button", on: { click: () => formMk(null) } }, svg(IK.tambah, 15), "Tambah MK"),
          h("button", { class: "btn btn-gold", type: "button", on: { click: () => imporMk() } }, svg(IK.unggah, 15), "Impor batch (CSV)"),
          h("button", { class: "btn btn-outline", type: "button", on: { click: () => unduhKatalog(rows) } }, svg(IK.unduh, 15), "Unduh CSV")))),
      h("div", { class: "notice info" }, h("span", null, "Kurikulum baru (mis. 2026): unduh ", h("a", { href: "assets/template/mk_kurikulum2026_S1.csv", download: "", text: "daftar MK Kurikulum 2026 S1 (dari Peta Kurikulum 2026)" }),
        ", periksa, lalu Impor batch ke kurikulum S1-2026. Kolom: ", h("span", { class: "mono", text: HEAD_MK.join(";") }), ". Kode lama mengaitkan MK baru ke MK kurikulum lama (time series & konversi). ",
        h("a", { href: "assets/template/mk_template.csv", download: "", text: "Template kosong" }))), box);
  }
  function unduhKatalog(rows) {
    unduhCsv(`katalog_mk_${stKelola.kur}.csv`, [HEAD_MK.map(csvEsc).join(";"), ...rows.map((m) => [m.kode, m.nama, m.nama_en || "", m.sks ?? "", m.semester ?? "", m.sifat || "", m.klasifikasi || "", m.jumlah_cpmk ?? "",
      (m.cpl || []).join(", "), tulisPemetaan(m.cpmk), tulisPiMk(m.pi), m.lama.map((l) => l.kode).join(", "), tulisBok(m.bok), m.catatan || ""].map(csvEsc).join(";"))]);
  }
  function formMk(m) {
    const v = m ? { kode: m.kode, nama: m.nama, nama_en: m.nama_en || "", sks: m.sks ?? "", semester: m.semester ?? "", sifat: m.sifat || "", klasifikasi: m.klasifikasi || "", jumlah_cpmk: m.jumlah_cpmk ?? "",
      cpl: (m.cpl || []).join(", "), pemetaan_cpmk_pi: tulisPemetaan(m.cpmk), pi_mk: tulisPiMk(m.pi), kode_lama: m.lama.map((l) => l.kode).join(", "), bok: tulisBok(m.bok), catatan: m.catatan || "", aktif: m.aktif, sumber_sipintas: m.sumber_sipintas || "" }
      : { kode: "", nama: "", nama_en: "", sks: "", semester: "", sifat: "W", klasifikasi: "", jumlah_cpmk: "", cpl: "", pemetaan_cpmk_pi: "", pi_mk: "", kode_lama: "", bok: "", catatan: "", aktif: true, sumber_sipintas: "" };
    const f = (label, key, attrs = {}, hint) => fInput(label, Object.assign({ value: v[key], on: { input: (e) => { v[key] = e.target.value; } } }, attrs), hint);
    const isi = h("div", null, h("div", { class: "form-grid" }, f("Kode MK", "kode", { maxlength: 24 }), h("div", { class: "span-2" }, f("Nama MK", "nama", { maxlength: 200 })), f("Nama (Inggris)", "nama_en"),
      f("SKS", "sks", { type: "number", min: 0, max: 24 }), f("Semester", "semester", { type: "number", min: 1, max: 14 }),
      fSel("Sifat", [["", "—"], ["W", "Wajib"], ["P", "Pilihan"], ["PW", "Pilihan wajib"], ["U", "Universitas"]], v.sifat, (x) => { v.sifat = x; }), f("Klasifikasi", "klasifikasi"),
      f("Jumlah CPMK", "jumlah_cpmk", { type: "number", min: 1, max: 30 }), f("CPL", "cpl", {}, "mis. a, b, k — kosong = dari PI"),
      h("div", { class: "span-2" }, f("Pemetaan CPMK → PI", "pemetaan_cpmk_pi", {}, "mis. 1:a1,a2; 2:b1; 3:k3")), h("div", { class: "span-2" }, f("PI MK (tingkat)", "pi_mk", {}, "mis. a1:3, a2:3, b1:1 (peta kurikulum)")),
      h("div", { class: "span-2" }, f("Kode MK kurikulum lama (padanan)", "kode_lama", {}, "mis. TKD211206, TKD211207")),
      h("div", { class: "span-2" }, f("Body of Knowledge", "bok", {}, "Bidang > Sub: bobot; …  mis. Kadaster & Geoinformatika > Basis Data: 100")),
      fSel("Nilai PI dari SIPINTAS", [["", "Tidak"], ["skripsi", "Skripsi"], ["tesis", "Tesis"], ["disertasi", "Disertasi"]], v.sumber_sipintas, (x) => { v.sumber_sipintas = x; }),
      fSel("Status", [["true", "Aktif"], ["false", "Nonaktif"]], String(v.aktif), (x) => { v.aktif = x === "true"; }),
      h("div", { class: "span-2" }, f("Catatan", "catatan"))));
    const simpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 15), "Simpan");
    const hapus = m ? h("button", { class: "btn btn-danger", type: "button" }, svg(IK.hapus, 15), m.dipakai ? "Nonaktifkan" : "Hapus") : null;
    const ctl = bukaBesar(m ? `${m.kode} — ${m.nama}` : "Tambah mata kuliah", stKelola.kur, isi, [hapus, h("span", { class: "grow" }), simpan].filter(Boolean));
    simpan.onclick = () => sibuk(simpan, async () => {
      try { await rpc("simpan_mk", { p_id: m ? m.id : null, p: Object.assign(mkDariBaris(v), { kurikulum_id: stKelola.kur, aktif: v.aktif, sumber_sipintas: v.sumber_sipintas || null }) });
        ctl.tutup(true); toast("Mata kuliah tersimpan.", "ok"); await muatReferensi(); route(); } catch (e) { galat(e); } });
    if (hapus) hapus.onclick = async () => { if (!(await dialog({ title: m.dipakai ? "Nonaktifkan MK?" : "Hapus MK?", body: m.dipakai ? "MK ini sudah dipakai penawaran/portofolio sehingga hanya dinonaktifkan (tidak muncul untuk semester baru)." : "MK dihapus permanen.", ok: m.dipakai ? "Nonaktifkan" : "Hapus", danger: true }))) return;
      try { const r = await rpc("hapus_mk", { p_id: m.id }); ctl.tutup(true); toast(r === "nonaktif" ? "MK dinonaktifkan." : "MK dihapus.", "ok"); await muatReferensi(); route(); } catch (e) { galat(e); } };
  }
  async function imporMk() {
    const f = await pilihFile(); if (!f) return;
    const { rows } = uraiCsv(await bacaFile(f));
    if (rows.length < 2) return toast("File kosong.", "bad");
    const head = rows[0].map((x) => String(x).trim().toLowerCase());
    if (!head.includes("kode") || !head.includes("nama")) return swal({ icon: "error", title: "Kolom wajib tidak ada", text: `Baris pertama harus berisi judul kolom: ${HEAD_MK.join(";")}` });
    const lebih = rows.slice(1).map((r, i) => (r.length > head.length && r.slice(head.length).some((x) => String(x).trim()) ? i + 2 : 0)).filter(Boolean);
    if (lebih.length) return swal({ icon: "error", title: "Jumlah kolom berlebih", text: `Baris ${lebih.slice(0, 8).join(", ")} punya kolom lebih banyak dari judul. Teks yang memuat pemisah (mis. ";" pada BoK/pemetaan) harus diapit tanda kutip — simpan ulang dari Excel/Sheets sebagai CSV.` });
    const data = rows.slice(1).map((r) => { const o = {}; head.forEach((k, i) => { o[k] = String(r[i] ?? "").trim(); }); return mkDariBaris(o); }).filter((o) => o.kode || o.nama);
    await prosesImpor("impor_mk", { p_kurikulum: stKelola.kur, p_rows: data }, `${data.length} baris MK untuk ${stKelola.kur}`);
  }
  async function prosesImpor(fn, args, judul) {
    let r;
    try { r = await rpc(fn, Object.assign({}, args, { p_simpan: false })); } catch (e) { return galat(e); }
    const isi = h("div", null, h("div", { class: "stats" }, stat("Valid", angka(r.ok.length), `${r.ok.filter((x) => x.aksi === "tambah").length} baru · ${r.ok.filter((x) => x.aksi === "perbarui").length} diperbarui`, "var(--green-600)"),
      stat("Perlu diperbaiki", angka(r.galat.length), "tidak ikut disimpan", "var(--red-600)")),
      r.galat.length ? h("div", { class: "table-wrap tinggi" }, h("table", { class: "data compact" }, h("thead", null, h("tr", null, ["Baris data", "Kode", "Masalah"].map((t) => h("th", { text: t })))),
        h("tbody", null, r.galat.map((g) => h("tr", null, h("td", { text: g.baris }), h("td", { class: "mono", text: g.kode || "" }), h("td", { class: "bad-text", text: g.pesan })))))) : null,
      r.ok.length ? h("details", { class: "det" }, h("summary", { text: `Lihat ${r.ok.length} baris valid` }), h("ul", { class: "small" }, r.ok.map((x) => h("li", { text: `${x.kode} ${x.nama || ""} — ${x.aksi}` })))) : null);
    const simpan = h("button", { class: "btn btn-primary", type: "button", disabled: !r.ok.length }, svg(IK.simpan, 15), `Simpan ${r.ok.length} baris valid`);
    const ctl = bukaBesar("Pratinjau impor", judul, isi, [h("span", { class: "grow" }), simpan]);
    simpan.onclick = () => sibuk(simpan, async () => { try { const x = await rpc(fn, Object.assign({}, args, { p_simpan: true })); ctl.tutup(true); toast(`${x.ok.length} baris tersimpan${x.galat.length ? `, ${x.galat.length} dilewati` : ""}.`, "ok"); await muatReferensi(); route(); } catch (e) { galat(e); } });
  }
  async function kelolaPenawaran() {
    stKelola.sem = stKelola.sem || me.semester_aktif;
    const rows = await rpc("daftar_penawaran", { p_semester: stKelola.sem });
    const box = h("div");
    const gm = () => { const c = stKelola.cari.toLowerCase(); const xs = rows.filter((m) => !c || m.nama.toLowerCase().includes(c) || m.kode.toLowerCase().includes(c) || kodeDosen(m.dosen).toLowerCase().includes(c));
      ganti(box, h("div", { class: "table-wrap" }, h("table", { class: "data compact" },
        h("thead", null, h("tr", null, ["Jenjang", "Kode", "Mata kuliah", "Kurikulum", "Dosen pengampu", "Portofolio", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, xs.length ? potong(xs, stKelola.page).map((w) => h("tr", { class: "click", on: { click: () => formPenawaran(w) } }, h("td", { text: w.jenjang }), h("td", { class: "mono", text: w.kode }), h("td", null, h("b", { text: w.nama })),
          h("td", { class: "small", text: w.kurikulum_id }), h("td", { class: "small" }, w.dosen.length ? w.dosen.map((d) => h("div", { text: `${d.kode || ""} ${d.nama}` })) : h("span", { class: "bad-text", text: "Belum ada" })),
          h("td", { class: "num", text: w.portofolio }), h("td", null, svg(IK.pena, 14)))) : h("tr", null, h("td", { colspan: 7, class: "muted center", text: "Belum ada penawaran pada semester ini. Tambahkan satu per satu atau impor CSV." }))))),
        pager(xs.length, stKelola.page, gm)); };
    gm();
    const semOpsi = []; let s = semBerikut(me.semester_aktif); for (let i = 0; i < 8; i++) { semOpsi.push([s, labelSem(s) + (s === me.semester_aktif ? " (aktif)" : "")]); s = semSebelum(s); }
    return h("div", null,
      h("div", { class: "filters card" }, fSel("Semester", semOpsi, stKelola.sem, (v) => { stKelola.sem = v; stKelola.page.page = 1; route(); }),
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", value: stKelola.cari, on: { input: debounce((e) => { stKelola.cari = e.target.value; stKelola.page.page = 1; gm(); }, 250) } })),
        h("div", { class: "field" }, h("label", { text: " " }), h("div", { class: "actions" },
          h("button", { class: "btn btn-primary", type: "button", on: { click: () => formPenawaran(null) } }, svg(IK.tambah, 15), "Tambah"),
          h("button", { class: "btn btn-gold", type: "button", on: { click: () => imporPenawaran() } }, svg(IK.unggah, 15), "Impor CSV"),
          h("button", { class: "btn btn-outline", type: "button", on: { click: () => salinCsv(rows) } }, svg(IK.unduh, 15), "Unduh CSV")))),
      h("div", { class: "notice info" }, h("span", null, `Penawaran = MK yang berjalan pada ${labelSem(stKelola.sem)} beserta dosen pengampunya (dasar beranda dosen & daftar MK untuk sistem lain). CSV: `,
        h("span", { class: "mono", text: "kode_mk;dosen_1;dosen_2;dosen_3;catatan" }), " (dosen = kode 3 huruf atau email). Tips: unduh CSV semester lalu, sunting, lalu impor ke semester baru. ",
        h("a", { href: "assets/template/penawaran_template.csv", download: "", text: "Template" }))), box);
  }
  const salinCsv = (rows) => unduhCsv(`penawaran_${stKelola.sem}.csv`, [["kode_mk", "dosen_1", "dosen_2", "dosen_3", "catatan"].map(csvEsc).join(";"),
    ...rows.map((w) => [w.kode, ...[0, 1, 2].map((i) => (w.dosen[i] ? w.dosen[i].kode || w.dosen[i].email : "")), w.catatan || ""].map(csvEsc).join(";"))]);
  async function imporPenawaran() {
    const f = await pilihFile(); if (!f) return;
    const { rows } = uraiCsv(await bacaFile(f));
    const head = (rows[0] || []).map((x) => String(x).trim().toLowerCase());
    const iK = head.indexOf("kode_mk"); if (iK < 0) return swal({ icon: "error", title: "Kolom kode_mk tidak ada", text: "Gunakan template penawaran." });
    const iD = head.map((x, i) => (/^dosen/.test(x) ? i : -1)).filter((i) => i >= 0), iC = head.indexOf("catatan");
    const data = rows.slice(1).map((r) => ({ kode_mk: String(r[iK] || "").trim(), dosen: iD.map((i) => String(r[i] || "").trim()).filter(Boolean), catatan: iC >= 0 ? String(r[iC] || "").trim() : null })).filter((x) => x.kode_mk);
    await prosesImpor("impor_penawaran", { p_semester: stKelola.sem, p_rows: data }, `${data.length} baris penawaran · ${labelSem(stKelola.sem)}`);
  }
  async function formPenawaran(w) {
    let kat = []; if (!w) { try { kat = await rpc("katalog_mk", {}); } catch (e) { return galat(e); } }
    let mk = null; const dosen = w ? w.dosen.map((d) => d.id) : [];
    const pilihMk = w ? h("p", null, h("b", { text: `${w.kode} — ${w.nama}` }), h("span", { class: "muted", text: ` · ${w.kurikulum_id}` })) : (() => {
      const cari = h("input", { class: "input", type: "search", placeholder: "Cari MK…" }); const list = h("div", { class: "pilih-list" });
      const gm = () => { const c = cari.value.toLowerCase(); ganti(list, kat.filter((m) => !c || m.nama.toLowerCase().includes(c) || m.kode.toLowerCase().includes(c)).slice(0, 40).map((m) =>
        h("button", { type: "button", class: "pilih-item" + (mk === m ? " on" : ""), on: { click: () => { mk = m; gm(); } } }, h("b", { text: `${m.kode} — ${m.nama}` }), h("small", { text: `${m.jenjang} · ${m.kurikulum_id}` })))); };
      cari.oninput = gm; gm(); return h("div", { class: "field" }, h("label", { text: "Mata kuliah" }), cari, list); })();
    const chips = h("div", { class: "chips" });
    const gmDosen = () => ganti(chips, dosen.map((id, i) => { const d = ref.dosen.find((x) => x.id === id) || { nama: id }; return h("span", { class: "chip dsn" }, `${i + 1}. ${d.kode || ""} ${d.nama_pendek || d.nama}`, h("button", { type: "button", "aria-label": "Hapus", text: "×", on: { click: () => { dosen.splice(i, 1); gmDosen(); } } })); }));
    gmDosen();
    const tambah = h("select", { class: "input", on: { change: (e) => { if (e.target.value && !dosen.includes(e.target.value)) dosen.push(e.target.value); e.target.value = ""; gmDosen(); } } },
      h("option", { value: "", text: "+ tambah dosen pengampu…" }), ref.dosen.map((d) => h("option", { value: d.id, text: `${d.kode || "—"} · ${d.nama_pendek}` })));
    const catatan = h("input", { class: "input", value: w ? w.catatan || "" : "" });
    const simpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 15), "Simpan");
    const hapus = w ? h("button", { class: "btn btn-danger", type: "button", disabled: w.portofolio > 0, title: w.portofolio ? "Sudah ada portofolio" : "" }, svg(IK.hapus, 15), "Hapus") : null;
    const ctl = bukaBesar(w ? "Ubah penawaran" : "Tambah penawaran", labelSem(stKelola.sem), h("div", null, pilihMk, h("div", { class: "field" }, h("label", { text: "Dosen pengampu (urut)" }), chips, tambah),
      h("div", { class: "field" }, h("label", { text: "Catatan" }), catatan)), [hapus, h("span", { class: "grow" }), simpan].filter(Boolean));
    simpan.onclick = () => sibuk(simpan, async () => { if (!w && !mk) return toast("Pilih mata kuliah.", "bad");
      try { await rpc("simpan_penawaran", { p_id: w ? w.id : null, p: { semester: stKelola.sem, mk_id: w ? w.mk_id : mk.id, dosen, catatan: catatan.value } }); ctl.tutup(true); toast("Penawaran tersimpan.", "ok"); route(); } catch (e) { galat(e); } });
    if (hapus) hapus.onclick = async () => { if (!(await dialog({ title: "Hapus penawaran?", body: `${w.nama} dihapus dari ${labelSem(stKelola.sem)}.`, ok: "Hapus", danger: true }))) return;
      try { await rpc("hapus_penawaran", { p_id: w.id }); ctl.tutup(true); toast("Penawaran dihapus.", "ok"); route(); } catch (e) { galat(e); } };
  }
  function kelolaKurikulum() {
    const kartu = ref.kurikulum.map((k) => h("div", { class: "card kur-card" }, h("div", { class: "card-head" }, h("div", null, h("div", { class: "eyebrow", text: `${k.jenjang} · ${k.id}` }), h("h3", { text: k.nama })),
      h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formKurikulum(k) } }, svg(IK.pena, 14), "Ubah")),
      h("p", { class: "muted small", text: `${k.cpl.length} CPL · ${k.pi.length} PI · ${k.jumlah_mk} MK aktif${k.angkatan_mulai ? " · mulai angkatan " + k.angkatan_mulai : ""}` }),
      h("details", { class: "det" }, h("summary", { text: "CPL & PI" }), h("ul", { class: "small cpl-list" }, k.cpl.map((c) => h("li", null, h("b", { text: c.kode + ". " }), c.deskripsi || "—",
        h("ul", null, k.pi.filter((p) => p.cpl === c.kode).map((p) => h("li", null, h("b", { class: "mono", text: p.kode + " " }), p.deskripsi || "—")))))))));
    const asal = h("select", { class: "input" }, ref.kurikulum.map((k) => h("option", { value: k.id, text: k.id }))), tujuan = h("select", { class: "input" }, ref.kurikulum.map((k) => h("option", { value: k.id, text: k.id })));
    const s1 = kurJenjang("S1").map((k) => k.id).sort(); if (s1.length > 1) { asal.value = s1[0]; tujuan.value = s1[s1.length - 1]; }
    return h("div", null, h("div", { class: "actions end" }, h("button", { class: "btn btn-primary", type: "button", on: { click: () => formKurikulum(null) } }, svg(IK.tambah, 15), "Tambah kurikulum")),
      h("div", { class: "grid-2" }, kartu),
      h("div", { class: "card" }, h("h2", { text: "Padanan PI antar-kurikulum" }), h("p", { class: "muted small", text: "Dipakai untuk rekap prodi, time series, dan portofolio mahasiswa lintas kurikulum. CPL padanan diturunkan dari PI (mis. K2021 k1–k4 → K2026 j1–j4; K2021 j1–j2 → K2026 h3–h4)." }),
        h("div", { class: "filters" }, h("div", { class: "field" }, h("label", { text: "Kurikulum lama" }), asal), h("div", { class: "field" }, h("label", { text: "Kurikulum baru" }), tujuan),
          h("div", { class: "field" }, h("label", { text: " " }), h("button", { class: "btn btn-outline", type: "button", on: { click: () => formEkuivalen(asal.value, tujuan.value) } }, svg(IK.pena, 15), "Atur padanan")))));
  }
  function formKurikulum(k) {
    const v = k ? { jenjang: k.jenjang, tahun: k.tahun, nama: k.nama, angkatan_mulai: k.angkatan_mulai ?? "", aktif: k.aktif, catatan: k.catatan || "" } : { jenjang: "S1", tahun: "", nama: "", angkatan_mulai: "", aktif: true, catatan: "" };
    const cpl = h("textarea", { class: "input mono", rows: 8, placeholder: "a | Mampu …" }); cpl.value = k ? k.cpl.map((c) => `${c.kode} | ${c.deskripsi || ""}`).join("\n") : "";
    const pi = h("textarea", { class: "input mono", rows: 10, placeholder: "a1 | Menjelaskan …" }); pi.value = k ? k.pi.map((p) => `${p.kode} | ${p.deskripsi || ""}`).join("\n") : "";
    const isi = h("div", null, h("div", { class: "form-grid" },
      k ? h("div", { class: "field" }, h("label", { text: "ID" }), h("b", { text: k.id })) : fSel("Jenjang", JENJANG.map((j) => [j, j]), v.jenjang, (x) => { v.jenjang = x; }),
      k ? null : fInput("Tahun kurikulum", { type: "number", min: 1990, max: 2100, on: { input: (e) => { v.tahun = e.target.value; } } }),
      h("div", { class: "span-2" }, fInput("Nama", { value: v.nama, on: { input: (e) => { v.nama = e.target.value; } } })),
      fInput("Mulai angkatan", { type: "number", value: v.angkatan_mulai, on: { input: (e) => { v.angkatan_mulai = e.target.value; } } }, "Lensa default portofolio mahasiswa"),
      fSel("Status", [["true", "Aktif"], ["false", "Nonaktif"]], String(v.aktif), (x) => { v.aktif = x === "true"; })),
      h("div", { class: "field" }, h("label", { text: "CPL (satu per baris: kode | deskripsi)" }), cpl),
      h("div", { class: "field" }, h("label", { text: "PI (satu per baris: kode | deskripsi)" }), pi),
      h("p", { class: "muted small", text: "CPL/PI yang sudah ada diperbarui deskripsinya; CPL/PI tidak dihapus dari sini (agar data lama tetap utuh)." }));
    const simpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 15), "Simpan");
    const ctl = bukaBesar(k ? k.nama : "Tambah kurikulum", "Kurikulum, CPL & PI", isi, [h("span", { class: "grow" }), simpan]);
    const baris = (t) => t.value.split(/\n/).map((x) => x.trim()).filter(Boolean).map((x) => { const [kode, ...d] = x.split("|"); return { kode: kode.trim(), deskripsi: d.join("|").trim() || null }; });
    simpan.onclick = () => sibuk(simpan, async () => {
      try { await rpc("simpan_kurikulum", { p: { jenjang: k ? k.jenjang : v.jenjang, tahun: k ? k.tahun : v.tahun, nama: v.nama, angkatan_mulai: v.angkatan_mulai, aktif: v.aktif, catatan: v.catatan, cpl: baris(cpl), pi: baris(pi) } });
        ctl.tutup(true); toast("Kurikulum tersimpan.", "ok"); await muatReferensi(); route(); } catch (e) { galat(e); } });
  }
  function formEkuivalen(a, t) {
    const ka = kur(a), kt = kur(t);
    if (!ka || !kt || a === t || ka.jenjang !== kt.jenjang) return toast("Pilih dua kurikulum berbeda pada jenjang yang sama.", "bad");
    const peta = {}; ref.ekuivalen.filter((e) => e.asal === a && e.tujuan === t).forEach((e) => { (peta[e.pi_asal] = peta[e.pi_asal] || []).push(e.pi_tujuan); });
    const isi = h("div", { class: "table-wrap tinggi" }, h("table", { class: "data compact" }, h("thead", null, h("tr", null, h("th", { text: `PI ${a}` }), h("th", { text: "Deskripsi" }), h("th", { text: `Padanan di ${t}` }))),
      h("tbody", null, ka.pi.map((p) => h("tr", null, h("td", { class: "mono", text: p.kode }), h("td", { class: "small", text: p.deskripsi || "" }),
        h("td", null, h("select", { class: "input", on: { change: (e) => { peta[p.kode] = e.target.value ? [e.target.value] : []; } } }, h("option", { value: "", text: "— tidak ada —" }),
          kt.pi.map((x) => h("option", { value: x.kode, selected: (peta[p.kode] || [])[0] === x.kode, title: x.deskripsi || "", text: `${x.kode} — ${(x.deskripsi || "").slice(0, 60)}` })))))))));
    const simpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IK.simpan, 15), "Simpan padanan");
    const ctl = bukaBesar(`Padanan PI ${a} → ${t}`, "Ekuivalensi kurikulum", isi, [h("span", { class: "grow" }), simpan]);
    simpan.onclick = () => sibuk(simpan, async () => { const pas = Object.entries(peta).flatMap(([x, ys]) => ys.map((y) => ({ asal: x, tujuan: y })));
      try { const n = await rpc("simpan_ekuivalen", { p_asal: a, p_tujuan: t, p_pasangan: pas }); ctl.tutup(true); toast(`${n} padanan tersimpan.`, "ok"); await muatReferensi(); route(); } catch (e) { galat(e); } });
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
    document.title = "SIPORTO — Sistem Portofolio · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    $("#dialogBesar").replaceChildren();
    tutupTip();
    try {
      if (!seg.length || seg[0] === "beranda") return await beranda();
      if (seg[0] === "buat") return await halamanBuat(param);
      if (seg[0] === "porto") return seg[1] ? await halamanPortoDetail(seg[1]) : await halamanPorto();
      if (seg[0] === "prodi") return await halamanProdi();
      if (seg[0] === "mahasiswa") return await halamanMahasiswa(param);
      if (seg[0] === "tren") return await halamanTren(param);
      if (seg[0] === "kelola") return await halamanKelola(param);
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
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} tidak terdaftar untuk SIPORTO. SIPORTO dipakai dosen dan admin Departemen Teknik Geodesi.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try { mode = me.admin && me.dosen && sessionStorage.getItem("sp.tampilan") === "dosen" ? "dosen" : null; } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatDosen").onclick = () => gantiMode("dosen");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat SIPORTO…");
    try { await muatReferensi(); }
    catch (e) {
      return halamanError("Tidak dapat memuat SIPORTO", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./siporto/")); });
    window.addEventListener("hashchange", () => route());
    route();
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
