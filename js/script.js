/* ==========================================================================
   MyDTGD v2.0 — Portal / Landing Page
   --------------------------------------------------------------------------
   - Tamu (belum login)  : hanya melihat hero, berita, dan informasi umum.
   - Anggota (sudah login): melihat seluruh layanan MyDTGD.

   CATATAN KEAMANAN
   Penyembunyian daftar layanan di portal ini adalah pengaturan TAMPILAN, bukan
   kontrol akses. Hak akses yang sesungguhnya tetap harus diperiksa di sisi
   server oleh masing-masing layanan (dan nanti oleh backend MyDTGD v2.0).
   Jangan pernah menaruh API key, password, atau secret lain di file ini.
   ========================================================================== */
(function () {
  "use strict";

  /* ---------------------------------------------------------------------- */
  /* 1. KONFIGURASI                                                          */
  /* ---------------------------------------------------------------------- */
  const CONFIG = {
    // OAuth Client ID "MyDTGD" (Google Cloud milik akun official Geodesi). BUKAN secret.
    // Origin yang terdaftar: https://sms.ft.ugm.ac.id, http://localhost:5500, http://127.0.0.1:5500
    GOOGLE_CLIENT_ID: "259638193611-cp1c00ipikp781uuhms8j609i1tokpgb.apps.googleusercontent.com",

    // Domain akun yang boleh mencoba masuk (pemeriksaan awal; tamu non-UGM ditambahkan di sini bila perlu).
    ALLOWED_DOMAINS: ["ugm.ac.id", "mail.ugm.ac.id"],

    // Sejak 26 Nov 2026 login & hak akses sepenuhnya dari Supabase (core.portal_saya). GAS "MyDTGD Auth" dan
    // spreadsheet Autentifikasi pensiun; pengguna dikelola superadmin di ./pengguna/ (Pengguna & Akses).

    SESSION_KEY: "mydtgd.portal.session",
    NEWS_CACHE_KEY: "mydtgd.portal.news.v2",
    NEWS_CACHE_TTL_MS: 30 * 60 * 1000, // 30 menit
    NEWS_FEED: "https://geodesi.ugm.ac.id/category/berita/feed/",
    NEWS_PAGE: "https://geodesi.ugm.ac.id/category/berita/",
    NEWS_LIMIT: 5,

    // =====================================================================
    // FOTO HERO — CUKUP UBAH DAFTAR INI untuk menambah/mengganti/menghapus foto.
    //  1. Simpan foto di folder assets/ (disarankan JPG/WebP, lebar ±1600 px, < 400 KB).
    //  2. Tambahkan/ubah baris { src, alt } di bawah. Urutan = urutan tampil.
    //     Foto pertama otomatis dipakai sebagai foto awal halaman.
    // =====================================================================
    HERO_SLIDES: [
      { src: "assets/bg1.jpg", alt: "Gedung Departemen Teknik Geodesi, Fakultas Teknik UGM" },
      { src: "assets/bg2.JPG", alt: "Kegiatan di Departemen Teknik Geodesi UGM" },
      { src: "assets/bg3.JPG", alt: "Kegiatan di Departemen Teknik Geodesi UGM" },
      { src: "assets/bg4.jpg", alt: "Kegiatan di Departemen Teknik Geodesi UGM" },
      { src: "assets/bg5.jpg", alt: "Kegiatan di Departemen Teknik Geodesi UGM" },
      { src: "assets/bg6.jpeg", alt: "Kegiatan di Departemen Teknik Geodesi UGM" },
    ],
    HERO_INTERVAL_MS: 6000,
  };

  /* ---------------------------------------------------------------------- */
  /* 2. DATA LAYANAN                                                         */
  /* ---------------------------------------------------------------------- */
  const CATEGORIES = [
    { id: "all", label: "Semua" },
    { id: "akademik", label: "Akademik" },
    { id: "riset-mutu", label: "Riset & Mutu" },
    { id: "layanan", label: "Layanan Departemen", short: "Layanan" },
  ];

  const SERVICES = [
    {
      id: "sipintas", name: "SIPINTAS", href: "./sipintas/index.html#/", logo: "assets/logo-sipintas.png",
      badge: "Versi baru", // SIPINTAS v2 (Supabase); modul lama tetap bisa dibuka dari dalam SIPINTAS
      full: "Sistem Penilaian Terintegrasi Sistematis", category: "akademik", accent: "#2b6cb0",
      desc: "Penilaian skripsi, tesis, disertasi, kemah kerja, kerja praktik, dan proyek rekayasa.",
      keywords: "nilai penilaian skripsi tesis disertasi kemah kerja kp prgg ujian seminar berita acara",
    },
    {
      // JEMBATAN (8 Des 2026, DRAF): mahasiswa tidak membuka SIPINTAS, tetapi lewat Hub Mahasiswa mendaftar KP
      // (tab KP, aplikasi core kpdaftar), PRGG (tab PRGG, aplikasi core prggdaftar), dan Skripsi (log bimbingan, skripsilog).
      // Kartu ini tampil bila akun punya akses salah satu aplikasi tersebut (lihat ALIAS_KARTU). Selama draf
      // keduanya tanpa akses dasar (superadmin & mahasiswa uji coba per orang). Diresmikan: akses_dasar {mahasiswa}.
      id: "mhshub", name: "Hub Mahasiswa", href: "./sipintas/hub.html#/", logo: "assets/logo-sipintas.png",
      badge: "Uji coba",
      full: "Pendaftaran & Progres KP dan PRGG (SIPINTAS)", category: "akademik", accent: "#2b6cb0",
      desc: "Daftar KP dan PRGG (kelompok, tema, calon pembimbing), isi logbook/log bimbingan, dan kirim tautan laporan.",
      keywords: "hub mahasiswa kerja praktik kp prgg proyek rekayasa pendaftaran kelompok tema bidding pembimbing logbook bimbingan laporan",
    },
    {
      id: "siporto", name: "SIPORTO", href: "./siporto/", logo: "assets/logo-siporto.png",
      badge: "Versi baru", // SIPORTO v2 (Supabase, login tunggal portal; semua dosen, admin cecep.pratama@)
      full: "Sistem Portofolio", category: "akademik", accent: "#0b7536",
      desc: "Portofolio mata kuliah, mahasiswa, dan program studi secara terintegrasi.",
      keywords: "portofolio mata kuliah mk rps mahasiswa prodi rekap",
    },
    {
      id: "sistemasisten", name: "Sistem Asisten", href: "./sistemasisten/", logo: "assets/logo-sistemasisten.png",
      badge: "Versi baru", // Sistem Asisten v2 (Supabase, login tunggal portal; dosen, mahasiswa, THL, admin nuri_ana@)
      full: "Manajemen Asisten Praktikum", category: "akademik", accent: "#805ad5",
      desc: "Pendaftaran, seleksi, logbook, dan pemantauan asisten praktikum serta THL.",
      keywords: "asisten praktikum logbook thl pendaftaran seleksi",
    },
    {
      id: "akurasi", name: "AKURASI", href: "./akurasi/", logo: "assets/logo-akurasi.png",
      badge: "Versi baru", // AKURASI v2 (Supabase, login tunggal portal; semua dosen)
      full: "Prediksi, Simulasi & Manajemen Indikator Kurikulum", category: "akademik", accent: "#dd6b20",
      desc: "Simulasi dan prediksi indikator kurikulum, termasuk IABEE dan LAM Teknik.",
      keywords: "kurikulum akreditasi iabee lamtek lam teknik simulasi indikator",
    },
    {
      id: "sirisma", name: "SIRISMA", href: "./sirisma/", logo: "assets/logo-sirisma.png",
      badge: "Versi baru", // SIRISMA v2 (Supabase, login tunggal portal; dosen) + endorse skripsi/tesis dari SIPINTAS
      full: "Sistem Informasi Riset & Monitoring Artikel", category: "riset-mutu", accent: "#2c7a7b",
      desc: "Pantau progres artikel, publikasi terbit, skor SINTA prodi, dan referensi jurnal & konferensi.",
      keywords: "riset artikel publikasi jurnal sinta penelitian",
    },
    {
      // JEMBATAN (8 Des 2026): mahasiswa tidak membuka SIRISMA, tetapi dapat melihat & mengusulkan jurnal/konferensi
      // di Jurnal & Event Hub SIRISMA (usulan tampil setelah diverifikasi admin SIRISMA). Aplikasi core: jurnalhub.
      id: "jurnalhub", name: "Jurnal & Event Hub", href: "./sirisma/hub.html#/hub", logo: "assets/logo-sirisma.png",
      badge: "Baru",
      full: "Info Jurnal & Konferensi (SIRISMA)", category: "riset-mutu", accent: "#2c7a7b",
      desc: "Lihat rekomendasi jurnal dan tenggat konferensi, serta usulkan jurnal/konferensi baru.",
      keywords: "jurnal konferensi conference call for papers publikasi deadline event hub sirisma",
    },
    {
      id: "sicapai", name: "SICAPAI", href: "./sicapai/", logo: "assets/logo-sicapai.png",
      badge: "Versi baru", // SICAPAI v2 (Supabase, login tunggal portal; dosen, tendik & PIC)
      full: "Sistem Informasi Capaian Kinerja", category: "riset-mutu", accent: "#004e9c",
      desc: "Kelola dan pantau target capaian kinerja (TCK) departemen.",
      keywords: "kinerja tck target capaian pic iku",
    },
    {
      id: "dokumengeodesi", name: "Dokumen Geodesi", href: "./dokumengeodesi/", logo: "assets/logo-dokumengeodesi.png",
      badge: "Versi baru", // Dokumen Geodesi v2 (Supabase, login tunggal portal)
      full: "Dokumen & Panduan Internal", category: "riset-mutu", accent: "#2f855a",
      desc: "Akses dokumen panduan, jaminan mutu, dan peraturan departemen.",
      keywords: "dokumen panduan sop mutu peraturan pedoman",
    },
    {
      id: "pesanruang", name: "Pesan Ruang", href: "./pesanruang/", logo: "assets/logo-pesanruang.png",
      badge: "Versi baru", // Pesan Ruang v2 (Supabase MyDTGD, login tunggal portal; agenda publik untuk layar TV; dosen & tendik memesan)
      full: "Manajemen & Pemesanan Ruang", category: "layanan", accent: "#c53030",
      desc: "Cek ketersediaan dan pesan ruang departemen dengan mudah.",
      keywords: "ruang pesan booking kelas rapat jadwal",
    },
    {
      id: "sigma", name: "SIGMA", href: "./sigma/", logo: "assets/logo-sigma.png",
      badge: "Versi baru", // SIGMA v2 (Supabase, login tunggal portal; superadmin + pengirim THL), antrean kirim via GAS official
      full: "Manajemen Broadcast & Angket", category: "layanan", accent: "#eb7001",
      desc: "Broadcast informasi, newsletter, dan survei untuk alumni dan mitra.",
      keywords: "broadcast angket survei newsletter alumni email",
    },
    {
      id: "laporgeodesi", name: "Lapor Geodesi", href: "./laporgeodesi/", logo: "assets/logo-laporgeodesi.png",
      badge: "Versi baru", // Lapor Geodesi v2 (Supabase, login tunggal portal; dosen, tendik & mahasiswa)
      full: "Aspirasi, Pengaduan & Transparansi", category: "layanan", accent: "#b7791f",
      desc: "Sampaikan aduan & aspirasi, pantau pelanggaran ujian, dan ajukan transparansi nilai.",
      keywords: "lapor aspirasi pengaduan pelanggaran transparansi",
    },
  ];

  /* ---------------------------------------------------------------------- */
  /* 2b. PERAN & HAK LIHAT LAYANAN                                           */
  /* ---------------------------------------------------------------------- */
  // Matriks dasar: peran -> layanan yang ditampilkan di portal.
  // Akses tambahan per orang (mis. tendik yang menjadi admin SIPINTAS) datang dari server
  // lewat kolom akses_tambahan / admin_aplikasi, sehingga tidak perlu mengubah kode ini.
  const ALL_SERVICE_IDS = [
    "sipintas", "mhshub", "siporto", "sistemasisten", "akurasi", "sirisma", "jurnalhub",
    "sicapai", "dokumengeodesi", "pesanruang", "sigma", "laporgeodesi",
  ];
  const ROLE_ACCESS = {
    superadmin: ALL_SERVICE_IDS,
    dosen: ALL_SERVICE_IDS.filter((id) => id !== "sigma" && id !== "jurnalhub" && id !== "mhshub"), // AKURASI terbuka untuk semua dosen (22 Nov 2026); Hub dosen ada di SIRISMA
    tendik: ["sicapai", "pesanruang", "laporgeodesi"],
    mahasiswa: ["sistemasisten", "jurnalhub", "dokumengeodesi", "laporgeodesi"],
    thl: ["sistemasisten"], // THL mengisi logbook (+ Tracker Media untuk tim media) di Sistem Asisten
    tamu: ["sipintas"],
    pengguna: [], // terdaftar tanpa jenis (mis. akun bersama) — hanya aplikasi yang diberikan per orang
  };
  const ROLE_LABEL = {
    superadmin: "Superadmin", dosen: "Dosen", tendik: "Tendik",
    mahasiswa: "Mahasiswa", thl: "THL", tamu: "Tamu", pengguna: "Pengguna",
  };

  /** Samakan variasi teks status di spreadsheet ("Dosen", "Admin", "Tenaga Kependidikan", ...). */
  function normalizeRole(raw) {
    const r = String(raw || "").toLowerCase().trim();
    if (!r) return "";
    if (/super\s*admin|^admin$|administrator/.test(r)) return "superadmin";
    if (/dosen|lecturer/.test(r)) return "dosen";
    if (/tendik|tenaga\s*kependidikan|staf|staff/.test(r)) return "tendik";
    if (/mahasiswa|student|asisten/.test(r)) return "mahasiswa";
    if (/thl|harian\s*lepas/.test(r)) return "thl";
    if (/tamu|guest|eksternal|external/.test(r)) return "tamu";
    return "";
  }

  /** Aplikasi core yang kartunya digabung: akses ke salah satunya menampilkan satu kartu (Hub Mahasiswa). */
  const ALIAS_KARTU = { kpdaftar: "mhshub", prggdaftar: "mhshub", skripsilog: "mhshub" };

  /** Terima array atau teks dipisah koma -> array id layanan yang valid. */
  function parseServiceList(value) {
    const list = Array.isArray(value) ? value : String(value || "").split(/[,;\n]/);
    const ids = list.map((v) => String(v).toLowerCase().replace(/\s+/g, "").trim()).map((v) => ALIAS_KARTU[v] || v);
    return ids.filter((v, i) => ALL_SERVICE_IDS.includes(v) && ids.indexOf(v) === i);
  }

  function servicesForUser(user) {
    // Bila server sudah menghitung daftar aplikasi, itulah yang dipakai (sumber kebenaran).
    if (Array.isArray(user.serverApps)) return ALL_SERVICE_IDS.filter((id) => user.serverApps.includes(id));
    const base = ROLE_ACCESS[user.role] || [];
    const extra = user.extraApps || [];
    const admin = user.adminApps || [];
    return ALL_SERVICE_IDS.filter((id) => base.includes(id) || extra.includes(id) || admin.includes(id));
  }

  /* ---------------------------------------------------------------------- */
  /* 3. UTILITAS                                                             */
  /* ---------------------------------------------------------------------- */
  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));

  /** Membuat elemen DOM tanpa innerHTML (aman dari XSS). */
  function el(tag, attrs = {}, children = []) {
    const node = document.createElement(tag);
    for (const [key, value] of Object.entries(attrs)) {
      if (value === null || value === undefined || value === false) continue;
      if (key === "class") node.className = value;
      else if (key === "text") node.textContent = value;
      else if (key === "style") Object.assign(node.style, value);
      else node.setAttribute(key, value === true ? "" : value);
    }
    (Array.isArray(children) ? children : [children]).forEach((c) => {
      if (c === null || c === undefined) return;
      node.append(c instanceof Node ? c : document.createTextNode(String(c)));
    });
    return node;
  }

  function svgIcon(pathD) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "0 0 20 20");
    svg.setAttribute("aria-hidden", "true");
    const path = document.createElementNS(ns, "path");
    path.setAttribute("d", pathD);
    path.setAttribute("fill", "none");
    path.setAttribute("stroke", "currentColor");
    path.setAttribute("stroke-width", "1.8");
    path.setAttribute("stroke-linecap", "round");
    path.setAttribute("stroke-linejoin", "round");
    svg.append(path);
    return svg;
  }
  const ARROW = "M4 10h12M11 5l5 5-5 5";

  /** Hanya izinkan URL http(s) — mencegah javascript: dan sejenisnya. */
  function safeUrl(url, fallback = "#") {
    try {
      const u = new URL(url, window.location.href);
      return u.protocol === "https:" || u.protocol === "http:" ? u.href : fallback;
    } catch (_) {
      return fallback;
    }
  }

  /** Ubah HTML menjadi teks polos tanpa mengeksekusi apa pun. */
  function htmlToText(html) {
    const doc = new DOMParser().parseFromString(String(html || ""), "text/html");
    doc.querySelectorAll("script, style, noscript, iframe").forEach((n) => n.remove());
    return (doc.body.textContent || "").replace(/\s+/g, " ").trim();
  }

  /**
   * Ambil foto pertama dari isi berita. WordPress geodesi.ugm.ac.id menulis src dengan http://
   * (diblokir browser di halaman https) sedangkan srcset sudah https:// — jadi utamakan srcset
   * dan pilih ukuran ±1024px agar ringan.
   */
  function firstImageFromHtml(html, targetWidth = 1024) {
    const doc = new DOMParser().parseFromString(String(html || ""), "text/html");
    const img = doc.querySelector("img[src], img[data-src], img[srcset]");
    if (!img) return "";
    const srcset = img.getAttribute("srcset") || img.getAttribute("data-srcset") || "";
    const candidates = srcset.split(",").map((part) => {
      const [url, w] = part.trim().split(/\s+/);
      return { url, w: parseInt(w, 10) || 0 };
    }).filter((c) => c.url);
    if (candidates.length) {
      candidates.sort((a, b) => Math.abs(a.w - targetWidth) - Math.abs(b.w - targetWidth));
      return candidates[0].url;
    }
    return img.getAttribute("data-src") || img.getAttribute("src") || "";
  }

  /** http:// -> https:// untuk domain UGM (situsnya mendukung https). */
  function upgradeHttps(url) {
    return String(url || "").replace(/^http:\/\/([a-z0-9.-]*ugm\.ac\.id)\//i, "https://$1/");
  }

  function truncate(text, max) {
    if (text.length <= max) return text;
    return text.slice(0, max).replace(/\s+\S*$/, "") + "…";
  }

  function formatDate(value) {
    // rss2json mengembalikan "YYYY-MM-DD HH:mm:ss" (UTC)
    const d = new Date(String(value || "").replace(" ", "T") + "Z");
    if (Number.isNaN(d.getTime())) return "";
    return new Intl.DateTimeFormat("id-ID", { day: "numeric", month: "long", year: "numeric" }).format(d);
  }

  function greetingByHour(hour) {
    if (hour < 11) return "Selamat pagi";
    if (hour < 15) return "Selamat siang";
    if (hour < 18) return "Selamat sore";
    return "Selamat malam";
  }

  function initials(name) {
    return String(name || "?")
      .split(/\s+/).filter(Boolean).slice(0, 2)
      .map((w) => w[0].toUpperCase()).join("");
  }

  /** Decode payload JWT (base64url, UTF-8). TIDAK memverifikasi tanda tangan. */
  function decodeJwtPayload(token) {
    const part = String(token).split(".")[1];
    if (!part) throw new Error("Token tidak valid");
    const b64 = part.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(part.length / 4) * 4, "=");
    const bytes = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
    return JSON.parse(new TextDecoder().decode(bytes));
  }

  function emailDomain(email) {
    return String(email || "").toLowerCase().split("@")[1] || "";
  }

  /** Tebakan awal dari domain; peran sebenarnya ditentukan server. */
  function roleFromEmail(email) {
    return emailDomain(email) === "mail.ugm.ac.id" ? "mahasiswa" : "dosen";
  }

  /* ---------------------------------------------------------------------- */
  /* 4. SESI                                                                 */
  /* ---------------------------------------------------------------------- */
  const Session = {
    get() {
      try {
        const raw = sessionStorage.getItem(CONFIG.SESSION_KEY);
        if (!raw) return null;
        const s = JSON.parse(raw);
        // Sesi lama (format v2.0 awal) atau kedaluwarsa dibuang
        if (!s || !s.email || !s.exp || !ROLE_ACCESS[s.role] || Date.now() >= s.exp * 1000) {
          sessionStorage.removeItem(CONFIG.SESSION_KEY);
          return null;
        }
        return s;
      } catch (_) {
        return null;
      }
    },
    set(user) {
      try { sessionStorage.setItem(CONFIG.SESSION_KEY, JSON.stringify(user)); } catch (_) { /* abaikan */ }
    },
    clear() {
      try { sessionStorage.removeItem(CONFIG.SESSION_KEY); } catch (_) { /* abaikan */ }
    },
  };

  /* ---------------------------------------------------------------------- */
  /* 5. LOGIN GOOGLE                                                         */
  /* ---------------------------------------------------------------------- */
  let gsiReady = false;
  let gsiNonce = null; // { raw, hashed } untuk login Supabase (SSO)

  /**
   * Pesan login sebagai pop-up (SweetAlert2, js/vendor). Bila pustaka gagal dimuat,
   * pesan tetap tampil di kotak #loginError di bawah tombol Google.
   * opsi: { title, icon: "error" | "warning" | "info" }
   */
  function showLoginError(message, opsi = {}) {
    const box = $("#loginError");
    if (!message) {
      if (box) { box.textContent = ""; box.hidden = true; }
      return;
    }
    if (window.google && google.accounts && google.accounts.id) google.accounts.id.disableAutoSelect();
    if (window.Swal) {
      if (box) box.hidden = true;
      hideLoginOverlay(); // overlay "Sedang masuk…" ditutup dulu agar tidak menumpuk
      Swal.fire({
        icon: opsi.icon || "error",
        title: opsi.title || "Tidak dapat masuk",
        text: message,
        confirmButtonText: "Mengerti",
        customClass: { popup: "mydtgd-alert" },
        buttonsStyling: false,
        returnFocus: false,
      });
      return;
    }
    if (!box) return;
    box.textContent = message;
    box.hidden = false;
    window.scrollTo({ top: 0, behavior: "smooth" });
  }

  function setLoginBusy(busy) {
    document.body.classList.toggle("is-busy", busy);
    $$("[data-gsi-button]").forEach((slot) => slot.setAttribute("aria-busy", String(busy)));
  }

  /* ---- Overlay "Sedang masuk…" (spinner + langkah proses) ---- */
  const LOGIN_STEPS = 3;
  let loginSlowTimer = null;

  function loginOverlay() {
    let ov = $("#loginOverlay");
    if (ov) return ov;
    const gLogo = '<svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#EA4335" d="M24 9.5c3.5 0 6.6 1.2 9.1 3.6l6.8-6.8C35.8 2.4 30.3 0 24 0 14.6 0 6.6 5.4 2.7 13.3l7.9 6.1C12.5 13.6 17.8 9.5 24 9.5z"/><path fill="#4285F4" d="M46.1 24.5c0-1.6-.1-3.1-.4-4.5H24v9h12.4c-.5 2.9-2.2 5.3-4.6 6.9l7.4 5.7c4.3-4 6.9-9.9 6.9-17.1z"/><path fill="#FBBC05" d="M10.6 28.6c-.5-1.4-.8-3-.8-4.6s.3-3.2.8-4.6l-7.9-6.1C1 16.6 0 20.2 0 24s1 7.4 2.7 10.7l7.9-6.1z"/><path fill="#34A853" d="M24 48c6.5 0 11.9-2.1 15.9-5.8l-7.4-5.7c-2.1 1.4-4.8 2.3-8.5 2.3-6.2 0-11.5-4.1-13.4-9.9l-7.9 6.1C6.6 42.6 14.6 48 24 48z"/></svg>';
    ov = el("div", { class: "login-overlay", id: "loginOverlay", role: "dialog", "aria-modal": "true", "aria-labelledby": "loginOverlayTitle" });
    const spinner = el("div", { class: "login-spinner" });
    const g = el("span", { class: "g" });
    g.innerHTML = gLogo; // SVG statis milik halaman ini (bukan data dari luar)
    spinner.append(g);
    ov.append(el("div", { class: "login-overlay-card" }, [
      spinner,
      el("h2", { id: "loginOverlayTitle", text: "Sedang masuk…" }),
      el("p", { class: "login-step", id: "loginStep", role: "status", "aria-live": "polite" }),
      el("p", { class: "login-email", id: "loginEmail" }),
      el("div", { class: "login-steps", "aria-hidden": "true" },
        Array.from({ length: LOGIN_STEPS }, () => el("span"))),
      el("p", { class: "login-slow", id: "loginSlow", hidden: true },
        "Koneksi sedang lambat, mohon tunggu sebentar…"),
    ]));
    document.body.append(ov);
    return ov;
  }

  function setLoginStep(index, text) {
    const ov = loginOverlay();
    $("#loginStep", ov).textContent = text;
    $$(".login-steps span", ov).forEach((s, i) => s.classList.toggle("is-on", i < index));
  }

  function showLoginOverlay(email) {
    const ov = loginOverlay();
    ov.classList.remove("is-done");
    $("#loginOverlayTitle", ov).textContent = "Sedang masuk…";
    $("#loginEmail", ov).textContent = email || "";
    $("#loginSlow", ov).hidden = true;
    setLoginStep(1, "Memverifikasi akun Google…");
    setLoginBusy(true);
    ov.classList.add("is-open");
    clearTimeout(loginSlowTimer);
    loginSlowTimer = setTimeout(() => { $("#loginSlow", ov).hidden = false; }, 8000);
  }

  function hideLoginOverlay() {
    clearTimeout(loginSlowTimer);
    setLoginBusy(false);
    const ov = $("#loginOverlay");
    if (ov) ov.classList.remove("is-open");
  }

  /** Bungkus proses login: overlay tampil sejak Google mengembalikan token sampai selesai. */
  async function handleCredential(response) {
    let email = "";
    try { email = decodeJwtPayload(response.credential).email || ""; } catch (_) { /* abaikan */ }
    showLoginOverlay(email);
    let result;
    try {
      result = await prosesLogin(response);
    } finally {
      if (result === "redirect") {
        // Halaman akan berpindah (mis. kembali ke SIPINTAS): overlay dibiarkan tampil
        setLoginStep(LOGIN_STEPS, "Membuka aplikasi…");
      } else if (result === "ok") {
        const ov = loginOverlay();
        ov.classList.add("is-done");
        $("#loginOverlayTitle", ov).textContent = "Berhasil masuk";
        setLoginStep(LOGIN_STEPS, "Menampilkan layanan Anda…");
        setTimeout(hideLoginOverlay, 550);
      } else {
        hideLoginOverlay();
      }
    }
  }

  /** Profil portal dari Supabase (core.portal_saya): status akun, peran, kartu aplikasi + level, matriks pratinjau. */
  async function profilPortal() {
    const { data, error } = await MyDTGD.db.schema("core").rpc("portal_saya");
    if (error) throw error;
    return data || { status: "tanpa_sesi" };
  }

  /** Bentuk sesi portal dari hasil core.portal_saya. */
  function userDariProfil(p, ekstra = {}) {
    const apps = Array.isArray(p.apps) ? p.apps : [];
    const role = ROLE_ACCESS[p.peran] ? p.peran : (normalizeRole(p.peran) || "pengguna");
    const preview = {};
    if (p.pratinjau && typeof p.pratinjau === "object") {
      PREVIEW_ROLES.forEach((r) => { if (Array.isArray(p.pratinjau[r])) preview[r] = parseServiceList(p.pratinjau[r]); });
    }
    return {
      email: p.email,
      name: p.nama || p.email,
      fullName: p.nama_gelar || p.nama || p.email,
      picture: ekstra.picture || "",
      role,
      jenis: Array.isArray(p.jenis) ? p.jenis : [],
      jabatan: p.jabatan || null,
      serverApps: parseServiceList(apps.map((a) => a.id)),
      extraApps: [],
      adminApps: parseServiceList(apps.filter((a) => a.level === "admin" || a.level === "superadmin").map((a) => a.id)),
      preview: Object.keys(preview).length ? preview : null,
      // Sesi portal hanya cermin tampilan; keabsahan sebenarnya = sesi Supabase (diperiksa ulang tiap halaman dimuat)
      exp: Math.floor(Date.now() / 1000) + 12 * 3600,
      verified: true,
      sso: true,
    };
  }

  /** Pesan untuk akun yang tidak bisa masuk (hasil core.portal_saya / hook Supabase). */
  function tampilStatusAkun(status, email) {
    const em = email || "Anda";
    if (status === "nonaktif") {
      return showLoginError(`Akun ${em} sudah tidak aktif di MyDTGD (misalnya karena sudah lulus). Hubungi admin departemen bila ini keliru.`,
        { title: "Akun tidak aktif", icon: "warning" });
    }
    if (status === "kedaluwarsa") {
      return showLoginError(`Masa akses akun tamu ${em} sudah berakhir. Hubungi admin yang mendaftarkan Anda bila masih memerlukan akses.`,
        { title: "Masa akses berakhir", icon: "warning" });
    }
    if (status === "ditolak") {
      return showLoginError(`Email ${em} belum terdaftar di MyDTGD atau sudah tidak aktif. Hubungi admin departemen.`,
        { title: "Akun belum terdaftar", icon: "warning" });
    }
    return showLoginError(`Email ${em} belum terdaftar di MyDTGD. Hubungi admin departemen.`,
      { title: "Akun belum terdaftar", icon: "warning" });
  }

  async function prosesLogin(response) {
    showLoginError("");
    let email = "";
    try {
      const claims = decodeJwtPayload(response.credential);
      email = claims.email || "";
      if (!claims.email_verified) {
        showLoginError("Email akun Google ini belum terverifikasi. Silakan masuk dengan akun UGM Anda.",
          { title: "Akun tidak dapat digunakan", icon: "error" });
        return;
      }
      if (!window.MyDTGD || !gsiNonce) {
        showLoginError("Modul login MyDTGD tidak termuat. Periksa koneksi internet lalu muat ulang halaman.",
          { title: "Gagal masuk", icon: "error" });
        return;
      }

      // 1. Masuk ke Supabase dengan id_token Google (hook "Before User Created" menolak email yang belum terdaftar)
      setLoginStep(1, "Memeriksa hak akses MyDTGD…");
      const sso = await MyDTGD.masuk(response.credential, gsiNonce.raw);
      if (sso.error) {
        const m = String(sso.error.message || sso.error);
        console.warn("[MyDTGD] Login Supabase ditolak:", m);
        if (/terdaftar|berakhir|403|hook/i.test(m)) tampilStatusAkun("ditolak", email);
        else showLoginError("Login tidak dapat diproses saat ini. Silakan coba lagi beberapa saat lagi.", { title: "Gagal masuk", icon: "error" });
        return;
      }

      // 2. Status akun + aplikasi dari database (satu-satunya sumber hak akses)
      const p = await profilPortal();
      if (!p || p.status !== "ok") {
        await MyDTGD.keluar();
        tampilStatusAkun(p && p.status, email);
        return;
      }
      const user = userDariProfil(p, { picture: claims.picture });
      if (!servicesForUser(user).length) {
        await MyDTGD.keluar();
        showLoginError(`Akun ${email} terdaftar, tetapi belum memiliki akses ke layanan apa pun. Hubungi admin departemen.`,
          { title: "Belum ada akses layanan", icon: "warning" });
        return;
      }

      setLoginStep(2, "Menyiapkan sesi layanan…");
      Session.set(user);
      render();
      const next = MyDTGD.nextAman(new URLSearchParams(location.search).get("next"));
      if (next) { location.assign(next); return "redirect"; }
      navigate("#layanan");
      return "ok";
    } catch (err) {
      if (window.MyDTGD) MyDTGD.keluar();
      console.error("[MyDTGD] Login gagal:", err);
      showLoginError("Terjadi kesalahan saat memproses login. Silakan coba lagi.", { title: "Gagal masuk", icon: "error" });
    }
  }

  /**
   * Saat halaman dimuat: samakan tampilan portal dengan sesi Supabase.
   *  - ada sesi Supabase → ambil ulang profil (perubahan akses oleh admin langsung terlihat; tab baru langsung masuk);
   *  - tidak ada sesi    → sesi portal lama dibuang.
   */
  async function pulihkanSesi() {
    if (!window.MyDTGD) return;
    const lama = Session.get();
    let s = null;
    try { s = await MyDTGD.sesi(); } catch (_) { s = null; }
    if (!s) {
      if (lama) { Session.clear(); render(); applyView(false); }
      return;
    }
    try {
      const p = await profilPortal();
      if (!p || p.status !== "ok") {
        await MyDTGD.keluar();
        if (lama) { Session.clear(); render(); applyView(false); }
        if (p && p.status !== "tanpa_sesi") tampilStatusAkun(p.status, p.email);
        return;
      }
      const meta = (s.user && s.user.user_metadata) || {};
      const user = userDariProfil(p, { picture: (lama && lama.picture) || meta.avatar_url || meta.picture });
      const sidik = (u) => u && JSON.stringify([u.email, u.role, u.serverApps, u.adminApps, u.preview, u.fullName]);
      Session.set(user);
      if (sidik(lama) !== sidik(user)) {
        render();
        // Baru masuk dari tab lain → langsung ke Layanan Saya; selain itu tetap di tampilan sekarang
        if (!lama && !location.hash) navigate("#layanan"); else applyView(false);
      }
    } catch (err) {
      console.warn("[MyDTGD] Profil portal tidak dapat dimuat ulang:", err && (err.message || err));
    }
  }

  async function initGoogle() {
    if (gsiReady || !(window.google && google.accounts && google.accounts.id)) return;
    gsiReady = true;

    // Nonce untuk login Supabase: Google menerima hash-nya, Supabase menerima nilai mentahnya
    if (window.MyDTGD) {
      try { gsiNonce = await MyDTGD.buatNonce(); } catch (e) { console.warn("[MyDTGD] Nonce gagal dibuat:", e); }
    }

    google.accounts.id.initialize({
      client_id: CONFIG.GOOGLE_CLIENT_ID,
      nonce: gsiNonce ? gsiNonce.hashed : undefined,
      callback: handleCredential,
      auto_select: false,
      cancel_on_tap_outside: true,
      context: "signin",
      ux_mode: "popup",
      itp_support: true,
    });

    // Setiap elemen [data-gsi-button] (header, hero, ajakan bawah) menjadi tombol Google resmi.
    // Opsi per tombol diambil dari atribut data-gsi-*.
    $$("[data-gsi-button]").forEach((slot) => {
      slot.textContent = "";
      google.accounts.id.renderButton(slot, {
        type: "standard",
        theme: slot.dataset.gsiTheme || "filled_blue",
        size: slot.dataset.gsiSize || "large",
        shape: "pill",
        text: slot.dataset.gsiText || "signin_with",
        logo_alignment: "left",
        locale: "id",
        width: Number(slot.dataset.gsiWidth) || 240,
      });
    });
  }

  function waitForGoogle() {
    if (window.google && google.accounts && google.accounts.id) return initGoogle();
    const script = $("#gsiClient");
    if (script) {
      script.addEventListener("load", initGoogle, { once: true });
      script.addEventListener("error", () => {
        $$("[data-gsi-button]").forEach((slot) => {
          slot.textContent = "Tombol Google gagal dimuat. Periksa koneksi lalu muat ulang halaman.";
        });
      }, { once: true });
    }
  }

  function logout() {
    Session.clear();
    if (window.MyDTGD) MyDTGD.keluar(); // akhiri juga sesi SSO di semua aplikasi
    if (window.google && google.accounts && google.accounts.id) google.accounts.id.disableAutoSelect();
    closeUserMenu();
    render();
    navigate("#beranda");
  }

  /* ---------------------------------------------------------------------- */
  /* 5b. TAMPILAN: BERANDA vs LAYANAN SAYA                                   */
  /* ---------------------------------------------------------------------- */
  // Tamu selalu melihat beranda. Pengguna yang sudah login bisa bolak-balik
  // antara "Beranda" (#beranda, #tentang) dan "Layanan Saya" (#layanan) tanpa keluar.
  const HOME_HASHES = ["#beranda", "#tentang"];

  function viewFor(hash, member) {
    if (!member) return "home";
    if (HOME_HASHES.includes(hash)) return "home";
    if (hash === "#berita") return document.body.classList.contains("show-home") ? "home" : "apps";
    return "apps";
  }

  function applyView(scroll = true) {
    const member = document.body.classList.contains("is-member");
    const hash = window.location.hash;
    const view = viewFor(hash, member);
    document.body.classList.toggle("show-home", view === "home");
    document.body.classList.toggle("show-apps", view === "apps");
    setNavActive(navTarget(view, hash));
    if (typeof slideshowResume === "function") slideshowResume();
    if (!scroll) return;
    navLockUntil = Date.now() + 900; // selama gulir halus, sorotan mengikuti tautan yang diklik
    const target = hash && hash !== "#beranda" && hash !== "#layanan" ? $(hash) : null;
    if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
    else window.scrollTo({ top: 0, behavior: "smooth" });
  }

  /* ---- Sorotan menu atas: Beranda / Layanan Saya / Berita / Tentang ---- */
  // Urutan bagian per tampilan; sorotan mengikuti bagian yang sedang dilihat saat menggulir.
  const NAV_SECTIONS = { home: ["#beranda", "#berita", "#tentang"], apps: ["#layanan", "#berita"] };
  let navLockUntil = 0;

  function setNavActive(hash) {
    $$("#mainNav a[href^='#']").forEach((a) => {
      if (a.getAttribute("href") === hash) a.setAttribute("aria-current", "page");
      else a.removeAttribute("aria-current");
    });
  }

  function navTarget(view, hash) {
    if (view === "apps") return hash === "#berita" ? "#berita" : "#layanan";
    return hash === "#berita" || hash === "#tentang" ? hash : "#beranda";
  }

  function scrollSpy() {
    if (Date.now() < navLockUntil) return;
    const view = document.body.classList.contains("show-apps") ? "apps" : "home";
    const ids = NAV_SECTIONS[view].filter((id) => { const s = $(id); return s && s.getClientRects().length; });
    if (!ids.length) return;
    const garis = window.innerHeight * 0.35;
    let aktif = ids[0];
    ids.forEach((id) => { if ($(id).getBoundingClientRect().top <= garis) aktif = id; });
    // Sudah di dasar halaman: bagian terakhir (mis. "Tentang" yang pendek) ikut tersorot
    if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4) aktif = ids[ids.length - 1];
    setNavActive(aktif);
  }

  function navigate(hash) {
    if (window.location.hash === hash) applyView();
    else window.location.hash = hash; // memicu hashchange -> applyView
  }

  /* ---------------------------------------------------------------------- */
  /* 6. RENDER TAMPILAN                                                      */
  /* ---------------------------------------------------------------------- */
  let activeCategory = "all";
  let searchTerm = "";
  let visibleServices = [];
  let previewRole = null; // "Pratinjau sebagai": hanya mengubah tampilan, tidak mengubah hak akses

  const PREVIEW_ROLES = ["dosen", "tendik", "mahasiswa", "thl", "tamu"];

  function isAdminUser(user) {
    return !!user && (user.role === "superadmin" || (user.adminApps || []).length > 0);
  }

  /** Daftar aplikasi dasar untuk peran yang dipratinjau (dari server; cadangan: matriks bawaan portal). */
  function previewServices(user, role) {
    const fromServer = user.preview && user.preview[role];
    return Array.isArray(fromServer) ? fromServer : (ROLE_ACCESS[role] || []);
  }

  function setPreview(role) {
    const user = Session.get();
    previewRole = role && isAdminUser(user) ? role : null;
    activeCategory = "all";
    closeUserMenu();
    render();
    navigate("#layanan");
  }

  function renderPreviewMenu(user) {
    const menu = $("#previewMenu");
    const box = $("#previewOptions");
    menu.hidden = !isAdminUser(user);
    if (menu.hidden) { box.replaceChildren(); return; }
    const opts = [{ id: null, label: "Tampilan saya" }].concat(
      PREVIEW_ROLES.map((r) => ({ id: r, label: ROLE_LABEL[r] })));
    box.replaceChildren(...opts.map((o) => {
      const b = el("button", {
        type: "button", class: "preview-opt", role: "menuitemradio",
        "aria-pressed": String(previewRole === o.id),
      }, o.label);
      b.addEventListener("click", (e) => { e.stopPropagation(); setPreview(o.id); });
      return b;
    }));
  }

  function render() {
    const user = Session.get();
    document.body.classList.toggle("is-member", !!user);
    document.body.classList.toggle("is-guest", !user);

    if (user) {
      if (!isAdminUser(user)) previewRole = null;
      const allowed = previewRole ? previewServices(user, previewRole) : servicesForUser(user);
      visibleServices = SERVICES.filter((s) => allowed.includes(s.id));
      document.body.classList.toggle("is-previewing", !!previewRole);
      $("#previewBanner").hidden = !previewRole;
      if (previewRole) $("#previewRoleLabel").textContent = ROLE_LABEL[previewRole];
      renderPreviewMenu(user);
      renderUser(user);
      $("#heroUserName").textContent = String(user.name).split(",")[0].trim();
      renderFilters();
      renderServices();
      renderPanelPengguna(user);
      renderPengingat(user);
    } else {
      // Pastikan daftar layanan tidak tertinggal di DOM saat keluar
      visibleServices = [];
      previewRole = null;
      document.body.classList.remove("is-previewing");
      $("#previewBanner").hidden = true;
      $("#serviceGrid").replaceChildren();
      $("#filterBar").replaceChildren();
      pengingatCache = null;
      panelPaCache = null;
      if ($("#pengingat")) { $("#pengingat").hidden = true; $("#pengingatGrid").replaceChildren(); }
      if ($("#panelPengguna")) $("#panelPengguna").hidden = true;
    }
  }

  function renderUser(user) {
    const firstName = String(user.name).split(/\s+/)[0];
    const now = new Date();

    $("#greeting").textContent = greetingByHour(now.getHours());
    $("#welcomeName").textContent = firstName;
    $("#todayLabel").textContent = new Intl.DateTimeFormat("id-ID", {
      weekday: "long", day: "numeric", month: "long", year: "numeric",
    }).format(now);

    $("#userShortName").textContent = firstName;
    $("#userFullName").textContent = user.fullName || user.name;
    $("#userEmail").textContent = user.email;
    $("#userRole").textContent = ROLE_LABEL[user.role] || user.role;

    const n = visibleServices.length;
    const adminCount = visibleServices.filter((s) => (user.adminApps || []).includes(s.id)).length;
    $("#accessInfo").textContent = previewRole
      ? `Pratinjau: pengguna ${ROLE_LABEL[previewRole]} pada umumnya melihat ${n} layanan.` +
        (n ? "" : " Peran ini tidak punya akses dasar; aksesnya diberikan per orang di Pengguna & Akses.")
      : `Anda masuk sebagai ${ROLE_LABEL[user.role] || user.role} dan memiliki akses ke ${n} layanan` +
        (adminCount ? `, termasuk ${adminCount} sebagai admin.` : ".");

    const avatar = $("#userAvatar");
    avatar.replaceChildren();
    const pic = safeUrl(user.picture, "");
    if (pic.startsWith("https://")) {
      const img = el("img", { src: pic, alt: "", referrerpolicy: "no-referrer" });
      img.addEventListener("error", () => avatar.replaceChildren(initials(user.name)), { once: true });
      avatar.append(img);
    } else {
      avatar.textContent = initials(user.name);
    }
  }

  function matchesSearch(svc, term) {
    if (!term) return true;
    const hay = `${svc.name} ${svc.full} ${svc.desc} ${svc.keywords}`.toLowerCase();
    return term.toLowerCase().split(/\s+/).every((t) => hay.includes(t));
  }

  function renderFilters() {
    const bar = $("#filterBar");
    // Kategori tanpa layanan yang boleh dilihat tidak ditampilkan
    const cats = CATEGORIES.filter((cat) =>
      cat.id === "all" || visibleServices.some((s) => s.category === cat.id));
    if (!cats.some((c) => c.id === activeCategory)) activeCategory = "all";
    // Filter hanya berguna bila layanannya cukup banyak
    bar.hidden = visibleServices.length <= 4 || cats.length <= 2;
    bar.replaceChildren(
      ...cats.map((cat) => {
        const count = cat.id === "all"
          ? visibleServices.length
          : visibleServices.filter((s) => s.category === cat.id).length;
        const btn = el("button", {
          type: "button",
          class: "filter-btn",
          role: "tab",
          "aria-selected": String(cat.id === activeCategory),
          "data-category": cat.id,
        }, [cat.label, el("span", { class: "count", text: String(count) })]);
        btn.addEventListener("click", () => {
          activeCategory = cat.id;
          $$(".filter-btn", bar).forEach((b) => b.setAttribute("aria-selected", String(b === btn)));
          renderServices();
        });
        return btn;
      })
    );
  }

  function renderServices() {
    const grid = $("#serviceGrid");
    const catLabel = Object.fromEntries(CATEGORIES.map((c) => [c.id, c.short || c.label]));

    const user = Session.get() || {};
    const adminApps = user.adminApps || [];
    const list = visibleServices.filter(
      (s) => (activeCategory === "all" || s.category === activeCategory) && matchesSearch(s, searchTerm)
    );

    grid.replaceChildren(
      ...list.map((svc, i) => {
        const card = el("article", {
          class: previewRole ? "service-card is-preview" : "service-card",
          style: { animationDelay: `${i * 35}ms` },
        });
        card.style.setProperty("--accent", svc.accent);
        if (svc.badge && !previewRole) card.append(el("span", { class: "service-new", text: svc.badge }));
        card.append(
          el("div", { class: "service-logo" },
            el("img", { src: svc.logo, alt: `Logo ${svc.name}`, loading: "lazy", decoding: "async" })),
          el("div", { class: "service-body" }, [
            el("div", { class: "service-meta" }, [
              el("h3", { text: svc.name }),
              el("span", { class: "service-tag", text: catLabel[svc.category] }),
            ]),
            !previewRole && adminApps.includes(svc.id)
              ? el("span", { class: "service-admin", text: "Anda admin di layanan ini" })
              : null,
            el("p", { class: "service-full", text: svc.full }),
            el("p", { class: "service-desc", text: svc.desc }),
            previewRole
              ? el("span", { class: "service-link", "aria-disabled": "true" }, "Pratinjau — tautan nonaktif")
              : el("a", { class: "service-link", href: svc.href, "aria-label": `Buka ${svc.name}` },
                ["Buka layanan", svgIcon(ARROW)]),
          ])
        );
        return card;
      })
    );

    $("#emptyState").hidden = list.length > 0;
    $("#emptyState").textContent = previewRole && !visibleServices.length
      ? `Peran ${ROLE_LABEL[previewRole]} tidak memiliki akses dasar. Akses diberikan per orang melalui tab Akses.`
      : "Tidak ada layanan yang cocok dengan pencarian Anda.";
  }

  /* ---------------------------------------------------------------------- */
  /* 6b. PENGINGAT UNTUK ANDA (core.ringkasan_saya) — panel bergrafik        */
  /* ---------------------------------------------------------------------- */
  // Satu panggilan RPC → angka pengingat dari SIPINTAS, Sistem Asisten, SIPORTO,
  // SIRISMA dan Pesan Ruang khusus untuk pengguna yang login. Setiap tile berisi
  // grafik kecil dan bisa diklik untuk membuka sistemnya. Tidak tampil saat pratinjau.
  const PENGINGAT_TTL_MS = 2 * 60 * 1000;
  let pengingatCache = null; // { email, at, data }
  let pengingatMemuat = null;

  const WARNA = {
    merah: "#f97066", hijau: "#32d583", biru: "#8fb8ff", emas: "#f2b705", ungu: "#b692f6",
    teal: "#5fe9d0", oranye: "#fd853a", redup: "rgba(255,255,255,.14)",
  };
  const JENIS_TA = {
    skripsi: ["Skripsi", WARNA.biru], tesis: ["Tesis", WARNA.ungu], disertasi: ["Disertasi", WARNA.emas],
    kk: ["Kemah Kerja", WARNA.hijau], kp: ["Kerja Praktik", WARNA.teal], prgg: ["PRGG", WARNA.oranye],
  };
  const NS = "http://www.w3.org/2000/svg";

  /** Elemen SVG kecil (tanpa innerHTML). */
  function sv(tag, attrs = {}, kids = []) {
    const n = document.createElementNS(NS, tag);
    Object.entries(attrs).forEach(([k, v]) => { if (v !== null && v !== undefined) n.setAttribute(k, v); });
    (Array.isArray(kids) ? kids : [kids]).forEach((k) => k && n.append(k));
    return n;
  }
  function svText(x, y, text, cls) { const t = sv("text", { x, y, class: cls, "text-anchor": "middle" }); t.textContent = text; return t; }

  /** Donut: segmen [{nilai, warna}], angka tengah + keterangan. */
  function grafikDonut(segmen, tengah, bawah) {
    const r = 34, k = 2 * Math.PI * r, total = segmen.reduce((a, s) => a + s.nilai, 0);
    const g = sv("g", { transform: "rotate(-90 44 44)" }, [
      sv("circle", { cx: 44, cy: 44, r, fill: "none", stroke: WARNA.redup, "stroke-width": 9 }),
    ]);
    let jalan = 0;
    if (total > 0) {
      segmen.filter((s) => s.nilai > 0).forEach((s) => {
        const pjg = (s.nilai / total) * k;
        const celah = segmen.filter((x) => x.nilai > 0).length > 1 ? 2.5 : 0;
        g.append(sv("circle", {
          cx: 44, cy: 44, r, fill: "none", stroke: s.warna, "stroke-width": 9, "stroke-linecap": "butt",
          "stroke-dasharray": `${Math.max(pjg - celah, 0.1)} ${k}`, "stroke-dashoffset": -jalan, class: "seg",
        }));
        jalan += pjg;
      });
    }
    return sv("svg", { viewBox: "0 0 88 88", class: "chart chart-donut", role: "img", "aria-hidden": "true" }, [
      g, svText(44, 47, tengah, "c-big"), bawah ? svText(44, 61, bawah, "c-small") : null,
    ]);
  }

  /** Bar horizontal: baris [{label, nilai, warna}]. */
  function grafikBar(baris) {
    const maks = Math.max(1, ...baris.map((b) => b.nilai));
    return el("div", { class: "chart chart-bars", "aria-hidden": "true" }, baris.map((b) =>
      el("div", { class: "bar-row" }, [
        el("span", { class: "bar-label", text: b.label }),
        el("span", { class: "bar-track" }, el("span", {
          class: "bar-fill", style: { width: `${b.nilai ? Math.max(6, (b.nilai / maks) * 100) : 0}%`, background: b.warna } })),
        el("b", { class: "bar-val", text: String(b.nilai) }),
      ])));
  }

  /** Titik 7 hari (Sen–Min): hari terisi diisi warna, hari ini diberi cincin. */
  function grafikMinggu(senin, terisi, hariIni) {
    const set = new Set(terisi || []);
    const nama = ["Sen", "Sel", "Rab", "Kam", "Jum", "Sab", "Min"];
    const d0 = new Date(`${senin}T00:00:00`);
    return el("div", { class: "chart chart-week", "aria-hidden": "true" }, nama.map((n, i) => {
      const d = new Date(d0); d.setDate(d0.getDate() + i);
      const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
      return el("span", { class: "day" + (set.has(iso) ? " is-on" : "") + (iso === hariIni ? " is-today" : "") + (iso > hariIni ? " is-future" : "") },
        [el("i"), el("small", { text: n })]);
    }));
  }

  /** Batang bertumpuk + legenda. */
  function grafikTumpuk(segmen) {
    const total = segmen.reduce((a, s) => a + s.nilai, 0);
    return el("div", { class: "chart chart-stack", "aria-hidden": "true" }, [
      el("div", { class: "stack-track" }, total ? segmen.filter((s) => s.nilai).map((s) =>
        el("span", { style: { flexGrow: String(s.nilai), background: s.warna } })) : []),
      el("div", { class: "stack-legend" }, segmen.map((s) =>
        el("span", {}, [el("i", { style: { background: s.warna } }), `${s.label} `, el("b", { text: String(s.nilai) })]))),
    ]);
  }

  /** Garis waktu hari ini (07.00–20.00, melebar bila ada agenda di luar jam itu) + penanda "sekarang". */
  function grafikWaktu(daftar, jamSekarang) {
    const menit = (t) => { const [h, m] = String(t).split(":").map(Number); return h * 60 + m; };
    const awal = Math.min(7, ...(daftar || []).map((a) => Math.floor(menit(a.mulai) / 60)));
    const akhir = Math.max(20, ...(daftar || []).map((a) => Math.ceil(menit(a.selesai) / 60)));
    const MULAI = awal * 60, SELESAI = Math.min(24, akhir) * 60, rentang = SELESAI - MULAI;
    const persen = (t) => Math.min(100, Math.max(0, ((menit(t) - MULAI) / rentang) * 100));
    const now = jamSekarang ? menit(jamSekarang) : null;
    const jalur = el("div", { class: "tl-track" });
    for (let h = awal; h <= Math.min(24, akhir); h += 1) {
      jalur.append(el("span", { class: "tl-tick" + (h % 2 ? " minor" : ""), style: { left: `${((h * 60 - MULAI) / rentang) * 100}%` } },
        h % 2 ? null : el("small", { text: String(h).padStart(2, "0") })));
    }
    (daftar || []).forEach((a) => {
      const kiri = persen(a.mulai), kanan = persen(a.selesai);
      if (kanan <= 0 || kiri >= 100) return;
      const lewat = now !== null && menit(a.selesai) <= now;
      const blok = el("span", {
        class: "tl-blok" + (lewat ? " is-past" : "") + (now !== null && menit(a.mulai) <= now && now < menit(a.selesai) ? " is-now" : "")
          + (a.peran === "undangan" ? " is-undangan" : ""),
        style: { left: `${kiri}%`, width: `${Math.max(kanan - kiri, 1.2)}%` },
        title: `${jamTitik(a.mulai)}–${jamTitik(a.selesai)} · ${a.ruang} · ${a.acara}${a.peran === "undangan" ? " (undangan)" : ""}`,
      }, el("em", { text: a.acara }));
      jalur.append(blok);
    });
    if (now !== null && now >= MULAI && now <= SELESAI) {
      jalur.append(el("span", { class: "tl-now", style: { left: `${((now - MULAI) / rentang) * 100}%` } }, el("small", { text: "sekarang" })));
    }
    return el("div", { class: "chart chart-time", "aria-hidden": "true" }, jalur);
  }

  function tanggalPendek(iso) {
    if (!iso) return "";
    const d = new Date(`${iso}T00:00:00`);
    const hari = new Date(); hari.setHours(0, 0, 0, 0);
    const selisih = Math.round((d - hari) / 86400000);
    if (selisih === 0) return "hari ini";
    if (selisih === 1) return "besok";
    return new Intl.DateTimeFormat("id-ID", { weekday: "short", day: "numeric", month: "short" }).format(d);
  }
  const jamTitik = (t) => String(t || "").replace(":", ".");
  const STATUS_TEKS = { warn: "Perlu tindakan", ok: "Beres", info: "Info" };

  /** Satu tile pengingat (seluruh tile = tautan). */
  function tilePengingat(o) {
    const t = el("a", {
      class: `tile tone-${o.tone || "info"}${o.lebar ? " tile-wide" : ""}${previewRole ? " is-preview" : ""}`,
      href: previewRole ? null : o.href, // pratinjau: tautan dinonaktifkan (sama dengan kartu layanan)
      "aria-disabled": previewRole ? "true" : null,
      "aria-label": `${o.label}: ${o.judul}. ${o.detail || ""}`,
    });
    t.append(
      el("div", { class: "tile-head" }, [
        el("span", { class: "tile-label", text: o.label }),
        el("span", { class: "tile-status" }, [el("i"), STATUS_TEKS[o.tone] || "Info"]),
      ]),
      el("div", { class: "tile-body" }, [
        o.grafik || null,
        el("div", { class: "tile-text" }, [
          el("strong", { text: o.judul }),
          o.detail ? el("p", { text: o.detail }) : null,
        ]),
      ]),
      previewRole
        ? el("span", { class: "tile-cta", text: "Tautan nonaktif saat pratinjau" })
        : el("span", { class: "tile-cta" }, [o.cta || "Buka", svgIcon(ARROW)]),
    );
    return t;
  }

  /** Ubah hasil RPC menjadi tile; hanya untuk aplikasi yang tampil di portal pengguna. */
  function susunPengingat(d) {
    const ada = (id) => visibleServices.some((s) => s.id === id);
    const out = [];
    const galat = (label, href) => ({ label, href, tone: "info", judul: "Data belum bisa dimuat",
      detail: "Buka sistemnya untuk melihat langsung.", grafik: grafikDonut([], "–", null) });

    // 1. Penilaian → SIPINTAS
    if (d.penilaian && ada("sipintas")) {
      const p = d.penilaian, L = "Penilaian", href = "./sipintas/index.html#/";
      if (p.galat) out.push(galat(L, href));
      else {
        const rin = Object.entries(p.rincian || {});
        const seg = rin.map(([k, n]) => ({ nilai: n, warna: (JENIS_TA[k] || [k, WARNA.biru])[1] }));
        out.push(p.menunggu > 0 ? {
          label: L, href, tone: "warn", cta: "Nilai sekarang",
          grafik: grafikDonut(seg, String(p.menunggu), "menunggu"),
          judul: `${p.menunggu} penilaian menunggu Anda`,
          detail: [rin.map(([k, n]) => `${(JENIS_TA[k] || [k])[0]} ${n}`).join(" · "),
                   p.ujian_terdekat ? `Ujian terdekat ${tanggalPendek(p.ujian_terdekat)}` : ""].filter(Boolean).join(" — "),
        } : {
          label: L, href, tone: "ok", cta: "Buka SIPINTAS",
          grafik: grafikDonut([{ nilai: 1, warna: WARNA.hijau }], "0", "menunggu"),
          judul: "Semua penilaian beres", detail: "Tidak ada penilaian yang menunggu Anda.",
        });
      }
    }

    // 2. Asisten → Sistem Asisten (yang perlu tindakan didahulukan)
    if (d.asisten && ada("sistemasisten")) {
      const a = d.asisten, L = "Asisten", base = "./sistemasisten/index.html";
      const per = a.periode ? `Periode ${a.periode}` : "";
      const calon = [];
      if (a.galat) calon.push(galat(L, `${base}#/`));
      if (a.dosen) {
        const x = a.dosen;
        const bar = grafikBar([
          { label: "Pendaftar", nilai: x.pendaftar_menunggu, warna: WARNA.emas },
          { label: "Logbook", nilai: x.logbook_belum_dicek, warna: WARNA.merah },
          { label: "Asisten", nilai: x.asisten_aktif, warna: WARNA.ungu },
        ]);
        if (x.pendaftar_menunggu > 0) calon.push({ tone: "warn", grafik: bar, cta: "Tinjau pendaftar", href: `${base}#/pendaftar`,
          judul: `${x.pendaftar_menunggu} pendaftar menunggu keputusan`,
          detail: [per, x.logbook_belum_dicek ? `${x.logbook_belum_dicek} logbook belum dicek` : ""].filter(Boolean).join(" · ") });
        else if (x.logbook_belum_dicek > 0) calon.push({ tone: "warn", grafik: bar, cta: "Cek logbook", href: `${base}#/monitor`,
          judul: "Cek logbook asisten Anda!", detail: `${x.logbook_belum_dicek} entri 14 hari terakhir belum diberi catatan` });
        else calon.push({ tone: "ok", grafik: bar, cta: "Buka monitor", href: `${base}#/monitor`,
          judul: x.asisten_aktif ? `${x.asisten_aktif} asisten aktif, logbook sudah dicek` : "Belum ada asisten di kelas Anda", detail: per });
      }
      if (a.asisten) {
        const x = a.asisten, minggu = grafikMinggu(a.senin, x.hari_terisi, a.hari_ini);
        calon.push(x.logbook_minggu_ini > 0
          ? { tone: "ok", grafik: minggu, href: `${base}#/logbook`, cta: "Buka logbook",
              judul: `${x.logbook_minggu_ini} logbook asisten minggu ini`, detail: `Asisten di ${x.kelas} kelas · ${per}` }
          : { tone: "warn", grafik: minggu, href: `${base}#/logbook`, cta: "Isi logbook",
              judul: "Isi logbook asisten Anda", detail: "Belum ada logbook minggu ini (hanya bisa diisi untuk hari ini atau ke depan)." });
      }
      if (a.thl) {
        const x = a.thl, minggu = grafikMinggu(a.senin, x.hari_terisi, a.hari_ini);
        const jam = Number(x.jam_minggu_ini || 0).toLocaleString("id-ID", { maximumFractionDigits: 1 });
        calon.push(x.logbook_hari_ini
          ? { tone: "ok", grafik: minggu, href: `${base}#/thl`, cta: "Buka logbook THL", judul: "Logbook THL hari ini sudah diisi", detail: `${jam} jam kerja minggu ini` }
          : { tone: "warn", grafik: minggu, href: `${base}#/thl`, cta: "Buka presensi", judul: "Lengkapi presensi THL hari ini", detail: `Presensi datang, lalu pulang sambil mengisi logbook · ${jam} jam minggu ini` });
      }
      if (!calon.length) calon.push({ tone: "info", href: `${base}#/`, cta: "Buka Sistem Asisten",
        grafik: grafikDonut([], "–", null), judul: "Tidak ada kelas asisten Anda", detail: per || "Periode asisten belum dibuka." });
      out.push({ label: L, ...(calon.find((c) => c.tone === "warn") || calon[0]) });
    }

    // 3. Portofolio → SIPORTO
    if (d.portofolio && ada("siporto")) {
      const p = d.portofolio, L = "Portofolio", base = "./siporto/index.html";
      const sem = p.label_semester || p.semester || "";
      if (p.galat) out.push(galat(L, `${base}#/`));
      else {
        const sudah = Math.max(0, p.mk_diampu - p.belum);
        const ring = grafikDonut(p.mk_diampu ? [{ nilai: sudah, warna: WARNA.hijau }, { nilai: p.belum, warna: WARNA.redup }] : [],
          p.mk_diampu ? `${sudah}/${p.mk_diampu}` : "–", p.mk_diampu ? "selesai" : null);
        out.push(p.belum > 0
          ? { label: L, tone: "warn", grafik: ring, href: `${base}#/buat`, cta: "Buat portofolio",
              judul: `${p.belum} MK belum dibuat portofolionya`, detail: sem }
          : p.mk_diampu > 0
            ? { label: L, tone: "ok", grafik: ring, href: `${base}#/porto`, cta: "Lihat portofolio", judul: "Portofolio semester ini lengkap", detail: sem }
            : { label: L, tone: "info", grafik: ring, href: `${base}#/`, cta: "Buka SIPORTO", judul: "Belum ada MK Anda semester ini", detail: sem });
      }
    }

    // 4. Riset → SIRISMA
    if (d.riset && ada("sirisma")) {
      const r = d.riset, L = "Riset", href = "./sirisma/index.html#/monitor";
      if (r.galat) out.push(galat(L, href));
      else {
        const lancar = Math.max(0, r.berjalan - r.perlu_update);
        const tumpuk = grafikTumpuk([
          { label: "Perlu update", nilai: r.perlu_update, warna: WARNA.merah },
          { label: "Berjalan", nilai: lancar, warna: WARNA.biru },
          { label: "Terbit " + new Date().getFullYear(), nilai: r.terbit_tahun_ini, warna: WARNA.hijau },
        ]);
        const perlu = r.perlu_update > 0 || r.cek_urutan > 0;
        out.push({
          label: L, href, grafik: tumpuk, tone: perlu ? "warn" : "info",
          cta: perlu ? "Perbarui status" : r.berjalan ? "Pantau artikel" : "Catat artikel",
          judul: perlu ? "Update/track riset Anda" : r.berjalan ? `${r.berjalan} artikel sedang berjalan` : "Catat riset Anda",
          detail: [r.perlu_update ? `${r.perlu_update} artikel belum diperbarui > 30 hari` : "",
                   r.cek_urutan ? `${r.cek_urutan} perlu cek urutan penulis` : "",
                   !perlu && !r.berjalan ? "Belum ada artikel berjalan." : ""].filter(Boolean).join(" · "),
        });
      }
    }

    // 5. Agenda hari ini → Pesan Ruang (tile lebar dengan garis waktu)
    if (d.agenda && ada("pesanruang")) {
      const g = d.agenda, L = "Agenda hari ini", href = "./pesanruang/";
      if (g.galat) out.push({ ...galat(L, href), lebar: true });
      else {
        const b = g.berikutnya;
        out.push({
          label: L, href, lebar: true, cta: "Lihat agenda lengkap",
          tone: g.agenda_saya > 0 ? (b ? "info" : "ok") : "ok",
          grafik: grafikWaktu(g.daftar || [], g.jam_sekarang),
          judul: g.agenda_saya > 0
            ? `${g.agenda_saya} agenda Anda hari ini${g.agenda_undangan > 0 ? ` (${g.agenda_undangan === g.agenda_saya ? "semuanya" : g.agenda_undangan} undangan)` : ""}`
            : "Tidak ada agenda Anda hari ini",
          detail: [b ? `${b.berlangsung ? "Berlangsung" : "Berikutnya"}: ${jamTitik(b.mulai)}–${jamTitik(b.selesai)} · ${b.ruang} · ${b.acara}${b.peran === "undangan" ? " (undangan)" : ""}`
                     : g.agenda_saya > 0 ? "Agenda Anda hari ini sudah selesai." : "",
                   `${g.agenda_departemen} kegiatan di departemen hari ini`].filter(Boolean).join(" — "),
        });
      }
    }
    return out;
  }

  /**
   * Data CONTOH untuk "Pratinjau sebagai": menunjukkan bentuk panel untuk peran tsb
   * tanpa memperlihatkan data pribadi siapa pun. Selalu diberi label "contoh".
   */
  function contohRingkasan(peran) {
    const iso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
    const hari = new Date(); hari.setHours(0, 0, 0, 0);
    const senin = new Date(hari); senin.setDate(hari.getDate() - ((hari.getDay() + 6) % 7));
    const geser = (d, n) => { const x = new Date(d); x.setDate(d.getDate() + n); return iso(x); };
    const sekarang = new Date();
    const jam = `${String(sekarang.getHours()).padStart(2, "0")}:${String(sekarang.getMinutes()).padStart(2, "0")}`;
    const daftar = [
      { acara: "Kuliah (contoh)", ruang: "RS.1", mulai: "09:00", selesai: "10:40" },
      { acara: "Rapat (contoh)", ruang: "III.6", mulai: "13:00", selesai: "14:30", peran: "undangan" },
    ];
    const berikut = daftar.find((a) => a.selesai > jam);
    const agenda = { agenda_saya: 2, agenda_undangan: 1, agenda_departemen: 9, daftar, jam_sekarang: jam,
      berikutnya: berikut ? { ...berikut, berlangsung: berikut.mulai <= jam } : null };
    const dasar = { senin: iso(senin), hari_ini: iso(hari), periode: "Gasal (contoh)", pendaftaran_buka: true };
    return {
      penilaian: peran === "tamu"
        ? { menunggu: 1, rincian: { skripsi: 1 }, ujian_terdekat: geser(hari, 2) }
        : { menunggu: 3, rincian: { skripsi: 2, kk: 1 }, ujian_terdekat: geser(hari, 2) },
      asisten: peran === "dosen" ? { ...dasar, dosen: { pendaftar_menunggu: 2, asisten_aktif: 4, logbook_belum_dicek: 5 } }
        : peran === "mahasiswa" ? { ...dasar, asisten: { kelas: 1, logbook_minggu_ini: 2, hari_terisi: [geser(senin, 0), geser(senin, 2)] } }
        : peran === "thl" ? { ...dasar, thl: { logbook_hari_ini: false, hari_terisi: [geser(senin, 0)], jam_minggu_ini: 8 } }
        : null,
      portofolio: { belum: 1, mk_diampu: 3, label_semester: "Semester aktif (contoh)" },
      riset: { berjalan: 3, perlu_update: 1, cek_urutan: 0, terbit_tahun_ini: 2 },
      agenda,
    };
  }

  /** Tile tanpa angka (sesi SSO belum ada / RPC gagal): tetap jadi pintasan cepat. */
  function pengingatCadangan() {
    const daftar = [
      ["sipintas", "Penilaian", "Cek penilaian yang menunggu Anda", "./sipintas/index.html#/", false],
      ["sistemasisten", "Asisten", "Cek logbook & pendaftar asisten", "./sistemasisten/index.html#/", false],
      ["siporto", "Portofolio", "Cek tanggungan portofolio MK", "./siporto/index.html#/", false],
      ["sirisma", "Riset", "Update/track riset Anda", "./sirisma/index.html#/monitor", false],
      ["pesanruang", "Agenda hari ini", "Cek agenda & jadwal ruang hari ini", "./pesanruang/", true],
    ];
    return daftar.filter(([app]) => visibleServices.some((s) => s.id === app))
      .map(([, label, judul, href, lebar]) => ({ label, judul, href, lebar, tone: "info", cta: "Buka" }));
  }

  function tampilPengingat(list, sub) {
    const wadah = $("#pengingat");
    const grid = $("#pengingatGrid");
    wadah.hidden = !list.length;
    grid.setAttribute("aria-busy", "false");
    grid.replaceChildren(...list.map(tilePengingat));
    if (sub) $("#pengingatSub").textContent = sub;
  }

  async function renderPengingat(user, paksa = false) {
    const wadah = $("#pengingat");
    if (!wadah) return;
    if (!user) { wadah.hidden = true; return; }
    wadah.classList.toggle("is-preview", !!previewRole);
    // Pratinjau: tampilkan bentuk panel untuk peran tsb dengan angka CONTOH (bukan data pribadi)
    if (previewRole) {
      return tampilPengingat(susunPengingat(contohRingkasan(previewRole)),
        `Contoh tampilan untuk ${ROLE_LABEL[previewRole]} — angka di bawah bukan data asli.`);
    }
    const cadangan = pengingatCadangan();
    if (!cadangan.length) { wadah.hidden = true; return; }

    const segar = pengingatCache && pengingatCache.email === user.email && Date.now() - pengingatCache.at < PENGINGAT_TTL_MS;
    if (segar && !paksa) return tampilPengingat(susunPengingat(pengingatCache.data), subPengingat(pengingatCache.at));

    // Kerangka memuat
    wadah.hidden = false;
    wadah.classList.add("is-loading");
    const grid = $("#pengingatGrid");
    grid.setAttribute("aria-busy", "true");
    if (!grid.children.length || paksa) {
      grid.replaceChildren(...cadangan.map((c) => el("div", { class: "tile tile-skeleton" + (c.lebar ? " tile-wide" : ""), "aria-hidden": "true" })));
    }
    $("#pengingatSub").textContent = "Memuat pengingat…";

    if (!pengingatMemuat) {
      pengingatMemuat = (async () => {
        if (!window.MyDTGD || !(await MyDTGD.sesi())) throw new Error("tanpa sesi");
        const { data, error } = await MyDTGD.db.schema("core").rpc("ringkasan_saya");
        if (error) throw error;
        return data;
      })().finally(() => { pengingatMemuat = null; });
    }
    try {
      const data = await pengingatMemuat;
      pengingatCache = { email: user.email, at: Date.now(), data };
      if (Session.get() && !previewRole) tampilPengingat(susunPengingat(data), subPengingat(pengingatCache.at));
    } catch (err) {
      console.warn("[MyDTGD] Pengingat tidak dapat dimuat:", err && (err.message || err));
      if (Session.get() && !previewRole) tampilPengingat(cadangan, "Pintasan cepat ke layanan Anda. Angka pengingat belum dapat dimuat.");
    } finally {
      wadah.classList.remove("is-loading");
    }
  }

  function subPengingat(at) {
    const jam = new Intl.DateTimeFormat("id-ID", { hour: "2-digit", minute: "2-digit" }).format(new Date(at));
    return `Ringkasan tugas & agenda Anda dari layanan MyDTGD · diperbarui ${jam}`;
  }

  /* ---------------------------------------------------------------------- */
  /* 6c. PANEL "PENGGUNA & AKSES" (khusus superadmin, ringkas)               */
  /* ---------------------------------------------------------------------- */
  let panelPaCache = null; // { at, data }
  let panelPaMemuat = null;
  const fmtAngka = (n) => Number(n || 0).toLocaleString("id-ID");

  function waktuRelatif(iso) {
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return "";
    const mnt = Math.round((Date.now() - d.getTime()) / 60000);
    if (mnt < 1) return "baru saja";
    if (mnt < 60) return `${mnt} menit lalu`;
    if (mnt < 24 * 60) return `${Math.round(mnt / 60)} jam lalu`;
    if (mnt < 7 * 24 * 60) return `${Math.round(mnt / 1440)} hari lalu`;
    return new Intl.DateTimeFormat("id-ID", { day: "numeric", month: "short", year: "numeric" }).format(d);
  }

  const TABEL_PA = { orang: "data orang", dosen: "profil dosen", tendik: "profil tendik", mahasiswa: "profil mahasiswa",
    thl: "profil THL", tamu: "profil tamu", akses: "akses aplikasi", aplikasi: "matriks aplikasi", eksekutif: "pejabat" };
  const AKSI_PA = { INSERT: "ditambah", UPDATE: "diubah", DELETE: "dihapus" };

  function isiPanelPengguna(d) {
    const mhs = d.mahasiswa || {};
    const item = (label, nilai, sub) => el("li", {}, [el("b", {}, fmtAngka(nilai)), el("span", {}, label), sub ? el("small", {}, sub) : null].filter(Boolean));
    const t = d.terakhir;
    return [
      el("div", { class: "pa-head" }, [
        el("div", { class: "pa-title" }, [
          el("span", { class: "pa-ikon", "aria-hidden": "true" }, [svgIcon("M7 9a3 3 0 100-6 3 3 0 000 6zM1.5 17a5.5 5.5 0 0111 0M13 9a2.5 2.5 0 100-5M14.5 17a5 5 0 00-2-4.1M16 17h2.5a4.5 4.5 0 00-3.4-4.4")]),
          el("div", {}, [el("h2", { id: "panelPenggunaTitle" }, "Pengguna & Akses"), el("p", {}, "Khusus superadmin · kelola orang, admin aplikasi, dan pejabat")]),
        ]),
        el("a", { class: "btn btn-sm btn-dark", href: "./pengguna/" }, ["Kelola pengguna", svgIcon(ARROW)]),
      ]),
      el("ul", { class: "pa-angka" }, [
        item("Dosen", (d.dosen || {}).aktif),
        item("Tendik", (d.tendik || {}).aktif),
        item("Mahasiswa aktif", mhs.aktif, mhs.angkatan_terbaru ? `s.d. angkatan ${mhs.angkatan_terbaru}` : null),
        item("THL", (d.thl || {}).aktif),
        item("Tamu", (d.tamu || {}).aktif),
        item("Admin aplikasi", d.admin_aplikasi),
        item("Pejabat", d.pejabat),
      ]),
      t ? el("p", { class: "pa-terakhir" }, [
        "Perubahan terakhir: ",
        el("b", {}, t.sasaran || "—"), ` · ${TABEL_PA[t.tabel] || t.tabel} ${AKSI_PA[t.aksi] || ""}`,
        t.aktor ? ` oleh ${String(t.aktor).split("@")[0]}` : "", ` · ${waktuRelatif(t.waktu)}`,
      ]) : null,
    ].filter(Boolean);
  }

  async function renderPanelPengguna(user, paksa = false) {
    const wadah = $("#panelPengguna");
    if (!wadah) return;
    if (!user || user.role !== "superadmin" || previewRole) { wadah.hidden = true; return; }
    const segar = panelPaCache && Date.now() - panelPaCache.at < PENGINGAT_TTL_MS;
    if (segar && !paksa) { wadah.replaceChildren(...isiPanelPengguna(panelPaCache.data)); wadah.hidden = false; return; }
    if (!panelPaMemuat) {
      panelPaMemuat = (async () => {
        const { data, error } = await MyDTGD.db.schema("core").rpc("pa_ringkasan");
        if (error) throw error;
        return data;
      })().finally(() => { panelPaMemuat = null; });
    }
    try {
      const data = await panelPaMemuat;
      panelPaCache = { at: Date.now(), data };
      const u = Session.get();
      if (u && u.role === "superadmin" && !previewRole) { wadah.replaceChildren(...isiPanelPengguna(data)); wadah.hidden = false; }
    } catch (err) {
      console.warn("[MyDTGD] Ringkasan pengguna tidak dapat dimuat:", err && (err.message || err));
      wadah.hidden = true;
    }
  }

  /* ---------------------------------------------------------------------- */
  /* 7. BERITA (RSS geodesi.ugm.ac.id via rss2json)                          */
  /* ---------------------------------------------------------------------- */
  function readNewsCache() {
    try {
      const raw = sessionStorage.getItem(CONFIG.NEWS_CACHE_KEY);
      if (!raw) return null;
      const { at, items } = JSON.parse(raw);
      return Date.now() - at < CONFIG.NEWS_CACHE_TTL_MS && Array.isArray(items) ? items : null;
    } catch (_) {
      return null;
    }
  }

  function writeNewsCache(items) {
    try { sessionStorage.setItem(CONFIG.NEWS_CACHE_KEY, JSON.stringify({ at: Date.now(), items })); } catch (_) { /* abaikan */ }
  }

  function normalizeNews(raw) {
    return raw.slice(0, CONFIG.NEWS_LIMIT).map((it) => {
      const html = it.content || it.description || "";
      let image = it.thumbnail || (it.enclosure && it.enclosure.link) || firstImageFromHtml(html);
      image = safeUrl(upgradeHttps(image), "");
      return {
        title: htmlToText(it.title) || "Berita Departemen",
        link: safeUrl(it.link, CONFIG.NEWS_PAGE),
        date: formatDate(it.pubDate),
        excerpt: truncate(htmlToText(it.description || html), 180),
        image: image.startsWith("https://") ? image : "",
      };
    });
  }

  function newsImage(src, cls) {
    if (!src) return el("div", { class: "news-placeholder", "aria-hidden": "true" });
    const img = el("img", { src, alt: "", class: cls || "", loading: "lazy", decoding: "async", referrerpolicy: "no-referrer" });
    img.addEventListener("error", () => img.replaceWith(el("div", { class: "news-placeholder", "aria-hidden": "true" })), { once: true });
    return img;
  }

  function renderNews(items) {
    const box = $("#newsContainer");
    box.setAttribute("aria-busy", "false");

    if (!items.length) return renderNewsFallback();

    const [first, ...rest] = items;

    const feature = el("a", {
      class: "news-feature", href: first.link, target: "_blank", rel: "noopener",
    }, [
      newsImage(first.image, "news-img"),
      el("div", { class: "news-feature-body" }, [
        el("span", { class: "news-badge", text: "Terbaru" }),
        el("h3", { text: first.title }),
        first.excerpt ? el("p", { text: first.excerpt }) : null,
        first.date ? el("span", { class: "news-date", text: first.date }) : null,
      ]),
    ]);

    const list = el("div", { class: "news-list" },
      rest.map((n) =>
        el("a", { class: "news-item", href: n.link, target: "_blank", rel: "noopener" }, [
          el("div", { class: "news-thumb" }, newsImage(n.image)),
          el("div", {}, [
            n.date ? el("span", { class: "news-date", text: n.date }) : null,
            el("h3", { text: n.title }),
          ]),
        ])
      )
    );

    box.replaceChildren(feature, list);
  }

  function renderNewsFallback() {
    const box = $("#newsContainer");
    box.setAttribute("aria-busy", "false");
    box.replaceChildren(
      el("div", { class: "news-fallback" }, [
        el("div", {}, [
          el("strong", { text: "Berita belum dapat dimuat saat ini." }),
          el("p", { text: "Kunjungi portal berita Departemen Teknik Geodesi untuk kabar terbaru." }),
        ]),
        el("a", { class: "btn btn-primary btn-sm", href: CONFIG.NEWS_PAGE, target: "_blank", rel: "noopener" }, "Buka portal berita"),
      ])
    );
  }

  async function loadNews() {
    const cached = readNewsCache();
    if (cached) return renderNews(cached);

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 10000);
    try {
      const url = `https://api.rss2json.com/v1/api.json?rss_url=${encodeURIComponent(CONFIG.NEWS_FEED)}`;
      const res = await fetch(url, { signal: controller.signal, referrerPolicy: "no-referrer" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (data.status !== "ok" || !Array.isArray(data.items)) throw new Error("Format data tidak sesuai");
      const items = normalizeNews(data.items);
      writeNewsCache(items);
      renderNews(items);
    } catch (err) {
      console.warn("[MyDTGD] Gagal memuat berita:", err);
      renderNewsFallback();
    } finally {
      clearTimeout(timer);
    }
  }


  /* ---------------------------------------------------------------------- */
  /* 7b. SLIDESHOW FOTO HERO                                                 */
  /* ---------------------------------------------------------------------- */
  // Foto berikutnya baru diunduh sesaat sebelum ditampilkan (bg4/bg5 berukuran besar),
  // jadi pemuatan awal halaman hanya membawa bg1.
  let slideshowResume = null;

  function initSlideshow() {
    const frame = $("#heroSlideshow");
    const dotsBox = $("#slideDots");
    const list = CONFIG.HERO_SLIDES;
    if (!frame || !list.length) return;

    // Foto pertama mengikuti CONFIG (cukup ubah daftar di CONFIG, index.html tidak perlu disentuh)
    const first = $(".hero-slide", frame);
    if (first.getAttribute("src") !== list[0].src) first.src = list[0].src;
    first.alt = list[0].alt || first.alt;
    if (list.length < 2) return;

    const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const slides = [first];
    let current = 0;
    let timer = null;

    // Titik navigasi = tombol yang bisa diklik
    const dots = list.map((cfg, i) => {
      const b = el("button", {
        type: "button",
        class: i === 0 ? "dot is-active" : "dot",
        "aria-label": `Tampilkan foto ${i + 1} dari ${list.length}`,
        "aria-current": i === 0 ? "true" : null,
      });
      b.addEventListener("click", () => go(i));
      dotsBox.append(b);
      return b;
    });

    function getSlide(i) {
      if (slides[i]) return Promise.resolve(slides[i]);
      const cfg = list[i];
      const img = el("img", { class: "hero-slide", alt: cfg.alt || "", decoding: "async" });
      img.src = cfg.src;
      const ready = img.decode ? img.decode() : new Promise((ok, fail) => { img.onload = ok; img.onerror = fail; });
      return ready.then(() => {
        frame.insertBefore(img, dotsBox);
        slides[i] = img;
        return img;
      });
    }

    function show(i) {
      // Titik langsung berpindah agar terasa responsif; foto menyusul begitu siap
      dots.forEach((d, k) => {
        d.classList.toggle("is-active", k === i);
        if (k === i) d.setAttribute("aria-current", "true"); else d.removeAttribute("aria-current");
      });
      current = i;
      frame.classList.add("is-loading");
      return getSlide(i).then((img) => {
        if (current !== i) return; // pengguna sudah pindah lagi
        slides.forEach((s) => s && s.classList.toggle("is-active", s === img));
      }).catch(() => { /* foto gagal dimuat: lewati */ })
        .finally(() => frame.classList.remove("is-loading"));
    }

    function go(i) {
      clearTimeout(timer);
      const n = list.length;
      show(((i % n) + n) % n).finally(schedule);
    }

    function schedule() {
      clearTimeout(timer);
      if (reduceMotion || document.hidden || !document.body.classList.contains("show-home")) return;
      timer = setTimeout(() => go(current + 1), CONFIG.HERO_INTERVAL_MS);
    }
    slideshowResume = schedule;

    // Geser (swipe) di layar sentuh
    let touchX = null;
    frame.addEventListener("touchstart", (e) => { touchX = e.touches[0].clientX; }, { passive: true });
    frame.addEventListener("touchend", (e) => {
      if (touchX === null) return;
      const dx = e.changedTouches[0].clientX - touchX;
      touchX = null;
      if (Math.abs(dx) > 40) go(current + (dx < 0 ? 1 : -1));
    });
    // Panah kiri/kanan saat fokus berada di titik navigasi
    dotsBox.addEventListener("keydown", (e) => {
      if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
        e.preventDefault();
        go(current + (e.key === "ArrowRight" ? 1 : -1));
        dots[current].focus();
      }
    });

    document.addEventListener("visibilitychange", schedule);
    if (document.readyState === "complete") schedule();
    else window.addEventListener("load", schedule, { once: true });
  }

  /* ---------------------------------------------------------------------- */
  /* 8. INTERAKSI UI                                                         */
  /* ---------------------------------------------------------------------- */
  function closeUserMenu() {
    const trigger = $("#userTrigger");
    const dropdown = $("#userDropdown");
    if (!trigger || !dropdown) return;
    trigger.setAttribute("aria-expanded", "false");
    dropdown.hidden = true;
  }

  function closeNav() {
    $("#mainNav").classList.remove("is-open");
    $("#navToggle").setAttribute("aria-expanded", "false");
  }

  function bindUi() {
    // Pengingat: segarkan saat tab kembali dibuka (bila data sudah > 2 menit)
    document.addEventListener("visibilitychange", () => {
      if (document.hidden) return;
      const u = Session.get();
      if (u && pengingatCache && Date.now() - pengingatCache.at > PENGINGAT_TTL_MS) renderPengingat(u, true);
      if (u && panelPaCache && Date.now() - panelPaCache.at > PENGINGAT_TTL_MS) renderPanelPengguna(u, true);
    });

    // Sorotan kartu layanan mengikuti posisi kursor
    const grid = $("#serviceGrid");
    if (grid) {
      grid.addEventListener("pointermove", (e) => {
        const card = e.target.closest(".service-card");
        if (!card) return;
        const r = card.getBoundingClientRect();
        card.style.setProperty("--mx", `${e.clientX - r.left}px`);
        card.style.setProperty("--my", `${e.clientY - r.top}px`);
      });
    }

    // Header berbayang saat digulir
    const header = $("#siteHeader");
    const onScroll = () => header.classList.toggle("is-scrolled", window.scrollY > 8);
    window.addEventListener("scroll", onScroll, { passive: true });
    onScroll();

    // Menu mobile
    $("#navToggle").addEventListener("click", (e) => {
      const open = $("#mainNav").classList.toggle("is-open");
      e.currentTarget.setAttribute("aria-expanded", String(open));
    });
    $$("#mainNav a").forEach((a) => a.addEventListener("click", closeNav));

    // Menu pengguna
    $("#userTrigger").addEventListener("click", (e) => {
      e.stopPropagation();
      const dropdown = $("#userDropdown");
      const willOpen = dropdown.hidden;
      dropdown.hidden = !willOpen;
      e.currentTarget.setAttribute("aria-expanded", String(willOpen));
    });
    document.addEventListener("click", (e) => {
      if (!e.target.closest("#userMenu")) closeUserMenu();
    });

    // Tautan Beranda / Layanan Saya / Tentang
    document.addEventListener("click", (e) => {
      const link = e.target.closest("a[data-view], #mainNav a[href^='#']");
      if (!link) return;
      e.preventDefault();
      closeNav();
      navigate(link.getAttribute("href"));
    });
    window.addEventListener("hashchange", () => applyView());
    let spyFrame = 0;
    const jadwalSpy = () => { if (!spyFrame) spyFrame = requestAnimationFrame(() => { spyFrame = 0; scrollSpy(); }); };
    window.addEventListener("scroll", jadwalSpy, { passive: true });
    window.addEventListener("resize", jadwalSpy, { passive: true });
    window.addEventListener("scrollend", () => { navLockUntil = 0; scrollSpy(); });

    // Aksi umum
    document.addEventListener("click", (e) => {
      const target = e.target.closest("[data-action]");
      if (!target) return;
      const action = target.getAttribute("data-action");
      if (action === "logout") logout();
      if (action === "pengingat-refresh") renderPengingat(Session.get(), true);
      if (action === "preview-exit") setPreview(null);
    });

    // Pencarian layanan
    const search = $("#serviceSearch");
    search.addEventListener("input", () => {
      searchTerm = search.value.trim();
      renderServices();
    });

    // Pintasan keyboard: "/" fokus ke pencarian, Esc menutup menu
    document.addEventListener("keydown", (e) => {
      const typing = /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName);
      if (e.key === "/" && !typing && document.body.classList.contains("is-member")) {
        e.preventDefault();
        search.focus();
      }
      if (e.key === "Escape") {
        closeUserMenu();
        closeNav();
        if (document.activeElement === search && search.value) {
          search.value = "";
          searchTerm = "";
          renderServices();
        }
      }
    });

    $("#yearNow").textContent = String(new Date().getFullYear());
  }

  /* ---------------------------------------------------------------------- */
  /* 9. START                                                                */
  /* ---------------------------------------------------------------------- */
  /** Datang dari aplikasi (mis. SIPINTAS) yang meminta login: ?next=./sipintas/... */
  async function arahkanKembali() {
    if (!window.MyDTGD) return;
    const next = MyDTGD.nextAman(new URLSearchParams(location.search).get("next"));
    if (!next) return;
    const sso = await MyDTGD.sesi();
    if (sso && Session.get()) { location.replace(next); return; }
    if (sso) return; // sesi ada tetapi akun tidak bisa dipakai → pesan sudah ditampilkan pulihkanSesi()
    if (Session.get()) { Session.clear(); render(); applyView(false); }
    showLoginError("Silakan masuk dengan akun UGM Anda untuk melanjutkan ke aplikasi yang Anda buka.",
      { title: "Silakan masuk", icon: "info" });
  }

  document.addEventListener("DOMContentLoaded", () => {
    bindUi();
    render();
    applyView(false);
    loadNews();
    initSlideshow();
    waitForGoogle();
    pulihkanSesi().finally(arahkanKembali);
    // Keluar dari aplikasi lain (tab lain) → portal ikut keluar
    if (window.MyDTGD) {
      MyDTGD.db.auth.onAuthStateChange((ev) => {
        if (ev === "SIGNED_OUT" && Session.get()) { Session.clear(); render(); applyView(false); }
      });
    }
  });
})();
