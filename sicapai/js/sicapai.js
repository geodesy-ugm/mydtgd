/* ==========================================================================
   SICAPAI v2 — Sistem Informasi Capaian Kinerja (TCK) Departemen Teknik Geodesi FT UGM
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal MyDTGD (MyDTGD.wajibMasuk).
   * Data dari Supabase schema `sicapai` (RLS). Capaian TCK, persentase & status DIHITUNG DATABASE
     (kolom generated) — tampilan "s.d. triwulan" dihitung ulang di browser dengan aturan yang sama (js/hitung.js).
   * PIC: mengisi TW1–TW4 + tautan bukti untuk indikator yang ditugaskan kepadanya (RPC simpan_capaian).
   * Admin SICAPAI / superadmin: Assign PIC & Set Target, kelola indikator & definisi, buka/kunci tahun,
     tandai "tidak mungkin tercapai", mengisi semua indikator — semuanya diperiksa ulang di database.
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
    kunci: "M5 11h14v10H5z|M8 11V7a4 4 0 0 1 8 0v4",
    buka_kunci: "M5 11h14v10H5z|M8 11V7a4 4 0 0 1 7.9-1",
    info: "M12 16v-4|M12 8h.01|M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z",
    larang: "M4.9 4.9l14.2 14.2|M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z",
    tren: "M3 17l6-6 4 4 8-8|M14 7h7v7",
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

  /** Dialog konfirmasi; `ketik` = teks yang harus diketik. Batal → false. */
  function dialog({ title, body, ok = "Lanjutkan", danger = false, ketik = null, catatan = null }) {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const field = ketik ? h("input", { class: "input", type: "text", autocomplete: "off", "aria-label": "Ketik " + ketik, placeholder: ketik }) : null;
      const btnOk = h("button", { class: "btn " + (danger ? "btn-danger" : "btn-primary"), type: "button", text: ok, disabled: !!ketik });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      if (field) field.addEventListener("input", () => { btnOk.disabled = field.value.trim().toUpperCase() !== String(ketik).toUpperCase(); });
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: title }), body ? h("p", { text: body }) : null,
          catatan ? h("div", { class: "notice warn", text: catatan }) : null,
          ketik ? h("label", { class: "label" }, "Ketik ", h("code", { text: ketik }), " untuk mengonfirmasi") : null, field),
        h("div", { class: "dlg-foot" }, btnNo, btnOk));
      const close = (v) => { dlg.close(); resolve(v); };
      btnNo.onclick = () => close(false);
      btnOk.onclick = () => close(true);
      if (field) field.addEventListener("keydown", (e) => { if (e.key === "Enter" && !btnOk.disabled) btnOk.click(); });
      dlg.oncancel = () => resolve(false);
      dlg.showModal();
      (field || btnOk).focus();
    });
  }
  /** Dialog lebar (formulir). Mengembalikan {dlg, tutup}. `sebelumTutup` → false membatalkan tutup. */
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
    dlg.oncancel = (e) => { if (sebelumTutup) { e.preventDefault(); tutup(); } };
    if (!dlg.open) dlg.showModal();
    dlg.querySelector(".dlg-body").scrollTop = 0;
    return { dlg, tutup };
  }

  function waktuIndo(ts) {
    const d = new Date(ts);
    if (!ts || Number.isNaN(d.getTime())) return "—";
    return d.toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });
  }
  const hariIni = () => { const d = new Date(); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 10); };
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();
  const urlAman = (u) => (typeof u === "string" && /^https:\/\/[^\s<>"]+$/.test(u.trim()) ? u.trim() : null);
  const csvEsc = (v) => `"${String(v === null || v === undefined ? "" : v).replace(/"/g, '""')}"`;
  function unduhCsv(nama, baris) {
    const blob = new Blob(["﻿" + baris.join("\r\n")], { type: "text/csv;charset=utf-8" });
    const a = h("a", { href: URL.createObjectURL(blob), download: nama });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  }
  const angkaCsv = (v) => (v === null || v === undefined ? "" : String(Number(v)).replace(".", ","));

  /* ---------------------------------------------------------------- state */
  let DB = null, me = null, mode = null;   // mode: null | "pengguna" (pratinjau admin)
  const C = () => DB.schema("sicapai");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const D = { bidang: [], bmap: {}, periode: [], pmap: {}, ind: [], byId: {}, pic: {} };
  const adm = () => !!(me && me.admin) && !mode;
  const tahunList = () => D.periode.filter((p) => p.id !== "master").map((p) => p.id).sort();
  /** Tahun bawaan: tahun kalender berjalan bila ada; selain itu tahun terakhir yang sudah dimulai; selain itu yang terbaru. */
  const tahunTerbaru = () => {
    const t = tahunList(), kini = String(new Date().getFullYear());
    if (t.includes(kini)) return kini;
    const lalu = t.filter((y) => y <= kini);
    return lalu[lalu.length - 1] || t[t.length - 1] || null;
  };
  const indPeriode = (pid) => D.ind.filter((r) => r.periode === pid);
  const picDari = (r) => D.pic[r.id] || [];
  const milik = (r) => picDari(r).some((p) => p.orang_id === me.id);
  const terkunci = (pid) => !!(D.pmap[pid] && D.pmap[pid].terkunci);
  const bolehIsi = (r) => r.periode !== "master" && (adm() || (milik(r) && !terkunci(r.periode)));
  const warnaBidang = (k) => (D.bmap[k] && D.bmap[k].warna) || "#2f74e6";
  const namaBidang = (k, singkat) => (D.bmap[k] ? (singkat ? D.bmap[k].singkat : D.bmap[k].nama) : k);
  const namaPeriode = (pid) => (pid === "master" ? "Templat Master" : "TCK " + pid);
  let THN = null;   // tahun aktif (dipakai bersama halaman)

  async function muatData() {
    const [bid, per, ind, pic] = await Promise.all([
      q(C().from("bidang").select("kode,nama,singkat,warna,urutan").order("urutan")),
      q(C().from("periode").select("id,tahun,terkunci,catatan,disalin_dari,updated_at").order("id")),
      q(C().from("indikator").select("*").order("periode").order("urutan")),
      q(C().rpc("daftar_pic", { p_periode: null })),
    ]);
    D.bidang = bid; D.bmap = Object.fromEntries(bid.map((b) => [b.kode, b]));
    D.periode = per; D.pmap = Object.fromEntries(per.map((p) => [p.id, p]));
    D.ind = ind.map(normalRow); D.byId = Object.fromEntries(D.ind.map((r) => [r.id, r]));
    D.pic = {};
    (pic || []).forEach((p) => { (D.pic[p.indikator_id] = D.pic[p.indikator_id] || []).push(p); });
    if (!THN || !D.pmap[THN]) {
      let simpan = null;
      try { simpan = sessionStorage.getItem("sicapai.tahun"); } catch (_) { /* abaikan */ }
      THN = simpan && D.pmap[simpan] && simpan !== "master" ? simpan : tahunTerbaru();
    }
  }
  function normalRow(r) {
    ["target", "tw1", "tw2", "tw3", "tw4", "capaian", "persen"].forEach((k) => { r[k] = r[k] === null || r[k] === undefined ? null : Number(r[k]); });
    r._kunci = HX.kunci(r.nama);
    r._cari = [r.no, r.nama, r.program, r.keterangan, r.sumber].join(" ").toLowerCase();
    return r;
  }
  function pakaiTahun(pid) {
    if (pid && D.pmap[pid] && pid !== "master") {
      THN = pid;
      try { sessionStorage.setItem("sicapai.tahun", pid); } catch (_) { /* abaikan */ }
    }
    return THN;
  }

  /* ----------------------------------------------------------- tampilan umum */
  const app = () => $("#app");
  function tampil(...nodes) {
    document.body.classList.toggle("lebar", /^#\/(tck|pic)/.test(location.hash));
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
  function fieldSel(id, opsi, nilai, label, onChange) {
    return h("div", { class: "field" }, h("label", { for: id, text: label }),
      h("select", { id, class: "input", on: { change: (e) => onChange(e.target.value) } },
        opsi.map(([v, t]) => h("option", { value: v, selected: String(v) === String(nilai), text: t }))));
  }
  /** Pemilih tahun: tautan ke rute `prefix/<tahun>`. */
  function pilihTahun(prefix, aktif, denganMaster = false) {
    const ids = [...(denganMaster ? ["master"] : []), ...tahunList()];
    return h("nav", { class: "seg", "aria-label": "Pilih tahun TCK" }, ids.map((id) => h("a", {
      href: `${prefix}/${id}`, class: id === aktif ? "active" : null, "aria-current": id === aktif ? "page" : null,
      title: terkunci(id) ? `TCK ${id} terkunci` : null,
    }, id === "master" ? "Master" : id, terkunci(id) ? svg(IKON.kunci, 12) : null)));
  }
  const statusPill = (st, singkat) => h("span", { class: "status-pill " + st, title: singkat ? (st === "ok" ? "Tercapai" : st === "off" ? "Tidak mungkin tercapai" : "Belum tercapai") : null,
    text: st === "ok" ? "✓ Tercapai" : st === "off" ? "Tidak mungkin" : singkat ? "✕ Belum" : "✕ Belum tercapai" });
  const bidangBadge = (k) => h("span", { class: "badge bidang-badge", style: { "--accent": warnaBidang(k) }, text: namaBidang(k, true) });
  function picChips(r) {
    const ps = picDari(r);
    if (!ps.length) return h("span", { class: "muted small", text: "PIC belum ditetapkan" });
    return h("span", { class: "pic-chips" }, ps.map((p) => h("span", { class: "pic-chip" + (p.orang_id === me.id ? " saya" : ""), title: p.email, text: p.nama })));
  }

  function renderNav(aktif) {
    const tugas = THN ? indPeriode(THN).filter(milik).length : 0;
    const items = [
      ["#/", "Beranda", "beranda"],
      ["#/tck", "Pengisian TCK", "tck", tugas ? String(tugas) : null],
      ["#/pic", "Assign PIC & Target", "pic"],
      ["#/tren", "Tren", "tren"],
    ];
    if (adm()) items.push(["#/kelola", "Kelola", "kelola", "Admin"]);
    $("#mainNav").replaceChildren(...items.map(([u, t, k, pill]) => h("a", { href: u, class: aktif === k ? "active" : null, "aria-current": aktif === k ? "page" : null },
      t, pill ? h("span", { class: "pill", title: k === "tck" ? "Indikator yang ditugaskan kepada Anda" : null, text: pill }) : null)));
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
    else if (me.admin) chips.push(["Admin SICAPAI", "gold"]);
    if (me.jumlah_pic > 0) chips.push(["PIC TCK", ""]);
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

  /* ================================================================ DIALOG: definisi & isian */
  function dialogDefinisi(r) {
    bukaBesar(r.nama, `Definisi indikator ${r.no} · ${namaPeriode(r.periode)}`,
      h("div", { class: "grid", style: { gap: "12px" } },
        r.definisi ? h("div", { class: "info-box pre", text: r.definisi }) : h("div", { class: "notice info", text: "Definisi operasional indikator ini belum diisi admin." }),
        h("dl", { class: "kv" },
          h("dt", { text: "Bidang" }), h("dd", { text: namaBidang(r.bidang) }),
          r.program ? [h("dt", { text: "Program Renstra" }), h("dd", { text: r.program })] : null,
          h("dt", { text: "Cara hitung" }), h("dd", { text: r.cara_hitung === "maks" ? "Nilai terbesar TW1–TW4 (data posisi/kumulatif)" : "Jumlah TW1 + TW2 + TW3 + TW4" }),
          r.sumber ? [h("dt", { text: "Sumber data UGM" }), h("dd", { text: r.sumber })] : null,
          r.keterangan ? [h("dt", { text: "Keterangan" }), h("dd", { text: r.keterangan })] : null)),
      [h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => $("#dialogBesar").close() } })]);
  }

  function pengisi(r) {
    if (!r.diisi_oleh) return null;
    if (r.diisi_oleh === me.id) return "Anda";
    const p = picDari(r).find((x) => x.orang_id === r.diisi_oleh);
    return p ? p.nama : "admin";
  }

  function formIsian(r, setelah) {
    const bisa = bolehIsi(r);
    const kunciTw = ["tw1", "tw2", "tw3", "tw4"];
    const nilaiAwal = (v) => (v === null || v === undefined ? "" : HX.fmtAngka(v, 8));
    const inputs = kunciTw.map((k, i) => h("input", { class: "input", type: "text", inputmode: "decimal", autocomplete: "off", id: "isi-" + k,
      value: nilaiAwal(r[k]), placeholder: "belum diisi", readonly: !bisa, "aria-label": "Capaian triwulan " + (i + 1) }));
    const bukti = h("input", { class: "input", type: "url", id: "isi-bukti", placeholder: "https://drive.google.com/drive/folders/…", value: r.bukti_url || "", readonly: !bisa });
    const hasil = h("div", { class: "hasil", "aria-live": "polite" });
    const awal = JSON.stringify([...inputs.map((x) => x.value.trim()), bukti.value.trim()]);
    const kotorForm = () => JSON.stringify([...inputs.map((x) => x.value.trim()), bukti.value.trim()]) !== awal;
    function baca() {
      const v = inputs.map((x) => HX.bacaIsian(x.value));
      inputs.forEach((x, i) => x.classList.toggle("invalid", Number.isNaN(v[i])));
      return v;
    }
    function gambar() {
      const v = baca().map((x) => (Number.isNaN(x) ? null : x));
      const cap = HX.capaian(r.cara_hitung, v), p = HX.persen(r.cara_hitung, r.target, v), ok = p >= 1 - 1e-12;
      hasil.replaceChildren(
        h("div", null, h("span", { text: "Capaian TCK" }), h("b", { text: HX.fmtNilai(cap, r.satuan) })),
        h("div", null, h("span", { text: "Target" }), h("b", { text: HX.fmtNilai(r.target, r.satuan) })),
        h("div", { class: ok ? "ok" : "no" }, h("span", { text: ok ? "Tercapai" : "Belum tercapai" }), h("b", { text: HX.fmtPersen(p) })));
    }
    inputs.forEach((x) => x.addEventListener("input", gambar));
    gambar();
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), "Simpan capaian");
    const isi = h("div", { class: "grid", style: { gap: "14px" } },
      !bisa ? h("div", { class: "notice warn", text: r.periode === "master" ? "Templat Master tidak memiliki capaian."
        : terkunci(r.periode) && milik(r) ? `TCK ${r.periode} sudah dikunci admin. Hubungi admin SICAPAI bila perlu koreksi.`
        : "Hanya PIC indikator ini (atau admin) yang dapat mengisi capaian." }) : null,
      h("div", { class: "info-box" }, h("span", { class: "label", text: "Indikator" }), h("div", { style: { "font-weight": "700", color: "var(--ink-900)" }, text: r.nama }),
        h("div", { class: "sub actions", style: { "margin-top": "8px", gap: "6px" } }, bidangBadge(r.bidang), picChips(r),
          h("span", { class: "badge dim", text: "Target " + HX.fmtNilai(r.target, r.satuan) })),
        h("details", { class: "def", style: { "margin-top": "8px" } }, h("summary", { class: "linkbtn small", text: "Lihat definisi operasional" }),
          h("div", { class: "pre small", style: { "margin-top": "6px" }, text: r.definisi || "Definisi belum diisi admin." }))),
      h("div", { class: "notice info" }, svg(IKON.info, 18),
        h("span", null, r.cara_hitung === "maks"
          ? "Capaian TCK = nilai TERBESAR dari TW1–TW4 (indikator posisi/kumulatif: isi angka per akhir triwulan)."
          : "Capaian TCK = JUMLAH TW1 + TW2 + TW3 + TW4 (isi capaian baru pada masing-masing triwulan).",
          r.satuan === "rupiah" ? " Satuan Rupiah: isi angka tanpa titik/koma ribuan juga boleh." : "")),
      h("div", { class: "tw-grid" }, inputs.map((x, i) => h("div", { class: "field" }, h("label", { for: x.id, text: "Triwulan " + (i + 1) }), x))),
      h("span", { class: "hint muted small", text: "Kosongkan triwulan yang belum dilaporkan. Desimal memakai koma (37,94) atau titik (37.94)." }),
      hasil,
      h("div", { class: "field" }, h("label", { for: "isi-bukti", text: "Tautan bukti (Google Drive)" }), bukti,
        h("span", { class: "hint", text: "Folder/berkas bukti di Google Drive resmi Departemen. Pastikan admin & pimpinan diberi akses lihat." }),
        urlAman(r.bukti_url) ? h("a", { href: urlAman(r.bukti_url), target: "_blank", rel: "noopener noreferrer", class: "small" }, svg(IKON.buka, 12), " Buka bukti saat ini") : null),
      r.diisi_pada ? h("p", { class: "muted small", text: `Terakhir diisi ${waktuIndo(r.diisi_pada)}${pengisi(r) ? " oleh " + pengisi(r) : ""}.` }) : null);
    const { tutup } = bukaBesar(`Capaian ${r.no} · ${namaPeriode(r.periode)}`, bisa ? "Isi capaian TCK" : "Detail capaian TCK", isi,
      [h("button", { class: "btn btn-outline", type: "button", text: bisa ? "Batal" : "Tutup", on: { click: () => tutup() } }), bisa ? btn : null],
      async () => !bisa || !kotorForm() || dialog({ title: "Perubahan belum disimpan", body: "Isian capaian akan hilang bila dialog ditutup.", ok: "Tutup tanpa menyimpan", danger: true }));
    btn.onclick = async () => {
      const v = baca();
      if (v.some((x) => Number.isNaN(x))) return toast("Isian triwulan harus berupa angka.", "bad");
      const b = bukti.value.trim();
      if (b && !urlAman(b)) return toast("Tautan bukti harus diawali https:// dan tanpa spasi.", "bad");
      btn.disabled = true;
      try {
        const baru = await q(C().rpc("simpan_capaian", { p_id: r.id, p_tw1: v[0], p_tw2: v[1], p_tw3: v[2], p_tw4: v[3], p_bukti: b || null, p_versi: r.updated_at }));
        Object.assign(r, normalRow(baru));
        tutup(true);
        toast(`Capaian ${r.no} tersimpan: ${HX.fmtPersen(r.persen)} — ${r.tercapai ? "tercapai" : "belum tercapai"}.`, "ok");
        if (setelah) setelah();
      } catch (e) {
        btn.disabled = false;
        if (/diubah orang lain/.test(pesanError(e))) {
          toast(pesanError(e), "bad");
          await muatData(); tutup(true); if (setelah) setelah();
        } else toast(pesanError(e), "bad");
      }
    };
    if (bisa) inputs[0].focus();
  }

  async function toggleMustahil(r, setelah) {
    const jadi = !r.tidak_mungkin;
    const ok = await dialog({ title: jadi ? "Tandai tidak mungkin tercapai?" : "Batalkan tanda tidak mungkin?",
      body: `Indikator ${r.no}: ${r.nama}`, ok: jadi ? "Tandai" : "Batalkan tanda", danger: jadi,
      catatan: jadi ? `Indikator ini dikeluarkan dari hitungan tercapai/belum di dashboard ${namaPeriode(r.periode)} dan ditampilkan di tabel "Tidak mungkin tercapai".` : null });
    if (!ok) return;
    try {
      r.tidak_mungkin = await q(C().rpc("tandai_tidak_mungkin", { p_id: r.id, p_nilai: jadi }));
      toast(jadi ? `Indikator ${r.no} ditandai tidak mungkin tercapai.` : `Tanda pada indikator ${r.no} dibatalkan.`, "ok");
      await muatData();
      if (setelah) setelah();
    } catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ GRAFIK (SVG, tanpa pustaka) — interaktif
     Pola sama dengan Lapor Geodesi / SIRISMA / AKURASI: arahkan kursor ke elemen grafik → tooltip kecil berisi rincian,
     elemen lain diredupkan (sorotan). Ponsel: ketuk untuk menampilkan, ketuk di luar atau gulir untuk menutup. */
  const W_OK = "#15803d", W_NO = "#c53030", W_OFF = "#7f1d1d";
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
    if (tipAktif) { const k = tipAktif.keluar; tipAktif = null; k(); }
  }
  document.addEventListener("pointerdown", (e) => { if (tipAktif && !tipAktif.el.contains(e.target)) tutupTip(); });
  window.addEventListener("scroll", () => { if (tipAktif && tipAktif.sentuh) tutupTip(); }, { passive: true });
  window.addEventListener("hashchange", () => tutupTip());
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
    // keyboard (Tab): fokus menampilkan tooltip di tengah elemen
    el.addEventListener("focus", () => { if (tipAktif && tipAktif.el === el) return; const r = el.getBoundingClientRect(); tampilkan({ clientX: r.left + r.width / 2, clientY: r.top + r.height / 2 }, false); });
    el.addEventListener("blur", () => { if (tipAktif && tipAktif.el === el) tutupTip(); });
  }
  /** Porsi v dari tot, mis. "74,2%". */
  const porsi = (v, tot) => (tot ? `${(Math.round((v / tot) * 1000) / 10).toLocaleString("id-ID")}%` : "—");

  /** Donut realisasi: irisan Tercapai / Belum tercapai (dari indikator aktif). "Tidak mungkin" hanya di legenda. */
  function donut(ok, no, mustahil, labelTw) {
    const aktif = ok + no, tot = aktif || 1;
    const R = 15.9155, K = 2 * Math.PI * R;
    const pusatB = Math.round((ok * 100) / tot) + "%", pusatS = "indikator tercapai";
    const box = s("svg", { viewBox: "0 0 42 42", role: "img", "aria-label": `${ok} tercapai, ${no} belum tercapai${mustahil ? `, ${mustahil} tidak mungkin` : ""}` },
      s("circle", { cx: 21, cy: 21, r: R, fill: "none", stroke: "#e5e9f0", "stroke-width": 6 }));
    const pB = h("b", { text: pusatB }), pS = h("span", { text: pusatS });
    const legend = h("div", { class: "legend" });
    const lepas = () => {
      box.classList.remove("fokus"); box.querySelectorAll(".seg.on").forEach((c) => c.classList.remove("on"));
      legend.querySelectorAll(".on").forEach((c) => c.classList.remove("on")); pB.textContent = pusatB; pS.textContent = pusatS;
    };
    const kaki = `dari ${aktif} indikator aktif · ${labelTw}` + (mustahil ? ` (${mustahil} tidak mungkin tidak dihitung)` : "");
    let geser = 0;
    [{ l: "Tercapai", v: ok, c: W_OK }, { l: "Belum tercapai", v: no, c: W_NO }].forEach((sg) => {
      const f = sg.v / tot;
      const c = sg.v ? s("circle", { class: "seg", cx: 21, cy: 21, r: R, fill: "none", stroke: sg.c, "stroke-width": 6,
        "stroke-dasharray": `${f * K} ${K - f * K}`, "stroke-dashoffset": -geser * K }) : null;
      const lg = h("span", { class: "lg", tabindex: "0" }, h("i", { style: { background: sg.c } }), `${sg.l} ${sg.v}`);
      const sorot = () => { box.classList.add("fokus"); if (c) c.classList.add("on"); lg.classList.add("on"); pB.textContent = String(sg.v); pS.textContent = porsi(sg.v, aktif) + " " + sg.l.toLowerCase(); };
      const tip = () => isiTip(sg.l, [{ l: "Jumlah indikator", v: String(sg.v), c: sg.c }, { l: "Porsi", v: porsi(sg.v, aktif) }], kaki);
      if (c) { pasangTip(c, tip, sorot, lepas); box.append(c); }
      pasangTip(lg, tip, sorot, lepas);
      legend.append(lg);
      geser += f;
    });
    if (mustahil) {
      const lg = h("span", { class: "lg", tabindex: "0" }, h("i", { style: { background: W_OFF } }), `Tidak mungkin ${mustahil}`);
      pasangTip(lg, () => isiTip("Tidak mungkin tercapai", [{ l: "Jumlah indikator", v: String(mustahil), c: W_OFF }],
        "Ditandai admin; tidak dihitung dalam persentase tercapai."), () => { box.classList.add("fokus"); lg.classList.add("on"); }, lepas);
      legend.append(lg);
    }
    return h("div", { class: "donut-box" },
      h("div", { class: "donut" }, box, h("div", { class: "pusat" }, h("div", null, pB, pS))), legend);
  }

  /** Bar horizontal per bidang (Tercapai | Belum | Tidak mungkin). Arahkan ke baris → rincian bidang;
   *  ke legenda → status tersebut disorot di semua bidang. */
  function barBidang(rk, labelTw) {
    const ST = [["ok", "Tercapai", W_OK], ["no", "Belum tercapai", W_NO], ["off", "Tidak mungkin", W_OFF]];
    const list = h("div", { class: "hbar interaktif" });
    D.bidang.forEach((b) => {
      const x = rk[b.kode] || { ok: 0, no: 0, off: 0, total: 0 };
      const tot = x.total || 1;
      const row = h("div", { class: "hbar-row" },
        h("div", { class: "hbar-label" }, b.singkat, h("small", { text: `${x.ok} dari ${x.total} tercapai` })),
        h("div", { class: "hbar-track", role: "img", "aria-label": `${b.singkat}: ${x.ok} tercapai, ${x.no} belum, ${x.off} tidak mungkin` },
          ST.map(([k]) => (x[k] ? h("span", { class: k, style: { width: (x[k] * 100) / tot + "%" }, text: String(x[k]) }) : null))));
      pasangTip(row, () => isiTip(b.nama, [
        ...ST.filter(([k]) => k !== "off" || x.off).map(([k, l, c]) => ({ l, v: String(x[k]), c })),
        { l: "Total indikator", v: String(x.total), tebal: true }],
      x.ok + x.no ? `${porsi(x.ok, x.ok + x.no)} indikator aktif tercapai · ${labelTw}` : "Belum ada indikator aktif"),
      () => { list.classList.add("fokus"); row.classList.add("on"); }, () => { list.classList.remove("fokus"); row.classList.remove("on"); });
      list.append(row);
    });
    const legend = h("div", { class: "legend" }, ST.map(([k, l, c]) => {
      const lg = h("span", { class: "lg", tabindex: "0" }, h("i", { style: { background: c } }), l);
      const jml = D.bidang.reduce((a, b) => a + ((rk[b.kode] || {})[k] || 0), 0);
      pasangTip(lg, () => isiTip(l, D.bidang.map((b) => ({ l: b.singkat, v: String((rk[b.kode] || {})[k] || 0), c: b.warna }))
        .concat([{ l: "Semua bidang", v: String(jml), tebal: true }]), `${porsi(jml, rk._semua.total)} dari ${rk._semua.total} indikator · ${labelTw}`),
      () => { list.classList.add("fokus-st"); list.dataset.st = k; lg.classList.add("on"); },
      () => { list.classList.remove("fokus-st"); delete list.dataset.st; lg.classList.remove("on"); });
      return lg;
    }));
    return h("div", null, list, legend);
  }

  /** Kolom vertikal: kategori × seri (data[i]). tumpuk = bertumpuk. tip(i) → {judul, baris, kaki} untuk satu kolom;
   *  tipSeri(j) → idem untuk legenda (seri disorot di semua kolom). */
  function kolom(kategori, seri, { tumpuk = false, maks = null, satuan = "", tip = null, tipSeri = null, label = "Grafik" } = {}) {
    const W = Math.max(480, kategori.length * (tumpuk ? 90 : 40 + seri.length * 26)), H = 260, L = 40, B = 34, T = 18;
    const puncak = Math.max(1, ...kategori.map((_, i) => (tumpuk ? seri.reduce((a, sr) => a + (sr.data[i] || 0), 0) : Math.max(...seri.map((sr) => sr.data[i] || 0)))));
    const nilaiMaks = maks || Math.ceil(puncak / 4) * 4;
    const skala = (v) => ((H - B - T) * v) / nilaiMaks;
    const el = s("svg", { class: "vbar interaktif", viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": label + ": " + kategori.join(", ") });
    for (let g = 0; g <= 4; g++) {
      const y = H - B - ((H - B - T) * g) / 4;
      el.append(s("line", { x1: L, x2: W - 6, y1: y, y2: y, stroke: "#e5e9f0" }),
        s("text", { x: L - 6, y: y + 4, "text-anchor": "end", "font-size": 11, fill: "#64748b" }, Math.round((nilaiMaks * g) / 4) + satuan));
    }
    const lebarKat = (W - L - 6) / kategori.length;
    kategori.forEach((kat, i) => {
      const x0 = L + i * lebarKat;
      const g = s("g", { class: "kol", tabindex: "0" });
      g.append(s("rect", { class: "hit", x: x0 + 2, y: T - 8, width: lebarKat - 4, height: H - B - T + 8, rx: 8, fill: "transparent" }));
      if (tumpuk) {
        let y = H - B; const bw = Math.min(54, lebarKat * 0.55); const x = x0 + (lebarKat - bw) / 2;
        seri.forEach((sr, j) => {
          const v = sr.data[i] || 0; if (!v) return;
          const tg = skala(v); y -= tg;
          g.append(s("rect", { class: "bar", "data-seri": j, x, y, width: bw, height: tg, fill: sr.warna, rx: 3 }));
          if (tg > 14) g.append(s("text", { class: "val", "data-seri": j, x: x + bw / 2, y: y + tg / 2 + 4, "text-anchor": "middle", "font-size": 12, "font-weight": 800, fill: "#fff" }, v));
        });
      } else {
        const bw = Math.min(30, (lebarKat * 0.8) / seri.length); const x1 = x0 + (lebarKat - bw * seri.length) / 2;
        seri.forEach((sr, j) => {
          const v = sr.data[i]; if (v === null || v === undefined) return;
          const tg = skala(v), x = x1 + j * bw, y = H - B - tg;
          g.append(s("rect", { class: "bar", "data-seri": j, x: x + 1, y, width: bw - 2, height: Math.max(tg, 1), fill: sr.warna, rx: 3 }),
            s("text", { class: "val", "data-seri": j, x: x + bw / 2, y: y - 4, "text-anchor": "middle", "font-size": 10.5, "font-weight": 700, fill: "#334155" }, v + satuan));
        });
      }
      g.append(s("text", { x: x0 + lebarKat / 2, y: H - B + 18, "text-anchor": "middle", "font-size": 13, "font-weight": 800, fill: "#0f172a" }, kat));
      const isiKol = () => {
        const t = tip ? tip(i) : { judul: String(kat), baris: seri.map((sr) => ({ l: sr.nama, v: sr.data[i] === null || sr.data[i] === undefined ? "—" : sr.data[i] + satuan, c: sr.warna })) };
        return isiTip(t.judul, t.baris, t.kaki);
      };
      pasangTip(g, isiKol, () => { el.classList.add("fokus"); g.classList.add("on"); }, () => { el.classList.remove("fokus"); g.classList.remove("on"); });
      el.append(g);
    });
    const legend = h("div", { class: "legend" }, seri.map((sr, j) => {
      const lg = h("span", { class: "lg", tabindex: "0" }, h("i", { style: { background: sr.warna } }), sr.nama);
      const sorot = () => { el.classList.add("fokus-seri"); el.querySelectorAll(`[data-seri="${j}"]`).forEach((x) => x.classList.add("on")); lg.classList.add("on"); };
      const lepas = () => { el.classList.remove("fokus-seri"); el.querySelectorAll("[data-seri].on").forEach((x) => x.classList.remove("on")); lg.classList.remove("on"); };
      pasangTip(lg, () => {
        const t = tipSeri ? tipSeri(j) : { judul: sr.nama, baris: kategori.map((k, i) => ({ l: String(k), v: sr.data[i] === null || sr.data[i] === undefined ? "—" : sr.data[i] + satuan })) };
        return isiTip(t.judul, t.baris, t.kaki);
      }, sorot, lepas);
      return lg;
    }));
    return h("div", null, h("div", { class: "vbar-wrap" }, el), legend);
  }

  /* ================================================================ BERANDA (dashboard) */
  const F = { tw: 0, cari: "", bidang: "", status: "", saya: false, tren: null };
  const LABEL_TW = ["Setahun", "s.d. TW1", "s.d. TW2", "s.d. TW3", "s.d. TW4"];

  function itemInd(r, n) {
    const x = HX.sampai(r, n);
    const st = r.tidak_mungkin ? "off" : x.tercapai ? "ok" : "no";
    return h("div", { class: "ind-item", style: { "--accent": warnaBidang(r.bidang) } },
      h("div", { class: "top" },
        h("div", { class: "nm" }, h("span", { class: "no", text: r.no }), r.nama),
        h("span", { class: "pct " + (st === "ok" ? "ok" : "no"), text: HX.fmtPersen(x.persen) })),
      h("div", { class: "prog" }, h("i", { class: st === "ok" ? "ok" : null, style: { width: Math.min(100, x.persen * 100) + "%" } })),
      h("div", { class: "meta" },
        h("span", null, "Capaian ", h("b", { text: HX.fmtNilai(x.capaian, r.satuan) }), " / target ", h("b", { text: HX.fmtNilai(r.target, r.satuan) })),
        h("span", null, picChips(r)),
        urlAman(r.bukti_url) ? h("a", { href: urlAman(r.bukti_url), target: "_blank", rel: "noopener noreferrer" }, svg(IKON.buka, 12), " Bukti") : h("span", { class: "muted", text: "Bukti belum ada" }),
        bolehIsi(r) ? h("button", { class: "linkbtn", type: "button", text: "Isi capaian", on: { click: () => formIsian(r, () => beranda(THN)) } }) : null));
  }

  function beranda(th) {
    th = pakaiTahun(th);
    renderNav("beranda");
    const sapaan = (me.nama || "").split(" ")[0] || "Bapak/Ibu";
    if (!th) {
      return tampil(h("section", { class: "hero", style: { "--hero-foto": "url('../assets/geodesi.jpg')" } },
        h("div", { class: "eyebrow", text: "SICAPAI · MyDTGD" }), h("h1", { text: `Selamat datang, ${sapaan}` }),
        h("p", { text: "Belum ada tahun TCK. Admin SICAPAI dapat membuka tahun baru dari menu Kelola." }),
        adm() ? h("div", { class: "actions" }, h("a", { class: "btn btn-gold", href: "#/kelola", text: "Buka tahun TCK" })) : null));
    }
    const rows = indPeriode(th);
    const n = F.tw;
    const aktif = rows.filter((r) => !r.tidak_mungkin);
    const rk = HX.ringkas(rows, n, D.bidang.map((b) => b.kode));
    const sm = rk._semua;
    const tugas = rows.filter(milik);
    const tugasBelum = tugas.filter((r) => [r.tw1, r.tw2, r.tw3, r.tw4].every((v) => v === null) || !r.bukti_url);
    const terakhir = rows.reduce((m, r) => (r.diisi_pada && (!m || r.diisi_pada > m) ? r.diisi_pada : m), null);

    const hero = h("section", { class: "hero", style: { "--hero-foto": "url('../assets/geodesi.jpg')" } },
      h("div", { class: "eyebrow", text: "SICAPAI · MyDTGD" }),
      h("h1", { text: `Selamat datang, ${sapaan}` }),
      h("p", { text: "Sistem Informasi Capaian Kinerja — pantau, analisis, dan evaluasi Target Capaian Kinerja (TCK) Departemen Teknik Geodesi FT UGM per triwulan." }),
      h("div", { class: "actions" }, pilihTahun("#/beranda", th),
        tugas.length || adm() ? h("a", { class: "btn btn-gold", href: "#/tck/" + th + (tugas.length && !adm() ? "?saya=1" : "") }, svg(IKON.pena, 16), tugas.length ? `Isi capaian (${tugas.length} indikator saya)` : "Pengisian TCK") : null,
        h("a", { class: "btn btn-outline", href: "#/tren" }, svg(IKON.tren, 16), "Tren antar tahun")),
      h("div", { class: "hero-meta" },
        terkunci(th) ? h("span", { class: "badge gold" }, svg(IKON.kunci, 12), ` TCK ${th} terkunci`) : null,
        h("span", { class: "badge", text: `${rows.length} indikator` }),
        terakhir ? h("span", { class: "badge", text: "Pembaruan terakhir " + waktuIndo(terakhir) }) : null));

    const twSeg = h("div", { class: "seg", role: "group", "aria-label": "Rentang triwulan" }, LABEL_TW.map((t, i) =>
      h("button", { type: "button", class: i === n ? "active" : null, "aria-pressed": String(i === n), text: t, on: { click: () => { F.tw = i; beranda(th); } } })));

    const kartuTugas = tugas.length ? h("div", { class: "card", style: { "border-top": "4px solid var(--gold-500)" } },
      h("div", { class: "split" }, h("h2", { style: { margin: 0 }, text: `Tugas saya sebagai PIC (${tugas.length})` }),
        h("a", { class: "btn btn-sm btn-primary", href: `#/tck/${th}?saya=1`, text: "Buka tabel pengisian" })),
      h("p", { class: "muted small", style: { margin: "6px 0 12px" }, text: tugasBelum.length
        ? `${tugasBelum.length} indikator belum ada capaian atau tautan bukti.` : "Semua indikator Anda sudah berisi capaian dan bukti. Terima kasih!" }),
      h("div", { class: "ind-list", style: { "max-height": "320px" } }, tugas.map((r) => itemInd(r, n)))) : null;

    const belum = aktif.filter((r) => !HX.sampai(r, n).tercapai).sort((a, b) => HX.sampai(a, n).persen - HX.sampai(b, n).persen);
    const sudah = aktif.filter((r) => HX.sampai(r, n).tercapai);
    const mustahil = rows.filter((r) => r.tidak_mungkin);
    const thLalu = String(Number(th) - 1);
    const lalu = Object.fromEntries(indPeriode(thLalu).map((r) => [r._kunci, r]));

    tampil(hero,
      kartuTugas,
      h("div", { class: "section-head" }, h("h2", { text: `Ringkasan TCK ${th}` }), twSeg),
      h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: String(sm.total) }), h("span", { text: "Indikator" })),
        h("div", { class: "stat ok" }, h("b", { text: String(sm.ok) }), h("span", { text: "Tercapai" }),
          h("small", { text: sm.ok + sm.no ? Math.round((sm.ok * 100) / (sm.ok + sm.no)) + "% dari indikator aktif" : "—" })),
        h("div", { class: "stat no" }, h("b", { text: String(sm.no) }), h("span", { text: "Belum tercapai" })),
        h("div", { class: "stat off" }, h("b", { text: String(sm.off) }), h("span", { text: "Tidak mungkin tercapai" })),
        h("div", { class: "stat" }, h("b", { text: String(rows.filter((r) => !picDari(r).length).length) }), h("span", { text: "Tanpa PIC" }))),
      h("div", { class: "chart-grid" },
        h("div", { class: "card" }, h("h2", null, "Capaian per bidang ", h("span", { class: "muted", text: "· " + LABEL_TW[n] })), barBidang(rk, LABEL_TW[n])),
        h("div", { class: "card" }, h("h2", null, "Realisasi umum ", h("span", { class: "muted", text: "· " + LABEL_TW[n] })), donut(sm.ok, sm.no, sm.off, LABEL_TW[n]))),
      h("div", { class: "grid grid-cols-2", style: { "margin-top": "16px" } },
        h("div", { class: "card", style: { "border-top": "4px solid var(--red-600)" } },
          h("h2", null, `Belum tercapai (${belum.length})`, h("span", { class: "muted", text: " · persentase terendah di atas" })),
          belum.length ? h("div", { class: "ind-list" }, belum.map((r) => itemInd(r, n))) : h("div", { class: "notice ok", text: "Semua indikator aktif sudah tercapai." })),
        h("div", { class: "card", style: { "border-top": "4px solid var(--green-600)" } },
          h("h2", { text: `Tercapai (${sudah.length})` }),
          sudah.length ? h("div", { class: "ind-list" }, D.bidang.map((b) => {
            const x = sudah.filter((r) => r.bidang === b.kode);
            return x.length ? [h("div", { class: "ind-group", style: { "--accent": b.warna }, text: b.singkat }), x.map((r) => itemInd(r, n))] : null;
          })) : h("div", { class: "notice info", text: "Belum ada indikator yang tercapai." }))),
      h("div", { class: "section-head", style: { "--accent": "var(--off)" } }, h("h2", { text: "Tidak mungkin tercapai tahun ini" }),
        h("span", { class: "muted small", text: `Dibandingkan dengan TCK ${thLalu} (dicocokkan per nama indikator)` })),
      mustahil.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["No", "Indikator", `Capaian ${th}`, `Target ${th}`, `Capaian ${thLalu}`, `Target ${thLalu}`].map((t) => h("th", { text: t })))),
        h("tbody", null, mustahil.map((r) => {
          const p = lalu[r._kunci];
          return h("tr", null, h("td", { class: "nowrap", text: r.no }), h("td", { text: r.nama }),
            h("td", { class: "num", text: HX.fmtNilai(HX.sampai(r, n).capaian, r.satuan) }), h("td", { class: "num", text: HX.fmtNilai(r.target, r.satuan) }),
            h("td", { class: "num", text: p ? HX.fmtNilai(p.capaian, p.satuan) : "—" }), h("td", { class: "num", text: p ? HX.fmtNilai(p.target, p.satuan) : "—" }));
        })))) : h("div", { class: "empty", text: "Belum ada indikator yang ditandai tidak mungkin tercapai tahun ini." }));
  }

  /* ================================================================ PENGISIAN TCK */
  function lolosFilter(r) {
    if (F.saya && !milik(r)) return false;
    if (F.bidang && r.bidang !== F.bidang) return false;
    if (F.status && HX.status(r, 0) !== F.status) return false;
    const kata = F.cari.toLowerCase().split(/\s+/).filter(Boolean);
    return kata.every((k) => r._cari.includes(k) || picDari(r).some((p) => p.nama.toLowerCase().includes(k)));
  }

  function tck(th, params) {
    th = pakaiTahun(th);
    renderNav("tck");
    if (!th) return beranda();
    if (params && params.get("saya") === "1") F.saya = true;
    const rows = indPeriode(th);
    const tugas = rows.filter(milik);
    const wadah = h("div");
    const cari = h("input", { id: "fCari", class: "input", type: "search", placeholder: "Cari nomor, indikator, PIC, sumber…", value: F.cari,
      on: { input: (e) => { F.cari = e.target.value; gambar(); } } });
    const swSaya = h("label", { class: "switch" }, h("input", { type: "checkbox", id: "fSaya", checked: F.saya, on: { change: (e) => { F.saya = e.target.checked; gambar(); } } }),
      `Hanya tugas saya (${tugas.length})`);
    function gambar() {
      const rows = indPeriode(th);   // dibaca ulang: data bisa dimuat ulang setelah konflik
      const tampilRows = rows.filter(lolosFilter);
      const tbody = h("tbody", null, tampilRows.length ? tampilRows.map((r) => {
        const st = HX.status(r, 0);
        const sel = (v) => h("td", { class: "n" + (v === null ? " kosong" : ""), title: v === null ? "Belum diisi" : HX.fmtNilai(v, r.satuan), text: v === null ? "—" : HX.fmtRingkas(v, r.satuan) });
        return h("tr", { class: [milik(r) ? "milik" : "", r.tidak_mungkin ? "mustahil" : "", !milik(r) && !adm() ? "redup" : ""].join(" ").trim() || null, dataset: { no: r.no } },
          h("td", { class: "nowrap", style: { "font-weight": "800" }, text: r.no }),
          h("td", null, h("div", { class: "nama", text: r.nama }),
            h("div", { class: "sub" }, bidangBadge(r.bidang), picChips(r),
              h("button", { class: "linkbtn", type: "button", text: "Definisi", on: { click: () => dialogDefinisi(r) } }),
              r.cara_hitung === "maks" ? h("span", { class: "badge dim", title: "Capaian = nilai terbesar TW1–TW4", text: "MAKS" }) : null,
              r.sumber ? h("span", { class: "muted", title: "Sumber data UGM", text: "Sumber: " + r.sumber }) : null,
              r.keterangan && adm() ? h("span", { class: "muted", title: "Keterangan admin", text: "• " + r.keterangan }) : null)),
          h("td", { class: "n", style: { "font-weight": "700" }, title: HX.fmtNilai(r.target, r.satuan), text: HX.fmtRingkas(r.target, r.satuan) }),
          sel(r.tw1), sel(r.tw2), sel(r.tw3), sel(r.tw4),
          h("td", { class: "n tot", title: HX.fmtNilai(r.capaian, r.satuan), text: HX.fmtRingkas(r.capaian, r.satuan) }),
          h("td", { class: "n" }, h("span", { class: "pct " + (r.tercapai ? "ok" : "no"), text: HX.fmtPersen(r.persen) })),
          h("td", { class: "c" }, statusPill(st, true)),
          h("td", { class: "c nowrap" }, urlAman(r.bukti_url) ? h("a", { href: urlAman(r.bukti_url), target: "_blank", rel: "noopener noreferrer", title: r.bukti_url, style: { "font-weight": "700" } }, svg(IKON.buka, 13), " Buka")
            : h("span", { class: "muted small", text: "—" })),
          h("td", { class: "c nowrap" }, h("div", { class: "actions", style: { "justify-content": "center", "flex-wrap": "nowrap" } },
            bolehIsi(r) ? h("button", { class: "btn btn-sm btn-primary", type: "button", title: "Isi capaian " + r.no, on: { click: () => formIsian(r, gambar) } }, svg(IKON.pena, 13), "Isi")
              : h("button", { class: "btn btn-sm btn-ghost", type: "button", title: "Lihat detail", on: { click: () => formIsian(r, gambar) } }, "Detail"),
            adm() ? h("button", { class: "btn btn-sm " + (r.tidak_mungkin ? "btn-outline" : "btn-danger"), type: "button",
              title: r.tidak_mungkin ? "Batalkan tanda tidak mungkin tercapai" : "Tandai tidak mungkin tercapai", "aria-label": (r.tidak_mungkin ? "Batalkan tanda tidak mungkin " : "Tandai tidak mungkin ") + r.no,
              on: { click: () => toggleMustahil(r, () => tck(th)) } }, svg(r.tidak_mungkin ? IKON.buka_kunci : IKON.larang, 13)) : null)));
      }) : h("tr", null, h("td", { colspan: "13", class: "muted", style: { "text-align": "center", padding: "26px" },
        text: F.saya && !tugas.length ? `Anda belum ditugaskan sebagai PIC indikator TCK ${th}.` : "Tidak ada indikator yang cocok dengan filter." })));
      wadah.replaceChildren(
        h("div", { class: "table-wrap" }, h("table", { class: "data tck" },
          h("thead", null,
            h("tr", null, h("th", { rowspan: 2, text: "No" }), h("th", { rowspan: 2, text: "Indikator kinerja program" }), h("th", { rowspan: 2, class: "c", text: "Target" }),
              h("th", { colspan: 4, class: "c", text: "Capaian triwulan" }), h("th", { rowspan: 2, class: "c", text: "Capaian TCK" }), h("th", { rowspan: 2, class: "c", text: "%" }),
              h("th", { rowspan: 2, class: "c", text: "Status" }), h("th", { rowspan: 2, class: "c", text: "Bukti" }), h("th", { rowspan: 2, class: "c", text: "Aksi" })),
            h("tr", null, ["TW1", "TW2", "TW3", "TW4"].map((t) => h("th", { class: "c", text: t })))),
          tbody)),
        h("p", { class: "muted small", style: { "margin-top": "8px" }, text: `${tampilRows.length} dari ${rows.length} indikator. Baris bergaris emas = indikator Anda.` }));
    }
    tampil(
      pageHead(namaPeriode(th), `Pengisian TCK ${th}`, "Isi capaian per triwulan dan tautan bukti untuk indikator yang ditugaskan kepada Anda. Capaian TCK, persentase, dan status dihitung otomatis.",
        pilihTahun("#/tck", th),
        h("button", { class: "btn btn-outline", type: "button", on: { click: () => csvTahun(th) } }, svg(IKON.unduh, 16), "CSV")),
      terkunci(th) ? h("div", { class: "notice warn" }, svg(IKON.kunci, 18), h("span", { text: `TCK ${th} sudah dikunci admin: PIC tidak dapat mengubah capaian.${adm() ? " Sebagai admin Anda tetap dapat mengoreksi." : ""}` })) : null,
      !tugas.length && !adm() ? h("div", { class: "notice info", text: `Anda belum ditugaskan sebagai PIC indikator TCK ${th}. Tabel ditampilkan hanya-baca.` }) : null,
      h("div", { class: "toolbar" },
        h("div", { class: "field grow" }, h("label", { for: "fCari", text: "Cari" }), cari),
        fieldSel("fBidang", [["", "Semua bidang"], ...D.bidang.map((b) => [b.kode, b.singkat])], F.bidang, "Bidang", (v) => { F.bidang = v; gambar(); }),
        fieldSel("fStatus", [["", "Semua status"], ["ok", "Tercapai"], ["no", "Belum tercapai"], ["off", "Tidak mungkin tercapai"]], F.status, "Status", (v) => { F.status = v; gambar(); }),
        h("div", { class: "field" }, h("label", { text: " " }), swSaya)),
      wadah);
    gambar();
  }

  function csvTahun(th) {
    const head = ["No", "Bidang", "Program Renstra", "Indikator Kinerja Program", "PIC", "Keterangan", "Target", "Capaian Triwulan 1", "Capaian Triwulan 2",
      "Capaian Triwulan 3", "Capaian Triwulan 4", "Capaian TCK", "Persentase Capaian TCK", "Keterangan Capaian", "Bukti", "Tidak Mungkin Tercapai", "Sumber UGM",
      "Cara Hitung", "Satuan", "Terakhir Diisi"];
    const baris = [head.map(csvEsc).join(",")].concat(indPeriode(th).map((r) => [r.no, namaBidang(r.bidang), r.program, r.nama, picDari(r).map((p) => p.nama).join(", "), r.keterangan,
      angkaCsv(r.target), angkaCsv(r.tw1), angkaCsv(r.tw2), angkaCsv(r.tw3), angkaCsv(r.tw4), angkaCsv(r.capaian),
      (r.persen * 100).toFixed(2).replace(".", ",") + "%", r.tercapai ? "Tercapai" : "Tidak Tercapai", r.bukti_url, r.tidak_mungkin ? "Tidak Mungkin Tercapai" : "", r.sumber,
      r.cara_hitung === "maks" ? "MAX" : "SUM", r.satuan, r.diisi_pada ? waktuIndo(r.diisi_pada) : ""].map(csvEsc).join(",")));
    unduhCsv(`tck-dtgd-${th}-${hariIni()}.csv`, baris);
  }

  /* ================================================================ ASSIGN PIC & SET TARGET */
  let kotor = false, CALON = null;
  function setKotor(v) { kotor = !!v; }

  async function assign(pid, params) {
    if (pid && pid !== "master") pakaiTahun(pid);
    pid = pid || THN;
    renderNav("pic");
    if (!pid || !D.pmap[pid]) return beranda();
    if (pid === "master" && !adm()) return assign(THN);
    const ubah = adm() && params && params.get("ubah") === "1";
    const rows = indPeriode(pid);
    if (ubah && !CALON) {
      memuat("Memuat daftar calon PIC…");
      try { CALON = await q(C().rpc("calon_pic")); } catch (e) { return halamanError("Tidak dapat memuat calon PIC", pesanError(e)); }
    }
    const ED = new Map();   // id → {target, keterangan, sumber, pic: [orang]}
    const awal = (r) => ({ target: r.target, keterangan: r.keterangan || "", sumber: r.sumber || "", pic: picDari(r).map((p) => p.orang_id).sort().join(",") });
    const infoBar = h("span", { class: "muted", text: "Belum ada perubahan." });
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button", disabled: true }, svg(IKON.simpan, 16), "Simpan penugasan & target");
    function hitungUbah() {
      let n = 0;
      ED.forEach((e, id) => {
        const r = D.byId[id], a = awal(r);
        const beda = Number(e.target) !== a.target || e.keterangan.trim() !== a.keterangan || e.sumber.trim() !== a.sumber || e.pic.map((p) => p.id).sort().join(",") !== a.pic;
        e._beda = beda; if (beda) n++;
        const tr = app().querySelector(`tr[data-id="${id}"]`); if (tr) tr.classList.toggle("berubah", beda);
      });
      infoBar.textContent = n ? `${n} indikator berubah — belum disimpan.` : "Belum ada perubahan.";
      btnSimpan.disabled = !n;
      setKotor(n > 0);
      return n;
    }
    function pemilih(r, e) {
      const chips = h("div", { class: "pic-chips" });
      const inp = h("input", { class: "input", type: "text", placeholder: "Ketik nama/email PIC…", autocomplete: "off", "aria-label": "Tambah PIC indikator " + r.no });
      const sug = h("div", { class: "pic-sug", hidden: true, role: "listbox" });
      let pilihan = [], idx = 0;
      function gambarChips() {
        chips.replaceChildren(...(e.pic.length ? e.pic.map((p) => h("span", { class: "pic-chip", title: p.email }, p.nama,
          h("button", { type: "button", "aria-label": "Hapus " + p.nama, text: "×", on: { click: () => { e.pic = e.pic.filter((x) => x.id !== p.id); gambarChips(); hitungUbah(); } } })))
          : [h("span", { class: "muted small", text: "Belum ada PIC" })]));
      }
      function tambah(o) { if (!e.pic.some((x) => x.id === o.id)) e.pic.push({ id: o.id, nama: o.nama, email: o.email }); inp.value = ""; sug.hidden = true; gambarChips(); hitungUbah(); }
      function cari() {
        const t = inp.value.trim().toLowerCase();
        if (!t) { sug.hidden = true; return; }
        pilihan = CALON.filter((o) => (o.nama.toLowerCase().includes(t) || o.email.includes(t)) && !e.pic.some((x) => x.id === o.id)).slice(0, 8);
        idx = 0;
        sug.replaceChildren(...(pilihan.length ? pilihan.map((o, i) => h("button", { type: "button", class: i === idx ? "on" : null, role: "option",
          on: { mousedown: (ev) => { ev.preventDefault(); tambah(o); } } }, h("b", { text: o.nama }), h("small", { text: `${o.email} · ${o.jenis}` })))
          : [h("div", { class: "muted small", style: { padding: "8px 12px" }, text: "Tidak ditemukan di daftar tendik/THL/dosen aktif." })]));
        sug.hidden = false;
      }
      inp.addEventListener("input", cari);
      inp.addEventListener("blur", () => setTimeout(() => { sug.hidden = true; }, 120));
      inp.addEventListener("keydown", (ev) => {
        if (sug.hidden || !pilihan.length) return;
        if (ev.key === "ArrowDown" || ev.key === "ArrowUp") {
          ev.preventDefault(); idx = (idx + (ev.key === "ArrowDown" ? 1 : pilihan.length - 1)) % pilihan.length;
          [...sug.children].forEach((c, i) => c.classList.toggle("on", i === idx));
        } else if (ev.key === "Enter") { ev.preventDefault(); tambah(pilihan[idx]); } else if (ev.key === "Escape") sug.hidden = true;
      });
      gambarChips();
      return h("div", { class: "pic-picker" }, chips, inp, sug);
    }
    const tbody = h("tbody", null, rows.length ? rows.map((r) => {
      if (!ubah) {
        return h("tr", { dataset: { id: r.id } }, h("td", { class: "nowrap", style: { "font-weight": "800" }, text: r.no }),
          h("td", null, h("div", { style: { "font-weight": "600", color: "var(--ink-900)" }, text: r.nama }), h("div", { class: "actions", style: { "margin-top": "6px" } }, bidangBadge(r.bidang))),
          h("td", null, picChips(r)), h("td", { class: "small", text: r.keterangan || "—" }), h("td", { class: "small", text: r.sumber || "—" }),
          h("td", { class: "num", text: HX.fmtNilai(r.target, r.satuan) }));
      }
      const e = { target: r.target, keterangan: r.keterangan || "", sumber: r.sumber || "", pic: picDari(r).map((p) => ({ id: p.orang_id, nama: p.nama, email: p.email })) };
      ED.set(r.id, e);
      const tgt = h("input", { class: "input target-input", type: "text", inputmode: "decimal", value: HX.fmtAngka(r.target, 8), "aria-label": "Target " + r.no,
        on: { input: (ev) => { const v = HX.bacaIsian(ev.target.value); ev.target.classList.toggle("invalid", v === null || Number.isNaN(v) || v < 0); e.target = v === null || Number.isNaN(v) ? NaN : v; hitungUbah(); } } });
      return h("tr", { dataset: { id: r.id } }, h("td", { class: "nowrap", style: { "font-weight": "800" }, text: r.no }),
        h("td", { style: { "min-width": "260px" } }, h("div", { style: { "font-weight": "600", color: "var(--ink-900)" }, text: r.nama }), h("div", { class: "actions", style: { "margin-top": "6px" } }, bidangBadge(r.bidang),
          r.satuan !== "jumlah" ? h("span", { class: "badge dim", text: r.satuan })  : null)),
        h("td", null, pemilih(r, e)),
        h("td", null, h("textarea", { class: "input", rows: 2, maxlength: 1000, "aria-label": "Keterangan " + r.no, value: e.keterangan, on: { input: (ev) => { e.keterangan = ev.target.value; hitungUbah(); } } })),
        h("td", null, h("input", { class: "input", type: "text", maxlength: 300, "aria-label": "Sumber UGM " + r.no, value: e.sumber, on: { input: (ev) => { e.sumber = ev.target.value; hitungUbah(); } } })),
        h("td", null, tgt));
    }) : h("tr", null, h("td", { colspan: "6", class: "muted", style: { "text-align": "center", padding: "26px" }, text: "Belum ada indikator di periode ini." })));

    btnSimpan.onclick = async () => {
      const p = [];
      for (const [id, e] of ED) {
        if (!e._beda) continue;
        if (Number.isNaN(e.target) || e.target < 0) return toast(`Target indikator ${D.byId[id].no} harus angka ≥ 0.`, "bad");
        p.push({ id, target: e.target, keterangan: e.keterangan.trim(), sumber: e.sumber.trim(), pic: e.pic.map((x) => x.id) });
      }
      const tanpaPic = p.filter((x) => !x.pic.length).map((x) => D.byId[x.id].no);
      if (tanpaPic.length && !(await dialog({ title: "Ada indikator tanpa PIC", body: `Indikator ${tanpaPic.join(", ")} tidak memiliki PIC sehingga tidak ada yang bisa mengisi capaiannya (kecuali admin).`, ok: "Tetap simpan" }))) return;
      btnSimpan.disabled = true;
      try {
        const n = await q(C().rpc("simpan_penugasan", { p_periode: pid, p }));
        setKotor(false);
        await muatData();
        toast(`${n} indikator diperbarui.`, "ok");
        location.hash = "#/pic/" + pid;
      } catch (e) { btnSimpan.disabled = false; toast(pesanError(e), "bad"); }
    };

    tampil(
      pageHead(namaPeriode(pid), `Assign PIC & Set Target${pid === "master" ? " — Templat Master" : " " + pid}`,
        pid === "master" ? "Templat dipakai saat membuka tahun TCK baru (menu Kelola). Perubahan di sini tidak mengubah tahun yang sudah ada."
          : "Daftar penanggung jawab (PIC) dan target setiap indikator. Satu indikator boleh memiliki lebih dari satu PIC.",
        pilihTahun("#/pic", pid, adm()),
        adm() && !ubah ? h("a", { class: "btn btn-primary", href: `#/pic/${pid}?ubah=1` }, svg(IKON.pena, 16), "Mode ubah") : null,
        ubah ? h("a", { class: "btn btn-outline", href: `#/pic/${pid}`, text: "Selesai / batal" }) : null),
      !adm() ? h("div", { class: "notice info", text: "Penugasan PIC dan target ditetapkan oleh admin SICAPAI. Hubungi admin bila ada yang perlu diubah." }) : null,
      h("div", { class: "table-wrap" }, h("table", { class: "data assign" },
        h("thead", null, h("tr", null, ["No", "Indikator kinerja program", "PIC", "Keterangan", "Sumber UGM", "Target"].map((t) => h("th", { text: t })))), tbody)),
      ubah ? h("div", { class: "savebar" }, infoBar, h("div", { class: "actions" }, h("a", { class: "btn btn-outline", href: `#/pic/${pid}`, text: "Batal" }), btnSimpan)) : null);
  }

  /* ================================================================ TREN ANTAR TAHUN */
  /** Sel persentase tabel tren + tooltip rincian (capaian, target, status); baris tabelnya ikut disorot. */
  function heatSel(x, y) {
    const st = x.tidak_mungkin ? "off" : x.tercapai ? "ok" : "no";
    const el = h("span", { class: "heat " + (st === "off" ? "na" : st), tabindex: "0", text: HX.fmtPersen(x.persen) });
    pasangTip(el, () => isiTip(`${x.no} · TCK ${y}`, [
      { l: "Capaian", v: HX.fmtNilai(x.capaian, x.satuan), c: st === "ok" ? W_OK : st === "off" ? W_OFF : W_NO },
      { l: "Target", v: HX.fmtNilai(x.target, x.satuan) },
      { l: "Persentase", v: HX.fmtPersen(x.persen), tebal: true }],
    (st === "ok" ? "Tercapai" : st === "off" ? "Ditandai tidak mungkin tercapai" : "Belum tercapai") + (x.cara_hitung === "maks" ? " · nilai terbesar TW1–TW4" : " · jumlah TW1–TW4")),
    () => { const tr = el.closest("tr"); if (tr) tr.classList.add("on"); el.classList.add("on"); },
    () => { const tr = el.closest("tr"); if (tr) tr.classList.remove("on"); el.classList.remove("on"); });
    return el;
  }
  function tren() {
    renderNav("tren");
    const thn = tahunList();
    if (!thn.length) return beranda();
    if (!F.tren) F.tren = { dari: thn[Math.max(0, thn.length - 5)], sampai: thn[thn.length - 1] };
    const wadah = h("div");
    function gambar() {
      let { dari, sampai } = F.tren;
      if (dari > sampai) [dari, sampai] = [sampai, dari];
      const ys = thn.filter((y) => y >= dari && y <= sampai);
      const rk = ys.map((y) => HX.ringkas(indPeriode(y), 0, D.bidang.map((b) => b.kode)));
      const pctB = (x) => (x && x.ok + x.no ? Math.round((x.ok * 100) / (x.ok + x.no)) : null);
      // tabel per indikator: urutan dari tahun terakhir, dicocokkan per nama
      const terakhir = indPeriode(ys[ys.length - 1]);
      const peta = ys.map((y) => Object.fromEntries(indPeriode(y).map((r) => [r._kunci, r])));
      const baris = terakhir.map((r) => ({ r, sel: peta.map((m) => m[r._kunci] || null) }));
      wadah.replaceChildren(
        h("div", { class: "grid grid-cols-2" },
          h("div", { class: "card" }, h("h2", { text: "Jumlah indikator tercapai per tahun" }),
            kolom(ys, [{ nama: "Tercapai", warna: W_OK, data: rk.map((x) => x._semua.ok) },
              { nama: "Belum tercapai", warna: W_NO, data: rk.map((x) => x._semua.no) },
              { nama: "Tidak mungkin", warna: W_OFF, data: rk.map((x) => x._semua.off) }], {
              tumpuk: true, label: "Jumlah indikator tercapai per tahun",
              tip: (i) => { const x = rk[i]._semua; return { judul: `TCK ${ys[i]}`, baris: [
                { l: "Tercapai", v: String(x.ok), c: W_OK }, { l: "Belum tercapai", v: String(x.no), c: W_NO },
                ...(x.off ? [{ l: "Tidak mungkin", v: String(x.off), c: W_OFF }] : []), { l: "Total indikator", v: String(x.total), tebal: true }],
                kaki: x.ok + x.no ? `${porsi(x.ok, x.ok + x.no)} indikator aktif tercapai` + (terkunci(ys[i]) ? " · terkunci" : "") : "Belum ada indikator aktif" }; },
              tipSeri: (j) => { const k = ["ok", "no", "off"][j]; return { judul: ["Tercapai", "Belum tercapai", "Tidak mungkin tercapai"][j],
                baris: ys.map((y, i) => ({ l: `TCK ${y}`, v: `${rk[i]._semua[k]} dari ${rk[i]._semua.total}`, c: [W_OK, W_NO, W_OFF][j] })) }; } })),
          h("div", { class: "card" }, h("h2", { text: "Persentase indikator tercapai per bidang" }),
            kolom(ys, D.bidang.map((b) => ({ nama: b.singkat, warna: b.warna, data: rk.map((x) => pctB(x[b.kode])) })), {
              maks: 100, satuan: "%", label: "Persentase indikator tercapai per bidang",
              tip: (i) => ({ judul: `TCK ${ys[i]} · % tercapai per bidang`, baris: D.bidang.map((b) => { const x = rk[i][b.kode] || { ok: 0, no: 0 };
                return { l: b.singkat, v: x.ok + x.no ? `${porsi(x.ok, x.ok + x.no)} (${x.ok}/${x.ok + x.no})` : "—", c: b.warna }; }),
                kaki: "Dari indikator aktif (tanpa yang tidak mungkin tercapai)" }),
              tipSeri: (j) => { const b = D.bidang[j]; return { judul: b.nama, baris: ys.map((y, i) => { const x = rk[i][b.kode] || { ok: 0, no: 0 };
                return { l: `TCK ${y}`, v: x.ok + x.no ? `${porsi(x.ok, x.ok + x.no)} (${x.ok}/${x.ok + x.no})` : "—", c: b.warna }; }) }; } }))),
        h("div", { class: "section-head" }, h("h2", { text: "Capaian per indikator" }),
          h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => unduhCsv(`tren-tck-${dari}-${sampai}.csv`,
            [["No " + ys[ys.length - 1], "Indikator", ...ys.map((y) => "Capaian % " + y)].map(csvEsc).join(",")].concat(baris.map(({ r, sel }) =>
              [r.no, r.nama, ...sel.map((x) => (x ? (x.persen * 100).toFixed(2).replace(".", ",") : ""))].map(csvEsc).join(",")))) } }, svg(IKON.unduh, 14), "CSV")),
        h("p", { class: "muted small", style: { margin: "-6px 0 10px" }, text: `Indikator TCK ${ys[ys.length - 1]}; tahun lain dicocokkan per nama indikator (penomoran bisa berbeda antar tahun). — = indikator tidak ada / berganti nama.` }),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", { text: "No" }), h("th", { text: "Indikator" }), ys.map((y) => h("th", { style: { "text-align": "center" }, text: y })))),
          h("tbody", null, baris.map(({ r, sel }) => h("tr", null, h("td", { class: "nowrap", style: { "font-weight": "800" }, text: r.no }),
            h("td", null, h("div", { text: r.nama }), h("div", { style: { "margin-top": "4px" } }, bidangBadge(r.bidang))),
            sel.map((x, i) => h("td", { style: { "text-align": "center" } }, x ? heatSel(x, ys[i]) : h("span", { class: "heat na", text: "—" })))))))));
    }
    tampil(pageHead("Analisis", "Tren TCK antar tahun", "Bandingkan jumlah indikator tercapai, persentase per bidang, dan capaian setiap indikator dari tahun ke tahun."),
      h("div", { class: "toolbar" },
        fieldSel("tDari", thn.map((y) => [y, y]), F.tren.dari, "Dari tahun", (v) => { F.tren.dari = v; gambar(); }),
        fieldSel("tSampai", thn.map((y) => [y, y]), F.tren.sampai, "Sampai tahun", (v) => { F.tren.sampai = v; gambar(); })),
      wadah);
    gambar();
  }

  /* ================================================================ KELOLA (admin) */
  function kelola(pid) {
    if (!adm()) { location.replace("#/"); return; }
    renderNav("kelola");
    const ids = ["master", ...tahunList().slice().reverse()];
    pid = pid && D.pmap[pid] ? pid : THN || "master";
    const kartu = ids.map((id) => {
      const p = D.pmap[id], rows = indPeriode(id);
      const tanpaPic = rows.filter((r) => !picDari(r).length).length;
      return h("div", { class: "card periode-card" + (id === pid ? " aktif" : ""), style: { "--accent": id === "master" ? "var(--gold-500)" : p.terkunci ? "var(--ink-500)" : "var(--blue-500)" } },
        h("h3", null, id === "master" ? "Master" : id, id === "master" ? h("span", { class: "badge gold", text: "Templat" }) : p.terkunci ? h("span", { class: "badge dim" }, svg(IKON.kunci, 12), " Terkunci") : h("span", { class: "badge ok", text: "Terbuka" })),
        h("div", { class: "muted small", text: `${rows.length} indikator${id !== "master" ? ` · ${rows.filter((r) => r.tercapai && !r.tidak_mungkin).length} tercapai` : ""}${tanpaPic ? ` · ${tanpaPic} tanpa PIC` : ""}` }),
        p.disalin_dari ? h("div", { class: "muted small", text: "Disalin dari " + (p.disalin_dari === "master" ? "Master" : p.disalin_dari) }) : null,
        h("div", { class: "actions" },
          h("a", { class: "btn btn-sm " + (id === pid ? "btn-primary" : "btn-outline"), href: "#/kelola/" + id, text: "Indikator" }),
          id !== "master" ? h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => kunci(id, !p.terkunci) } }, svg(p.terkunci ? IKON.buka_kunci : IKON.kunci, 13), p.terkunci ? "Buka kunci" : "Kunci") : null,
          id !== "master" && me.superadmin ? h("button", { class: "btn btn-sm btn-danger", type: "button", "aria-label": "Hapus TCK " + id, on: { click: () => hapusPeriode(id) } }, svg(IKON.hapus, 13)) : null));
    });
    const rows = indPeriode(pid);
    tampil(
      pageHead("Admin SICAPAI", "Kelola tahun & indikator", "Buka tahun TCK baru dari Master atau tahun sebelumnya, kunci tahun yang sudah selesai, serta tambah/ubah indikator dan definisinya.",
        h("button", { class: "btn btn-primary", type: "button", on: { click: formPeriode } }, svg(IKON.tambah, 16), "Buka tahun TCK baru")),
      h("div", { class: "periode-grid" }, kartu),
      h("div", { class: "section-head" }, h("h2", { text: `Indikator ${namaPeriode(pid)} (${rows.length})` }),
        h("div", { class: "actions" },
          h("a", { class: "btn btn-sm btn-outline", href: "#/pic/" + pid, text: "Assign PIC & target" }),
          h("button", { class: "btn btn-sm btn-primary", type: "button", on: { click: () => formIndikator(null, pid) } }, svg(IKON.tambah, 14), "Tambah indikator"))),
      pid === "master" ? h("div", { class: "notice info", text: "Mengubah Master hanya memengaruhi tahun yang DIBUKA setelahnya. Untuk tahun yang sudah berjalan, ubah indikator di tahun tersebut." }) : null,
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Urut", "No", "Indikator", "Bidang", "Satuan", "Cara hitung", "Definisi", ""].map((t) => h("th", { text: t })))),
        h("tbody", null, rows.length ? rows.map((r) => h("tr", null,
          h("td", { class: "num", text: String(r.urutan) }), h("td", { class: "nowrap", style: { "font-weight": "800" }, text: r.no }),
          h("td", null, h("div", { style: { "font-weight": "600", color: "var(--ink-900)" }, text: r.nama }), r.program ? h("div", { class: "muted small", text: r.program }) : null),
          h("td", null, bidangBadge(r.bidang)), h("td", { text: r.satuan }), h("td", { text: r.cara_hitung === "maks" ? "Maks (MAX)" : "Jumlah (SUM)" }),
          h("td", null, r.definisi ? h("span", { class: "badge ok", text: "Ada" }) : h("span", { class: "badge warn", text: "Belum" })),
          h("td", { class: "nowrap" }, h("div", { class: "actions", style: { "flex-wrap": "nowrap" } },
            h("button", { class: "btn btn-sm btn-outline", type: "button", on: { click: () => formIndikator(r, pid) } }, svg(IKON.pena, 13), "Ubah"),
            h("button", { class: "btn btn-sm btn-danger", type: "button", "aria-label": "Hapus indikator " + r.no, on: { click: () => hapusIndikator(r) } }, svg(IKON.hapus, 13))))))
          : h("tr", null, h("td", { colspan: "8", class: "muted", style: { "text-align": "center", padding: "26px" }, text: "Belum ada indikator." }))))));
  }

  async function kunci(id, jadi) {
    const ok = await dialog({ title: jadi ? `Kunci TCK ${id}?` : `Buka kunci TCK ${id}?`, ok: jadi ? "Kunci" : "Buka kunci",
      body: jadi ? "PIC tidak lagi dapat mengubah capaian dan bukti tahun ini. Admin tetap dapat mengoreksi." : "PIC dapat kembali mengubah capaian dan bukti tahun ini." });
    if (!ok) return;
    try { await q(C().rpc("kunci_periode", { p_periode: id, p_kunci: jadi })); await muatData(); toast(`TCK ${id} ${jadi ? "dikunci" : "dibuka"}.`, "ok"); kelola(id); }
    catch (e) { toast(pesanError(e), "bad"); }
  }
  async function hapusPeriode(id) {
    const ok = await dialog({ title: `Hapus TCK ${id}?`, danger: true, ok: "Hapus permanen", ketik: id,
      body: `Seluruh ${indPeriode(id).length} indikator, target, PIC, capaian, dan tautan bukti TCK ${id} akan dihapus. Riwayat tetap tercatat di log audit.` });
    if (!ok) return;
    try { await q(C().rpc("hapus_periode", { p_periode: id })); if (THN === id) THN = null; await muatData(); toast(`TCK ${id} dihapus.`, "ok"); kelola(); }
    catch (e) { toast(pesanError(e), "bad"); }
  }

  function formPeriode() {
    const thn = tahunList();
    const usul = String(Math.max(new Date().getFullYear(), ...thn.map(Number)) + (thn.includes(String(new Date().getFullYear())) ? 1 : 0));
    const inTahun = h("input", { class: "input", id: "pTahun", type: "number", min: 2020, max: 2099, value: usul });
    const selSumber = h("select", { class: "input", id: "pSumber" }, [["master", `Templat Master (${indPeriode("master").length} indikator)`],
      ...thn.slice().reverse().map((y) => [y, `TCK ${y} (${indPeriode(y).length} indikator)`])].map(([v, t]) => h("option", { value: v, text: t })));
    const cek = (id, label, nilai, hint) => h("label", null, h("input", { type: "checkbox", id, checked: nilai }), h("span", null, h("b", { text: label }), hint ? h("span", { class: "muted small", text: " — " + hint }) : null));
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.tambah, 16), "Buka tahun");
    const { tutup } = bukaBesar("Buka tahun TCK baru", "Admin SICAPAI",
      h("div", { class: "grid", style: { gap: "14px" } },
        h("div", { class: "form-grid" }, h("div", { class: "field" }, h("label", { for: "pTahun", text: "Tahun" }), inTahun),
          h("div", { class: "field" }, h("label", { for: "pSumber", text: "Salin indikator dari" }), selSumber)),
        h("div", { class: "cek-row" },
          cek("oPic", "Salin PIC", true, "penugasan PIC ikut disalin (orang nonaktif dilewati)"),
          cek("oTarget", "Salin target", false, "biasanya target ditetapkan ulang setiap tahun"),
          cek("oKet", "Salin keterangan", true, null),
          cek("oBukti", "Salin tautan bukti", false, "bila folder bukti dipakai lintas tahun")),
        h("div", { class: "notice info", text: "Capaian TW1–TW4 tahun baru selalu kosong. Nomor, bidang, program, nama, definisi, sumber, satuan, dan cara hitung ikut disalin; semuanya bisa diubah setelahnya." })),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn]);
    btn.onclick = async () => {
      const y = Number(inTahun.value);
      if (!Number.isInteger(y) || y < 2020 || y > 2099) return toast("Tahun harus antara 2020 dan 2099.", "bad");
      btn.disabled = true;
      try {
        const n = await q(C().rpc("buat_periode", { p_tahun: y, p_sumber: selSumber.value,
          p_opsi: { pic: $("#oPic").checked, target: $("#oTarget").checked, keterangan: $("#oKet").checked, bukti: $("#oBukti").checked } }));
        await muatData(); pakaiTahun(String(y));
        tutup(true); toast(`TCK ${y} dibuka dengan ${n} indikator. Lanjutkan dengan Assign PIC & Set Target.`, "ok");
        location.hash = `#/pic/${y}?ubah=1`;
      } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }

  function formIndikator(r, pid) {
    const v = r || { no: "", urutan: "", bidang: D.bidang[0].kode, program: "", nama: "", definisi: "", satuan: "jumlah", cara_hitung: "jumlah", sumber: "", keterangan: "", target: 0 };
    const f = {
      no: h("input", { class: "input", id: "iNo", maxlength: 8, value: v.no, placeholder: "mis. 8b1" }),
      urutan: h("input", { class: "input", id: "iUrut", type: "number", min: 0, value: r ? String(v.urutan) : "", placeholder: "otomatis (paling akhir)" }),
      bidang: h("select", { class: "input", id: "iBidang" }, D.bidang.map((b) => h("option", { value: b.kode, selected: b.kode === v.bidang, text: b.nama }))),
      satuan: h("select", { class: "input", id: "iSatuan" }, [["jumlah", "Jumlah"], ["rupiah", "Rupiah"], ["persen", "Persen"]].map(([a, t]) => h("option", { value: a, selected: a === v.satuan, text: t }))),
      cara: h("select", { class: "input", id: "iCara" }, [["jumlah", "Jumlah TW1+…+TW4 (SUM)"], ["maks", "Nilai terbesar (MAX) — data posisi/kumulatif"]].map(([a, t]) => h("option", { value: a, selected: a === v.cara_hitung, text: t }))),
      nama: h("textarea", { class: "input", id: "iNama", rows: 3, maxlength: 1500, value: v.nama }),
      program: h("textarea", { class: "input", id: "iProgram", rows: 2, maxlength: 1000, value: v.program || "" }),
      definisi: h("textarea", { class: "input", id: "iDef", rows: 7, maxlength: 8000, value: v.definisi || "" }),
      sumber: h("input", { class: "input", id: "iSumber", maxlength: 300, value: v.sumber || "" }),
    };
    const awal = JSON.stringify(Object.values(f).map((x) => x.value));
    const btn = h("button", { class: "btn btn-primary", type: "button" }, svg(IKON.simpan, 16), r ? "Simpan perubahan" : "Tambah indikator");
    const fl = (el, label, hint, cls) => h("div", { class: "field " + (cls || "") }, h("label", { for: el.id, text: label }), el, hint ? h("span", { class: "hint", text: hint }) : null);
    const ubahCara = r && r.periode !== "master" && [r.tw1, r.tw2, r.tw3, r.tw4].some((x) => x !== null);
    const { tutup } = bukaBesar(r ? `Ubah indikator ${r.no}` : "Tambah indikator", namaPeriode(pid),
      h("div", { class: "form-grid" },
        fl(f.no, "Nomor", "Angka + huruf, mis. 1a, 20, 8b1"), fl(f.urutan, "Urutan tampil", null), fl(f.bidang, "Bidang", null, "span-all"),
        fl(f.nama, "Indikator kinerja program", null, "span-all"), fl(f.program, "Program Renstra", null, "span-all"),
        fl(f.satuan, "Satuan", "Tampilan angka (Rp / %)"), fl(f.cara, "Cara hitung capaian TCK", ubahCara ? "Mengubah cara hitung langsung mengubah capaian yang sudah terisi." : null),
        fl(f.sumber, "Sumber data UGM", null, "span-all"), fl(f.definisi, "Definisi operasional", "Ditampilkan pada tombol Definisi di tabel pengisian.", "span-all"),
        !r ? h("div", { class: "notice info span-all", text: "Target dan PIC diatur di halaman Assign PIC & Set Target." }) : null),
      [h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutup() } }), btn],
      async () => JSON.stringify(Object.values(f).map((x) => x.value)) === awal || dialog({ title: "Perubahan belum disimpan", body: "Isian formulir akan hilang.", ok: "Tutup tanpa menyimpan", danger: true }));
    btn.onclick = async () => {
      const p = { no: f.no.value.trim().toLowerCase(), bidang: f.bidang.value, nama: f.nama.value.trim(), program: f.program.value.trim(), definisi: f.definisi.value.trim(),
        satuan: f.satuan.value, cara_hitung: f.cara.value, sumber: f.sumber.value.trim() };
      if (f.urutan.value.trim()) p.urutan = Number(f.urutan.value);
      if (!/^[0-9]{1,3}[a-z]{0,2}[0-9]{0,2}$/.test(p.no)) return toast("Nomor indikator harus seperti 1, 1a, atau 8b1.", "bad");
      if (p.nama.length < 3) return toast("Nama indikator wajib diisi.", "bad");
      btn.disabled = true;
      try {
        await q(C().rpc("simpan_indikator", { p_id: r ? r.id : null, p_periode: pid, p }));
        await muatData(); tutup(true);
        toast(r ? `Indikator ${p.no} diperbarui.` : `Indikator ${p.no} ditambahkan.`, "ok");
        kelola(pid);
      } catch (e) { btn.disabled = false; toast(pesanError(e), "bad"); }
    };
  }

  async function hapusIndikator(r) {
    const isi = [r.tw1, r.tw2, r.tw3, r.tw4].some((x) => x !== null);
    const ok = await dialog({ title: `Hapus indikator ${r.no}?`, body: r.nama, danger: true, ok: "Hapus indikator", ketik: isi ? r.no : null,
      catatan: isi ? `Indikator ini sudah berisi capaian (${HX.fmtNilai(r.capaian, r.satuan)}). Capaian, PIC, dan bukti ikut terhapus.` : "PIC dan target indikator ini ikut terhapus." });
    if (!ok) return;
    try { await q(C().rpc("hapus_indikator", { p_id: r.id })); await muatData(); toast(`Indikator ${r.no} dihapus.`, "ok"); kelola(r.periode); }
    catch (e) { toast(pesanError(e), "bad"); }
  }

  /* ================================================================ PRATINJAU */
  function terapkanMode() {
    const bisa = !!(me && me.admin);
    $("#btnLihatPengguna").hidden = !bisa || mode === "pengguna";
    $("#btnModeKembaliMenu").hidden = !mode;
    $("#modeBanner").hidden = !mode;
    document.body.classList.toggle("is-pratinjau", !!mode);
  }
  async function gantiMode(m) {
    if (!(await konfirmasiTinggal())) return;
    mode = m && me.admin ? m : null;
    try { mode ? sessionStorage.setItem("sicapai.tampilan", mode) : sessionStorage.removeItem("sicapai.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(mode ? "Pratinjau tampilan pengguna aktif." : "Kembali ke tampilan Anda.");
    if (mode && /^#\/kelola/.test(location.hash)) location.hash = "#/";
    else if (mode && /ubah=1/.test(location.hash)) location.hash = location.hash.replace(/\?ubah=1/, "");
    else route(true);
  }

  /* ================================================================ ROUTER */
  async function konfirmasiTinggal() {
    if (!kotor) return true;
    const ok = await dialog({ title: "Perubahan belum disimpan", body: "Perubahan PIC/target akan hilang bila Anda meninggalkan halaman ini.", ok: "Tinggalkan halaman", danger: true });
    if (ok) setKotor(false);
    return ok;
  }
  let hashSebelum = location.hash, abaikanSekali = false;
  async function route(paksa) {
    if (abaikanSekali) { abaikanSekali = false; return; }
    const raw = location.hash.replace(/^#\/?/, "");
    const [path, qs] = raw.split("?");
    const seg = path.split("/").filter(Boolean).map((x) => { try { return decodeURIComponent(x); } catch (_) { return x; } });
    if (kotor && paksa !== true) {
      if (!(await konfirmasiTinggal())) { abaikanSekali = true; location.hash = hashSebelum; return; }
    }
    setKotor(false);
    hashSebelum = location.hash;
    document.title = "SICAPAI — Target Capaian Kinerja · Teknik Geodesi UGM";
    if ($("#dialogBesar").open) $("#dialogBesar").close();
    window.scrollTo(0, 0);
    const params = new URLSearchParams(qs || "");
    try {
      if (!seg.length) return beranda();
      if (seg[0] === "beranda") return beranda(seg[1]);
      if (seg[0] === "tck") return tck(seg[1], params);
      if (seg[0] === "pic") return await assign(seg[1], params);
      if (seg[0] === "tren") return tren();
      if (seg[0] === "kelola") return kelola(seg[1]);
      location.replace("#/");
    } catch (e) {
      console.error(e);
      halamanError("Terjadi kesalahan", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: () => route(true) } }));
    }
  }

  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !window.MyDTGD.db || !window.HX) return halamanError("Modul tidak termuat", "Periksa koneksi internet lalu muat ulang halaman.");
    DB = MyDTGD.db;
    const session = await MyDTGD.wajibMasuk();
    try {
      me = await q(C().rpc("saya"));
    } catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Tidak memiliki akses", `Akun ${session.user.email} belum diberi akses ke SICAPAI. SICAPAI terbuka untuk dosen, tendik, dan PIC indikator TCK; hubungi admin departemen bila Anda memerlukan akses.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    renderUser(session.user);
    try { mode = me.admin && sessionStorage.getItem("sicapai.tampilan") === "pengguna" ? "pengguna" : null; } catch (_) { mode = null; }
    terapkanMode();
    $("#btnLihatPengguna").onclick = () => gantiMode("pengguna");
    $("#btnModeKembali").onclick = () => gantiMode(null);
    $("#btnModeKembaliMenu").onclick = () => gantiMode(null);
    memuat("Memuat data TCK…");
    try {
      await muatData();
    } catch (e) {
      return halamanError("Tidak dapat memuat data SICAPAI", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sicapai/")); });
    window.addEventListener("hashchange", () => route());
    window.addEventListener("beforeunload", (e) => { if (kotor) { e.preventDefault(); e.returnValue = ""; } });
    route(true);
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
