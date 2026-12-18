/* ==========================================================================
   SIRISMA v2 — Sistem Informasi Riset dan Monitoring Artikel · Departemen Teknik Geodesi FT UGM
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk).
   * Data dari Supabase schema `sirisma` (RLS). Dosen hanya melihat artikel yang ia buat atau yang memuat namanya;
     superadmin melihat semua. Pemilik boleh ubah & hapus, dosen penulis lain boleh ubah (tidak hapus).
   * Skor SINTA per dosen (single / first / member) DIHITUNG DATABASE (private.sir_kontribusi); pratinjau di formulir
     memakai aturan yang sama (js/skor.js). Skor prodi = jumlah skor dosen ber-homebase S1/S2/S3.
   * Jurnal & Event Hub: semua dosen melihat; admin/superadmin menambah, mengubah, menghapus.
   * Endorse skripsi/tesis dibuat dari SIPINTAS (kartu seminar akhir / naskah publikasi) → artikel ber-sumber skripsi/tesis.
   * DOM dibangun dengan textContent (tanpa innerHTML untuk data).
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
    info: "M12 16v-4|M12 8h.01|M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z",
    naik: "M12 19V5|M5 12l7-7 7 7",
    turun: "M12 5v14|M19 12l-7 7-7-7",
    status: "M5 12l5 5L20 7",
    jurnal: "M4 19.5A2.5 2.5 0 0 1 6.5 17H20|M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z",
    kalender: "M3 5h18v16H3z|M16 3v4|M8 3v4|M3 10h18",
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
  function dialog({ title, body, ok = "Lanjutkan", danger = false, catatan = null }) {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const btnOk = h("button", { class: "btn " + (danger ? "btn-danger" : "btn-primary"), type: "button", text: ok });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: title }), body ? h("p", { text: body }) : null,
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
    dlg.replaceChildren(
      h("div", { class: "dlg-body" },
        h("div", { class: "dlg-head" }, h("div", null, subjudul ? h("div", { class: "eyebrow", text: subjudul }) : null, h("h2", { text: judul })), x),
        isi),
      kaki ? h("div", { class: "dlg-foot" }, kaki) : null);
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

  /* ---------------------------------------------------------------- state */
  let DB = null, me = null, mode = null;     // mode: null | "dosen" (pratinjau superadmin/admin)
  // JEMBATAN: sirisma/hub.html (body data-jembatan="hub") = kartu portal "Jurnal & Event Hub" untuk mahasiswa.
  // Shell SIRISMA yang sama, tetapi hanya modul Hub yang dibuka; modul artikel/riset tidak dimuat sama sekali.
  const JEMBATAN = document.body && document.body.dataset.jembatan === "hub";
  const S = () => DB.schema("sirisma");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const D = { art: [], byId: {}, ind: [], imap: {}, st: [], smap: {}, dosen: null, dmap: {}, jurnal: null, konf: null, ring: {}, sinta: null };
  const adm = () => !!(me && me.admin) && !mode;
  const sup = () => !!(me && me.superadmin) && !mode;
  const eks = () => !!(me && (me.eksekutif || me.admin)) && !mode;
  const TIPE = { jurnal: "Jurnal", prosiding: "Prosiding", buku: "Buku" };
  const SUMBER = { sirisma: "Artikel original", skripsi: "Endorse skripsi", tesis: "Endorse tesis" };
  const PRODI = { S1: "S1 Teknik Geodesi", S2: "S2 Teknik Geomatika", S3: "S3 Teknik Geomatika" };
  const WARNA_TIPE = { jurnal: "var(--jurnal)", prosiding: "var(--prosiding)", buku: "var(--buku)" };
  const statusLabel = (tipe, kode) => (D.smap[tipe + "|" + kode] || {}).label || kode;
  const statusUrut = (tipe, kode) => (D.smap[tipe + "|" + kode] || {}).urutan || 0;
  const statusTipe = (tipe) => D.st.filter((x) => x.tipe === tipe).sort((a, b) => a.urutan - b.urutan);
  const indLabel = (k) => (D.imap[k] || {}).label || k;
  /** Artikel yang ditampilkan (mode pratinjau dosen: hanya milik / memuat nama saya). */
  const artTampil = () => (mode ? D.art.filter((a) => a.milik || a.saya_penulis) : D.art);
  const bisaUbah = (a) => (mode ? a.milik || (a.saya_penulis && a.penulis.some((p) => p.orang_id === me.id && p.jenis === "dosen")) : a.bisa_ubah);
  const bisaHapus = (a) => (mode ? a.milik : a.bisa_hapus);
  const kontribSaya = (a) => (a.kontribusi || []).find((k) => k.orang_id === me.id) || null;

  async function muatData() {
    const [ind, st, art] = await Promise.all([
      q(S().from("indeksasi").select("*").order("urutan")),
      q(S().from("status_ref").select("*").order("tipe").order("urutan")),
      q(S().rpc("data_artikel")),
    ]);
    D.ind = ind; D.imap = Object.fromEntries(ind.map((x) => [x.kode, x]));
    D.st = st; D.smap = Object.fromEntries(st.map((x) => [x.tipe + "|" + x.kode, x]));
    setArtikel(art);
    D.ring = {};
  }
  function setArtikel(art) {
    D.art = (art || []).map((a) => {
      a._cari = [a.judul, a.venue, ...(a.penulis || []).map((p) => p.nama + " " + (p.kode || ""))].join(" ").toLowerCase();
      a._skorSaya = kontribSaya(a);
      return a;
    });
    D.byId = Object.fromEntries(D.art.map((a) => [a.id, a]));
  }
  async function muatUlangArtikel() { setArtikel(await q(S().rpc("data_artikel"))); D.ring = {}; }
  async function dosenList() {
    if (!D.dosen) {
      D.dosen = await q(S().rpc("daftar_dosen"));
      D.dmap = Object.fromEntries(D.dosen.map((d) => [d.orang_id, { ...d, kode: d.kode_dosen }]));
    }
    return D.dosen;
  }
  async function hubData(paksa) {
    if (!D.jurnal || paksa) {
      const [j, k] = await Promise.all([q(S().from("jurnal").select("*").order("nama")), q(S().from("konferensi").select("*").order("batas_akhir"))]);
      D.jurnal = j; D.konf = k;
    }
  }
  async function ringkasan(th) {
    const key = th || "semua";
    if (!D.ring[key]) D.ring[key] = await q(S().rpc("ringkasan", { p_tahun: th ? Number(th) : null }));
    return D.ring[key];
  }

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
  function pager(total, st, onChange, sizes = [5, 10, 20, 50]) {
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
  const tipeBadge = (t) => h("span", { class: "badge tipe-badge " + t, text: TIPE[t] || t });
  const indBadge = (k) => h("span", { class: "badge ind-badge" + ((D.imap[k] || {}).grup === "jurnal_nas" ? " nas" : ""), text: indLabel(k) });
  const hbBadge = (hb) => h("span", { class: "hb " + (hb || "na"), text: hb || "—" });
  function statusBadge(a) {
    const cls = a.terbit ? "ok" : ["accepted", "presented", "proofread"].includes(a.status) ? "gold" : /revisi/.test(a.status) ? "warn" : a.status === "draft" || a.status === "draft_ready" ? "dim" : "";
    return h("span", { class: "badge " + cls, text: statusLabel(a.tipe, a.status) });
  }
  /** Teks penulis berurut; nama saya ditebalkan, corresponding author bertanda *. */
  function teksPenulis(a, maks = 8) {
    const ps = a.penulis || [];
    const el = h("div", { class: "art-penulis" });
    ps.slice(0, maks).forEach((p, i) => {
      if (i) el.append(", ");
      const nm = p.jenis === "dosen" ? `${p.nama}${p.kode ? " (" + p.kode + ")" : ""}` : p.nama;
      el.append(p.orang_id === me.id ? h("b", { class: "saya", text: nm }) : nm);
      if (p.korespondensi) el.append(h("span", { class: "kor", title: "Corresponding author", text: "*" }));
      if (p.jenis === "mahasiswa") el.append(h("small", { class: "muted", text: " [mhs]" }));
    });
    if (ps.length > maks) el.append(h("span", { class: "muted", text: ` +${ps.length - maks} penulis lain` }));
    return el;
  }
  /** Skor prodi dari satu artikel (bobot indeksasi, sekali per prodi dosen penulis): [[homebase, bobot], …]. */
  function skorRingkas(a) {
    return (a.prodi || []).map((x) => [x.homebase, Number(x.bobot) || 0]).filter(([, v]) => v > 0);
  }

  /* ----------------------------------------------------------- navigasi */
  function renderNav(aktif) {
    const proses = artTampil().filter((a) => !a.terbit).length;
    const usulMasuk = adm() && HUB && HUB.menunggu_semua ? String(HUB.menunggu_semua) : null;
    const items = JEMBATAN
      ? [["#/hub", "Jurnal & Event Hub", "hub"], ...(me.sirisma ? [["./index.html#/", "Buka SIRISMA", "sirisma"]] : [])]
      : [
        ["#/", "Beranda", "beranda"],
        ["#/monitor", "Monitor Artikel", "monitor", proses ? String(proses) : null],
        ["#/terbit", "Artikel Terbit", "terbit"],
        ["#/simulator", "Sinta Simulator", "simulator"],
        ["#/hub", "Jurnal & Event Hub", "hub", usulMasuk],
      ];
    if (!JEMBATAN && eks()) items.push(["#/publikasi", "Kinerja Publikasi", "publikasi"]);
    if (!JEMBATAN && adm()) items.push(["#/kelola", "Kelola", "kelola", "Admin"]);
    const tautan = items.map(([u, t, k, pill]) => h("a", { href: u, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null },
      t, pill ? h("span", { class: "pill", text: pill }) : null));
    const menu = h("div", { class: "nav-lain-menu", role: "menu", hidden: true });
    const tombol = h("button", { type: "button", class: "nav-lain-btn", "aria-haspopup": "true", "aria-expanded": "false" },
      h("span", { class: "nav-lain-teks", text: "Lainnya" }), h("span", { class: "nav-lain-pill pill", hidden: true }), svg("M6 9l6 6 6-6", 16));
    const tutup = () => { menu.hidden = true; tombol.setAttribute("aria-expanded", "false"); };
    tombol.onclick = (e) => { e.stopPropagation(); menu.hidden = !menu.hidden; tombol.setAttribute("aria-expanded", String(!menu.hidden)); };
    menu.addEventListener("click", tutup);
    const lain = h("div", { class: "nav-lain", hidden: true }, tombol, menu);
    $("#mainNav").replaceChildren(...tautan, lain);
    rapikanNav();
  }
  /** Menu atas tanpa geser horizontal: tautan yang tidak muat dipindah ke dropdown "Lainnya ▾" (menu aktif selalu tampil). */
  function rapikanNav() {
    const nav = $("#mainNav");
    const lain = nav.querySelector(".nav-lain");
    if (!lain) return;
    const menu = lain.querySelector(".nav-lain-menu"), tombol = lain.querySelector(".nav-lain-btn");
    const tautan = [...nav.querySelectorAll(":scope > a")];
    tautan.forEach((a) => { a.hidden = false; });
    lain.hidden = true; menu.hidden = true; tombol.setAttribute("aria-expanded", "false");
    const ruang = nav.clientWidth;
    if (!ruang) return;
    const gap = parseFloat(getComputedStyle(nav).columnGap) || 4;
    const lebar = tautan.map((a) => a.getBoundingClientRect().width);
    const total = lebar.reduce((x, w) => x + w, 0) + gap * Math.max(0, tautan.length - 1);
    if (total <= ruang + 1) { menu.replaceChildren(); return; }
    lain.hidden = false;
    let pakai = total + gap + lain.getBoundingClientRect().width;
    // sembunyikan dari belakang; menu aktif dipertahankan
    for (let i = tautan.length - 1; i >= 0 && pakai > ruang + 1; i--) {
      if (tautan[i].classList.contains("active")) continue;
      tautan[i].hidden = true; pakai -= lebar[i] + gap;
    }
    const terapkan = () => {
      const tersembunyi = tautan.filter((a) => a.hidden);
      menu.replaceChildren(...tersembunyi.map((a) => {
        const x = a.cloneNode(true);
        x.hidden = false; x.className = "dropdown-item" + (a.classList.contains("active") ? " active" : ""); x.setAttribute("role", "menuitem");
        return x;
      }));
      const pill = tersembunyi.map((a) => a.querySelector(".pill")).filter(Boolean).filter((p) => /^\d+$/.test(p.textContent));
      const tp = tombol.querySelector(".nav-lain-pill");
      tp.hidden = !pill.length; tp.textContent = pill.length ? String(pill.reduce((x, p) => x + Number(p.textContent), 0)) : "";
    };
    terapkan();
    // koreksi akhir (angka pada tombol "Lainnya", pembulatan): sembunyikan satu lagi bila masih melebar
    for (let i = tautan.length - 1; i >= 0 && nav.scrollWidth > nav.clientWidth + 1; i--) {
      if (tautan[i].hidden || tautan[i].classList.contains("active")) continue;
      tautan[i].hidden = true; terapkan();
    }
  }
  let navRaf = 0;
  window.addEventListener("resize", () => { cancelAnimationFrame(navRaf); navRaf = requestAnimationFrame(rapikanNav); });
  document.addEventListener("click", (e) => {
    const m = document.querySelector("#mainNav .nav-lain-menu");
    if (m && !m.hidden && !e.target.closest(".nav-lain")) { m.hidden = true; document.querySelector("#mainNav .nav-lain-btn").setAttribute("aria-expanded", "false"); }
  });
  document.addEventListener("keydown", (e) => {
    const m = document.querySelector("#mainNav .nav-lain-menu");
    if (e.key === "Escape" && m && !m.hidden) { m.hidden = true; const b = document.querySelector("#mainNav .nav-lain-btn"); b.setAttribute("aria-expanded", "false"); b.focus(); }
  });
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(() => rapikanNav());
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
    else if (me.admin) chips.push(["Admin SIRISMA", "gold"]);
    if (me.eksekutif && me.jabatan && !me.superadmin) chips.push([me.jabatan, "gold"]);
    if (me.kode_dosen) chips.push([`Dosen · ${me.kode_dosen}`, ""]);
    else if (me.nim) chips.push([`Mahasiswa · ${me.nim}`, ""]);
    if (me.homebase) chips.push([`Homebase ${me.homebase}`, "dim"]);
    if (me.kbk) chips.push([`KBK ${me.kbk}`, "dim"]);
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
    const bisa = !!(me && me.admin) && !JEMBATAN;
    $("#btnLihatPengguna").hidden = !bisa || mode === "dosen";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
  }
  function gantiMode(m) {
    mode = m && me.admin ? m : null;
    try { mode ? sessionStorage.setItem("sirisma.tampilan", mode) : sessionStorage.removeItem("sirisma.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? "Pratinjau tampilan dosen aktif." : "Kembali ke tampilan admin.");
    if (mode && /^#\/kelola/.test(location.hash)) location.hash = "#/";
    else route();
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
  window.addEventListener("hashchange", tutupTip);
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

  /** Donut interaktif: arahkan kursor ke irisan / legenda → irisan tersorot, angka di tengah berganti, tooltip Jumlah/Porsi. */
  function donut(segs, pusatTeks, pusatSub) {
    const totAsli = segs.reduce((x, sg) => x + sg.v, 0);
    const tot = totAsli || 1;
    const R = 15.9155, K = 2 * Math.PI * R;
    let off = 0;
    const box = s("svg", { viewBox: "0 0 42 42", role: "img", "aria-label": segs.map((sg) => `${sg.l} ${sg.v}`).join(", ") },
      s("circle", { cx: 21, cy: 21, r: R, fill: "none", stroke: "#e5e9f0", "stroke-width": 6 }));
    const pB = h("b", { text: pusatTeks }), pS = h("span", { text: pusatSub });
    const legend = h("div", { class: "legend" });
    const lepas = () => {
      box.classList.remove("fokus");
      box.querySelectorAll(".seg.on").forEach((c) => c.classList.remove("on"));
      legend.querySelectorAll(".on").forEach((c) => c.classList.remove("on"));
      pB.textContent = pusatTeks; pS.textContent = pusatSub;
    };
    segs.forEach((sg) => {
      const f = sg.v / tot;
      const lg = h("span", { class: "lg" + (sg.v ? "" : " nol") }, h("i", { style: { background: sg.c } }), `${sg.l} ${angka(sg.v)}`);
      legend.append(lg);
      if (!sg.v) return;
      const c = s("circle", { class: "seg", cx: 21, cy: 21, r: R, fill: "none", stroke: sg.c, "stroke-width": 6, "stroke-dasharray": `${f * K} ${K - f * K}`, "stroke-dashoffset": -off * K });
      const sorot = () => { box.classList.add("fokus"); c.classList.add("on"); lg.classList.add("on"); pB.textContent = angka(sg.v); pS.textContent = persen(sg.v, totAsli); };
      const tip = () => isiTip(sg.l, [{ l: "Jumlah artikel", v: angka(sg.v), c: sg.c }, { l: "Porsi", v: persen(sg.v, totAsli) }], `dari ${angka(totAsli)} artikel pada filter ini`);
      pasangTip(c, tip, sorot, lepas);
      pasangTip(lg, tip, sorot, lepas);
      box.append(c);
      off += f;
    });
    return h("div", { class: "donut-box" }, h("div", { class: "donut" }, box, h("div", { class: "pusat" }, h("div", null, pB, pS))), legend);
  }
  /** Daftar bar horizontal bertumpuk: rows = [{l, sub, parts:[{v,c,t}]}]. Arahkan kursor ke baris → sorotan + tooltip rincian. */
  function barList(rows, maks) {
    const jml = (r) => r.parts.reduce((x, p) => x + p.v, 0);
    const mx = maks || Math.max(1, ...rows.map(jml));
    const totSemua = rows.reduce((x, r) => x + jml(r), 0);
    const list = h("div", { class: "blist interaktif" });
    rows.forEach((r) => {
      const tot = jml(r);
      const banyak = r.parts.length > 1;
      const row = h("div", { class: "brow" },
        h("div", { class: "lb" }, r.l, r.sub ? h("small", { text: r.sub }) : null),
        h("div", { class: "tr", role: "img", "aria-label": `${r.l}: ${tot}` }, r.parts.map((p) => p.v ? h("i", { style: { width: (p.v * 100) / mx + "%", background: p.c } }) : null)),
        h("div", { class: "n", text: angka(tot, 1) }));
      pasangTip(row, () => isiTip(r.sub ? `${r.l} · ${r.sub}` : r.l,
        [...(banyak ? r.parts.map((p) => ({ l: p.t || "", v: angka(p.v, 1), c: p.c })) : []),
          { l: banyak ? "Total" : "Jumlah", v: angka(tot, 1), c: banyak ? null : r.parts[0].c, tebal: banyak }],
        `${persen(tot, totSemua)} dari seluruh baris`),
        () => { list.classList.add("fokus"); row.classList.add("on"); }, () => { list.classList.remove("fokus"); row.classList.remove("on"); });
      list.append(row);
    });
    return list;
  }
  /** Kolom per bulan (bertumpuk per tipe). Arahkan kursor ke satu bulan → kolom tersorot + tooltip rincian per tipe. */
  function kolomBulan(data, seri) {
    // data: {1..12: {jurnal:n, prosiding:n, buku:n}}
    const W = 640, H = 230, L = 34, B = 30, T = 14;
    const tot = (m) => seri.reduce((x, sr) => x + ((data[m] || {})[sr.k] || 0), 0);
    const mx = Math.max(4, Math.ceil(Math.max(...Array.from({ length: 12 }, (_, i) => tot(i + 1))) / 4) * 4);
    const semua = Array.from({ length: 12 }, (_, i) => tot(i + 1)).reduce((x, v) => x + v, 0);
    const el = s("svg", { class: "vbar interaktif", viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": "Artikel per bulan" });
    for (let g = 0; g <= 4; g++) {
      const y = H - B - ((H - B - T) * g) / 4;
      el.append(s("line", { x1: L, x2: W - 6, y1: y, y2: y, stroke: "#e5e9f0" }), s("text", { x: L - 6, y: y + 4, "text-anchor": "end", "font-size": 11, fill: "#64748b" }, Math.round((mx * g) / 4)));
    }
    const lebar = (W - L - 10) / 12;
    for (let m = 1; m <= 12; m++) {
      let y = H - B;
      const x = L + 4 + (m - 1) * lebar;
      const g = s("g", { class: "kol" });
      g.append(s("rect", { class: "hit", x, y: T - 6, width: lebar, height: H - B - T + 6, fill: "transparent", rx: 6 }));
      seri.forEach((sr) => {
        const v = (data[m] || {})[sr.k] || 0;
        if (!v) return;
        const hh = ((H - B - T) * v) / mx;
        y -= hh;
        g.append(s("rect", { class: "bar", x: x + 6, y, width: lebar - 12, height: hh, rx: 3, fill: sr.c }));
      });
      const t = tot(m);
      if (t) g.append(s("text", { x: x + lebar / 2, y: y - 4, "text-anchor": "middle", "font-size": 10, fill: "#334155", "font-weight": 700 }, t));
      g.append(s("text", { x: x + lebar / 2, y: H - 10, "text-anchor": "middle", "font-size": 11, fill: "#64748b" }, BULAN[m - 1].slice(0, 3)));
      pasangTip(g, () => isiTip(BULAN[m - 1],
        [...seri.map((sr) => ({ l: sr.l, v: angka((data[m] || {})[sr.k] || 0), c: sr.c })), { l: "Total", v: angka(t), tebal: true }],
        t ? `${persen(t, semua)} dari artikel setahun` : "Belum ada artikel"),
        () => { el.classList.add("fokus"); g.classList.add("on"); }, () => { el.classList.remove("fokus"); g.classList.remove("on"); });
      el.append(g);
    }
    return h("div", null, h("div", { class: "vbar-wrap" }, el),
      h("div", { class: "legend" }, seri.map((sr) => h("span", null, h("i", { style: { background: sr.c } }), sr.l))));
  }
  function tracker(a) {
    const langkah = statusTipe(a.tipe);
    const kini = statusUrut(a.tipe, a.status);
    const tglTerakhir = {};
    (a.riwayat || []).forEach((r) => { tglTerakhir[r.status] = r.tanggal; });
    return h("div", { class: "tracker", role: "list", "aria-label": "Tahapan status" }, langkah.map((x) => {
      const on = x.urutan < kini || (x.urutan === kini && a.terbit);
      const now = x.urutan === kini && !a.terbit;
      return h("div", { class: "tstep" + (on ? " on" : "") + (now ? " now" : ""), role: "listitem", title: x.label },
        h("div", { class: "tdot", text: on ? "✓" : "" }), h("div", { class: "tl", text: x.singkat }),
        h("div", { class: "td", text: tglTerakhir[x.kode] ? tglIndo(tglTerakhir[x.kode], true).replace(/ \d{4}$/, "") : "" }));
    }));
  }

  /* ================================================================ BERANDA */
  const F = { tahun: String(new Date().getFullYear()), bulan: "", sumber: "", kbk: "", hb: "", cari: "" };
  let pgUpdate = { page: 1, size: 10 };

  async function beranda() {
    renderNav("beranda");
    memuat("Memuat ringkasan…");
    let R;
    try { R = await ringkasan(F.tahun); } catch (e) { return halamanError("Tidak dapat memuat ringkasan", pesanError(e)); }
    const tahunOps = Array.from(new Set([String(new Date().getFullYear()), ...((R.tahun_tersedia || []).map(String))])).sort().reverse();
    const sapaan = (me.nama || "").split(" ")[0] || "Bapak/Ibu";
    const hero = h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("div", { class: "eyebrow", text: "SIRISMA · MyDTGD" }),
      h("h1", { text: `Selamat datang, ${sapaan}` }),
      h("p", { text: "Sistem Informasi Riset dan Monitoring Artikel — pantau progres artikel, publikasi terbit, dan kontribusinya terhadap skor SINTA program studi Departemen Teknik Geodesi FT UGM." }),
      h("div", { class: "actions" },
        h("nav", { class: "seg", "aria-label": "Pilih tahun" }, [["", "Semua"], ...tahunOps.map((t) => [t, t])].map(([v, t]) =>
          h("button", { type: "button", class: F.tahun === v ? "active" : null, "aria-pressed": String(F.tahun === v), text: t, on: { click: () => { F.tahun = v; pgUpdate.page = 1; beranda(); } } }))),
        me.dosen ? h("button", { class: "btn btn-gold", type: "button", on: { click: () => formArtikel(null) } }, svg(IKON.tambah, 16), "Tambah artikel") : null,
        h("a", { class: "btn btn-outline", href: "#/monitor" }, svg(IKON.jurnal, 16), "Monitor artikel")),
      h("div", { class: "hero-meta" },
        me.superadmin && !mode ? h("span", { class: "badge gold", text: "Superadmin · semua artikel" }) : null,
        me.eksekutif && me.jabatan && !me.superadmin && !mode ? h("span", { class: "badge gold", text: me.jabatan }) : null,
        me.homebase ? h("span", { class: "badge", text: `Homebase ${me.homebase}` }) : null,
        me.kbk ? h("span", { class: "badge", text: `KBK ${me.kbk}` }) : null,
        h("span", { class: "badge", text: `${artTampil().length} artikel ${mode || !adm() ? "Anda" : "tercatat"}` })));

    const thTeks = F.tahun ? `tahun ${F.tahun}` : "semua tahun";
    const kartuProdi = (hb, accent) => {
      const b = (R.dasar || {})[hb] || {}, p = (R.prodi || {})[hb] || {};
      return h("button", { type: "button", class: "prodi-card", style: { "--accent": accent }, title: "Lihat rincian skor (Metrics Score)", on: { click: () => dialogMetrics([hb], R) } },
        h("div", { class: "nm", text: PRODI[hb] }),
        h("div", { class: "base angka" }, angka(b.overall), h("small", { text: "SINTA Score Overall" })),
        h("div", { class: "delta" }, h("span", { class: "t", title: "Artikel Published", text: `+${angka(p.terbit || 0, 1)} terbit` }),
          h("span", { class: "p", title: "Artikel dalam proses (belum terbit)", text: `+${angka(p.potensi || 0, 1)} potensi` })),
        h("div", { class: "foot", text: `${p.artikel_terbit || 0} artikel terbit · ${p.artikel_proses || 0} dalam proses` }));
    };
    const tot = (k) => ["S1", "S2", "S3"].reduce((x, hb) => x + Number(((k === "base" ? (R.dasar || {})[hb] : (R.prodi || {})[hb]) || {})[k === "base" ? "overall" : k] || 0), 0);
    const dasarTgl = ((R.dasar || {}).S1 || {}).per_tanggal;
    const skorSection = h("div", null,
      h("div", { class: "section-head" }, h("h2", { text: "Skor SINTA Program Studi" }),
        h("button", { class: "linkbtn small", type: "button", text: "Bagaimana skor dihitung?", on: { click: dialogAturanSkor } })),
      h("div", { class: "prodi-grid" },
        h("button", { type: "button", class: "prodi-card dept", title: "Lihat rincian skor (Metrics Score)", on: { click: () => dialogMetrics(["S1", "S2", "S3"], R) } },
          h("div", { class: "nm", text: "Departemen (S1 + S2 + S3)" }),
          h("div", { class: "base angka", text: angka(tot("base")) }),
          h("div", { class: "delta" }, h("span", { class: "t", text: `+${angka(tot("terbit"), 1)} terbit` }), h("span", { class: "p", text: `+${angka(tot("potensi"), 1)} potensi` })),
          h("div", { class: "foot", text: `Skor dasar SINTA per ${tglIndo(dasarTgl)} · tambahan dari artikel ${thTeks}` })),
        kartuProdi("S1", "var(--s1)"), kartuProdi("S2", "var(--s2)"), kartuProdi("S3", "var(--s3)")));

    // Kontribusi saya
    const milikTahun = artTampil().filter((a) => (!F.tahun || String(a.tahun) === F.tahun) && (a.milik || a.saya_penulis));
    const ks = milikTahun.map((a) => ({ a, k: a._skorSaya })).filter((x) => x.k);
    const sum = (arr, f) => arr.reduce((x, y) => x + (Number(f(y)) || 0), 0);
    const kontribusiSaya = me.dosen ? h("div", null,
      h("div", { class: "section-head" }, h("h2", { text: `Kontribusi saya · ${thTeks}` })),
      h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: String(milikTahun.length) }), h("span", { text: "Artikel saya" }), h("small", { text: `${milikTahun.filter((a) => a.terbit).length} terbit` })),
        h("div", { class: "stat", style: { "--accent": "var(--terbit)", "--accent-ink": "var(--terbit)" } }, h("b", { text: angka(sum(ks.filter((x) => x.a.terbit), (x) => x.k.skor), 1) }), h("span", { text: "Skor pribadi (terbit)" })),
        h("div", { class: "stat", style: { "--accent": "var(--potensi)", "--accent-ink": "var(--potensi)" } }, h("b", { text: angka(sum(ks.filter((x) => !x.a.terbit), (x) => x.k.skor), 1) }), h("span", { text: "Potensi skor pribadi" })),
        h("div", { class: "stat" }, h("b", { text: angka(sum(ks.filter((x) => x.a.terbit), (x) => x.k.effort), 1) }), h("span", { text: "Effort point (terbit)" }),
          h("small", { text: `${angka(sum(ks, (x) => x.k.effort), 1)} termasuk proses` })),
        h("div", { class: "stat" }, h("b", { text: String(milikTahun.filter((a) => a.sumber !== "sirisma").length) }), h("span", { text: "Endorse skripsi/tesis" }))),
      h("p", { class: "muted small", style: { "margin-top": "-8px" }, text: "Skor pribadi mengikuti peran Anda (single / first / member, Sinta Score Simulator); skor prodi dihitung per artikel × bobot indeksasi." })) : null;

    // Filter & grafik
    const pakaiAnalitik = eks() && Array.isArray(R.analitik);
    const sumberRows = pakaiAnalitik ? R.analitik : artTampil().filter((a) => !F.tahun || String(a.tahun) === F.tahun).map((a) => ({
      id: a.id, tipe: a.tipe, indeksasi: a.indeksasi, status: a.status, terbit: a.terbit, sumber: a.sumber, tahun: a.tahun,
      bulan: new Date(a.terbit && a.tanggal_terbit ? a.tanggal_terbit : a.created_at).getMonth() + 1,
      mahasiswa: (a.penulis || []).some((p) => p.jenis === "mahasiswa"), kontribusi: a.kontribusi || [] }));
    const cocok = (r) => (!F.bulan || String(r.bulan) === F.bulan) && (!F.sumber || r.sumber === F.sumber)
      && (!F.kbk || r.kontribusi.some((k) => k.kbk === F.kbk)) && (!F.hb || r.kontribusi.some((k) => k.homebase === F.hb))
      && (!F.cari || r.kontribusi.some((k) => `${k.kode} ${k.nama}`.toLowerCase().includes(F.cari.toLowerCase())));
    const rows = sumberRows.filter(cocok);

    const filterBar = h("div", { class: "filters" },
      fSel("Jenis artikel", [["", "Semua jenis"], ...Object.entries(SUMBER)], F.sumber, (v) => { F.sumber = v; beranda(); }),
      fSel("Bulan", [["", "Semua bulan"], ...BULAN.map((b, i) => [String(i + 1), b])], F.bulan, (v) => { F.bulan = v; beranda(); }),
      pakaiAnalitik ? fSel("KBK", [["", "Semua KBK"], ["Geodesi", "Geodesi"], ["Geoinformatika", "Geoinformatika"]], F.kbk, (v) => { F.kbk = v; beranda(); }) : null,
      pakaiAnalitik ? fSel("Homebase", [["", "Semua homebase"], ["S1", "S1"], ["S2", "S2"], ["S3", "S3"]], F.hb, (v) => { F.hb = v; beranda(); }) : null,
      pakaiAnalitik ? h("div", { class: "field grow" }, h("label", { text: "Cari dosen" }),
        h("input", { class: "input", type: "search", placeholder: "Kode atau nama dosen…", value: F.cari,
          on: { change: (e) => { F.cari = e.target.value.trim(); beranda(); } } })) : null,
      h("span", { class: "muted small", text: pakaiAnalitik ? `Analitik departemen · ${rows.length} artikel` : `Artikel Anda · ${rows.length} artikel` }));

    // status per tipe
    const statusRows = [];
    ["jurnal", "prosiding", "buku"].forEach((t) => statusTipe(t).forEach((x) => {
      const n = rows.filter((r) => r.tipe === t && r.status === x.kode).length;
      if (n) statusRows.push({ l: x.label, sub: TIPE[t], parts: [{ v: n, c: x.kode === "published" ? "var(--green-600)" : WARNA_TIPE[t], t: x.label }] });
    }));
    const indRows = D.ind.map((x) => ({ l: x.label, sub: TIPE[x.tipe], parts: [{ v: rows.filter((r) => r.indeksasi === x.kode && r.terbit).length, c: "var(--green-600)", t: "Terbit" },
      { v: rows.filter((r) => r.indeksasi === x.kode && !r.terbit).length, c: "#94a3b8", t: "Proses" }] })).filter((r) => r.parts[0].v + r.parts[1].v);
    const mhs = { skripsi: 0, tesis: 0, orig: 0, tanpa: 0 };
    rows.forEach((r) => { if (r.sumber === "skripsi") mhs.skripsi++; else if (r.sumber === "tesis") mhs.tesis++; else if (r.mahasiswa) mhs.orig++; else mhs.tanpa++; });
    const bln = {};
    rows.forEach((r) => { if (!r.bulan) return; (bln[r.bulan] = bln[r.bulan] || {})[r.tipe] = ((bln[r.bulan] || {})[r.tipe] || 0) + 1; });

    const grafik = h("div", { class: "chart-grid", style: { "margin-top": "4px" } },
      h("div", { class: "card" }, h("h2", null, "Status artikel ", h("span", { class: "muted", text: "· semua tahap" })),
        statusRows.length ? barList(statusRows) : h("p", { class: "muted", text: "Belum ada artikel pada filter ini." })),
      h("div", { class: "card" }, h("h2", { text: "Keterlibatan mahasiswa" }),
        donut([{ l: "Endorse skripsi", v: mhs.skripsi, c: "#0e7490" }, { l: "Endorse tesis", v: mhs.tesis, c: "#7c3aed" },
          { l: "Original + mahasiswa", v: mhs.orig, c: "#f59e0b" }, { l: "Tanpa mahasiswa", v: mhs.tanpa, c: "#cbd5e1" }],
          String(mhs.skripsi + mhs.tesis + mhs.orig), "dengan mahasiswa")));
    const grafik2 = h("div", { class: "grid grid-cols-2", style: { "margin-top": "16px" } },
      h("div", { class: "card" }, h("h2", null, "Indeksasi ", h("span", { class: "muted", text: "· terbit vs proses" })),
        indRows.length ? barList(indRows) : h("p", { class: "muted", text: "Belum ada data." }),
        h("div", { class: "legend" }, h("span", null, h("i", { style: { background: "var(--green-600)" } }), "Terbit"), h("span", null, h("i", { style: { background: "#94a3b8" } }), "Dalam proses"))),
      h("div", { class: "card" }, h("h2", null, "Artikel per bulan ", h("span", { class: "muted", text: "· dicatat / terbit" })),
        kolomBulan(bln, [{ k: "jurnal", l: "Jurnal", c: "#1b5fd1" }, { k: "prosiding", l: "Prosiding", c: "#15803d" }, { k: "buku", l: "Buku", c: "#c53030" }])));

    // Matriks kontribusi dosen (pejabat/admin)
    let matriks = null;
    if (pakaiAnalitik) {
      const per = {};
      rows.forEach((r) => r.kontribusi.forEach((k) => {
        if (F.kbk && k.kbk !== F.kbk) return;
        if (F.hb && k.homebase !== F.hb) return;
        const x = per[k.kode] = per[k.kode] || { kode: k.kode, nama: k.nama, hb: k.homebase, kbk: k.kbk, n: 0, t: 0, st: 0, sp: 0, ef: 0 };
        x.n++; if (r.terbit) { x.t++; x.st += Number(k.skor) || 0; x.ef += Number(k.effort) || 0; } else x.sp += Number(k.skor) || 0;
      }));
      const list = Object.values(per).sort((a, b) => b.st - a.st || b.n - a.n);
      const mx = Math.max(1, ...list.map((x) => x.n));
      const heat = (v) => h("span", { class: "heatcell", style: { background: `rgba(27,95,209,${Math.max(0.08, (v / mx) * 0.85)})`, color: v / mx > 0.5 ? "#fff" : "#0f172a" }, text: String(v) });
      matriks = h("div", { class: "card", style: { "margin-top": "16px" } },
        h("div", { class: "split" }, h("h2", { style: { margin: 0 }, text: "Matriks kontribusi dosen" }),
          h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => unduhCsv(`sirisma-kontribusi-${F.tahun || "semua"}.csv`,
            [["Kode", "Nama", "Homebase", "KBK", "Artikel", "Terbit", "Skor pribadi terbit", "Potensi pribadi", "Effort"].map(csvEsc).join(";"),
             ...list.map((x) => [x.kode, x.nama, x.hb, x.kbk, x.n, x.t, x.st, x.sp, x.ef].map(csvEsc).join(";"))]) } }, svg(IKON.unduh, 14), "CSV")),
        h("p", { class: "muted small", style: { margin: "4px 0 10px" }, text: "Jumlah artikel per dosen, skor pribadi sesuai perannya (single/first/member), dan effort point — tanpa judul artikel." }),
        list.length ? h("div", { class: "table-wrap", style: { "max-height": "420px" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["No", "Dosen", "Homebase", "Artikel", "Terbit", "Skor pribadi", "Potensi", "Effort"].map((t) => h("th", { text: t })))),
          h("tbody", null, list.map((x, i) => h("tr", { class: x.kode === me.kode_dosen ? "saya" : null },
            h("td", { class: "muted", text: String(i + 1) }), h("td", null, h("b", { text: x.kode }), " ", x.nama, h("div", { class: "muted small", text: x.kbk || "" })),
            h("td", null, hbBadge(x.hb)), h("td", null, heat(x.n)), h("td", { class: "num", text: String(x.t) }),
            h("td", { class: "num", text: angka(x.st, 1) }), h("td", { class: "num", text: angka(x.sp, 1) }), h("td", { class: "num", text: angka(x.ef, 1) }))))))
          : h("p", { class: "muted", text: "Belum ada data." }));
    }

    // Update artikel terakhir (artikel yang boleh dilihat)
    const upd = artTampil().filter((a) => (!F.tahun || String(a.tahun) === F.tahun) && (!F.sumber || a.sumber === F.sumber))
      .sort((a, b) => String(b.updated_at).localeCompare(String(a.updated_at)));
    const tbody = h("tbody"), pagerBox = h("div");
    const isiUpd = () => {
      tbody.replaceChildren(...(upd.length ? potong(upd, pgUpdate).map((a) => h("tr", { class: "click", tabindex: "0", on: { click: () => detailArtikel(a.id), keydown: (e) => { if (e.key === "Enter") detailArtikel(a.id); } } },
        h("td", null, h("div", { style: { "font-weight": "700", color: "var(--ink-900)" }, text: a.judul }), h("div", { class: "muted small", text: a.venue || "Target belum ditentukan" })),
        h("td", null, h("div", { class: "art-badges" }, tipeBadge(a.tipe), indBadge(a.indeksasi))),
        h("td", null, statusBadge(a)),
        h("td", null, skorRingkas(a).map(([hb, v]) => h("div", null, hbBadge(hb), " ", h("b", { class: "angka", text: "+" + angka(v, 1) })))),
        h("td", { class: "nowrap muted small", text: tglIndo(a.updated_at, true) })))
        : [h("tr", null, h("td", { colspan: 5, class: "muted", style: { "text-align": "center", padding: "24px" }, text: "Belum ada artikel." }))]));
      pagerBox.replaceChildren(pager(upd.length, pgUpdate, isiUpd, [10, 20, 50]));
    };
    isiUpd();
    const updateCard = h("div", { class: "card", style: { "margin-top": "16px" } },
      h("div", { class: "split" }, h("h2", { style: { margin: 0 }, text: adm() ? "Update artikel departemen" : "Update artikel saya" }),
        h("a", { class: "btn btn-sm btn-outline", href: "#/monitor", text: "Buka Monitor Artikel" })),
      h("div", { class: "table-wrap", style: { "margin-top": "12px" } }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Judul & target", "Jenis", "Status", "Skor prodi", "Diperbarui"].map((t) => h("th", { text: t })))), tbody)),
      pagerBox);

    tampil(hero, skorSection, kontribusiSaya,
      h("div", { class: "section-head" }, h("h2", { text: pakaiAnalitik ? "Analitik artikel departemen" : "Analitik artikel saya" })),
      filterBar, grafik, grafik2, matriks, updateCard);
  }

  /** Rincian skor prodi seperti "Metrics Score" profil SINTA: indeksasi × bobot × jumlah artikel. */
  function dialogMetrics(hbs, R) {
    const rinci = (R.rincian || []).filter((x) => hbs.includes(x.homebase));
    const per = {};
    rinci.forEach((x) => { const t = per[x.indeksasi] = per[x.indeksasi] || { terbit: 0, proses: 0 }; t.terbit += x.terbit; t.proses += x.proses; });
    const rows = D.ind.filter((x) => per[x.kode]).map((x) => ({ x, ...per[x.kode] }));
    const tot = rows.reduce((a, r) => ({ t: a.t + r.terbit * r.x.bobot, p: a.p + r.proses * r.x.bobot }), { t: 0, p: 0 });
    const judul = hbs.length > 1 ? "Departemen (S1 + S2 + S3)" : PRODI[hbs[0]];
    bukaBesar(`Rincian skor · ${judul}`, `Metrics Score · ${R.tahun ? "tahun " + R.tahun : "semua tahun"}`,
      h("div", { class: "grid", style: { gap: "12px" } },
        h("p", { class: "muted small", text: "Seperti tabel Metrics Score di profil SINTA: total = jumlah artikel × bobot. Satu artikel dihitung sekali per prodi bila memuat dosen ber-homebase prodi tersebut." + (hbs.length > 1 ? " Pada baris departemen, artikel lintas prodi terhitung di tiap prodi." : "") }),
        rows.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Indeksasi", "Bobot", "Terbit", "Total terbit", "Proses", "Potensi"].map((t) => h("th", { text: t })))),
          h("tbody", null, rows.map((r) => h("tr", null, h("td", null, h("b", { text: r.x.label }), h("div", { class: "muted small", text: TIPE[r.x.tipe] })),
            h("td", { class: "num", text: angka(r.x.bobot, 1) }), h("td", { class: "num", text: String(r.terbit) }), h("td", { class: "num", style: { color: "var(--terbit)" }, text: angka(r.terbit * r.x.bobot, 1) }),
            h("td", { class: "num", text: String(r.proses) }), h("td", { class: "num", style: { color: "var(--potensi)" }, text: angka(r.proses * r.x.bobot, 1) })))),
          h("tfoot", null, h("tr", null, h("td", { colspan: 3, style: { "font-weight": "800" }, text: "Jumlah" }),
            h("td", { class: "num", style: { color: "var(--terbit)" }, text: "+" + angka(tot.t, 1) }), h("td"), h("td", { class: "num", style: { color: "var(--potensi)" }, text: "+" + angka(tot.p, 1) })))))
          : h("div", { class: "notice info", text: "Belum ada artikel pada periode ini." })),
      [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => $("#dialogBesar").close() } })]);
  }

  function dialogAturanSkor() {
    const grup = { jurnal_int: "Jurnal internasional", jurnal_nas: "Jurnal nasional", prosiding: "Prosiding", buku: "Buku" };
    bukaBesar("Aturan skor SINTA di SIRISMA", "Sinta Score",
      h("div", { class: "grid", style: { gap: "12px" } },
        h("div", { class: "notice info" }, svg(IKON.info, 18), h("span", null,
          h("b", { text: "Skor prodi" }), " mengikuti Metrics Score SINTA: setiap artikel menambah ", h("b", { text: "bobot" }), " indeksasinya (mis. Q1 = 40) satu kali untuk tiap prodi yang memiliki minimal satu dosen penulis ber-homebase prodi itu (jumlah artikel × bobot). ",
          "Artikel Published menambah skor (terbit); yang belum terbit dihitung sebagai potensi. ",
          h("b", { text: "Skor pribadi" }), " dosen mengikuti Sinta Score Simulator: Single (satu-satunya penulis), First (penulis pertama), atau Member.")),
        tabelSkor(grup),
        D.ind.some((x) => x.catatan && x.aktif) ? h("p", { class: "muted small", text: "Baris bertanda * belum ada di tabel skor resmi (dipertahankan dari SIRISMA lama) — superadmin dapat mengubahnya di menu Kelola." }) : null),
      [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => $("#dialogBesar").close() } })]);
  }
  function tabelSkor(grup) {
    return h("div", { class: "table-wrap" }, h("table", { class: "data" },
      h("thead", null, h("tr", null, ["Indeksasi", "Kelompok", "Bobot prodi", "Single", "First", "Member", "Effort"].map((t) => h("th", { text: t })))),
      h("tbody", null, D.ind.filter((x) => x.aktif).map((x) => h("tr", null, h("td", null, h("b", { text: x.label + (x.catatan ? " *" : "") })),
        h("td", { class: "muted", text: grup[x.grup] || x.grup }), h("td", { class: "num", text: angka(x.bobot, 1) }), h("td", { class: "num", text: angka(x.skor_single, 1) }), h("td", { class: "num", text: angka(x.skor_first, 1) }),
        h("td", { class: "num", text: angka(x.skor_member, 1) }), h("td", { class: "num", text: angka(x.effort, 1) }))))));
  }

  /* ================================================================ MONITOR ARTIKEL */
  const FM = { cari: "", tahun: "", tipe: "", urut: "terbaru", milik: false, page: 1, size: 5 };
  function monitor() {
    renderNav("monitor");
    const semua = artTampil().filter((a) => !a.terbit);
    const tahunOps = Array.from(new Set(semua.map((a) => String(a.tahun_target)))).sort().reverse();
    const list = h("div"), pagerBox = h("div");
    const cari = h("input", { class: "input", type: "search", placeholder: "Cari judul, jurnal, atau penulis…", value: FM.cari,
      on: { input: debounce((e) => { FM.cari = e.target.value; FM.page = 1; isi(); }, 200) } });
    function isi() {
      const c = FM.cari.trim().toLowerCase();
      let rows = semua.filter((a) => (!c || a._cari.includes(c)) && (!FM.tahun || String(a.tahun_target) === FM.tahun) && (!FM.tipe || a.tipe === FM.tipe)
        && (!FM.milik || a.milik));
      const urut = {
        terbaru: (a, b) => String(b.created_at).localeCompare(String(a.created_at)),
        update: (a, b) => String(b.updated_at).localeCompare(String(a.updated_at)),
        status: (a, b) => statusUrut(b.tipe, b.status) / statusTipe(b.tipe).length - statusUrut(a.tipe, a.status) / statusTipe(a.tipe).length,
        indeks: (a, b) => ((D.imap[a.indeksasi] || {}).urutan || 99) - ((D.imap[b.indeksasi] || {}).urutan || 99),
        skor: (a, b) => ((b._skorSaya || {}).skor || 0) - ((a._skorSaya || {}).skor || 0),
      }[FM.urut];
      rows = rows.sort(urut);
      list.replaceChildren(...(rows.length ? potong(rows, FM).map(kartuArtikel)
        : [h("div", { class: "empty" }, h("h3", { text: semua.length ? "Tidak ada artikel yang sesuai filter." : "Belum ada artikel dalam proses." }),
          h("p", { class: "muted", style: { "margin-top": "6px" }, text: "Artikel yang sudah Published pindah ke menu Artikel Terbit." }))]));
      pagerBox.replaceChildren(rows.length ? pager(rows.length, FM, () => { isi(); window.scrollTo({ top: 0, behavior: "smooth" }); }, [5, 10, 20, 50]) : "");
    }
    const perluCek = semua.filter((a) => !a.urutan_dicek && bisaUbah(a)).length;
    tampil(
      pageHead("Monitor Artikel", "Artikel dalam proses", "Pantau progres, rekam jejak status, dan kelola artikel yang belum terbit.",
        me.dosen ? h("button", { class: "btn btn-primary", type: "button", on: { click: () => formArtikel(null) } }, svg(IKON.tambah, 16), "Tambah artikel") : null),
      perluCek ? h("div", { class: "notice warn" }, svg(IKON.info, 18), h("span", null, `${perluCek} artikel hasil impor dari spreadsheet lama perlu dicek urutan penulisnya `,
        "(spreadsheet lama tidak menyimpan urutan penulis; urutan & corresponding author menentukan skor SINTA). Buka ", h("b", { text: "Ubah" }), " lalu simpan, atau tekan ",
        h("b", { text: "Urutan sudah benar" }), ".")) : null,
      h("div", { class: "filters" },
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), cari),
        fSel("Tahun target", [["", "Semua tahun"], ...tahunOps.map((t) => [t, t])], FM.tahun, (v) => { FM.tahun = v; FM.page = 1; isi(); }),
        fSel("Tipe", [["", "Semua tipe"], ...Object.entries(TIPE)], FM.tipe, (v) => { FM.tipe = v; FM.page = 1; isi(); }),
        fSel("Urutkan", [["terbaru", "Terbaru dicatat"], ["update", "Terakhir diperbarui"], ["status", "Tahap terjauh"], ["indeks", "Indeksasi"], ["skor", "Skor saya"]], FM.urut, (v) => { FM.urut = v; isi(); }),
        h("label", { class: "switch", style: { height: "38px" } }, h("input", { type: "checkbox", checked: FM.milik, on: { change: (e) => { FM.milik = e.target.checked; FM.page = 1; isi(); } } }), "Hanya yang saya buat")),
      list, pagerBox);
    isi();
  }

  function kartuArtikel(a) {
    const k = a._skorSaya;
    const dicatat = (a.riwayat || []).length ? a.riwayat[a.riwayat.length - 1].tanggal : a.updated_at;
    return h("article", { class: "card art", style: { "--accent": WARNA_TIPE[a.tipe] } },
      h("div", { class: "art-info" },
        h("div", { class: "art-badges" }, tipeBadge(a.tipe), indBadge(a.indeksasi), statusBadge(a),
          a.sumber !== "sirisma" ? h("span", { class: "badge sumber-badge", text: SUMBER[a.sumber] }) : null,
          k ? h("span", { class: "badge gold", title: `Peran Anda: ${SKOR.PERAN_LABEL[k.peran]}` }, `Skor pribadi +${angka(k.skor, 1)}`) : null),
        h("h3", { text: a.judul }),
        h("div", { class: "venue", text: `${a.venue || "Target jurnal/prosiding belum ditentukan"} · target ${a.tahun_target}` }),
        teksPenulis(a),
        a.endorse ? h("div", { class: "muted small", text: `Endorse ${a.endorse.jenis}: ${a.endorse.nama} (${a.endorse.nim})` }) : null,
        !a.urutan_dicek && bisaUbah(a) ? h("div", { class: "cek-urutan" }, "Periksa urutan penulis & corresponding author (data impor).",
          h("button", { class: "linkbtn", type: "button", text: "Urutan sudah benar", on: { click: () => konfirmasiUrutan(a) } })) : null,
        a.catatan ? h("div", { class: "art-catatan", text: a.catatan }) : null,
        h("div", { class: "art-foot" }, h("span", { text: `Dicatat ${tglIndo(a.created_at, true)}${a.pemilik ? " · pemilik " + a.pemilik : ""}` }),
          h("span", { text: `Status diperbarui ${tglIndo(dicatat, true)}` }))),
      h("div", { class: "art-side" }, tracker(a),
        h("div", { class: "art-actions" },
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Detail", on: { click: () => detailArtikel(a.id) } }),
          bisaUbah(a) ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => perbaruiStatus(a) } }, svg(IKON.status, 14), "Perbarui status") : null,
          bisaUbah(a) ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formArtikel(a) } }, svg(IKON.pena, 14), "Ubah") : null,
          bisaHapus(a) ? h("button", { class: "btn btn-sm btn-danger", type: "button", "aria-label": "Hapus artikel", on: { click: () => hapusArtikel(a) } }, svg(IKON.hapus, 14)) : null)));
  }

  async function konfirmasiUrutan(a) {
    try { await q(S().rpc("konfirmasi_urutan", { p_id: a.id })); toast("Urutan penulis ditandai sudah benar.", "ok"); await muatUlangArtikel(); route(); }
    catch (e) { toast(pesanError(e), "bad"); }
  }
  async function hapusArtikel(a) {
    const ok = await dialog({ title: "Hapus artikel?", body: a.judul, ok: "Hapus permanen", danger: true,
      catatan: a.sumber !== "sirisma" ? "Artikel ini berasal dari endorse SIPINTAS; setelah dihapus pembimbing dapat meng-endorse ulang dari kartu SIPINTAS." : "Seluruh riwayat status artikel ikut terhapus." });
    if (!ok) return;
    try {
      await q(S().rpc("hapus_artikel", { p_id: a.id }));
      if ($("#dialogBesar").open) $("#dialogBesar").close();
      toast("Artikel dihapus.", "ok");
      await muatUlangArtikel(); route();
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ PERBARUI STATUS (cepat) */
  function perbaruiStatus(a) {
    const ops = statusTipe(a.tipe);
    const kini = statusUrut(a.tipe, a.status);
    const sel = h("select", { class: "input", id: "st-status" }, ops.map((x) => h("option", { value: x.kode, selected: x.urutan === Math.min(kini + 1, ops.length), text: x.label + (x.kode === a.status ? " (saat ini)" : "") })));
    const tgl = h("input", { class: "input", type: "date", id: "st-tgl", value: hariIni(), max: hariIni() });
    const url = h("input", { class: "input", type: "url", id: "st-url", placeholder: "https://doi.org/…", value: a.url_publikasi || "" });
    const boxUrl = h("div", { class: "field" }, h("label", { for: "st-url", text: "URL artikel terbit (DOI/tautan) *" }), url);
    const sinkron = () => { boxUrl.hidden = sel.value !== "published"; };
    sel.addEventListener("change", sinkron); sinkron();
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan status");
    const { tutup } = bukaBesar("Perbarui status", a.judul.length > 90 ? a.judul.slice(0, 90) + "…" : a.judul,
      h("div", { class: "grid", style: { gap: "12px" } }, tracker(a),
        h("div", { class: "form-grid" }, h("div", { class: "field" }, h("label", { for: "st-status", text: "Status baru" }), sel),
          h("div", { class: "field" }, h("label", { for: "st-tgl", text: "Tanggal perubahan status" }), tgl, h("span", { class: "hint", text: "Boleh dimundurkan bila status sudah berubah beberapa hari lalu." }))),
        boxUrl),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = async () => {
      if (sel.value === "published" && !urlAman(url.value)) return toast("URL artikel terbit wajib diisi (diawali https://).", "bad");
      btn.disabled = true;
      try {
        await q(S().rpc("simpan_artikel", { p_id: a.id, p_versi: a.updated_at, p: {
          judul: a.judul, tipe: a.tipe, indeksasi: a.indeksasi, venue: a.venue, tahun_target: a.tahun_target, catatan: a.catatan,
          status: sel.value, tanggal_status: tgl.value || null, url_publikasi: sel.value === "published" ? url.value.trim() : a.url_publikasi,
          tanggal_terbit: sel.value === "published" ? tgl.value || null : null } }));
        tutup(true);
        toast(sel.value === "published" ? "Selamat! Artikel tercatat terbit dan pindah ke Artikel Terbit." : `Status diperbarui: ${statusLabel(a.tipe, sel.value)}.`, "ok");
        await muatUlangArtikel(); route();
      } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }

  /* ================================================================ FORM ARTIKEL */
  async function formArtikel(a) {
    try { await dosenList(); } catch (e) { return toast(pesanError(e), "bad"); }
    hubData().catch(() => {});
    const baru = !a;
    const thIni = new Date().getFullYear();
    const st = {
      judul: a ? a.judul : "", tipe: a ? a.tipe : "jurnal", indeksasi: a ? a.indeksasi : "", venue: a ? a.venue || "" : "",
      tahun_target: a ? a.tahun_target : thIni, status: a ? a.status : "draft", url: a ? a.url_publikasi || "" : "",
      tanggal_terbit: a && a.tanggal_terbit ? a.tanggal_terbit : "", catatan: a ? a.catatan || "" : "", tanggal_status: hariIni(),
      penulis: a ? a.penulis.map((p) => ({ jenis: p.jenis, orang_id: p.orang_id, niu: p.niu, nama: p.nama, kode: p.kode, nim: p.nim, afiliasi: p.afiliasi || "", korespondensi: !!p.korespondensi }))
        : (me.dosen ? [{ jenis: "dosen", orang_id: me.id, nama: me.nama, kode: me.kode_dosen, korespondensi: false }] : []),
    };
    const awal = JSON.stringify(st);
    const kotorForm = () => JSON.stringify(st) !== awal;

    const fJudul = h("textarea", { class: "input", id: "f-judul", rows: 2, placeholder: "Judul artikel / buku", value: st.judul, on: { input: (e) => { st.judul = e.target.value; } } });
    const segTipe = h("div", { class: "seg", role: "radiogroup", "aria-label": "Tipe artikel" });
    const fInd = h("select", { class: "input", id: "f-ind", on: { change: (e) => { st.indeksasi = e.target.value; gambarSkor(); } } });
    const fStatus = h("select", { class: "input", id: "f-status", on: { change: (e) => { st.status = e.target.value; sinkronStatus(); } } });
    const thOps = Array.from(new Set([thIni - 1, thIni, thIni + 1, thIni + 2, Number(st.tahun_target)])).sort();
    const fTahun = h("select", { class: "input", id: "f-tahun", on: { change: (e) => { st.tahun_target = Number(e.target.value); } } },
      thOps.map((t) => h("option", { value: t, selected: t === Number(st.tahun_target), text: String(t) })));
    const dl = h("datalist", { id: "dl-venue" });
    const fVenue = h("input", { class: "input", id: "f-venue", list: "dl-venue", placeholder: "Nama jurnal / prosiding / penerbit (opsional)", value: st.venue, on: { input: (e) => { st.venue = e.target.value; } } });
    const fTglStatus = h("input", { class: "input", type: "date", id: "f-tglst", value: st.tanggal_status, max: hariIni(), on: { change: (e) => { st.tanggal_status = e.target.value; } } });
    const fUrl = h("input", { class: "input", type: "url", id: "f-url", placeholder: "https://doi.org/…", value: st.url, on: { input: (e) => { st.url = e.target.value; } } });
    const fTglTerbit = h("input", { class: "input", type: "date", id: "f-tglterbit", value: st.tanggal_terbit, max: hariIni(), on: { change: (e) => { st.tanggal_terbit = e.target.value; } } });
    const fCatatan = h("textarea", { class: "input", id: "f-catatan", rows: 3, placeholder: "Catatan / kendala (opsional) — mis. menunggu dana proofread, revisi minor reviewer 2", value: st.catatan, on: { input: (e) => { st.catatan = e.target.value; } } });
    const boxTerbit = h("div", { class: "form-grid" },
      h("div", { class: "field" }, h("label", { for: "f-url", text: "URL artikel terbit (DOI/tautan) *" }), fUrl),
      h("div", { class: "field" }, h("label", { for: "f-tglterbit", text: "Tanggal terbit" }), fTglTerbit, h("span", { class: "hint", text: "Kosong = tanggal perubahan status." })));
    const boxTglStatus = h("div", { class: "field" }, h("label", { for: "f-tglst", text: "Tanggal perubahan status" }), fTglStatus, h("span", { class: "hint", text: "Dipakai bila status berubah; boleh dimundurkan." }));

    function isiTipe() {
      segTipe.replaceChildren(...Object.entries(TIPE).map(([k, t]) => h("button", { type: "button", role: "radio", class: st.tipe === k ? "active" : null, "aria-checked": String(st.tipe === k), text: t,
        on: { click: () => { if (st.tipe === k) return; st.tipe = k; st.indeksasi = ""; if (!D.smap[k + "|" + st.status]) st.status = "draft"; isiTipe(); } } })));
      fInd.replaceChildren(h("option", { value: "", text: "— pilih target indeksasi —" }),
        ...D.ind.filter((x) => x.tipe === st.tipe && (x.aktif || x.kode === st.indeksasi)).map((x) => h("option", { value: x.kode, selected: x.kode === st.indeksasi,
          text: `${x.label} · bobot prodi ${angka(x.bobot, 1)} · pribadi ${angka(x.skor_single, 1)}/${angka(x.skor_first, 1)}/${angka(x.skor_member, 1)}` })));
      fStatus.replaceChildren(...statusTipe(st.tipe).map((x) => h("option", { value: x.kode, selected: x.kode === st.status, text: x.label })));
      const src = st.tipe === "prosiding" ? (D.konf || []).map((k) => k.nama) : st.tipe === "jurnal" ? (D.jurnal || []).map((j) => j.nama) : [];
      dl.replaceChildren(...Array.from(new Set(src)).map((n) => h("option", { value: n })));
      sinkronStatus(); gambarSkor();
    }
    function sinkronStatus() {
      boxTerbit.hidden = st.status !== "published";
      boxTglStatus.hidden = !baru && a && st.status === a.status && st.tipe === a.tipe;
    }

    // ---- penulis
    const penList = h("div", { class: "pen-list" });
    const skorBox = h("div", { class: "skor-prev", "aria-live": "polite" });
    function gambarPenulis() {
      penList.replaceChildren(...(st.penulis.length ? st.penulis.map((p, i) => {
        const nama = p.jenis === "eksternal"
          ? h("div", { class: "pen-ext" },
              h("input", { class: "input", placeholder: "Nama penulis eksternal", value: p.nama || "", "aria-label": `Nama penulis ${i + 1}`, on: { input: (e) => { p.nama = e.target.value; } } }),
              h("input", { class: "input", placeholder: "Institusi / afiliasi", value: p.afiliasi || "", "aria-label": `Afiliasi penulis ${i + 1}`, on: { input: (e) => { p.afiliasi = e.target.value; } } }))
          : p.jenis === "mahasiswa" && !p.orang_id
            ? h("div", { class: "pen-ext" },
                h("input", { class: "input", placeholder: "Nama mahasiswa", value: p.nama || "", on: { input: (e) => { p.nama = e.target.value; } } }),
                h("input", { class: "input", placeholder: "NIU (opsional, mis. 498584)", value: p.niu || "", inputmode: "numeric", on: { input: (e) => { p.niu = e.target.value.replace(/\D/g, "").slice(0, 7); } } }))
            : h("div", { class: "pen-nama" }, h("b", { text: p.jenis === "dosen" ? `${(D.dmap[p.orang_id] || p).nama || p.nama} (${(D.dmap[p.orang_id] || p).kode || p.kode || "—"})` : p.nama }),
                h("small", { text: p.jenis === "dosen" ? [((D.dmap[p.orang_id] || {}).homebase ? "Homebase " + D.dmap[p.orang_id].homebase : "Homebase belum diisi"), (D.dmap[p.orang_id] || {}).kbk].filter(Boolean).join(" · ") : `${p.nim || (p.niu ? "NIU " + p.niu : "")}` }));
        return h("div", { class: "pen-row" },
          h("span", { class: "no", text: String(i + 1) }),
          h("span", { class: "pen-jenis" }, h("span", { class: "jenis-dot " + p.jenis, text: p.jenis === "dosen" ? "Dosen" : p.jenis === "mahasiswa" ? "Mahasiswa" : "Eksternal" })),
          nama,
          h("label", { class: "pen-kor", title: "Corresponding author" }, h("input", { type: "checkbox", checked: p.korespondensi, on: { change: (e) => { p.korespondensi = e.target.checked; gambarSkor(); } } }), "Corresp."),
          h("span", { class: "pen-tools" },
            h("button", { class: "ibtn", type: "button", "aria-label": "Naikkan", disabled: i === 0, on: { click: () => { [st.penulis[i - 1], st.penulis[i]] = [st.penulis[i], st.penulis[i - 1]]; gambarPenulis(); } } }, svg(IKON.naik, 14)),
            h("button", { class: "ibtn", type: "button", "aria-label": "Turunkan", disabled: i === st.penulis.length - 1, on: { click: () => { [st.penulis[i + 1], st.penulis[i]] = [st.penulis[i], st.penulis[i + 1]]; gambarPenulis(); } } }, svg(IKON.turun, 14)),
            h("button", { class: "ibtn del", type: "button", "aria-label": "Hapus penulis", on: { click: () => { st.penulis.splice(i, 1); gambarPenulis(); } } }, "×")));
      }) : [h("div", { class: "notice warn", text: "Belum ada penulis. Tambahkan minimal satu dosen." })]));
      gambarSkor();
    }
    function gambarSkor() {
      const ind = D.imap[st.indeksasi];
      const ks = SKOR.kontribusi(st.penulis, ind, D.dmap);
      if (!ind) { skorBox.replaceChildren(h("span", { text: "Pilih target indeksasi untuk melihat estimasi skor SINTA per dosen." })); return; }
      if (!ks.length) { skorBox.replaceChildren(h("span", { text: "Tambahkan dosen penulis untuk melihat estimasi skor SINTA." })); return; }
      const pp = SKOR.perProdi(ks, ind);
      skorBox.replaceChildren(h("b", { text: `Estimasi skor pribadi (peran) · ${ind.label}` }),
        h("table", null, ks.map((k) => h("tr", null, h("td", null, h("b", { text: k.kode }), " ", k.nama), h("td", null, hbBadge(k.homebase)),
          h("td", { text: SKOR.PERAN_LABEL[k.peran] }), h("td", { class: "n", text: "+" + angka(k.skor, 1) })))),
        h("div", { class: "small", style: { "margin-top": "6px" } }, `Skor prodi (bobot ${angka(ind.bobot, 1)} per artikel): `,
          ["S1", "S2", "S3"].map((hb) => `${hb} +${angka(pp[hb], 1)}`).join(" · "), ` · effort ${angka(ind.effort, 1)} per dosen`));
    }
    // tambah dosen
    const inDosen = h("input", { class: "input", list: "dl-dosen", placeholder: "Tambah dosen: ketik kode atau nama…", "aria-label": "Tambah dosen" });
    const dlDosen = h("datalist", { id: "dl-dosen" }, D.dosen.filter((d) => d.aktif).map((d) => h("option", { value: `${d.kode_dosen} — ${d.nama}` })));
    inDosen.addEventListener("change", () => {
      const kode = inDosen.value.split("—")[0].trim().toUpperCase();
      const d = D.dosen.find((x) => x.kode_dosen === kode);
      if (!d) { if (inDosen.value.trim()) toast("Pilih dosen dari daftar.", "bad"); return; }
      if (st.penulis.some((p) => p.orang_id === d.orang_id)) { toast(`${d.nama} sudah ada di daftar penulis.`, "bad"); inDosen.value = ""; return; }
      st.penulis.push({ jenis: "dosen", orang_id: d.orang_id, nama: d.nama, kode: d.kode_dosen, korespondensi: false });
      inDosen.value = ""; gambarPenulis();
    });
    // tambah mahasiswa (cari server, min 3 huruf)
    const inMhs = h("input", { class: "input", type: "search", placeholder: "Tambah mahasiswa: NIM, NIU, atau nama (min. 3 huruf)…", "aria-label": "Cari mahasiswa", autocomplete: "off" });
    const sugMhs = h("div", { class: "sug", hidden: true });
    const cariMhs = debounce(async () => {
      const v = inMhs.value.trim();
      if (v.length < 3) { sugMhs.hidden = true; return; }
      try {
        const rows = await q(S().rpc("cari_mahasiswa", { p_q: v }));
        sugMhs.replaceChildren(...rows.map((m) => h("button", { type: "button", on: { click: () => {
          if (st.penulis.some((p) => p.orang_id === m.orang_id)) { toast(`${m.nama} sudah ada di daftar penulis.`, "bad"); return; }
          st.penulis.push({ jenis: "mahasiswa", orang_id: m.orang_id, nama: m.nama, nim: m.nim, korespondensi: false });
          inMhs.value = ""; sugMhs.hidden = true; gambarPenulis();
        } } }, h("b", { text: m.nama }), h("small", { text: `${m.nim} · ${m.jenjang || ""} · angkatan ${m.angkatan || "—"}` }))),
          h("button", { type: "button", on: { click: () => { st.penulis.push({ jenis: "mahasiswa", orang_id: null, nama: inMhs.value.trim(), niu: "", korespondensi: false }); inMhs.value = ""; sugMhs.hidden = true; gambarPenulis(); } } },
            h("b", { text: "+ Mahasiswa di luar daftar" }), h("small", { text: "mis. mahasiswa S2/S3 yang belum terdaftar di MyDTGD" })));
        sugMhs.hidden = false;
      } catch (e) { toast(pesanError(e), "bad"); }
    }, 300);
    inMhs.addEventListener("input", cariMhs);
    inMhs.addEventListener("keydown", (e) => { if (e.key === "Escape") sugMhs.hidden = true; });
    const btnExt = h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => { st.penulis.push({ jenis: "eksternal", nama: "", afiliasi: "", korespondensi: false }); gambarPenulis(); } } }, svg(IKON.tambah, 14), "Penulis eksternal");

    const banner = a && a.sumber !== "sirisma" ? h("div", { class: "notice info" }, svg(IKON.info, 18),
      h("span", { text: `${SUMBER[a.sumber]} dari SIPINTAS${a.endorse ? ` — ${a.endorse.nama} (${a.endorse.nim})` : ""}. Tautan ke ${a.sumber} tidak dapat diubah.` })) : null;
    const bukanPemilik = a && !a.milik && !adm() ? h("div", { class: "notice info", text: `Anda dapat mengubah artikel ini sebagai dosen penulis. Hanya pemilik (${a.pemilik || "pembuat"}) yang dapat menghapusnya.` }) : null;

    const isi = h("div", { class: "grid", style: { gap: "14px" } }, banner, bukanPemilik,
      h("section", { class: "form-sec" }, h("h3", { text: "1 · Identitas artikel" }),
        h("div", { class: "field" }, h("label", { for: "f-judul", text: "Judul artikel / buku *" }), fJudul),
        h("div", { class: "field" }, h("span", { class: "label", text: "Tipe *" }), segTipe),
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { for: "f-ind", text: "Target indeksasi *" }), fInd, h("span", { class: "hint", text: "Bobot prodi per artikel · skor pribadi single / first / member." })),
          h("div", { class: "field" }, h("label", { for: "f-tahun", text: "Tahun target *" }), fTahun)),
        h("div", { class: "field" }, h("label", { for: "f-venue", text: "Nama jurnal / prosiding / penerbit target" }), fVenue, dl,
          h("span", { class: "hint", text: "Saran diambil dari Jurnal & Event Hub; boleh diketik bebas." }))),
      h("section", { class: "form-sec" }, h("h3", { text: "2 · Penulis (urutan sesuai naskah)" }),
        h("p", { class: "muted small", text: "Tambahkan penulis berurutan dari first author sampai terakhir, lalu centang corresponding author. Peran skor pribadi: penulis pertama = First, lainnya = Member, satu-satunya penulis = Single." }),
        penList,
        h("div", { class: "add-row" }, h("div", { class: "sug-wrap" }, inDosen, dlDosen), h("div", { class: "sug-wrap" }, inMhs, sugMhs), btnExt),
        skorBox),
      h("section", { class: "form-sec" }, h("h3", { text: "3 · Status" }),
        h("div", { class: "form-grid" }, h("div", { class: "field" }, h("label", { for: "f-status", text: "Status terkini *" }), fStatus), boxTglStatus),
        boxTerbit,
        h("div", { class: "field" }, h("label", { for: "f-catatan", text: "Catatan / kendala" }), fCatatan)));
    isiTipe(); gambarPenulis();
    if (!D.jurnal) hubData().then(() => isiTipe()).catch(() => {});

    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), baru ? "Simpan artikel" : "Simpan perubahan");
    const { tutup } = bukaBesar(baru ? "Tambah artikel" : "Ubah artikel", baru ? "Monitor Artikel" : (a.kode_lama ? `Data impor ${a.kode_lama}` : "Monitor Artikel"), isi,
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn],
      async () => !kotorForm() || dialog({ title: "Perubahan belum disimpan", body: "Isian formulir akan hilang bila dialog ditutup.", ok: "Tutup tanpa menyimpan", danger: true }));
    btn.onclick = async () => {
      if (st.judul.trim().length < 5) { fJudul.focus(); return toast("Judul artikel wajib diisi.", "bad"); }
      if (!st.indeksasi) { fInd.focus(); return toast("Pilih target indeksasi.", "bad"); }
      if (!st.penulis.some((p) => p.jenis === "dosen")) return toast("Minimal satu penulis harus dosen Departemen.", "bad");
      if (st.penulis.some((p) => p.jenis !== "dosen" && !p.orang_id && !String(p.nama || "").trim())) return toast("Nama setiap penulis eksternal/mahasiswa wajib diisi.", "bad");
      if (st.status === "published" && !urlAman(st.url)) { fUrl.focus(); return toast("URL artikel terbit wajib diisi (diawali https://).", "bad"); }
      btn.disabled = true;
      const p = {
        judul: st.judul.trim(), tipe: st.tipe, indeksasi: st.indeksasi, venue: st.venue.trim() || null, tahun_target: st.tahun_target,
        status: st.status, tanggal_status: boxTglStatus.hidden ? null : st.tanggal_status || null,
        url_publikasi: st.url.trim() || null, tanggal_terbit: st.status === "published" ? st.tanggal_terbit || null : null, catatan: st.catatan.trim() || null,
        penulis: st.penulis.map((x) => ({ jenis: x.jenis, orang_id: x.orang_id || null, niu: x.niu || null, nama: (x.nama || "").trim(), afiliasi: (x.afiliasi || "").trim() || null, korespondensi: !!x.korespondensi })),
      };
      try {
        const id = await q(S().rpc("simpan_artikel", { p_id: baru ? null : a.id, p, p_versi: baru ? null : a.updated_at }));
        tutup(true);
        toast(baru ? "Artikel tersimpan." : "Perubahan tersimpan.", "ok");
        await muatUlangArtikel();
        if (baru && st.status === "published") location.hash = "#/terbit";
        else route();
        return id;
      } catch (e) {
        btn.disabled = false;
        toast(pesanError(e), "bad");
        if (/diubah orang lain/.test(pesanError(e))) { await muatUlangArtikel(); }
      }
    };
    fJudul.focus();
  }

  /* ================================================================ DETAIL ARTIKEL */
  async function detailArtikel(id) {
    const a = D.byId[id];
    if (!a) return toast("Artikel tidak ditemukan atau Anda tidak memiliki akses.", "bad");
    const ind = D.imap[a.indeksasi] || {};
    const pemilikBox = sup() ? h("div", { class: "field" }, h("label", { text: "Pemilik (superadmin)" }), await (async () => {
      await dosenList();
      const sel = h("select", { class: "input" }, D.dosen.filter((d) => d.aktif || d.orang_id === a.pemilik_id).map((d) => h("option", { value: d.orang_id, selected: d.orang_id === a.pemilik_id, text: `${d.kode_dosen} — ${d.nama}` })));
      sel.addEventListener("change", async () => {
        try { await q(S().rpc("ubah_pemilik", { p_id: a.id, p_orang: sel.value })); toast("Pemilik artikel dialihkan.", "ok"); await muatUlangArtikel(); }
        catch (e) { toast(pesanError(e), "bad"); }
      });
      return sel;
    })()) : null;
    const isi = h("div", { class: "grid", style: { gap: "14px" } },
      h("div", { class: "art-badges" }, tipeBadge(a.tipe), indBadge(a.indeksasi), statusBadge(a),
        a.sumber !== "sirisma" ? h("span", { class: "badge sumber-badge", text: SUMBER[a.sumber] }) : null),
      h("dl", { class: "kv" },
        h("dt", { text: "Target / venue" }), h("dd", { text: a.venue || "—" }),
        h("dt", { text: "Tahun target" }), h("dd", { text: String(a.tahun_target) }),
        a.terbit ? [h("dt", { text: "Terbit" }), h("dd", null, tglIndo(a.tanggal_terbit), " · ", urlAman(a.url_publikasi) ? h("a", { href: urlAman(a.url_publikasi), target: "_blank", rel: "noopener noreferrer", text: a.url_publikasi }) : "—")] : null,
        a.endorse ? [h("dt", { text: "Endorse" }), h("dd", { text: `${a.endorse.jenis}: ${a.endorse.nama} (${a.endorse.nim})` })] : null,
        h("dt", { text: "Pemilik" }), h("dd", { text: `${a.pemilik || "—"}${a.dicatat_oleh ? " · dicatat oleh " + a.dicatat_oleh + " (spreadsheet lama)" : ""}` }),
        a.catatan ? [h("dt", { text: "Catatan" }), h("dd", { class: "pre", text: a.catatan })] : null),
      pemilikBox,
      h("div", null, h("h3", { style: { "margin-bottom": "8px" }, text: "Penulis" }),
        h("div", { class: "table-wrap" }, h("table", { class: "data pen-tabel" },
          h("tbody", null, a.penulis.map((p) => {
            const k = (a.kontribusi || []).find((x) => x.orang_id === p.orang_id && p.jenis === "dosen");
            return h("tr", null, h("td", { text: String(p.urutan) }),
              h("td", null, h("b", { text: p.nama }), p.korespondensi ? h("span", { class: "kor", style: { color: "var(--red-600)", "font-weight": "800" }, title: "Corresponding author", text: " *" }) : null,
                h("div", { class: "muted small", text: p.jenis === "dosen" ? `Dosen ${p.kode || ""}${p.kbk ? " · KBK " + p.kbk : ""}` : p.jenis === "mahasiswa" ? `Mahasiswa ${p.nim || (p.niu ? "NIU " + p.niu : "")}` : (p.afiliasi || "Eksternal") })),
              h("td", null, p.jenis === "dosen" ? hbBadge(p.homebase) : null),
              h("td", { class: "num" }, k ? h("span", { title: SKOR.PERAN_LABEL[k.peran] }, `${k.peran} +${angka(k.skor, 1)}`) : ""));
          }))))),
      h("p", { class: "muted small", text: `${ind.label || a.indeksasi}: skor prodi ${angka(ind.bobot, 1)} per artikel untuk ${skorRingkas(a).map(([hb]) => hb).join(", ") || "— (belum ada dosen ber-homebase)"}; skor pribadi single ${angka(ind.skor_single, 1)}, first ${angka(ind.skor_first, 1)}, member ${angka(ind.skor_member, 1)}; effort ${angka(ind.effort, 1)}.` }),
      h("div", null, h("h3", { style: { "margin-bottom": "8px" }, text: "Riwayat status" }),
        a.riwayat.length ? h("div", { class: "timeline" }, a.riwayat.map((r, i) => h("div", { class: i === a.riwayat.length - 1 ? "now" : null },
          h("b", { text: statusLabel(a.tipe, r.status) }), h("span", { class: "muted", text: " · " + tglIndo(r.tanggal) }))))
          : h("p", { class: "muted", text: "Belum ada riwayat." })));
    const kaki = [
      bisaHapus(a) ? h("button", { class: "btn btn-danger", type: "button", on: { click: () => hapusArtikel(a) } }, svg(IKON.hapus, 16), "Hapus") : null,
      h("span", { style: { flex: "1" } }),
      bisaUbah(a) && !a.terbit ? h("button", { class: "btn btn-outline", type: "button", on: { click: () => perbaruiStatus(a) } }, svg(IKON.status, 16), "Perbarui status") : null,
      bisaUbah(a) ? h("button", { class: "btn btn-primary", type: "button", on: { click: () => formArtikel(a) } }, svg(IKON.pena, 16), "Ubah") : null,
    ];
    bukaBesar(a.judul, "Detail artikel", isi, kaki);
  }

  /* ================================================================ ARTIKEL TERBIT */
  const FT = { cari: "", tahun: "", tipe: "", page: 1, size: 20 };
  function terbit() {
    renderNav("terbit");
    const semua = artTampil().filter((a) => a.terbit).sort((a, b) => String(b.tanggal_terbit).localeCompare(String(a.tanggal_terbit)));
    const tahunOps = Array.from(new Set(semua.map((a) => String(a.tahun)))).sort().reverse();
    const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
    let rows = [];
    function isi() {
      const c = FT.cari.trim().toLowerCase();
      rows = semua.filter((a) => (!c || a._cari.includes(c)) && (!FT.tahun || String(a.tahun) === FT.tahun) && (!FT.tipe || a.tipe === FT.tipe));
      const awal = (FT.page - 1) * FT.size;
      tbody.replaceChildren(...(rows.length ? potong(rows, FT).map((a, i) => h("tr", null,
        h("td", { class: "muted", text: String(awal + i + 1) }),
        h("td", null, h("button", { class: "linkbtn", style: { "text-align": "left", color: "var(--ink-900)" }, type: "button", text: a.judul, on: { click: () => detailArtikel(a.id) } }),
          a.sumber !== "sirisma" ? h("div", null, h("span", { class: "badge sumber-badge", text: SUMBER[a.sumber] })) : null),
        h("td", null, h("div", { class: "art-badges" }, tipeBadge(a.tipe), indBadge(a.indeksasi)), h("div", { class: "muted small", style: { "margin-top": "4px" }, text: a.venue || "—" })),
        h("td", null, teksPenulis(a, 5)),
        h("td", { class: "nowrap", text: tglIndo(a.tanggal_terbit, true) }),
        h("td", null, skorRingkas(a).map(([hb, v]) => h("div", null, hbBadge(hb), " ", h("b", { class: "angka", text: "+" + angka(v, 1) })))),
        h("td", null, urlAman(a.url_publikasi) ? h("a", { class: "btn btn-sm btn-outline", href: urlAman(a.url_publikasi), target: "_blank", rel: "noopener noreferrer", "aria-label": "Buka artikel" }, svg(IKON.buka, 14)) : "—")))
        : [h("tr", null, h("td", { colspan: 7, class: "muted", style: { "text-align": "center", padding: "28px" }, text: semua.length ? "Tidak ada artikel yang sesuai filter." : "Belum ada artikel terbit. Artikel muncul di sini setelah statusnya Published." }))]));
      const tot = { S1: 0, S2: 0, S3: 0 };
      rows.forEach((a) => skorRingkas(a).forEach(([hb, v]) => { tot[hb] += v; }));
      info.textContent = `${rows.length} artikel terbit · tambahan skor ${Object.entries(tot).map(([k, v]) => `${k} +${angka(v, 1)}`).join(" · ")}`;
      pagerBox.replaceChildren(pager(rows.length, FT, isi, [20, 50, 100]));
    }
    const csv = () => unduhCsv(`sirisma-artikel-terbit${FT.tahun ? "-" + FT.tahun : ""}.csv`, [
      ["Judul", "Tipe", "Indeksasi", "Jurnal/Prosiding", "Penulis", "Tanggal terbit", "URL", "Sumber", "Skor S1", "Skor S2", "Skor S3"].map(csvEsc).join(";"),
      ...rows.map((a) => { const t = Object.fromEntries(skorRingkas(a)); return [a.judul, TIPE[a.tipe], indLabel(a.indeksasi), a.venue, a.penulis.map((p) => p.nama + (p.korespondensi ? "*" : "")).join(", "),
        a.tanggal_terbit, a.url_publikasi, SUMBER[a.sumber], t.S1 || 0, t.S2 || 0, t.S3 || 0].map(csvEsc).join(";"); })]);
    tampil(
      pageHead("Artikel Terbit", "Arsip publikasi terbit", "Artikel berstatus Published otomatis masuk ke sini dan menambah skor SINTA prodi sesuai indeksasi & peran dosen.",
        h("button", { class: "btn btn-outline", type: "button", on: { click: csv } }, svg(IKON.unduh, 16), "Unduh CSV")),
      h("div", { class: "filters" },
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", placeholder: "Judul, jurnal, atau penulis…", value: FT.cari,
          on: { input: debounce((e) => { FT.cari = e.target.value; FT.page = 1; isi(); }, 200) } })),
        fSel("Tahun terbit", [["", "Semua tahun"], ...tahunOps.map((t) => [t, t])], FT.tahun, (v) => { FT.tahun = v; FT.page = 1; isi(); }),
        fSel("Tipe", [["", "Semua tipe"], ...Object.entries(TIPE)], FT.tipe, (v) => { FT.tipe = v; FT.page = 1; isi(); }),
        info),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["No", "Judul", "Publikasi", "Penulis", "Terbit", "Skor prodi", "Tautan"].map((t) => h("th", { text: t })))), tbody)),
      pagerBox);
    isi();
  }

  /* ================================================================ SINTA SIMULATOR */
  const URL_SIM = "https://calvinwijaya.github.io/sintascoresimulator/";
  function simulator() {
    renderNav("simulator");
    const frame = h("iframe", { class: "sim-frame", src: URL_SIM, title: "Sinta Score Simulator", loading: "lazy", referrerpolicy: "no-referrer" });
    const grup = { jurnal_int: "Jurnal internasional", jurnal_nas: "Jurnal nasional", prosiding: "Prosiding", buku: "Buku" };
    tampil(
      pageHead("Sinta Simulator", "Sinta Score Simulator", "Simulasikan dan rencanakan target skor SINTA berdasarkan proyeksi publikasi.",
        h("a", { class: "btn btn-outline", href: URL_SIM, target: "_blank", rel: "noopener noreferrer" }, svg(IKON.buka, 16), "Buka di tab baru")),
      h("div", { class: "card", style: { padding: "0", overflow: "hidden" } }, frame),
      h("div", { class: "section-head" }, h("h2", { text: "Tabel skor yang dipakai SIRISMA" }), adm() ? h("a", { class: "btn btn-sm btn-outline", href: "#/kelola", text: "Ubah di Kelola" }) : null),
      tabelSkor(grup));
  }

  /* ================================================================ JURNAL & EVENT HUB
     Semua pengguna Hub melihat jurnal & konferensi yang sudah diverifikasi.
     * Admin SIRISMA: tambah/ubah/hapus langsung + Verifikasi usulan.
     * Dosen: mengusulkan data baru & mengajukan perubahan (tanpa hapus) -> antrean verifikasi admin.
     * JEMBATAN (sirisma/hub.html, kartu portal "Jurnal & Event Hub" untuk mahasiswa): hanya Hub, mengusulkan data baru.
     Usulan hanya bisa diubah/ditarik pengusulnya selama menunggu; tidak terlihat oleh pengguna lain. */
  const FH = { cari: "", tipe: "", indeks: "", bayar: "", riwayat: false };
  let HUB = null;   // sirisma.hub_saya(): peran_hub, boleh_ubah, menunggu_saya, menunggu_semua, sirisma
  async function muatHubSaya() { try { HUB = await q(S().rpc("hub_saya")); } catch (_) { /* biarkan nilai lama */ } return HUB; }
  const bolehAjukanUbah = () => !!(HUB && HUB.boleh_ubah) || mode === "dosen";
  const LBL_HUB = { nama: "Nama", lingkup: "Lingkup", batas_akhir: "Batas akhir", negara: "Negara", publisher: "Penerbit", biaya: "Biaya",
    url: "URL", catatan: "Catatan", indeksasi: "Indeksasi", sjr: "SJR", impact_factor: "Impact Factor", h_index: "H-Index", pembayaran: "Pembayaran", apc: "APC" };
  const STATUS_USUL = { menunggu: ["Menunggu verifikasi", ""], diterima: ["Diterima · tampil di Hub", "ok"], ditolak: ["Ditolak", "bad"], ditarik: ["Ditarik", "dim"] };
  const IND_OPS = ["", "Q1", "Q2", "Q3", "Q4", "Non-Q", "Sinta 1", "Sinta 2", "Sinta 3", "Sinta 4", "Sinta 5", "Sinta 6", "Non-Sinta", "Tidak Ditemukan", "Book Series", "Buku"];
  function fieldJurnal(j) {
    return [
      ["nama", "Nama jurnal *", "text", null, true], ["lingkup", "Lingkup", "select", ["Internasional", "Nasional"]],
      ["indeksasi", "Indeksasi", "select", IND_OPS.concat(j && j.indeksasi && !IND_OPS.includes(j.indeksasi) ? [j.indeksasi] : [])],
      ["sjr", "SJR", "text"], ["impact_factor", "Impact Factor", "text"], ["h_index", "H-Index", "number"],
      ["publisher", "Penerbit", "text"], ["negara", "Negara", "text"],
      ["pembayaran", "Pembayaran", "select", ["", "Free", "Pay", "Hybrid"].concat(j && j.pembayaran && !["Free", "Pay", "Hybrid"].includes(j.pembayaran) ? [j.pembayaran] : [])],
      ["apc", "APC (mis. USD 3,190)", "text"], ["url", "URL situs resmi jurnal *", "url", null, true], ["catatan", "Catatan", "text", null, true],
    ];
  }
  const FIELD_KONF = [
    ["nama", "Nama konferensi *", "text", null, true], ["lingkup", "Lingkup", "select", ["Internasional", "Nasional"]],
    ["batas_akhir", "Batas akhir (deadline) *", "date"], ["negara", "Negara", "text"], ["publisher", "Penerbit prosiding", "text"],
    ["biaya", "Biaya registrasi presenter", "text"], ["url", "URL situs resmi konferensi *", "url", null, true], ["catatan", "Catatan", "text", null, true],
  ];
  /** Formulir dari daftar field → { isi, nilai() }. */
  function bangunForm(fields, data, awalan = "hub") {
    const inputs = {};
    const isi = h("div", { class: "form-grid" }, fields.map(([k, label, tipe, opsi, span]) => {
      const id = `${awalan}-${k}`;
      const v = (data || {})[k];
      let el;
      if (tipe === "select") el = h("select", { class: "input", id, name: k }, opsi.map((o) => h("option", { value: o, selected: String(v ?? "") === o, text: o || "—" })));
      else if (tipe === "textarea") el = h("textarea", { class: "input", id, name: k, rows: 3, maxlength: 500, value: v ?? "" });
      else el = h("input", { class: "input", id, name: k, type: tipe || "text", value: v ?? "" });
      inputs[k] = el;
      return h("div", { class: "field" + (span ? " span-all" : "") }, h("label", { for: id, text: label }), el);
    }));
    return { isi, nilai: () => Object.fromEntries(Object.entries(inputs).map(([k, el]) => [k, el.value.trim()])) };
  }
  const samaNilai = (a, b) => {
    const x = a === null || a === undefined ? "" : String(a).trim(), y = b === null || b === undefined ? "" : String(b).trim();
    if (x === y) return true;
    return x !== "" && y !== "" && !Number.isNaN(Number(x.replace(",", "."))) && Number(x.replace(",", ".")) === Number(y.replace(",", "."));
  };
  const nilaiTampil = (k, v) => (v === null || v === undefined || v === "" ? "—" : k === "batas_akhir" ? tglIndo(v) : String(v));

  /** Formulir admin (langsung tampil). */
  function formHub(judul, fields, data, rpc) {
    const f = bangunForm(fields, data);
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan");
    const { tutup } = bukaBesar(judul, "Jurnal & Event Hub (admin)", f.isi, [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = async () => {
      btn.disabled = true;
      try { await q(S().rpc(rpc, { p_id: data ? data.id : null, p: f.nilai() })); tutup(true); toast("Tersimpan.", "ok"); D.jurnal = null; route(); }
      catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }
  const formJurnal = (j) => formHub(j ? "Ubah jurnal" : "Tambah jurnal", fieldJurnal(j), j, "simpan_jurnal");
  const formKonferensi = (k) => formHub(k ? "Ubah konferensi" : "Tambah konferensi", FIELD_KONF, k, "simpan_konferensi");
  async function hapusHub(jenis, x) {
    if (!(await dialog({ title: `Hapus ${jenis}?`, body: x.nama, ok: "Hapus", danger: true }))) return;
    try { await q(S().rpc("hapus_hub", { p_jenis: jenis, p_id: x.id })); toast("Dihapus.", "ok"); D.jurnal = null; route(); }
    catch (e) { toast(pesanError(e), "bad"); }
  }

  /** Usulan baru / perubahan (dosen & jembatan). `lama` = usulan sendiri yang masih menunggu (ubah usulan). */
  function formUsulan(jenis, aksi, target, lama, prefill) {
    const data = lama ? lama.data : prefill || target || { lingkup: "Internasional" };
    const fields = (jenis === "jurnal" ? fieldJurnal(data) : FIELD_KONF).concat([["alasan",
      aksi === "ubah" ? "Alasan perubahan / sumber informasi *" : "Keterangan untuk admin (sumber informasi, mis. call for papers)", "textarea", null, true]]);
    const f = bangunForm(fields, { ...data, alasan: lama ? lama.alasan : "" }, "usul");
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.status, 16), lama ? "Simpan perubahan usulan" : "Kirim usulan");
    const nmJ = jenis === "jurnal" ? "jurnal" : "konferensi";
    const judul = lama ? `Ubah usulan ${nmJ}` : aksi === "ubah" ? `Ajukan perubahan ${nmJ}` : `Usulkan ${nmJ} baru`;
    const info = h("div", { class: "notice info", style: { "margin-bottom": "12px" } },
      aksi === "ubah" ? `Perubahan pada “${(target || {}).nama || data.nama}” baru berlaku setelah diverifikasi admin SIRISMA. Data yang tampil sekarang tidak berubah sampai itu.`
        : `Usulan baru tampil di Hub setelah diverifikasi admin SIRISMA. Sertakan URL situs resmi agar admin dapat memeriksa kebenarannya. Usulan Anda hanya dapat diubah atau ditarik oleh Anda sendiri selama menunggu verifikasi.`);
    const { tutup } = bukaBesar(judul, "Jurnal & Event Hub · usulan", h("div", null, info, f.isi),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = async () => {
      const p = f.nilai();
      const alasan = p.alasan; delete p.alasan;
      if (aksi === "ubah" && target) {
        const beda = Object.keys(LBL_HUB).filter((k) => k in p && !samaNilai(p[k], target[k]));
        if (!beda.length) return toast("Belum ada data yang diubah dibanding yang tampil sekarang.", "bad");
        if (!alasan) return toast("Tuliskan alasan perubahan atau sumber informasinya.", "bad");
      }
      btn.disabled = true;
      try {
        if (aksi === "tambah" && !lama && p.nama) {
          const mirip = await q(S().rpc("hub_mirip", { p_jenis: jenis, p_nama: p.nama, p_url: p.url || null, p_kecuali: null }));
          if (mirip && mirip.length) {
            const lanjut = await dialog({ title: "Data serupa sudah ada", ok: "Tetap kirim usulan",
              body: mirip.map((m) => `• ${m.nama}${m.status === "tampil" ? "" : " (" + m.status + ")"}`).join("\n"),
              catatan: "Periksa dulu apakah yang Anda usulkan sama dengan data di atas. Bila sama, gunakan “Ajukan perubahan” (dosen) atau batalkan." });
            if (!lanjut) { btn.disabled = false; return; }
          }
        }
        await q(S().rpc("hub_usul", { p_id: lama ? lama.id : null, p_jenis: jenis, p_aksi: lama ? lama.aksi : aksi,
          p_target: lama ? lama.target_id : aksi === "ubah" && target ? target.id : null, p, p_alasan: alasan || null }));
        tutup(true);
        toast(lama ? "Usulan diperbarui." : "Usulan terkirim. Akan tampil setelah diverifikasi admin SIRISMA.", "ok");
        await muatHubSaya();
        if (location.hash === "#/hub/usulan") route(); else location.hash = "#/hub/usulan";
      } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }

  function hubTabs(aktif) {
    const t = [["#/hub", "Jurnal & konferensi", null, "hub"], ["#/hub/usulan", "Usulan saya", HUB && HUB.menunggu_saya ? String(HUB.menunggu_saya) : null, "usulan"]];
    if (adm()) t.push(["#/hub/verifikasi", "Verifikasi usulan", HUB && HUB.menunggu_semua ? String(HUB.menunggu_semua) : null, "verifikasi"]);
    return h("nav", { class: "hub-tabs", "aria-label": "Bagian Jurnal & Event Hub" }, t.map(([u, l, n, k]) =>
      h("a", { href: u, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null, dataset: { tab: k } }, l, n ? h("span", { class: "pill", text: n }) : null)));
  }
  function kepalaHub(aktif) {
    const usul = !adm();
    return [
      pageHead(JEMBATAN ? "Jurnal & Event Hub · Teknik Geodesi UGM" : "Jurnal & Event Hub", "Tempat publikasi & konferensi",
        "Temukan jurnal rekomendasi dan pantau batas akhir konferensi." + (usul ? " Usulkan jurnal/konferensi yang belum ada; usulan tampil setelah diverifikasi admin SIRISMA." : ""),
        ...(aktif === "hub" ? (adm()
          ? [h("button", { class: "btn btn-outline", type: "button", on: { click: () => formKonferensi(null) } }, svg(IKON.tambah, 16), "Tambah konferensi"),
             h("button", { class: "btn btn-outline", type: "button", on: { click: () => formJurnal(null) } }, svg(IKON.tambah, 16), "Tambah jurnal")]
          : [h("button", { class: "btn btn-primary", type: "button", dataset: { aksi: "usul-konferensi" }, on: { click: () => formUsulan("konferensi", "tambah") } }, svg(IKON.tambah, 16), "Usulkan konferensi"),
             h("button", { class: "btn btn-outline", type: "button", dataset: { aksi: "usul-jurnal" }, on: { click: () => formUsulan("jurnal", "tambah") } }, svg(IKON.tambah, 16), "Usulkan jurnal")]) : [])),
      hubTabs(aktif)];
  }

  async function hub(sub) {
    if (!JEMBATAN) renderNav("hub");
    if (sub === "usulan") return hubUsulanSaya();
    if (sub === "verifikasi") return adm() ? hubVerifikasi() : (location.hash = "#/hub");
    memuat("Memuat Jurnal & Event Hub…");
    try { await Promise.all([hubData(true), muatHubSaya()]); } catch (e) { return halamanError("Tidak dapat memuat hub", pesanError(e)); }
    if (JEMBATAN) renderNav("hub");
    const area = h("div");
    const indOps = Array.from(new Set(D.jurnal.map((j) => j.indeksasi).filter(Boolean))).sort();
    const bayarOps = Array.from(new Set(D.jurnal.map((j) => j.pembayaran).filter(Boolean))).sort();
    const tUbah = (jenis, x) => (adm() ? null : bolehAjukanUbah()
      ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ajukan perubahan", dataset: { aksi: "ajukan-ubah" }, on: { click: () => formUsulan(jenis, "ubah", x) } }) : null);
    function isi() {
      const c = FH.cari.trim().toLowerCase();
      const hari = new Date(hariIni() + "T00:00:00");
      const konf = D.konf.filter((k) => !c || [k.nama, k.publisher, k.negara].join(" ").toLowerCase().includes(c)).map((k) => {
        const d = k.batas_akhir ? Math.round((new Date(k.batas_akhir + "T00:00:00") - hari) / 864e5) : null;
        return { ...k, _d: d };
      });
      const akan = konf.filter((k) => k._d === null || k._d >= 0).sort((x, y) => (x._d ?? 9999) - (y._d ?? 9999));
      const lewat = konf.filter((k) => k._d !== null && k._d < 0).sort((x, y) => x._d - y._d).reverse();
      const kartuK = (k) => h("article", { class: "card konf" + (k._d !== null && k._d < 0 ? " closed" : "") },
        h("div", { class: "konf-top " + (k._d === null ? "" : k._d < 0 ? "closed" : k._d <= 7 ? "soon" : k._d <= 14 ? "mid" : "") },
          h("span", { text: `${k.lingkup}${k.negara ? " · " + k.negara : ""}` }),
          h("span", { class: "hx", text: k._d === null ? "Tanpa batas" : k._d < 0 ? "Ditutup" : k._d === 0 ? "Hari ini" : `H-${k._d}` })),
        h("div", { class: "konf-body" },
          h("h3", { text: k.nama }),
          h("div", { class: "muted small", text: [k.publisher, k.biaya ? "Biaya " + k.biaya : null].filter(Boolean).join(" · ") || "—" }),
          h("div", { class: "small" }, svg(IKON.kalender, 14), " Batas akhir: ", h("b", { text: tglIndo(k.batas_akhir) })),
          k.catatan ? h("div", { class: "muted small", text: k.catatan }) : null,
          h("div", { class: "actions", style: { "margin-top": "auto", "padding-top": "8px" } },
            urlAman(k.url) ? h("a", { class: "btn btn-sm btn-outline", href: urlAman(k.url), target: "_blank", rel: "noopener noreferrer" }, "Situs ", svg(IKON.buka, 13)) : null,
            adm() ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ubah", on: { click: () => formKonferensi(k) } }) : null,
            adm() ? h("button", { class: "btn btn-sm btn-ghost", type: "button", style: { color: "var(--red-600)" }, text: "Hapus", on: { click: () => hapusHub("konferensi", k) } }) : null,
            tUbah("konferensi", k))));
      const jur = D.jurnal.filter((j) => (!c || [j.nama, j.publisher, j.negara].join(" ").toLowerCase().includes(c)) && (!FH.indeks || j.indeksasi === FH.indeks) && (!FH.bayar || j.pembayaran === FH.bayar))
        .sort((x, y) => (Number(y.sjr) || -1) - (Number(x.sjr) || -1));
      const tampilK = FH.tipe !== "jurnal", tampilJ = FH.tipe !== "konferensi";
      area.replaceChildren(
        tampilK ? h("div", { class: "section-head", style: { "--accent": "var(--prosiding)" } }, h("h2", { text: `Upcoming conferences (${akan.length})` })) : null,
        tampilK ? (akan.length ? h("div", { class: "konf-grid" }, akan.map(kartuK)) : h("div", { class: "empty", text: "Tidak ada konferensi yang akan datang." })) : null,
        tampilK && lewat.length ? h("details", { class: "lipat" }, h("summary", { text: `Konferensi yang sudah ditutup (${lewat.length})` }), h("div", { class: "konf-grid" }, lewat.map(kartuK))) : null,
        tampilJ ? h("div", { class: "section-head" }, h("h2", { text: `Rekomendasi jurnal (${jur.length})` })) : null,
        tampilJ ? h("div", { class: "table-wrap", style: { "max-height": "640px" } }, h("table", { class: "data hub" },
          h("thead", null, h("tr", null, ["No", "Indeks", "Jurnal & penerbit", "SJR / H", "Pembayaran / APC", "Tautan"].map((t) => h("th", { text: t })))),
          h("tbody", null, jur.length ? jur.map((j, i) => h("tr", null,
            h("td", { class: "muted", text: String(i + 1) }),
            h("td", null, j.indeksasi ? h("span", { class: "badge " + (/^Q/.test(j.indeksasi) ? "ind-badge" : /Sinta/i.test(j.indeksasi) ? "ind-badge nas" : "dim"), text: j.indeksasi }) : "—"),
            h("td", null, h("b", { style: { color: "var(--ink-900)" }, text: j.nama }), h("div", { class: "muted small", text: [j.publisher, j.negara].filter(Boolean).join(" · ") || "—" }),
              j.catatan ? h("div", { class: "muted small", text: j.catatan }) : null),
            h("td", { class: "nowrap small" }, "SJR ", h("b", { text: j.sjr !== null ? String(j.sjr) : "—" }), h("br"), j.impact_factor !== null ? ["IF ", h("b", { text: String(j.impact_factor) }), " · "] : null,
              "H ", h("b", { text: j.h_index !== null ? String(j.h_index) : "—" })),
            h("td", null, j.pembayaran ? h("span", { class: "badge " + (j.pembayaran === "Free" ? "ok" : j.pembayaran === "Pay" ? "warn" : ""), text: j.pembayaran }) : null,
              h("div", { class: "muted small", text: j.apc && j.apc !== "0" ? j.apc : j.pembayaran === "Free" ? "Tanpa APC" : "" })),
            h("td", { class: "nowrap" }, urlAman(j.url) ? h("a", { class: "btn btn-sm btn-outline", href: urlAman(j.url), target: "_blank", rel: "noopener noreferrer", "aria-label": "Buka situs jurnal" }, svg(IKON.buka, 13)) : "—",
              adm() ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ubah", on: { click: () => formJurnal(j) } }) : null,
              adm() ? h("button", { class: "btn btn-sm btn-ghost", type: "button", style: { color: "var(--red-600)" }, text: "Hapus", on: { click: () => hapusHub("jurnal", j) } }) : null,
              tUbah("jurnal", j))))
            : [h("tr", null, h("td", { colspan: 6, class: "muted", style: { "text-align": "center", padding: "24px" }, text: "Tidak ada jurnal yang sesuai." }))]))) : null);
    }
    tampil(...kepalaHub("hub"),
      adm() && HUB && HUB.menunggu_semua ? h("div", { class: "notice warn hub-notice" }, h("b", { text: `${HUB.menunggu_semua} usulan menunggu verifikasi. ` }), h("a", { href: "#/hub/verifikasi", text: "Periksa sekarang →" })) : null,
      h("div", { class: "filters" },
        h("div", { class: "field grow" }, h("label", { text: "Cari" }), h("input", { class: "input", type: "search", placeholder: "Nama jurnal, konferensi, atau penerbit…", value: FH.cari,
          on: { input: debounce((e) => { FH.cari = e.target.value; isi(); }, 200) } })),
        fSel("Tampilkan", [["", "Jurnal & konferensi"], ["jurnal", "Jurnal saja"], ["konferensi", "Konferensi saja"]], FH.tipe, (v) => { FH.tipe = v; isi(); }),
        fSel("Indeksasi jurnal", [["", "Semua"], ...indOps.map((x) => [x, x])], FH.indeks, (v) => { FH.indeks = v; isi(); }),
        fSel("Pembayaran", [["", "Semua"], ...bayarOps.map((x) => [x, x])], FH.bayar, (v) => { FH.bayar = v; isi(); })),
      area);
    isi();
  }

  /** Kartu satu usulan. opsi.saya = milik sendiri (Ubah/Tarik), opsi.admin = antrean verifikasi (Terima/Tolak). */
  function kartuUsulan(u, opsi = {}) {
    const [stl, stc] = STATUS_USUL[u.status] || [u.status, ""];
    const ubah = u.aksi === "ubah";
    const kunci = Object.keys(LBL_HUB).filter((k) => k !== "nama" || ubah);
    const baris = ubah
      ? kunci.filter((k) => u.sekarang ? !samaNilai(u.data[k], u.sekarang[k]) : true).map((k) =>
          h("tr", null, h("th", { text: LBL_HUB[k] }), h("td", { class: "lama", text: nilaiTampil(k, (u.sekarang || {})[k]) }), h("td", { class: "baru", text: nilaiTampil(k, u.data[k]) })))
      : kunci.filter((k) => u.data[k] !== undefined && u.data[k] !== null && u.data[k] !== "").map((k) =>
          h("tr", null, h("th", { text: LBL_HUB[k] }), h("td", { colspan: 2 }, k === "url" && urlAman(u.data[k])
            ? h("a", { href: urlAman(u.data[k]), target: "_blank", rel: "noopener noreferrer", text: u.data[k] }) : nilaiTampil(k, u.data[k]))));
    const peng = u.pengusul;
    return h("article", { class: "card usul " + u.status, dataset: { id: u.id } },
      h("div", { class: "usul-head" },
        h("span", { class: "badge " + (u.jenis === "konferensi" ? "tipe-badge prosiding" : "tipe-badge jurnal"), text: u.jenis === "konferensi" ? "Konferensi" : "Jurnal" }),
        h("span", { class: "badge dim", text: ubah ? "Perubahan data" : "Usulan baru" }),
        h("span", { class: "badge " + stc, text: stl }),
        h("span", { class: "muted small", style: { "margin-left": "auto" }, text: `Diajukan ${tglIndo(u.created_at, true)}${u.diputus_at ? " · diputuskan " + tglIndo(u.diputus_at, true) : ""}` })),
      h("h3", { text: ubah ? (u.sekarang ? u.sekarang.nama : u.data.nama) : u.data.nama }),
      peng ? h("p", { class: "small usul-pengusul" }, "Pengusul: ", h("b", { text: peng.nama }),
        ` · ${peng.peran === "mahasiswa" ? "Mahasiswa" + (peng.nim ? " " + peng.nim : "") : peng.peran === "dosen" ? "Dosen" + (peng.kode_dosen ? " " + peng.kode_dosen : "") : peng.peran || "—"} · ${peng.email}`) : null,
      ubah && !u.sekarang ? h("div", { class: "notice warn", text: "Data aslinya sudah dihapus admin; perubahan ini tidak dapat diterapkan." }) : null,
      h("div", { class: "table-wrap" }, h("table", { class: "data usul-tabel" },
        ubah ? h("thead", null, h("tr", null, h("th", { text: "Kolom" }), h("th", { text: "Sekarang" }), h("th", { text: "Usulan" }))) : null,
        h("tbody", null, baris.length ? baris : [h("tr", null, h("td", { colspan: 3, class: "muted", text: "Tidak ada perbedaan." }))]))),
      u.alasan ? h("p", { class: "small" }, h("b", { text: "Keterangan pengusul: " }), u.alasan) : null,
      opsi.admin && u.mirip && u.mirip.length ? h("div", { class: "notice warn small" }, h("b", { text: "Mungkin duplikat: " }),
        u.mirip.map((m) => `${m.nama}${m.status === "tampil" ? "" : " (" + m.status + ")"}`).join(" · ")) : null,
      u.status === "ditolak" && u.catatan_admin ? h("div", { class: "notice bad small" }, h("b", { text: "Alasan penolakan: " }), u.catatan_admin) : null,
      u.status === "diterima" && u.catatan_admin ? h("div", { class: "notice info small" }, h("b", { text: "Catatan admin: " }), u.catatan_admin) : null,
      opsi.admin && u.diputus_oleh ? h("p", { class: "muted small", text: `Diputuskan oleh ${u.diputus_oleh}` }) : null,
      h("div", { class: "actions" },
        opsi.saya && u.status === "menunggu" ? h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah usulan", on: { click: () => formUsulan(u.jenis, u.aksi, u.sekarang, u) } }) : null,
        opsi.saya && u.status === "menunggu" ? h("button", { class: "btn btn-sm btn-ghost", type: "button", style: { color: "var(--red-600)" }, text: "Tarik usulan", on: { click: () => tarikUsulan(u) } }) : null,
        opsi.saya && (u.status === "ditolak" || u.status === "ditarik") && u.aksi === "tambah"
          ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ajukan lagi", on: { click: () => formUsulan(u.jenis, "tambah", null, null, u.data) } }) : null,
        opsi.admin && u.status === "menunggu" && (!ubah || u.sekarang) ? h("button", { class: "btn btn-sm btn-primary", type: "button", dataset: { aksi: "terima" }, on: { click: () => terimaUsulan(u) } }, svg(IKON.status, 14), "Terima") : null,
        opsi.admin && u.status === "menunggu" ? h("button", { class: "btn btn-sm btn-outline", type: "button", style: { color: "var(--red-600)" }, dataset: { aksi: "tolak" }, text: "Tolak", on: { click: () => tolakUsulan(u) } }) : null));
  }
  async function tarikUsulan(u) {
    if (!(await dialog({ title: "Tarik usulan?", body: u.data.nama, ok: "Tarik usulan", danger: true }))) return;
    try { await q(S().rpc("hub_tarik", { p_id: u.id })); toast("Usulan ditarik.", "ok"); await muatHubSaya(); route(); }
    catch (e) { toast(pesanError(e), "bad"); }
  }
  async function hubUsulanSaya() {
    memuat("Memuat usulan Anda…");
    let daftar;
    try { [daftar] = await Promise.all([q(S().rpc("hub_usulan_saya")), muatHubSaya()]); } catch (e) { return halamanError("Tidak dapat memuat usulan", pesanError(e)); }
    renderNav("hub");
    const menunggu = daftar.filter((u) => u.status === "menunggu"), lain = daftar.filter((u) => u.status !== "menunggu");
    tampil(...kepalaHub("usulan"),
      h("div", { class: "actions", style: { "margin-bottom": "12px" } },
        h("button", { class: "btn btn-primary btn-sm", type: "button", on: { click: () => formUsulan("konferensi", "tambah") } }, svg(IKON.tambah, 14), "Usulkan konferensi"),
        h("button", { class: "btn btn-outline btn-sm", type: "button", on: { click: () => formUsulan("jurnal", "tambah") } }, svg(IKON.tambah, 14), "Usulkan jurnal")),
      h("div", { class: "section-head" }, h("h2", { text: `Menunggu verifikasi (${menunggu.length})` })),
      menunggu.length ? h("div", { class: "usul-list" }, menunggu.map((u) => kartuUsulan(u, { saya: true })))
        : h("div", { class: "empty", text: "Tidak ada usulan yang menunggu verifikasi." }),
      lain.length ? h("div", { class: "section-head" }, h("h2", { text: `Riwayat usulan (${lain.length})` })) : null,
      lain.length ? h("div", { class: "usul-list" }, lain.map((u) => kartuUsulan(u, { saya: true }))) : null);
  }
  async function hubVerifikasi() {
    memuat("Memuat antrean verifikasi…");
    let daftar;
    try { [daftar] = await Promise.all([q(S().rpc("hub_antrean", { p_semua: FH.riwayat })), muatHubSaya()]); } catch (e) { return halamanError("Tidak dapat memuat antrean", pesanError(e)); }
    renderNav("hub");
    const menunggu = daftar.filter((u) => u.status === "menunggu"), riwayat = daftar.filter((u) => u.status !== "menunggu");
    tampil(...kepalaHub("verifikasi"),
      h("div", { class: "filters" },
        h("label", { class: "switch" }, h("input", { type: "checkbox", checked: FH.riwayat, on: { change: (e) => { FH.riwayat = e.target.checked; hubVerifikasi(); } } }), "Tampilkan riwayat keputusan")),
      h("div", { class: "section-head" }, h("h2", { text: `Menunggu verifikasi (${menunggu.length})` })),
      menunggu.length ? h("div", { class: "usul-list" }, menunggu.map((u) => kartuUsulan(u, { admin: true })))
        : h("div", { class: "empty", text: "Tidak ada usulan yang menunggu verifikasi." }),
      FH.riwayat && riwayat.length ? h("div", { class: "section-head" }, h("h2", { text: `Riwayat keputusan (${riwayat.length})` })) : null,
      FH.riwayat && riwayat.length ? h("div", { class: "usul-list" }, riwayat.map((u) => kartuUsulan(u, { admin: true }))) : null);
  }
  function terimaUsulan(u) {
    const dasar = u.aksi === "ubah" ? { ...(u.sekarang || {}), ...u.data } : u.data;
    const f = bangunForm((u.jenis === "jurnal" ? fieldJurnal(dasar) : FIELD_KONF).concat([["catatan_admin", "Catatan untuk pengusul (opsional)", "textarea", null, true]]), dasar, "terima");
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.status, 16), u.aksi === "ubah" ? "Terima & terapkan perubahan" : "Terima & tampilkan");
    const { tutup } = bukaBesar(u.aksi === "ubah" ? "Terima perubahan" : "Terima usulan", `Verifikasi · ${u.jenis}`,
      h("div", null, h("div", { class: "notice info", style: { "margin-bottom": "12px" }, text: "Periksa kebenaran data (buka URL resmi). Anda boleh merapikan isian sebelum menerima." }), f.isi),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = async () => {
      const p = f.nilai();
      const cat = p.catatan_admin; delete p.catatan_admin;
      btn.disabled = true;
      try {
        await q(S().rpc("hub_putuskan", { p_id: u.id, p_terima: true, p_catatan: cat || null, p_data: p }));
        tutup(true); toast("Usulan diterima dan tampil di Hub.", "ok"); D.jurnal = null; await muatHubSaya(); hubVerifikasi();
      } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }
  function tolakUsulan(u) {
    const ta = h("textarea", { class: "input", id: "tolak-alasan", rows: 3, maxlength: 500, placeholder: "Mis. konferensi tidak ditemukan / tautan bukan situs resmi / duplikat dengan …" });
    const btn = h("button", { class: "btn btn-danger", type: "button", text: "Tolak usulan" });
    const { tutup } = bukaBesar("Tolak usulan", `Verifikasi · ${u.jenis}`, h("div", { class: "field" }, h("label", { for: "tolak-alasan", text: `Alasan penolakan untuk “${u.data.nama}” *` }), ta),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = async () => {
      if (!ta.value.trim()) return toast("Tuliskan alasan penolakan.", "bad");
      btn.disabled = true;
      try { await q(S().rpc("hub_putuskan", { p_id: u.id, p_terima: false, p_catatan: ta.value.trim(), p_data: null })); tutup(true); toast("Usulan ditolak.", "ok"); await muatHubSaya(); hubVerifikasi(); }
      catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }

  /* ================================================================ KELOLA (admin) */
  async function kelola() {
    renderNav("kelola");
    if (!adm()) return halamanError("Khusus admin", "Halaman ini hanya untuk admin SIRISMA.", h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda" }));
    memuat("Memuat data kelola…");
    let sinta;
    try { sinta = await q(S().from("sinta_prodi").select("*").order("jenjang").order("skor_overall", { ascending: false })); }
    catch (e) { return halamanError("Tidak dapat memuat data", pesanError(e)); }
    // tabel skor
    const skorIn = {};
    const bisaSkor = sup();
    const tbSkor = h("tbody", null, D.ind.map((x) => {
      const inp = (k) => h("input", { class: "input", style: { width: "88px", "text-align": "right", height: "34px" }, type: "number", step: "0.5", min: "0", value: x[k], readonly: !bisaSkor, "aria-label": `${x.label} ${k}` });
      skorIn[x.kode] = { bobot: inp("bobot"), skor_single: inp("skor_single"), skor_first: inp("skor_first"), skor_member: inp("skor_member"), effort: inp("effort"),
        aktif: h("input", { type: "checkbox", checked: x.aktif, disabled: !bisaSkor, "aria-label": `${x.label} aktif` }) };
      const r = skorIn[x.kode];
      return h("tr", null, h("td", null, h("b", { text: x.label }), x.catatan ? h("div", { class: "muted small", text: x.catatan }) : null),
        h("td", { class: "muted", text: TIPE[x.tipe] }), h("td", null, r.bobot), h("td", null, r.skor_single), h("td", null, r.skor_first), h("td", null, r.skor_member), h("td", null, r.effort), h("td", null, r.aktif));
    }));
    const btnSkor = h("button", { class: "btn btn-primary", type: "button", disabled: !bisaSkor }, svg(IKON.simpan, 16), "Simpan skor");
    btnSkor.onclick = async () => {
      const p = Object.entries(skorIn).map(([kode, r]) => ({ kode, bobot: r.bobot.value, skor_single: r.skor_single.value, skor_first: r.skor_first.value, skor_member: r.skor_member.value, effort: r.effort.value, aktif: r.aktif.checked }));
      btnSkor.disabled = true;
      try { const n = await q(S().rpc("simpan_skor", { p })); toast(`${n} baris skor diperbarui.`, "ok"); await muatData(); kelola(); }
      catch (e) { btnSkor.disabled = false; toast(pesanError(e), "bad"); }
    };
    // tabel SINTA prodi
    const tbSinta = h("tbody", null, sinta.map((r) => h("tr", { class: r.ugm ? "saya" : null },
      h("td", null, h("b", { text: r.universitas }), h("div", { class: "muted small", text: r.prodi })), h("td", null, hbBadge(r.jenjang)),
      h("td", { class: "num", text: angka(r.skor_overall) }), h("td", { class: "num", text: angka(r.skor_3yr) }), h("td", { class: "nowrap small", text: tglIndo(r.per_tanggal, true) }),
      h("td", { class: "nowrap" }, urlAman(r.url) ? h("a", { class: "btn btn-sm btn-ghost", href: urlAman(r.url), target: "_blank", rel: "noopener noreferrer" }, svg(IKON.buka, 13)) : null,
        sup() ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ubah", on: { click: () => formSinta(r) } }) : null))));
    function formSinta(r) {
      formHub(r ? "Ubah skor SINTA prodi" : "Tambah prodi pembanding", [
        ["universitas", "Universitas *", "text", null, true], ["prodi", "Program studi *", "text"], ["jenjang", "Jenjang", "select", ["S1", "S2", "S3"]],
        ["skor_overall", "SINTA Score Overall", "number"], ["skor_3yr", "SINTA Score 3Yr", "number"], ["produktivitas", "Overall productivity", "number"],
        ["produktivitas_3yr", "3Yr productivity", "number"], ["per_tanggal", "Per tanggal", "date"], ["url", "URL profil SINTA", "url", null, true],
      ], r, "simpan_sinta_prodi", async () => { D.ring = {}; kelola(); });
    }
    const perluCek = D.art.filter((a) => !a.urutan_dicek);
    tampil(
      pageHead("Kelola · admin", "Kelola SIRISMA", "Tabel skor SINTA, skor dasar prodi, dan pemeriksaan data impor."),
      h("div", { class: "card" },
        h("div", { class: "split" }, h("h2", { style: { margin: 0 }, text: "Bobot prodi, skor pribadi & effort point per indeksasi" }), btnSkor),
        h("p", { class: "muted small", style: { margin: "4px 0 12px" }, text: bisaSkor ? "Perubahan langsung memengaruhi skor seluruh artikel (dihitung ulang di database). Tercatat di audit log."
          : "Hanya superadmin yang dapat mengubah skor." }),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Indeksasi", "Tipe", "Bobot prodi", "Single", "First", "Member", "Effort", "Aktif"].map((t) => h("th", { text: t })))), tbSkor))),
      h("div", { class: "card" },
        h("div", { class: "split" }, h("h2", { style: { margin: 0 }, text: "Skor SINTA program studi (skor dasar & pembanding)" }),
          sup() ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formSinta(null) } }, svg(IKON.tambah, 14), "Tambah prodi") : null),
        h("p", { class: "muted small", style: { margin: "4px 0 12px" }, text: "Baris UGM (disorot) menjadi skor dasar S1/S2/S3 di Beranda. Perbarui dari profil SINTA secara berkala." }),
        h("div", { class: "table-wrap", style: { "max-height": "460px" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Universitas / prodi", "Jenjang", "Overall", "3 tahun", "Per", ""].map((t) => h("th", { text: t })))), tbSinta))),
      h("div", { class: "card" },
        h("h2", { text: `Artikel impor yang urutan penulisnya belum dicek (${perluCek.length})` }),
        perluCek.length ? h("div", { class: "table-wrap", style: { "max-height": "380px" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Judul", "Pemilik", "Dicatat oleh (lama)", ""].map((t) => h("th", { text: t })))),
          h("tbody", null, perluCek.map((a) => h("tr", null, h("td", { text: a.judul }), h("td", { text: a.pemilik || "—" }), h("td", { class: "small muted", text: a.dicatat_oleh || "—" }),
            h("td", null, h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Detail", on: { click: () => detailArtikel(a.id) } })))))))
          : h("div", { class: "notice ok", text: "Semua urutan penulis sudah dicek." })));
  }

  /* ================================================================ KINERJA PUBLIKASI (pejabat + admin) */
  let modPub = null;
  async function publikasi() {
    if (!eks()) { location.hash = "#/"; return; }
    renderNav("publikasi");
    document.title = "Kinerja Publikasi — SIRISMA · Teknik Geodesi UGM";
    if (!window.SirismaPublikasi) return halamanError("Modul tidak termuat", "Muat ulang halaman.");
    if (!modPub) modPub = window.SirismaPublikasi({ h, toast, pesanError, q, S, dialog, bukaBesar, angka, tglIndo, pager, potong, debounce, me: () => me });
    const el = h("div", { class: "pub-wadah" });
    tampil(el);
    await modPub.render(el, true);   // selalu muat ulang saat menu dibuka (mis. setelah menerbitkan artikel di Monitor)
  }

  /* ================================================================ ROUTER */
  async function route() {
    const raw = location.hash.replace(/^#\/?/, "");
    const seg = raw.split("?")[0].split("/").filter(Boolean);
    document.title = "SIRISMA — Riset & Monitoring Artikel · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    if (JEMBATAN) {
      document.title = "Jurnal & Event Hub — Teknik Geodesi UGM";
      if (seg[0] !== "hub") { location.hash = "#/hub"; return; }
      try { return await hub(seg[1]); }
      catch (e) { return halamanError("Terjadi kesalahan", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } })); }
    }
    try {
      if (!seg.length || seg[0] === "beranda") return await beranda();
      if (seg[0] === "monitor") return monitor();
      if (seg[0] === "terbit") return terbit();
      if (seg[0] === "simulator") return simulator();
      if (seg[0] === "hub") return await hub(seg[1]);
      if (seg[0] === "kelola") return await kelola();
      if (seg[0] === "publikasi") return await publikasi();
      if (seg[0] === "artikel" && seg[1]) {
        const a = D.byId[seg[1]];
        if (a) { (a.terbit ? terbit : monitor)(); return detailArtikel(a.id); }
        monitor(); return toast("Artikel tidak ditemukan atau Anda tidak memiliki akses.", "bad");
      }
      if (seg[0] === "baru") { monitor(); return formArtikel(null); }
      location.hash = "#/";
    } catch (e) {
      halamanError("Terjadi kesalahan", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
  }

  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !window.MyDTGD.db || (!window.SKOR && !JEMBATAN)) return halamanError("Modul tidak termuat", "Periksa koneksi internet lalu muat ulang halaman.");
    DB = MyDTGD.db;
    const session = await MyDTGD.wajibMasuk();
    if (JEMBATAN) return bootJembatan(session);
    try { me = await q(S().rpc("saya")); }
    catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} belum diberi akses ke SIRISMA. SIRISMA terbuka untuk dosen Departemen Teknik Geodesi; hubungi admin departemen bila Anda memerlukan akses.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try { mode = me.admin && sessionStorage.getItem("sirisma.tampilan") === "dosen" ? "dosen" : null; } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatPengguna").onclick = () => gantiMode("dosen");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat data artikel…");
    try { await muatData(); }
    catch (e) {
      return halamanError("Tidak dapat memuat data SIRISMA", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    await muatHubSaya();
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sirisma/")); });
    window.addEventListener("hashchange", () => route());
    route();
  }
  /** Halaman jembatan (hub.html): profil dari sirisma.hub_saya — tanpa data artikel. */
  async function bootJembatan(session) {
    try { me = HUB = await q(S().rpc("hub_saya")); }
    catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} belum diberi akses ke Jurnal & Event Hub. Halaman ini terbuka untuk mahasiswa dan dosen Departemen Teknik Geodesi; hubungi admin departemen bila Anda memerlukan akses.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    mode = null;
    terapkanMode();
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sirisma/hub.html")); });
    window.addEventListener("hashchange", () => route());
    route();
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
