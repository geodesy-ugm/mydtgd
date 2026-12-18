/* ==========================================================================
   Lapor Geodesi v2 — sistem pelaporan etika, aduan, aspirasi & transparansi nilai · Departemen Teknik Geodesi FT UGM
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk).
   * Data dari Supabase schema `laporgeodesi` (RLS + RPC). Semua penulisan lewat RPC yang memeriksa hak di database.
   * Dosen & tendik melihat data pelanggaran seluruh mahasiswa + statistik; mahasiswa hanya miliknya.
   * Admin (Bu Nuri + superadmin): input Pelanggaran Ujian (batch), ubah/hapus pelanggaran, verifikasi aduan, tanggapi
     aspirasi. Superadmin: semua transparansi + buka/tutup masa, daftar MK.
   * Aduan: identitas pelapor tidak pernah dikirim ke browser admin (RPC aduan_masuk tidak memuatnya).
   * Transparansi: dosen pertama yang menanggapi mengunci pengajuan; mahasiswa tidak melihat siapa yang menanggapi.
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
    tameng: "M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z",
    pesan: "M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z",
    nilai: "M9 11l3 3L22 4|M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11",
    tempel: "M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2|M9 2h6v4H9z",
    gambar: "M3 5h18v14H3z|M3 16l5-5 4 4 3-3 6 6|M15 9h.01",
    gembok: "M5 11h14v10H5z|M8 11V7a4 4 0 0 1 8 0v4",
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

  /* --------------------------------------------------- semester & sesi ujian */
  // Semester Gasal: Agustus–Januari, Genap: Februari–Juli. tahun_akademik = tahun awal (2025 → 2025/2026).
  function semesterDari(iso) {
    const d = new Date((iso || hariIni()) + "T00:00:00");
    const m = d.getMonth() + 1, y = d.getFullYear();
    if (m >= 8) return { semester: "Gasal", ta: y };
    if (m === 1) return { semester: "Gasal", ta: y - 1 };
    return { semester: "Genap", ta: y - 1 };
  }
  const taLabel = (ta) => `${ta}/${Number(ta) + 1}`;
  const sesiKey = (r) => (r.ujian ? `${r.tahun_akademik}-${r.semester === "Gasal" ? 1 : 2}-${r.ujian === "UTS" ? 1 : 2}` : "");
  const sesiLabel = (r) => (r.ujian ? `${r.ujian} ${r.semester} ${taLabel(r.tahun_akademik)}` : "Di luar ujian");
  const sesiDariKey = (k) => {
    const [ta, s, u] = k.split("-");
    return { tahun_akademik: Number(ta), semester: s === "1" ? "Gasal" : "Genap", ujian: u === "1" ? "UTS" : "UAS" };
  };
  /** Rentang bulan semester (YYYY-MM) */
  function bulanSemester(sem, ta) {
    return sem === "Gasal" ? [`${ta}-08`, `${Number(ta) + 1}-01`] : [`${Number(ta) + 1}-02`, `${Number(ta) + 1}-07`];
  }
  function daftarBulan(dari, sampai) {
    const out = [];
    let [y, m] = dari.split("-").map(Number);
    const [y2, m2] = sampai.split("-").map(Number);
    let guard = 0;
    while ((y < y2 || (y === y2 && m <= m2)) && guard++ < 240) {
      out.push(`${y}-${String(m).padStart(2, "0")}`);
      m++; if (m > 12) { m = 1; y++; }
    }
    return out;
  }
  const bulanLabel = (ym, pendek = true) => { const [y, m] = ym.split("-").map(Number); return `${BULAN[m - 1].slice(0, pendek ? 3 : 20)} ${pendek ? String(y).slice(2) : y}`; };

  /* ---------------------------------------------------------------- state */
  let DB = null, me = null, mode = null;     // mode: null | "pengguna" (pratinjau dosen/tendik) | "mahasiswa"
  const S = () => DB.schema("laporgeodesi");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const D = { jenis: [], jmap: {}, mk: [], masa: null, pel: null, dosen: null, aduanMasuk: null, aspSemua: null, trMasuk: null };
  const adm = () => !!(me && me.admin) && !mode;
  const sup = () => !!(me && me.superadmin) && !mode;
  const pmt = () => !!(me && me.pemantau) && mode !== "mahasiswa";
  const mhs = () => mode === "mahasiswa" || (!!(me && me.mahasiswa) && !me.pemantau);
  const dsn = () => !!(me && me.dosen) && mode !== "mahasiswa";
  const pembacaAsp = () => !!(me && me.pembaca_aspirasi) && !mode;
  const WARNA_JENIS = { terlambat_ujian: "var(--terlambat)", tanpa_kartu: "var(--kartu)", mencontek: "var(--contek)", titip_absen: "var(--absen)",
    pemalsuan: "var(--palsu)", kekerasan: "var(--keras)", lain: "var(--lain)" };
  const jenisLabel = (k) => (D.jmap[k] || {}).label || k;
  const jenisWarna = (k) => WARNA_JENIS[k] || "var(--lain)";
  const KATEGORI_ASP = { perkuliahan: "Perkuliahan", sarpras: "Sarana & prasarana", kemahasiswaan: "Kemahasiswaan", pelayanan: "Pelayanan", lain: "Lain-lain" };
  const NILAI_AWAL = ["B+", "B", "B-", "B/C", "C+", "C", "C-", "C/D", "D+", "D", "E", "T"];
  const NILAI_HASIL = ["A", "A-", "A/B", "B+", "B", "B-", "B/C", "C+", "C", "C-", "C/D", "D+", "D", "E", "T"];

  async function muatReferensi() {
    const [jenis, masa] = await Promise.all([
      q(S().from("jenis_ref").select("*").order("urutan")),
      q(S().from("masa_transparansi").select("*").maybeSingle()),
    ]);
    D.jenis = jenis; D.jmap = Object.fromEntries(jenis.map((j) => [j.kode, j]));
    D.masa = masa;
  }
  /** Kode semester SIPORTO: Gasal 2026/2027 → "2026-1", Genap 2025/2026 → "2025-2". */
  const kodeSemester = (semester, ta) => `${ta}-${semester === "Gasal" ? 1 : 2}`;
  const semMasa = () => (D.masa ? kodeSemester(D.masa.semester, D.masa.tahun_akademik) : null);
  /** MK yang ditawarkan di SIPORTO pada satu semester (sumber tunggal MK). Cache per semester. */
  const cacheMk = {};
  async function mkSemester(sem, paksa) {
    const k = sem || semMasa() || "";
    if (!cacheMk[k] || paksa) cacheMk[k] = await q(S().rpc("mk_semester", { p_semester: sem || null }));
    return cacheMk[k];
  }
  async function pelanggaran(paksa) {
    if (!D.pel || paksa) {
      const rows = await q(S().rpc("data_pelanggaran"));
      D.pel = rows.map((r) => ({ ...r, _bulan: String(r.tanggal).slice(0, 7), _sesi: sesiKey(r), _cari: `${r.nama || ""} ${r.nim || ""}`.toLowerCase() }));
    }
    // pratinjau mahasiswa oleh admin: hanya catatan milik akun ini (biasanya kosong)
    return mode === "mahasiswa" ? D.pel.filter((r) => r.mahasiswa_id === me.id) : D.pel;
  }
  async function hitungBadge() {
    const tugas = [];
    if (me.admin) tugas.push(q(S().rpc("aduan_masuk")).then((x) => { D.aduanMasuk = x; }).catch(() => {}));
    if (me.pembaca_aspirasi) tugas.push(q(S().rpc("aspirasi_semua")).then((x) => { D.aspSemua = x; }).catch(() => {}));
    if (me.dosen) tugas.push(q(S().rpc("transparansi_masuk")).then((x) => { D.trMasuk = x; }).catch(() => {}));
    await Promise.all(tugas);
  }
  async function dosenList() {
    if (!D.dosen) D.dosen = await q(S().rpc("daftar_dosen"));
    return D.dosen;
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
  const jenisBadge = (k) => h("span", { class: "badge dim", style: { background: "#f4f5f8" } }, h("i", { class: "jenis-dot", style: { background: jenisWarna(k) } }), jenisLabel(k));
  const sesiBadge = (r) => h("span", { class: "badge sesi-badge " + (r.ujian || ""), text: sesiLabel(r) });
  const STATUS = {
    masuk: ["Menunggu verifikasi", "warn"], diterima: ["Diterima · dicatat", "ok"], ditolak: ["Ditolak", "bad"],
    baru: ["Baru", "warn"], diproses: ["Diproses", ""], selesai: ["Selesai", "ok"],
    diajukan: ["Menunggu tanggapan", "warn"], dikonfirmasi: ["Sudah ditanggapi", "ok"],
  };
  const statusBadge = (st) => h("span", { class: "badge " + ((STATUS[st] || [])[1] || ""), text: (STATUS[st] || [st])[0] });
  function hero(judul, teks, aksi, meta) {
    return h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("div", { class: "eyebrow", text: "Lapor Geodesi · MyDTGD" }), h("h1", { text: judul }), h("p", { text: teks }),
      aksi && aksi.length ? h("div", { class: "actions" }, aksi) : null,
      meta && meta.length ? h("div", { class: "hero-meta" }, meta) : null);
  }
  function tabs(items, aktif) {
    return h("nav", { class: "tabs", "aria-label": "Sub-menu" }, items.filter(Boolean).map(([href, t, k, n]) =>
      h("a", { href, class: k === aktif ? "active" : null, "aria-current": k === aktif ? "page" : null }, t, n ? h("span", { class: "count", text: String(n) }) : null)));
  }
  function sectionHead(judul, ...aksi) {
    return h("div", { class: "section-head" }, h("h2", { text: judul }), aksi.length ? h("div", { class: "actions" }, aksi) : null);
  }

  /* ----------------------------------------------------------- pencari mahasiswa */
  /** Input pencarian mahasiswa (NIM/NIU/nama ≥ 3 huruf) → onPilih({orang_id, nim, nama, angkatan}). */
  function cariMahasiswa(onPilih, placeholder = "Ketik NIM, NIU, atau nama…") {
    const inp = h("input", { class: "input", type: "search", placeholder, autocomplete: "off", "aria-label": "Cari mahasiswa" });
    // Saran "melayang" (position: fixed, dipindah ke <body>/<dialog>) agar tidak terpotong wadah ber-overflow
    // (mis. tabel batch Pelanggaran Ujian yang bisa digeser horizontal).
    const sug = h("div", { class: "sug sug-apung", hidden: true, role: "listbox" });
    let hasil = [], idx = -1;
    const posisikan = () => {
      if (sug.hidden) return;
      const r = inp.getBoundingClientRect();
      if (!r.width || r.bottom < 0 || r.top > window.innerHeight) { tutup(); return; }
      const bawah = window.innerHeight - r.bottom - 8, atas = r.top - 8;
      const ke_atas = bawah < 220 && atas > bawah;
      sug.style.left = Math.max(8, Math.min(r.left, window.innerWidth - Math.max(r.width, 280) - 8)) + "px";
      sug.style.width = Math.max(r.width, 280) + "px";
      sug.style.maxHeight = Math.max(140, Math.min(300, ke_atas ? atas : bawah)) + "px";
      sug.style.top = ke_atas ? "" : r.bottom + 4 + "px";
      sug.style.bottom = ke_atas ? window.innerHeight - r.top + 4 + "px" : "";
    };
    const tutup = () => {
      sug.hidden = true; idx = -1;
      window.removeEventListener("scroll", posisikan, true);
      window.removeEventListener("resize", posisikan);
      sug.remove();
    };
    const pilih = (m) => { tutup(); inp.value = ""; onPilih(m); };
    const render = () => {
      sug.replaceChildren(...(hasil.length ? hasil.map((m, i) => h("button", { type: "button", class: i === idx ? "on" : null, role: "option",
        on: { mousedown: (e) => { e.preventDefault(); pilih(m); } } }, m.nama, h("small", { text: `${m.nim}${m.angkatan ? " · angkatan " + m.angkatan : ""}` })))
        : [h("div", { class: "muted small", style: { padding: "8px 12px" }, text: "Tidak ditemukan." })]));
      if (!inp.isConnected) return;
      if (sug.hidden) {
        (inp.closest("dialog") || document.body).append(sug);
        window.addEventListener("scroll", posisikan, true);
        window.addEventListener("resize", posisikan);
      }
      sug.hidden = false;
      posisikan();
      const on = sug.querySelector("button.on");
      if (on) on.scrollIntoView({ block: "nearest" });
    };
    const cari = debounce(async () => {
      const v = inp.value.trim();
      if (v.length < 3) return tutup();
      try { hasil = await q(S().rpc("cari_mahasiswa", { p_q: v })); idx = -1; render(); } catch (e) { toast(pesanError(e), "bad"); }
    }, 250);
    inp.addEventListener("input", cari);
    inp.addEventListener("blur", () => setTimeout(tutup, 150));
    inp.addEventListener("keydown", (e) => {
      if (sug.hidden || !hasil.length) return;
      if (e.key === "ArrowDown") { idx = Math.min(hasil.length - 1, idx + 1); render(); e.preventDefault(); }
      else if (e.key === "ArrowUp") { idx = Math.max(0, idx - 1); render(); e.preventDefault(); }
      else if (e.key === "Enter" && idx >= 0) { e.preventDefault(); pilih(hasil[idx]); }
      else if (e.key === "Escape") tutup();
    });
    return { el: h("div", { class: "sug-wrap" }, inp), inp };
  }
  /** Kotak mahasiswa terpilih (dengan tombol ganti). */
  function kotakMhs(m, onHapus) {
    return h("div", { class: "mhs-pilih" }, h("div", null, h("b", { text: m.nama }), h("div", { class: "nim", text: `${m.nim}${m.angkatan ? " · " + m.angkatan : ""}` })),
      onHapus ? h("button", { class: "ibtn x", type: "button", title: "Ganti mahasiswa", "aria-label": "Ganti mahasiswa", text: "×", on: { click: onHapus } }) : null);
  }

  /* ----------------------------------------------------------- navigasi */
  function renderNav(aktif) {
    const items = [["#/", "Beranda", "beranda"]];
    if (pmt()) items.push(["#/data", "Data Pelanggaran", "data"]);
    if (adm()) items.push(["#/ujian", "Pelanggaran Ujian", "ujian"]);
    const aduanBaru = adm() && D.aduanMasuk ? D.aduanMasuk.filter((x) => x.status === "masuk").length : 0;
    items.push(["#/aduan", "Aduan", "aduan", aduanBaru ? String(aduanBaru) : null]);
    const aspBaru = adm() && D.aspSemua ? D.aspSemua.filter((x) => x.status === "baru").length : 0;
    items.push(["#/aspirasi", "Aspirasi", "aspirasi", aspBaru ? String(aspBaru) : null]);
    const trBaru = dsn() && D.trMasuk ? D.trMasuk.filter((x) => x.status === "diajukan").length : 0;
    if (mhs() || dsn() || sup()) items.push(["#/transparansi", "Transparansi Nilai", "transparansi", trBaru ? String(trBaru) : null]);
    if (sup()) items.push(["#/kelola", "Kelola", "kelola", "Admin"]);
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
    else if (me.admin) chips.push(["Admin Lapor Geodesi", "gold"]);
    if (me.eksekutif && me.jabatan && !me.superadmin) chips.push([me.jabatan, "gold"]);
    if (me.dosen) chips.push(["Dosen", ""]);
    if (me.tendik) chips.push(["Tendik", ""]);
    if (me.mahasiswa) chips.push([`Mahasiswa · ${me.mahasiswa.nim}`, ""]);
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
    const bisa = !!(me && me.admin);
    $("#btnLihatPengguna").hidden = !bisa || mode === "pengguna";
    $("#btnLihatMahasiswa").hidden = !(me && me.superadmin) || mode === "mahasiswa";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    $("#modeBannerTeks").replaceChildren(mode === "mahasiswa"
      ? h("span", null, h("strong", { text: "Mode pratinjau: tampilan mahasiswa. " }), "Menu yang tampil sama dengan mahasiswa; data yang tampil adalah milik akun Anda sendiri (umumnya kosong). Formulir tidak dapat dikirim karena akun Anda bukan mahasiswa.")
      : h("span", null, h("strong", { text: "Mode pratinjau: tampilan dosen/tendik. " }), "Menu admin (Pelanggaran Ujian, verifikasi aduan, tanggapan aspirasi, Kelola) disembunyikan. Hak akses akun Anda tidak berubah."));
  }
  function gantiMode(m) {
    mode = m && me.admin && (m !== "mahasiswa" || me.superadmin) ? m : null;
    try { mode ? sessionStorage.setItem("lapor.tampilan", mode) : sessionStorage.removeItem("lapor.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode === "mahasiswa" ? "Pratinjau tampilan mahasiswa aktif." : mode ? "Pratinjau tampilan dosen/tendik aktif." : "Kembali ke tampilan admin.");
    if (location.hash !== "#/") location.hash = "#/"; else route();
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
        t ? (grouped ? null : `${persen(t, semuaTot)} dari total rentang`) : "Tidak ada pelanggaran"),
        () => { el.classList.add("fokus"); g.classList.add("on"); }, () => { el.classList.remove("fokus"); g.classList.remove("on"); });
      el.append(g);
    });
    return h("div", null, h("div", { class: "vbar-wrap" }, el),
      h("div", { class: "legend" }, seri.map((sr) => h("span", null, h("i", { style: { background: sr.c } }), sr.l))));
  }

  /* ================================================================ BERANDA */
  const F = { preset: "12", dari: "", sampai: "", jenis: "", angkatan: "" };
  const KINI = semesterDari(hariIni());
  function terapkanPreset(p) {
    const now = hariIni().slice(0, 7);
    F.preset = p;
    if (p === "semester") [F.dari, F.sampai] = bulanSemester(KINI.semester, KINI.ta);
    else if (p === "semester_lalu") {
      const l = KINI.semester === "Genap" ? { semester: "Gasal", ta: KINI.ta } : { semester: "Genap", ta: KINI.ta - 1 };
      [F.dari, F.sampai] = bulanSemester(l.semester, l.ta);
    } else if (p === "ta") { F.dari = `${KINI.ta}-08`; F.sampai = `${KINI.ta + 1}-07`; }
    else if (p === "12") { const d = new Date(now + "-01T00:00:00"); d.setMonth(d.getMonth() - 11); F.dari = d.toISOString().slice(0, 7); F.sampai = now; }
    else if (p === "semua") {
      const b = (D.pel || []).map((r) => r._bulan).sort();
      F.dari = b[0] || now; F.sampai = b.length ? (b[b.length - 1] > now ? b[b.length - 1] : now) : now;
    }
  }
  terapkanPreset("12");

  async function beranda() {
    renderNav("beranda");
    if (!pmt()) return berandaMahasiswa();
    memuat("Memuat statistik pelanggaran…");
    let rowsAll;
    try { rowsAll = await pelanggaran(); } catch (e) { return halamanError("Tidak dapat memuat data pelanggaran", pesanError(e)); }
    if (F.preset === "semua") terapkanPreset("semua");
    const sapaan = (me.nama || "").split(" ")[0] || "Bapak/Ibu";
    const aksi = [
      adm() ? h("a", { class: "btn btn-gold", href: "#/ujian" }, svg(IKON.tambah, 16), "Input pelanggaran ujian") : null,
      h("a", { class: "btn btn-outline", href: "#/aduan" }, svg(IKON.tameng, 16), "Buat aduan"),
      h("a", { class: "btn btn-outline", href: "#/aspirasi" }, svg(IKON.pesan, 16), "Sampaikan aspirasi"),
      dsn() ? h("a", { class: "btn btn-outline", href: "#/transparansi" }, svg(IKON.nilai, 16), "Transparansi nilai") : null,
    ].filter(Boolean);
    const meta = [
      sup() ? h("span", { class: "badge gold", text: "Superadmin" }) : adm() ? h("span", { class: "badge gold", text: "Admin Lapor Geodesi" }) : null,
      me.eksekutif && me.jabatan && !me.superadmin && !mode ? h("span", { class: "badge gold", text: me.jabatan }) : null,
      h("span", { class: "badge", text: `${angka(rowsAll.length)} pelanggaran tercatat` }),
      h("span", { class: "badge", text: `Semester berjalan: ${KINI.semester} ${taLabel(KINI.ta)}` }),
    ];
    const head = hero(`Selamat datang, ${sapaan}`, "Sistem pelaporan etika, aduan (whistleblower), aspirasi, dan transparansi nilai Departemen Teknik Geodesi FT UGM. Pantau statistik pelanggaran per bulan dan bandingkan antar-sesi ujian.", aksi, meta);

    // ---------- filter
    const angkatanOps = Array.from(new Set(rowsAll.map((r) => r.angkatan).filter(Boolean))).sort().reverse();
    const jenisAda = D.jenis.filter((j) => rowsAll.some((r) => r.jenis === j.kode));
    const inDari = h("input", { class: "input", type: "month", value: F.dari, "aria-label": "Dari bulan", on: { change: (e) => { if (e.target.value) { F.dari = e.target.value; F.preset = "kustom"; beranda(); } } } });
    const inSampai = h("input", { class: "input", type: "month", value: F.sampai, "aria-label": "Sampai bulan", on: { change: (e) => { if (e.target.value) { F.sampai = e.target.value; F.preset = "kustom"; beranda(); } } } });
    const filterBar = h("div", { class: "filters" },
      h("div", { class: "field" }, h("label", { text: "Rentang cepat" }),
        h("div", { class: "seg", role: "group", "aria-label": "Rentang cepat" }, [["semester", "Semester ini"], ["semester_lalu", "Semester lalu"], ["ta", "Tahun akademik"], ["12", "12 bulan"], ["semua", "Semua"]].map(([k, t]) =>
          h("button", { type: "button", class: F.preset === k ? "active" : null, "aria-pressed": String(F.preset === k), text: t, on: { click: () => { terapkanPreset(k); beranda(); } } })))),
      h("div", { class: "field" }, h("label", { text: "Dari bulan" }), inDari),
      h("div", { class: "field" }, h("label", { text: "Sampai bulan" }), inSampai),
      fSel("Jenis", [["", "Semua jenis"], ...jenisAda.map((j) => [j.kode, j.label])], F.jenis, (v) => { F.jenis = v; beranda(); }),
      fSel("Angkatan", [["", "Semua angkatan"], ...angkatanOps.map((a) => [String(a), String(a)])], F.angkatan, (v) => { F.angkatan = v; beranda(); }));
    if (F.dari > F.sampai) [F.dari, F.sampai] = [F.sampai, F.dari];
    const cocokDasar = (r) => (!F.jenis || r.jenis === F.jenis) && (!F.angkatan || String(r.angkatan) === F.angkatan);
    const rows = rowsAll.filter((r) => r._bulan >= F.dari && r._bulan <= F.sampai && cocokDasar(r));

    // ---------- kartu ringkasan
    const perMhs = {};
    rows.forEach((r) => { (perMhs[r.mahasiswa_id] = perMhs[r.mahasiswa_id] || { n: 0, r }).n++; });
    const berulang = Object.values(perMhs).filter((x) => x.n >= 2).length;
    const bulanList = daftarBulan(F.dari, F.sampai);
    const perBulan = {};
    rows.forEach((r) => { perBulan[r._bulan] = (perBulan[r._bulan] || 0) + 1; });
    const puncak = Object.entries(perBulan).sort((a, b) => b[1] - a[1])[0];
    const nJenis = (k) => rows.filter((r) => r.jenis === k).length;
    const rentangTeks = F.dari === F.sampai ? bulanLabel(F.dari, false) : `${bulanLabel(F.dari, false)} – ${bulanLabel(F.sampai, false)}`;
    const stats = h("div", { class: "stats" },
      h("div", { class: "stat", style: { "--accent": "var(--lapor)" } }, h("b", { text: angka(rows.length) }), h("span", { text: "Pelanggaran" }), h("small", { text: rentangTeks })),
      h("div", { class: "stat" }, h("b", { text: angka(Object.keys(perMhs).length) }), h("span", { text: "Mahasiswa terlibat" })),
      h("div", { class: "stat warn", style: { "--accent": "var(--amber-600)" } }, h("b", { text: angka(berulang) }), h("span", { text: "Pelanggar berulang" }), h("small", { text: "≥ 2 kali dalam rentang" })),
      h("div", { class: "stat", style: { "--accent": "var(--terlambat)", "--accent-ink": "var(--terlambat)" } }, h("b", { text: angka(nJenis("terlambat_ujian")) }), h("span", { text: "Terlambat ujian" })),
      h("div", { class: "stat", style: { "--accent": "var(--kartu)", "--accent-ink": "var(--kartu)" } }, h("b", { text: angka(nJenis("tanpa_kartu")) }), h("span", { text: "Tanpa kartu ujian" })),
      h("div", { class: "stat" }, h("b", { text: puncak ? angka(puncak[1]) : "—" }), h("span", { text: "Bulan tertinggi" }), h("small", { text: puncak ? bulanLabel(puncak[0], false) : "—" })));

    // ---------- grafik per bulan & jenis
    const jenisDiRentang = D.jenis.filter((j) => rows.some((r) => r.jenis === j.kode));
    const hit = {};
    rows.forEach((r) => { const k = r._bulan + "|" + r.jenis; hit[k] = (hit[k] || 0) + 1; });
    const grafikBulan = h("div", { class: "card" }, h("h2", null, "Pelanggaran per bulan ", h("span", { class: "muted", text: `· ${rentangTeks}` })),
      rows.length ? kolom(bulanList.map((b) => ({ k: b, l: bulanLabel(b), judul: bulanLabel(b, false) })), jenisDiRentang.map((j) => ({ k: j.kode, l: j.label, c: jenisWarna(j.kode) })),
        (b, j) => hit[b + "|" + j] || 0, { label: "Pelanggaran per bulan" }) : h("div", { class: "empty ok", text: "Tidak ada pelanggaran pada rentang ini." }));
    const perAngk = {};
    rows.forEach((r) => { const a = r.angkatan || "—"; perAngk[a] = (perAngk[a] || 0) + 1; });
    const grafikJenis = h("div", { class: "card" }, h("h2", { text: "Komposisi jenis" }),
      rows.length ? donut(jenisDiRentang.map((j) => ({ l: j.label, v: nJenis(j.kode), c: jenisWarna(j.kode) })), angka(rows.length), "pelanggaran") : h("p", { class: "muted", text: "—" }),
      rows.length ? h("div", { style: { "margin-top": "18px" } }, h("h3", { style: { "margin-bottom": "10px" }, text: "Per angkatan" }),
        barList(Object.entries(perAngk).sort((a, b) => String(b[0]).localeCompare(String(a[0]))).map(([a, n]) => ({ l: `Angkatan ${a}`, parts: [{ v: n, c: "var(--lapor)" }] })))) : null);

    // ---------- pelanggar berulang
    const top = Object.values(perMhs).filter((x) => x.n >= 2).sort((a, b) => b.n - a.n || String(a.r.nama).localeCompare(String(b.r.nama))).slice(0, 10);
    const tabelTop = h("div", { class: "card" }, h("h2", null, "Pelanggar berulang ", h("span", { class: "muted", text: "· 10 teratas dalam rentang" })),
      top.length ? h("div", { class: "table-wrap", style: { "box-shadow": "none" } }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["#", "Mahasiswa", "Angkatan", "Jumlah", "Terakhir"].map((t) => h("th", { text: t })))),
        h("tbody", null, top.map((x, i) => {
          const milik = rows.filter((r) => r.mahasiswa_id === x.r.mahasiswa_id);
          return h("tr", { class: "click", tabindex: "0", on: { click: () => detailMahasiswa(x.r.mahasiswa_id), keydown: (e) => { if (e.key === "Enter") detailMahasiswa(x.r.mahasiswa_id); } } },
            h("td", { class: "num", text: String(i + 1) }), h("td", { class: "cell-mhs" }, h("b", { text: x.r.nama }), h("span", { class: "nim", text: x.r.nim })),
            h("td", { text: x.r.angkatan || "—" }), h("td", { class: "num", text: `${x.n}×` }), h("td", { class: "nowrap", text: tglIndo(milik[0].tanggal, true) }));
        })))) : h("div", { class: "empty ok", text: "Tidak ada pelanggar berulang pada rentang ini." }));

    tampil(head, sectionHead("Statistik pelanggaran", h("a", { class: "btn btn-sm btn-outline", href: "#/data" }, "Lihat data lengkap →")),
      filterBar, stats, h("div", { class: "chart-grid" }, grafikBulan, grafikJenis), h("div", { style: { "margin-top": "16px" } }, tabelTop),
      perbandinganUjian(rowsAll.filter(cocokDasar)));
  }

  /* ---------- perbandingan sesi ujian (UTS vs UAS, antar-semester) */
  const B = { a: "", b: "" };
  function perbandinganUjian(rows) {
    const ujian = rows.filter((r) => r._sesi);
    const sesiAda = Array.from(new Set(ujian.map((r) => r._sesi))).sort().reverse();
    const wrap = h("div");
    if (!sesiAda.length) return wrap;
    // tren: per semester, UTS vs UAS berdampingan
    const semAda = Array.from(new Set(sesiAda.map((k) => k.slice(0, 6)))).sort();
    const nSesi = {};
    ujian.forEach((r) => { nSesi[r._sesi] = (nSesi[r._sesi] || 0) + 1; });
    const tren = h("div", { class: "card" }, h("h2", null, "Tren per sesi ujian ", h("span", { class: "muted", text: "· semua data" })),
      kolom(semAda.map((k) => { const [ta, sm] = k.split("-"); return { k, l: `${sm === "1" ? "Gasal" : "Genap"} ${String(ta).slice(2)}/${String(Number(ta) + 1).slice(2)}`, judul: `Semester ${sm === "1" ? "Gasal" : "Genap"} ${taLabel(ta)}` }; }),
        [{ k: "1", l: "UTS", c: "var(--uts)" }, { k: "2", l: "UAS", c: "var(--uas)" }], (k, u) => nSesi[`${k}-${u}`] || 0, { grouped: true, label: "Pelanggaran per sesi ujian" }));

    // pilihan perbandingan
    const terbaru = sesiAda[0].slice(0, 6);
    const ada = (k) => sesiAda.includes(k);
    const tahunLalu = (k) => { const [ta, sm, u] = k.split("-"); return `${Number(ta) - 1}-${sm}-${u}`; };
    if (!ada(B.a) || !ada(B.b)) {
      if (ada(terbaru + "-1") && ada(terbaru + "-2")) { B.a = terbaru + "-1"; B.b = terbaru + "-2"; }
      else { B.a = sesiAda[1] || sesiAda[0]; B.b = sesiAda[0]; }
    }
    const pilihan = (lbl, key) => fSel(lbl, sesiAda.map((k) => [k, `${sesiLabel(sesiDariKey(k))} (${nSesi[k]})`]), B[key], (v) => { B[key] = v; isi(); });
    const preset = [];
    if (ada(terbaru + "-1") && ada(terbaru + "-2")) preset.push(["UTS vs UAS semester terbaru", terbaru + "-1", terbaru + "-2"]);
    if (ada(terbaru + "-1") && ada(tahunLalu(terbaru + "-1"))) preset.push(["UTS: tahun lalu vs terbaru", tahunLalu(terbaru + "-1"), terbaru + "-1"]);
    if (ada(terbaru + "-2") && ada(tahunLalu(terbaru + "-2"))) preset.push(["UAS: tahun lalu vs terbaru", tahunLalu(terbaru + "-2"), terbaru + "-2"]);
    const body = h("div");
    const kartu = h("div", { class: "card" }, h("h2", { text: "Bandingkan dua sesi ujian" }),
      h("p", { class: "sub", text: "Pilih dua sesi (UTS/UAS pada semester yang sama atau berbeda). Selisih dihitung B − A." }),
      h("div", { class: "banding-pilih" }, pilihan("Sesi A", "a"), h("span", { class: "vs", text: "vs" }), pilihan("Sesi B", "b"),
        preset.length ? h("div", { class: "actions" }, preset.map(([t, a, b]) => h("button", { type: "button", class: "chip", text: t, on: { click: () => { B.a = a; B.b = b; beranda(); } } }))) : null),
      body);
    function isi() {
      const A = ujian.filter((r) => r._sesi === B.a), Bb = ujian.filter((r) => r._sesi === B.b);
      const la = sesiLabel(sesiDariKey(B.a)), lb = sesiLabel(sesiDariKey(B.b));
      const unik = (xs) => new Set(xs.map((r) => r.mahasiswa_id)).size;
      const ulang = (xs) => { const m = {}; xs.forEach((r) => { m[r.mahasiswa_id] = (m[r.mahasiswa_id] || 0) + 1; }); return Object.values(m).filter((n) => n >= 2).length; };
      const delta = (a, b) => {
        const d = b - a;
        const pct = a ? ` (${d > 0 ? "+" : ""}${Math.round((d / a) * 100)}%)` : "";
        return h("span", { class: d > 0 ? "delta-up" : d < 0 ? "delta-down" : "delta-eq", text: d === 0 ? "0" : `${d > 0 ? "+" : ""}${d}${pct}` });
      };
      const baris = [["Total pelanggaran", A.length, Bb.length, true], ["Mahasiswa terlibat", unik(A), unik(Bb)], ["Pelanggar berulang (≥ 2 dalam sesi)", ulang(A), ulang(Bb)]];
      const jenisSesi = D.jenis.filter((j) => A.concat(Bb).some((r) => r.jenis === j.kode));
      jenisSesi.forEach((j) => baris.push([j.label, A.filter((r) => r.jenis === j.kode).length, Bb.filter((r) => r.jenis === j.kode).length, false, j.kode]));
      const angk = Array.from(new Set(A.concat(Bb).map((r) => r.angkatan).filter(Boolean))).sort().reverse();
      angk.forEach((a) => baris.push([`Angkatan ${a}`, A.filter((r) => r.angkatan === a).length, Bb.filter((r) => r.angkatan === a).length]));
      const mx = Math.max(1, ...baris.slice(3).map((b) => Math.max(b[1], b[2])));
      body.replaceChildren(h("div", { class: "legend", style: { "justify-content": "flex-start", margin: "0 0 12px" } },
          h("span", null, h("i", { style: { background: "var(--uts)" } }), h("b", { text: "A" }), " · " + la), h("span", null, h("i", { style: { background: "var(--uas)" } }), h("b", { text: "B" }), " · " + lb)),
        h("div", { class: "banding" },
        h("div", { class: "table-wrap", style: { "box-shadow": "none" } }, h("table", { class: "data banding-tab" },
          h("thead", null, h("tr", null, h("th", { text: "Ukuran" }), h("th", { title: la, text: "A" }), h("th", { title: lb, text: "B" }), h("th", { text: "Selisih B − A" }))),
          h("tbody", null, baris.map(([l, a, b, tebal, jk]) => h("tr", null,
            h("td", { style: tebal ? { "font-weight": "800" } : null }, jk ? h("i", { class: "jenis-dot", style: { background: jenisWarna(jk) } }) : null, l),
            h("td", { class: "num", text: angka(a) }), h("td", { class: "num", text: angka(b) }), h("td", { class: "num" }, delta(a, b))))))),
        h("div", null, (() => {
          const list = h("div", { class: "blist interaktif" });
          baris.slice(3).forEach(([l, a, b]) => {
            const row = h("div", { class: "brow dua" },
              h("div", { class: "lb", text: l }),
              h("div", { class: "bars" },
                h("div", { class: "tr" }, a ? h("i", { style: { width: (a * 100) / mx + "%", background: "var(--uts)" } }) : null),
                h("div", { class: "tr" }, b ? h("i", { style: { width: (b * 100) / mx + "%", background: "var(--uas)" } }) : null)),
              h("div", { class: "n", text: `${a}/${b}` }));
            const d = b - a;
            pasangTip(row, () => isiTip(l, [{ l: "A · " + la, v: angka(a), c: "var(--uts)" }, { l: "B · " + lb, v: angka(b), c: "var(--uas)" },
              { l: "Selisih B − A", v: `${d > 0 ? "+" : ""}${d}${a ? ` (${d > 0 ? "+" : ""}${Math.round((d / a) * 100)}%)` : ""}`, tebal: true }]),
              () => { list.classList.add("fokus"); row.classList.add("on"); }, () => { list.classList.remove("fokus"); row.classList.remove("on"); });
            list.append(row);
          });
          return list;
        })())));
    }
    isi();
    wrap.append(sectionHead("Perbandingan ujian"), tren, h("div", { style: { "margin-top": "16px" } }, kartu));
    return wrap;
  }

  /* ---------- beranda mahasiswa */
  async function berandaMahasiswa() {
    memuat("Memuat…");
    let rows, aduan = [], asp = [], tr = [];
    try {
      [rows, aduan, asp, tr] = await Promise.all([pelanggaran(), q(S().rpc("aduan_saya")), q(S().rpc("aspirasi_saya")), q(S().rpc("transparansi_saya"))]);
    } catch (e) { return halamanError("Tidak dapat memuat data", pesanError(e)); }
    if (mode === "mahasiswa") { aduan = []; asp = []; tr = []; }
    const sapaan = (me.nama || "").split(" ")[0] || "Anda";
    const head = hero(`Halo, ${sapaan}`, "Laporkan pelanggaran etika secara aman, sampaikan aspirasi untuk Departemen Teknik Geodesi, dan ajukan transparansi nilai mata kuliah.",
      [h("a", { class: "btn btn-gold", href: "#/aduan" }, svg(IKON.tameng, 16), "Buat aduan"),
        h("a", { class: "btn btn-outline", href: "#/aspirasi" }, svg(IKON.pesan, 16), "Sampaikan aspirasi"),
        h("a", { class: "btn btn-outline", href: "#/transparansi" }, svg(IKON.nilai, 16), "Transparansi nilai")],
      [me.mahasiswa ? h("span", { class: "badge", text: `${me.mahasiswa.nim}` }) : null,
        h("span", { class: "badge " + (D.masa && D.masa.buka ? "gold" : ""), text: D.masa && D.masa.buka ? `Masa transparansi dibuka · ${D.masa.semester} ${taLabel(D.masa.tahun_akademik)}` : "Masa transparansi ditutup" })]);
    const stats = h("div", { class: "stats" },
      h("div", { class: "stat " + (rows.length ? "warn" : "ok"), style: { "--accent": rows.length ? "var(--amber-600)" : "var(--green-600)" } }, h("b", { text: String(rows.length) }), h("span", { text: "Catatan pelanggaran saya" })),
      h("a", { class: "stat", href: "#/aduan/saya", style: { "text-decoration": "none" } }, h("b", { text: String(aduan.length) }), h("span", { text: "Aduan saya" }), h("small", { text: `${aduan.filter((a) => a.status === "masuk").length} menunggu verifikasi` })),
      h("a", { class: "stat", href: "#/aspirasi/saya", style: { "text-decoration": "none" } }, h("b", { text: String(asp.length) }), h("span", { text: "Aspirasi saya" }), h("small", { text: `${asp.filter((a) => a.tanggapan).length} sudah ditanggapi` })),
      h("a", { class: "stat", href: "#/transparansi/pantau", style: { "text-decoration": "none" } }, h("b", { text: String(tr.filter((t) => t.status === "diajukan").length) }), h("span", { text: "Transparansi menunggu" }), h("small", { text: `${tr.filter((t) => t.status === "dikonfirmasi").length} hasil tersedia` })));
    const tabel = rows.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
      h("thead", null, h("tr", null, ["Tanggal", "Jenis", "Sesi", "Mata kuliah", "Keterangan"].map((t) => h("th", { text: t })))),
      h("tbody", null, rows.map((r) => h("tr", null, h("td", { class: "nowrap", text: tglIndo(r.tanggal, true) }), h("td", null, jenisBadge(r.jenis)),
        h("td", null, sesiBadge(r)), h("td", { text: r.mata_kuliah || "—" }), h("td", { class: "ket", text: r.keterangan || "—" }))))))
      : h("div", { class: "empty ok" }, h("b", { text: "Bagus! Anda tidak memiliki catatan pelanggaran." }), h("p", { class: "small", style: { "margin-top": "4px" }, text: "Tetap jaga integritas: datang tepat waktu dan bawa kartu ujian." }));
    tampil(head, stats, sectionHead("Pelanggaran saya"), tabel,
      h("div", { class: "notice info", style: { "margin-top": "18px" } }, svg(IKON.tameng, 18),
        h("span", { text: "Catatan pelanggaran dicatat oleh admin departemen (mis. keterlambatan ujian, tidak membawa kartu ujian) atau berasal dari aduan yang telah diverifikasi. Bila ada catatan yang keliru, hubungi admin akademik departemen." })));
  }

  /* ================================================================ DATA PELANGGARAN */
  const FD = { cari: "", dari: "", sampai: "", jenis: "", sesi: "", angkatan: "", urut: "baru" };
  const pgData = { page: 1, size: 20 };
  async function dataPelanggaran() {
    renderNav("data");
    if (!pmt()) { location.hash = "#/"; return; }
    memuat("Memuat data pelanggaran…");
    let rowsAll;
    try { rowsAll = await pelanggaran(); } catch (e) { return halamanError("Tidak dapat memuat data", pesanError(e)); }
    const sesiAda = Array.from(new Set(rowsAll.map((r) => r._sesi).filter(Boolean))).sort().reverse();
    const angkatanOps = Array.from(new Set(rowsAll.map((r) => r.angkatan).filter(Boolean))).sort().reverse();
    const hasilBox = h("div");
    const cocok = (r) => (!FD.cari || r._cari.includes(FD.cari.toLowerCase())) && (!FD.dari || r.tanggal >= FD.dari) && (!FD.sampai || r.tanggal <= FD.sampai)
      && (!FD.jenis || r.jenis === FD.jenis) && (!FD.angkatan || String(r.angkatan) === FD.angkatan)
      && (!FD.sesi || (FD.sesi === "-" ? !r._sesi : r._sesi === FD.sesi));
    const urutkan = (xs) => xs.sort(FD.urut === "lama" ? (a, b) => a.tanggal.localeCompare(b.tanggal) : FD.urut === "nama" ? (a, b) => String(a.nama).localeCompare(String(b.nama)) || b.tanggal.localeCompare(a.tanggal)
      : (a, b) => b.tanggal.localeCompare(a.tanggal) || String(b.created_at).localeCompare(String(a.created_at)));
    function isi() {
      const rows = urutkan(rowsAll.filter(cocok));
      const kolomAksi = adm();
      hasilBox.replaceChildren(
        rows.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Tanggal", "Mahasiswa", "Angk.", "Jenis", "Sesi", "Mata kuliah", "Keterangan", "Bukti", kolomAksi ? "" : null].filter((x) => x !== null).map((t) => h("th", { text: t })))),
          h("tbody", null, potong(rows, pgData).map((r) => h("tr", null,
            h("td", { class: "nowrap", text: tglIndo(r.tanggal, true) }),
            h("td", { class: "cell-mhs" }, h("a", { href: "#", text: r.nama, style: { "font-weight": "700" }, on: { click: (e) => { e.preventDefault(); detailMahasiswa(r.mahasiswa_id); } } }), h("span", { class: "nim", text: " " + (r.nim || "") })),
            h("td", { text: r.angkatan || "—" }), h("td", null, jenisBadge(r.jenis)), h("td", null, sesiBadge(r)),
            h("td", { text: r.mata_kuliah || "—" }), h("td", { class: "ket" }, r.keterangan || "—", r.sumber === "aduan" ? h("span", { class: "cell-sub", text: "dari aduan terverifikasi" }) : null),
            h("td", null, urlAman(r.bukti_url) ? h("a", { href: urlAman(r.bukti_url), target: "_blank", rel: "noopener noreferrer" }, "Bukti ", svg(IKON.buka, 12)) : h("span", { class: "muted", text: "—" })),
            kolomAksi ? h("td", null, h("div", { class: "row-actions" },
              h("button", { class: "ibtn", type: "button", title: "Ubah", "aria-label": "Ubah", on: { click: () => formUbahPelanggaran(r) } }, svg(IKON.pena, 15)),
              h("button", { class: "ibtn danger", type: "button", title: "Hapus", "aria-label": "Hapus", on: { click: () => hapusPelanggaran(r) } }, svg(IKON.hapus, 15)))) : null)))))
          : h("div", { class: "empty", text: "Tidak ada data yang cocok dengan filter." }),
        pager(rows.length, pgData, isi));
      $("#jmlData") && ($("#jmlData").textContent = `${angka(rows.length)} dari ${angka(rowsAll.length)} catatan`);
    }
    const ulang = () => { pgData.page = 1; isi(); };
    const unduh = () => {
      const rows = urutkan(rowsAll.filter(cocok));
      unduhCsv(`pelanggaran-dtgd-${hariIni()}.csv`, [["Tanggal", "NIM", "Nama", "Angkatan", "Jenis", "Ujian", "Semester", "Tahun akademik", "Mata kuliah", "Keterangan", "Bukti", "Sumber"].map(csvEsc).join(","),
        ...rows.map((r) => [r.tanggal, r.nim, r.nama, r.angkatan, jenisLabel(r.jenis), r.ujian, r.semester, r.tahun_akademik ? taLabel(r.tahun_akademik) : "", r.mata_kuliah, r.keterangan, r.bukti_url, r.sumber].map(csvEsc).join(","))]);
    };
    tampil(pageHead("Lapor Geodesi", "Data Pelanggaran", "Seluruh catatan pelanggaran mahasiswa. Klik nama untuk melihat riwayat mahasiswa.",
        h("button", { class: "btn btn-outline", type: "button", on: { click: unduh } }, svg(IKON.unduh, 16), "Unduh CSV"),
        adm() ? h("a", { class: "btn btn-primary", href: "#/ujian" }, svg(IKON.tambah, 16), "Input pelanggaran ujian") : null),
      h("div", { class: "filters" },
        h("div", { class: "field grow" }, h("label", { text: "Cari nama / NIM" }), h("input", { class: "input", type: "search", value: FD.cari, placeholder: "mis. 505441 atau nama", on: { input: debounce((e) => { FD.cari = e.target.value.trim(); ulang(); }, 200) } })),
        h("div", { class: "field" }, h("label", { text: "Dari tanggal" }), h("input", { class: "input", type: "date", value: FD.dari, on: { change: (e) => { FD.dari = e.target.value; ulang(); } } })),
        h("div", { class: "field" }, h("label", { text: "Sampai tanggal" }), h("input", { class: "input", type: "date", value: FD.sampai, on: { change: (e) => { FD.sampai = e.target.value; ulang(); } } })),
        fSel("Jenis", [["", "Semua jenis"], ...D.jenis.map((j) => [j.kode, j.label])], FD.jenis, (v) => { FD.jenis = v; ulang(); }),
        fSel("Sesi ujian", [["", "Semua sesi"], ["-", "Di luar ujian"], ...sesiAda.map((k) => [k, sesiLabel(sesiDariKey(k))])], FD.sesi, (v) => { FD.sesi = v; ulang(); }),
        fSel("Angkatan", [["", "Semua"], ...angkatanOps.map((a) => [String(a), String(a)])], FD.angkatan, (v) => { FD.angkatan = v; ulang(); }),
        fSel("Urutkan", [["baru", "Terbaru"], ["lama", "Terlama"], ["nama", "Nama"]], FD.urut, (v) => { FD.urut = v; ulang(); }),
        h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Reset", on: { click: () => { Object.assign(FD, { cari: "", dari: "", sampai: "", jenis: "", sesi: "", angkatan: "", urut: "baru" }); dataPelanggaran(); } } })),
      h("p", { class: "muted small", id: "jmlData", style: { margin: "-8px 0 10px" } }), hasilBox);
    isi();
  }

  function detailMahasiswa(id) {
    const rows = (D.pel || []).filter((r) => r.mahasiswa_id === id).sort((a, b) => b.tanggal.localeCompare(a.tanggal));
    if (!rows.length) return;
    const r0 = rows[0];
    const perJenis = {};
    rows.forEach((r) => { perJenis[r.jenis] = (perJenis[r.jenis] || 0) + 1; });
    bukaBesar(r0.nama, `${r0.nim} · angkatan ${r0.angkatan || "—"}`, h("div", null,
      h("div", { class: "actions", style: { margin: "4px 0 14px" } }, h("span", { class: "badge warn", text: `${rows.length} pelanggaran` }),
        Object.entries(perJenis).map(([k, n]) => h("span", { class: "badge dim" }, h("i", { class: "jenis-dot", style: { background: jenisWarna(k) } }), `${jenisLabel(k)} ${n}`))),
      h("div", { class: "table-wrap", style: { "box-shadow": "none" } }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Tanggal", "Jenis", "Sesi", "Keterangan", "Dicatat oleh"].map((t) => h("th", { text: t })))),
        h("tbody", null, rows.map((r) => h("tr", null, h("td", { class: "nowrap", text: tglIndo(r.tanggal, true) }), h("td", null, jenisBadge(r.jenis)), h("td", null, sesiBadge(r)),
          h("td", { class: "ket" }, r.keterangan || "—", r.mata_kuliah ? h("span", { class: "cell-sub", text: r.mata_kuliah }) : null),
          h("td", { class: "small", text: r.sumber === "impor" ? "Data lama (spreadsheet)" : r.sumber === "aduan" ? `Aduan · ${r.dicatat_oleh || "admin"}` : (r.dicatat_oleh || "—") }))))))));
  }

  /* ---------- isian sesi ujian (dipakai di beberapa formulir) */
  function isianSesi(st, { wajib = false, onUbah } = {}) {
    const taOps = [];
    for (let t = KINI.ta + 1; t >= 2020; t--) taOps.push([String(t), taLabel(t)]);
    const box = h("div", { class: "form-grid" });
    const ubah = () => { if (onUbah) onUbah(); };
    const render = () => {
      box.replaceChildren(
        wajib ? null : h("label", { class: "cek span-all" }, h("input", { type: "checkbox", checked: !!st.ujian, on: { change: (e) => {
          if (e.target.checked) Object.assign(st, { ujian: st._u || "UTS", semester: st._s || KINI.semester, tahun_akademik: st._t || KINI.ta });
          else Object.assign(st, { _u: st.ujian, _s: st.semester, _t: st.tahun_akademik, ujian: null, semester: null, tahun_akademik: null });
          render(); ubah(); } } }), h("span", { text: "Terjadi saat ujian (UTS/UAS)" })),
        st.ujian ? fSel("Ujian", [["UTS", "UTS"], ["UAS", "UAS"]], st.ujian, (v) => { st.ujian = v; ubah(); }) : null,
        st.ujian ? fSel("Semester", [["Gasal", "Gasal"], ["Genap", "Genap"]], st.semester, (v) => { st.semester = v; ubah(); }) : null,
        st.ujian ? fSel("Tahun akademik", taOps, String(st.tahun_akademik), (v) => { st.tahun_akademik = Number(v); ubah(); }) : null);
    };
    render();
    return box;
  }

  function formUbahPelanggaran(r) {
    const st = { ujian: r.ujian, semester: r.semester, tahun_akademik: r.tahun_akademik };
    let mhsSel = { orang_id: r.mahasiswa_id, nim: r.nim, nama: r.nama, angkatan: r.angkatan };
    const boxMhs = h("div");
    const renderMhs = () => boxMhs.replaceChildren(mhsSel ? kotakMhs(mhsSel, () => { mhsSel = null; renderMhs(); })
      : cariMahasiswa((m) => { mhsSel = m; renderMhs(); }).el);
    renderMhs();
    const inTgl = h("input", { class: "input", type: "date", value: r.tanggal, max: hariIni(), required: true });
    const inJenis = h("select", { class: "input" }, D.jenis.map((j) => h("option", { value: j.kode, selected: j.kode === r.jenis, text: j.label })));
    const semMk = semDariRow(r);
    const inMk = h("input", { class: "input", value: r.mata_kuliah || "", list: "dlMk-" + semMk, maxlength: 200 });
    const inKet = h("textarea", { class: "input", rows: 3, maxlength: 1000, value: r.keterangan || "" });
    const inBukti = h("input", { class: "input", type: "url", value: r.bukti_url || "", placeholder: "https://…" });
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan perubahan");
    const { tutup } = bukaBesar("Ubah pelanggaran", "Admin", h("div", { class: "form-grid" },
      h("div", { class: "field span-all" }, h("label", { text: "Mahasiswa" }), boxMhs),
      h("div", { class: "field" }, h("label", { text: "Tanggal" }), inTgl),
      h("div", { class: "field" }, h("label", { text: "Jenis" }), inJenis),
      h("div", { class: "span-all" }, isianSesi(st)),
      h("div", { class: "field span-all" }, h("label", { text: "Mata kuliah (opsional)" }), inMk, dlMk(semMk)),
      h("div", { class: "field span-all" }, h("label", { text: "Keterangan" }), inKet),
      h("div", { class: "field span-all" }, h("label", { text: "Tautan bukti (opsional)" }), inBukti)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = () => sibuk(btn, async () => {
      if (!mhsSel) return toast("Pilih mahasiswa.", "bad");
      try {
        await q(S().rpc("ubah_pelanggaran", { p_id: r.id, p: { mahasiswa_id: mhsSel.orang_id, tanggal: inTgl.value, jenis: inJenis.value, ujian: st.ujian, semester: st.semester,
          tahun_akademik: st.tahun_akademik, mata_kuliah: inMk.value, keterangan: inKet.value, bukti_url: inBukti.value } }));
        tutup(true); toast("Perubahan disimpan.", "ok");
        await pelanggaran(true); route();
      } catch (e) { toast(pesanError(e), "bad"); }
    });
  }
  async function hapusPelanggaran(r) {
    if (!(await dialog({ title: "Hapus catatan pelanggaran?", body: `${r.nama} (${r.nim}) · ${jenisLabel(r.jenis)} · ${tglIndo(r.tanggal)}`, ok: "Hapus", danger: true,
      catatan: "Gunakan hanya untuk catatan yang keliru/tidak valid. Penghapusan tercatat di log audit." }))) return;
    try { await q(S().rpc("hapus_pelanggaran", { p_id: r.id })); toast("Catatan dihapus.", "ok"); await pelanggaran(true); route(); }
    catch (e) { toast(pesanError(e), "bad"); }
  }
  /** Datalist saran MK (SIPORTO, semester `sem`) untuk isian mata kuliah bebas; diisi asinkron. */
  function dlMk(sem) {
    const dl = h("datalist", { id: "dlMk-" + sem });
    mkSemester(sem).then((x) => dl.replaceChildren(...(x.mk || []).map((m) => h("option", { value: m.nama, label: `${m.kode} · ${m.jenjang}` })))).catch(() => {});
    return dl;
  }
  const semDariRow = (r) => (r.ujian ? kodeSemester(r.semester, r.tahun_akademik) : (() => { const x = semesterDari(r.tanggal || r.tanggal_kejadian); return kodeSemester(x.semester, x.ta); })());

  /* ================================================================ PELANGGARAN UJIAN (input batch, admin) */
  const KUNCI_DRAF = "lapor.draft.ujian";
  let UJ = null;
  let nBaris = 0;
  const barisBaru = (tgl) => ({ key: ++nBaris, tanggal: tgl, mhs: null, jenis: "terlambat_ujian", mk: "", ket: "" });
  function muatDraf() {
    const d = bacaLokal(KUNCI_DRAF);
    if (d && d.sesi && Array.isArray(d.baris)) {
      UJ = d; UJ.baris.forEach((b) => { b.key = ++nBaris; });
      if (!UJ.baris.length) UJ.baris.push(barisBaru(UJ.tanggal));
      return;
    }
    UJ = { sesi: { ujian: "UTS", semester: KINI.semester, tahun_akademik: KINI.ta }, tanggal: hariIni(), baris: [] };
    // tebak UTS/UAS dari bulan: Gasal (Agu–Jan): Okt UTS, Des/Jan UAS; Genap (Feb–Jul): Apr UTS, Jun/Jul UAS
    const m = Number(hariIni().slice(5, 7));
    UJ.sesi.ujian = [12, 1, 5, 6, 7].includes(m) ? "UAS" : "UTS";
    UJ.baris.push(barisBaru(UJ.tanggal));
  }
  const simpanDraf = debounce(() => simpanLokal(KUNCI_DRAF, { sesi: UJ.sesi, tanggal: UJ.tanggal, baris: UJ.baris.filter((b) => b.mhs || b.ket || b.mk) }), 300);

  async function pelanggaranUjian() {
    renderNav("ujian");
    if (!adm()) { location.hash = "#/"; return; }
    memuat("Memuat…");
    try { await pelanggaran(); } catch (e) { return halamanError("Tidak dapat memuat data", pesanError(e)); }
    if (!UJ) muatDraf();
    const taOps = [];
    for (let t = KINI.ta + 1; t >= 2020; t--) taOps.push([String(t), taLabel(t)]);
    const jenisUjian = D.jenis.filter((j) => j.aktif && j.kategori === "ujian");
    const labelSesi = h("span", { class: "sesi-label" });
    const tercatat = h("div");
    const tabel = h("tbody");
    const info = h("span", { class: "muted" });
    const setLabel = () => { labelSesi.textContent = `Sesi: ${UJ.sesi.ujian} ${UJ.sesi.semester} ${taLabel(UJ.sesi.tahun_akademik)}`; };

    const kartuSesi = h("div", { class: "card" }, h("h2", { text: "1 · Sesi ujian" }),
      h("p", { class: "sub", text: "Berlaku untuk semua baris yang disimpan sekaligus. Tanggal per baris boleh berbeda (ujian berlangsung beberapa hari)." }),
      h("div", { class: "sesi-card" },
        h("div", { class: "field" }, h("label", { text: "Ujian" }), h("div", { class: "seg" }, ["UTS", "UAS"].map((u) => h("button", { type: "button", class: UJ.sesi.ujian === u ? "active" : null, text: u,
          on: { click: () => { UJ.sesi.ujian = u; simpanDraf(); pelanggaranUjian(); } } })))),
        fSel("Semester", [["Gasal", "Gasal"], ["Genap", "Genap"]], UJ.sesi.semester, (v) => { UJ.sesi.semester = v; simpanDraf(); pelanggaranUjian(); }),
        fSel("Tahun akademik", taOps, String(UJ.sesi.tahun_akademik), (v) => { UJ.sesi.tahun_akademik = Number(v); simpanDraf(); pelanggaranUjian(); }),
        h("div", { class: "field" }, h("label", { text: "Tanggal bawaan baris baru" }), h("input", { class: "input", type: "date", value: UJ.tanggal, max: hariIni(),
          on: { change: (e) => { UJ.tanggal = e.target.value || hariIni(); UJ.baris.forEach((b) => { if (!b.mhs) b.tanggal = UJ.tanggal; }); simpanDraf(); renderBaris(); } } })),
        labelSesi));
    setLabel();

    function renderBaris() {
      tabel.replaceChildren(...UJ.baris.map((b, i) => {
        const cellMhs = b.mhs ? kotakMhs(b.mhs, () => { b.mhs = null; simpanDraf(); renderBaris(); })
          : cariMahasiswa((m) => { b.mhs = m; simpanDraf(); renderBaris(); if (i === UJ.baris.length - 1) tambah(); }).el;
        const dup = b.mhs && (D.pel || []).some((r) => r.mahasiswa_id === b.mhs.orang_id && r.tanggal === b.tanggal && r.jenis === b.jenis);
        const dupBatch = b.mhs && UJ.baris.some((x) => x !== b && x.mhs && x.mhs.orang_id === b.mhs.orang_id && x.tanggal === b.tanggal && x.jenis === b.jenis);
        return h("tr", { dataset: { key: String(b.key) } },
          h("td", { class: "no", text: String(i + 1) }),
          h("td", { style: { width: "150px" } }, h("input", { class: "input", type: "date", value: b.tanggal, max: hariIni(), "aria-label": `Tanggal baris ${i + 1}`,
            on: { change: (e) => { b.tanggal = e.target.value; simpanDraf(); renderBaris(); } } })),
          h("td", { style: { "min-width": "240px" } }, cellMhs,
            dup ? h("small", { class: "cell-sub", style: { color: "var(--amber-600)" }, text: "⚠ Sudah tercatat: jenis & tanggal sama." }) : null,
            dupBatch ? h("small", { class: "cell-sub", style: { color: "var(--amber-600)" }, text: "⚠ Duplikat di daftar ini." }) : null),
          h("td", { style: { width: "220px" } }, h("select", { class: "input", "aria-label": `Jenis baris ${i + 1}`, on: { change: (e) => { b.jenis = e.target.value; simpanDraf(); renderBaris(); } } },
            jenisUjian.map((j) => h("option", { value: j.kode, selected: j.kode === b.jenis, text: j.label })))),
          h("td", { style: { width: "200px" } }, h("input", { class: "input", list: "dlMk-" + kodeSemester(UJ.sesi.semester, UJ.sesi.tahun_akademik), value: b.mk, maxlength: 200, placeholder: "opsional", "aria-label": `Mata kuliah baris ${i + 1}`,
            on: { input: (e) => { b.mk = e.target.value; simpanDraf(); } } })),
          h("td", null, h("input", { class: "input", value: b.ket, maxlength: 1000, placeholder: "mis. terlambat 15 menit, macet", "aria-label": `Keterangan baris ${i + 1}`,
            on: { input: (e) => { b.ket = e.target.value; simpanDraf(); } } })),
          h("td", { style: { width: "44px" } }, h("button", { class: "ibtn danger", type: "button", title: "Hapus baris", "aria-label": `Hapus baris ${i + 1}`,
            on: { click: () => { UJ.baris = UJ.baris.filter((x) => x !== b); if (!UJ.baris.length) UJ.baris.push(barisBaru(UJ.tanggal)); simpanDraf(); renderBaris(); } } }, svg(IKON.hapus, 15))));
      }));
      const siap = UJ.baris.filter((b) => b.mhs).length;
      info.textContent = `${siap} baris siap disimpan${UJ.baris.length - siap ? ` · ${UJ.baris.length - siap} baris belum memilih mahasiswa (diabaikan)` : ""}`;
    }
    function tambah() { UJ.baris.push(barisBaru(UJ.tanggal)); renderBaris(); setTimeout(() => { const x = tabel.querySelector("tr:last-child input[type=search]"); if (x) x.focus(); }, 30); }

    async function tempel() {
      const ta = h("textarea", { class: "input", rows: 8, placeholder: "Satu NIU atau NIM per baris, mis.\n505441\n22/505334/TK/55290" });
      const hasil = h("div");
      const btn = h("button", { class: "btn btn-primary", type: "button", text: "Cocokkan & tambahkan" });
      const { tutup } = bukaBesar("Tempel daftar NIU / NIM", "Pelanggaran ujian", h("div", null,
        h("p", { class: "muted small", style: { "margin-bottom": "8px" }, text: "Salin kolom NIU/NIM dari daftar hadir/berita acara ujian (Excel), tempel di sini. Mahasiswa yang dikenali ditambahkan sebagai baris baru dengan jenis & tanggal bawaan." }),
        ta, hasil), [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => tutup(true) } }), btn]);
      btn.onclick = () => sibuk(btn, async () => {
        const kunci = Array.from(new Set(ta.value.split(/[\s,;]+/).map((x) => x.trim()).filter((x) => /^\d{6}$|^\d{2}\/\d{6}\/[A-Z]{2,4}\/\d{5}$/.test(x))));
        if (!kunci.length) return toast("Tidak ada NIU (6 digit) atau NIM yang dikenali.", "bad");
        try {
          const rows = await q(S().rpc("cocokkan_mahasiswa", { p_kunci: kunci }));
          const ok = rows.filter((r) => r.orang_id), gagal = rows.filter((r) => !r.orang_id).map((r) => r.kunci);
          UJ.baris = UJ.baris.filter((b) => b.mhs || b.ket || b.mk);
          ok.forEach((m) => { const b = barisBaru(UJ.tanggal); b.mhs = { orang_id: m.orang_id, nim: m.nim, nama: m.nama, angkatan: m.angkatan }; UJ.baris.push(b); });
          UJ.baris.push(barisBaru(UJ.tanggal));
          simpanDraf(); renderBaris();
          hasil.replaceChildren(h("div", { class: "notice " + (gagal.length ? "warn" : "ok"), style: { "margin-top": "12px" } },
            h("span", null, `${ok.length} mahasiswa ditambahkan.`, gagal.length ? ` Tidak dikenali (${gagal.length}): ${gagal.join(", ")}` : "")));
          if (!gagal.length) { tutup(true); toast(`${ok.length} baris ditambahkan.`, "ok"); }
        } catch (e) { toast(pesanError(e), "bad"); }
      }, "Mencocokkan…");
    }

    const btnSimpan = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan semua");
    btnSimpan.onclick = async () => {
      const siap = UJ.baris.filter((b) => b.mhs);
      if (!siap.length) return toast("Belum ada baris dengan mahasiswa terpilih.", "bad");
      const kosongTgl = siap.find((b) => !b.tanggal);
      if (kosongTgl) return toast("Ada baris tanpa tanggal.", "bad");
      const nDup = siap.filter((b) => (D.pel || []).some((r) => r.mahasiswa_id === b.mhs.orang_id && r.tanggal === b.tanggal && r.jenis === b.jenis)).length;
      if (!(await dialog({ title: `Simpan ${siap.length} pelanggaran?`, body: `${UJ.sesi.ujian} ${UJ.sesi.semester} ${taLabel(UJ.sesi.tahun_akademik)} · ${siap.length} mahasiswa.`, ok: "Simpan",
        catatan: nDup ? `${nDup} baris tampaknya sudah pernah dicatat (mahasiswa, tanggal & jenis sama). Periksa kembali agar tidak ganda.` : null }))) return;
      await sibuk(btnSimpan, async () => {
        try {
          const n = await q(S().rpc("simpan_pelanggaran_batch", { p: { ...UJ.sesi, baris: siap.map((b) => ({ tanggal: b.tanggal, mahasiswa_id: b.mhs.orang_id, jenis: b.jenis, mata_kuliah: b.mk, keterangan: b.ket })) } }));
          toast(`${n} pelanggaran tersimpan.`, "ok");
          UJ.baris = [barisBaru(UJ.tanggal)];
          simpanLokal(KUNCI_DRAF, null);
          await pelanggaran(true);
          pelanggaranUjian();
        } catch (e) { toast(pesanError(e), "bad"); }
      });
    };

    function renderTercatat() {
      const k = sesiKey(UJ.sesi);
      const rows = (D.pel || []).filter((r) => r._sesi === k).sort((a, b) => String(b.created_at).localeCompare(String(a.created_at)));
      const perJ = {};
      rows.forEach((r) => { perJ[r.jenis] = (perJ[r.jenis] || 0) + 1; });
      const pg = { page: 1, size: 20 };
      const box = h("div");
      const isi = () => box.replaceChildren(h("div", { class: "table-wrap", style: { "box-shadow": "none" } }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Tanggal", "Mahasiswa", "Jenis", "Mata kuliah", "Keterangan", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, potong(rows, pg).map((r) => h("tr", null, h("td", { class: "nowrap", text: tglIndo(r.tanggal, true) }),
          h("td", { class: "cell-mhs" }, h("b", { text: r.nama }), h("span", { class: "nim", text: r.nim })), h("td", null, jenisBadge(r.jenis)),
          h("td", { text: r.mata_kuliah || "—" }), h("td", { class: "ket", text: r.keterangan || "—" }),
          h("td", null, h("div", { class: "row-actions" },
            h("button", { class: "ibtn", type: "button", title: "Ubah", "aria-label": "Ubah", on: { click: () => formUbahPelanggaran(r) } }, svg(IKON.pena, 15)),
            h("button", { class: "ibtn danger", type: "button", title: "Hapus", "aria-label": "Hapus", on: { click: () => hapusPelanggaran(r) } }, svg(IKON.hapus, 15))))))))),
        pager(rows.length, pg, isi));
      if (rows.length) isi();
      tercatat.replaceChildren(h("div", { class: "card" }, h("h2", null, `Tercatat di ${UJ.sesi.ujian} ${UJ.sesi.semester} ${taLabel(UJ.sesi.tahun_akademik)} `, h("span", { class: "muted", text: `· ${rows.length} catatan` })),
        rows.length ? h("div", { class: "actions", style: { "margin-bottom": "12px" } }, Object.entries(perJ).map(([j, n]) => h("span", { class: "badge dim" }, h("i", { class: "jenis-dot", style: { background: jenisWarna(j) } }), `${jenisLabel(j)} ${n}`))) : null,
        rows.length ? box : h("div", { class: "empty ok", text: "Belum ada pelanggaran tercatat pada sesi ini." })));
    }

    tampil(pageHead("Admin · input batch", "Pelanggaran Ujian", "Catat keterlambatan, kartu ujian tertinggal, atau kecurangan saat UTS/UAS untuk banyak mahasiswa sekaligus. Isian tersimpan sementara di perangkat ini sampai disimpan."),
      kartuSesi,
      h("div", { class: "card" }, h("h2", { text: "2 · Daftar pelanggaran" }),
        h("p", { class: "sub", text: "Ketik NIM/NIU/nama lalu pilih. Baris kosong baru otomatis muncul setelah memilih mahasiswa di baris terakhir." }),
        h("div", { class: "batch-wrap" }, h("table", { class: "batch" },
          h("thead", null, h("tr", null, ["#", "Tanggal", "Mahasiswa", "Jenis", "Mata kuliah", "Keterangan", ""].map((t) => h("th", { text: t })))), tabel)),
        dlMk(kodeSemester(UJ.sesi.semester, UJ.sesi.tahun_akademik)),
        h("div", { class: "actions", style: { "margin-top": "12px" } },
          h("button", { class: "btn btn-outline", type: "button", on: { click: tambah } }, svg(IKON.tambah, 16), "Tambah baris kosong"),
          h("button", { class: "btn btn-outline", type: "button", on: { click: tempel } }, svg(IKON.tempel, 16), "Tempel daftar NIU/NIM"),
          h("button", { class: "btn btn-ghost", type: "button", text: "Kosongkan", on: { click: async () => {
            if (UJ.baris.some((b) => b.mhs) && !(await dialog({ title: "Kosongkan semua baris?", ok: "Kosongkan", danger: true }))) return;
            UJ.baris = [barisBaru(UJ.tanggal)]; simpanLokal(KUNCI_DRAF, null); renderBaris(); } } }))),
      h("div", { class: "savebar" }, info, btnSimpan),
      h("div", { style: { "margin-top": "18px" } }, tercatat));
    renderBaris();
    renderTercatat();
  }

  /* ================================================================ ADUAN */
  async function halamanAduan(sub) {
    renderNav("aduan");
    const t = sub === "saya" ? "saya" : sub === "verifikasi" && adm() ? "verifikasi" : "buat";
    const nMasuk = D.aduanMasuk ? D.aduanMasuk.filter((x) => x.status === "masuk").length : 0;
    const tab = tabs([["#/aduan", "Buat aduan", "buat"], ["#/aduan/saya", "Aduan saya", "saya"], adm() ? ["#/aduan/verifikasi", "Verifikasi", "verifikasi", nMasuk || null] : null], t);
    const head = pageHead("Whistleblower", "Aduan Pelanggaran", "Laporkan pelanggaran etika mahasiswa. Aduan diverifikasi admin sebelum dicatat sebagai pelanggaran.");
    if (t === "buat") return tampil(head, tab, formAduan());
    memuat();
    try {
      if (t === "saya") {
        const rows = mode === "mahasiswa" ? [] : await q(S().rpc("aduan_saya"));
        return tampil(head, tab, rows.length ? h("div", { class: "list" }, rows.map((a) => kartuAduan(a, false)))
          : h("div", { class: "empty", text: "Anda belum pernah mengirim aduan." }));
      }
      D.aduanMasuk = await q(S().rpc("aduan_masuk"));
      renderNav("aduan");
      return tampil(head, tabs([["#/aduan", "Buat aduan", "buat"], ["#/aduan/saya", "Aduan saya", "saya"], ["#/aduan/verifikasi", "Verifikasi", "verifikasi", D.aduanMasuk.filter((x) => x.status === "masuk").length || null]], t), verifikasiAduan());
    } catch (e) { halamanError("Tidak dapat memuat aduan", pesanError(e)); }
  }
  function formAduan() {
    let terlapor = null;
    const st = { ujian: null, semester: null, tahun_akademik: null };
    const boxMhs = h("div");
    const renderMhs = () => boxMhs.replaceChildren(terlapor ? kotakMhs(terlapor, () => { terlapor = null; renderMhs(); }) : cariMahasiswa((m) => { terlapor = m; renderMhs(); }).el);
    renderMhs();
    const inTgl = h("input", { class: "input", type: "date", value: hariIni(), max: hariIni(), required: true });
    const boxSesi = h("div", { class: "span-all" });
    const inJenis = h("select", { class: "input", required: true, on: { change: () => {
      const j = D.jmap[inJenis.value];
      if (j && j.kategori === "ujian" && !st.ujian) Object.assign(st, { ujian: "UTS", semester: KINI.semester, tahun_akademik: KINI.ta });
      boxSesi.replaceChildren(isianSesi(st));
    } } }, h("option", { value: "", text: "Pilih jenis pelanggaran…", disabled: true, selected: true }), D.jenis.filter((j) => j.aktif).map((j) => h("option", { value: j.kode, text: j.label })));
    boxSesi.append(isianSesi(st));
    const inKron = h("textarea", { class: "input", rows: 5, maxlength: 3000, required: true, placeholder: "Ceritakan kronologi kejadian yang Anda lihat atau ketahui: kapan, di mana, apa yang terjadi." });
    const inBukti = h("input", { class: "input", type: "url", required: true, placeholder: "https://drive.google.com/… (foto/video bukti, wajib)" });
    const btn = h("button", { class: "btn btn-primary", type: "submit" }, svg(IKON.tameng, 16), "Kirim aduan");
    const form = h("form", { class: "card", novalidate: true },
      h("div", { class: "notice info privasi" }, svg(IKON.gembok, 20), h("div", null,
        h("b", { text: "Identitas Anda dirahasiakan. " }),
        "Nama Anda tidak ditampilkan kepada siapa pun di aplikasi — termasuk admin yang memverifikasi dan mahasiswa yang diadukan. Identitas hanya tersimpan agar Anda dapat memantau status aduan di tab ",
        h("a", { href: "#/aduan/saya", text: "Aduan saya" }), ". Aduan yang tidak benar dapat ditolak.")),
      h("div", { class: "form-grid" },
        h("div", { class: "field span-all" }, h("label", { text: "Mahasiswa yang diadukan" }), boxMhs),
        h("div", { class: "field" }, h("label", { text: "Tanggal kejadian" }), inTgl),
        h("div", { class: "field" }, h("label", { text: "Jenis pelanggaran" }), inJenis),
        boxSesi,
        h("div", { class: "field span-all" }, h("label", { text: "Kronologi" }), inKron),
        h("div", { class: "field span-all" }, h("label", { text: "Tautan bukti (Google Drive, foto/video)" }), inBukti,
          h("span", { class: "hint", text: "Pastikan tautan dapat dibuka oleh akun @ugm.ac.id (Bagikan → Siapa saja di UGM dengan link)." }))),
      h("div", { class: "actions end", style: { "margin-top": "16px" } }, btn));
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (!terlapor) return toast("Pilih mahasiswa yang diadukan dari daftar.", "bad");
      if (!inJenis.value) return toast("Pilih jenis pelanggaran.", "bad");
      if (!inKron.value.trim()) return toast("Kronologi wajib diisi.", "bad");
      if (!urlAman(inBukti.value)) return toast("Tautan bukti wajib diisi (diawali https://).", "bad");
      if (!(await dialog({ title: "Kirim aduan?", body: `Aduan terhadap ${terlapor.nama} (${terlapor.nim}) akan masuk ke antrean verifikasi admin.`, ok: "Ya, kirim" }))) return;
      await sibuk(btn, async () => {
        try {
          await q(S().rpc("kirim_aduan", { p: { terlapor_id: terlapor.orang_id, tanggal_kejadian: inTgl.value, jenis: inJenis.value, ...st, kronologi: inKron.value, bukti_url: inBukti.value } }));
          toast("Aduan terkirim. Terima kasih — pantau statusnya di Aduan saya.", "ok");
          location.hash = "#/aduan/saya";
        } catch (err) { toast(pesanError(err), "bad"); }
      }, "Mengirim…");
    };
    return form;
  }
  function kartuAduan(a, admin) {
    const t = a.terlapor || {};
    return h("article", { class: "card item s-" + a.status },
      h("div", { class: "item-top" }, h("div", null, h("h3", null, t.nama || "—", " ", h("span", { class: "nim", text: t.nim || "" })),
        h("div", { class: "actions", style: { "margin-top": "6px" } }, jenisBadge(a.jenis), a.ujian ? sesiBadge(a) : null, h("span", { class: "badge dim", text: `Kejadian ${tglIndo(a.tanggal_kejadian, true)}` }))),
        statusBadge(a.status)),
      h("div", { class: "teks", text: a.kronologi }),
      urlAman(a.bukti_url) ? h("a", { href: urlAman(a.bukti_url), target: "_blank", rel: "noopener noreferrer", class: "small" }, "Buka bukti ", svg(IKON.buka, 12)) : null,
      a.catatan_admin ? h("div", { class: "balas" }, h("span", { class: "label", text: "Catatan admin" }), a.catatan_admin) : null,
      h("div", { class: "item-foot" }, h("span", { text: `Dikirim ${tglIndo(a.created_at, true)}${a.diputus_at ? ` · diputus ${tglIndo(a.diputus_at, true)}` : ""}${admin && a.diputus_oleh ? ` oleh ${a.diputus_oleh}` : ""}` }),
        admin && a.status === "masuk" ? h("div", { class: "actions" },
          h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Tolak", on: { click: () => tolakAduan(a) } }),
          h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Terima jadi pelanggaran", on: { click: () => terimaAduan(a) } })) : null));
  }
  const FA = { status: "masuk" };
  function verifikasiAduan() {
    const rows = D.aduanMasuk || [];
    const box = h("div");
    const isi = () => {
      const xs = rows.filter((a) => !FA.status || a.status === FA.status);
      box.replaceChildren(xs.length ? h("div", { class: "list" }, xs.map((a) => kartuAduan(a, true))) : h("div", { class: "empty ok", text: FA.status === "masuk" ? "Tidak ada aduan yang menunggu verifikasi." : "Tidak ada aduan." }));
    };
    const seg = h("div", { class: "seg", role: "group", "aria-label": "Status" }, [["masuk", "Menunggu"], ["diterima", "Diterima"], ["ditolak", "Ditolak"], ["", "Semua"]].map(([k, t]) =>
      h("button", { type: "button", class: FA.status === k ? "active" : null, text: `${t} (${rows.filter((a) => !k || a.status === k).length})`,
        on: { click: (e) => { FA.status = k; seg.querySelectorAll("button").forEach((b) => b.classList.remove("active")); e.currentTarget.classList.add("active"); isi(); } } })));
    isi();
    return h("div", null, h("div", { class: "notice info" }, svg(IKON.gembok, 18), h("span", { text: "Identitas pelapor tidak ditampilkan. Periksa bukti sebelum menerima; aduan yang diterima menjadi catatan pelanggaran (sumber: aduan) dan terlihat oleh mahasiswa yang bersangkutan." })),
      h("div", { style: { "margin-bottom": "14px" } }, seg), box);
  }
  async function tolakAduan(a) {
    const inAlasan = h("textarea", { class: "input", rows: 3, maxlength: 1000, placeholder: "Alasan penolakan (terlihat oleh pelapor)" });
    if (!(await dialog({ title: "Tolak aduan?", body: `${a.terlapor.nama} · ${jenisLabel(a.jenis)}`, ok: "Tolak aduan", danger: true, isi: h("div", { class: "field" }, h("label", { text: "Alasan" }), inAlasan) }))) return;
    try { await q(S().rpc("putuskan_aduan", { p_id: a.id, p_terima: false, p: { catatan_admin: inAlasan.value } })); toast("Aduan ditolak.", "ok"); halamanAduan("verifikasi"); }
    catch (e) { toast(pesanError(e), "bad"); }
  }
  function terimaAduan(a) {
    const st = { ujian: a.ujian, semester: a.semester, tahun_akademik: a.tahun_akademik };
    const inTgl = h("input", { class: "input", type: "date", value: a.tanggal_kejadian, max: hariIni() });
    const inJenis = h("select", { class: "input" }, D.jenis.map((j) => h("option", { value: j.kode, selected: j.kode === a.jenis, text: j.label })));
    const semMk = semDariRow(a);
    const inMk = h("input", { class: "input", list: "dlMk-" + semMk, maxlength: 200, placeholder: "opsional" });
    const inKet = h("textarea", { class: "input", rows: 3, maxlength: 1000, value: a.kronologi.slice(0, 1000) });
    const inCat = h("input", { class: "input", maxlength: 1000, placeholder: "opsional, terlihat oleh pelapor" });
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Terima & catat pelanggaran" });
    const { tutup } = bukaBesar(`Terima aduan: ${a.terlapor.nama}`, a.terlapor.nim, h("div", { class: "form-grid" },
      h("div", { class: "field" }, h("label", { text: "Tanggal" }), inTgl), h("div", { class: "field" }, h("label", { text: "Jenis" }), inJenis),
      h("div", { class: "span-all" }, isianSesi(st)),
      h("div", { class: "field span-all" }, h("label", { text: "Mata kuliah" }), inMk, dlMk(semMk)),
      h("div", { class: "field span-all" }, h("label", { text: "Keterangan pelanggaran (terlihat oleh mahasiswa terlapor)" }), inKet),
      h("div", { class: "field span-all" }, h("label", { text: "Catatan untuk pelapor" }), inCat)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = () => sibuk(btn, async () => {
      try {
        await q(S().rpc("putuskan_aduan", { p_id: a.id, p_terima: true, p: { tanggal: inTgl.value, jenis: inJenis.value, ...st, mata_kuliah: inMk.value, keterangan: inKet.value, catatan_admin: inCat.value } }));
        tutup(true); toast("Aduan diterima dan dicatat sebagai pelanggaran.", "ok");
        D.pel = null; halamanAduan("verifikasi");
      } catch (e) { toast(pesanError(e), "bad"); }
    });
  }

  /* ================================================================ ASPIRASI */
  async function halamanAspirasi(sub) {
    renderNav("aspirasi");
    const t = sub === "saya" ? "saya" : sub === "semua" && pembacaAsp() ? "semua" : "kirim";
    const nBaru = D.aspSemua ? D.aspSemua.filter((x) => x.status === "baru").length : 0;
    const tab = tabs([["#/aspirasi", "Sampaikan aspirasi", "kirim"], ["#/aspirasi/saya", "Aspirasi saya", "saya"], pembacaAsp() ? ["#/aspirasi/semua", "Semua aspirasi", "semua", nBaru || null] : null], t);
    const head = pageHead("Suara civitas", "Aspirasi", "Sampaikan saran, kritik membangun, atau ide untuk kemajuan Departemen Teknik Geodesi.");
    if (t === "kirim") return tampil(head, tab, formAspirasi());
    memuat();
    try {
      if (t === "saya") {
        const rows = mode === "mahasiswa" ? [] : await q(S().rpc("aspirasi_saya"));
        return tampil(head, tab, rows.length ? h("div", { class: "list" }, rows.map((a) => kartuAspirasi(a, false))) : h("div", { class: "empty", text: "Anda belum pernah menyampaikan aspirasi." }));
      }
      D.aspSemua = await q(S().rpc("aspirasi_semua"));
      renderNav("aspirasi");
      return tampil(head, tabs([["#/aspirasi", "Sampaikan aspirasi", "kirim"], ["#/aspirasi/saya", "Aspirasi saya", "saya"], ["#/aspirasi/semua", "Semua aspirasi", "semua", D.aspSemua.filter((x) => x.status === "baru").length || null]], t), daftarAspirasi());
    } catch (e) { halamanError("Tidak dapat memuat aspirasi", pesanError(e)); }
  }
  function formAspirasi() {
    let kat = "";
    const radio = h("div", { class: "radio-row", role: "radiogroup", "aria-label": "Kategori" }, Object.entries(KATEGORI_ASP).map(([k, t]) =>
      h("label", null, h("input", { type: "radio", name: "kat", value: k, on: { change: () => { kat = k; } } }), h("span", { text: t }))));
    const inIsi = h("textarea", { class: "input", rows: 6, maxlength: 4000, placeholder: "Tuliskan saran, kritik membangun, atau ide untuk kemajuan Teknik Geodesi…" });
    const inLink = h("input", { class: "input", type: "url", placeholder: "https://… (opsional: dokumen pendukung/contoh)" });
    const cbAnon = h("input", { type: "checkbox" });
    const btn = h("button", { class: "btn btn-primary", type: "submit" }, svg(IKON.pesan, 16), "Kirim aspirasi");
    const form = h("form", { class: "card", novalidate: true }, h("div", { class: "form-grid" },
      h("div", { class: "field span-all" }, h("label", { text: "Kategori" }), radio),
      h("div", { class: "field span-all" }, h("label", { text: "Isi aspirasi" }), inIsi),
      h("div", { class: "field span-all" }, h("label", { text: "Tautan dokumentasi (opsional)" }), inLink),
      h("label", { class: "cek span-all" }, cbAnon, h("span", null, h("b", { text: "Sembunyikan nama saya dari pembaca. " }),
        h("span", { class: "muted", text: "Admin dan pejabat departemen yang membaca aspirasi tidak akan melihat nama Anda. Nama tetap tersimpan di sistem agar Anda bisa memantau tanggapan." })))),
      h("div", { class: "actions end", style: { "margin-top": "16px" } }, btn));
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (!kat) return toast("Pilih kategori aspirasi.", "bad");
      if (!inIsi.value.trim()) return toast("Isi aspirasi wajib diisi.", "bad");
      if (inLink.value.trim() && !urlAman(inLink.value)) return toast("Tautan harus diawali https://", "bad");
      await sibuk(btn, async () => {
        try {
          await q(S().rpc("kirim_aspirasi", { p: { kategori: kat, isi: inIsi.value, tautan: inLink.value, sembunyikan_nama: cbAnon.checked } }));
          toast("Aspirasi terkirim. Terima kasih atas kepedulian Anda.", "ok");
          location.hash = "#/aspirasi/saya";
        } catch (err) { toast(pesanError(err), "bad"); }
      }, "Mengirim…");
    };
    return form;
  }
  function kartuAspirasi(a, pembaca) {
    const pengirim = pembaca ? (a.pengirim ? `${a.pengirim.nama} · ${a.pengirim.peran}` : "Nama disembunyikan pengirim") : (a.sembunyikan_nama ? "Nama Anda disembunyikan dari pembaca" : null);
    return h("article", { class: "card item s-" + a.status },
      h("div", { class: "item-top" }, h("div", { class: "actions" }, h("span", { class: "badge", text: KATEGORI_ASP[a.kategori] || a.kategori }), pengirim ? h("span", { class: "badge dim", text: pengirim }) : null), statusBadge(a.status)),
      h("div", { class: "teks", text: a.isi }),
      urlAman(a.tautan) ? h("a", { href: urlAman(a.tautan), target: "_blank", rel: "noopener noreferrer", class: "small" }, "Buka tautan ", svg(IKON.buka, 12)) : null,
      a.tanggapan ? h("div", { class: "balas" }, h("span", { class: "label", text: `Tanggapan departemen${pembaca && a.ditanggapi_oleh ? " · " + a.ditanggapi_oleh : ""}` }), a.tanggapan) : null,
      h("div", { class: "item-foot" }, h("span", { text: `Dikirim ${tglIndo(a.created_at, true)}${a.ditanggapi_at ? ` · ditanggapi ${tglIndo(a.ditanggapi_at, true)}` : ""}` }),
        h("div", { class: "actions" },
          !pembaca && a.status === "baru" && !a.tanggapan ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Tarik aspirasi", on: { click: async () => {
            if (!(await dialog({ title: "Tarik aspirasi ini?", ok: "Tarik", danger: true }))) return;
            try { await q(S().rpc("hapus_aspirasi", { p_id: a.id })); toast("Aspirasi ditarik.", "ok"); halamanAspirasi("saya"); } catch (e) { toast(pesanError(e), "bad"); }
          } } }) : null,
          pembaca && adm() ? h("button", { class: "btn btn-sm btn-primary", type: "button", text: a.tanggapan ? "Ubah tanggapan" : "Tanggapi", on: { click: () => tanggapiAspirasi(a) } }) : null)));
  }
  const FAs = { status: "", kategori: "" };
  function daftarAspirasi() {
    const rows = D.aspSemua || [];
    const box = h("div");
    const isi = () => {
      const xs = rows.filter((a) => (!FAs.status || a.status === FAs.status) && (!FAs.kategori || a.kategori === FAs.kategori));
      box.replaceChildren(xs.length ? h("div", { class: "list" }, xs.map((a) => kartuAspirasi(a, true))) : h("div", { class: "empty", text: "Belum ada aspirasi." }));
    };
    isi();
    const perKat = Object.keys(KATEGORI_ASP).map((k) => ({ l: KATEGORI_ASP[k], parts: [{ v: rows.filter((a) => a.kategori === k).length, c: "var(--lapor)" }] }));
    return h("div", null,
      h("div", { class: "stats" }, ["baru", "diproses", "selesai"].map((st) => h("div", { class: "stat" }, h("b", { text: String(rows.filter((a) => a.status === st).length) }), h("span", { text: STATUS[st][0] })))),
      rows.length ? h("div", { class: "card", style: { "margin-bottom": "16px" } }, h("h2", { text: "Aspirasi per kategori" }), barList(perKat)) : null,
      h("div", { class: "filters" },
        fSel("Status", [["", "Semua status"], ["baru", "Baru"], ["diproses", "Diproses"], ["selesai", "Selesai"]], FAs.status, (v) => { FAs.status = v; isi(); }),
        fSel("Kategori", [["", "Semua kategori"], ...Object.entries(KATEGORI_ASP)], FAs.kategori, (v) => { FAs.kategori = v; isi(); }),
        !adm() ? h("span", { class: "muted small", text: "Anda dapat membaca aspirasi; tanggapan diberikan oleh admin Lapor Geodesi." }) : null),
      box);
  }
  function tanggapiAspirasi(a) {
    const sel = h("select", { class: "input" }, [["baru", "Baru"], ["diproses", "Diproses"], ["selesai", "Selesai"]].map(([k, t]) => h("option", { value: k, selected: k === (a.status === "baru" ? "diproses" : a.status), text: t })));
    const inT = h("textarea", { class: "input", rows: 5, maxlength: 4000, value: a.tanggapan || "", placeholder: "Tanggapan untuk pengirim (terlihat oleh pengirim)" });
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Simpan tanggapan" });
    const { tutup } = bukaBesar("Tanggapi aspirasi", KATEGORI_ASP[a.kategori], h("div", { class: "form-grid" },
      h("div", { class: "info-box span-all pre", text: a.isi }),
      h("div", { class: "field" }, h("label", { text: "Status" }), sel),
      h("div", { class: "field span-all" }, h("label", { text: "Tanggapan" }), inT)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = () => sibuk(btn, async () => {
      try { await q(S().rpc("tanggapi_aspirasi", { p_id: a.id, p_status: sel.value, p_tanggapan: inT.value })); tutup(true); toast("Tanggapan disimpan.", "ok"); halamanAspirasi("semua"); }
      catch (e) { toast(pesanError(e), "bad"); }
    });
  }

  /* ================================================================ TRANSPARANSI NILAI */
  const masaTeks = () => (D.masa ? `${D.masa.semester} ${taLabel(D.masa.tahun_akademik)}` : "—");
  function bannerMasa() {
    const buka = !!(D.masa && D.masa.buka);
    return h("div", { class: "notice " + (buka ? "ok" : "warn") }, svg(buka ? IKON.nilai : IKON.gembok, 18),
      h("span", null, buka ? h("b", { text: `Masa pengajuan transparansi dibuka · ${masaTeks()}. ` }) : h("b", { text: "Masa pengajuan transparansi sedang ditutup. " }),
        buka ? "Mahasiswa dapat mengajukan hingga 3 pengajuan aktif." : "Pengajuan baru tidak dapat dikirim; dosen tetap dapat menanggapi pengajuan yang masuk.",
        D.masa && D.masa.catatan ? h("span", { class: "cell-sub", text: D.masa.catatan }) : null));
  }
  async function halamanTransparansi(sub) {
    renderNav("transparansi");
    const pilihan = [];
    if (mhs()) pilihan.push(["#/transparansi/ajukan", "Ajukan", "ajukan"], ["#/transparansi/pantau", "Pantau pengajuan", "pantau"], ["#/transparansi/hasil", "Hasil", "hasil"]);
    if (dsn()) pilihan.push(["#/transparansi/masuk", "Masuk ke saya", "masuk", D.trMasuk ? D.trMasuk.filter((x) => x.status === "diajukan").length || null : null]);
    if (sup()) pilihan.push(["#/transparansi/semua", "Semua pengajuan", "semua"]);
    if (!pilihan.length) { location.hash = "#/"; return; }
    const t = pilihan.some((p) => p[2] === sub) ? sub : pilihan[0][2];
    const head = pageHead("Transparansi nilai", "Transparansi Nilai Mata Kuliah",
      mhs() ? "Ajukan konfirmasi nilai mata kuliah kepada dosen pengampu, pantau, dan lihat hasilnya." : "Pengajuan konfirmasi nilai dari mahasiswa. Satu pengajuan dapat ditujukan ke beberapa dosen pengampu; tanggapan pertama mengunci pengajuan.");
    const tab = tabs(pilihan, t);
    memuat();
    try {
      await muatReferensi();
      if (t === "ajukan") return tampil(head, tab, bannerMasa(), await formTransparansi(null));
      if (t === "pantau" || t === "hasil") {
        const rows = mode === "mahasiswa" ? [] : await q(S().rpc("transparansi_saya"));
        const xs = rows.filter((r) => r.status === (t === "pantau" ? "diajukan" : "dikonfirmasi"));
        return tampil(head, tab, t === "pantau" ? bannerMasa() : null, xs.length ? h("div", { class: "list" }, xs.map((r) => kartuTransparansi(r, "mahasiswa")))
          : h("div", { class: "empty", text: t === "pantau" ? "Tidak ada pengajuan yang menunggu tanggapan." : "Belum ada hasil transparansi." }));
      }
      if (t === "masuk") { D.trMasuk = await q(S().rpc("transparansi_masuk")); renderNav("transparansi"); return tampil(head, tab, bannerMasa(), transparansiMasuk()); }
      const semua = await q(S().rpc("transparansi_semua"));
      return tampil(head, tab, kartuMasa(), transparansiSemua(semua));
    } catch (e) { halamanError("Tidak dapat memuat transparansi", pesanError(e)); }
  }

  function kartuTransparansi(r, sudut) {
    const daftarDosen = (r.dosen || []).map((d) => d.nama).join(" · ");
    const penanggap = sudut === "mahasiswa" ? null
      : r.status === "dikonfirmasi" ? (r.direspon_oleh ? (r.direspon_oleh.id === me.id ? "Anda" : r.direspon_oleh.nama) : "tidak tercatat (data lama)") : null;
    const tombol = [];
    if (sudut === "mahasiswa" && r.status === "diajukan" && mode !== "mahasiswa") {
      tombol.push(h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah", on: { click: () => ubahPengajuan(r) } }),
        h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Hapus", on: { click: async () => {
          if (!(await dialog({ title: "Hapus pengajuan?", body: `${r.mk_nama} (kelas ${r.kelas})`, ok: "Hapus", danger: true }))) return;
          try { await q(S().rpc("hapus_transparansi", { p_id: r.id })); toast("Pengajuan dihapus.", "ok"); halamanTransparansi("pantau"); } catch (e) { toast(pesanError(e), "bad"); }
        } } }));
    }
    if (sudut === "dosen" && r.bisa_tanggapi) tombol.push(h("button", { class: "btn btn-sm btn-primary", type: "button", text: r.status === "diajukan" ? "Tanggapi" : "Revisi tanggapan", on: { click: () => formTanggapan(r) } }));
    if (r.ada_lampiran) tombol.push(h("button", { class: "btn btn-sm btn-ghost", type: "button" }, svg(IKON.gambar, 15), "Lihat gambar", ));
    const kartu = h("article", { class: "card item s-" + r.status },
      h("div", { class: "item-top" }, h("div", null,
        h("h3", null, r.mk_nama, r.mk_kode ? h("span", { class: "nim", text: " " + r.mk_kode }) : null),
        h("div", { class: "meta", style: { "margin-top": "4px" } },
          sudut !== "mahasiswa" ? h("span", null, h("b", { text: r.nama }), " · ", r.nim) : null,
          h("span", null, "Kelas ", h("b", { text: r.kelas })), h("span", { text: `${r.semester} ${taLabel(r.tahun_akademik)}` }),
          h("span", null, "Dosen: ", h("b", { text: daftarDosen || "—" })))),
        statusBadge(r.status)),
      h("div", { class: "nilai-flow" }, h("span", { class: "muted small", text: "Nilai" }), h("span", { class: "n", text: r.nilai_awal || "—" }),
        r.status === "dikonfirmasi" ? ["→", h("span", { class: "n hasil", text: r.nilai_hasil })] : null),
      h("div", { class: "info-box" }, h("span", { class: "label", text: "Hal yang dikonfirmasi" }), h("div", { class: "pre", text: r.hal }),
        h("span", { class: "label", style: { "margin-top": "8px" }, text: "Alasan mahasiswa" }), h("div", { class: "pre", text: r.alasan })),
      r.status === "dikonfirmasi" ? h("div", { class: "balas" }, h("span", { class: "label", text: sudut === "mahasiswa" ? "Tanggapan dosen pengampu" : `Tanggapan · ${penanggap}` }), r.tanggapan) : null,
      h("div", { class: "lampiran" }),
      h("div", { class: "item-foot" }, h("span", { text: `Diajukan ${tglIndo(r.diajukan_at, true)}${r.direspon_at ? ` · ditanggapi ${tglIndo(r.direspon_at, true)}` : ""}` }),
        h("div", { class: "actions" }, tombol)));
    if (sudut === "dosen" && !r.bisa_tanggapi && r.status === "dikonfirmasi" && penanggap !== "Anda") {
      kartu.insertBefore(h("div", { class: "notice info", style: { margin: "0" } }, svg(IKON.gembok, 16),
        h("span", { text: `Sudah ditanggapi oleh ${penanggap}. Anda tidak perlu menanggapi lagi.` })), kartu.querySelector(".item-foot"));
    }
    const btnGambar = tombol.find((b) => b.textContent.includes("Lihat gambar"));
    if (btnGambar) btnGambar.onclick = () => sibuk(btnGambar, async () => {
      try {
        const url = await q(S().rpc("lampiran_transparansi", { p_id: r.id }));
        if (url && /^data:image\/(jpeg|png|webp);base64,/.test(url)) { kartu.querySelector(".lampiran").replaceChildren(h("img", { src: url, alt: "Gambar pendukung tanggapan" })); btnGambar.remove(); }
      } catch (e) { toast(pesanError(e), "bad"); }
    }, "Memuat…");
    return kartu;
  }

  async function formTransparansi(r) {
    if (!(D.masa && D.masa.buka)) {
      return h("div", { class: "empty" }, h("b", { text: "Pengajuan baru belum dapat dikirim." }),
        h("p", { class: "small", style: { "margin-top": "4px" } }, "Anda tetap dapat melihat ", h("a", { href: "#/transparansi/pantau", text: "pengajuan" }), " dan ", h("a", { href: "#/transparansi/hasil", text: "hasil" }), "."));
    }
    const daftar = await mkSemester(null, true);
    const mkAktif = daftar.mk || [];
    if (!mkAktif.length) {
      return h("div", { class: "empty" }, h("b", { text: `Daftar mata kuliah ${daftar.label} belum tersedia.` }),
        h("p", { class: "small", style: { "margin-top": "4px" }, text: "Mata kuliah diambil dari penawaran semester di SIPORTO. Hubungi admin departemen." }));
    }
    let mkSel = r ? mkAktif.find((m) => m.mk_id === r.mk_siporto) || null : null;
    let dosenSel = r ? (r.dosen || []).filter((d) => d.id).map((d) => ({ orang_id: d.id, nama_gelar: d.nama })) : [];
    const dosen = await dosenList();
    const pengampuMk = () => (mkSel && mkSel.pengampu && mkSel.pengampu.length ? mkSel.pengampu : null);
    // MK
    const inMk = h("input", { class: "input", type: "search", placeholder: "Ketik kode atau nama MK…", autocomplete: "off", value: mkSel ? `${mkSel.kode || ""} ${mkSel.nama}`.trim() : "" });
    const sugMk = h("div", { class: "sug", hidden: true });
    inMk.addEventListener("input", () => {
      if (mkSel) { mkSel = null; renderChips(); }
      const v = inMk.value.trim().toLowerCase();
      if (v.length < 2) { sugMk.hidden = true; return; }
      const xs = mkAktif.filter((m) => `${m.kode || ""} ${m.nama}`.toLowerCase().includes(v)).slice(0, 12);
      sugMk.replaceChildren(...(xs.length ? xs.map((m) => h("button", { type: "button", on: { mousedown: (e) => { e.preventDefault(); mkSel = m; inMk.value = `${m.kode || ""} ${m.nama}`.trim(); sugMk.hidden = true; renderChips(); } } },
        m.nama, h("small", { text: `${m.kode || "tanpa kode"} · ${m.sks || "?"} SKS${daftar.jenjang ? "" : " · " + m.jenjang}${m.pengampu && m.pengampu.length ? " · " + m.pengampu.map((g) => g.kode_dosen || g.nama).join(", ") : ""}` })))
        : [h("div", { class: "muted small", style: { padding: "8px 12px" }, text: `MK tidak ditemukan di penawaran ${daftar.label}.` })]));
      sugMk.hidden = false;
    });
    inMk.addEventListener("blur", () => setTimeout(() => { sugMk.hidden = true; }, 150));
    // Dosen
    const chips = h("div", { class: "chips" });
    const inDosen = h("input", { class: "input", type: "search", placeholder: "Ketik nama dosen pengampu…", autocomplete: "off" });
    const sugD = h("div", { class: "sug", hidden: true });
    const lblDosen = h("label", { text: "Dosen pengampu" });
    const hintDosen = h("span", { class: "hint" });
    const boxCari = h("div", { class: "sug-wrap" }, inDosen, sugD);
    const renderChips = () => {
      const pg = pengampuMk();
      if (pg) {   // pengampu dari SIPORTO: otomatis, tidak bisa diubah mahasiswa
        chips.replaceChildren(...pg.map((g, i) => h("span", { class: "chip dsn" }, `${i + 1}. ${g.nama}`)));
        boxCari.hidden = true;
        lblDosen.textContent = "Dosen pengampu (otomatis dari SIPORTO)";
        hintDosen.textContent = "Pengajuan masuk ke semua dosen pengampu MK ini; salah satu dari mereka akan menanggapi.";
        return;
      }
      boxCari.hidden = !mkSel;
      lblDosen.textContent = mkSel ? "Dosen pengampu (1–3)" : "Dosen pengampu";
      hintDosen.textContent = mkSel ? "Pengampu MK ini belum tercatat di SIPORTO — pilih dosen pengampu Anda. Pengajuan masuk ke semua dosen yang dipilih."
        : "Terisi otomatis setelah memilih mata kuliah.";
      chips.replaceChildren(...(mkSel ? dosenSel.map((d, i) => h("span", { class: "chip dsn" }, `${i + 1}. ${d.nama_gelar}`,
        h("button", { type: "button", "aria-label": `Hapus ${d.nama_gelar}`, text: "×", on: { click: () => { dosenSel.splice(i, 1); renderChips(); } } }))) : []));
      inDosen.disabled = dosenSel.length >= 3;
      inDosen.placeholder = dosenSel.length >= 3 ? "Maksimal 3 dosen" : "Ketik nama dosen pengampu…";
    };
    inDosen.addEventListener("input", () => {
      const v = inDosen.value.trim().toLowerCase();
      if (v.length < 2) { sugD.hidden = true; return; }
      const xs = dosen.filter((d) => `${d.nama} ${d.nama_gelar} ${d.kode_dosen || ""}`.toLowerCase().includes(v) && !dosenSel.some((x) => x.orang_id === d.orang_id)).slice(0, 10);
      sugD.replaceChildren(...(xs.length ? xs.map((d) => h("button", { type: "button", on: { mousedown: (e) => { e.preventDefault(); dosenSel.push(d); inDosen.value = ""; sugD.hidden = true; renderChips(); } } },
        d.nama_gelar, d.kode_dosen ? h("small", { text: d.kode_dosen }) : null)) : [h("div", { class: "muted small", style: { padding: "8px 12px" }, text: "Dosen tidak ditemukan." })]));
      sugD.hidden = false;
    });
    inDosen.addEventListener("blur", () => setTimeout(() => { sugD.hidden = true; }, 150));
    renderChips();
    const selKelas = h("select", { class: "input" }, h("option", { value: "", text: "Pilih kelas…", disabled: true, selected: !r }), ["A", "B", "C", "IUP"].map((k) => h("option", { value: k, selected: r && r.kelas === k, text: k })));
    const selNilai = h("select", { class: "input" }, h("option", { value: "", text: "Pilih nilai…", disabled: true, selected: !r }), NILAI_AWAL.map((k) => h("option", { value: k, selected: r && r.nilai_awal === k, text: k })));
    const inHal = h("textarea", { class: "input", rows: 3, maxlength: 2000, value: r ? r.hal : "", placeholder: "Contoh: konfirmasi nilai komponen UAS / nilai akhir mata kuliah…" });
    const inAlasan = h("textarea", { class: "input", rows: 4, maxlength: 4000, value: r ? r.alasan : "", placeholder: "Jelaskan alasan atau analisis Anda secara sopan dan jelas…" });
    const cb = h("input", { type: "checkbox", checked: !!r });
    const btn = h("button", { class: "btn btn-primary", type: "submit" }, svg(IKON.nilai, 16), r ? "Simpan perubahan" : "Ajukan transparansi");
    const m = me.mahasiswa || {};
    const form = h("form", { class: r ? null : "card", novalidate: true }, h("div", { class: "form-grid" },
      h("div", { class: "field" }, h("label", { text: "Nama" }), h("input", { class: "input", value: me.nama, readonly: true })),
      h("div", { class: "field" }, h("label", { text: "NIM" }), h("input", { class: "input", value: m.nim || "—", readonly: true })),
      h("div", { class: "field span-all" }, h("label", { text: `Mata kuliah · ditawarkan ${daftar.label}` }), h("div", { class: "sug-wrap" }, inMk, sugMk)),
      h("div", { class: "field" }, h("label", { text: "Kelas" }), selKelas),
      h("div", { class: "field" }, h("label", { text: "Nilai saat ini" }), selNilai,
        h("span", { class: "hint", text: "A, A-, dan A/B tidak dicantumkan: transparansi diprioritaskan untuk klarifikasi nilai di bawah ambang tersebut." })),
      h("div", { class: "field span-all" }, lblDosen, chips, boxCari, hintDosen),
      h("div", { class: "field span-all" }, h("label", { text: "Hal yang dikonfirmasi" }), inHal),
      h("div", { class: "field span-all" }, h("label", { text: "Alasan yang mendasari" }), inAlasan),
      h("label", { class: "cek span-all" }, cb, h("span", { text: "Saya mengajukan transparansi nilai ini dengan itikad baik." }))),
      h("div", { class: "actions end", style: { "margin-top": "16px" } }, btn));
    const kirim = async (e) => {
      if (e) e.preventDefault();
      if (mode === "mahasiswa") return toast("Mode pratinjau: formulir tidak dikirim.", "bad");
      if (!mkSel) return toast("Pilih mata kuliah dari daftar.", "bad");
      if (!selKelas.value || !selNilai.value) return toast("Pilih kelas dan nilai saat ini.", "bad");
      if (!pengampuMk() && !dosenSel.length) return toast("Pilih minimal satu dosen pengampu.", "bad");
      if (!inHal.value.trim() || !inAlasan.value.trim()) return toast("Hal yang dikonfirmasi dan alasan wajib diisi.", "bad");
      if (!cb.checked) return toast("Centang pernyataan itikad baik.", "bad");
      return sibuk(btn, async () => {
        try {
          await q(S().rpc("ajukan_transparansi", { p_id: r ? r.id : null, p: { mk_id: mkSel.mk_id, kelas: selKelas.value, nilai_awal: selNilai.value, hal: inHal.value, alasan: inAlasan.value, dosen: pengampuMk() ? [] : dosenSel.map((d) => d.orang_id) } }));
          toast(r ? "Perubahan disimpan." : "Pengajuan terkirim ke dosen pengampu.", "ok");
          return true;
        } catch (err) { toast(pesanError(err), "bad"); return false; }
      }, "Mengirim…");
    };
    form.onsubmit = async (e) => { if (await kirim(e)) { if (r) { $("#dialogBesar").close(); } location.hash = "#/transparansi/pantau"; if (r) halamanTransparansi("pantau"); } };
    return form;
  }
  async function ubahPengajuan(r) {
    const f = await formTransparansi(r);
    bukaBesar("Ubah pengajuan", r.mk_nama, f);
  }

  const FT = { st: "diajukan" };
  function transparansiMasuk() {
    const rows = D.trMasuk || [];
    const box = h("div");
    const isi = () => {
      const xs = rows.filter((r) => !FT.st || r.status === FT.st);
      box.replaceChildren(xs.length ? h("div", { class: "list" }, xs.map((r) => kartuTransparansi(r, "dosen")))
        : h("div", { class: "empty ok", text: FT.st === "diajukan" ? "Tidak ada pengajuan yang menunggu tanggapan Anda." : "Belum ada data." }));
    };
    const seg = h("div", { class: "seg" }, [["diajukan", "Perlu ditanggapi"], ["dikonfirmasi", "Sudah ditanggapi"], ["", "Semua"]].map(([k, t]) =>
      h("button", { type: "button", class: FT.st === k ? "active" : null, text: `${t} (${rows.filter((r) => !k || r.status === k).length})`,
        on: { click: (e) => { FT.st = k; seg.querySelectorAll("button").forEach((b) => b.classList.remove("active")); e.currentTarget.classList.add("active"); isi(); } } })));
    isi();
    return h("div", null, h("div", { style: { "margin-bottom": "14px" } }, seg), box);
  }

  /** Kompres gambar → data URL JPEG ≤ ~60 KB. */
  function kompresGambar(file) {
    return new Promise((resolve, reject) => {
      if (!/^image\//.test(file.type)) return reject(new Error("Berkas harus berupa gambar."));
      const rd = new FileReader();
      rd.onerror = () => reject(new Error("Gambar tidak dapat dibaca."));
      rd.onload = () => {
        const img = new Image();
        img.onerror = () => reject(new Error("Gambar tidak dapat dibaca."));
        img.onload = () => {
          let w = Math.min(1000, img.width), hh = Math.round((img.height * w) / img.width);
          const cv = document.createElement("canvas");
          for (let iter = 0; iter < 8; iter++) {
            cv.width = w; cv.height = hh;
            const ctx = cv.getContext("2d"); ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, w, hh); ctx.drawImage(img, 0, 0, w, hh);
            for (let qual = 0.82; qual >= 0.4; qual -= 0.14) {
              const url = cv.toDataURL("image/jpeg", qual);
              if (url.length <= 60000) return resolve(url);
            }
            w = Math.round(w * 0.75); hh = Math.round(hh * 0.75);
          }
          reject(new Error("Gambar terlalu besar setelah dikompres."));
        };
        img.src = rd.result;
      };
      rd.readAsDataURL(file);
    });
  }
  async function formTanggapan(r) {
    let lampiran;            // undefined = tidak berubah, "" = hapus, data URL = baru
    const prev = h("div", { class: "lampiran" });
    if (r.ada_lampiran) {
      try { const u = await q(S().rpc("lampiran_transparansi", { p_id: r.id })); if (u) prev.replaceChildren(h("img", { src: u, alt: "Gambar saat ini" })); } catch (_) { /* abaikan */ }
    }
    const selN = h("select", { class: "input" }, h("option", { value: "", text: "Pilih nilai akhir…", disabled: true, selected: !r.nilai_hasil }),
      NILAI_HASIL.map((n) => h("option", { value: n, selected: n === r.nilai_hasil, text: n })));
    const inT = h("textarea", { class: "input", rows: 6, maxlength: 6000, value: r.tanggapan || "", placeholder: "Jelaskan rincian penilaian dan alasan keputusan (terlihat oleh mahasiswa)…" });
    const inF = h("input", { type: "file", accept: "image/*", class: "input", style: { padding: "8px" } });
    const btnHapusG = h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus gambar", hidden: !r.ada_lampiran, on: { click: () => { lampiran = ""; prev.replaceChildren(); btnHapusG.hidden = true; inF.value = ""; } } });
    inF.onchange = async () => {
      const f = inF.files && inF.files[0];
      if (!f) return;
      try { lampiran = await kompresGambar(f); prev.replaceChildren(h("img", { src: lampiran, alt: "Pratinjau gambar" })); btnHapusG.hidden = false; }
      catch (e) { toast(e.message, "bad"); inF.value = ""; }
    };
    const btn = h("button", { class: "btn btn-primary", type: "button", text: r.status === "diajukan" ? "Kirim tanggapan" : "Simpan revisi" });
    const lain = (r.dosen || []).filter((d) => d.id !== me.id).map((d) => d.nama);
    const { tutup } = bukaBesar(`${r.nama} · ${r.mk_nama}`, `${r.nim} · kelas ${r.kelas} · ${r.semester} ${taLabel(r.tahun_akademik)}`, h("div", { class: "form-grid" },
      h("div", { class: "info-box span-all" }, h("span", { class: "label", text: `Nilai saat ini: ${r.nilai_awal || "—"}` }),
        h("span", { class: "label", style: { "margin-top": "6px" }, text: "Hal yang dikonfirmasi" }), h("div", { class: "pre", text: r.hal }),
        h("span", { class: "label", style: { "margin-top": "8px" }, text: "Alasan mahasiswa" }), h("div", { class: "pre", text: r.alasan })),
      lain.length && r.status === "diajukan" ? h("div", { class: "notice info span-all", style: { margin: 0 } }, h("span", { text: `Pengajuan ini juga ditujukan ke ${lain.join(", ")}. Tanggapan Anda akan mengunci pengajuan untuk dosen lain; mahasiswa tidak melihat siapa yang menanggapi.` })) : null,
      h("div", { class: "field" }, h("label", { text: "Nilai akhir setelah konfirmasi" }), selN),
      h("div", { class: "field span-all" }, h("label", { text: "Penjelasan / alasan keputusan" }), inT),
      h("div", { class: "field span-all" }, h("label", { text: "Gambar pendukung (opsional, dikompres otomatis)" }), inF, prev, h("div", null, btnHapusG))),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup(true) } }), btn]);
    btn.onclick = () => sibuk(btn, async () => {
      if (!selN.value || !inT.value.trim()) return toast("Pilih nilai akhir dan tuliskan penjelasan.", "bad");
      const p = { nilai_hasil: selN.value, tanggapan: inT.value };
      if (lampiran !== undefined) p.lampiran = lampiran;
      try {
        await q(S().rpc("tanggapi_transparansi", { p_id: r.id, p }));
        tutup(true); toast("Tanggapan tersimpan.", "ok");
        halamanTransparansi(location.hash.includes("semua") ? "semua" : "masuk");
      } catch (e) { toast(pesanError(e), "bad"); if (/sudah ditanggapi/.test(pesanError(e))) { tutup(true); halamanTransparansi("masuk"); } }
    });
  }

  function kartuMasa() {
    const taOps = [];
    for (let t = KINI.ta + 1; t >= 2023; t--) taOps.push([String(t), taLabel(t)]);
    const st = { buka: !!(D.masa && D.masa.buka), semester: (D.masa && D.masa.semester) || KINI.semester, ta: (D.masa && D.masa.tahun_akademik) || KINI.ta };
    const pill = h("span", { class: "status-pill " + (st.buka ? "buka" : "tutup"), text: st.buka ? `Dibuka · ${masaTeks()}` : "Ditutup" });
    // Jumlah MK SIPORTO untuk semester masa (sumber daftar MK formulir mahasiswa)
    const infoMk = h("div", { class: "notice info", style: { margin: "12px 0 0" } }, h("span", { text: "Memeriksa daftar MK di SIPORTO…" }));
    mkSemester(null, true).then((x) => {
      const n = (x.mk || []).length, tanpa = (x.mk || []).filter((m) => !m.pengampu || !m.pengampu.length).length;
      infoMk.className = "notice " + (n ? "info" : "warn");
      infoMk.replaceChildren(h("span", null, n ? h("b", { text: `${n} MK ditawarkan di SIPORTO untuk ${x.label}. ` }) : h("b", { text: `Belum ada penawaran MK di SIPORTO untuk ${x.label}. ` }),
        n ? `Mahasiswa memilih dari daftar ini (sesuai jenjangnya); dosen tujuan otomatis = pengampu MK.${tanpa ? ` ${tanpa} MK belum punya pengampu — mahasiswa memilih dosen sendiri.` : ""}`
          : "Formulir mahasiswa akan kosong sampai penawaran semester ini diisi di SIPORTO (Kelola → Penawaran & pengampu)."));
    }).catch((e) => infoMk.replaceChildren(h("span", { text: pesanError(e) })));
    const sw = h("input", { type: "checkbox", checked: st.buka, role: "switch", "aria-label": "Buka masa pengajuan", on: { change: (e) => { st.buka = e.target.checked; } } });
    const inCat = h("input", { class: "input", maxlength: 500, value: (D.masa && D.masa.catatan) || "", placeholder: "Catatan untuk mahasiswa (opsional), mis. batas akhir" });
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Simpan masa" });
    btn.onclick = () => sibuk(btn, async () => {
      try {
        D.masa = await q(S().rpc("atur_masa_transparansi", { p_buka: st.buka, p_semester: st.semester, p_tahun: st.ta, p_catatan: inCat.value }));
        toast(st.buka ? `Masa transparansi dibuka (${masaTeks()}).` : "Masa transparansi ditutup.", "ok");
        halamanTransparansi("semua");
      } catch (e) { toast(pesanError(e), "bad"); }
    });
    return h("div", { class: "card", style: { "margin-bottom": "16px" } }, h("div", { class: "masa" }, h("h2", { style: { margin: 0 }, text: "Masa pengajuan transparansi" }), pill),
      h("div", { class: "sesi-card", style: { "margin-top": "12px" } },
        h("label", { class: "switch" }, sw, h("span", { text: "Buka pengajuan" })),
        fSel("Semester", [["Gasal", "Gasal"], ["Genap", "Genap"]], st.semester, (v) => { st.semester = v; }),
        fSel("Tahun akademik", taOps, String(st.ta), (v) => { st.ta = Number(v); }),
        h("div", { class: "field grow", style: { flex: "1", "min-width": "220px" } }, h("label", { text: "Catatan" }), inCat), btn),
      h("p", { class: "muted small", style: { "margin-top": "8px" }, text: "Pengajuan baru dicatat pada semester ini. Saat ditutup, dosen tetap dapat menanggapi pengajuan yang sudah masuk." }),
      infoMk);
  }
  const FS = { periode: "", st: "", cari: "" };
  const pgTr = { page: 1, size: 20 };
  function transparansiSemua(rows) {
    const per = Array.from(new Set(rows.map((r) => `${r.tahun_akademik}-${r.semester === "Gasal" ? 1 : 2}`))).sort().reverse();
    const durasi = rows.filter((r) => r.direspon_at).map((r) => (new Date(r.direspon_at) - new Date(r.diajukan_at)) / 86400000);
    const box = h("div");
    const cocok = (r) => (!FS.periode || `${r.tahun_akademik}-${r.semester === "Gasal" ? 1 : 2}` === FS.periode) && (!FS.st || r.status === FS.st)
      && (!FS.cari || `${r.nama} ${r.nim} ${r.mk_nama} ${r.mk_kode} ${(r.dosen || []).map((d) => d.nama).join(" ")}`.toLowerCase().includes(FS.cari.toLowerCase()));
    const isi = () => {
      const xs = rows.filter(cocok);
      box.replaceChildren(xs.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Diajukan", "Mahasiswa", "Mata kuliah", "Dosen pengampu", "Nilai", "Status", "Penanggap"].map((t) => h("th", { text: t })))),
        h("tbody", null, potong(xs, pgTr).map((r) => h("tr", { class: "click", tabindex: "0", on: { click: () => detailTransparansi(r), keydown: (e) => { if (e.key === "Enter") detailTransparansi(r); } } },
          h("td", { class: "nowrap", text: tglIndo(r.diajukan_at, true) }), h("td", { class: "cell-mhs" }, h("b", { text: r.nama }), h("span", { class: "nim", text: r.nim })),
          h("td", null, r.mk_nama, h("span", { class: "cell-sub", text: `Kelas ${r.kelas} · ${r.semester} ${taLabel(r.tahun_akademik)}` })),
          h("td", { class: "small", text: (r.dosen || []).map((d) => d.nama).join("; ") }),
          h("td", { class: "nowrap", style: { "font-weight": "800" }, text: `${r.nilai_awal || "—"}${r.status === "dikonfirmasi" ? " → " + r.nilai_hasil : ""}` }),
          h("td", null, statusBadge(r.status)), h("td", { class: "small", text: r.direspon_oleh ? r.direspon_oleh.nama : r.status === "dikonfirmasi" ? "tidak tercatat" : "—" }))))))
        : h("div", { class: "empty", text: "Tidak ada pengajuan yang cocok." }), pager(xs.length, pgTr, isi));
    };
    isi();
    const ulang = () => { pgTr.page = 1; isi(); };
    return h("div", null,
      h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: String(rows.length) }), h("span", { text: "Total pengajuan" })),
        h("div", { class: "stat warn" }, h("b", { text: String(rows.filter((r) => r.status === "diajukan").length) }), h("span", { text: "Menunggu tanggapan" })),
        h("div", { class: "stat ok" }, h("b", { text: String(rows.filter((r) => r.status === "dikonfirmasi").length) }), h("span", { text: "Sudah ditanggapi" })),
        h("div", { class: "stat" }, h("b", { text: durasi.length ? angka(durasi.reduce((a, b) => a + b, 0) / durasi.length, 1) : "—" }), h("span", { text: "Rata-rata hari respons" })),
        h("div", { class: "stat" }, h("b", { text: String(rows.filter((r) => r.status === "dikonfirmasi" && r.nilai_awal && r.nilai_hasil && NILAI_HASIL.indexOf(r.nilai_hasil) < NILAI_HASIL.indexOf(r.nilai_awal)).length) }),
          h("span", { text: "Nilai naik setelah konfirmasi" }), h("small", { text: "dari yang nilai awalnya tercatat" }))),
      h("div", { class: "filters" },
        h("div", { class: "field grow" }, h("label", { text: "Cari mahasiswa / MK / dosen" }), h("input", { class: "input", type: "search", value: FS.cari, on: { input: debounce((e) => { FS.cari = e.target.value.trim(); ulang(); }, 200) } })),
        fSel("Semester", [["", "Semua semester"], ...per.map((k) => { const [ta, sm] = k.split("-"); return [k, `${sm === "1" ? "Gasal" : "Genap"} ${taLabel(ta)}`]; })], FS.periode, (v) => { FS.periode = v; ulang(); }),
        fSel("Status", [["", "Semua status"], ["diajukan", "Menunggu"], ["dikonfirmasi", "Sudah ditanggapi"]], FS.st, (v) => { FS.st = v; ulang(); }),
        h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => unduhCsv(`transparansi-${hariIni()}.csv`,
          [["Diajukan", "NIM", "Nama", "Kode MK", "Mata kuliah", "Kelas", "Semester", "Dosen", "Nilai awal", "Nilai hasil", "Status", "Penanggap", "Ditanggapi"].map(csvEsc).join(","),
            ...rows.filter(cocok).map((r) => [String(r.diajukan_at).slice(0, 10), r.nim, r.nama, r.mk_kode, r.mk_nama, r.kelas, `${r.semester} ${taLabel(r.tahun_akademik)}`, (r.dosen || []).map((d) => d.nama).join("; "),
              r.nilai_awal, r.nilai_hasil, r.status, r.direspon_oleh ? r.direspon_oleh.nama : "", r.direspon_at ? String(r.direspon_at).slice(0, 10) : ""].map(csvEsc).join(","))]) } }, svg(IKON.unduh, 15), "CSV")),
      box);
  }
  function detailTransparansi(r) {
    const k = kartuTransparansi({ ...r, bisa_tanggapi: true }, "dosen");
    k.classList.remove("card");
    bukaBesar(r.mk_nama, `${r.nama} · ${r.nim}`, k);
  }

  /* ================================================================ KELOLA (superadmin) */
  async function kelola() {
    renderNav("kelola");
    if (!sup()) { location.hash = "#/"; return; }
    memuat();
    let mkInfo = null;
    try { await muatReferensi(); mkInfo = await mkSemester(null, true).catch(() => null); } catch (e) { return halamanError("Tidak dapat memuat", pesanError(e)); }
    tampil(pageHead("Superadmin", "Kelola Lapor Geodesi", "Referensi jenis pelanggaran dan ringkasan hak akses."),
      h("div", { class: "grid grid-2" },
        h("div", { class: "card" }, h("h2", { text: "Jenis pelanggaran" }), h("div", { class: "blist" }, D.jenis.map((j) => h("div", { class: "split" },
          h("span", null, h("i", { class: "jenis-dot", style: { background: jenisWarna(j.kode) } }), j.label), h("span", { class: "badge " + (j.kategori === "ujian" ? "warn" : "dim"), text: j.kategori === "ujian" ? "Ujian" : "Umum" })))),
          h("p", { class: "muted small", style: { "margin-top": "10px" }, text: "Jenis kategori Ujian muncul di input Pelanggaran Ujian; semua jenis muncul di formulir aduan." })),
        h("div", { class: "card" }, h("h2", { text: "Hak akses" }), h("dl", { class: "kv" },
          h("dt", { text: "Admin" }), h("dd", { text: "Superadmin + nuri_ana@ugm.ac.id (core.akses, aplikasi laporgeodesi, level admin)" }),
          h("dt", { text: "Data pelanggaran" }), h("dd", { text: "Semua dosen, tendik, dan pejabat; mahasiswa hanya miliknya" }),
          h("dt", { text: "Aspirasi" }), h("dd", { text: "Dibaca admin + pejabat; ditanggapi admin" }),
          h("dt", { text: "Transparansi" }), h("dd", null, "Masa & semua pengajuan: superadmin — ", h("a", { href: "#/transparansi/semua", text: "atur masa" })),
          h("dt", { text: "Mata kuliah" }), h("dd", { text: `Dari SIPORTO: ${mkInfo ? `${mkInfo.mk.length} MK ditawarkan pada ${mkInfo.label} (semester masa transparansi)` : "—"}. Dikelola di SIPORTO → Kelola → Penawaran & pengampu.` })))));
  }

  /* ================================================================ RUTE & BOOT */
  async function route() {
    const raw = location.hash.replace(/^#\/?/, "");
    const seg = raw.split("?")[0].split("/").filter(Boolean);
    document.title = "Lapor Geodesi — Etika, Aduan, Aspirasi & Transparansi · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    try {
      if (!seg.length || seg[0] === "beranda") return await beranda();
      if (seg[0] === "data") return await dataPelanggaran();
      if (seg[0] === "ujian") return await pelanggaranUjian();
      if (seg[0] === "aduan") return await halamanAduan(seg[1]);
      if (seg[0] === "aspirasi") return await halamanAspirasi(seg[1]);
      if (seg[0] === "transparansi") return await halamanTransparansi(seg[1]);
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
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} belum terdaftar untuk Lapor Geodesi. Lapor Geodesi terbuka untuk dosen, tendik, dan mahasiswa Departemen Teknik Geodesi; hubungi admin departemen bila Anda memerlukan akses.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try {
      const m = sessionStorage.getItem("lapor.tampilan");
      mode = me.admin && (m === "pengguna" || (m === "mahasiswa" && me.superadmin)) ? m : null;
    } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatPengguna").onclick = () => gantiMode("pengguna");
    $("#btnLihatMahasiswa").onclick = () => gantiMode("mahasiswa");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat Lapor Geodesi…");
    try { await Promise.all([muatReferensi(), hitungBadge()]); }
    catch (e) {
      return halamanError("Tidak dapat memuat Lapor Geodesi", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./laporgeodesi/")); });
    window.addEventListener("hashchange", () => route());
    route();
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
