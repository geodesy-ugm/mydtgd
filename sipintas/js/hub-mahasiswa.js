/* ==========================================================================
   SIPINTAS — Hub Mahasiswa (hub.html) · JEMBATAN untuk mahasiswa (pola-jembatan-mydtgd.md)
   --------------------------------------------------------------------------
   Satu halaman, beberapa tab: Kerja Praktik (sipintas-kp-hub.js, aplikasi core kpdaftar), PRGG (hub-prgg.js,
   aplikasi core prggdaftar), Skripsi (hub-skripsi.js, aplikasi core skripsilog: log bimbingan). Tiap tab hanya tampil bila akun punya akses aplikasinya
   (server: sipintas.hub_mhs_saya), sehingga tiap tab bisa diresmikan terpisah. Kode ini hanya kerangka: profil,
   menu pengguna, tab, dan rute #/kp · #/prgg · #/skripsi. Isi tab dirender modul masing-masing (window.HubModul.*).
   Status: DRAF — superadmin & mahasiswa uji coba.
   ========================================================================== */
(function () {
  "use strict";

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
        else if (k === "style" && typeof v === "object") Object.assign(el.style, v);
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
  function toast(msg, type = "") {
    const t = h("div", { class: "toast " + type, role: "status", text: msg });
    $("#toastZone").append(t);
    setTimeout(() => t.remove(), type === "bad" ? 7000 : 4000);
  }
  function pesanError(e) {
    const m = (e && (e.message || e.details || e.hint)) || String(e);
    if (/JWT|session/i.test(m)) return "Sesi Anda berakhir. Silakan masuk kembali dari portal.";
    return m;
  }
  const BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
  const tgl = (d) => { if (!d) return "—"; const x = new Date(String(d).slice(0, 10) + "T00:00:00"); return `${x.getDate()} ${BULAN[x.getMonth()]} ${x.getFullYear()}`; };
  const tglJam = (iso) => iso ? new Date(iso).toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—";
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((x) => x[0].toUpperCase()).join("");
  const httpOk = (v) => !v || /^https?:\/\/\S+$/i.test(String(v).trim());
  function kepala(eyebrow, judul, sub, kanan) {
    return h("div", { class: "page-head" },
      h("div", null, h("p", { class: "eyebrow", text: eyebrow }), h("h1", { text: judul }), sub ? h("p", { class: "muted", style: { marginTop: "6px" }, text: sub }) : null),
      kanan || null);
  }
  /** Konfirmasi / input sederhana di <dialog>. false bila batal; true atau teks isian bila lanjut. */
  function dialog({ title, body, ok = "Lanjutkan", danger = false, input = null }) {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const field = input ? h("textarea", { class: "input", rows: 3, placeholder: input.placeholder || "", "aria-label": input.label }) : null;
      const btnOk = h("button", { class: "btn " + (danger ? "btn-danger" : "btn-primary"), type: "button", text: ok });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: title }), body ? h("p", { text: body }) : null,
          input ? h("label", { class: "label", text: input.label }) : null, field),
        h("div", { class: "dlg-foot" }, btnNo, btnOk));
      const close = (v) => { dlg.close(); resolve(v); };
      btnNo.onclick = () => close(false);
      btnOk.onclick = () => {
        if (field) { const v = field.value.trim(); if (input.required && !v) { field.focus(); return; } close(v); } else close(true);
      };
      dlg.oncancel = () => resolve(false);
      dlg.showModal();
      (field || btnOk).focus();
    });
  }

  let DB, profil = null, wadah = null;
  const S = () => DB.schema("sipintas");
  async function q(p) { const { data, error } = await p; if (error) throw error; return data; }
  const rpc = (fn, args) => q(S().rpc(fn, args || {}));

  function tampilApp(...nodes) {
    $("#app").replaceChildren(...nodes.flat(Infinity).filter((n) => n !== null && n !== undefined && n !== false));
    document.body.classList.remove("is-loading");
  }
  function halamanErrorApp(judul, isi, aksi) {
    tampilApp(h("div", { class: "empty" }, h("h2", { text: judul }), h("p", { class: "muted", style: { margin: "8px 0 16px" }, text: isi }), aksi || null));
  }

  /* ------------------------------------------------------------------ tab */
  const TAB = [
    { id: "kp", nama: "Kerja Praktik", ada: () => profil.kp },
    { id: "prgg", nama: "PRGG", ada: () => profil.prgg },
    { id: "skripsi", nama: "Skripsi", ada: () => profil.skripsi },
  ];
  const tabTersedia = () => TAB.filter((t) => t.ada());

  /** API bersama untuk modul tab (PRGG memakainya; KP memakai salinan bantuannya sendiri). */
  const api = {
    h, $, toast, pesanError, tgl, tglJam, inisial, httpOk, kepala, dialog, q, rpc,
    get DB() { return DB; }, get profil() { return profil; },
    tampil(...nodes) {
      if (!wadah) return;
      wadah.replaceChildren(...nodes.flat(Infinity).filter((n) => n !== null && n !== undefined && n !== false));
      document.body.classList.remove("is-loading");
    },
    halamanError(judul, isi, aksi) {
      api.tampil(h("div", { class: "empty" }, h("h2", { text: judul }), h("p", { class: "muted", style: { margin: "8px 0 16px" }, text: isi }), aksi || null));
    },
    memuat() { api.tampil(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }))); },
  };

  async function route() {
    const parts = location.hash.replace(/^#\/?/, "").split("/").filter(Boolean);
    const ada = tabTersedia();
    let id = parts[0];
    if (!ada.find((t) => t.id === id)) {
      id = (ada.find((t) => !t.segera) || ada[0]).id;
      history.replaceState(null, "", "#/" + id);
    }
    const tab = TAB.find((t) => t.id === id);
    $("#mainNav").replaceChildren(...ada.map((t) => h("a", { href: "#/" + t.id, class: t.id === id ? "active" : "", "aria-current": t.id === id ? "page" : null },
      t.nama, t.segera ? h("span", { class: "tag", text: "segera" }) : null)));
    wadah = h("div", { class: "hub-isi", id: "hubIsi" });
    tampilApp(wadah);
    api.memuat();
    document.title = `${tab.nama} — Hub Mahasiswa · SIPINTAS`;
    const modul = (window.HubModul || {})[id];
    try {
      if (tab.segera || !modul) return segera(tab);
      await modul.tampilkan({ DB, wadah, api, profil, sub: parts.slice(1) });
    } catch (e) {
      api.halamanError("Tidak dapat memuat", pesanError(e),
        h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
  }

  function segera(tab) {
    api.tampil(kepala("SIPINTAS · Skripsi", "Log bimbingan skripsi",
      "Segera hadir: catat dan pantau bimbingan skripsi bersama dosen pembimbing di sini."),
    h("div", { class: "card" }, h("h2", { text: "Sedang disiapkan" }),
      h("p", { class: "muted", text: `Tab ${tab.nama} akan berisi log bimbingan (tanggal, topik, hasil, tautan dokumen) yang diperiksa dosen pembimbing — ` +
        "sama seperti logbook KP dan log bimbingan PRGG. Penilaian ujian skripsi tetap di SIPINTAS." })));
  }

  /* ------------------------------------------------------------------ boot */
  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD) return halamanErrorApp("Gagal memuat", "Modul login MyDTGD tidak termuat. Muat ulang halaman.");
    const session = await MyDTGD.wajibMasuk();
    DB = MyDTGD.db;
    try { profil = await rpc("hub_mhs_saya"); }
    catch (e) { return halamanErrorApp("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } })); }
    if (!profil) {
      return halamanErrorApp("Akun belum terdaftar", `Email ${session.user.email} belum terdaftar atau tidak aktif di MyDTGD. Hubungi admin departemen.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sipintas/hub.html")); });
    if (!profil.kp && !profil.prgg && !profil.skripsi) {
      return halamanErrorApp("Belum dibuka untuk akun Anda",
        `Hub Mahasiswa (pendaftaran KP & PRGG, log bimbingan skripsi lewat MyDTGD) masih dalam uji coba dan belum dibuka untuk ${session.user.email}. ` +
        "Untuk saat ini pendaftaran KP dan PRGG tetap lewat Google Form Kaprodi.",
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    window.addEventListener("hashchange", route);
    route();
  }

  function renderUser(user) {
    const meta = user.user_metadata || {};
    const nama = profil.nama || meta.full_name || user.email;
    $("#userName").textContent = String(nama).split(" ")[0];
    $("#userFull").textContent = nama;
    $("#userEmail").textContent = profil.email || user.email;
    const av = $("#userAvatar");
    const url = meta.avatar_url || meta.picture;
    if (url && /^https:\/\//.test(url)) av.style.backgroundImage = `url("${url.replace(/"/g, "")}")`; else av.textContent = inisial(nama);
    const chips = [];
    if (profil.kp_admin || profil.prgg_admin) chips.push(["Verifikator (superadmin)", "gold"]);
    if (profil.mahasiswa) chips.push(["Mahasiswa · " + profil.nim, "dim"]);
    $("#userRoles").replaceChildren(...chips.map(([t, c]) => h("span", { class: "badge " + c, text: t })));
    $("#lnkSipintas").hidden = !profil.sipintas;
    const trig = $("#userTrigger"), dd = $("#userDropdown");
    trig.onclick = (e) => { e.stopPropagation(); dd.hidden = !dd.hidden; trig.setAttribute("aria-expanded", String(!dd.hidden)); };
    document.addEventListener("click", (e) => { if (!dd.hidden && !dd.contains(e.target)) { dd.hidden = true; trig.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").onclick = async () => {
      try { sessionStorage.removeItem("mydtgd.portal.session"); } catch (_) { /* abaikan */ }
      await MyDTGD.keluar();
      location.replace(MyDTGD.PORTAL);
    };
  }

  window.HubMhs = api;
  document.addEventListener("DOMContentLoaded", boot);
})();
