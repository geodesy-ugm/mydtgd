/* ==========================================================================
   AKURASI v2 — Prediksi, Simulasi & Manajemen Indikator Kurikulum
   Departemen Teknik Geodesi FT UGM · MyDTGD v2.0
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk).
   * Data dari Supabase schema `akurasi` (RLS): semua dosen membaca & menyimpan simulasi.
   * Admin AKURASI / superadmin: Manajemen Komponen (grup relasi, prioritas), tautan data bukti,
     status akreditasi — HANYA lewat RPC (diperiksa server, bukan hanya disembunyikan di tampilan).
   * Mesin hitung di js/hitung.js (rumus kolom Q/R spreadsheet dijalankan apa adanya).
   * Draf simulasi disimpan di sessionStorage per pengguna (aman dari muat ulang halaman).
   * DOM dibangun dengan textContent (tanpa innerHTML untuk data).
   ========================================================================== */
(function () {
  "use strict";
  const HX = window.AkurasiHitung;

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
  const svg = (path, size = 18) => {
    const s = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    s.setAttribute("viewBox", "0 0 24 24"); s.setAttribute("width", size); s.setAttribute("height", size);
    s.setAttribute("fill", "none"); s.setAttribute("stroke", "currentColor"); s.setAttribute("stroke-width", "2");
    s.setAttribute("stroke-linecap", "round"); s.setAttribute("stroke-linejoin", "round"); s.setAttribute("aria-hidden", "true");
    path.split("|").forEach((d) => { const p = document.createElementNS("http://www.w3.org/2000/svg", "path"); p.setAttribute("d", d); s.append(p); });
    return s;
  };
  const IKON = {
    cari: "M21 21l-4.3-4.3|M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14z",
    pena: "M12 20h9|M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z",
    buka: "M14 3h7v7|M10 14L21 3|M21 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5",
    tambah: "M12 5v14|M5 12h14",
    simpan: "M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z|M17 21v-8H7v8|M7 3v5h8",
    unduh: "M12 3v12|M7 10l5 5 5-5|M5 21h14",
    riwayat: "M3 12a9 9 0 1 0 3-6.7L3 8|M3 3v5h5|M12 7v5l3 3",
    ulang: "M3 12a9 9 0 0 1 15-6.7L21 8|M21 3v5h-5|M21 12a9 9 0 0 1-15 6.7L3 16|M3 21v-5h5",
    piala: "M8 21h8|M12 17v4|M7 4h10v5a5 5 0 0 1-10 0z|M17 5h3v2a3 3 0 0 1-3 3|M7 5H4v2a3 3 0 0 0 3 3",
    tautan: "M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7|M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7",
    urut: "M3 6h13|M3 12h9|M3 18h5|M17 8V20|M14 17l3 3 3-3",
    hapus: "M3 6h18|M8 6V4h8v2|M19 6l-1 14H6L5 6",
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

  /** Dialog konfirmasi / isian satu baris. `isian` = {label, value, placeholder} → mengembalikan teks; batal → false. */
  function dialog({ title, body, ok = "Lanjutkan", danger = false, isian = null, catatan = null }) {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const field = isian ? h("input", { class: "input", type: "text", autocomplete: "off", maxlength: "150", value: isian.value || "", placeholder: isian.placeholder || "", "aria-label": isian.label }) : null;
      const btnOk = h("button", { class: "btn " + (danger ? "btn-danger" : "btn-primary"), type: "button", text: ok });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      const cekIsi = () => { if (field) btnOk.disabled = field.value.trim().length < 2; };
      if (field) field.addEventListener("input", cekIsi);
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: title }), body ? h("p", { text: body }) : null,
          catatan ? h("div", { class: "notice warn", text: catatan }) : null,
          field ? h("label", { class: "label", text: isian.label }) : null, field),
        h("div", { class: "dlg-foot" }, btnNo, btnOk));
      cekIsi();
      const close = (v) => { dlg.close(); resolve(v); };
      btnNo.onclick = () => close(false);
      btnOk.onclick = () => close(field ? field.value.trim() : true);
      if (field) field.addEventListener("keydown", (e) => { if (e.key === "Enter" && !btnOk.disabled) btnOk.click(); });
      dlg.oncancel = () => resolve(false);
      dlg.showModal();
      (field || btnOk).focus();
    });
  }

  /** Dialog lebar (formulir). Mengembalikan objek {dlg, tutup}. */
  function bukaBesar(judul, subjudul, isi, kaki) {
    const dlg = $("#dialogBesar");
    const x = h("button", { class: "dlg-x", type: "button", "aria-label": "Tutup", text: "×" });
    dlg.replaceChildren(
      h("div", { class: "dlg-body" },
        h("div", { class: "dlg-head" }, h("div", null, subjudul ? h("div", { class: "eyebrow", text: subjudul }) : null, h("h2", { text: judul })), x),
        isi),
      kaki ? h("div", { class: "dlg-foot" }, kaki) : null);
    const tutup = () => { if (dlg.open) dlg.close(); };
    x.onclick = tutup;
    dlg.oncancel = null;
    if (!dlg.open) dlg.showModal();
    dlg.querySelector(".dlg-body").scrollTop = 0;
    return { dlg, tutup };
  }

  const BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
  function tglIndo(d) {
    if (!d) return "—";
    const m = String(d).match(/^(\d{4})-(\d{2})-(\d{2})/);
    return m ? `${Number(m[3])} ${BULAN[Number(m[2]) - 1]} ${m[1]}` : String(d);
  }
  function waktuIndo(ts) {
    const d = new Date(ts);
    if (Number.isNaN(d.getTime())) return "—";
    return d.toLocaleString("id-ID", { day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });
  }
  const hariIni = () => { const d = new Date(); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 10); };
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();
  const f2 = (x) => Number(x || 0).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const urlAman = (u) => (typeof u === "string" && /^https:\/\/[^\s<>"]+$/.test(u.trim()) ? u.trim() : null);
  const linkValid = (u) => !u || /^https?:\/\/[^\s<>"]+$/.test(u);
  const RE_ID = /^[A-Za-z0-9_-]{25,200}$/;
  function driveId(v) {
    const s = String(v || "").trim();
    let m = s.match(/^https:\/\/(?:drive|docs)\.google\.com\/(?:[a-z]+\/)*d\/([A-Za-z0-9_-]{25,200})/);
    if (m) return m[1];
    m = s.match(/^https:\/\/(?:drive|docs)\.google\.com\/.*[?&]id=([A-Za-z0-9_-]{25,200})/);
    if (m) return m[1];
    return RE_ID.test(s) ? s : null;
  }
  const G = {
    thumb: (id, w = 800) => `https://drive.google.com/thumbnail?id=${encodeURIComponent(id)}&sz=w${w}`,
    lihat: (id) => `https://drive.google.com/file/d/${encodeURIComponent(id)}/view`,
  };
  const csvEsc = (v) => `"${String(v === null || v === undefined ? "" : v).replace(/"/g, '""')}"`;
  function unduhCsv(nama, baris) {
    const blob = new Blob(["﻿" + baris.join("\r\n")], { type: "text/csv;charset=utf-8" });
    const a = h("a", { href: URL.createObjectURL(blob), download: nama });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  }

  /* ---------------------------------------------------------------- state */
  let DB = null, me = null, mode = null;   // mode: null | "dosen" (pratinjau admin)
  const A = () => DB.schema("akurasi");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const JEN = ["S1", "S2", "S3"];
  const NAMA_JEN = { S1: "Sarjana", S2: "Magister", S3: "Doktor" };
  const M = { lamtek: { S1: [], S2: [], S3: [] }, grup: {}, iabee: [], relasi: [], versi: null, status: [], tautan: {}, byId: {} };
  const adm = () => !!(me && me.admin) && !mode;

  async function muatMaster() {
    const [lam, iab, rel, sta, tau, versi] = await Promise.all([
      q(A().from("lamtek").select("*").order("jenjang").order("urutan")),
      q(A().from("iabee").select("*").order("no_item")),
      q(A().from("relasi").select("id,urutan,topik,iabee,lamtek_s1,lamtek_s2,lamtek_s3,tipe_dukungan,keterangan,updated_at").order("urutan")),
      q(A().from("status_akreditasi").select("*").order("urutan")),
      q(A().from("tautan_bukti").select("komponen_id,url,updated_at")),
      q(A().rpc("versi_relasi")),
    ]);
    M.byId = {};
    JEN.forEach((j) => { M.lamtek[j] = []; });
    lam.forEach((r) => {
      r.var_kuantitatif = r.var_kuantitatif || [];
      r.bobot = r.bobot === null ? null : Number(r.bobot);
      if (M.lamtek[r.jenjang]) M.lamtek[r.jenjang].push(r);
      r.instrumen = "LAMTEK";
      M.byId[r.id] = r;
    });
    JEN.forEach((j) => { M.grup[j] = HX.kelompokkan(M.lamtek[j]); });
    M.iabee = iab; iab.forEach((r) => { r.instrumen = "IABEE"; M.byId[r.id] = r; });
    M.relasi = rel; M.versi = versi; M.status = sta;
    M.tautan = Object.fromEntries(tau.map((t) => [t.komponen_id, t.url]));
  }

  /* ---------------------------------------------------- draf simulasi (sessionStorage) */
  const kunciDraf = (k) => `akurasi.draf.${me.email}.${k}`;
  function simpanDraf(k, v) { try { sessionStorage.setItem(kunciDraf(k), JSON.stringify(v)); } catch (_) { /* abaikan */ } }
  function bacaDraf(k) { try { return JSON.parse(sessionStorage.getItem(kunciDraf(k)) || "null"); } catch (_) { return null; } }
  function hapusDraf(k) { try { sessionStorage.removeItem(kunciDraf(k)); } catch (_) { /* abaikan */ } }

  const SIM = { lamtek: {}, iabee: null };
  function stateLamtekBaru(j, detail) {
    const st = {};
    M.lamtek[j].forEach((r) => {
      const d = detail && detail[r.id];
      st[r.id] = {
        nilai: d && Number.isFinite(Number(d.nilai)) ? Math.min(4, Math.max(0, Number(d.nilai))) : 0,
        link: d && typeof d.link === "string" ? d.link : "",
        vars: d && d.vars && typeof d.vars === "object" ? { ...d.vars } : {},
      };
    });
    return st;
  }
  function simLamtek(j) {
    if (!SIM.lamtek[j]) {
      const d = bacaDraf("lamtek." + j);
      SIM.lamtek[j] = d && d.state
        ? { ...d, state: stateLamtekBaru(j, d.state) }
        : { state: stateLamtekBaru(j), ndtps: 0, nm: 0, sumber: null, diubah: false };
    }
    return SIM.lamtek[j];
  }
  const simpanDrafLamtek = (j) => simpanDraf("lamtek." + j, SIM.lamtek[j]);
  function stateIabeeBaru(detail) {
    const st = {};
    M.iabee.forEach((r) => {
      const d = detail && detail[r.id];
      st[r.id] = { nilai: d && ["A", "C", "W", "D"].includes(d.nilai) ? d.nilai : "", deskripsi: (d && d.deskripsi) || "", link: (d && d.link) || "" };
    });
    return st;
  }
  function simIabee() {
    if (!SIM.iabee) {
      const d = bacaDraf("iabee");
      SIM.iabee = d && d.state ? { ...d, state: stateIabeeBaru(d.state) } : { state: stateIabeeBaru(), sumber: null, diubah: false };
    }
    return SIM.iabee;
  }
  const simpanDrafIabee = () => simpanDraf("iabee", SIM.iabee);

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
  function sel(id, opsi, nilai, label, onChange, cls = "") {
    return h("div", { class: "field " + cls }, h("label", { for: id, text: label }),
      h("select", { id, class: "input", on: { change: (e) => onChange(e.target.value) } },
        opsi.map(([v, t]) => h("option", { value: v, selected: v === nilai, text: t }))));
  }
  function refsEl(teks, kiri = false) {
    const r = HX.pecahReferensi(teks);
    if (!r.length) return h("span", { class: "muted small", text: "—" });
    return h("div", { class: "refs" + (kiri ? " kiri" : "") }, r.map((x) => (x.url
      ? h("a", { class: "ref", href: x.url, target: "_blank", rel: "noopener noreferrer", title: "Buka " + x.label }, svg(IKON.buka, 11), x.label)
      : h("span", { class: "ref", text: x.label }))));
  }
  function predEl(p) {
    return h("div", { class: "pred" }, h("span", { class: "pred-badge " + p.kode, text: p.label }),
      p.catatan ? h("small", { class: /Gagal|Deficiency/.test(p.catatan) ? "bad" : "", text: p.catatan }) : null);
  }

  function renderNav(aktif) {
    const items = [
      ["#/", "Beranda", "beranda"],
      ["#/lamtek", "LAMTEK", "lamtek", "assets/logo_lamtek.png", "Simulator LAMTEK"],
      ["#/iabee", "IABEE", "iabee", "assets/logo_iabee.png", "Simulator IABEE"],
      ["#/komponen", "Komponen", "komponen", null, "Manajemen Komponen"],
      ["#/riwayat", "Riwayat", "riwayat", null, "Riwayat simulasi"],
    ];
    const nav = items.map(([u, t, k, img, title]) => h("a", { href: u, title: title || null, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null },
      img ? h("img", { src: img, alt: "", width: "18", height: "18" }) : null, t,
      k === "komponen" && adm() ? h("span", { class: "pill", text: "Admin" }) : null));
    nav.push(h("a", { href: "#/ami", title: "Simulator AMI", class: aktif === "ami" ? "active" : null }, "AMI", h("span", { class: "tag", text: "segera" })));
    $("#mainNav").replaceChildren(...nav);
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
    else if (me.admin) chips.push(["Admin AKURASI", "gold"]);
    const J = { dosen: "Dosen", mahasiswa: "Mahasiswa", tendik: "Tendik", thl: "THL", tamu: "Tamu" };
    (me.jenis || []).forEach((j) => chips.push([J[j] || j, "dim"]));
    $("#userRoles").replaceChildren(...chips.map(([t, c]) => h("span", { class: "badge " + c, text: t })));
    const trig = $("#userTrigger"), dd = $("#userDropdown");
    trig.onclick = (e) => { e.stopPropagation(); dd.hidden = !dd.hidden; trig.setAttribute("aria-expanded", String(!dd.hidden)); };
    document.addEventListener("click", (e) => { if (!dd.hidden && !dd.contains(e.target)) { dd.hidden = true; trig.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").onclick = async () => {
      if (!(await konfirmasiTinggal())) return;
      try { sessionStorage.removeItem("mydtgd.portal.session"); sessionStorage.removeItem("user"); } catch (_) { /* abaikan */ }
      await MyDTGD.keluar();
      location.replace(MyDTGD.PORTAL);
    };
  }

  /* ================================================================ BERANDA */
  function sertifikatDialog(s) {
    const judul = `${s.lembaga === "IABEE" ? "IABEE" : "LAMTEK"} ${s.prodi} — ${s.status}`;
    const id = s.sertifikat_drive_id;
    bukaBesar(judul, "Sertifikat akreditasi",
      id ? h("img", { class: "sertifikat-besar", src: G.thumb(id, 1600), alt: "Sertifikat " + judul }) : h("div", { class: "empty", text: "Berkas sertifikat belum ditautkan." }),
      [id ? h("a", { class: "btn btn-primary", href: G.lihat(id), target: "_blank", rel: "noopener noreferrer" }, svg(IKON.buka, 16), "Lihat asli & unduh") : null,
        h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => $("#dialogBesar").close() } })]);
  }

  function kartuStatus(s) {
    const intl = s.lembaga === "IABEE";
    const accent = intl ? "var(--iabee)" : s.prodi === "S1" ? "var(--lamtek)" : s.prodi === "S2" ? "var(--teal-600)" : "var(--navy-700)";
    const judul = `${intl ? "IABEE" : "LAMTEK"} ${s.prodi}`;
    const akhir = new Date(s.tanggal_berakhir + "T00:00:00");
    const hari = Math.ceil((akhir - new Date()) / 86400000);
    const ts = HX.hitungTS(s.tanggal_berakhir);
    const thumb = h("button", { class: "akre-thumb", type: "button", title: "Lihat sertifikat", on: { click: () => sertifikatDialog(s) } });
    if (s.sertifikat_drive_id) {
      const img = h("img", { src: G.thumb(s.sertifikat_drive_id), alt: "Sertifikat " + judul, loading: "lazy" });
      img.onerror = () => thumb.replaceChildren(h("span", { class: "ph", text: "Pratinjau tidak tersedia — klik untuk membuka" }));
      thumb.append(img);
    } else thumb.append(h("span", { class: "ph", text: "Sertifikat belum ditautkan" }));
    return h("div", { class: "card akre-card", style: { "--accent": accent } },
      h("h3", null, judul, adm() ? h("button", { class: "btn btn-ghost btn-sm", type: "button", title: "Ubah status " + judul, on: { click: () => formStatus(s) } }, svg(IKON.pena, 14), "Ubah") : null),
      thumb,
      h("div", { class: "akre-status", text: s.status }),
      h("div", { class: "akre-meta", text: `Berlaku s.d. ${tglIndo(s.tanggal_berakhir)}` }),
      h("div", { class: "countdown" + (hari < 365 ? " dekat" : "") }, hari > 0 ? `${hari.toLocaleString("id-ID")} hari lagi` : "KEDALUWARSA",
        h("small", { text: hari > 0 ? (hari < 365 ? "Kurang dari 1 tahun — siapkan reakreditasi" : "Sisa masa berlaku") : "Masa berlaku telah habis" })),
      ts ? h("details", { class: "ts" }, h("summary", { text: "Info TS (tahun akademik)" }),
        h("ul", null, h("li", { text: "TS: " + ts.ts }), h("li", { text: "TS-1: " + ts.ts1 }), h("li", { class: "ts2", text: "TS-2: " + ts.ts2 }))) : null);
  }

  /* ------------------------------------------------ grafik interaktif (tooltip + sorotan, pola Lapor Geodesi/SIRISMA) */
  // Arahkan kursor ke irisan/legenda → irisan menebal, irisan lain diredupkan, angka tengah berganti, tooltip kecil.
  // Sentuh (ponsel): ketuk untuk menampilkan, ketuk di luar / gulir untuk menutup.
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

  /** Donut proporsi kualitatif/kuantitatif per jenjang (dihitung per nomor indikator unik), interaktif. */
  function donut(judul, jen) {
    const perNo = new Map();   // no → { tipe, bobot, unggul } (tipe & bobot dari baris pertama nomor itu)
    M.lamtek[jen].forEach((r) => {
      if (!perNo.has(r.no)) perNo.set(r.no, { tipe: r.tipe, bobot: 0, unggul: false });
      const x = perNo.get(r.no);
      if (r.bobot !== null && !x.bobot) x.bobot = Number(r.bobot) || 0;
      if (r.syarat_unggul) x.unggul = true;
    });
    const total = M.lamtek[jen].reduce((m, r) => Math.max(m, r.no), 0);
    const bobotTotal = [...perNo.values()].reduce((a, x) => a + x.bobot, 0);
    const segs = [["Kualitatif", "#1b5fd1"], ["Kuantitatif", "#0f8a7e"]].map(([l, c]) => {
      const xs = [...perNo.values()].filter((x) => x.tipe === l);
      return { l, c, v: xs.length, bobot: xs.reduce((a, x) => a + x.bobot, 0), unggul: xs.filter((x) => x.unggul).length };
    });
    const totSeg = segs.reduce((a, sg) => a + sg.v, 0);
    const tot = totSeg || 1;
    const R = 15.9155, C = 2 * Math.PI * R;
    const NS = "http://www.w3.org/2000/svg";
    const box = document.createElementNS(NS, "svg");
    box.setAttribute("viewBox", "0 0 42 42"); box.setAttribute("role", "img");
    box.setAttribute("aria-label", `${judul}: ${segs.map((sg) => `${sg.v} ${sg.l.toLowerCase()}`).join(", ")}`);
    const ring = (warna, frac, offset, cls) => {
      const c = document.createElementNS(NS, "circle");
      c.setAttribute("cx", "21"); c.setAttribute("cy", "21"); c.setAttribute("r", String(R)); c.setAttribute("fill", "none");
      c.setAttribute("stroke", warna); c.setAttribute("stroke-width", "6");
      c.setAttribute("stroke-dasharray", `${frac * C} ${C - frac * C}`); c.setAttribute("stroke-dashoffset", String(-offset * C));
      if (cls) c.setAttribute("class", cls);
      return c;
    };
    box.append(ring("#e5e9f0", 1, 0));
    const pB = h("b", { text: String(total) }), pS = h("span", { text: "indikator" });
    const legend = h("div", { class: "legend" });
    const lepas = () => {
      box.classList.remove("fokus");
      box.querySelectorAll(".seg.on").forEach((c) => c.classList.remove("on"));
      legend.querySelectorAll(".on").forEach((c) => c.classList.remove("on"));
      pB.textContent = String(total); pS.textContent = "indikator";
    };
    let off = 0;
    segs.forEach((sg) => {
      const f = sg.v / tot;
      const lg = h("span", { class: "lg" + (sg.v ? "" : " nol"), tabindex: sg.v ? "0" : null },
        h("i", { style: { background: sg.c } }), `${sg.l} ${sg.v} (${Math.round(f * 100)}%)`);
      legend.append(lg);
      if (!sg.v) return;
      const c = ring(sg.c, f, off, "seg");
      const sorot = () => { box.classList.add("fokus"); c.classList.add("on"); lg.classList.add("on"); pB.textContent = String(sg.v); pS.textContent = `${sg.l.toLowerCase()} · ${persen(sg.v, totSeg)}`; };
      const tip = () => isiTip(`${sg.l} · LAMTEK ${jen}`, [
        { l: "Jumlah indikator", v: String(sg.v), c: sg.c },
        { l: "Porsi indikator", v: persen(sg.v, totSeg) },
        { l: "Syarat unggul", v: `${sg.unggul} indikator` },
        { l: "Total bobot", v: f2(sg.bobot), tebal: true },
        { l: "Porsi skor maks.", v: persen(sg.bobot, bobotTotal) },
      ], `dari ${totSeg} indikator LAMTEK ${NAMA_JEN[jen]}`);
      pasangTip(c, tip, sorot, lepas);
      pasangTip(lg, tip, sorot, lepas);
      lg.addEventListener("focus", sorot); lg.addEventListener("blur", lepas);
      box.append(c);
      off += f;
    });
    return h("div", { class: "donut-box" }, h("h3", { text: judul }),
      h("div", { class: "donut" }, box, h("div", { class: "pusat" }, h("div", null, pB, pS))), legend);
  }

  const PF = { ins: "Semua", cari: "", hal: 1, per: 10 };
  function komponenPrioritas() {
    const out = [];
    M.iabee.filter((x) => x.bobot_perhatian === "Tinggi").forEach((x) => out.push({ id: x.id, instrumen: "IABEE", judul: `[${x.id}] ${x.sub_kriteria}`, desk: x.kriteria_evaluasi, ref: x.referensi }));
    JEN.forEach((j) => M.lamtek[j].filter((x) => x.prioritas).forEach((x) => out.push({ id: x.id, instrumen: "LAMTEK " + j, judul: `[${x.id}] ${x.kriteria}`, desk: x.indikator, ref: x.referensi })));
    return out;
  }
  function pager(total, hal, per, onHal, onPer) {
    const n = Math.max(1, Math.ceil(total / per));
    const tombol = (t, p, aktif, mati) => h("button", { type: "button", class: aktif ? "active" : null, disabled: mati, text: t, "aria-label": "Halaman " + p, on: { click: () => onHal(p) } });
    const hal2 = [];
    for (let i = 1; i <= n; i++) {
      if (i === 1 || i === n || Math.abs(i - hal) <= 2) hal2.push(tombol(String(i), i, i === hal, false));
      else if (hal2[hal2.length - 1] && hal2[hal2.length - 1].className !== "gap") hal2.push(h("span", { class: "gap", text: "…" }));
    }
    return h("div", { class: "pager" },
      h("span", { text: total ? `${(hal - 1) * per + 1}–${Math.min(total, hal * per)} dari ${total}` : "0 data" }),
      h("div", { class: "pages" }, tombol("‹", Math.max(1, hal - 1), false, hal <= 1), hal2, tombol("›", Math.min(n, hal + 1), false, hal >= n),
        onPer ? h("select", { "aria-label": "Baris per halaman", on: { change: (e) => onPer(Number(e.target.value)) } },
          [10, 25, 50, 100].map((v) => h("option", { value: String(v), selected: v === per, text: v + " / hal" }))) : null));
  }
  function tabelPrioritas(wadah) {
    const semua = komponenPrioritas();
    const cari = PF.cari.toLowerCase();
    const rows = semua.filter((x) => (PF.ins === "Semua" || x.instrumen === PF.ins) && (!cari || `${x.judul} ${x.desk}`.toLowerCase().includes(cari)));
    const n = Math.max(1, Math.ceil(rows.length / PF.per));
    if (PF.hal > n) PF.hal = n;
    const isi = rows.slice((PF.hal - 1) * PF.per, PF.hal * PF.per);
    const tbody = h("tbody", null, isi.length ? isi.map((x) => {
      const url = urlAman(M.tautan[x.id] || "");
      return h("tr", null,
        h("td", { class: "nowrap" }, h("span", { class: "badge " + (x.instrumen === "IABEE" ? "ok" : ""), text: x.instrumen })),
        h("td", null, h("div", { class: "judul-sel", style: { "font-weight": "700", color: "var(--ink-900)" }, text: x.judul }), h("div", { class: "muted small pre", text: x.desk })),
        h("td", null, refsEl(x.ref)),
        h("td", { class: "nowrap" }, h("div", { class: "actions" },
          url ? h("a", { class: "btn btn-sm btn-primary", href: url, target: "_blank", rel: "noopener noreferrer" }, svg(IKON.buka, 14), "Buka data")
            : h("span", { class: "badge dim", text: "Belum tersedia" }),
          adm() ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formTautan(x) } }, svg(IKON.tautan, 14), url ? "Ubah" : "Atur tautan") : null)));
    }) : h("tr", null, h("td", { colspan: "4", class: "muted", style: { "text-align": "center", padding: "26px" }, text: semua.length ? "Tidak ada komponen yang cocok dengan filter." : "Belum ada komponen bertanda prioritas. Atur di Manajemen Komponen." })));
    wadah.replaceChildren(
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, h("th", { text: "Instrumen" }), h("th", { text: "Kriteria / indikator evaluasi" }), h("th", { text: "Referensi tabel" }), h("th", { text: "Data bukti" }))), tbody)),
      pager(rows.length, PF.hal, PF.per, (p) => { PF.hal = p; tabelPrioritas(wadah); }, (v) => { PF.per = v; PF.hal = 1; tabelPrioritas(wadah); }));
  }

  function beranda() {
    renderNav("beranda");
    const sapaan = (me.nama || "").split(" ")[0] || "Bapak/Ibu";
    const hero = h("section", { class: "hero", style: { "--hero-foto": "url('../assets/geodesi.jpg')" } },
      h("div", { class: "eyebrow", text: "AKURASI · MyDTGD" }),
      h("h1", { text: `Selamat datang, ${sapaan}` }),
      h("p", { text: "Sistem Informasi Prediksi, Simulasi, dan Manajemen Indikator Kurikulum Departemen Teknik Geodesi FT UGM — simulasikan skor LAM Teknik dan evaluasi IABEE sebelum asesmen." }),
      h("div", { class: "actions" },
        h("a", { class: "btn btn-gold", href: "#/lamtek" }, "Mulai simulasi LAMTEK"),
        h("a", { class: "btn btn-outline", href: "#/iabee" }, "Simulasi IABEE"),
        h("a", { class: "btn btn-outline", href: "#/riwayat" }, svg(IKON.riwayat, 16), "Riwayat")));
    const status = M.status.length
      ? h("div", { class: "akre-grid" }, M.status.map(kartuStatus))
      : h("div", { class: "empty", text: "Belum ada data status akreditasi." });
    const wadahTabel = h("div");
    const filterIns = sel("pfIns", [["Semua", "Semua instrumen"], ["IABEE", "IABEE"], ["LAMTEK S1", "LAMTEK S1"], ["LAMTEK S2", "LAMTEK S2"], ["LAMTEK S3", "LAMTEK S3"]],
      PF.ins, "Instrumen", (v) => { PF.ins = v; PF.hal = 1; tabelPrioritas(wadahTabel); });
    const cari = h("div", { class: "field grow" }, h("label", { for: "pfCari", text: "Cari" }),
      h("input", { id: "pfCari", class: "input", type: "search", placeholder: "Cari kriteria / indikator…", value: PF.cari,
        on: { input: (e) => { PF.cari = e.target.value; PF.hal = 1; tabelPrioritas(wadahTabel); } } }));
    tampil(hero,
      h("div", { class: "section-head", style: { "margin-top": "6px" } }, h("h2", { text: "Status akreditasi" }),
        adm() ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formStatus(null) } }, svg(IKON.tambah, 14), "Tambah status") : null),
      status,
      h("div", { class: "section-head", style: { "--accent": "var(--teal-600)" } }, h("h2", { text: "Proporsi indikator LAMTEK" }),
        h("span", { class: "muted small", text: "Dihitung per nomor indikator (kriteria) unik" })),
      h("div", { class: "card" }, h("div", { class: "donut-row" }, donut("LAMTEK Sarjana (S1)", "S1"), donut("LAMTEK Magister (S2)", "S2"), donut("LAMTEK Doktor (S3)", "S3"))),
      h("div", { class: "section-head", style: { "--accent": "var(--red-600)" } }, h("h2", { text: "Komponen butuh pengawalan ekstra" }),
        h("span", { class: "badge bad", text: "Prioritas & bobot perhatian tinggi" })),
      h("div", { class: "toolbar" }, filterIns, cari),
      wadahTabel);
    tabelPrioritas(wadahTabel);
  }

  function formTautan(x) {
    const inp = h("input", { class: "input", type: "url", placeholder: "https://drive.google.com/…", value: M.tautan[x.id] || "" });
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan tautan");
    const { tutup } = bukaBesar("Tautan data bukti", x.instrumen + " · " + x.id,
      h("div", { class: "grid", style: { gap: "12px" } },
        h("div", { class: "info-box" }, h("span", { class: "label", text: "Komponen" }), x.judul),
        h("div", { class: "field" }, h("label", { text: "Tautan folder / berkas data bukti" }), inp,
          h("span", { class: "hint", text: "Gunakan tautan di Google Drive resmi Departemen. Kosongkan lalu simpan untuk menghapus tautan." }))),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = async () => {
      const v = inp.value.trim();
      if (v && !urlAman(v)) return toast("Tautan harus diawali https:// dan tanpa spasi.", "bad");
      btn.disabled = true;
      try {
        const r = await q(A().rpc("simpan_tautan", { p_komponen: x.id, p_url: v }));
        if (r) M.tautan[x.id] = r; else delete M.tautan[x.id];
        tutup(); toast(r ? "Tautan data bukti disimpan." : "Tautan data bukti dihapus.", "ok");
        beranda();
      } catch (e) { toast(pesanError(e), "bad"); btn.disabled = false; }
    };
    inp.focus();
  }

  function formStatus(s) {
    const f = {
      prodi: h("select", { class: "input" }, JEN.map((j) => h("option", { value: j, selected: s ? s.prodi === j : j === "S1", text: j }))),
      lembaga: h("select", { class: "input" }, ["IABEE", "LAM Teknik"].map((l) => h("option", { value: l, selected: s ? s.lembaga === l : l === "LAM Teknik", text: l === "IABEE" ? "IABEE (internasional)" : "LAM Teknik (nasional)" }))),
      status: h("input", { class: "input", type: "text", maxlength: "60", value: s ? s.status : "", placeholder: "Unggul / Accredited / Baik Sekali" }),
      dari: h("input", { class: "input", type: "date", value: s ? s.tanggal_diperoleh || "" : "" }),
      sampai: h("input", { class: "input", type: "date", value: s ? s.tanggal_berakhir : "" }),
      ser: h("input", { class: "input", type: "url", value: s && s.sertifikat_drive_id ? G.lihat(s.sertifikat_drive_id) : "", placeholder: "https://drive.google.com/file/d/…" }),
      urutan: h("input", { class: "input", type: "number", min: "0", max: "99", value: s ? String(s.urutan) : String(M.status.length + 1) }),
    };
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan");
    const btnHapus = s ? h("button", { class: "btn btn-danger", type: "button", style: { "margin-right": "auto" } }, svg(IKON.hapus, 16), "Hapus") : null;
    const fld = (l, el, hint, cls) => h("div", { class: "field " + (cls || "") }, h("label", { text: l }), el, hint ? h("span", { class: "hint", text: hint }) : null);
    const { tutup } = bukaBesar(s ? "Ubah status akreditasi" : "Tambah status akreditasi", "Beranda · admin",
      h("div", { class: "form-grid" }, fld("Program studi", f.prodi), fld("Lembaga", f.lembaga), fld("Status / peringkat", f.status), fld("Urutan tampil", f.urutan),
        fld("Tanggal diperoleh", f.dari), fld("Tanggal berakhir", f.sampai, "Dipakai untuk hitung mundur & info TS"),
        fld("Tautan sertifikat (Google Drive)", f.ser, "Berkas tetap di Drive resmi Departemen; akses “Siapa saja yang memiliki link” agar pratinjau tampil.", "span-all")),
      [btnHapus, h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = async () => {
      if (f.ser.value.trim() && !driveId(f.ser.value)) return toast("Tautan sertifikat harus tautan atau ID berkas Google Drive.", "bad");
      btn.disabled = true;
      try {
        await q(A().rpc("simpan_status", { p_id: s ? s.id : null, p: { prodi: f.prodi.value, lembaga: f.lembaga.value, status: f.status.value.trim(),
          tanggal_diperoleh: f.dari.value, tanggal_berakhir: f.sampai.value, sertifikat: f.ser.value.trim(), urutan: f.urutan.value } }));
        M.status = await q(A().from("status_akreditasi").select("*").order("urutan"));
        tutup(); toast("Status akreditasi disimpan.", "ok"); beranda();
      } catch (e) { toast(pesanError(e), "bad"); btn.disabled = false; }
    };
    if (btnHapus) btnHapus.onclick = async () => {
      tutup();
      const ok = await dialog({ title: "Hapus status akreditasi?", body: `${s.lembaga} ${s.prodi} (${s.status}) akan dihapus dari Beranda. Berkas sertifikat di Drive tidak ikut terhapus.`, ok: "Hapus", danger: true });
      if (!ok) return;
      try {
        await q(A().rpc("hapus_status", { p_id: s.id }));
        M.status = M.status.filter((x) => x.id !== s.id);
        toast("Status akreditasi dihapus.", "ok"); beranda();
      } catch (e) { toast(pesanError(e), "bad"); }
    };
  }

  /* ================================================================ SIMULATOR LAMTEK */
  const LF = { unggul: "Semua", prio: "Semua", tipe: "Semua", kelompok: "Semua", cari: "", urutBobot: false, kual: 0 };
  function lolosLamtek(g, ind) {
    if (LF.unggul !== "Semua" && (ind.syarat_unggul ? "Ya" : "Tidak") !== LF.unggul) return false;
    if (LF.prio !== "Semua" && (ind.prioritas ? "Ya" : "Tidak") !== LF.prio) return false;
    if (LF.tipe !== "Semua" && ind.tipe !== LF.tipe) return false;
    if (LF.kelompok !== "Semua" && g.kelompok !== LF.kelompok) return false;
    if (LF.cari) {
      const t = `${g.kelompok} ${g.bagian || ""} ${g.sub_bagian || ""} ${g.kriteria} ${ind.indikator} ${ind.id}`.toLowerCase();
      if (!t.includes(LF.cari.toLowerCase())) return false;
    }
    return true;
  }
  function grupTampilLamtek(j) {
    let gs = M.grup[j].map((g) => ({ g, ind: g.indikator.filter((i) => lolosLamtek(g, i)) })).filter((x) => x.ind.length);
    if (LF.urutBobot) gs = gs.slice().sort((a, b) => b.g.bobot - a.g.bobot);
    return gs;
  }
  function ubahLamtek(j) { const s = SIM.lamtek[j]; s.diubah = true; simpanDrafLamtek(j); }

  /** Variabel global NDTPS/NM dimasukkan ke semua indikator kuantitatif yang memakainya, lalu nilai dihitung ulang. */
  function terapkanGlobal(j) {
    const s = simLamtek(j);
    M.lamtek[j].forEach((ind) => {
      if (ind.tipe !== "Kuantitatif") return;
      const pakai = ind.var_kuantitatif.filter((v) => v === "NDTPS" || v === "NM");
      if (!pakai.length) return;
      const st = s.state[ind.id];
      if (pakai.includes("NDTPS")) st.vars.NDTPS = HX.angka(s.ndtps);
      if (pakai.includes("NM")) st.vars.NM = HX.angka(s.nm);
      st.nilai = HX.nilaiKuantitatif(ind, st.vars).nilai;
    });
  }

  function lamtek(j) {
    if (!JEN.includes(j)) j = "S1";
    renderNav("lamtek");
    document.title = `Simulator LAMTEK ${j} — AKURASI`;
    const s = simLamtek(j);
    const kelompokOpsi = [["Semua", "Semua kelompok"]].concat([...new Set(M.lamtek[j].map((r) => r.kelompok))].map((k) => [k, k]));
    if (!kelompokOpsi.some(([v]) => v === LF.kelompok)) LF.kelompok = "Semua";
    const tbody = h("tbody");
    const bar = h("div", { class: "scorebar" });
    const gambar = () => gambarLamtek(j, tbody, bar);
    const ulangFilter = (k) => (v) => { LF[k] = v; gambar(); };

    const btnUrut = h("button", { class: "btn btn-sm " + (LF.urutBobot ? "btn-primary" : "btn-outline"), type: "button", title: "Urutkan kriteria berdasarkan bobot terbesar" }, svg(IKON.urut, 15), LF.urutBobot ? "Urutan asli" : "Urut bobot");
    btnUrut.onclick = () => { LF.urutBobot = !LF.urutBobot; btnUrut.className = "btn btn-sm " + (LF.urutBobot ? "btn-primary" : "btn-outline"); btnUrut.lastChild.textContent = LF.urutBobot ? "Urutan asli" : "Urut bobot"; gambar(); };
    const cari = h("input", { id: "lfCari", class: "input", type: "search", placeholder: "Kelompok, kriteria, indikator…", value: LF.cari, on: { input: (e) => { LF.cari = e.target.value; gambar(); } } });
    const btnReset = h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Reset filter" });
    btnReset.onclick = () => { Object.assign(LF, { unggul: "Semua", prio: "Semua", tipe: "Semua", kelompok: "Semua", cari: "", urutBobot: false }); lamtek(j); };

    const inNdtps = h("input", { id: "gNDTPS", class: "input", type: "number", min: "0", step: "any", value: String(s.ndtps || 0) });
    const inNm = h("input", { id: "gNM", class: "input", type: "number", min: "0", step: "any", value: String(s.nm || 0) });
    const onGlobal = () => { s.ndtps = HX.angka(inNdtps.value); s.nm = HX.angka(inNm.value); terapkanGlobal(j); ubahLamtek(j); gambar(); };
    inNdtps.addEventListener("input", onGlobal); inNm.addEventListener("input", onGlobal);
    const rng = h("input", { type: "range", min: "0", max: "4", step: "0.5", value: String(LF.kual), "aria-label": "Skor kualitatif massal" });
    const rngVal = h("span", { class: "range-val", text: Number(LF.kual).toFixed(1) });
    rng.oninput = () => { LF.kual = Number(rng.value); rngVal.textContent = LF.kual.toFixed(1); };
    const btnKual = h("button", { class: "btn btn-sm btn-gold", type: "button", text: "Terapkan ke semua kualitatif" });
    btnKual.onclick = async () => {
      const ok = await dialog({ title: "Set semua indikator kualitatif?", body: `Semua indikator kualitatif LAMTEK ${j} akan diberi skor ${LF.kual.toFixed(1)} (menimpa nilai yang sudah diisi).`, ok: "Terapkan" });
      if (!ok) return;
      M.lamtek[j].forEach((ind) => { if (ind.tipe === "Kualitatif") s.state[ind.id].nilai = LF.kual; });
      ubahLamtek(j); gambar(); toast(`Semua indikator kualitatif diset ke ${LF.kual.toFixed(1)}.`, "ok");
    };

    const seg = h("div", { class: "seg", role: "tablist", "aria-label": "Jenjang" }, JEN.map((x) => h("a", { href: "#/lamtek/" + x, role: "tab", class: x === j ? "active" : null, "aria-selected": String(x === j), title: "LAMTEK " + NAMA_JEN[x], text: x })));
    const sumber = s.sumber ? h("div", { class: "notice info sumber-sim" },
      h("span", null, "Dimuat dari simulasi ", h("b", { text: `“${s.sumber.nama}”` }), ` (${s.sumber.kode})`, s.diubah ? " — ada perubahan yang belum disimpan." : ".")) : null;
    const tabel = h("div", { class: "table-wrap sim" }, h("table", { class: "data sim lamtek" },
      h("thead", null, h("tr", null, ["No", "Kelompok & bagian", "Kriteria", "Indikator", "Referensi tabel LKPS", "Nilai indikator", "Bobot", "Skor kriteria", "Aksi"].map((t) => h("th", { text: t })))), tbody));
    tbody.addEventListener("mouseover", (e) => {
      const tr = e.target.closest("tr[data-g]");
      tbody.querySelectorAll("tr.hover").forEach((x) => x.classList.remove("hover"));
      if (tr) tbody.querySelectorAll(`tr[data-g="${CSS.escape(tr.dataset.g)}"]`).forEach((x) => x.classList.add("hover"));
    });
    tbody.addEventListener("mouseleave", () => tbody.querySelectorAll("tr.hover").forEach((x) => x.classList.remove("hover")));

    tampil(
      pageHead("Simulator · LAM Teknik " + NAMA_JEN[j], "Simulator LAMTEK " + j, "Simulasi skor akreditasi berbasis indikator kuantitatif dan kualitatif.",
        seg,
        h("a", { class: "btn btn-outline", href: "#/riwayat?i=LAMTEK&j=" + j }, svg(IKON.riwayat, 16), "Riwayat"),
        h("button", { class: "btn btn-outline", type: "button", on: { click: () => resetLamtek(j) } }, svg(IKON.ulang, 16), "Simulasi baru")),
      sumber,
      h("div", { class: "card filters-card" },
        h("div", { class: "filters" },
          sel("lfUnggul", [["Semua", "Semua"], ["Ya", "Ya (syarat unggul)"], ["Tidak", "Tidak"]], LF.unggul, "Syarat unggul", ulangFilter("unggul")),
          sel("lfPrio", [["Semua", "Semua"], ["Ya", "Prioritas"], ["Tidak", "Bukan prioritas"]], LF.prio, "Prioritas", ulangFilter("prio")),
          sel("lfTipe", [["Semua", "Semua"], ["Kualitatif", "Kualitatif"], ["Kuantitatif", "Kuantitatif"]], LF.tipe, "Tipe indikator", ulangFilter("tipe")),
          sel("lfKel", kelompokOpsi, LF.kelompok, "Kelompok penilaian", ulangFilter("kelompok"), "wide"),
          h("div", { class: "field wide" }, h("label", { for: "lfCari", text: "Cari" }), cari),
          h("div", { class: "field wide" }, h("label", { text: "Urutan & filter" }), h("div", { class: "actions", style: { "flex-wrap": "nowrap" } }, btnUrut, btnReset))),
        h("hr", { class: "filters-sep" }),
        h("div", { class: "global-row" },
          h("div", { class: "field" }, h("label", { for: "gNDTPS", style: { color: "var(--red-600)" }, text: "Jumlah NDTPS (global)" }), inNdtps),
          h("div", { class: "field" }, h("label", { for: "gNM", style: { color: "var(--green-600)" }, text: "Jumlah NM (global)" }), inNm),
          h("div", { class: "field", style: { flex: "1" } }, h("label", { text: "Set skor semua indikator kualitatif" }), h("div", { class: "range-row" }, rng, rngVal, btnKual)))),
      tabel,
      h("div", { class: "keterangan" }, h("span", null, h("span", { class: "mark unggul", style: { "margin-left": "0" } }, svg(IKON.piala, 11), "Unggul"), " = indikator syarat perlu peringkat Unggul"),
        h("span", null, h("span", { class: "mark prio", style: { "margin-left": "0" }, text: "Prioritas" }), " = komponen prioritas (baris berlatar kuning)"),
        h("span", { text: "Total skor & prediksi selalu dihitung dari SEMUA kriteria, tidak terpengaruh filter." })),
      bar);
    gambar();
  }

  function gambarLamtek(j, tbody, bar) {
    const s = simLamtek(j);
    const hasil = HX.hitungLamtek(M.lamtek[j], s.state, M.grup[j]);
    const rows = [];
    grupTampilLamtek(j).forEach(({ g, ind }) => {
      const pk = hasil.perKriteria[g.id_kriteria];
      ind.forEach((i, k) => {
        const st = s.state[i.id];
        const tr = h("tr", { class: i.prioritas ? "prio" : null, dataset: { g: g.id_kriteria } });
        if (k === 0) {
          tr.append(h("td", { rowspan: String(ind.length), class: "grp-no", text: String(g.no) }),
            h("td", { rowspan: String(ind.length) }, h("span", { class: "kel", text: g.kelompok }), [g.bagian, g.sub_bagian].filter(Boolean).map((b) => h("span", { class: "bag", text: b }))),
            h("td", { rowspan: String(ind.length), class: "krit", text: g.kriteria }));
        }
        tr.append(
          h("td", { class: "ind" }, h("span", { class: "ind-teks", text: i.indikator }),
            i.syarat_unggul ? h("span", { class: "mark unggul", title: "Syarat perlu peringkat Unggul" }, svg(IKON.piala, 11), "Unggul") : null,
            h("span", { class: "mark " + (i.tipe === "Kuantitatif" ? "kuant" : "kual"), text: i.tipe === "Kuantitatif" ? "Kuant." : "Kual." })),
          h("td", null, refsEl(i.referensi)),
          h("td", { class: "nilai" + (st.nilai ? "" : " nol"), text: f2(st.nilai) }));
        if (k === 0) {
          tr.append(h("td", { rowspan: String(ind.length), class: "bobot", text: f2(g.bobot) }),
            h("td", { rowspan: String(ind.length), class: "skor", title: `Nilai kriteria ${f2(pk.nilai)} × bobot ${f2(g.bobot)}`, text: f2(pk.skor) }));
        }
        const link = urlAman(st.link || "") || (/^http:\/\//.test(st.link || "") ? st.link : null);
        tr.append(h("td", { class: "aksi" },
          h("button", { class: "btn btn-sm btn-primary", type: "button", title: "Isi / ubah nilai " + i.id, "aria-label": "Isi nilai " + i.id, on: { click: () => inputLamtek(j, i.id, tbody, bar) } }, svg(IKON.pena, 15)), " ",
          h("button", { class: "btn btn-sm " + (link ? "btn-primary" : "btn-outline"), type: "button", title: link ? "Buka link bukti" : "Link bukti belum diisi", "aria-label": "Buka link bukti " + i.id,
            style: link ? { background: "var(--green-600)" } : null,
            on: { click: () => (link ? window.open(link, "_blank", "noopener") : toast("Link bukti belum diisi. Isi melalui tombol pena.", "")) } }, svg(IKON.buka, 15))));
        rows.push(tr);
      });
    });
    tbody.replaceChildren(...(rows.length ? rows : [h("tr", null, h("td", { colspan: "9", class: "muted", style: { "text-align": "center", padding: "28px" }, text: "Tidak ada indikator yang cocok dengan filter." }))]));
    const maks = M.grup[j].reduce((a, g) => a + 4 * g.bobot, 0);
    bar.replaceChildren(
      h("div", { class: "skor-total" }, "Total skor", h("b", { text: f2(hasil.total) }), h("small", { text: `dari maks. ${f2(maks)}` })),
      predEl(hasil.prediksi),
      h("div", { class: "actions" },
        h("button", { class: "btn btn-outline", type: "button", on: { click: () => csvLamtek(j, hasil) } }, svg(IKON.unduh, 16), "Export CSV"),
        h("button", { class: "btn btn-primary", type: "button", on: { click: () => simpanSimulasiLamtek(j, hasil) } }, svg(IKON.simpan, 16), "Simpan simulasi")));
  }

  function inputLamtek(j, id, tbody, bar) {
    const s = simLamtek(j);
    const ind = M.byId[id];
    const st = s.state[id];
    const prev = h("div", { class: "preview-nilai" }, h("span", { text: "Nilai indikator (otomatis)" }), h("b", { text: f2(st.nilai) }));
    let nilaiBaru = st.nilai, galat = null;
    const setPrev = (n, g) => { nilaiBaru = n; galat = g; prev.className = "preview-nilai" + (g ? " galat" : ""); prev.lastChild.textContent = g ? "Galat" : f2(n); prev.firstChild.textContent = g ? "Rumus galat: " + g : "Nilai indikator (otomatis)"; };
    let area;
    const varInputs = {};
    if (ind.tipe === "Kualitatif") {
      const r = h("input", { type: "range", min: "0", max: "4", step: "0.5", value: String(st.nilai), "aria-label": "Skor 0 sampai 4" });
      const v = h("span", { class: "range-val", text: Number(st.nilai).toFixed(1) });
      r.oninput = () => { v.textContent = Number(r.value).toFixed(1); setPrev(Number(r.value), null); };
      area = h("div", { class: "field" }, h("label", { text: "Skor (0 – 4)" }), h("div", { class: "range-row" }, r, v));
    } else {
      const hitung = () => {
        const vars = {};
        ind.var_kuantitatif.forEach((k) => { vars[k] = k === "NDTPS" ? HX.angka(s.ndtps) : k === "NM" ? HX.angka(s.nm) : HX.angka(varInputs[k] && varInputs[k].value); });
        const r = HX.nilaiKuantitatif(ind, vars);
        setPrev(r.nilai, r.galat);
      };
      area = h("div", { class: "var-grid" }, ind.var_kuantitatif.map((k) => {
        if (k === "NDTPS" || k === "NM") {
          return h("div", { class: "field global" }, h("label", { text: `${k} (dari isian global)` }),
            h("input", { class: "input", readonly: true, value: String(k === "NDTPS" ? s.ndtps : s.nm) }));
        }
        const inp = h("input", { class: "input", type: "number", step: "any", inputmode: "decimal", placeholder: "0", value: st.vars[k] !== undefined ? String(st.vars[k]) : "", "aria-label": k });
        inp.addEventListener("input", hitung);
        varInputs[k] = inp;
        return h("div", { class: "field" }, h("label", { text: k }), inp);
      }));
      setTimeout(hitung, 0);
    }
    const link = h("input", { class: "input", type: "url", placeholder: "https://drive.google.com/…", value: st.link || "" });
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan nilai");
    const { tutup } = bukaBesar(`Indikator ${ind.simbol ? ind.simbol + " · " : ""}${ind.id}`, `LAMTEK ${j} · Kriteria ${ind.no}`,
      h("div", { class: "grid", style: { gap: "12px" } },
        h("div", { class: "info-box" }, h("span", { class: "label", text: "Kriteria" }), h("b", { text: ind.kriteria })),
        h("div", { class: "info-box" }, h("span", { class: "label", text: ind.simbol ? `Indikator (${ind.simbol})` : "Indikator" }), h("div", { class: "pre", text: ind.indikator })),
        h("div", { class: "skor4" }, h("b", { text: "Kondisi skor 4" }), ind.deskripsi_skor_4 || "—"),
        h("div", null, h("span", { class: "label", text: "Referensi tabel LKPS" }), h("div", { style: { "margin-top": "6px" } }, refsEl(ind.referensi, true))),
        h("hr", { class: "filters-sep", style: { margin: "4px 0" } }),
        area, prev,
        h("div", { class: "field" }, h("label", { text: "Link bukti pendukung (Google Drive)" }), link)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = () => {
      if (galat) return toast("Rumus indikator galat; nilai tidak dapat dihitung. Hubungi admin AKURASI.", "bad");
      if (!linkValid(link.value.trim())) return toast("Link bukti harus berupa URL (https://…).", "bad");
      st.nilai = nilaiBaru;
      st.link = link.value.trim();
      if (ind.tipe === "Kuantitatif") {
        Object.entries(varInputs).forEach(([k, inp]) => { st.vars[k] = HX.angka(inp.value); });
        if (ind.var_kuantitatif.includes("NDTPS")) st.vars.NDTPS = HX.angka(s.ndtps);
        if (ind.var_kuantitatif.includes("NM")) st.vars.NM = HX.angka(s.nm);
      }
      ubahLamtek(j);
      tutup();
      gambarLamtek(j, tbody, bar);
      toast(`Nilai ${id} disimpan di simulasi (${f2(st.nilai)}).`, "ok");
    };
  }

  async function resetLamtek(j) {
    const s = simLamtek(j);
    const ok = await dialog({ title: `Mulai simulasi LAMTEK ${j} baru?`, body: "Semua nilai, variabel, dan link bukti pada simulasi yang sedang dikerjakan akan dikosongkan. Simulasi yang sudah disimpan di Riwayat tidak terpengaruh.",
      ok: "Kosongkan", danger: s.diubah });
    if (!ok) return;
    SIM.lamtek[j] = { state: stateLamtekBaru(j), ndtps: 0, nm: 0, sumber: null, diubah: false };
    hapusDraf("lamtek." + j);
    lamtek(j);
  }

  function csvLamtek(j, hasil) {
    const s = simLamtek(j);
    const baris = [["No", "Kelompok & Bagian", "Kriteria", "ID Indikator", "Indikator", "Tipe", "Referensi Tabel LKPS", "Nilai Indikator", "Bobot", "Skor Kriteria", "Link Bukti"].map(csvEsc).join(",")];
    grupTampilLamtek(j).forEach(({ g, ind }) => {
      ind.forEach((i, k) => {
        const st = s.state[i.id];
        baris.push([k ? "" : g.no, k ? "" : [g.kelompok, g.bagian, g.sub_bagian].filter(Boolean).join(" - "), k ? "" : g.kriteria, i.id, i.indikator, i.tipe,
          HX.pecahReferensi(i.referensi).map((r) => r.label).join(", "), st.nilai.toFixed(2), k ? "" : g.bobot.toFixed(2),
          k ? "" : hasil.perKriteria[g.id_kriteria].skor.toFixed(2), st.link || ""].map(csvEsc).join(","));
      });
    });
    baris.push("");
    baris.push(["", "", "", "", "", "", "", "", "NDTPS / NM", `${s.ndtps} / ${s.nm}`].map(csvEsc).join(","));
    baris.push(["", "", "", "", "", "", "", "", "TOTAL SKOR SIMULASI", hasil.total.toFixed(2)].map(csvEsc).join(","));
    baris.push(["", "", "", "", "", "", "", "", "PREDIKSI AKREDITASI", hasil.prediksi.label].map(csvEsc).join(","));
    unduhCsv(`Simulasi_LAMTEK_${j}_${hariIni()}.csv`, baris);
  }

  async function simpanSimulasiLamtek(j, hasil) {
    const s = simLamtek(j);
    const nama = await dialog({ title: `Simpan simulasi LAMTEK ${j}`, body: `Total skor ${f2(hasil.total)} · ${hasil.prediksi.label}. Simulasi akan terlihat oleh seluruh pengguna AKURASI di Riwayat.`,
      ok: "Simpan", isian: { label: "Nama simulasi", placeholder: `Mis. Borang awal ${j} ${new Date().getFullYear()}`, value: "" } });
    if (!nama) return;
    const detail = {};
    M.lamtek[j].forEach((r) => { detail[r.id] = s.state[r.id]; });
    try {
      const r = await q(A().rpc("simpan_simulasi", { p: { nama, instrumen: "LAMTEK", jenjang: j, total_skor: Number(hasil.total.toFixed(2)), hasil: hasil.prediksi.label,
        parameter: { NDTPS: HX.angka(s.ndtps), NM: HX.angka(s.nm) }, detail } }));
      s.sumber = { id: r.id, kode: r.kode, nama: r.nama }; s.diubah = false; simpanDrafLamtek(j);
      toast(`Simulasi “${r.nama}” tersimpan (${r.kode}).`, "ok");
      lamtek(j);
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ SIMULATOR IABEE */
  const IF = { prio: "Semua", kriteria: "Semua", cari: "" };
  function grupIabee(items) {
    const km = new Map();
    items.forEach((it) => {
      if (!km.has(it.kriteria)) km.set(it.kriteria, new Map());
      const sm = km.get(it.kriteria);
      if (!sm.has(it.sub_kriteria)) sm.set(it.sub_kriteria, []);
      sm.get(it.sub_kriteria).push(it);
    });
    return [...km.entries()].map(([k, sm]) => ({ kriteria: k, sub: [...sm.entries()].map(([s, it]) => ({ sub: s, items: it })) }));
  }
  function lolosIabee(it) {
    if (IF.prio !== "Semua" && (it.bobot_perhatian || "Belum") !== IF.prio) return false;
    if (IF.kriteria !== "Semua" && it.kriteria !== IF.kriteria) return false;
    if (IF.cari && !`${it.kriteria} ${it.sub_kriteria} ${it.sub_sub_kriteria || ""} ${it.kriteria_evaluasi} ${it.id}`.toLowerCase().includes(IF.cari.toLowerCase())) return false;
    return true;
  }
  const nilaiIabeeEl = (v) => (v ? h("span", { class: "nilai-iabee " + v, text: v }) : h("span", { class: "nilai-iabee kosong", text: "Belum" }));
  const ACWD = [["A", "Acceptable", "#15803d"], ["C", "Concern", "#d97706"], ["W", "Weakness", "#c2570c"], ["D", "Deficiency", "#c53030"]];

  function iabee() {
    renderNav("iabee");
    document.title = "Simulator IABEE — AKURASI";
    const s = simIabee();
    const tbody = h("tbody"); const bar = h("div", { class: "scorebar" }); const ring = h("div", { class: "stats" });
    const gambar = () => gambarIabee(tbody, bar, ring);
    const kOpsi = [["Semua", "Semua kriteria"]].concat([...new Set(M.iabee.map((x) => x.kriteria))].map((k) => [k, k.length > 70 ? k.slice(0, 70) + "…" : k]));
    const cari = h("input", { id: "ifCari", class: "input", type: "search", placeholder: "Kriteria, sub-kriteria, item evaluasi…", value: IF.cari, on: { input: (e) => { IF.cari = e.target.value; gambar(); } } });
    const btnReset = h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Reset filter", on: { click: () => { Object.assign(IF, { prio: "Semua", kriteria: "Semua", cari: "" }); iabee(); } } });
    tbody.addEventListener("mouseover", (e) => {
      const tr = e.target.closest("tr[data-g]");
      tbody.querySelectorAll("tr.hover").forEach((x) => x.classList.remove("hover"));
      if (tr) tbody.querySelectorAll(`tr[data-g="${CSS.escape(tr.dataset.g)}"]`).forEach((x) => x.classList.add("hover"));
    });
    tbody.addEventListener("mouseleave", () => tbody.querySelectorAll("tr.hover").forEach((x) => x.classList.remove("hover")));
    const sumber = s.sumber ? h("div", { class: "notice info sumber-sim" },
      h("span", null, "Dimuat dari simulasi ", h("b", { text: `“${s.sumber.nama}”` }), ` (${s.sumber.kode})`, s.diubah ? " — ada perubahan yang belum disimpan." : ".")) : null;
    tampil(
      pageHead("Simulator · IABEE (internasional)", "Simulator IABEE", "Simulasi evaluasi akreditasi internasional berbasis portofolio: Acceptable, Concern, Weakness, Deficiency.",
        h("a", { class: "btn btn-outline", href: "#/riwayat?i=IABEE" }, svg(IKON.riwayat, 16), "Riwayat"),
        h("button", { class: "btn btn-outline", type: "button", on: { click: resetIabee } }, svg(IKON.ulang, 16), "Simulasi baru")),
      sumber,
      h("div", { class: "card filters-card" }, h("div", { class: "filters" },
        sel("ifPrio", [["Semua", "Semua"], ["Tinggi", "Tinggi"], ["Sedang", "Sedang"], ["Rendah", "Rendah"], ["Belum", "Belum ditentukan"]], IF.prio, "Bobot perhatian", (v) => { IF.prio = v; gambar(); }),
        sel("ifKrit", kOpsi, IF.kriteria, "Kriteria", (v) => { IF.kriteria = v; gambar(); }, "wide"),
        h("div", { class: "field wide" }, h("label", { for: "ifCari", text: "Cari" }), cari),
        h("div", { class: "field" }, h("label", { text: " " }), btnReset))),
      ring,
      h("div", { class: "table-wrap sim" }, h("table", { class: "data sim iabee" },
        h("thead", null, h("tr", null, ["Kriteria", "Sub-kriteria", "Kriteria evaluasi", "Referensi tabel", "Hasil", "Aksi"].map((t) => h("th", { text: t })))), tbody)),
      bar);
    gambar();
  }

  function gambarIabee(tbody, bar, ring) {
    const s = simIabee();
    const hasil = HX.hitungIabee(M.iabee, s.state);
    const rows = [];
    grupIabee(M.iabee.filter(lolosIabee)).forEach((k, ki) => {
      const nK = k.sub.reduce((a, x) => a + x.items.length, 0);
      k.sub.forEach((sb, si) => {
        sb.items.forEach((it, ii) => {
          const st = s.state[it.id];
          const tr = h("tr", { dataset: { g: "k" + ki }, class: it.bobot_perhatian === "Tinggi" ? "prio" : null });
          if (si === 0 && ii === 0) tr.append(h("td", { rowspan: String(nK), class: "krit", text: k.kriteria }));
          if (ii === 0) tr.append(h("td", { rowspan: String(sb.items.length) }, h("b", { style: { color: "var(--ink-900)" }, text: sb.sub }),
            it.sub_sub_kriteria ? h("span", { class: "bag", style: { "font-style": "italic" }, text: it.sub_sub_kriteria }) : null));
          const link = urlAman(st.link || "") || (/^http:\/\//.test(st.link || "") ? st.link : null);
          tr.append(
            h("td", { class: "ind" }, h("span", { class: "ind-teks", text: it.kriteria_evaluasi }),
              it.bobot_perhatian ? h("span", { class: "mark " + (it.bobot_perhatian === "Tinggi" ? "prio" : "kual"), text: it.bobot_perhatian }) : null),
            h("td", null, refsEl(it.referensi)),
            h("td", { style: { "text-align": "center" } }, nilaiIabeeEl(st.nilai)),
            h("td", { class: "aksi" },
              h("button", { class: "btn btn-sm btn-primary", type: "button", title: "Evaluasi " + it.id, "aria-label": "Evaluasi " + it.id, on: { click: () => inputIabee(it.id, tbody, bar, ring) } }, svg(IKON.pena, 15)), " ",
              h("button", { class: "btn btn-sm " + (link ? "btn-primary" : "btn-outline"), type: "button", style: link ? { background: "var(--green-600)" } : null, "aria-label": "Buka link bukti " + it.id,
                title: link ? "Buka link bukti" : "Link bukti belum diisi", on: { click: () => (link ? window.open(link, "_blank", "noopener") : toast("Link bukti belum diisi. Isi melalui tombol pena.")) } }, svg(IKON.buka, 15))));
          rows.push(tr);
        });
      });
    });
    tbody.replaceChildren(...(rows.length ? rows : [h("tr", null, h("td", { colspan: "6", class: "muted", style: { "text-align": "center", padding: "28px" }, text: "Tidak ada item yang cocok dengan filter." }))]));
    const n = hasil.jumlah;
    ring.replaceChildren(...[["A", "Acceptable", "var(--green-600)"], ["C", "Concern", "#d97706"], ["W", "Weakness", "var(--orange-600)"], ["D", "Deficiency", "var(--red-600)"], ["kosong", "Belum dievaluasi", "#94a3b8"]]
      .map(([k, t, c]) => h("div", { class: "stat", style: { "--accent": c, "--accent-ink": c } }, h("b", { text: String(n[k]) }), h("span", { text: (k === "kosong" ? "" : k + " · ") + t }))));
    bar.replaceChildren(
      h("div", { class: "skor-total" }, "Prediksi IABEE", h("small", { text: `${M.iabee.length - n.kosong} dari ${M.iabee.length} item dievaluasi` })),
      predEl(hasil.prediksi),
      h("div", { class: "actions" },
        h("button", { class: "btn btn-outline", type: "button", on: { click: () => csvIabee(hasil) } }, svg(IKON.unduh, 16), "Export CSV"),
        h("button", { class: "btn btn-primary", type: "button", on: { click: () => simpanSimulasiIabee(hasil) } }, svg(IKON.simpan, 16), "Simpan simulasi")));
  }

  function relasiUntuk(id) {
    return M.relasi.filter((r) => (r.iabee || []).includes(id) || (r.lamtek_s1 || []).includes(id) || (r.lamtek_s2 || []).includes(id) || (r.lamtek_s3 || []).includes(id));
  }

  function inputIabee(id, tbody, bar, ring) {
    const s = simIabee();
    const it = M.byId[id];
    const st = s.state[id];
    const rel = relasiUntuk(id);
    const helper = h("div", { class: "lamtek-helper" });
    const isiHelper = () => {
      const adaLamtek = rel.some((r) => r.lamtek_s1.length + r.lamtek_s2.length + r.lamtek_s3.length);
      helper.replaceChildren(h("h3", { text: "Dukungan data kuantitatif (integrasi LAMTEK)" }),
        rel.length
          ? h("p", null, "Item ini berada di grup relasi: ", rel.map((r, i) => [i ? ", " : "", h("b", { text: r.topik })]),
            adaLamtek ? ". Tarik nilai indikator LAMTEK terkait dari simulasi yang tersimpan." : ", tetapi grup belum memuat indikator LAMTEK.")
          : h("p", { text: "Item ini belum memiliki relasi dengan indikator LAMTEK. Relasi didefinisikan admin di halaman Manajemen Komponen." }),
        adaLamtek ? h("button", { class: "btn btn-sm btn-outline", type: "button", style: { "margin-top": "8px", background: "#fff" }, on: { click: () => pilihSimLamtek(rel, helper, isiHelper) } }, svg(IKON.unduh, 14), "Tarik data dari simulasi LAMTEK") : null);
    };
    isiHelper();
    const radios = h("div", { class: "acwd", role: "radiogroup", "aria-label": "Hasil evaluasi" }, ACWD.map(([v, t, c]) => h("label", { style: { "--c": c } },
      h("input", { type: "radio", name: "acwd", value: v, checked: st.nilai === v }), h("b", { text: v }), t)));
    const btnHapusNilai = h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Kosongkan pilihan", on: { click: () => radios.querySelectorAll("input").forEach((x) => { x.checked = false; }) } });
    const desk = h("textarea", { class: "input", rows: "5", maxlength: "8000", placeholder: "Analisis dan justifikasi evaluasi…" }); desk.value = st.deskripsi || "";
    const link = h("input", { class: "input", type: "url", placeholder: "https://…", value: st.link || "" });
    const btn = h("button", { class: "btn btn-primary", type: "button", style: { background: "var(--green-600)" } }, svg(IKON.simpan, 16), "Simpan evaluasi");
    const { tutup } = bukaBesar(`Evaluasi ${it.id}`, `IABEE · item ${it.no_item}`,
      h("div", { class: "grid", style: { gap: "12px" } },
        helper,
        h("div", { class: "info-box" }, h("span", { class: "label", text: "Kriteria" }), h("b", { text: it.kriteria })),
        h("div", { class: "info-box" }, h("span", { class: "label", text: "Sub-kriteria" }), h("div", { class: "pre", text: it.sub_kriteria }),
          it.sub_sub_kriteria ? h("div", { class: "muted small pre", style: { "margin-top": "6px", "font-style": "italic" }, text: it.sub_sub_kriteria }) : null),
        h("div", { class: "skor4" }, h("b", { text: "Kriteria evaluasi (instruksi)" }), it.kriteria_evaluasi),
        h("div", null, h("span", { class: "label", text: "Referensi tabel suplemen" }), h("div", { style: { "margin-top": "6px" } }, refsEl(it.referensi, true))),
        h("div", { class: "field" }, h("div", { class: "split" }, h("span", { class: "label", text: "Hasil evaluasi" }), btnHapusNilai), radios),
        h("div", { class: "field" }, h("label", { text: "Deskripsi evaluasi / justifikasi" }), desk),
        h("div", { class: "field" }, h("label", { text: "Link bukti pendukung (Google Drive / situs)" }), link)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = () => {
      if (!linkValid(link.value.trim())) return toast("Link bukti harus berupa URL (https://…).", "bad");
      const r = radios.querySelector("input:checked");
      st.nilai = r ? r.value : ""; st.deskripsi = desk.value; st.link = link.value.trim();
      s.diubah = true; simpanDrafIabee();
      tutup(); gambarIabee(tbody, bar, ring);
      toast(`Evaluasi ${id} disimpan di simulasi.`, "ok");
    };
  }

  async function pilihSimLamtek(rel, helper, kembali) {
    const jenPerlu = JEN.filter((j) => rel.some((r) => r["lamtek_" + j.toLowerCase()].length));
    helper.replaceChildren(h("h3", { text: "Pilih simulasi LAMTEK" }), h("p", { class: "muted small", text: "Memuat riwayat simulasi…" }));
    try {
      const sims = await q(A().from("simulasi").select("id,kode,nama,jenjang,total_skor,created_at,email_pembuat").eq("instrumen", "LAMTEK").in("jenjang", jenPerlu).order("created_at", { ascending: false }).limit(50));
      helper.replaceChildren(h("div", { class: "split" }, h("h3", { text: "Pilih simulasi LAMTEK sumber data" }), h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "← Kembali", on: { click: kembali } })),
        sims.length ? h("div", { class: "table-wrap", style: { "margin-top": "8px" } }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", { text: "Waktu" }), h("th", { text: "Jenjang" }), h("th", { text: "Nama" }), h("th", { text: "" }))),
          h("tbody", null, sims.map((x) => h("tr", null, h("td", { class: "nowrap small", text: waktuIndo(x.created_at) }), h("td", null, h("span", { class: "badge", text: x.jenjang })),
            h("td", null, h("b", { text: x.nama }), h("div", { class: "muted small", text: `${(x.email_pembuat || "").split("@")[0]} · skor ${f2(x.total_skor)}` })),
            h("td", null, h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Tarik", on: { click: () => tarikLamtek(x, rel, helper, kembali) } }))))))) :
          h("p", { class: "muted", style: { "margin-top": "6px" }, text: `Belum ada simulasi LAMTEK ${jenPerlu.join("/")} yang tersimpan.` }));
    } catch (e) { toast(pesanError(e), "bad"); kembali(); }
  }

  async function tarikLamtek(sim, rel, helper, kembali) {
    try {
      const d = await q(A().from("simulasi").select("detail").eq("id", sim.id).single());
      const kol = "lamtek_" + sim.jenjang.toLowerCase();
      const blok = rel.filter((r) => r[kol].length).map((r) => h("div", { style: { "margin-top": "8px" } },
        h("b", { text: r.topik }),
        h("ul", null, r[kol].map((id) => {
          const m = M.byId[id]; const v = d.detail[id];
          if (!m) return null;
          const vars = v && v.vars ? Object.entries(v.vars) : [];
          const link = v ? urlAman(v.link || "") : null;
          return h("li", null, h("b", { text: `[${id}] ` }), m.indikator.length > 140 ? m.indikator.slice(0, 140) + "…" : m.indikator,
            h("div", null, "Nilai simulasi: ", h("b", { style: { color: "var(--blue-600)" }, text: v ? f2(v.nilai) : "tidak diisi" }),
              vars.length ? h("span", { class: "small" }, " · ", vars.map(([k, x], i) => [i ? " | " : "", h("b", { text: k }), " = " + x])) : null),
            m.deskripsi_skor_4 ? h("div", { class: "skor4" }, h("b", { text: "Keterangan kondisi & variabel" }), m.deskripsi_skor_4) : null,
            link ? h("a", { href: link, target: "_blank", rel: "noopener noreferrer", class: "small" }, svg(IKON.buka, 12), " Buka bukti dokumen asli") : null);
        }))));
      helper.replaceChildren(h("div", { class: "split" }, h("h3", { text: `Data dari simulasi LAMTEK ${sim.jenjang}: “${sim.nama}”` }),
        h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Pilih simulasi lain", on: { click: () => pilihSimLamtek(rel, helper, kembali) } })),
        ...(blok.length ? blok : [h("p", { text: "Grup relasi tidak memuat indikator untuk jenjang ini." })]));
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  async function resetIabee() {
    const s = simIabee();
    const ok = await dialog({ title: "Mulai simulasi IABEE baru?", body: "Semua hasil evaluasi, deskripsi, dan link bukti pada simulasi yang sedang dikerjakan akan dikosongkan. Simulasi di Riwayat tidak terpengaruh.", ok: "Kosongkan", danger: s.diubah });
    if (!ok) return;
    SIM.iabee = { state: stateIabeeBaru(), sumber: null, diubah: false };
    hapusDraf("iabee");
    iabee();
  }

  function csvIabee(hasil) {
    const s = simIabee();
    const baris = [["ID", "Kriteria", "Sub-Kriteria", "Sub-sub-Kriteria", "Kriteria Evaluasi", "Referensi Tabel", "Hasil Evaluasi", "Deskripsi", "Link Bukti"].map(csvEsc).join(",")];
    M.iabee.filter(lolosIabee).forEach((it) => {
      const st = s.state[it.id];
      baris.push([it.id, it.kriteria, it.sub_kriteria, it.sub_sub_kriteria || "", it.kriteria_evaluasi, HX.pecahReferensi(it.referensi).map((r) => r.label).join(", "),
        st.nilai || "Belum dinilai", st.deskripsi || "", st.link || ""].map(csvEsc).join(","));
    });
    baris.push("");
    baris.push(["", "", "", "", "", "PREDIKSI AKREDITASI", hasil.prediksi.label, hasil.prediksi.catatan].map(csvEsc).join(","));
    unduhCsv(`Simulasi_IABEE_${hariIni()}.csv`, baris);
  }

  async function simpanSimulasiIabee(hasil) {
    const s = simIabee();
    const nama = await dialog({ title: "Simpan simulasi IABEE", body: `${hasil.prediksi.label}. Simulasi akan terlihat oleh seluruh pengguna AKURASI di Riwayat.`,
      ok: "Simpan", isian: { label: "Nama simulasi", placeholder: `Mis. Draf LED IABEE ${new Date().getFullYear()}`, value: "" } });
    if (!nama) return;
    try {
      const r = await q(A().rpc("simpan_simulasi", { p: { nama, instrumen: "IABEE", jenjang: "S1", hasil: hasil.prediksi.label, detail: s.state } }));
      s.sumber = { id: r.id, kode: r.kode, nama: r.nama }; s.diubah = false; simpanDrafIabee();
      toast(`Simulasi “${r.nama}” tersimpan (${r.kode}).`, "ok");
      iabee();
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ RIWAYAT */
  const RF = { ins: "Semua", jen: "Semua", cari: "", milik: false, hal: 1, per: 10 };
  let RIW = [];
  async function riwayat(params) {
    renderNav("riwayat");
    document.title = "Riwayat Simulasi — AKURASI";
    if (params.get("i")) { RF.ins = params.get("i"); RF.hal = 1; }
    if (params.get("j")) { RF.jen = params.get("j"); RF.hal = 1; } else if (params.get("i")) RF.jen = "Semua";
    memuat("Memuat riwayat simulasi…");
    RIW = await q(A().from("simulasi").select("id,kode,nama,instrumen,jenjang,total_skor,hasil,email_pembuat,dibuat_oleh,created_at").order("created_at", { ascending: false }));
    const wadah = h("div");
    const gambar = () => tabelRiwayat(wadah);
    const ganti = (k) => (v) => { RF[k] = v; RF.hal = 1; gambar(); };
    tampil(
      pageHead("Riwayat", "Riwayat simulasi", "Simulasi yang disimpan seluruh pengguna AKURASI. Muat untuk melanjutkan atau membandingkan; hapus hanya oleh pembuat atau admin."),
      h("div", { class: "toolbar" },
        sel("rfIns", [["Semua", "Semua instrumen"], ["LAMTEK", "LAMTEK"], ["IABEE", "IABEE"]], RF.ins, "Instrumen", ganti("ins")),
        sel("rfJen", [["Semua", "Semua jenjang"], ["S1", "S1"], ["S2", "S2"], ["S3", "S3"]], RF.jen, "Jenjang", ganti("jen")),
        h("div", { class: "field grow" }, h("label", { for: "rfCari", text: "Cari" }), h("input", { id: "rfCari", class: "input", type: "search", placeholder: "Nama simulasi, kode, pembuat…", value: RF.cari, on: { input: (e) => ganti("cari")(e.target.value) } })),
        h("label", { class: "chip", style: { "align-self": "flex-end", height: "38px" } }, h("input", { type: "checkbox", checked: RF.milik, on: { change: (e) => ganti("milik")(e.target.checked) } }), " Hanya milik saya")),
      wadah);
    gambar();
  }
  function tabelRiwayat(wadah) {
    const c = RF.cari.toLowerCase();
    const rows = RIW.filter((r) => (RF.ins === "Semua" || r.instrumen === RF.ins) && (RF.jen === "Semua" || r.jenjang === RF.jen)
      && (!RF.milik || r.dibuat_oleh === me.id) && (!c || `${r.nama} ${r.kode} ${r.email_pembuat || ""}`.toLowerCase().includes(c)));
    const n = Math.max(1, Math.ceil(rows.length / RF.per));
    if (RF.hal > n) RF.hal = n;
    const isi = rows.slice((RF.hal - 1) * RF.per, RF.hal * RF.per);
    const kodePred = (r) => {
      const t = r.hasil || "";
      if (/UNGGUL 5|FULL|PROYEKSI/.test(t)) return "unggul5"; if (/UNGGUL 3/.test(t)) return "unggul3"; if (/NOT|TIDAK/.test(t)) return "tidak";
      if (/2 YEARS/.test(t)) return "interim"; if (/TERAKREDITASI|ACCREDITED/.test(t)) return "terakreditasi"; return "kosong";
    };
    wadah.replaceChildren(
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Waktu", "Nama simulasi", "Instrumen", "Pembuat", "Skor", "Prediksi", "Aksi"].map((t) => h("th", { text: t })))),
        h("tbody", null, isi.length ? isi.map((r) => {
          const bisaHapus = (me.admin && !mode) || r.dibuat_oleh === me.id;
          return h("tr", null,
            h("td", { class: "nowrap small", text: waktuIndo(r.created_at) }),
            h("td", null, h("div", { class: "sim-nama", text: r.nama }), h("span", { class: "kode", text: r.kode })),
            h("td", { class: "nowrap" }, h("span", { class: "badge " + (r.instrumen === "IABEE" ? "ok" : ""), text: r.instrumen + (r.instrumen === "LAMTEK" ? " " + r.jenjang : "") })),
            h("td", { class: "small", text: (r.email_pembuat || "—").split("@")[0] }),
            h("td", { class: "num", text: r.total_skor === null ? "—" : f2(r.total_skor) }),
            h("td", null, h("span", { class: "pred-badge " + kodePred(r), style: { "font-size": "12px", padding: "3px 10px" }, text: r.hasil || "—" })),
            h("td", null, h("div", { class: "actions" },
              h("button", { class: "btn btn-sm btn-primary", type: "button", on: { click: () => muatSimulasi(r) } }, "Muat"),
              bisaHapus ? h("button", { class: "btn btn-sm btn-danger", type: "button", "aria-label": "Hapus " + r.nama, title: "Hapus", on: { click: () => hapusSimulasi(r, wadah) } }, svg(IKON.hapus, 14)) : null)));
        }) : h("tr", null, h("td", { colspan: "7", class: "muted", style: { "text-align": "center", padding: "28px" }, text: RIW.length ? "Tidak ada simulasi yang cocok dengan filter." : "Belum ada simulasi tersimpan." }))))),
      pager(rows.length, RF.hal, RF.per, (p) => { RF.hal = p; tabelRiwayat(wadah); }, (v) => { RF.per = v; RF.hal = 1; tabelRiwayat(wadah); }));
  }
  async function muatSimulasi(r) {
    const cur = r.instrumen === "LAMTEK" ? simLamtek(r.jenjang) : simIabee();
    if (cur.diubah) {
      const ok = await dialog({ title: "Ganti simulasi yang sedang dikerjakan?", body: `Simulasi ${r.instrumen}${r.instrumen === "LAMTEK" ? " " + r.jenjang : ""} yang sedang dikerjakan memiliki perubahan yang belum disimpan dan akan diganti dengan “${r.nama}”.`, ok: "Ganti", danger: true });
      if (!ok) return;
    }
    try {
      const d = await q(A().from("simulasi").select("detail,parameter").eq("id", r.id).single());
      const sumber = { id: r.id, kode: r.kode, nama: r.nama };
      if (r.instrumen === "LAMTEK") {
        const par = d.parameter || {};
        let nd = par.NDTPS, nm = par.NM;
        Object.values(d.detail).forEach((v) => {
          if (nd === undefined && v && v.vars && typeof v.vars.NDTPS === "number") nd = v.vars.NDTPS;
          if (nm === undefined && v && v.vars && typeof v.vars.NM === "number") nm = v.vars.NM;
        });
        SIM.lamtek[r.jenjang] = { state: stateLamtekBaru(r.jenjang, d.detail), ndtps: nd || 0, nm: nm || 0, sumber, diubah: false };
        simpanDrafLamtek(r.jenjang);
        location.hash = "#/lamtek/" + r.jenjang;
      } else {
        SIM.iabee = { state: stateIabeeBaru(d.detail), sumber, diubah: false };
        simpanDrafIabee();
        location.hash = "#/iabee";
      }
      toast(`Simulasi “${r.nama}” dimuat.`, "ok");
    } catch (e) { toast(pesanError(e), "bad"); }
  }
  async function hapusSimulasi(r, wadah) {
    const ok = await dialog({ title: "Hapus simulasi?", body: `“${r.nama}” (${r.kode}) akan dihapus untuk semua pengguna. Tindakan ini tercatat di log audit.`, ok: "Hapus", danger: true });
    if (!ok) return;
    try {
      await q(A().rpc("hapus_simulasi", { p_id: r.id }));
      RIW = RIW.filter((x) => x.id !== r.id);
      JEN.forEach((j) => { if (SIM.lamtek[j] && SIM.lamtek[j].sumber && SIM.lamtek[j].sumber.id === r.id) { SIM.lamtek[j].sumber = null; simpanDrafLamtek(j); } });
      if (SIM.iabee && SIM.iabee.sumber && SIM.iabee.sumber.id === r.id) { SIM.iabee.sumber = null; simpanDrafIabee(); }
      toast("Simulasi dihapus.", "ok");
      tabelRiwayat(wadah);
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ MANAJEMEN KOMPONEN */
  const KOLOM = [
    { k: "lamtek_s2", jen: "S2", judul: "LAMTEK Magister", warna: "var(--lamtek)" },
    { k: "lamtek_s3", jen: "S3", judul: "LAMTEK Doktor", warna: "var(--lamtek)" },
    { k: "lamtek_s1", jen: "S1", judul: "LAMTEK Sarjana", warna: "var(--lamtek)" },
    { k: "iabee", jen: "IABEE", judul: "IABEE Sarjana", warna: "var(--iabee)" },
  ];
  const KF = { prio: "Semua", unggul: "Semua", tipe: "Semua", cari: "" };
  let KR = null, kotor = false, tutupGrup = new Set(), urutKunci = 0;
  const salinRelasi = () => M.relasi.map((r) => ({ id: r.id, _k: "id" + r.id, topik: r.topik, tipe_dukungan: r.tipe_dukungan, keterangan: r.keterangan || "",
    iabee: [...r.iabee], lamtek_s1: [...r.lamtek_s1], lamtek_s2: [...r.lamtek_s2], lamtek_s3: [...r.lamtek_s3] }));
  function setKotor(v) {
    kotor = v;
    const chip = $("#chipKotor"), btn = $("#btnSimpanRelasi");
    if (chip) chip.hidden = !v;
    if (btn) btn.disabled = !v;
  }
  function prioKelas(m) {
    if (m.instrumen === "IABEE") return m.bobot_perhatian === "Tinggi" ? "Tinggi" : m.bobot_perhatian === "Sedang" ? "Sedang" : "Rendah";
    return m.prioritas ? "Tinggi" : "Rendah";
  }
  function lolosItem(m) {
    if (KF.prio !== "Semua" && prioKelas(m) !== KF.prio) return false;
    if (KF.unggul !== "Semua" && (m.instrumen !== "LAMTEK" || !m.syarat_unggul)) return false;
    if (KF.tipe !== "Semua" && (m.instrumen !== "LAMTEK" || m.tipe !== KF.tipe)) return false;
    if (KF.cari) {
      const t = (m.instrumen === "IABEE" ? `${m.kriteria} ${m.sub_kriteria} ${m.kriteria_evaluasi}` : `${m.kriteria} ${m.indikator}`) + " " + m.id;
      if (!t.toLowerCase().includes(KF.cari.toLowerCase())) return false;
    }
    return true;
  }

  function komponen() {
    renderNav("komponen");
    document.title = "Manajemen Komponen — AKURASI";
    if (!KR || !kotor) { KR = salinRelasi(); kotor = false; }
    const board = h("div");
    const gambar = () => gambarBoard(board);
    const ganti = (k) => (v) => { KF[k] = v; gambar(); };
    const aksi = [];
    if (adm()) {
      aksi.push(h("span", { id: "chipKotor", class: "dirty-chip", hidden: !kotor, text: "Perubahan belum disimpan" }),
        h("button", { class: "btn btn-outline", type: "button", on: { click: () => formGrup(null, gambar) } }, svg(IKON.tambah, 16), "Buat grup"),
        h("button", { id: "btnSimpanRelasi", class: "btn btn-primary", type: "button", disabled: !kotor, on: { click: () => simpanRelasi(gambar) } }, svg(IKON.simpan, 16), "Simpan relasi"));
    }
    tampil(
      pageHead("Manajemen komponen", "Komponen & relasi lintas instrumen", "Pemetaan relasi universal IABEE × LAMTEK (master junction). Dipakai simulator IABEE untuk menarik data kuantitatif LAMTEK.", ...aksi),
      adm() ? null : h("div", { class: "notice info", text: mode ? "Pratinjau tampilan dosen: hanya melihat." : "Mode lihat. Hanya admin AKURASI yang dapat membuat, mengubah, atau menghapus grup relasi dan prioritas." }),
      h("div", { class: "card filters-card" }, h("div", { class: "filters" },
        sel("kfPrio", [["Semua", "Semua"], ["Tinggi", "Tinggi / Ya"], ["Sedang", "Sedang (IABEE)"], ["Rendah", "Rendah / Tidak"]], KF.prio, "Prioritas", ganti("prio")),
        sel("kfUnggul", [["Semua", "Semua"], ["Ya", "Ya (syarat unggul)"]], KF.unggul, "Syarat unggul (LAMTEK)", ganti("unggul")),
        sel("kfTipe", [["Semua", "Semua"], ["Kualitatif", "Kualitatif"], ["Kuantitatif", "Kuantitatif"]], KF.tipe, "Tipe (LAMTEK)", ganti("tipe")),
        h("div", { class: "field wide" }, h("label", { for: "kfCari", text: "Cari kriteria / item" }),
          h("input", { id: "kfCari", class: "input", type: "search", placeholder: "Kata kunci atau ID…", value: KF.cari, on: { input: (e) => ganti("cari")(e.target.value) } })),
        h("div", { class: "field" }, h("label", { text: " " }), h("div", { class: "actions" },
          h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Reset", on: { click: () => { Object.assign(KF, { prio: "Semua", unggul: "Semua", tipe: "Semua", cari: "" }); komponen(); } } }),
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Buka/tutup semua", on: { click: () => { tutupGrup = tutupGrup.size ? new Set() : new Set(KR.map((g) => g._k)); gambar(); } } }))))),
      board);
    gambar();
  }

  function gambarBoard(board) {
    if (!KR.length) { board.replaceChildren(h("div", { class: "empty", text: adm() ? "Belum ada grup relasi. Klik “Buat grup”." : "Belum ada grup relasi." })); return; }
    const filterAktif = KF.prio !== "Semua" || KF.unggul !== "Semua" || KF.tipe !== "Semua" || KF.cari;
    board.replaceChildren(...KR.map((g, gi) => {
      const tutup = tutupGrup.has(g._k);
      const jumlah = KOLOM.reduce((a, c) => a + g[c.k].length, 0);
      const head = h("div", { class: "lane-head" },
        h("h2", null, g.topik, h("span", { class: "badge", text: g.tipe_dukungan }), h("span", { class: "badge", text: `${jumlah} komponen` })),
        h("div", { class: "actions" },
          adm() ? h("button", { class: "btn btn-outline", type: "button", title: "Ubah grup", on: { click: () => formGrup(g, () => gambarBoard(board)) } }, svg(IKON.pena, 13), "Ubah") : null,
          adm() ? h("button", { class: "btn btn-danger", type: "button", title: "Hapus grup", "aria-label": "Hapus grup " + g.topik, on: { click: () => hapusGrup(gi, board) } }, svg(IKON.hapus, 13)) : null,
          h("button", { class: "btn btn-outline", type: "button", "aria-expanded": String(!tutup), title: tutup ? "Tampilkan isi grup" : "Sembunyikan isi grup", text: tutup ? "Tampilkan ▾" : "Sembunyikan ▴",
            on: { click: () => { tutup ? tutupGrup.delete(g._k) : tutupGrup.add(g._k); gambarBoard(board); } } })));
      if (tutup) return h("div", { class: "card lane" }, head);
      const kol = KOLOM.map((c) => {
        const items = g[c.k].map((id, ii) => {
          const m = M.byId[id];
          if (!m || (filterAktif && !lolosItem(m))) return null;
          const judul = m.instrumen === "IABEE" ? m.kriteria_evaluasi : m.indikator;
          const ref = HX.pecahReferensi(m.referensi).map((r) => r.label).join(", ");
          return h("button", { class: "item", type: "button", style: { "--accent": c.warna }, title: judul, on: { click: () => detailKomponen(id, board) } },
            h("span", { class: "judul", text: judul }),
            h("span", { class: "meta-item" }, h("span", { class: "idk", text: id }), ref ? h("span", { class: "ref", style: { "font-size": "10.5px" }, text: ref.length > 26 ? ref.slice(0, 26) + "…" : ref }) : null,
              prioKelas(m) === "Tinggi" ? h("span", { class: "mark prio", style: { "margin-left": "0" }, text: "Prioritas" }) : null,
              m.syarat_unggul ? h("span", { class: "mark unggul", style: { "margin-left": "0" } }, svg(IKON.piala, 10)) : null),
            adm() ? h("span", { class: "item-x", role: "button", tabindex: "0", title: "Keluarkan dari grup", "aria-label": `Keluarkan ${id} dari grup`,
              on: { click: (e) => { e.stopPropagation(); g[c.k].splice(ii, 1); setKotor(true); gambarBoard(board); },
                keydown: (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); e.stopPropagation(); g[c.k].splice(ii, 1); setKotor(true); gambarBoard(board); } } }, text: "×" }) : null);
        }).filter(Boolean);
        return h("div", { class: "kolom", style: { "--accent": c.warna } }, h("h3", { text: c.judul }),
          items.length ? items : h("div", { class: "kosong", text: g[c.k].length ? "Tersaring filter" : "—" }),
          adm() ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formTambahItem(g, c, () => gambarBoard(board)) } }, svg(IKON.tambah, 13), "Tambah") : null);
      });
      return h("div", { class: "card lane" }, head, g.keterangan ? h("div", { class: "lane-ket", text: g.keterangan }) : null, h("div", { class: "lane-body" }, kol));
    }));
  }

  function formGrup(g, setelah) {
    const topik = h("input", { class: "input", type: "text", maxlength: "200", value: g ? g.topik : "", placeholder: "Mis. Kurikulum dan CPL" });
    const tipe = h("select", { class: "input" }, ["Kuantitatif", "Kualitatif", "Campuran"].map((t) => h("option", { value: t, selected: (g ? g.tipe_dukungan : "Kuantitatif") === t, text: t })));
    const ket = h("textarea", { class: "input", rows: "3", maxlength: "1000", placeholder: "Catatan pemetaan (opsional)" }); ket.value = g ? g.keterangan : "";
    const btn = h("button", { class: "btn btn-primary", type: "button", text: g ? "Terapkan" : "Buat grup" });
    const { tutup } = bukaBesar(g ? "Ubah grup relasi" : "Buat grup relasi baru", "Manajemen komponen · admin",
      h("div", { class: "form-grid" },
        h("div", { class: "field span-all" }, h("label", { text: "Judul / topik universal" }), topik),
        h("div", { class: "field" }, h("label", { text: "Tipe dukungan" }), tipe),
        h("div", { class: "field span-all" }, h("label", { text: "Keterangan pemetaan" }), ket),
        h("div", { class: "notice info span-all", style: { margin: "0" }, text: "Perubahan baru tersimpan ke database setelah Anda menekan “Simpan relasi”." })),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = () => {
      const t = topik.value.trim();
      if (t.length < 2) return toast("Topik grup wajib diisi (minimal 2 karakter).", "bad");
      if (g) Object.assign(g, { topik: t, tipe_dukungan: tipe.value, keterangan: ket.value.trim() });
      else KR.push({ id: null, _k: "g" + (++urutKunci), topik: t, tipe_dukungan: tipe.value, keterangan: ket.value.trim(), iabee: [], lamtek_s1: [], lamtek_s2: [], lamtek_s3: [] });
      setKotor(true); tutup(); setelah();
      if (!g) setTimeout(() => window.scrollTo({ top: document.body.scrollHeight, behavior: "smooth" }), 50);
    };
    topik.focus();
  }

  async function hapusGrup(gi, board) {
    const g = KR[gi];
    const ok = await dialog({ title: "Hapus grup relasi?", body: `Grup “${g.topik}” beserta seluruh relasinya akan dihapus setelah Anda menekan “Simpan relasi”.`, ok: "Hapus grup", danger: true });
    if (!ok) return;
    KR.splice(gi, 1); setKotor(true); gambarBoard(board);
  }

  function formTambahItem(g, c, setelah) {
    const isIabee = c.k === "iabee";
    const data = isIabee ? M.iabee : M.lamtek[c.jen];
    const sudah = new Set(g[c.k]);
    const s1 = h("select", { class: "input" }), s2 = h("select", { class: "input" }), s3 = h("select", { class: "input" });
    const potong = (t, n = 95) => (t.length > n ? t.slice(0, n) + "…" : t);
    const isi = (el, opsi, kosong) => el.replaceChildren(h("option", { value: "", text: kosong }), ...opsi);
    const l1 = isIabee ? "1. Kriteria IABEE" : "1. Kelompok penilaian", l2 = isIabee ? "2. Sub-kriteria" : "2. Kriteria", l3 = isIabee ? "3. Item evaluasi" : "3. Indikator";
    const k1 = (r) => (isIabee ? r.kriteria : r.kelompok), k2 = (r) => (isIabee ? r.sub_kriteria : r.kriteria);
    isi(s1, [...new Set(data.map(k1))].map((v) => h("option", { value: v, text: potong(v) })), "— Pilih —");
    isi(s2, [], "— Pilih langkah 1 dulu —"); isi(s3, [], "— Pilih langkah 2 dulu —");
    s1.onchange = () => {
      isi(s2, [...new Set(data.filter((r) => k1(r) === s1.value).map(k2))].map((v) => h("option", { value: v, text: potong(v) })), s1.value ? "— Pilih —" : "— Pilih langkah 1 dulu —");
      isi(s3, [], "— Pilih langkah 2 dulu —");
    };
    s2.onchange = () => {
      isi(s3, data.filter((r) => k1(r) === s1.value && k2(r) === s2.value).map((r) => h("option", { value: r.id, disabled: sudah.has(r.id),
        text: `[${r.id}] ${potong(isIabee ? r.kriteria_evaluasi : r.indikator, 80)}${sudah.has(r.id) ? " (sudah ada)" : ""}` })), s2.value ? "— Pilih —" : "— Pilih langkah 2 dulu —");
    };
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Tambahkan komponen" });
    const { tutup } = bukaBesar("Tambah komponen ke grup", `${g.topik} · ${c.judul}`,
      h("div", { class: "grid", style: { gap: "12px" } },
        h("div", { class: "field" }, h("label", { text: l1 }), s1), h("div", { class: "field" }, h("label", { text: l2 }), s2),
        h("div", { class: "field" }, h("label", { text: l3, style: { color: c.warna } }), s3)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = () => {
      if (!s3.value) return toast("Pilih komponen pada langkah 3.", "bad");
      if (sudah.has(s3.value)) return toast("Komponen ini sudah ada di grup tersebut.", "bad");
      g[c.k].push(s3.value); setKotor(true); tutup(); setelah();
    };
  }

  function detailKomponen(id, board) {
    const m = M.byId[id];
    const grup = KR.filter((g) => KOLOM.some((c) => g[c.k].includes(id))).map((g) => g.topik);
    const rows = m.instrumen === "IABEE"
      ? [["Kriteria", m.kriteria], ["Sub-kriteria", m.sub_kriteria], ["Sub-sub-kriteria", m.sub_sub_kriteria || "—"]]
      : [["Jenjang", "LAMTEK " + m.jenjang], ["Kriteria", `${m.no}. ${m.kriteria}`], ["Kelompok", m.kelompok], ["Tipe", m.tipe + (m.syarat_unggul ? " · syarat unggul" : "")],
        ["Bobot kriteria", m.bobot !== null ? f2(m.bobot) : "(lihat indikator pertama kriteria)"]];
    let selP = null, btnP = null;
    const isi = h("div", { class: "grid", style: { gap: "12px" } },
      h("dl", { class: "kv" }, rows.map(([k, v]) => [h("dt", { text: k }), h("dd", { class: "pre", text: v })])),
      h("div", { class: "skor4" }, h("b", { text: m.instrumen === "IABEE" ? "Kriteria evaluasi" : `Indikator${m.simbol ? " (" + m.simbol + ")" : ""}` }), m.instrumen === "IABEE" ? m.kriteria_evaluasi : m.indikator),
      m.instrumen === "LAMTEK" ? h("div", { class: "info-box pre" }, h("span", { class: "label", text: "Kondisi skor 4" }), m.deskripsi_skor_4 || "—") : null,
      h("div", null, h("span", { class: "label", text: "Referensi tabel" }), h("div", { style: { "margin-top": "6px" } }, refsEl(m.referensi, true))),
      h("div", { class: "small muted", text: "Grup relasi: " + (grup.length ? grup.join(", ") : "—") }),
      adm()
        ? h("div", { class: "admin-bar", style: { display: "flex", gap: "8px", "align-items": "center", "flex-wrap": "wrap", padding: "10px 12px", background: "var(--gold-100)", "border-radius": "10px", border: "1px solid #f3d777" } },
          h("span", { class: "label", style: { color: "#6b4f00" }, text: m.instrumen === "IABEE" ? "Bobot perhatian" : "Prioritas" }),
          selP = h("select", { class: "input", style: { width: "auto", height: "36px" } },
            (m.instrumen === "IABEE" ? [["", "Belum ditentukan"], ["Tinggi", "Tinggi"], ["Sedang", "Sedang"], ["Rendah", "Rendah"]] : [["Ya", "Ya (prioritas)"], ["Tidak", "Tidak"]])
              .map(([v, t]) => h("option", { value: v, text: t, selected: v === (m.instrumen === "IABEE" ? m.bobot_perhatian || "" : m.prioritas ? "Ya" : "Tidak") }))),
          btnP = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Simpan prioritas" }),
          h("span", { class: "hint", text: "Langsung tersimpan ke master." }))
        : h("div", null, h("span", { class: "label", text: "Status prioritas: " }), h("span", { class: "badge " + (prioKelas(m) === "Tinggi" ? "bad" : "dim"), text: m.instrumen === "IABEE" ? m.bobot_perhatian || "Belum ditentukan" : m.prioritas ? "Prioritas" : "Bukan prioritas" })));
    const { tutup } = bukaBesar(id, m.instrumen === "IABEE" ? "IABEE · detail komponen" : `LAMTEK ${m.jenjang} · detail komponen`, isi,
      [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => tutup() } })]);
    if (btnP) btnP.onclick = async () => {
      btnP.disabled = true;
      try {
        const v = await q(A().rpc("atur_prioritas", { p_id: id, p_nilai: selP.value }));
        if (m.instrumen === "IABEE") m.bobot_perhatian = v || null; else m.prioritas = v === "Ya";
        tutup(); toast(`Prioritas ${id} disimpan.`, "ok"); gambarBoard(board);
      } catch (e) { toast(pesanError(e), "bad"); btnP.disabled = false; }
    };
  }

  async function simpanRelasi(gambar) {
    const btn = $("#btnSimpanRelasi"); if (btn) btn.disabled = true;
    try {
      const p = KR.map((g) => ({ id: g.id, topik: g.topik, tipe_dukungan: g.tipe_dukungan, keterangan: g.keterangan, iabee: g.iabee, lamtek_s1: g.lamtek_s1, lamtek_s2: g.lamtek_s2, lamtek_s3: g.lamtek_s3 }));
      M.versi = await q(A().rpc("simpan_relasi", { p, p_versi: M.versi }));
      M.relasi = await q(A().from("relasi").select("id,urutan,topik,iabee,lamtek_s1,lamtek_s2,lamtek_s3,tipe_dukungan,keterangan,updated_at").order("urutan"));
      KR = salinRelasi(); setKotor(false); gambar();
      toast("Matriks relasi tersimpan.", "ok");
    } catch (e) {
      toast(pesanError(e), "bad"); if (btn) btn.disabled = false;
    }
  }

  /* ================================================================ AMI */
  function ami() {
    renderNav("ami");
    tampil(pageHead("Simulator", "Simulator AMI", null),
      h("div", { class: "empty" }, h("h2", { text: "Sedang disiapkan" }),
        h("p", { class: "muted", style: { "margin-top": "6px" }, text: "Simulator Audit Mutu Internal (AMI) sedang dikembangkan dan akan tersedia pada pembaruan berikutnya." }),
        h("div", { class: "actions", style: { "justify-content": "center", "margin-top": "16px" } }, h("a", { class: "btn btn-primary", href: "#/", text: "Kembali ke Beranda" }))));
  }

  /* ================================================================ PRATINJAU */
  function terapkanMode() {
    const bisa = !!(me && me.admin);
    $("#btnLihatDosen").hidden = !bisa || mode === "dosen";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    document.body.classList.toggle("is-pratinjau", !!mode);
  }
  async function gantiMode(m) {
    if (m && !(await konfirmasiTinggal())) return;
    mode = m && me.admin ? m : null;
    try { mode ? sessionStorage.setItem("akurasi.tampilan", mode) : sessionStorage.removeItem("akurasi.tampilan"); } catch (_) { /* abaikan */ }
    if (mode) { KR = null; setKotor(false); }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? "Pratinjau tampilan dosen aktif." : "Kembali ke tampilan Anda.");
    route(true);
  }

  /* ================================================================ ROUTER */
  async function konfirmasiTinggal() {
    if (!kotor) return true;
    const ok = await dialog({ title: "Perubahan relasi belum disimpan", body: "Perubahan pada Manajemen Komponen akan hilang bila Anda meninggalkan halaman ini.", ok: "Tinggalkan halaman", danger: true });
    if (ok) { KR = null; setKotor(false); }
    return ok;
  }
  let hashSebelum = location.hash, abaikanSekali = false;
  async function route(paksa) {
    if (abaikanSekali) { abaikanSekali = false; return; }
    const raw = location.hash.replace(/^#\/?/, "");
    const [path, qs] = raw.split("?");
    const seg = path.split("/").filter(Boolean).map((s) => { try { return decodeURIComponent(s); } catch (_) { return s; } });
    if (kotor && seg[0] !== "komponen" && paksa !== true) {
      if (!(await konfirmasiTinggal())) { abaikanSekali = true; location.hash = hashSebelum; return; }
    }
    hashSebelum = location.hash;
    document.title = "AKURASI — Prediksi, Simulasi & Manajemen Indikator Kurikulum · Teknik Geodesi UGM";
    window.scrollTo(0, 0);
    try {
      if (!seg.length) return beranda();
      if (seg[0] === "lamtek") return lamtek(seg[1] || "S1");
      if (seg[0] === "iabee") return iabee();
      if (seg[0] === "komponen") return komponen();
      if (seg[0] === "riwayat") return await riwayat(new URLSearchParams(qs || ""));
      if (seg[0] === "ami") return ami();
      location.replace("#/");
    } catch (e) {
      console.error(e);
      halamanError("Terjadi kesalahan", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: () => route(true) } }));
    }
  }

  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !window.MyDTGD.db || !HX) return halamanError("Modul tidak termuat", "Periksa koneksi internet lalu muat ulang halaman.");
    DB = MyDTGD.db;
    const session = await MyDTGD.wajibMasuk();
    try {
      me = await q(A().rpc("saya"));
    } catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} belum diberi akses ke AKURASI. AKURASI terbuka untuk seluruh dosen; hubungi admin departemen bila Anda memerlukan akses.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try { mode = me.admin && sessionStorage.getItem("akurasi.tampilan") === "dosen" ? "dosen" : null; } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatDosen").onclick = () => gantiMode("dosen");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat data indikator…");
    try {
      await muatMaster();
    } catch (e) {
      return halamanError("Tidak dapat memuat data AKURASI", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./akurasi/")); });
    window.addEventListener("hashchange", () => route());
    window.addEventListener("beforeunload", (e) => { if (kotor) { e.preventDefault(); e.returnValue = ""; } });
    route(true);
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
