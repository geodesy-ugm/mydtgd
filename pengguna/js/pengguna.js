/* ==========================================================================
   PENGGUNA & AKSES — MyDTGD v2.0 · Departemen Teknik Geodesi FT UGM
   --------------------------------------------------------------------------
   Pengganti spreadsheet "Autentifikasi MyDTGD" (tab Dosen, Tendik, Mahasiswa, THL, Tamu, Aplikasi, Akses) dan GAS
   "MyDTGD Auth". KHUSUS SUPERADMIN: semua RPC core.pa_* menolak akun lain.
   * Orang tidak pernah dihapus: "hapus autentifikasi" = login dinonaktifkan dan/atau status jenis diubah (mis. Lulus),
     sehingga data di SIPORTO, SIPINTAS, Lapor Geodesi, dll. tetap utuh.
   * Hak akses per aplikasi = akses bawaan jenis (matriks Aplikasi) + akses khusus per orang (core.akses).
   * Tidak ada login di sini: sesi diambil dari portal (MyDTGD.wajibMasuk). DOM dibangun dengan textContent.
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
  /** replaceChildren yang mengabaikan null/false (DOM asli menulis teks "null"). */
  const isiEl = (el, ...kids) => el.replaceChildren(...kids.flat(Infinity).filter((k) => k !== null && k !== undefined && k !== false));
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
    tambah: "M12 5v14|M5 12h14",
    unduh: "M12 3v12|M7 10l5 5 5-5|M5 21h14",
    unggah: "M12 21V9|M7 14l5-5 5 5|M5 3h14",
    simpan: "M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z|M17 21v-8H7v8|M7 3v5h8",
    kembali: "M19 12H5|M12 19l-7-7 7-7",
    cari: "M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16z|M21 21l-4.35-4.35",
    hapus: "M3 6h18|M8 6V4h8v2|M19 6l-1 14H6L5 6",
    pena: "M12 20h9|M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z",
  };

  function toast(msg, type = "") {
    const t = h("div", { class: "toast " + type, role: "status", text: msg });
    $("#toastZone").append(t);
    setTimeout(() => t.remove(), type === "bad" ? 8000 : 4500);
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
      isiEl(dlg, 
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
  function bukaBesar(judul, subjudul, isi, kaki) {
    const dlg = $("#dialogBesar");
    const x = h("button", { class: "dlg-x", type: "button", "aria-label": "Tutup", text: "×" });
    isiEl(dlg, 
      h("div", { class: "dlg-body" },
        h("div", { class: "dlg-head" }, h("div", null, subjudul ? h("div", { class: "eyebrow", text: subjudul }) : null, h("h2", { text: judul })), x),
        isi),
      kaki ? h("div", { class: "dlg-foot" }, kaki) : null);
    const tutup = () => { if (dlg.open) dlg.close(); };
    x.onclick = tutup;
    if (!dlg.open) dlg.showModal();
    return { dlg, tutup };
  }
  function tglIndo(v, pendek = false) {
    if (!v) return "—";
    const d = new Date(String(v).length === 10 ? v + "T00:00:00" : v);
    if (Number.isNaN(d.getTime())) return "—";
    return d.toLocaleDateString("id-ID", { day: "numeric", month: pendek ? "short" : "long", year: "numeric" });
  }
  function waktuIndo(v) {
    const d = new Date(v);
    if (Number.isNaN(d.getTime())) return "—";
    return d.toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });
  }
  const hariIni = () => { const d = new Date(); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 10); };
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();
  const angka = (v) => Number(v || 0).toLocaleString("id-ID");
  const csvEsc = (v) => `"${String(v === null || v === undefined ? "" : v).replace(/"/g, '""')}"`;
  function unduhCsv(nama, baris) {
    const blob = new Blob(["﻿" + baris.join("\r\n")], { type: "text/csv;charset=utf-8" });
    const a = h("a", { href: URL.createObjectURL(blob), download: nama });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  }
  function debounce(fn, ms) { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); }; }
  function pager(total, st, onChange, sizes = [20, 50, 100, 200]) {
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
      h("span", null, `Menampilkan ${awal}–${Math.min(total, st.page * st.size)} dari ${angka(total)}`, " · ",
        h("select", { "aria-label": "Jumlah per halaman", on: { change: (e) => { st.size = Number(e.target.value); st.page = 1; onChange(); } } },
          sizes.map((z) => h("option", { value: z, selected: z === st.size, text: z + " / halaman" })))),
      pages > 1 ? h("div", { class: "pages" }, btn("‹", st.page - 1, st.page === 1), nums, btn("›", st.page + 1, st.page === pages)) : null);
  }
  const potong = (rows, st) => rows.slice((st.page - 1) * st.size, st.page * st.size);

  /* ---------------------------------------------------------------- konstanta */
  const JENIS = ["dosen", "tendik", "mahasiswa", "thl", "tamu"];
  const JENIS_LABEL = { dosen: "Dosen", tendik: "Tendik", mahasiswa: "Mahasiswa", thl: "THL", tamu: "Tamu" };
  const LEVEL_LABEL = { superadmin: "Superadmin", admin: "Admin", pemantau: "Pemantau", pengguna: "Pengguna", cabut: "Dicabut" };
  const CAKUPAN = [["skripsi", "Skripsi"], ["tesis", "Tesis"], ["disertasi", "Disertasi"], ["kk", "Kemah Kerja"], ["kp", "Kerja Praktik"], ["prgg", "PRGG"]];
  const URUT_APP = ["sipintas", "kpdaftar", "prggdaftar", "skripsilog", "siporto", "sistemasisten", "akurasi", "sirisma", "jurnalhub", "sicapai", "dokumengeodesi", "pesanruang", "sigma", "laporgeodesi"];
  const STATUS = {
    dosen: ["Aktif", "Tugas Belajar", "Pensiun", "Nonaktif"],
    tendik: ["Aktif", "Pensiun", "Nonaktif"],
    mahasiswa: ["Aktif", "Cuti", "Lulus", "Keluar"],
    thl: ["Aktif", "Selesai", "Nonaktif"],
  };
  const JABATAN = ["Ketua Departemen", "Sekretaris Departemen", "Ketua Program Studi S1", "Sekretaris Program Studi S1",
    "Ketua Program Studi S2", "Sekretaris Program Studi S2", "Ketua Program Studi S3", "Sekretaris Program Studi S3"];
  const TABEL = { orang: "Data orang", dosen: "Profil dosen", tendik: "Profil tendik", mahasiswa: "Profil mahasiswa", thl: "Profil THL",
    tamu: "Profil tamu", akses: "Akses aplikasi", aplikasi: "Matriks aplikasi", eksekutif: "Pejabat" };
  const AKSI = { INSERT: "ditambah", UPDATE: "diubah", DELETE: "dihapus" };
  const KOLOM = { aktif: "login aktif", email: "email", nama: "nama", catatan: "catatan", status: "status", level: "level", cakupan: "cakupan",
    peran_khusus: "keterangan", berlaku_sampai: "berlaku s.d.", akses_dasar: "akses bawaan", jabatan: "jabatan", sumber: "sumber",
    nim: "NIM", angkatan: "angkatan", jenjang: "jenjang", kode_dosen: "kode dosen", nama_gelar: "nama bergelar", prodi_homebase: "homebase",
    kbk: "KBK", lab: "lab", nip: "NIP", jabatan_tendik: "jabatan", unit: "unit", instansi: "instansi", keperluan: "keperluan",
    aplikasi_id: "aplikasi", prodi: "prodi", no_hp: "no. HP", periode_kontrak: "periode kontrak", nama_app: "nama", url: "url" };

  /* ---------------------------------------------------------------- state */
  let DB = null, me = null;
  const C = () => DB.schema("core");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const D = { orang: null, byId: {}, apps: [], appMap: {}, kotor: false };
  const ST = { jenis: "semua", login: "aktif", angkatan: "", cari: "", page: 1, size: 20 };
  const namaApp = (id) => (id === "*" ? "Semua aplikasi" : (D.appMap[id] || {}).nama || id);

  const kunciNama = (n) => String(n || "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z\s]/g, " ").replace(/\s+/g, " ").trim();
  /** Pasangan ganda yang "jelas": satu punya email tanpa profil mahasiswa, satu profil mahasiswa tanpa email. */
  function pasanganJelas() {
    return Object.values(D.ganda || {}).filter((xs) => xs.length === 2).map((xs) => {
      const a = xs.find((o) => o.email && !o.mahasiswa), b = xs.find((o) => !o.email && o.mahasiswa);
      return a && b ? { utama: a, duplikat: b } : null;
    }).filter(Boolean);
  }
  async function muatOrang(paksa = false) {
    if (!D.orang || paksa) {
      D.orang = (await q(C().rpc("pa_daftar"))).map((o) => {
        o._cari = [o.nama, o.email, o.dosen && o.dosen.kode, o.mahasiswa && o.mahasiswa.nim, o.tendik && o.tendik.jabatan, o.pejabat]
          .filter(Boolean).join(" ").toLowerCase();
        o._kunci = kunciNama(o.nama);
        return o;
      });
      D.byId = Object.fromEntries(D.orang.map((o) => [o.id, o]));
      // Kemungkinan data ganda = nama sama setelah dirapikan (huruf kecil, tanpa tanda baca/spasi ganda)
      const grup = {};
      D.orang.forEach((o) => { if (o._kunci) (grup[o._kunci] = grup[o._kunci] || []).push(o); });
      D.ganda = Object.fromEntries(Object.entries(grup).filter(([, xs]) => xs.length > 1));
      D.orang.forEach((o) => { o._ganda = D.ganda[o._kunci] ? D.ganda[o._kunci].length : 0; });
    }
    return D.orang;
  }
  async function muatApps() {
    const rows = await q(C().from("aplikasi").select("id,nama,url,akses_dasar,aktif"));
    const urut = (id) => { const i = URUT_APP.indexOf(id); return i < 0 ? 99 : i; };
    D.apps = rows.filter((a) => a.id !== "*").sort((a, b) => urut(a.id) - urut(b.id) || a.id.localeCompare(b.id));
    D.appMap = Object.fromEntries(rows.map((a) => [a.id, a]));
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
  function field(label, input, hint) {
    return h("div", { class: "field" }, h("label", { text: label, for: input.id || null }), input, hint ? h("span", { class: "hint", text: hint }) : null);
  }
  let idSeq = 0;
  function inp(nilai, attrs = {}) {
    return h("input", { class: "input", id: "f" + (++idSeq), value: nilai === null || nilai === undefined ? "" : String(nilai), ...attrs });
  }
  function sel(opsi, nilai, attrs = {}) {
    return h("select", { class: "input", id: "f" + (++idSeq), ...attrs },
      opsi.map((o) => { const [v, t] = Array.isArray(o) ? o : [o, o]; return h("option", { value: v, selected: String(v) === String(nilai ?? ""), text: t }); }));
  }
  const jenisBadge = (j, status) => h("span", { class: "badge jenis-badge " + j + (status && !["Aktif", ""].includes(status) ? " dim" : ""),
    text: JENIS_LABEL[j] + (status && !["Aktif", ""].includes(status) ? " · " + status : "") });
  const lvlTeks = (l) => h("span", { class: "lvl " + (l || "none"), text: l ? LEVEL_LABEL[l] || l : "Tidak ada akses" });

  function renderNav(aktif) {
    const items = [["#/", "Pengguna", "orang"], ["#/mahasiswa", "Impor & Kelulusan", "mahasiswa"], ["#/aplikasi", "Aplikasi & Admin", "aplikasi"],
      ["#/pejabat", "Pejabat", "pejabat"], ["#/riwayat", "Riwayat", "riwayat"]];
    $("#mainNav").replaceChildren(...items.map(([u, t, k]) => h("a", { href: u, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null, text: t })));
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
    const trig = $("#userTrigger"), dd = $("#userDropdown");
    trig.onclick = (e) => { e.stopPropagation(); dd.hidden = !dd.hidden; trig.setAttribute("aria-expanded", String(!dd.hidden)); };
    document.addEventListener("click", (e) => { if (!dd.hidden && !dd.contains(e.target)) { dd.hidden = true; trig.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").onclick = async () => {
      try { sessionStorage.removeItem("mydtgd.portal.session"); } catch (_) { /* abaikan */ }
      await MyDTGD.keluar();
      location.replace("../");
    };
  }

  /* ================================================================ 1. DAFTAR PENGGUNA */
  function cocok(o) {
    if (ST.jenis === "ganda") { if (!o._ganda) return false; }
    else if (ST.jenis === "lain") { if (JENIS.some((j) => o[j])) return false; }
    else if (ST.jenis === "admin") { if (!(o.super || (o.admin || []).length || o.pejabat)) return false; }
    else if (ST.jenis !== "semua" && !o[ST.jenis]) return false;
    if (ST.jenis !== "ganda" && ST.login === "aktif" && !o.aktif) return false;
    if (ST.jenis !== "ganda" && ST.login === "nonaktif" && o.aktif) return false;
    if (ST.jenis === "mahasiswa" && ST.angkatan && String((o.mahasiswa || {}).angkatan) !== ST.angkatan) return false;
    if (ST.cari && !ST.cari.split(/\s+/).every((w) => o._cari.includes(w))) return false;
    return true;
  }
  function keterangan(o) {
    const x = [];
    if (o.dosen) x.push([o.dosen.kode || "—", o.dosen.homebase ? "homebase " + o.dosen.homebase : null, o.dosen.kbk].filter(Boolean).join(" · "));
    if (o.mahasiswa) x.push(`${o.mahasiswa.nim} · ${o.mahasiswa.jenjang || ""} ${o.mahasiswa.angkatan || ""}`.trim());
    if (o.tendik && o.tendik.jabatan) x.push(o.tendik.jabatan);
    if (o.thl && o.thl.unit) x.push("THL · " + o.thl.unit);
    if (o.tamu) x.push([o.tamu.instansi || "Tamu", o.tamu.berlaku_sampai ? "s.d. " + tglIndo(o.tamu.berlaku_sampai, true) : null].filter(Boolean).join(" · "));
    return x;
  }
  function aksesBadges(o) {
    const b = [];
    if (o.super) b.push(h("span", { class: "badge gold", text: "Superadmin" }));
    (o.admin || []).forEach((a) => b.push(h("span", { class: "badge gold", text: "Admin " + namaApp(a) })));
    (o.akses || []).filter((a) => a[1] === "pemantau" && a[2]).forEach((a) => b.push(h("span", { class: "badge", text: "Pemantau " + namaApp(a[0]) })));
    (o.akses || []).filter((a) => a[1] === "pengguna" && a[2]).forEach((a) => b.push(h("span", { class: "badge dim", text: "+ " + namaApp(a[0]) })));
    (o.akses || []).filter((a) => a[1] === "cabut" && a[2]).forEach((a) => b.push(h("span", { class: "badge bad", text: "Dicabut " + namaApp(a[0]) })));
    if (o.pejabat) b.push(h("span", { class: "badge ok", text: o.pejabat }));
    return b;
  }

  async function halamanOrang() {
    renderNav("orang");
    memuat("Memuat daftar pengguna…");
    const semua = await muatOrang();
    const hitung = (fn) => semua.filter(fn).length;
    const stat = (label, nilai, jenis, login, warn) => h("button", {
      type: "button", class: "stat" + (warn ? " warn" : "") + (ST.jenis === jenis && ST.login === login ? " active" : ""),
      on: { click: () => { ST.jenis = jenis; ST.login = login; ST.page = 1; ST.angkatan = ""; halamanOrang(); } } },
      h("b", { text: angka(nilai) }), h("span", { text: label }));
    const stats = h("div", { class: "stats" },
      stat("Dosen aktif", hitung((o) => o.aktif && o.jenis.includes("dosen")), "dosen", "aktif"),
      stat("Tendik aktif", hitung((o) => o.aktif && o.jenis.includes("tendik")), "tendik", "aktif"),
      stat("Mahasiswa aktif", hitung((o) => o.aktif && o.jenis.includes("mahasiswa")), "mahasiswa", "aktif"),
      stat("THL aktif", hitung((o) => o.aktif && o.jenis.includes("thl")), "thl", "aktif"),
      stat("Tamu aktif", hitung((o) => o.aktif && o.jenis.includes("tamu")), "tamu", "aktif"),
      stat("Login nonaktif", hitung((o) => !o.aktif), "semua", "nonaktif", true));

    const hero = h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("div", { class: "eyebrow", text: "MyDTGD · Khusus superadmin" }),
      h("h1", { text: "Pengguna & Akses" }),
      h("p", { text: "Satu tempat untuk mengatur siapa yang bisa masuk MyDTGD, aplikasi yang terbuka untuknya, admin tiap aplikasi, dan pejabat. Menggantikan spreadsheet Autentifikasi MyDTGD." }),
      h("div", { class: "actions" },
        h("a", { class: "btn btn-gold", href: "#/orang/baru" }, svg(IKON.tambah), "Tambah orang"),
        h("a", { class: "btn btn-outline", href: "#/mahasiswa" }, svg(IKON.unggah), "Impor mahasiswa (CSV)")));

    const nGanda = Object.keys(D.ganda || {}).length;
    const jenisOpsi = [["semua", "Semua"], ...JENIS.map((j) => [j, JENIS_LABEL[j]]), ["admin", "Admin & pejabat"], ["lain", "Tanpa jenis"],
      ...(nGanda ? [["ganda", `Kemungkinan ganda (${nGanda})`]] : [])];
    const chips = h("div", { class: "tagbar" }, h("span", { class: "label", text: "Tampilkan:" }),
      jenisOpsi.map(([v, t]) => h("button", { type: "button", class: "chip" + (ST.jenis === v ? " active" : ""), text: t,
        on: { click: () => { ST.jenis = v; ST.page = 1; ST.angkatan = ""; halamanOrang(); } } })));
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, email, NIM, kode dosen, jabatan…", value: ST.cari, "aria-label": "Cari pengguna" });
    const login = sel([["aktif", "Login aktif"], ["nonaktif", "Login nonaktif"], ["semua", "Semua status login"]], ST.login, { "aria-label": "Status login" });
    const angkatanList = [...new Set(semua.filter((o) => o.mahasiswa).map((o) => o.mahasiswa.angkatan).filter(Boolean))].sort((a, b) => b - a);
    const angk = ST.jenis === "mahasiswa" ? sel([["", "Semua angkatan"], ...angkatanList.map((a) => [String(a), "Angkatan " + a])], ST.angkatan, { "aria-label": "Angkatan" }) : null;
    const wadah = h("div");
    const unduh = h("button", { class: "btn btn-outline btn-sm", type: "button" }, svg(IKON.unduh, 16), "Unduh CSV");
    const toolbar = h("div", { class: "toolbar" }, cari, login, angk, unduh);

    function gambar() {
      const rows = semua.filter(cocok);
      if (ST.jenis === "ganda") rows.sort((a, b) => a._kunci.localeCompare(b._kunci) || (b.email ? 1 : 0) - (a.email ? 1 : 0));
      const tb = h("tbody", null, potong(rows, ST).map((o) => h("tr", { class: "click" + (o.aktif ? "" : " redup"), on: { click: () => { location.hash = "#/orang/" + o.id; } } },
        h("td", null, h("span", { class: "nm", text: o.nama }), h("span", { class: "cell-sub", text: o.email || "tanpa email (tidak bisa masuk)" })),
        h("td", null, h("div", { class: "chips" }, JENIS.filter((j) => o[j]).map((j) => jenisBadge(j, j === "tamu" ? null : o[j].status)),
          !JENIS.some((j) => o[j]) ? h("span", { class: "badge dim", text: "Tanpa jenis" }) : null,
          o._ganda ? h("span", { class: "badge warn", text: "Kemungkinan ganda", title: `${o._ganda} data dengan nama yang sama` }) : null)),
        h("td", null, keterangan(o).map((k) => h("span", { class: "cell-sub", text: k }))),
        h("td", null, h("div", { class: "chips" }, aksesBadges(o))),
        h("td", null, o.aktif ? (o.email ? h("span", { class: "badge ok", text: "Aktif" }) : h("span", { class: "badge dim", text: "Tanpa email" }))
          : h("span", { class: "badge bad", text: "Nonaktif" })),
        h("td", { class: "aksi" }, h("a", { class: "btn btn-sm btn-outline", href: "#/orang/" + o.id, text: "Kelola", on: { click: (e) => e.stopPropagation() } })))));
      isiEl(wadah, 
        rows.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Nama", "Jenis", "Keterangan", "Akses khusus", "Login", ""].map((t) => h("th", { text: t })))), tb))
          : h("div", { class: "empty", text: "Tidak ada pengguna yang cocok dengan filter ini." }),
        rows.length > 20 ? pager(rows.length, ST, gambar) : null);
      unduh.onclick = () => unduhCsv(`pengguna_mydtgd_${hariIni()}.csv`, [
        ["email", "nama", "login", "jenis_aktif", "kode_dosen", "nim", "angkatan", "jenjang", "status_mahasiswa", "jabatan_tendik", "admin", "pejabat"].join(","),
        ...rows.map((o) => [o.email, o.nama, o.aktif ? "aktif" : "nonaktif", o.jenis.join(" "), o.dosen && o.dosen.kode, o.mahasiswa && o.mahasiswa.nim,
          o.mahasiswa && o.mahasiswa.angkatan, o.mahasiswa && o.mahasiswa.jenjang, o.mahasiswa && o.mahasiswa.status, o.tendik && o.tendik.jabatan,
          [o.super ? "superadmin" : null, ...(o.admin || [])].filter(Boolean).join(" "), o.pejabat].map(csvEsc).join(","))]);
    }
    cari.addEventListener("input", debounce(() => { ST.cari = cari.value.trim().toLowerCase(); ST.page = 1; gambar(); }, 200));
    login.onchange = () => { ST.login = login.value; ST.page = 1; halamanOrang(); };
    if (angk) angk.onchange = () => { ST.angkatan = angk.value; ST.page = 1; gambar(); };
    gambar();
    const jelas = pasanganJelas();
    const bannerGanda = ST.jenis === "ganda" ? h("div", { class: "notice warn ganda-info" },
      h("div", null, h("b", { text: `${nGanda} nama tercatat lebih dari sekali. ` }),
        "Biasanya karena diimpor dari aplikasi berbeda (mis. Sistem Asisten dengan email, Kemah Kerja dengan NIM tanpa email). Buka salah satu lalu pilih ",
        h("b", { text: "Gabungkan" }), ". Nama yang sama belum tentu orang yang sama — periksa NIM/emailnya dulu."),
      jelas.length ? h("button", { class: "btn btn-sm btn-primary", type: "button", text: `Gabungkan ${jelas.length} pasangan yang jelas…`,
        on: { click: () => gabungBanyak(jelas) } }) : null) : null;
    tampil(hero, stats, chips, bannerGanda, toolbar, wadah);
    if (ST.cari) cari.focus();
  }

  /* ================================================================ 2. DETAIL / TAMBAH ORANG */
  const FIELD_PROFIL = {
    dosen: [["kode_dosen", "Kode dosen", "3 huruf, mis. TAD"], ["nama_gelar", "Nama lengkap bergelar"], ["nip", "NIP"], ["kbk", "KBK"], ["lab", "Laboratorium"],
      ["prodi_homebase", "Homebase", null, ["", "S1", "S2", "S3"]], ["status", "Status", null, STATUS.dosen]],
    tendik: [["jabatan", "Jabatan"], ["nip", "NIP"], ["status", "Status", null, STATUS.tendik]],
    mahasiswa: [["nim", "NIM", "contoh 23/511994/TK/56283"], ["angkatan", "Angkatan", "kosong = dari NIM"], ["jenjang", "Jenjang", null, ["S1", "S2", "S3"]],
      ["prodi", "Program studi", "opsional"], ["status", "Status", "Lulus/Keluar tidak membuka aplikasi mahasiswa", STATUS.mahasiswa]],
    thl: [["unit", "Unit / tim"], ["no_hp", "No. HP"], ["periode_kontrak", "Periode kontrak"], ["status", "Status", null, STATUS.thl]],
    tamu: [["nama_gelar", "Nama lengkap bergelar"], ["instansi", "Instansi"], ["keperluan", "Keperluan"], ["berlaku_sampai", "Berlaku sampai", "kosong = tanpa batas", "date"]],
  };

  function kartuProfil(jenis, data, onUbah, onHapus) {
    const isian = {};
    const grid = h("div", { class: "form-grid" });
    FIELD_PROFIL[jenis].forEach(([k, label, hint, opsi]) => {
      let el;
      if (Array.isArray(opsi)) el = sel(opsi.map((v) => [v, v || "—"]), data[k] ?? opsi[0]);
      else if (opsi === "date") el = inp(data[k] || "", { type: "date" });
      else el = inp(data[k] ?? "", k === "angkatan" ? { type: "number", min: 1980, max: 2100 } : {});
      el.addEventListener("input", onUbah); el.addEventListener("change", onUbah);
      isian[k] = el;
      grid.append(field(label, el, hint));
    });
    const kartu = h("section", { class: "card prof-card " + jenis },
      h("div", { class: "split", style: { "margin-bottom": "12px" } }, h("h2", { text: "Profil " + JENIS_LABEL[jenis] }),
        onHapus ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Batal tambah", on: { click: onHapus } }) : null),
      grid);
    return { kartu, nilai: () => Object.fromEntries(Object.entries(isian).map(([k, el]) => [k, el.value.trim()])) };
  }

  async function halamanDetail(id) {
    renderNav("orang");
    memuat();
    const baru = id === "baru";
    let o = null;
    if (!baru) {
      try { o = await q(C().rpc("pa_orang", { p_id: id })); }
      catch (e) { return halamanError("Pengguna tidak ditemukan", pesanError(e), h("a", { class: "btn btn-primary", href: "#/", text: "Kembali ke daftar" })); }
    }
    o = o || { email: "", nama: "", aktif: true, catatan: "", jenis: [], akses: [], efektif: [] };
    D.kotor = false;
    const tandai = () => { D.kotor = true; btnSimpan.disabled = false; info.textContent = "Ada perubahan yang belum disimpan."; };

    // Akun & login
    const fEmail = inp(o.email || "", { type: "email", autocomplete: "off", placeholder: "nama@ugm.ac.id" });
    const fNama = inp(o.nama || "", { autocomplete: "off" });
    const fAktif = h("input", { type: "checkbox", checked: !!o.aktif, disabled: !!o.saya, id: "fAktif" });
    const fCat = h("textarea", { class: "input", id: "f" + (++idSeq), rows: 2, value: o.catatan || "" });
    [fEmail, fNama, fCat].forEach((x) => x.addEventListener("input", tandai));
    fAktif.addEventListener("change", tandai);
    const kartuAkun = h("section", { class: "card" },
      h("h2", { text: "Akun & login" }),
      h("div", { class: "form-grid" }, field("Email (akun Google)", fEmail, "Email inilah yang dipakai untuk masuk MyDTGD."), field("Nama", fNama, "Nama tanpa gelar (untuk sapaan).")),
      h("div", { style: { margin: "14px 0" } },
        h("label", { class: "switch", for: "fAktif" }, fAktif, "Login MyDTGD aktif"),
        h("p", { class: "muted small", style: { "margin-top": "4px" },
          text: o.saya ? "Ini akun Anda sendiri; login tidak bisa dinonaktifkan dari sini."
            : "Nonaktif = tidak bisa masuk portal maupun aplikasi mana pun. Datanya (nilai, portofolio, pelanggaran, dll.) tetap tersimpan." })),
      field("Catatan (opsional, hanya terlihat superadmin)", fCat),
      !baru ? h("p", { class: "muted small", style: { "margin-top": "10px" }, text: `Dibuat ${waktuIndo(o.dibuat)} · diubah ${waktuIndo(o.diubah)}` }) : null);

    // Profil per jenis
    const profil = {};
    const wadahProfil = h("div");
    const wadahTambah = h("div", { class: "tambah-jenis" });
    function gambarTambah() {
      const sisa = JENIS.filter((j) => !profil[j]);
      isiEl(wadahTambah, ...[sisa.length ? h("span", { class: "muted small", text: "Tambahkan sebagai:" }) : null,
        ...sisa.map((j) => h("button", { class: "btn btn-outline btn-sm", type: "button", on: { click: () => tambahProfil(j, {}, true) } }, svg(IKON.tambah, 14), JENIS_LABEL[j]))].filter(Boolean));
    }
    function tambahProfil(j, data, baruDitambah) {
      const kp = kartuProfil(j, data, tandai, baruDitambah ? () => { kp.kartu.remove(); delete profil[j]; gambarTambah(); } : null);
      profil[j] = kp;
      wadahProfil.append(kp.kartu);
      gambarTambah();
      if (baruDitambah) { tandai(); kp.kartu.querySelector("input, select").focus(); }
    }
    JENIS.forEach((j) => { if (o[j]) tambahProfil(j, o[j], false); });
    gambarTambah();

    const info = h("span", { class: "info", text: baru ? "Isi email, nama, lalu tambahkan minimal satu jenis." : "Tidak ada perubahan." });
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button", disabled: !baru }, svg(IKON.simpan, 16), baru ? "Simpan orang baru" : "Simpan perubahan");
    btnSimpan.onclick = async () => {
      const p = { id: baru ? null : o.id, email: fEmail.value.trim(), nama: fNama.value.trim(), aktif: fAktif.checked, catatan: fCat.value.trim() };
      Object.entries(profil).forEach(([j, kp]) => { p[j] = kp.nilai(); });
      if (!p.nama) return toast("Nama wajib diisi.", "bad");
      if (!p.email && !(await dialog({ title: "Simpan tanpa email?", body: "Orang tanpa email tidak bisa masuk MyDTGD (mis. data mahasiswa S2/S3 lama dari SIPINTAS).", ok: "Simpan tanpa email" }))) return;
      if (baru && !Object.keys(profil).length && !(await dialog({ title: "Tanpa jenis?", body: "Orang tanpa jenis hanya bisa membuka aplikasi yang diberikan per orang di bagian Akses aplikasi.", ok: "Tetap simpan" }))) return;
      if (!baru && o.aktif && !p.aktif && !(await dialog({ title: "Nonaktifkan login?", danger: true, ok: "Nonaktifkan",
        body: `${p.nama} tidak akan bisa masuk portal maupun aplikasi MyDTGD. Datanya tetap tersimpan dan login bisa diaktifkan kembali kapan saja.` }))) return;
      btnSimpan.disabled = true; info.textContent = "Menyimpan…";
      try {
        const idBaru = await q(C().rpc("pa_simpan_orang", { p }));
        D.kotor = false;
        await muatOrang(true);
        toast(baru ? "Orang baru disimpan." : "Perubahan disimpan.", "ok");
        if (baru) location.hash = "#/orang/" + idBaru; else halamanDetail(o.id);
      } catch (e) { btnSimpan.disabled = false; info.textContent = "Belum tersimpan."; toast(pesanError(e), "bad"); }
    };
    const savebar = h("div", { class: "savebar" }, info, h("div", { class: "actions" }, h("a", { class: "btn btn-outline", href: "#/", text: "Kembali" }), btnSimpan));

    const head = h("div", null,
      h("a", { class: "back", href: "#/" }, svg(IKON.kembali, 16), "Semua pengguna"),
      pageHead(baru ? "Pengguna baru" : "Pengguna", baru ? "Tambah orang" : o.nama, baru ? "Untuk banyak mahasiswa sekaligus, pakai Impor mahasiswa (CSV)." : o.email || "tanpa email"),
      !baru ? h("div", { class: "chips", style: { "margin": "-8px 0 18px" } },
        o.aktif ? h("span", { class: "badge ok", text: "Login aktif" }) : h("span", { class: "badge bad", text: "Login nonaktif" }),
        o.super ? h("span", { class: "badge gold", text: "Superadmin" }) : null,
        o.jenis.map((j) => jenisBadge(j)), o.pejabat ? h("span", { class: "badge ok", text: o.pejabat.jabatan }) : null) : null);

    // Bilah simpan menempel di bawah layar selama formulir akun & profil terlihat; akses aplikasi punya tombol simpan per baris
    const bagian = [head, kartuAkun, wadahProfil, h("div", { class: "card", style: { "margin-top": "16px" } }, wadahTambah), savebar];
    if (!baru) bagian.push(kartuGanda(o), kartuAkses(o), kartuPejabatOrang(o), await kartuRiwayat(o.id));
    tampil(bagian);
  }

  /* -------- data ganda: gabungkan dua data orang */
  function ringkasOrang(o) {
    if (!o) return "—";
    const x = [o.email || "tanpa email (tidak bisa masuk)"];
    if (o.mahasiswa) x.push(`NIM ${o.mahasiswa.nim} · ${o.mahasiswa.jenjang || ""} ${o.mahasiswa.angkatan || ""} · ${o.mahasiswa.status}`);
    if (o.dosen) x.push("Dosen" + (o.dosen.kode ? " " + o.dosen.kode : ""));
    if (o.tendik) x.push("Tendik" + (o.tendik.jabatan ? " · " + o.tendik.jabatan : ""));
    if (o.thl) x.push("THL" + (o.thl.unit ? " · " + o.thl.unit : ""));
    if (o.tamu) x.push("Tamu" + (o.tamu.instansi ? " · " + o.tamu.instansi : ""));
    if (!JENIS.some((j) => o[j])) x.push("tanpa jenis");
    x.push(o.aktif ? "login aktif" : "login nonaktif");
    return x.join(" · ");
  }
  function kartuGanda(o) {
    const sama = ((D.ganda || {})[kunciNama(o.nama)] || []).filter((x) => x.id !== o.id);
    const dl = h("datalist", { id: "dlOrangGabung" }, D.orang.filter((x) => x.id !== o.id)
      .map((x) => h("option", { value: x.email || (x.mahasiswa && x.mahasiswa.nim) || x.id, text: x.nama })));
    const cari = inp("", { list: "dlOrangGabung", placeholder: "email atau NIM data lain…", "aria-label": "Cari data lain untuk digabung" });
    const pilih = h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Gabungkan dengan data ini…", on: { click: () => {
      const v = cari.value.trim().toLowerCase();
      const lain = D.orang.find((x) => x.id !== o.id && (String(x.email || "").toLowerCase() === v || (x.mahasiswa && x.mahasiswa.nim.toLowerCase() === v) || x.id === v));
      if (!lain) return toast("Data tidak ditemukan. Pilih dari saran (email atau NIM).", "bad");
      dialogGabung(o.id, lain.id);
    } } });
    return h("section", { class: "card" + (sama.length ? " ganda-kartu" : ""), style: { "margin-top": "16px" } },
      h("h2", { text: sama.length ? `Kemungkinan data ganda (${sama.length})` : "Gabungkan data ganda" }),
      h("p", { class: "muted small", style: { margin: "-6px 0 12px" },
        text: "Bila orang yang sama tercatat dua kali (mis. dari impor aplikasi yang berbeda), gabungkan: semua datanya — nilai, portofolio, logbook, pelanggaran, pesanan ruang, akses — dipindah ke satu data, lalu data ganda dihapus." }),
      sama.length ? h("div", { class: "list" }, sama.map((x) => h("div", { class: "split ganda-baris" },
        h("div", null, h("a", { class: "nm", href: "#/orang/" + x.id, text: x.nama }), h("span", { class: "cell-sub", text: ringkasOrang(x) })),
        h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Gabungkan…", on: { click: () => dialogGabung(o.id, x.id) } })))) : null,
      h("div", { class: "toolbar", style: { "margin-top": sama.length ? "12px" : "0" } }, dl, cari, pilih));
  }

  /** Data utama bawaan: yang punya email (bisa masuk); bila sama-sama punya, data yang sedang dibuka. */
  function urutanGabung(idA, idB) {
    const a = D.byId[idA], b = D.byId[idB];
    if (!a.email && b.email) return [b, a];
    if (a.email && b.email && !a.aktif && b.aktif) return [b, a];
    return [a, b];
  }
  const NAMA_SKEMA = { sipintas: "SIPINTAS", siporto: "SIPORTO", sistemasisten: "Sistem Asisten", akurasi: "AKURASI", sirisma: "SIRISMA",
    sicapai: "SICAPAI", dokumen: "Dokumen Geodesi", pesanruang: "Pesan Ruang", sigma: "SIGMA", laporgeodesi: "Lapor Geodesi", core: "Inti MyDTGD" };

  function dialogGabung(idA, idB) {
    let [u, d] = urutanGabung(idA, idB);
    let nim = null;
    const isi = h("div");
    const tombol = h("button", { class: "btn btn-primary", type: "button", text: "Gabungkan", disabled: true });
    const { tutup } = bukaBesar("Gabungkan data ganda", "Pengguna & Akses", isi,
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), tombol]);

    async function gambar() {
      const duaMhs = u.mahasiswa && d.mahasiswa && u.mahasiswa.jenjang === d.mahasiswa.jenjang;
      if (duaMhs && ![u.mahasiswa.nim, d.mahasiswa.nim].includes(nim)) nim = u.mahasiswa.nim;
      if (!duaMhs) nim = null;
      const kartu = (o, label, kelas) => h("div", { class: "gabung-kartu " + kelas },
        h("div", { class: "eyebrow", text: label }), h("b", { text: o.nama }), h("span", { class: "cell-sub", text: ringkasOrang(o) }));
      const tukar = h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "⇄ Tukar", title: "Tukar data utama dan data yang dihapus",
        on: { click: () => { [u, d] = [d, u]; gambar(); } } });
      const pilihNim = duaMhs ? h("fieldset", { class: "pilih-nim" }, h("legend", { text: "Keduanya punya NIM — pilih yang benar:" }),
        [u.mahasiswa.nim, d.mahasiswa.nim].map((v) => h("label", null,
          h("input", { type: "radio", name: "nimGabung", value: v, checked: v === nim, on: { change: () => { nim = v; gambar(); } } }), " " + v))) : null;
      const hasil = h("div", null, h("p", { class: "muted", text: "Memeriksa data yang akan dipindah…" }));
      isiEl(isi, h("div", { class: "gabung-dua" }, kartu(u, "Dipertahankan (data utama)", "utama"), tukar, kartu(d, "Dihapus setelah datanya dipindah", "hapus")),
        pilihNim, hasil);
      tombol.disabled = true;
      try {
        const r = await q(C().rpc("pa_gabung_orang", { p_utama: u.id, p_duplikat: d.id, p_simpan: false, p_nim: nim }));
        const total = Number(r.total_baris || 0);
        isiEl(hasil,
          h("h3", { class: "gabung-sub", text: total ? `${angka(total)} baris data aplikasi dipindah ke data utama` : "Tidak ada data aplikasi yang perlu dipindah" }),
          (r.pindah || []).length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Aplikasi", "Tabel", "Baris"].map((t) => h("th", { text: t })))),
            h("tbody", null, r.pindah.map((p) => h("tr", null, h("td", { text: NAMA_SKEMA[p.tabel.split(".")[0]] || p.tabel.split(".")[0] }),
              h("td", null, h("code", { text: p.tabel.split(".")[1] })), h("td", { text: angka(p.baris) })))))) : null,
          (r.catatan || []).length ? h("ul", { class: "perubahan", style: { "margin-top": "10px" } }, r.catatan.map((c) => h("li", { text: c }))) : null,
          h("div", { class: "notice warn", style: { "margin-top": "12px" },
            text: `“${d.nama}”${d.email ? " (" + d.email + ")" : ""} akan dihapus setelah semua datanya dipindah. Tindakan ini tidak bisa dibatalkan.` }));
        tombol.disabled = false;
      } catch (e) {
        isiEl(hasil, h("div", { class: "notice bad", text: pesanError(e) }));
      }
    }
    tombol.onclick = async () => {
      tombol.disabled = true;
      try {
        await q(C().rpc("pa_gabung_orang", { p_utama: u.id, p_duplikat: d.id, p_simpan: true, p_nim: nim }));
        tutup();
        toast(`Data “${u.nama}” digabung.`, "ok");
        await muatOrang(true);
        if (location.hash === "#/orang/" + u.id) halamanDetail(u.id); else location.hash = "#/orang/" + u.id;
      } catch (e) { tombol.disabled = false; toast(pesanError(e), "bad"); }
    };
    gambar();
  }

  /** Gabungkan banyak pasangan "jelas" sekaligus (satu per satu di server; yang gagal dilaporkan). */
  function gabungBanyak(pasangan) {
    const pilih = new Map(pasangan.map((p) => [p.duplikat.id, true]));
    const isi = h("div");
    const tombol = h("button", { class: "btn btn-primary", type: "button" });
    const hitung = () => { const n = [...pilih.values()].filter(Boolean).length; tombol.disabled = !n; tombol.textContent = n ? `Gabungkan ${n} pasangan` : "Tidak ada yang dipilih"; };
    const { tutup } = bukaBesar("Gabungkan pasangan yang jelas", "Kemungkinan ganda", isi,
      [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => { tutup(); halamanOrang(); } } }), tombol]);
    const baris = pasangan.map((p) => {
      const cb = h("input", { type: "checkbox", checked: true, "aria-label": "Pilih " + p.utama.nama, on: { change: (e) => { pilih.set(p.duplikat.id, e.target.checked); hitung(); } } });
      const st = h("td", { class: "small muted", text: "—" });
      return { p, st, tr: h("tr", null, h("td", null, cb), h("td", null, h("span", { class: "nm", text: p.utama.nama }), h("span", { class: "cell-sub", text: p.utama.email })),
        h("td", null, h("span", { class: "cell-sub", text: `NIM ${p.duplikat.mahasiswa.nim} · ${p.duplikat.mahasiswa.jenjang} ${p.duplikat.mahasiswa.angkatan}` })), st) };
    });
    isiEl(isi, h("p", { class: "muted small", text: "Setiap pasangan: satu data punya email tetapi tanpa profil mahasiswa, satu lagi profil mahasiswa (NIM) tanpa email. Hasilnya satu orang dengan email + NIM; semua nilai/data aplikasi ikut pindah. Hapus centang bila ternyata orang yang berbeda." }),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["", "Data utama (email)", "Profil mahasiswa yang digabung", "Hasil"].map((t) => h("th", { text: t })))),
        h("tbody", null, baris.map((b) => b.tr)))));
    hitung();
    tombol.onclick = async () => {
      tombol.disabled = true;
      let ok = 0, gagal = 0;
      for (const b of baris) {
        if (!pilih.get(b.p.duplikat.id)) continue;
        b.st.textContent = "memproses…";
        try {
          const r = await q(C().rpc("pa_gabung_orang", { p_utama: b.p.utama.id, p_duplikat: b.p.duplikat.id, p_simpan: true, p_nim: null }));
          b.st.textContent = `✓ digabung (${angka(r.total_baris)} baris dipindah)`; b.st.className = "small"; ok++;
          pilih.set(b.p.duplikat.id, false);
        } catch (e) { b.st.textContent = "✗ " + pesanError(e); b.st.className = "small login-off"; gagal++; }
      }
      toast(`${ok} pasangan digabung${gagal ? `, ${gagal} gagal` : ""}.`, gagal ? "bad" : "ok");
      await muatOrang(true);
      hitung();
    };
  }

  /* -------- akses aplikasi satu orang */
  function kartuAkses(o) {
    const khusus = Object.fromEntries(o.akses.map((a) => [a.aplikasi, a]));
    const efektif = Object.fromEntries(o.efektif.map((e) => [e.aplikasi, e.level]));
    const superRow = khusus["*"];
    const superBox = h("div", { class: "super-box" },
      h("div", null, h("b", { text: o.super ? "Superadmin semua aplikasi" : "Bukan superadmin" }),
        h("p", { text: o.super ? "Akses penuh ke semua aplikasi dan data (termasuk nilai) serta halaman ini." : "Superadmin = akses penuh ke semua aplikasi dan data, serta mengelola pengguna." })),
      h("button", { class: "btn btn-sm " + (o.super ? "btn-danger" : "btn-outline"), type: "button", disabled: o.super && o.saya,
        text: o.super ? "Cabut superadmin" : "Jadikan superadmin",
        on: { click: async () => {
          const jadi = !o.super;
          const ok = await dialog({ title: jadi ? `Jadikan ${o.nama} superadmin?` : `Cabut superadmin ${o.nama}?`, danger: jadi, ok: jadi ? "Jadikan superadmin" : "Cabut",
            body: jadi ? "Superadmin bisa melihat dan mengubah semua data di 10 aplikasi (termasuk nilai) dan mengelola pengguna di halaman ini."
              : "Akses khusus per aplikasi lainnya tetap berlaku." });
          if (!ok) return;
          try {
            await q(C().rpc("pa_simpan_akses", { p_orang: o.id, p_aplikasi: "*", p_level: jadi ? "superadmin" : null,
              p_peran_khusus: superRow ? superRow.peran_khusus : null, p_catatan: jadi ? "Diberikan lewat Pengguna & Akses" : null }));
            toast(jadi ? "Superadmin ditambahkan." : "Superadmin dicabut.", "ok");
            await muatOrang(true); halamanDetail(o.id);
          } catch (e) { toast(pesanError(e), "bad"); }
        } } }));

    const rows = D.apps.map((ap) => {
      const k = khusus[ap.id] || null;
      const dasar = (ap.akses_dasar || []).filter((j) => o.jenis.includes(j));
      const lvl = sel([["", "— (ikut bawaan)"], ["pengguna", "Pengguna"], ["pemantau", "Pemantau"], ["admin", "Admin"], ["cabut", "Cabut akses"]], k ? k.level : "",
        { "aria-label": "Akses khusus " + ap.nama });
      const ket = inp(k ? k.peran_khusus || "" : "", { placeholder: "keterangan, mis. Admin Skripsi", "aria-label": "Keterangan " + ap.nama });
      const tgl = inp(k ? k.berlaku_sampai || "" : "", { type: "date", "aria-label": "Berlaku sampai " + ap.nama });
      const cak = ap.id === "sipintas" ? CAKUPAN.map(([v, t]) => h("input", { type: "checkbox", value: v, checked: !!(k && k.cakupan && k.cakupan.includes(v)) })) : null;
      const btn = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Simpan", hidden: true });
      const tr = h("tr", null,
        h("td", null, h("span", { class: "nm", text: ap.nama }), !ap.aktif ? h("span", { class: "cell-sub", text: "aplikasi nonaktif" }) : null),
        h("td", null, dasar.length ? h("span", { class: "small", text: "Ya · " + dasar.map((j) => JENIS_LABEL[j]).join(", ") }) : h("span", { class: "muted small", text: "—" })),
        h("td", null, lvl, ket,
          cak ? h("div", { class: "cakupan" }, h("span", { class: "muted", text: "Modul:" }),
            cak.map((c, i) => h("label", null, c, CAKUPAN[i][1])), h("span", { class: "muted", text: "(kosong = semua)" })) : null),
        h("td", null, tgl),
        h("td", null, lvlTeks(efektif[ap.id])),
        h("td", { class: "aksi" }, btn));
      const ubah = () => {
        const v = lvl.value;
        [ket, tgl].forEach((x) => { x.disabled = !v; });
        (cak || []).forEach((c) => { c.disabled = !["admin", "pemantau"].includes(v); });
        const sekarang = JSON.stringify([v, ket.value.trim(), tgl.value, (cak || []).filter((c) => c.checked).map((c) => c.value)]);
        const awal = JSON.stringify([k ? k.level : "", k ? k.peran_khusus || "" : "", k ? k.berlaku_sampai || "" : "", k && k.cakupan ? CAKUPAN.map((c) => c[0]).filter((c) => k.cakupan.includes(c)) : []]);
        btn.hidden = sekarang === awal;
        tr.classList.toggle("berubah", !btn.hidden);
      };
      [lvl, ket, tgl, ...(cak || [])].forEach((x) => { x.addEventListener("input", ubah); x.addEventListener("change", ubah); });
      ubah();
      btn.onclick = async () => {
        const v = lvl.value || null;
        if (v === "cabut" && !(await dialog({ title: `Cabut akses ${ap.nama}?`, danger: true, ok: "Cabut akses",
          body: `${o.nama} tidak bisa membuka ${ap.nama} walaupun jenisnya biasanya boleh.` }))) return;
        btn.disabled = true;
        try {
          const cakupan = (cak || []).filter((c) => c.checked).map((c) => c.value);
          await q(C().rpc("pa_simpan_akses", { p_orang: o.id, p_aplikasi: ap.id, p_level: v,
            p_cakupan: cakupan.length && ["admin", "pemantau"].includes(v) ? cakupan : null,
            p_peran_khusus: v ? ket.value.trim() || null : null, p_berlaku_sampai: v ? tgl.value || null : null }));
          toast(`Akses ${ap.nama} disimpan.`, "ok");
          await muatOrang(true); halamanDetail(o.id);
        } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
      };
      return tr;
    });
    return h("section", { class: "card", style: { "margin-top": "16px" } },
      h("h2", { text: "Akses aplikasi & admin" }),
      h("p", { class: "muted small", style: { "margin": "-6px 0 14px" },
        text: "Bawaan = aplikasi yang otomatis terbuka untuk jenisnya (matriks di menu Aplikasi & Admin). Akses khusus menambah (Pengguna/Pemantau/Admin) atau menutup (Cabut) satu aplikasi untuk orang ini. Pemantau dipakai SIPINTAS dan Dokumen Geodesi." }),
      superBox,
      h("div", { class: "table-wrap" }, h("table", { class: "data akses" },
        h("thead", null, h("tr", null, ["Aplikasi", "Bawaan", "Akses khusus · keterangan", "Berlaku s.d.", "Efektif", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, rows))));
  }

  function kartuPejabatOrang(o) {
    const p = o.pejabat;
    return h("section", { class: "card", style: { "margin-top": "16px" } },
      h("div", { class: "split" }, h("div", null, h("h2", { text: "Pejabat", style: { "margin-bottom": "4px" } }),
        h("p", { class: "muted small", text: p ? `${p.jabatan}${p.berlaku_sampai ? " · berlaku s.d. " + tglIndo(p.berlaku_sampai) : " · tanpa batas"}`
          : "Bukan pejabat. Pejabat membuka Dashboard Eksekutif SIPINTAS, analitik SIRISMA, dan aspirasi Lapor Geodesi." })),
        h("a", { class: "btn btn-outline btn-sm", href: "#/pejabat", text: p ? "Kelola pejabat" : "Tambah sebagai pejabat" })));
  }

  /* ================================================================ 3. RIWAYAT */
  function fmtNilai(v) {
    if (v === null || v === undefined || v === "") return "—";
    if (Array.isArray(v)) return v.length ? v.join(", ") : "—";
    if (typeof v === "boolean") return v ? "ya" : "tidak";
    if (typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v)) return tglIndo(v, true);
    return String(v);
  }
  function itemRiwayat(r, denganSasaran = true) {
    const kolom = (r.kolom || []).slice(0, 6).map((k) => {
      const nama = k.k === "jabatan" && r.tabel === "tendik" ? "jabatan" : (KOLOM[k.k] || k.k);
      if (r.aksi === "UPDATE") return `${nama}: ${fmtNilai(k.lama)} → ${fmtNilai(k.baru)}`;
      return `${nama}: ${fmtNilai(r.aksi === "DELETE" ? k.lama : k.baru)}`;
    });
    return h("li", null, h("time", { datetime: r.waktu, text: waktuIndo(r.waktu) }),
      h("div", null,
        h("div", null, h("b", { text: (TABEL[r.tabel] || r.tabel) + " " + (AKSI[r.aksi] || r.aksi) }),
          r.aplikasi ? ` (${namaApp(r.aplikasi)})` : "",
          denganSasaran && r.sasaran ? [" · ", r.orang_id ? h("a", { href: "#/orang/" + r.orang_id, text: r.sasaran }) : r.sasaran] : null,
          h("span", { class: "muted", text: " · oleh " + (r.aktor || "sistem/migrasi") })),
        kolom.length ? h("div", { class: "kolom", text: kolom.join(" · ") }) : null));
  }
  async function kartuRiwayat(id) {
    let rows = [];
    try { rows = await q(C().rpc("pa_riwayat", { p_orang: id, p_batas: 30 })); } catch (_) { rows = []; }
    return h("section", { class: "card", style: { "margin-top": "16px" } }, h("h2", { text: "Riwayat perubahan" }),
      rows.length ? h("ul", { class: "riwayat" }, rows.map((r) => itemRiwayat(r, false))) : h("p", { class: "muted small", text: "Belum ada riwayat." }));
  }
  async function halamanRiwayat() {
    renderNav("riwayat");
    memuat("Memuat riwayat…");
    const rows = await q(C().rpc("pa_riwayat", { p_orang: null, p_batas: 300 }));
    const filt = sel([["", "Semua jenis perubahan"], ...Object.entries(TABEL)], "", { "aria-label": "Jenis perubahan" });
    const st = { page: 1, size: 50 };
    const wadah = h("div");
    const gambar = () => {
      const xs = rows.filter((r) => !filt.value || r.tabel === filt.value);
      isiEl(wadah, xs.length ? h("div", { class: "card" }, h("ul", { class: "riwayat" }, potong(xs, st).map((r) => itemRiwayat(r)))) : h("div", { class: "empty", text: "Belum ada riwayat." }),
        xs.length > st.size ? pager(xs.length, st, gambar, [50, 100, 300]) : null);
    };
    filt.onchange = () => { st.page = 1; gambar(); };
    gambar();
    tampil(pageHead("Audit", "Riwayat perubahan", "300 perubahan terakhir pada data orang, akses, aplikasi, dan pejabat (siapa mengubah apa, kapan)."),
      h("div", { class: "toolbar" }, filt), wadah);
  }

  /* ================================================================ 4. APLIKASI & ADMIN */
  async function halamanAplikasi() {
    renderNav("aplikasi");
    memuat();
    await Promise.all([muatApps(), muatOrang()]);
    const khusus = {}; // app -> level -> [orang]
    D.orang.forEach((o) => {
      if (o.super) (khusus["*"] = khusus["*"] || []).push(o);
      (o.akses || []).forEach(([a, l, berlaku]) => {
        if (!berlaku) return;
        khusus[a] = khusus[a] || {};
        (khusus[a][l] = khusus[a][l] || []).push(o);
      });
    });
    const tautanOrang = (xs) => xs.map((o, i) => [i ? ", " : "", h("a", { href: "#/orang/" + o.id, text: o.nama + (o.aktif ? "" : " (nonaktif)") })]);
    const rows = D.apps.map((ap) => {
      const cb = JENIS.map((j) => h("input", { type: "checkbox", checked: (ap.akses_dasar || []).includes(j), "aria-label": `${ap.nama}: ${JENIS_LABEL[j]}` }));
      const aktif = h("input", { type: "checkbox", checked: ap.aktif, "aria-label": `${ap.nama} aktif` });
      const btn = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Simpan", hidden: true });
      const kh = khusus[ap.id] || {};
      const tr = h("tr", null, h("td", null, h("span", { class: "nm", text: ap.nama }), h("span", { class: "cell-sub", text: ap.url || "" })),
        cb.map((c) => h("td", null, c)), h("td", null, aktif),
        h("td", { class: "khusus" }, ["admin", "pemantau", "pengguna", "cabut"].filter((l) => (kh[l] || []).length).map((l) =>
          h("span", { class: "khusus-grup" }, h("b", { text: { admin: "Admin", pemantau: "Pemantau", pengguna: "Tambahan", cabut: "Dicabut" }[l] }), tautanOrang(kh[l]))),
          !Object.keys(kh).length ? h("span", { class: "muted", text: "—" }) : null),
        h("td", { class: "aksi" }, btn));
      const awal = JSON.stringify([cb.map((c) => c.checked), aktif.checked]);
      const ubah = () => { btn.hidden = JSON.stringify([cb.map((c) => c.checked), aktif.checked]) === awal; tr.classList.toggle("berubah", !btn.hidden); };
      [...cb, aktif].forEach((c) => c.addEventListener("change", ubah));
      btn.onclick = async () => {
        const dasar = JENIS.filter((j, i) => cb[i].checked);
        const ok = await dialog({ title: `Simpan akses bawaan ${ap.nama}?`, ok: "Simpan",
          body: dasar.length ? `${ap.nama} akan otomatis terbuka untuk semua ${dasar.map((j) => JENIS_LABEL[j].toLowerCase()).join(", ")} yang aktif.` : `${ap.nama} hanya terbuka untuk orang yang diberi akses khusus.`,
          catatan: !aktif.checked ? `${ap.nama} dinonaktifkan: kartunya hilang dari portal untuk semua orang kecuali superadmin.` : null });
        if (!ok) return;
        btn.disabled = true;
        try {
          await q(C().rpc("pa_simpan_aplikasi", { p_id: ap.id, p_akses_dasar: dasar, p_aktif: aktif.checked }));
          toast(`Akses bawaan ${ap.nama} disimpan.`, "ok");
          halamanAplikasi();
        } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
      };
      return tr;
    });
    const sup = khusus["*"] || [];
    tampil(pageHead("Hak akses", "Aplikasi & Admin", "Centang = aplikasi otomatis terbuka untuk semua orang berjenis itu (pengganti tab Aplikasi). Admin, pemantau, dan akses tambahan per orang diatur di halaman orangnya."),
      h("div", { class: "notice info" }, h("div", null, h("b", { text: "Superadmin: " }), sup.length ? tautanOrang(sup) : "—",
        h("span", { text: " — akses penuh semua aplikasi. Matriks ini juga dipakai menu “Pratinjau sebagai” di portal." }))),
      h("div", { class: "table-wrap" }, h("table", { class: "data matriks" },
        h("thead", null, h("tr", null, h("th", { text: "Aplikasi" }), JENIS.map((j) => h("th", { text: JENIS_LABEL[j] })), h("th", { text: "Aktif" }),
          h("th", { text: "Akses khusus per orang" }), h("th"))),
        h("tbody", null, rows))));
  }

  /* ================================================================ 5. PEJABAT */
  async function halamanPejabat() {
    renderNav("pejabat");
    memuat();
    const [rows] = await Promise.all([q(C().rpc("pa_daftar_pejabat")), muatOrang()]);
    const aktif = rows.filter((r) => r.aktif), lain = rows.filter((r) => !r.aktif);
    const tabel = (xs) => h("div", { class: "table-wrap" }, h("table", { class: "data" },
      h("thead", null, h("tr", null, ["Pejabat", "Jabatan", "Berlaku sampai", "Status", ""].map((t) => h("th", { text: t })))),
      h("tbody", null, xs.map((r) => h("tr", { class: r.aktif ? null : "redup" },
        h("td", null, r.orang_id ? h("a", { class: "nm", href: "#/orang/" + r.orang_id, text: r.nama || r.email }) : h("span", { class: "nm", text: r.nama || "—" }),
          h("span", { class: "cell-sub", text: r.email })),
        h("td", { text: r.jabatan || "—" }),
        h("td", { text: r.berlaku_sampai ? tglIndo(r.berlaku_sampai) : "tanpa batas" }),
        h("td", null, h("span", { class: "badge " + (r.aktif ? "ok" : r.terdaftar ? "dim" : "warn"), text: r.aktif ? "Aktif" : r.terdaftar ? "Berakhir" : "Belum terdaftar" })),
        h("td", { class: "aksi" },
          h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah", on: { click: () => formPejabat(r) } }), " ",
          h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Hapus", on: { click: async () => {
            if (!(await dialog({ title: `Hapus ${r.nama || r.email} dari pejabat?`, danger: true, ok: "Hapus",
              body: "Untuk pergantian jabatan, lebih baik isi “berlaku sampai” agar riwayatnya tetap terlihat." }))) return;
            try { await q(C().rpc("pa_hapus_pejabat", { p_email: r.email })); toast("Pejabat dihapus.", "ok"); await muatOrang(true); halamanPejabat(); }
            catch (e) { toast(pesanError(e), "bad"); }
          } } })))))));
    tampil(pageHead("Akses pimpinan", "Pejabat", "Dashboard Eksekutif SIPINTAS, analitik departemen SIRISMA, dan aspirasi Lapor Geodesi. Superadmin selalu punya akses.",
      h("button", { class: "btn btn-primary", type: "button", on: { click: () => formPejabat(null) } }, svg(IKON.tambah, 16), "Tambah pejabat")),
      h("div", { class: "notice info", text: "Pergantian pejabat (mis. Ketua Departemen): isi “berlaku sampai” pada pejabat lama, lalu tambah pejabat baru dengan jabatan yang sama. Akses berpindah otomatis pada tanggal itu." }),
      aktif.length ? tabel(aktif) : h("div", { class: "empty", text: "Belum ada pejabat aktif." }),
      lain.length ? [h("div", { class: "section-head" }, h("h2", { text: "Berakhir / belum terdaftar" })), tabel(lain)] : null);
  }
  function formPejabat(r) {
    const dl = h("datalist", { id: "dlDosen" }, D.orang.filter((o) => o.aktif && o.email && (o.dosen || o.tendik)).map((o) => h("option", { value: o.email, text: o.nama })));
    const dlJ = h("datalist", { id: "dlJabatan" }, JABATAN.map((j) => h("option", { value: j })));
    const fE = inp(r ? r.email : "", { type: "email", list: "dlDosen", autocomplete: "off", placeholder: "email dosen" });
    const fJ = inp(r ? r.jabatan : "", { list: "dlJabatan", autocomplete: "off" });
    const fB = inp(r ? r.berlaku_sampai || "" : "", { type: "date" });
    const simpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan" });
    const { tutup } = bukaBesar(r ? "Ubah pejabat" : "Tambah pejabat", "Pejabat", h("div", { class: "form-grid" }, dl, dlJ,
      field("Email", fE, "Harus email yang terdaftar di MyDTGD."), field("Jabatan", fJ), field("Berlaku sampai", fB, "Kosong = tanpa batas.")),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), simpan]);
    simpan.onclick = async () => {
      simpan.disabled = true;
      try {
        await q(C().rpc("pa_simpan_pejabat", { p_email: fE.value.trim(), p_jabatan: fJ.value.trim(), p_berlaku_sampai: fB.value || null, p_email_lama: r ? r.email : null }));
        tutup(); toast("Pejabat disimpan.", "ok"); await muatOrang(true); halamanPejabat();
      } catch (e) { simpan.disabled = false; toast(pesanError(e), "bad"); }
    };
    fE.focus();
  }

  /* ================================================================ 6. MAHASISWA: IMPOR CSV & KELULUSAN */
  /** Pembaca CSV sederhana (koma, titik koma, atau tab; tanda kutip ganda; BOM). */
  function bacaCsv(teks) {
    teks = String(teks || "").replace(/^﻿/, "");
    const baris1 = teks.split(/\r?\n/, 1)[0] || "";
    const pemisah = ["\t", ";", ","].map((p) => [p, baris1.split(p).length]).sort((a, b) => b[1] - a[1])[0][0];
    const out = []; let row = [], cell = "", kutip = false;
    for (let i = 0; i < teks.length; i++) {
      const c = teks[i];
      if (kutip) {
        if (c === '"' && teks[i + 1] === '"') { cell += '"'; i++; }
        else if (c === '"') kutip = false;
        else cell += c;
      } else if (c === '"') kutip = true;
      else if (c === pemisah) { row.push(cell); cell = ""; }
      else if (c === "\n" || c === "\r") {
        if (c === "\r" && teks[i + 1] === "\n") i++;
        row.push(cell); cell = "";
        if (row.some((x) => x.trim() !== "")) out.push(row);
        row = [];
      } else cell += c;
    }
    row.push(cell);
    if (row.some((x) => x.trim() !== "")) out.push(row);
    return out;
  }
  const ALIAS = { email: ["email", "e-mail", "email ugm", "surel"], nim: ["nim", "no induk", "nomor induk mahasiswa"], nama: ["nama", "nama lengkap", "nama mahasiswa"],
    angkatan: ["angkatan", "tahun masuk"], jenjang: ["jenjang", "strata"], status: ["status"], prodi: ["prodi", "program studi"] };
  function barisMahasiswa(teks) {
    const t = bacaCsv(teks);
    if (t.length < 2) throw new Error("Berkas kosong atau hanya berisi judul kolom.");
    const kepala = t[0].map((x) => x.trim().toLowerCase());
    const idx = Object.fromEntries(Object.entries(ALIAS).map(([k, al]) => [k, kepala.findIndex((x) => al.includes(x))]));
    const kurang = ["email", "nim", "nama"].filter((k) => idx[k] < 0);
    if (kurang.length) throw new Error(`Kolom wajib tidak ditemukan: ${kurang.join(", ")}. Judul kolom yang terbaca: ${kepala.join(", ")}.`);
    return t.slice(1).map((r) => Object.fromEntries(Object.entries(idx).filter(([, i]) => i >= 0).map(([k, i]) => [k, (r[i] || "").trim()])));
  }

  async function halamanMahasiswa() {
    renderNav("mahasiswa");
    memuat();
    await muatOrang();
    tampil(pageHead("Mahasiswa", "Impor & Kelulusan",
      "Tambah atau perbarui banyak mahasiswa sekaligus dari CSV, dan nonaktifkan login mahasiswa yang lulus. Data di SIPORTO, SIPINTAS, Lapor Geodesi, dll. tidak pernah dihapus."),
      kartuImpor(), kartuKelulusan());
  }

  function tabelHasil(baris, kolom) {
    const st = { page: 1, size: 50 }, flt = { v: "semua" };
    const wadah = h("div");
    const gambar = () => {
      const xs = baris.filter((b) => flt.v === "semua" || b.hasil === flt.v);
      isiEl(wadah, h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, kolom.map((k) => h("th", { text: k[0] })))),
        h("tbody", null, potong(xs, st).map((b) => h("tr", null, kolom.map((k) => h("td", null, k[1](b)))))))),
        xs.length > st.size ? pager(xs.length, st, gambar, [50, 100, 500]) : null);
    };
    const jumlah = baris.reduce((m, b) => { m[b.hasil] = (m[b.hasil] || 0) + 1; return m; }, {});
    const label = { baru: "Baru", ubah: "Diperbarui", sama: "Tidak berubah", tolak: "Ditolak", tidak_ditemukan: "Tidak ditemukan" };
    const tab = h("div", { class: "hasil-ringkas" }, [["semua", "Semua", baris.length], ...Object.keys(label).filter((k) => jumlah[k]).map((k) => [k, label[k], jumlah[k]])]
      .map(([k, t, n]) => h("button", { type: "button", class: "chip" + (flt.v === k ? " active" : ""), text: `${t} (${angka(n)})`,
        on: { click: (e) => { flt.v = k; st.page = 1; tab.querySelectorAll(".chip").forEach((c) => c.classList.remove("active")); e.currentTarget.classList.add("active"); gambar(); } } })));
    gambar();
    return h("div", null, tab, wadah);
  }
  const hasilBadge = (b) => h("span", { class: "badge hasil-badge " + b.hasil, text: { baru: "Baru", ubah: "Diperbarui", sama: "Sama", tolak: "Ditolak", tidak_ditemukan: "Tidak ditemukan" }[b.hasil] || b.hasil });

  function kartuImpor() {
    let baris = null;
    const hasil = h("div");
    const area = h("textarea", { class: "input", rows: 5, placeholder: "…atau tempel isi CSV / salinan dari Excel di sini (baris pertama = judul kolom).", "aria-label": "Tempel CSV" });
    const berkas = h("input", { type: "file", accept: ".csv,.txt,text/csv", hidden: true });
    const namaBerkas = h("span", { class: "muted small", text: "" });
    const zona = h("div", { class: "dropzone" },
      h("p", null, h("b", { text: "Seret berkas CSV ke sini" }), " atau ",
        h("button", { class: "linkbtn", type: "button", text: "pilih berkas", on: { click: () => berkas.click() } })), namaBerkas);
    const muatTeks = (t, nama) => { area.value = t; namaBerkas.textContent = nama ? `Berkas: ${nama}` : ""; isiEl(hasil, ); };
    berkas.onchange = async () => { const f = berkas.files[0]; if (f) muatTeks(await f.text(), f.name); };
    zona.addEventListener("dragover", (e) => { e.preventDefault(); zona.classList.add("over"); });
    zona.addEventListener("dragleave", () => zona.classList.remove("over"));
    zona.addEventListener("drop", async (e) => { e.preventDefault(); zona.classList.remove("over"); const f = e.dataTransfer.files[0]; if (f) muatTeks(await f.text(), f.name); });
    const btnCek = h("button", { class: "btn btn-primary", type: "button" }, "Pratinjau");
    btnCek.onclick = async () => {
      try { baris = barisMahasiswa(area.value); } catch (e) { return toast(e.message, "bad"); }
      if (baris.length > 3000) return toast("Maksimal 3.000 baris per impor.", "bad");
      btnCek.disabled = true; isiEl(hasil, h("p", { class: "muted", text: "Memeriksa…" }));
      try { tampilHasil(await q(C().rpc("pa_impor_mahasiswa", { p_baris: baris, p_simpan: false }))); }
      catch (e) { isiEl(hasil, h("div", { class: "notice bad", text: pesanError(e) })); }
      finally { btnCek.disabled = false; }
    };
    function tampilHasil(r) {
      const g = r.ringkasan, n = g.baru + g.ubah;
      const simpan = h("button", { class: "btn btn-primary", type: "button", disabled: !n },
        svg(IKON.simpan, 16), n ? `Simpan ${angka(g.baru)} baru & ${angka(g.ubah)} perubahan` : "Tidak ada yang perlu disimpan");
      simpan.onclick = async () => {
        if (!(await dialog({ title: "Simpan impor mahasiswa?", ok: "Simpan",
          body: `${angka(g.baru)} mahasiswa baru ditambahkan dan ${angka(g.ubah)} diperbarui. Baris yang ditolak (${angka(g.tolak)}) dilewati.` }))) return;
        simpan.disabled = true;
        try {
          const akhir = await q(C().rpc("pa_impor_mahasiswa", { p_baris: baris, p_simpan: true }));
          toast(`Tersimpan: ${angka(akhir.ringkasan.baru)} baru, ${angka(akhir.ringkasan.ubah)} diperbarui.`, "ok");
          await muatOrang(true);
          tampilHasil(akhir);
          hasil.prepend(h("div", { class: "notice ok", text: "Impor tersimpan. Mahasiswa baru langsung bisa masuk MyDTGD dengan email UGM-nya." }));
        } catch (e) { simpan.disabled = false; toast(pesanError(e), "bad"); }
      };
      isiEl(hasil, 
        g.tolak ? h("div", { class: "notice warn", text: `${angka(g.tolak)} baris ditolak dan tidak akan disimpan. Perbaiki di berkas lalu pratinjau ulang, atau simpan sisanya dulu.` }) : null,
        tabelHasil(r.baris, [["Baris", (b) => String(b.no)], ["Hasil", hasilBadge],
          ["Mahasiswa", (b) => [h("span", { class: "nm", text: b.nama || "—" }), h("span", { class: "cell-sub", text: [b.email, b.nim].filter(Boolean).join(" · ") })]],
          ["Angkatan", (b) => `${b.jenjang || ""} ${b.angkatan || ""}`.trim() || "—"],
          ["Keterangan", (b) => b.alasan ? h("span", { class: "login-off", text: b.alasan })
            : [(b.perubahan || []).length ? h("ul", { class: "perubahan" }, b.perubahan.map((p) => h("li", { text: p }))) : null,
              (b.catatan || []).map((c) => h("span", { class: "cell-sub", text: "⚠ " + c }))]]]),
        h("div", { class: "actions end", style: { "margin-top": "14px" } }, simpan));
    }
    return h("section", { class: "card" },
      h("h2", { text: "Tambah / perbarui mahasiswa dari CSV" }),
      h("div", { class: "step" }, h("b", { text: "1" }), h("span", null, "Siapkan CSV dengan kolom ", h("code", { text: "email, nim, nama, angkatan, jenjang" }),
        " (", h("code", { text: "status" }), " opsional, bawaan Aktif). Pemisah koma, titik koma, atau salinan langsung dari Excel. ",
        h("button", { class: "linkbtn", type: "button", text: "Unduh templat", on: { click: () => unduhCsv("templat_mahasiswa_mydtgd.csv",
          ["email,nim,nama,angkatan,jenjang,status", "nama.mahasiswa@mail.ugm.ac.id,26/123456/TK/12345,Nama Mahasiswa,2026,S1,Aktif"]) } }))),
      h("div", { class: "step" }, h("b", { text: "2" }), h("span", { text: "Unggah atau tempel, lalu Pratinjau. Belum ada yang tersimpan sampai Anda menekan Simpan." })),
      zona, berkas, h("div", { style: { "margin-top": "10px" } }, area),
      h("div", { class: "actions", style: { "margin-top": "10px" } }, btnCek),
      h("p", { class: "muted small", style: { "margin-top": "8px" },
        text: "Mahasiswa yang sudah ada (email/NIM sama) diperbarui nama, angkatan, jenjang, dan status bila kolomnya diisi. Login mahasiswa berstatus Aktif yang sebelumnya nonaktif diaktifkan kembali. NIM milik orang lain ditolak." }),
      hasil);
  }

  function kartuKelulusan() {
    const status = sel([["Lulus", "Lulus — login dinonaktifkan"], ["Keluar", "Keluar / DO — login dinonaktifkan"], ["Cuti", "Cuti — aplikasi mahasiswa ditutup sementara"],
      ["Aktif", "Aktif kembali — login diaktifkan"]], "Lulus", { "aria-label": "Status baru" });
    const area = h("textarea", { class: "input", rows: 6, placeholder: "Satu NIM, NIU, atau email per baris (boleh dipisah koma). Bisa juga tempel satu kolom dari Excel.", "aria-label": "Daftar mahasiswa" });
    const mhs = D.orang.filter((o) => o.mahasiswa);
    const angkatanList = [...new Set(mhs.map((o) => o.mahasiswa.angkatan).filter(Boolean))].sort((a, b) => a - b);
    const pilihAngk = sel([["", "Isi dari angkatan…"], ...angkatanList.map((a) => [String(a), `Angkatan ${a} (${mhs.filter((o) => o.mahasiswa.angkatan === a && o.mahasiswa.status === "Aktif").length} aktif)`])], "",
      { "aria-label": "Isi dari angkatan" });
    pilihAngk.onchange = () => {
      if (!pilihAngk.value) return;
      const xs = mhs.filter((o) => String(o.mahasiswa.angkatan) === pilihAngk.value && o.mahasiswa.status === "Aktif").map((o) => o.mahasiswa.nim);
      area.value = xs.join("\n"); pilihAngk.value = ""; isiEl(hasil, );
      toast(`${xs.length} NIM dimasukkan. Hapus baris mahasiswa yang belum lulus sebelum pratinjau.`);
    };
    const yatim = mhs.filter((o) => !o.aktif && o.email && o.mahasiswa.status === "Aktif");
    const btnYatim = yatim.length ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: `Isi: ${angka(yatim.length)} mahasiswa “Aktif” yang login-nya nonaktif`,
      title: "Mis. yang dinonaktifkan saat pindah dari spreadsheet karena tidak ada lagi di tab Mahasiswa",
      on: { click: () => { area.value = yatim.map((o) => o.mahasiswa.nim).join("\n"); isiEl(hasil, ); } } }) : null;
    const hasil = h("div");
    const btnCek = h("button", { class: "btn btn-primary", type: "button", text: "Pratinjau" });
    const kunci = () => [...new Set(area.value.split(/[\n,;\t]+/).map((x) => x.trim()).filter(Boolean))];
    btnCek.onclick = async () => {
      const ks = kunci();
      if (!ks.length) return toast("Isi daftar NIM/NIU/email dulu.", "bad");
      btnCek.disabled = true; isiEl(hasil, h("p", { class: "muted", text: "Memeriksa…" }));
      try { tampilHasil(await q(C().rpc("pa_status_mahasiswa", { p_kunci: ks, p_status: status.value, p_simpan: false }))); }
      catch (e) { isiEl(hasil, h("div", { class: "notice bad", text: pesanError(e) })); }
      finally { btnCek.disabled = false; }
    };
    function tampilHasil(r) {
      const pilih = new Map(r.baris.filter((b) => b.hasil === "ubah").map((b) => [b.nim, true])); // nim -> dipilih?
      const loginTeks = (b) => b.login === "nonaktif" ? h("span", { class: "login-off", text: "Nonaktif" })
        : b.login === "tetap aktif" ? h("span", { class: "small", text: `Tetap aktif (${b.alasan_tetap})` })
          : h("span", { class: "small", text: b.login === "aktif" ? "Aktif" : b.login_lama ? "Aktif" : "Nonaktif" });
      const kolom = [
        ["", (b) => {
          if (b.hasil !== "ubah") return "";
          const c = h("input", { type: "checkbox", checked: pilih.get(b.nim), "aria-label": "Pilih " + (b.nama || b.kunci) });
          c.onchange = () => { pilih.set(b.nim, c.checked); hitung(); };
          return c;
        }],
        ["Hasil", hasilBadge],
        ["Mahasiswa", (b) => b.hasil === "tidak_ditemukan" ? h("span", { class: "login-off", text: b.kunci }) : [h("span", { class: "nm", text: b.nama }), h("span", { class: "cell-sub", text: [b.nim, b.email].filter(Boolean).join(" · ") })]],
        ["Angkatan", (b) => b.angkatan ? String(b.angkatan) : "—"],
        ["Status", (b) => b.status_lama ? `${b.status_lama} → ${r.status}` : "—"],
        ["Login sesudahnya", (b) => b.hasil === "tidak_ditemukan" ? "—" : loginTeks(b)]];
      const simpan = h("button", { class: "btn btn-primary", type: "button" });
      function hitung() {
        const n = [...pilih.values()].filter(Boolean).length;
        simpan.disabled = !n;
        simpan.replaceChildren(svg(IKON.simpan, 16), n ? `Simpan untuk ${angka(n)} mahasiswa terpilih` : "Tidak ada yang dipilih");
      }
      simpan.onclick = async () => {
        const ks = [...pilih.entries()].filter(([, v]) => v).map(([nim]) => nim);
        if (!(await dialog({ title: `Ubah status ${angka(ks.length)} mahasiswa menjadi ${r.status}?`, ok: "Simpan", danger: ["Lulus", "Keluar"].includes(r.status),
          body: ["Lulus", "Keluar"].includes(r.status) ? "Login mereka dinonaktifkan (kecuali yang juga dosen/tendik/THL/tamu atau punya akses khusus). Data mereka di semua aplikasi tetap tersimpan, dan bisa diaktifkan kembali kapan saja."
            : r.status === "Aktif" ? "Login mereka diaktifkan dan aplikasi mahasiswa terbuka kembali." : "Aplikasi mahasiswa ditutup sementara; login tidak diubah." }))) return;
        simpan.disabled = true;
        try {
          const akhir = await q(C().rpc("pa_status_mahasiswa", { p_kunci: ks, p_status: r.status, p_simpan: true }));
          toast(`${angka(akhir.ringkasan.ubah)} mahasiswa diubah menjadi ${r.status}.`, "ok");
          await muatOrang(true);
          await halamanMahasiswa();
          const k = $("#kartuKelulusan");
          if (k) k.append(h("div", { class: "notice ok", style: { "margin-top": "14px" }, text: `Tersimpan: ${angka(akhir.ringkasan.ubah)} mahasiswa kini berstatus ${r.status}.` }));
        } catch (e) { simpan.disabled = false; toast(pesanError(e), "bad"); }
      };
      const tabel = tabelHasil(r.baris.map((b) => ({ ...b, hasil: b.hasil })), kolom);
      hitung();
      isiEl(hasil, 
        r.ringkasan.tidak_ditemukan ? h("div", { class: "notice warn", text: `${angka(r.ringkasan.tidak_ditemukan)} NIM/NIU/email tidak ditemukan.` }) : null,
        tabel, h("div", { class: "actions end", style: { "margin-top": "14px" } }, simpan));
    }
    return h("section", { class: "card", id: "kartuKelulusan" },
      h("h2", { text: "Ubah status mahasiswa (kelulusan)" }),
      h("p", { class: "muted small", style: { "margin": "-6px 0 12px" },
        text: "Untuk mahasiswa yang lulus/keluar: login MyDTGD dinonaktifkan, tetapi data mereka (portofolio SIPORTO, nilai SIPINTAS, catatan Lapor Geodesi, dll.) tetap tersimpan." }),
      h("div", { class: "form-grid" }, field("Status baru", status), h("div", { class: "field" }, h("label", { text: "Isi cepat" }), h("div", { class: "angkatan-pilih" }, pilihAngk, btnYatim))),
      h("div", { style: { "margin-top": "12px" } }, area),
      h("div", { class: "actions", style: { "margin-top": "10px" } }, btnCek),
      hasil);
  }

  /* ================================================================ RUTE & BOOT */
  let ruteTerakhir = location.hash;
  async function route() {
    if (D.kotor && location.hash !== ruteTerakhir) {
      const pergi = await dialog({ title: "Tinggalkan tanpa menyimpan?", body: "Perubahan data orang ini belum disimpan.", ok: "Tinggalkan", danger: true });
      if (!pergi) { history.replaceState(null, "", ruteTerakhir); return; }
      D.kotor = false;
    }
    ruteTerakhir = location.hash;
    const seg = location.hash.replace(/^#\/?/, "").split("?")[0].split("/").filter(Boolean);
    document.title = "Pengguna & Akses — MyDTGD · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    window.scrollTo(0, 0);
    try {
      if (!seg.length) return await halamanOrang();
      if (seg[0] === "orang" && seg[1]) return await halamanDetail(seg[1]);
      if (seg[0] === "mahasiswa") return await halamanMahasiswa();
      if (seg[0] === "aplikasi") return await halamanAplikasi();
      if (seg[0] === "pejabat") return await halamanPejabat();
      if (seg[0] === "riwayat") return await halamanRiwayat();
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
    try { me = await q(C().rpc("portal_saya")); }
    catch (e) { return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } })); }
    if (!me || me.status !== "ok" || !me.superadmin) {
      return halamanError("Khusus superadmin", `Halaman Pengguna & Akses hanya untuk superadmin MyDTGD. Akun ${session.user.email} tidak memiliki akses ini.`,
        h("a", { class: "btn btn-primary", href: "../#layanan", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    memuat("Memuat data pengguna…");
    try { await Promise.all([muatApps(), muatOrang()]); }
    catch (e) { return halamanError("Tidak dapat memuat data", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } })); }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./pengguna/")); });
    window.addEventListener("hashchange", () => route());
    window.addEventListener("beforeunload", (e) => { if (D.kotor) { e.preventDefault(); e.returnValue = ""; } });
    route();
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
