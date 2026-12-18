/* ==========================================================================
   Dokumen Geodesi v2 — katalog dokumen, panduan & tautan Departemen Teknik Geodesi
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk).
   * Data dari Supabase schema `dokumen` (RLS): mahasiswa hanya melihat kategori
     untuk_mahasiswa (Panduan & Tautan); dosen/pengguna lain melihat semua.
   * Berkas tetap di Google Drive resmi Departemen; database hanya menyimpan ID berkas.
   * Admin/superadmin: tambah, ubah (koreksi atau versi baru → versi lama ke riwayat),
     hapus — HANYA lewat RPC dokumen.simpan / hapus / hapus_riwayat (diperiksa server).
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
    unduh: "M12 3v12|M7 10l5 5 5-5|M5 21h14",
    buka: "M14 3h7v7|M10 14L21 3|M21 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5",
    tambah: "M12 5v14|M5 12h14",
    salin: "M9 9h11v11H9z|M5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1",
  };

  function toast(msg, type = "") {
    const t = h("div", { class: "toast " + type, role: "status", text: msg });
    $("#toastZone").append(t);
    setTimeout(() => t.remove(), type === "bad" ? 7000 : 4000);
  }

  function pesanError(e) {
    const m = (e && (e.message || e.details || e.hint)) || String(e);
    if (/dokumen_kode_key|duplicate key/.test(m)) return "Kode dokumen sudah dipakai. Muat ulang halaman lalu coba lagi.";
    if (/JWT|session/i.test(m)) return "Sesi Anda berakhir. Silakan masuk kembali dari portal.";
    if (/Failed to fetch|NetworkError/i.test(m)) return "Tidak dapat terhubung ke server. Periksa koneksi internet Anda.";
    return m;
  }

  /** Dialog konfirmasi; dengan `ketik` pengguna harus mengetik teks tersebut. Mengembalikan false bila dibatal. */
  function dialog({ title, body, ok = "Lanjutkan", danger = false, ketik = null, catatan = null }) {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const field = ketik ? h("input", { class: "input", type: "text", autocomplete: "off", "aria-label": "Ketik " + ketik, placeholder: ketik }) : null;
      const btnOk = h("button", { class: "btn " + (danger ? "btn-danger" : "btn-primary"), type: "button", text: ok, disabled: !!ketik });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      if (field) field.addEventListener("input", () => { btnOk.disabled = field.value.trim().toUpperCase() !== ketik.toUpperCase(); });
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: title }), body ? h("p", { text: body }) : null,
          catatan ? h("div", { class: "notice warn", text: catatan }) : null,
          ketik ? h("label", { class: "label" }, "Ketik ", h("code", { text: ketik }), " untuk mengonfirmasi") : null, field),
        h("div", { class: "dlg-foot" }, btnNo, btnOk));
      const close = (v) => { dlg.close(); resolve(v); };
      btnNo.onclick = () => close(false);
      btnOk.onclick = () => close(field ? field.value.trim() : true);
      if (field) field.addEventListener("keydown", (e) => { if (e.key === "Enter" && !btnOk.disabled) btnOk.click(); });
      dlg.oncancel = () => resolve(false);
      dlg.showModal();
      (field || btnOk).focus();
    });
  }

  const BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
  function tglIndo(d) {
    if (!d) return "—";
    const m = String(d).match(/^(\d{4})-(\d{2})-(\d{2})/);
    return m ? `${Number(m[3])} ${BULAN[Number(m[2]) - 1]} ${m[1]}` : String(d);
  }
  const hariIni = () => { const d = new Date(); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 10); };
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();

  /* ----------------------------------------------------- Google Drive & tautan */
  const RE_ID = /^[A-Za-z0-9_-]{25,200}$/;
  /** ID berkas dari tautan Drive/Docs (…/d/<id>/…, ?id=<id>) atau ID mentah; null bila bukan Drive. Sama dengan private.dok_drive_id. */
  function driveId(v) {
    const s = String(v || "").trim();
    let m = s.match(/^https:\/\/(?:drive|docs)\.google\.com\/(?:[a-z]+\/)*d\/([A-Za-z0-9_-]{25,200})/);
    if (m) return m[1];
    m = s.match(/^https:\/\/(?:drive|docs)\.google\.com\/.*[?&]id=([A-Za-z0-9_-]{25,200})/);
    if (m) return m[1];
    return RE_ID.test(s) ? s : null;
  }
  const urlAman = (u) => (typeof u === "string" && /^https:\/\/[^\s<>"]+$/.test(u) ? u : null);
  const G = {
    thumb: (id, w = 480) => `https://drive.google.com/thumbnail?id=${encodeURIComponent(id)}&sz=w${w}`,
    lihat: (id) => `https://drive.google.com/file/d/${encodeURIComponent(id)}/view`,
    preview: (id) => `https://drive.google.com/file/d/${encodeURIComponent(id)}/preview`,
    unduh: (id) => `https://drive.google.com/uc?export=download&id=${encodeURIComponent(id)}`,
  };

  /* ---------------------------------------------------------------- state */
  let DB = null, me = null;
  let KAT = [], KMAP = {}, DOK = [], JRIW = {};
  const F = { cari: "", tag: new Set(), urut: "terbaru", perHal: 12, hal: {}, semuaTag: false };
  const K = () => DB.schema("dokumen");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }

  async function muatData() {
    const [kat, dok, riw] = await Promise.all([
      q(K().from("kategori").select("kode,nama,prefix,deskripsi,warna,urutan,untuk_mahasiswa,aktif").order("urutan")),
      q(K().from("dokumen").select("id,kode,kategori,judul,deskripsi,versi,drive_id,url,thumbnail_id,tanggal_update,tag,catatan_versi,updated_at").order("judul")),
      q(K().from("riwayat_versi").select("dokumen_id")),
    ]);
    KAT = kat; KMAP = Object.fromEntries(kat.map((k) => [k.kode, k]));
    DOK = dok.map((d) => ({ ...d, tag: d.tag || [], _cari: [d.kode, d.judul, d.deskripsi, (d.tag || []).join(" ")].join(" ").toLowerCase() }));
    JRIW = {};
    riw.forEach((r) => { JRIW[r.dokumen_id] = (JRIW[r.dokumen_id] || 0) + 1; });
  }
  /* Pratinjau tampilan ("Lihat sebagai dosen/mahasiswa") untuk superadmin/admin/pemantau: hanya mengubah tampilan di
     browser (aturan sama dengan RLS: kategori aktif; mahasiswa hanya untuk_mahasiswa). Hak database tidak berubah. */
  let mode = null;   // null | "dosen" | "mahasiswa"
  const bisaPratinjau = () => !!(me && (me.admin || me.pemantau));
  const adm = () => !!me.admin && !mode;
  const pantau = () => !mode && !!(me.admin || me.pemantau);
  const mhsSaja = () => (mode ? mode === "mahasiswa" : !!me.mahasiswa_saja);
  const katTerlihat = (k) => (mode ? k.aktif && (mode === "dosen" || k.untuk_mahasiswa) : k.aktif || !!me.admin || !!me.pemantau);
  const katAktif = () => KAT.filter(katTerlihat);
  const lihat = () => DOK.filter((d) => KMAP[d.kategori] && katTerlihat(KMAP[d.kategori]));
  const warna = (kode) => (KMAP[kode] && KMAP[kode].warna) || "#2f74e6";
  const namaKat = (kode) => (KMAP[kode] && KMAP[kode].nama) || kode;
  const byKode = (kode) => lihat().find((d) => d.kode === kode);
  const href = { kat: (k) => "#/k/" + encodeURIComponent(k), dok: (d) => "#/d/" + encodeURIComponent(d.kode) };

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

  function renderNav(aktif) {
    const semua = lihat();
    const items = [["#/", "Semua", semua.length, aktif === "semua"]];
    katAktif().forEach((k) => items.push([href.kat(k.kode), k.nama, semua.filter((d) => d.kategori === k.kode).length, aktif === "k:" + k.kode]));
    const nav = items.map(([u, t, n, on]) => h("a", { href: u, class: on ? "active" : null, "aria-current": on ? "page" : null }, t, h("span", { class: "tag", text: String(n) })));
    if (pantau()) nav.push(h("a", { href: "#/kelola", class: aktif === "kelola" ? "active" : null }, adm() ? "Kelola" : "Daftar",
      h("span", { class: "pill", text: adm() ? "Admin" : "Pemantau" })));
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
    else if (me.admin) chips.push(["Admin Dokumen", "gold"]);
    else if (me.pemantau) chips.push(["Pemantau Dokumen", ""]);
    const J = { dosen: "Dosen", mahasiswa: "Mahasiswa", tendik: "Tendik", thl: "THL", tamu: "Tamu" };
    (me.jenis || []).forEach((j) => chips.push([J[j] || j, "dim"]));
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

  /** Sampul: thumbnail Drive; bila gagal dimuat (berkas privat/bukan PDF) → sampul warna kategori. */
  function sampul(d, w = 480) {
    const box = h("div", { class: "doc-cover", style: { "--accent": warna(d.kategori) } });
    const fallback = () => box.replaceChildren(
      h("div", { class: "cover-fallback" }, h("b", { text: d.url ? "↗" : inisial(namaKat(d.kategori)) }), h("span", { text: d.judul })), ...lencana());
    function lencana() {
      return [h("span", { class: "badge", text: namaKat(d.kategori) }), d.url && d.kategori !== "link" ? h("span", { class: "badge dim ext", text: "Tautan" }) : null].filter(Boolean);
    }
    const id = d.thumbnail_id || d.drive_id;
    if (!id) { fallback(); return box; }
    const img = h("img", { src: G.thumb(id, w), alt: "", loading: "lazy", referrerpolicy: "no-referrer" });
    img.addEventListener("error", fallback, { once: true });
    box.append(img, ...lencana());
    return box;
  }

  function kartu(d) {
    return h("a", { class: "doc-card", href: href.dok(d), style: { "--accent": warna(d.kategori), "--accent-ink": warna(d.kategori) }, "aria-label": d.judul },
      sampul(d),
      h("div", { class: "doc-body" },
        h("span", { class: "doc-title", text: d.judul }),
        h("span", { class: "doc-meta" }, d.versi ? h("b", { text: d.versi }) : null, h("span", { text: tglIndo(d.tanggal_update) }))));
  }

  function pager(total, hal, perHal, onHal) {
    const n = Math.max(1, Math.ceil(total / perHal));
    if (n <= 1) return null;
    const btn = (t, p, opt = {}) => h("button", { type: "button", text: t, class: opt.active ? "active" : null, disabled: !!opt.disabled,
      "aria-label": opt.label || null, on: { click: () => onHal(p) } });
    const pages = [btn("‹", hal - 1, { disabled: hal <= 1, label: "Halaman sebelumnya" })];
    for (let i = 1; i <= n; i++) {
      if (i === 1 || i === n || Math.abs(i - hal) <= 1) pages.push(btn(String(i), i, { active: i === hal }));
      else if (Math.abs(i - hal) === 2) pages.push(h("span", { class: "gap", text: "…" }));
    }
    pages.push(btn("›", hal + 1, { disabled: hal >= n, label: "Halaman berikutnya" }));
    return h("div", { class: "pager" }, h("span", { text: `${(hal - 1) * perHal + 1}–${Math.min(total, hal * perHal)} dari ${total}` }), h("div", { class: "pages" }, pages));
  }

  /* ================================================================ KATALOG */
  function saring(rows) {
    const kata = F.cari.toLowerCase().split(/\s+/).filter(Boolean);
    let r = rows.filter((d) => kata.every((k) => d._cari.includes(k)) && [...F.tag].every((t) => d.tag.includes(t)));
    const urut = {
      terbaru: (a, b) => String(b.tanggal_update || "").localeCompare(String(a.tanggal_update || "")) || a.judul.localeCompare(b.judul, "id"),
      judul: (a, b) => a.judul.localeCompare(b.judul, "id"),
      kode: (a, b) => a.kode.localeCompare(b.kode, "id", { numeric: true }),
    }[F.urut];
    return r.slice().sort(urut);
  }

  function katalog(kodeKat) {
    const kat = kodeKat ? KMAP[kodeKat] : null;
    if (kodeKat && (!kat || !katTerlihat(kat))) return halamanError("Kategori tidak ditemukan", "Kategori ini tidak ada atau tidak tersedia untuk akun Anda.", h("a", { class: "btn btn-primary", href: "#/", text: "Lihat semua dokumen" }));
    renderNav(kat ? "k:" + kat.kode : "semua");
    const semuaDok = lihat();
    const dasar = kat ? semuaDok.filter((d) => d.kategori === kat.kode) : semuaDok;

    const inputCari = h("input", { class: "input", type: "search", placeholder: "Cari judul, deskripsi, kode, atau tag…", value: F.cari, "aria-label": "Cari dokumen" });
    const hasil = h("div");
    const tagbar = h("div", { class: "tagbar" });

    function gambarTag() {
      const hit = {};
      dasar.forEach((d) => d.tag.forEach((t) => { hit[t] = (hit[t] || 0) + 1; }));
      const semua = Object.entries(hit).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).map(([t]) => t);
      const BATAS = 12;
      const populer = F.semuaTag ? semua : semua.slice(0, BATAS);
      [...F.tag].forEach((t) => { if (!populer.includes(t)) populer.unshift(t); });
      if (!populer.length) { tagbar.replaceChildren(); return; }
      tagbar.replaceChildren(...[h("span", { class: "label small", text: "Tag:" }),
        ...populer.map((t) => h("button", { type: "button", class: "chip" + (F.tag.has(t) ? " active" : ""), "aria-pressed": String(F.tag.has(t)),
          on: { click: () => { F.tag.has(t) ? F.tag.delete(t) : F.tag.add(t); F.hal = {}; gambarTag(); gambar(); } } }, "#" + t)),
        semua.length > BATAS ? h("button", { type: "button", class: "btn btn-ghost btn-sm", id: "btnSemuaTag",
          text: F.semuaTag ? "Ringkas" : `Semua tag (${semua.length})`, "aria-expanded": String(!!F.semuaTag),
          on: { click: () => { F.semuaTag = !F.semuaTag; gambarTag(); } } }) : null,
        F.tag.size ? h("button", { type: "button", class: "btn btn-ghost btn-sm", id: "btnHapusTag", text: "Hapus filter tag", on: { click: () => { F.tag.clear(); F.hal = {}; gambarTag(); gambar(); } } }) : null].filter(Boolean));
    }

    function seksi(k, rows, tunggal) {
      const key = k.kode;
      const per = F.perHal === "all" ? rows.length || 1 : F.perHal;
      const n = Math.max(1, Math.ceil(rows.length / per));
      let hal = Math.min(F.hal[key] || 1, n);
      const isi = rows.slice((hal - 1) * per, hal * per);
      const sec = h("section", { class: "kat-section", style: { "--accent": k.warna }, "aria-labelledby": "kat-" + key },
        h("div", { class: "kat-head" },
          h("h2", { id: "kat-" + key }, tunggal ? k.nama : h("a", { href: href.kat(k.kode), style: { color: "inherit" }, text: k.nama }),
            !k.aktif ? h("span", { class: "badge warn", text: "Nonaktif" }) : null),
          h("span", { class: "muted", text: `${rows.length} dokumen${k.deskripsi ? " · " + k.deskripsi : ""}` })),
        h("div", { class: "doc-grid" }, isi.map(kartu)),
        pager(rows.length, hal, per, (p) => { F.hal[key] = p; gambar(); sec.scrollIntoView({ behavior: "smooth", block: "start" }); }));
      return sec;
    }

    function gambar() {
      const rows = saring(dasar);
      const daftarKat = kat ? [kat] : katAktif();
      const bagian = daftarKat.map((k) => [k, rows.filter((d) => d.kategori === k.kode)]).filter(([, r]) => r.length || kat);
      const adaFilter = F.cari || F.tag.size;
      if (!rows.length) {
        hasil.replaceChildren(h("div", { class: "empty" },
          h("p", { text: adaFilter ? "Tidak ada dokumen yang cocok dengan pencarian atau filter tag." : "Belum ada dokumen di kategori ini." }),
          adaFilter ? h("button", { type: "button", class: "btn btn-outline btn-sm", style: { "margin-top": "12px" }, text: "Reset pencarian",
            on: { click: () => { F.cari = ""; F.tag.clear(); inputCari.value = ""; gambarTag(); gambar(); } } }) : null,
          !adaFilter && adm() ? h("a", { class: "btn btn-primary btn-sm", style: { "margin-top": "12px" }, href: "#/tambah" + (kat ? "?k=" + kat.kode : ""), text: "Tambah dokumen" }) : null));
        return;
      }
      hasil.replaceChildren(...bagian.map(([k, r]) => seksi(k, r, !!kat)));
    }

    let tunda;
    inputCari.addEventListener("input", () => { clearTimeout(tunda); tunda = setTimeout(() => { F.cari = inputCari.value.trim(); F.hal = {}; gambar(); }, 150); });

    const selUrut = h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { F.urut = e.target.value; gambar(); } } },
      [["terbaru", "Terbaru diperbarui"], ["judul", "Judul A–Z"], ["kode", "Kode dokumen"]].map(([v, t]) => h("option", { value: v, text: t, selected: F.urut === v })));
    const selPer = h("select", { class: "input", "aria-label": "Jumlah per halaman", on: { change: (e) => { F.perHal = e.target.value === "all" ? "all" : Number(e.target.value); F.hal = {}; gambar(); } } },
      [[12, "12 per kategori"], [24, "24 per kategori"], [48, "48 per kategori"], ["all", "Tampilkan semua"]].map(([v, t]) => h("option", { value: v, text: t, selected: String(F.perHal) === String(v) })));

    const stats = h("div", { class: "stats" },
      h("a", { class: "stat", href: "#/", style: { "--accent": "#0b1f3a" }, "aria-current": !kat ? "page" : null }, h("b", { text: String(semuaDok.length) }), h("span", { text: "Semua dokumen" })),
      katAktif().map((k) => h("a", { class: "stat" + (kat && kat.kode === k.kode ? " active" : ""), href: href.kat(k.kode), style: { "--accent": k.warna, "--accent-ink": k.warna } },
        h("b", { text: String(semuaDok.filter((d) => d.kategori === k.kode).length) }), h("span", { text: k.nama }))));

    const hero = h("section", { class: "hero", style: { "--hero-foto": `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")` } },
      h("p", { class: "eyebrow", text: kat ? "Kategori" : "Dokumen & Panduan" }),
      h("h1", { text: kat ? kat.nama : "Dokumen Geodesi" }),
      h("p", { text: kat ? (kat.deskripsi || "Dokumen kategori " + kat.nama) :
        (mhsSaja() ? "Panduan akademik, tugas akhir, KP, KK, PRGG, serta tautan pendukung Departemen Teknik Geodesi FT UGM."
          : "Panduan, dokumen jaminan mutu, peraturan, dan tautan pendukung Departemen Teknik Geodesi FT UGM — selalu versi terbaru.") }),
      h("div", { class: "hero-search" },
        h("div", { class: "search" }, svg(IKON.cari), inputCari),
        adm() ? h("a", { class: "btn btn-gold", href: "#/tambah" + (kat ? "?k=" + kat.kode : "") }, svg(IKON.tambah), "Tambah dokumen") : null));

    tampil(hero, stats,
      h("div", { class: "toolbar" }, h("span", { class: "muted small grow", text: "Berkas tersimpan di Google Drive resmi Departemen." }), selUrut, selPer),
      tagbar, hasil);
    gambarTag(); gambar();
    if (F.cari) inputCari.focus();
  }

  /* ================================================================ DETAIL */
  async function detail(kode) {
    const d = byKode(kode);
    if (!d) return halamanError("Dokumen tidak ditemukan", "Dokumen ini tidak ada, sudah dihapus, atau tidak tersedia untuk akun Anda.", h("a", { class: "btn btn-primary", href: "#/", text: "Kembali ke katalog" }));
    renderNav("k:" + d.kategori);
    memuat("Memuat dokumen…");
    let riwayat = [];
    try {
      riwayat = await q(K().from("riwayat_versi").select("id,versi,drive_id,url,tanggal_rilis,catatan,created_at").eq("dokumen_id", d.id)
        .order("tanggal_rilis", { ascending: false, nullsFirst: false }).order("created_at", { ascending: false }));
    } catch (e) { toast("Riwayat versi gagal dimuat: " + pesanError(e), "bad"); }
    if (location.hash !== "#/d/" + encodeURIComponent(kode)) return;   // pengguna sudah pindah halaman

    const url = urlAman(d.url);
    const aksi = h("div", { class: "actions" },
      d.drive_id ? [
        h("a", { class: "btn btn-primary", href: G.unduh(d.drive_id), target: "_blank", rel: "noopener" }, svg(IKON.unduh), "Unduh"),
        h("a", { class: "btn btn-outline", href: G.lihat(d.drive_id), target: "_blank", rel: "noopener" }, svg(IKON.buka), "Buka di Google Drive"),
      ] : null,
      url ? h("a", { class: "btn btn-primary", href: url, target: "_blank", rel: "noopener noreferrer" }, svg(IKON.buka), "Kunjungi tautan") : null,
      h("button", { type: "button", class: "btn btn-ghost", on: { click: () => salin(location.href) } }, svg(IKON.salin), "Salin tautan halaman"));

    const adminBar = adm() ? h("div", { class: "admin-bar" },
      h("span", { class: "label small", text: "Admin:" }),
      h("a", { class: "btn btn-sm btn-outline", href: href.dok(d) + "/edit", text: "Ubah data" }),
      h("a", { class: "btn btn-sm btn-outline", href: href.dok(d) + "/versi", text: "Unggah versi baru" }),
      h("button", { type: "button", class: "btn btn-sm btn-danger", text: "Hapus dokumen", on: { click: () => hapusDokumen(d) } })) : null;

    const kv = h("dl", { class: "kv" },
      h("dt", { text: "Kode" }), h("dd", { text: d.kode }),
      h("dt", { text: "Kategori" }), h("dd", {}, h("a", { href: href.kat(d.kategori), text: namaKat(d.kategori) })),
      h("dt", { text: "Versi terbaru" }), h("dd", { text: d.versi || "—" }),
      h("dt", { text: "Diperbarui" }), h("dd", { text: tglIndo(d.tanggal_update) }),
      h("dt", { text: "Catatan versi" }), h("dd", { text: d.catatan_versi || "—" }),
      h("dt", { text: "Tag" }), h("dd", {}, d.tag.length ? h("span", { class: "tag-preview", style: { "margin-top": "0" } },
        d.tag.map((t) => h("button", { type: "button", class: "chip", text: "#" + t, on: { click: () => { F.tag = new Set([t]); F.cari = ""; F.hal = {}; location.hash = "#/"; } } }))) : "—"));

    const daftarVersi = h("ul", { class: "versions" },
      h("li", { class: "now" }, h("span", {}, h("span", { class: "v", text: d.versi || "Terkini" }), h("span", { class: "badge ok", text: "Versi terkini" }),
        h("span", { class: "muted small", text: " · " + tglIndo(d.tanggal_update) + (d.catatan_versi ? " · " + d.catatan_versi : "") }))),
      riwayat.map((r) => {
        const rurl = urlAman(r.url);
        return h("li", {},
          h("span", {}, h("span", { class: "v", text: r.versi || "—" }), h("span", { class: "muted small", text: tglIndo(r.tanggal_rilis) + (r.catatan ? " · " + r.catatan : "") })),
          h("span", { class: "actions" },
            r.drive_id ? [h("a", { class: "btn btn-sm btn-outline", href: G.lihat(r.drive_id), target: "_blank", rel: "noopener", text: "Lihat" }),
              h("a", { class: "btn btn-sm btn-outline", href: G.unduh(r.drive_id), target: "_blank", rel: "noopener", text: "Unduh versi ini" })] : null,
            rurl ? h("a", { class: "btn btn-sm btn-outline", href: rurl, target: "_blank", rel: "noopener noreferrer", text: "Buka" }) : null,
            adm() ? h("button", { type: "button", class: "btn btn-sm btn-ghost", style: { color: "var(--red-600)" }, text: "Hapus",
              on: { click: () => hapusRiwayat(d, r) } }) : null));
      }));

    tampil(
      h("a", { class: "back", href: href.kat(d.kategori), text: "← " + namaKat(d.kategori) }),
      h("div", { class: "card detail", style: { "--accent": warna(d.kategori), "--accent-ink": warna(d.kategori) } },
        sampul(d, 800),
        h("div", {},
          h("span", { class: "badge", style: { background: "color-mix(in srgb, " + warna(d.kategori) + " 12%, #fff)", color: warna(d.kategori) }, text: namaKat(d.kategori) }),
          h("h1", { text: d.judul }),
          d.deskripsi ? h("p", { class: "lead", text: d.deskripsi }) : null,
          kv, aksi, adminBar)),
      h("div", { class: "card" }, h("h2", { text: `Riwayat versi (${riwayat.length + 1})` }), daftarVersi),
      d.drive_id ? h("div", { class: "card preview" }, h("div", { class: "split" }, h("h2", { text: "Pratinjau dokumen" }),
        h("span", { class: "muted small", text: "Bila pratinjau kosong, buka langsung di Google Drive." })),
        h("iframe", { src: G.preview(d.drive_id), title: "Pratinjau " + d.judul, loading: "lazy", allow: "autoplay", referrerpolicy: "strict-origin-when-cross-origin" }))
        : h("div", { class: "notice info", text: "Ini tautan ke situs eksternal; pratinjau tidak ditampilkan. Gunakan tombol “Kunjungi tautan”." }));
    document.title = d.judul + " — Dokumen Geodesi";
  }

  async function salin(teks) {
    try { await navigator.clipboard.writeText(teks); toast("Tautan disalin.", "ok"); }
    catch (_) { toast("Tidak dapat menyalin otomatis. Salin dari bilah alamat browser.", "bad"); }
  }

  async function hapusDokumen(d) {
    const v = await dialog({
      title: "Hapus dokumen?", danger: true, ok: "Hapus dokumen", ketik: d.kode,
      body: `“${d.judul}” beserta riwayat versinya akan dihapus dari katalog Dokumen Geodesi.`,
      catatan: "Berkas di Google Drive tidak ikut terhapus. Penghapusan tercatat di log audit.",
    });
    if (!v) return;
    try {
      await q(K().rpc("hapus", { p_id: d.id, p_konfirmasi: v }));
      await muatData();
      toast(`${d.kode} dihapus dari katalog.`, "ok");
      location.hash = href.kat(d.kategori);
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  async function hapusRiwayat(d, r) {
    if (!await dialog({ title: "Hapus riwayat versi?", danger: true, ok: "Hapus",
      body: `Versi ${r.versi || "—"} (${tglIndo(r.tanggal_rilis)}) akan dihapus dari riwayat “${d.judul}”. Berkas di Google Drive tidak ikut terhapus.` })) return;
    try {
      await q(K().rpc("hapus_riwayat", { p_id: r.id }));
      JRIW[d.id] = Math.max(0, (JRIW[d.id] || 1) - 1);
      toast("Riwayat versi dihapus.", "ok");
      detail(d.kode);
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ FORM (admin) */
  let formKotor = false;
  window.addEventListener("beforeunload", (e) => { if (formKotor) { e.preventDefault(); e.returnValue = ""; } });

  function formDokumen(mode, kode, katAwal) {
    if (!adm()) return halamanError("Khusus admin", "Hanya admin Dokumen Geodesi yang dapat menambah atau mengubah dokumen.", h("a", { class: "btn btn-primary", href: "#/", text: "Kembali" }));
    const d = kode ? byKode(kode) : null;
    if (kode && !d) return halamanError("Dokumen tidak ditemukan", "Dokumen ini mungkin sudah dihapus.", h("a", { class: "btn btn-primary", href: "#/kelola", text: "Ke halaman kelola" }));
    renderNav(d ? "k:" + d.kategori : "kelola");
    let versiBaru = mode === "versi";

    const el = {};
    const fld = (label, input, hint, span) => h("div", { class: "field" + (span ? " span-all" : "") }, h("label", { for: input.id, text: label }), input, hint || null);
    el.kategori = h("select", { class: "input", id: "fKategori", required: true },
      h("option", { value: "", text: "Pilih kategori…", disabled: true, selected: !d && !katAwal }),
      katAktif().map((k) => h("option", { value: k.kode, text: k.nama + (k.aktif ? "" : " (nonaktif)"), selected: (d ? d.kategori : katAwal) === k.kode })));
    el.kode = h("input", { class: "input", id: "fKode", readonly: true, value: d ? d.kode : "" });
    el.judul = h("input", { class: "input", id: "fJudul", required: true, maxlength: 300, value: d ? d.judul : "" });
    el.deskripsi = h("textarea", { class: "input", id: "fDeskripsi", rows: 3, maxlength: 2000 });
    el.deskripsi.value = d && d.deskripsi ? d.deskripsi : "";
    el.versi = h("input", { class: "input", id: "fVersi", maxlength: 30, placeholder: "Contoh: v1.0", value: d && !versiBaru ? (d.versi || "") : "" });
    el.tanggal = h("input", { class: "input", id: "fTanggal", type: "date", required: true, value: d && !versiBaru ? (d.tanggal_update || hariIni()) : hariIni() });
    el.sumber = h("input", { class: "input", id: "fSumber", required: true, maxlength: 2000, autocomplete: "off",
      value: d && !versiBaru ? (d.drive_id ? G.lihat(d.drive_id) : d.url || "") : "" });
    el.thumb = h("input", { class: "input", id: "fThumb", maxlength: 2000, autocomplete: "off",
      value: d && d.thumbnail_id && d.thumbnail_id !== d.drive_id ? G.lihat(d.thumbnail_id) : "" });
    el.tag = h("input", { class: "input", id: "fTag", maxlength: 600, placeholder: "akademik, s1, skripsi", value: d ? d.tag.join(", ") : "" });
    el.catatan = h("input", { class: "input", id: "fCatatan", maxlength: 500, placeholder: "Contoh: Pembaruan bab 2", value: d && !versiBaru ? (d.catatan_versi || "") : "" });

    const infoSumber = h("div", { class: "src-preview", "aria-live": "polite" });
    const infoThumb = h("div", { class: "src-preview", "aria-live": "polite" });
    const tagPrev = h("div", { class: "tag-preview" });
    const hintSumber = h("span", { class: "hint" });
    const noticeVersi = h("div", { class: "notice warn span-all" });
    const togVersi = d ? h("div", { class: "radio-row span-all" },
      h("label", {}, h("input", { type: "checkbox", id: "fVersiBaru", checked: versiBaru, on: { change: (e) => { versiBaru = e.target.checked; segarkan(); } } }),
        h("span", { text: "Simpan sebagai versi baru (versi saat ini dipindah ke riwayat)" }))) : null;

    function tagList() {
      return [...new Set(el.tag.value.split(/[\s,;]+/).map((t) => t.replace(/^#+/, "").toLowerCase().trim()).filter((t) => /^[a-z0-9][a-z0-9_.-]{0,39}$/.test(t)))].slice(0, 20);
    }
    function pratinjau(box, nilai, wajib, untukSampul) {
      const v = nilai.trim();
      if (!v) { box.replaceChildren(wajib ? h("span", { text: "" }) : h("span", { text: untukSampul ? "Kosong: memakai halaman pertama berkas Drive sebagai sampul." : "" })); return true; }
      const id = driveId(v);
      if (id) {
        const img = h("img", { src: G.thumb(id, 200), alt: "", referrerpolicy: "no-referrer" });
        const ket = h("span", {}, h("span", { class: "ok", text: "✓ Berkas Google Drive" }), " · ID ", h("code", { text: id }));
        img.addEventListener("error", () => { img.remove(); ket.append(h("br"), h("span", { class: "bad", text: "Sampul tidak dapat dimuat — pastikan akses berkas “Siapa saja yang memiliki link”." })); }, { once: true });
        box.replaceChildren(img, ket);
        return true;
      }
      if (!untukSampul && urlAman(v)) { box.replaceChildren(h("span", { class: "ok", text: "✓ Tautan eksternal (bukan berkas Drive)" })); return true; }
      box.replaceChildren(h("span", { class: "bad", text: untukSampul ? "Harus tautan atau ID berkas gambar di Google Drive." : "Harus tautan/ID berkas Google Drive, atau URL yang diawali https://" }));
      return false;
    }
    function segarkan() {
      const kat = KMAP[el.kategori.value];
      if (!d) el.kode.value = kat ? `${kat.prefix}-${String(nextNo(kat.prefix)).padStart(3, "0")} (otomatis)` : "Otomatis";
      hintSumber.textContent = kat && kat.kode === "link"
        ? "URL situs (https://…). Untuk tautan eksternal, isi sampul dengan gambar di Drive agar kartu tidak polos."
        : "Tempel tautan berbagi Google Drive (atau ID berkas). Pastikan akses berkas “Siapa saja yang memiliki link — Viewer”.";
      pratinjau(infoSumber, el.sumber.value, true, false);
      pratinjau(infoThumb, el.thumb.value, false, true);
      tagPrev.replaceChildren(...tagList().map((t) => h("span", { class: "chip", text: "#" + t })));
      noticeVersi.hidden = !(d && versiBaru);
      noticeVersi.textContent = d ? `Versi saat ini (${d.versi || "tanpa nomor"}, ${tglIndo(d.tanggal_update)}) akan dipindah ke riwayat. Isi nomor versi, tanggal, dan tautan berkas versi baru.` : "";
    }
    function nextNo(prefix) {
      return DOK.filter((x) => x.kode.startsWith(prefix + "-")).reduce((m, x) => Math.max(m, Number(x.kode.split("-").pop()) || 0), 0) + 1;
    }

    const btnSimpan = h("button", { class: "btn btn-primary", type: "submit", text: d ? (versiBaru ? "Simpan versi baru" : "Simpan perubahan") : "Simpan dokumen" });
    const form = h("form", { class: "card form-card", novalidate: true },
      h("div", { class: "form-grid" },
        noticeVersi, togVersi,
        fld("Kategori", el.kategori),
        fld("Kode dokumen", el.kode, h("span", { class: "hint", text: d ? "Kode tidak berubah walau kategori diganti." : "Dibuat otomatis saat disimpan." })),
        fld("Judul dokumen", el.judul, null, true),
        fld("Deskripsi", el.deskripsi, null, true),
        fld("Versi", el.versi),
        fld("Tanggal pembaruan", el.tanggal),
        fld("Tautan berkas Google Drive / URL", el.sumber, h("div", {}, hintSumber, infoSumber), true),
        fld("Sampul (opsional)", el.thumb, h("div", {}, h("span", { class: "hint", text: "Tautan gambar di Google Drive. Untuk PDF biasanya tidak perlu diisi." }), infoThumb), true),
        fld("Tag pencarian", el.tag, h("div", {}, h("span", { class: "hint", text: "Pisahkan dengan koma atau spasi; tanda # tidak perlu." }), tagPrev), true),
        fld("Catatan versi", el.catatan, null, true)),
      h("div", { class: "actions end", style: { "margin-top": "18px" } },
        h("a", { class: "btn btn-outline", href: d ? href.dok(d) : "#/kelola", text: "Batal" }), btnSimpan));

    form.addEventListener("input", () => { formKotor = true; segarkan(); btnSimpan.textContent = d ? (versiBaru ? "Simpan versi baru" : "Simpan perubahan") : "Simpan dokumen"; });
    el.kategori.addEventListener("change", segarkan);
    form.addEventListener("submit", async (e) => {
      e.preventDefault();
      const galat = [];
      if (!el.kategori.value) galat.push([el.kategori, "Pilih kategori."]);
      if (el.judul.value.trim().length < 3) galat.push([el.judul, "Judul minimal 3 karakter."]);
      if (!el.sumber.value.trim() || !pratinjau(infoSumber, el.sumber.value, true, false)) galat.push([el.sumber, "Tautan berkas/URL belum valid."]);
      if (el.thumb.value.trim() && !pratinjau(infoThumb, el.thumb.value, false, true)) galat.push([el.thumb, "Sampul harus berkas gambar di Google Drive."]);
      if (!el.tanggal.value) galat.push([el.tanggal, "Isi tanggal pembaruan."]);
      if (galat.length) { toast(galat[0][1], "bad"); galat[0][0].focus(); return; }
      btnSimpan.disabled = true; btnSimpan.textContent = "Menyimpan…";
      try {
        const p = { kategori: el.kategori.value, judul: el.judul.value.trim(), deskripsi: el.deskripsi.value.trim(), versi: el.versi.value.trim(),
          sumber: el.sumber.value.trim(), thumbnail: el.thumb.value.trim(), tanggal_update: el.tanggal.value, tag: tagList(), catatan_versi: el.catatan.value.trim() };
        const row = await q(K().rpc("simpan", { p_id: d ? d.id : null, p, p_versi_baru: !!(d && versiBaru) }));
        formKotor = false;
        await muatData();
        toast(d ? (versiBaru ? `Versi baru ${row.versi || ""} tersimpan.` : "Perubahan tersimpan.") : `${row.kode} ditambahkan.`, "ok");
        location.hash = "#/d/" + encodeURIComponent(row.kode);
      } catch (err) {
        toast(pesanError(err), "bad");
        btnSimpan.disabled = false; btnSimpan.textContent = d ? (versiBaru ? "Simpan versi baru" : "Simpan perubahan") : "Simpan dokumen";
      }
    });

    tampil(
      h("a", { class: "back", href: d ? href.dok(d) : "#/kelola", text: d ? "← " + d.judul : "← Kelola dokumen" }),
      h("div", { class: "page-head" }, h("div", {},
        h("p", { class: "eyebrow", text: d ? d.kode : "Admin" }),
        h("h1", { text: d ? (mode === "versi" ? "Unggah versi baru" : "Ubah dokumen") : "Tambah dokumen" }))),
      form);
    segarkan();
    formKotor = false;
    (d ? (versiBaru ? el.versi : el.judul) : (katAwal ? el.judul : el.kategori)).focus();
  }

  /* ================================================================ KELOLA (admin) */
  const KS = { cari: "", kat: "", urut: "kode", naik: true, hal: 1, per: 10 };
  function kelola() {
    if (!pantau()) return halamanError("Khusus admin", "Halaman ini hanya untuk admin dan pemantau Dokumen Geodesi.", h("a", { class: "btn btn-primary", href: "#/", text: "Kembali" }));
    renderNav("kelola");
    const tbody = h("tbody");
    const info = h("div");
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari kode, judul, tag…", value: KS.cari, "aria-label": "Cari" });
    const selKat = h("select", { class: "input", "aria-label": "Filter kategori" }, h("option", { value: "", text: "Semua kategori" }),
      katAktif().map((k) => h("option", { value: k.kode, text: k.nama, selected: KS.kat === k.kode })));
    const KOL = [["kode", "Kode"], ["judul", "Judul"], ["kategori", "Kategori"], ["versi", "Versi"], ["tanggal_update", "Diperbarui"], ["riwayat", "Riwayat"]];
    const thead = h("thead");
    const tabel = h("div", { class: "table-wrap" }, h("table", { class: "data" }, thead, tbody));

    function rows() {
      const kata = KS.cari.toLowerCase().split(/\s+/).filter(Boolean);
      const r = lihat().filter((d) => (!KS.kat || d.kategori === KS.kat) && kata.every((k) => d._cari.includes(k)));
      const nilai = (d) => KS.urut === "riwayat" ? (JRIW[d.id] || 0) : KS.urut === "kategori" ? namaKat(d.kategori) : String(d[KS.urut] || "");
      r.sort((a, b) => { const x = nilai(a), y = nilai(b); const c = typeof x === "number" ? x - y : x.localeCompare(y, "id", { numeric: true }); return KS.naik ? c : -c; });
      return r;
    }
    function gambar() {
      thead.replaceChildren(h("tr", {}, KOL.map(([k, t]) => h("th", { class: "sort", scope: "col", "aria-sort": KS.urut === k ? (KS.naik ? "ascending" : "descending") : null,
        on: { click: () => { KS.naik = KS.urut === k ? !KS.naik : true; KS.urut = k; gambar(); } } }, t, KS.urut === k ? (KS.naik ? " ▲" : " ▼") : "")), adm() ? h("th", { text: "Aksi" }) : null));
      const r = rows();
      const n = Math.max(1, Math.ceil(r.length / KS.per));
      KS.hal = Math.min(KS.hal, n);
      const isi = r.slice((KS.hal - 1) * KS.per, KS.hal * KS.per);
      tbody.replaceChildren(...(isi.length ? isi.map((d) => h("tr", {},
        h("td", {}, h("span", { class: "kode", text: d.kode })),
        h("td", {}, h("a", { class: "judul-sel", href: href.dok(d), text: d.judul }), d.url && d.kategori !== "link" ? h("span", { class: "badge dim", style: { "margin-left": "6px" }, text: "Tautan" }) : null),
        h("td", {}, h("span", { class: "badge", style: { background: "color-mix(in srgb, " + warna(d.kategori) + " 12%, #fff)", color: warna(d.kategori) }, text: namaKat(d.kategori) })),
        h("td", { class: "nowrap", text: d.versi || "—" }),
        h("td", { class: "nowrap", text: tglIndo(d.tanggal_update) }),
        h("td", { class: "num", text: String(JRIW[d.id] || 0) }),
        adm() ? h("td", { class: "nowrap" }, h("span", { class: "actions" },
          h("a", { class: "btn btn-sm btn-outline", href: href.dok(d) + "/edit", text: "Ubah" }),
          h("a", { class: "btn btn-sm btn-outline", href: href.dok(d) + "/versi", text: "Versi baru" }),
          h("button", { type: "button", class: "btn btn-sm btn-danger", text: "Hapus", on: { click: () => hapusDokumen(d) } }))) : null))
        : [h("tr", {}, h("td", { colspan: KOL.length + (adm() ? 1 : 0), class: "muted", style: { "text-align": "center", padding: "28px" }, text: "Tidak ada dokumen yang cocok." }))]));
      const pg = pager(r.length, KS.hal, KS.per, (p) => { KS.hal = p; gambar(); tabel.scrollIntoView({ behavior: "smooth", block: "start" }); });
      const selPer = h("select", { "aria-label": "Dokumen per halaman", on: { change: (e) => { KS.per = Number(e.target.value); KS.hal = 1; gambar(); } } },
        [10, 25, 50, 100].map((n) => h("option", { value: n, text: `${n} per halaman`, selected: KS.per === n })));
      info.replaceChildren(h("div", { class: "pager", id: "pagerKelola" },
        pg ? [...pg.childNodes] : h("span", { text: r.length ? `1–${r.length} dari ${r.length}` : "0 dokumen" }), selPer));
    }
    let tunda;
    cari.addEventListener("input", () => { clearTimeout(tunda); tunda = setTimeout(() => { KS.cari = cari.value.trim(); KS.hal = 1; gambar(); }, 150); });
    selKat.addEventListener("change", () => { KS.kat = selKat.value; KS.hal = 1; gambar(); });

    tampil(
      h("div", { class: "page-head" },
        h("div", {}, h("p", { class: "eyebrow", text: adm() ? "Admin" : "Pemantau" }), h("h1", { text: adm() ? "Kelola dokumen" : "Daftar dokumen" }),
          h("p", { class: "muted", text: `${lihat().length} dokumen · ${Object.values(JRIW).reduce((a, b) => a + b, 0)} riwayat versi. Berkas tetap di Google Drive; yang dikelola di sini hanya katalognya.` })),
        h("div", { class: "actions" },
          h("button", { type: "button", class: "btn btn-outline", text: "Unduh CSV", on: { click: unduhCsv } }),
          adm() ? h("a", { class: "btn btn-primary", href: "#/tambah" }, svg(IKON.tambah), "Tambah dokumen") : null)),
      h("div", { class: "toolbar" }, cari, selKat),
      tabel,
      info);
    gambar();
  }

  function unduhCsv() {
    const esc = (v) => { const s = String(v == null ? "" : v); return /[",\n;]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
    const head = ["kode", "judul", "kategori", "deskripsi", "versi", "tanggal_update", "drive_id", "url", "thumbnail_id", "tag", "catatan_versi", "jumlah_riwayat"];
    const lines = [head.join(",")].concat(lihat().sort((a, b) => a.kode.localeCompare(b.kode, "id", { numeric: true })).map((d) =>
      [d.kode, d.judul, namaKat(d.kategori), d.deskripsi, d.versi, d.tanggal_update, d.drive_id, d.url, d.thumbnail_id, d.tag.map((t) => "#" + t).join(" "), d.catatan_versi, JRIW[d.id] || 0].map(esc).join(",")));
    const blob = new Blob(["﻿" + lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
    const a = h("a", { href: URL.createObjectURL(blob), download: `dokumen-geodesi-${hariIni()}.csv` });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  }

  /* ================================================================ PRATINJAU TAMPILAN */
  const LABEL_MODE = { dosen: "dosen", mahasiswa: "mahasiswa" };
  function terapkanMode() {
    const bisa = bisaPratinjau();
    $("#btnLihatDosen").hidden = !bisa || mode === "dosen";
    $("#btnLihatMhs").hidden = !bisa || mode === "mahasiswa";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    $("#modeText").textContent = mode ? LABEL_MODE[mode] : "";
    $("#btnModeKembali").textContent = me.admin ? "Kembali ke tampilan admin" : "Kembali ke tampilan saya";
    $("#btnModeKembaliMenu").textContent = $("#btnModeKembali").textContent;
    document.body.classList.toggle("is-pratinjau", !!mode);
  }
  function gantiMode(m) {
    mode = m && bisaPratinjau() ? m : null;
    try { mode ? sessionStorage.setItem("dokumen.tampilan", mode) : sessionStorage.removeItem("dokumen.tampilan"); } catch (_) { /* abaikan */ }
    F.tag.clear(); F.hal = {};
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? `Pratinjau tampilan ${LABEL_MODE[mode]} aktif.` : "Kembali ke tampilan Anda.");
    if (mode && /^#\/(kelola|tambah)|\/(edit|versi)$/.test(location.hash)) location.hash = "#/";
    else route();
  }

  /* ================================================================ ROUTER */
  let hashSebelum = location.hash;
  let abaikanSekali = false;
  async function route() {
    if (abaikanSekali) { abaikanSekali = false; return; }
    if (formKotor) {
      const tinggal = await dialog({ title: "Perubahan belum disimpan", body: "Isian formulir akan hilang bila Anda meninggalkan halaman ini.", ok: "Tinggalkan halaman", danger: true });
      if (!tinggal) { abaikanSekali = true; location.hash = hashSebelum; return; }
      formKotor = false;
    }
    hashSebelum = location.hash;
    document.title = "Dokumen Geodesi — Dokumen & Panduan · Teknik Geodesi UGM";
    const raw = location.hash.replace(/^#\/?/, "");
    const [path, qs] = raw.split("?");
    const seg = path.split("/").filter(Boolean).map((s) => { try { return decodeURIComponent(s); } catch (_) { return s; } });
    const params = new URLSearchParams(qs || "");
    window.scrollTo(0, 0);
    try {
      if (!seg.length) return katalog(null);
      if (seg[0] === "k" && seg[1]) return katalog(seg[1]);
      if (seg[0] === "d" && seg[1] && !seg[2]) return await detail(seg[1]);
      if (seg[0] === "d" && seg[1] && (seg[2] === "edit" || seg[2] === "versi")) return formDokumen(seg[2], seg[1]);
      if (seg[0] === "tambah") return formDokumen("tambah", null, params.get("k"));
      if (seg[0] === "kelola") return kelola();
      location.replace("#/");
    } catch (e) {
      console.error(e);
      halamanError("Terjadi kesalahan", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: route } }));
    }
  }

  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !window.MyDTGD.db) return halamanError("Modul login tidak termuat", "Periksa koneksi internet lalu muat ulang halaman.");
    DB = MyDTGD.db;
    const session = await MyDTGD.wajibMasuk();
    try {
      me = await q(K().rpc("saya"));
    } catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} tidak terdaftar atau belum diberi akses ke Dokumen Geodesi. Hubungi admin departemen.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try { const m = sessionStorage.getItem("dokumen.tampilan"); mode = bisaPratinjau() && LABEL_MODE[m] ? m : null; } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatDosen").onclick = () => gantiMode("dosen");
    $("#btnLihatMhs").onclick = () => gantiMode("mahasiswa");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    try {
      await muatData();
    } catch (e) {
      return halamanError("Tidak dapat memuat dokumen", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./dokumengeodesi/")); });
    window.addEventListener("hashchange", route);
    route();
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
