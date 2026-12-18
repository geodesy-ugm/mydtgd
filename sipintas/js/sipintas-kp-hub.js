/* ==========================================================================
   SIPINTAS — Hub Mahasiswa · tab Kerja Praktik (hub.html#/kp) · JEMBATAN untuk mahasiswa (pola-jembatan-mydtgd.md)
   --------------------------------------------------------------------------
   Mahasiswa tidak membuka SIPINTAS (khusus penilaian). Di halaman ini ketua kelompok membuat pengajuan KP,
   mengundang anggota (anggota menerima/menolak), mengisi rencana (instansi, lokasi, tanggal, calon pembimbing,
   tautan proposal), mengajukan ke Kaprodi/admin, menekan "Siap berangkat", mengisi logbook mingguan, dan mengirim
   tautan laporan akhir & poster. Semua lewat RPC sipintas.kp_* (tabel tidak dibaca langsung); berkas tetap di Drive
   mahasiswa — yang disimpan hanya tautannya.
   Status: DRAF — aplikasi core 'kpdaftar' belum punya akses dasar (hanya superadmin & mahasiswa uji coba).
   Sejak 8 Des 2026 (PRGG) halaman ini menjadi tab "Kerja Praktik" di Hub Mahasiswa (hub.html + hub-mahasiswa.js):
   kerangka halaman, menu pengguna, dan rute ada di hub-mahasiswa.js; modul ini mendaftar sebagai window.HubModul.kp
   dan merender isinya ke wadah tab. sipintas/kp.html kini hanya mengalihkan ke hub.html#/kp.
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
  let WADAH = null;                                   // wadah tab dari Hub Mahasiswa
  const app = () => WADAH || $("#app");
  function tampil(...nodes) {
    app().replaceChildren(...nodes.flat(Infinity).filter((n) => n !== null && n !== undefined && n !== false));
    document.body.classList.remove("is-loading");
  }
  function halamanError(judul, isi, aksi) {
    tampil(h("div", { class: "empty" }, h("h2", { text: judul }), h("p", { class: "muted", style: { margin: "8px 0 16px" }, text: isi }), aksi || null));
  }
  function kepala(eyebrow, judul, sub, kanan) {
    return h("div", { class: "page-head" },
      h("div", null, h("p", { class: "eyebrow", text: eyebrow }), h("h1", { text: judul }), sub ? h("p", { class: "muted", style: { marginTop: "6px" }, text: sub }) : null),
      kanan || null);
  }
  /** Konfirmasi / input sederhana di <dialog>. Mengembalikan false bila batal, true atau teks isian bila lanjut. */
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
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((x) => x[0].toUpperCase()).join("");
  const httpOk = (v) => !v || /^https?:\/\/\S+$/i.test(v.trim());
  // penanda peta tanpa berkas gambar (folder vendor Leaflet tidak memuat images/marker-icon.png)
  const TITIK = { radius: 9, color: "#fff", weight: 2, fillColor: "#2563eb", fillOpacity: 1 };

  let DB, me = null, dosen = null;
  const S = () => DB.schema("sipintas");
  async function q(p) { const { data, error } = await p; if (error) throw error; return data; }
  const rpc = (fn, args) => q(S().rpc(fn, args || {}));

  const STATUS = {
    draf: ["Draf", "dim"], diajukan: ["Menunggu persetujuan", "warn"], revisi: ["Perlu revisi", "bad"], disetujui: ["Disetujui", "ok"],
    berangkat: ["Siap berangkat / berjalan", "ok"], selesai: ["Selesai", "ok"], ditolak: ["Ditolak", "bad"],
  };
  const ST_ANGGOTA = { diundang: ["Menunggu jawaban", "warn"], diterima: ["Bergabung", "ok"], ditolak: ["Menolak", "dim"], minta_keluar: ["Minta keluar", "bad"] };
  const badge = (map, s) => { const [t, c] = map[s] || [s, "dim"]; return h("span", { class: "badge " + c, text: t }); };

  /* ------------------------------------------------------------------ modul tab Hub Mahasiswa */
  // Dipanggil hub-mahasiswa.js setiap tab "Kerja Praktik" dibuka (data dimuat ulang tiap kali).
  (window.HubModul = window.HubModul || {}).kp = {
    async tampilkan(ctx) {
      WADAH = ctx.wadah;
      DB = ctx.DB;
      try { me = await rpc("kp_hub_saya"); }
      catch (e) { return halamanError("Tidak dapat memuat Pendaftaran KP", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } })); }
      if (!me) {
        return halamanError("Belum dibuka untuk akun Anda",
          "Pendaftaran KP lewat MyDTGD masih dalam uji coba dan belum dibuka untuk akun Anda. Untuk saat ini pendaftaran KP tetap lewat Google Form Kaprodi.");
      }
      render();
    },
  };

  async function muatUlang() {
    try { me = await rpc("kp_hub_saya"); } catch (e) { toast(pesanError(e), "bad"); }
    render();
  }
  /** Jalankan RPC; toast pesan; muat ulang halaman hub. */
  async function aksi(fn, args, pesanOk, tombol) {
    if (tombol) tombol.disabled = true;
    try {
      const r = await rpc(fn, args);
      if (pesanOk) toast(pesanOk, "ok");
      await muatUlang();
      return r ?? true;
    } catch (e) {
      toast(pesanError(e), "bad");
      if (tombol) tombol.disabled = false;
      return false;
    }
  }

  /* ------------------------------------------------------------------ halaman utama */
  const DRAF = () => h("div", { class: "notice info kph-draf" },
    h("span", null, h("b", { text: "Uji coba. " }),
      "Pendaftaran KP lewat MyDTGD masih dicoba terbatas. Selama uji coba, pendaftaran resmi tetap lewat Google Form Kaprodi."));

  function render() {
    const kepalaHub = kepala("SIPINTAS · Kerja Praktik", "Pendaftaran KP",
      "Bentuk kelompok, ajukan rencana KP, isi logbook mingguan, dan kirim laporan akhir — semua tautan berkas tetap di Google Drive Anda.");
    if (!me.mahasiswa) {
      return tampil(kepalaHub, DRAF(),
        h("div", { class: "card" }, h("h2", { text: "Anda tidak terdaftar sebagai mahasiswa" }),
          h("p", { class: "muted", text: "Pengajuan KP hanya dapat dibuat oleh mahasiswa (ketua kelompok). " +
            (me.verifikator ? "Sebagai verifikator, pengajuan yang masuk dapat diperiksa di SIPINTAS → Kerja Praktik → Admin → tab Pendaftaran." : "") }),
          me.sipintas ? h("a", { class: "btn btn-primary", href: "./#/kp/admin", style: { marginTop: "12px" }, text: "Buka Admin Kerja Praktik" }) : null),
        alurCard());
    }
    const a = me.aktif;
    tampil(kepalaHub, DRAF(),
      (me.undangan || []).map(kartuUndangan),
      a ? halamanPengajuan(a) : kosong(),
      (me.riwayat || []).length ? riwayatCard() : null);
  }

  function alurCard() {
    return h("div", { class: "card" }, h("h2", { text: "Alur pendaftaran KP" }),
      h("ol", { class: "kk-list", style: { maxHeight: "none" } },
        h("li", { text: "Ketua membuat pengajuan dan mengundang anggota (maks. 4 orang termasuk ketua). Anggota menerima atau menolak undangan." }),
        h("li", { text: "Ketua mengisi rencana: instansi, lokasi, tanggal, judul/tema, calon dosen pembimbing, dan tautan proposal (Google Drive)." }),
        h("li", { text: "Ketua mengajukan. Kaprodi/admin menyetujui calon pembimbing atau mengarahkan ke dosen lain, atau meminta revisi." }),
        h("li", { text: "Setelah disetujui, kelompok masuk penilaian SIPINTAS. Lokasi & tanggal masih boleh diubah sampai ketua menekan “Siap berangkat”." }),
        h("li", { text: "Selama KP, setiap anggota mengisi logbook mingguan; dosen pembimbing memeriksanya." }),
        h("li", { text: "Di akhir, ketua mengirim tautan laporan akhir dan poster." })));
  }

  function kosong() {
    return h("div", null,
      h("div", { class: "card" }, h("h2", { text: "Belum ada pengajuan KP" }),
        h("p", { class: "muted", text: "Bila Anda ketua kelompok, buat pengajuan lalu undang anggota lewat NIM. Bila Anda anggota, tunggu undangan dari ketua — undangan akan tampil di halaman ini." }),
        h("button", { class: "btn btn-primary", type: "button", style: { marginTop: "12px" }, text: "+ Buat pengajuan KP (saya ketua)",
          on: { click: async (e) => {
            const ok = await dialog({ title: "Buat pengajuan KP?", body: "Anda akan menjadi ketua kelompok. Undangan lain yang masih menunggu akan otomatis ditolak.", ok: "Buat pengajuan" });
            if (ok) aksi("kp_daftar_buat", {}, "Pengajuan dibuat. Undang anggota kelompok Anda.", e.currentTarget);
          } } })),
      alurCard());
  }

  function kartuUndangan(d) {
    return h("div", { class: "card kph-undangan" },
      h("h2", { text: `Undangan kelompok KP dari ${d.ketua.nama}` }),
      h("p", { class: "muted", text: `${d.ketua.nim || ""} · ${d.anggota.filter((x) => x.status === "diterima").length} anggota sudah bergabung` +
        (d.instansi ? ` · rencana di ${d.instansi}` : "") }),
      h("div", { class: "kph-aksi", style: { marginTop: "12px" } },
        h("button", { class: "btn btn-primary", type: "button", text: "Terima & bergabung",
          on: { click: (e) => aksi("kp_daftar_respons", { p_daftar: d.id, p_terima: true }, "Anda bergabung ke kelompok.", e.currentTarget) } }),
        h("button", { class: "btn btn-outline", type: "button", text: "Tolak",
          on: { click: async (e) => { if (await dialog({ title: "Tolak undangan?", ok: "Tolak", danger: true })) aksi("kp_daftar_respons", { p_daftar: d.id, p_terima: false }, "Undangan ditolak.", e.currentTarget); } } })));
  }

  function riwayatCard() {
    return h("div", { class: "card" }, h("h2", { text: "Riwayat pengajuan" }),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Status", "Instansi", "Pelaksanaan", "Catatan verifikator"].map((t) => h("th", { text: t })))),
        h("tbody", null, me.riwayat.map((r) => h("tr", null, h("td", null, badge(STATUS, r.status)), h("td", { text: r.instansi || "—" }),
          h("td", { class: "nowrap", text: r.tanggal_mulai ? `${tgl(r.tanggal_mulai)} – ${tgl(r.tanggal_selesai)}` : "—" }),
          h("td", { class: "small", text: r.catatan_admin || "—" })))))));
  }

  /* ------------------------------------------------------------------ pengajuan aktif */
  const TAHAP = ["Pembentukan kelompok", "Rencana KP", "Diajukan", "Disetujui", "Siap berangkat", "Selesai"];
  function tahapKini(a) {
    const lengkap = !a.anggota.some((x) => x.status === "diundang");
    if (a.status === "draf" || a.status === "revisi") return lengkap && a.anggota.filter((x) => x.status === "diterima").length ? 1 : 0;
    return { diajukan: 2, disetujui: 3, berangkat: 4, selesai: 5 }[a.status] ?? 0;
  }

  function halamanPengajuan(a) {
    const ketua = a.ketua.id === meId(a);
    const kini = tahapKini(a);
    const tahap = h("ol", { class: "kph-tahap", "aria-label": "Tahap pendaftaran" },
      TAHAP.map((t, i) => h("li", { class: i < kini || (a.status === "selesai" && i === 5) ? "selesai" : i === kini ? "kini" : "", "aria-current": i === kini ? "step" : null, text: t })));
    const info = [];
    if (a.status === "revisi") info.push(h("div", { class: "notice warn" }, h("span", null, h("b", { text: "Perlu revisi: " }), a.catatan_admin || "")));
    if (a.status === "diajukan") info.push(h("div", { class: "notice info" }, h("span", { text: `Diajukan ${tglJam(a.diajukan_at)}. Menunggu keputusan Kaprodi/admin. Data rencana masih bisa diperbarui.` })));
    if (["disetujui", "berangkat", "selesai"].includes(a.status)) {
      info.push(h("div", { class: "notice ok" }, h("span", null,
        h("b", { text: "Disetujui. " }), `Dosen pembimbing: ${a.pembimbing ? a.pembimbing.nama : "—"}`,
        a.periode ? ` · ${a.periode.nama}${a.kelompok_no ? " · kelompok " + a.kelompok_no : ""}` : "",
        a.catatan_admin ? ` · Catatan: ${a.catatan_admin}` : "")));
    }
    return h("div", null, tahap, info,
      h("div", { class: "kph-grid" },
        h("div", { class: "kph-kolom" }, kartuRencana(a, ketua), ["disetujui", "berangkat", "selesai"].includes(a.status) ? kartuLogbook(a) : null),
        h("div", { class: "kph-kolom" }, kartuAnggota(a, ketua), kartuAksi(a, ketua))));
  }
  function meId(a) {
    const m = a.anggota.find((x) => x.nim === me.nim);
    return m ? m.mahasiswa_id : null;
  }

  /* ---------- anggota */
  function kartuAnggota(a, ketua) {
    const kunciTahap = ["berangkat", "selesai", "ditolak"].includes(a.status);
    const saya = a.anggota.find((x) => x.nim === me.nim);
    const nAktif = a.anggota.filter((x) => ["diundang", "diterima", "minta_keluar"].includes(x.status)).length;
    const daftar = h("ul", { class: "kph-anggota" }, a.anggota.map((x) => {
      const tombol = [];
      if (ketua && !kunciTahap) {
        if (["diundang", "ditolak"].includes(x.status)) {
          tombol.push(h("button", { class: "btn btn-sm btn-ghost", type: "button", text: x.status === "diundang" ? "Batalkan undangan" : "Hapus",
            on: { click: (e) => aksi("kp_daftar_batal_undang", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id }, "Undangan dihapus.", e.currentTarget) } }));
        }
        if (x.status === "minta_keluar") {
          tombol.push(h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Setujui keluar",
            on: { click: async (e) => { if (await dialog({ title: `Setujui ${x.nama} keluar?`, body: "Mahasiswa ini dikeluarkan dari kelompok (dan dari penilaian bila sudah disetujui). Logbook yang belum diperiksa ikut terhapus.", ok: "Setujui keluar", danger: true }))
              aksi("kp_daftar_putus_keluar", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id, p_setuju: true }, `${x.nama} keluar dari kelompok.`, e.currentTarget); } } }));
          tombol.push(h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Tolak",
            on: { click: (e) => aksi("kp_daftar_putus_keluar", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id, p_setuju: false }, "Pengajuan keluar ditolak.", e.currentTarget) } }));
        }
        if (x.status === "diterima" && !x.ketua) {
          tombol.push(h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Jadikan ketua",
            on: { click: async (e) => { if (await dialog({ title: `Serahkan peran ketua ke ${x.nama}?`, body: "Ketua baru yang akan mengubah data, mengajukan, dan mengelola anggota.", ok: "Serahkan" }))
              aksi("kp_daftar_serah_ketua", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id }, `${x.nama} kini ketua kelompok.`, e.currentTarget); } } }));
        }
      }
      return h("li", { class: x.status },
        h("span", { class: "avatar", "aria-hidden": "true", text: inisial(x.nama) }),
        h("span", { class: "kph-nama" }, h("b", { text: x.nama }), h("small", { text: `${x.nim || ""}${x.ketua ? " · Ketua" : ""}${x.nim === me.nim ? " · Anda" : ""}` })),
        badge(ST_ANGGOTA, x.status), tombol);
    }));
    const isi = [daftar];
    if (ketua && !kunciTahap) {
      if (nAktif < 4) {
        const fNim = h("input", { class: "input", placeholder: "NIM anggota, mis. 23/521212/TK/57490", "aria-label": "NIM anggota yang diundang" });
        const btn = h("button", { class: "btn btn-primary", type: "button", text: "Undang",
          on: { click: async (e) => {
            if (!fNim.value.trim()) return toast("Isi NIM anggota.", "bad");
            if (await aksi("kp_daftar_undang", { p_daftar: a.id, p_nim: fNim.value.trim() }, "Undangan dikirim. Anggota menerima/menolak dari halaman ini.", e.currentTarget)) fNim.value = "";
          } } });
        fNim.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); btn.click(); } });
        isi.push(h("div", { class: "kph-undang" }, fNim, btn));
      } else isi.push(h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Kelompok sudah 4 orang (maksimal)." }));
      isi.push(h("div", { class: "kph-aksi", style: { marginTop: "12px" } },
        h("span", { class: "small muted", text: a.kunci_anggota ? "🔒 Daftar anggota dikunci — anggota tidak bisa mengajukan keluar." : "🔓 Kunci dibuka — anggota dapat mengajukan keluar." }),
        h("span", { class: "spacer" }),
        h("button", { class: "btn btn-sm btn-outline", type: "button", text: a.kunci_anggota ? "Buka kunci anggota" : "Kunci kembali",
          on: { click: (e) => aksi("kp_daftar_kunci", { p_daftar: a.id, p_kunci: !a.kunci_anggota }, a.kunci_anggota ? "Kunci dibuka. Anggota yang ingin keluar dapat mengajukannya." : "Daftar anggota dikunci.", e.currentTarget) } })));
    } else if (saya && !ketua && !kunciTahap) {
      isi.push(h("div", { class: "kph-aksi", style: { marginTop: "12px" } },
        saya.status === "minta_keluar"
          ? [h("span", { class: "small muted", text: "Pengajuan keluar Anda menunggu persetujuan ketua." }), h("span", { class: "spacer" }),
             h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Batalkan pengajuan keluar",
               on: { click: (e) => aksi("kp_daftar_minta_keluar", { p_daftar: a.id, p_minta: false }, "Pengajuan keluar dibatalkan.", e.currentTarget) } })]
          : a.kunci_anggota
            ? h("span", { class: "small muted", text: "🔒 Daftar anggota dikunci ketua. Untuk keluar, minta ketua membuka kunci." })
            : [h("span", { class: "small muted", text: "🔓 Ketua membuka kunci anggota." }), h("span", { class: "spacer" }),
               h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Ajukan keluar",
                 on: { click: async (e) => { if (await dialog({ title: "Ajukan keluar dari kelompok?", body: "Ketua kelompok perlu menyetujui pengajuan ini.", ok: "Ajukan keluar", danger: true }))
                   aksi("kp_daftar_minta_keluar", { p_daftar: a.id, p_minta: true }, "Pengajuan keluar dikirim ke ketua.", e.currentTarget); } } })]));
    }
    return h("div", { class: "card" }, h("h2", { text: `Anggota kelompok (${a.anggota.filter((x) => ["diterima", "minta_keluar"].includes(x.status)).length}/4)` }), isi);
  }

  /* ---------- rencana KP */
  function kartuRencana(a, ketua) {
    const kunciLokasi = !ketua || ["berangkat", "selesai"].includes(a.status);
    const kunciCalon = !ketua || ["disetujui", "berangkat", "selesai"].includes(a.status);
    const kunciTautan = !ketua || a.status === "selesai";
    const fInst = h("input", { class: "input", value: a.instansi || "", maxlength: 300, disabled: kunciLokasi, placeholder: "mis. Badan Informasi Geospasial" });
    const fAlamat = h("input", { class: "input", value: a.alamat_instansi || "", maxlength: 500, disabled: kunciLokasi });
    const fKontak = h("input", { class: "input", value: a.kontak_instansi || "", maxlength: 300, disabled: kunciLokasi, placeholder: "nama & no. telp contact person" });
    const fMulai = h("input", { class: "input", type: "date", value: a.tanggal_mulai || "", disabled: kunciLokasi });
    const fSelesai = h("input", { class: "input", type: "date", value: a.tanggal_selesai || "", disabled: kunciLokasi });
    const fJudul = h("textarea", { class: "input", rows: 2, value: a.judul || "", maxlength: 500, disabled: kunciLokasi });
    const fCalon = h("select", { class: "input", disabled: kunciCalon, "aria-label": "Calon dosen pembimbing" },
      h("option", { value: "", text: "— pilih calon dosen pembimbing —" }),
      a.calon_pembimbing ? h("option", { value: a.calon_pembimbing.id, text: `${a.calon_pembimbing.kode ? a.calon_pembimbing.kode + " · " : ""}${a.calon_pembimbing.nama}`, selected: true }) : null);
    if (!kunciCalon) muatDosen().then((ds) => {
      const pilih = fCalon.value;
      fCalon.replaceChildren(h("option", { value: "", text: "— pilih calon dosen pembimbing —" }),
        ...ds.map((d) => h("option", { value: d.orang_id, text: `${d.kode ? d.kode + " · " : ""}${d.nama}`, selected: d.orang_id === pilih })));
    }).catch(() => {});
    const fProp = h("input", { class: "input", type: "url", value: a.link_proposal || "", disabled: kunciTautan, placeholder: "https://drive.google.com/…" });
    const fSurat = h("input", { class: "input", type: "url", value: a.link_surat || "", disabled: kunciTautan, placeholder: "opsional — surat dari instansi" });
    let lat = a.lat, lng = a.lng;
    const lblKoord = h("span", { class: "small muted" });
    const tulisKoord = () => { lblKoord.textContent = lat != null ? `Titik lokasi: ${Number(lat).toFixed(5)}, ${Number(lng).toFixed(5)}` : (kunciLokasi ? "Titik lokasi belum ditandai." : "Klik peta untuk menandai lokasi instansi (opsional)."); };
    tulisKoord();
    const peta = h("div", { class: "kph-peta", role: "application", "aria-label": "Peta lokasi instansi KP" });
    let marker = null, map = null;
    const hapusTitik = kunciLokasi ? null : h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus titik",
      on: { click: () => { lat = lng = null; if (marker) { marker.remove(); marker = null; } tulisKoord(); } } });
    setTimeout(() => {
      if (!window.L || !peta.isConnected) return;
      map = window.L.map(peta, { scrollWheelZoom: false }).setView(lat != null ? [lat, lng] : [-2.5, 117.5], lat != null ? 13 : 4);
      window.L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", { maxZoom: 19, attribution: "© OpenStreetMap" }).addTo(map);
      if (lat != null) marker = window.L.circleMarker([lat, lng], TITIK).addTo(map);
      if (!kunciLokasi) map.on("click", (ev) => {
        lat = Math.round(ev.latlng.lat * 1e6) / 1e6; lng = Math.round(ev.latlng.lng * 1e6) / 1e6;
        if (marker) marker.setLatLng(ev.latlng); else marker = window.L.circleMarker(ev.latlng, TITIK).addTo(map);
        tulisKoord();
      });
    }, 0);

    async function simpan(e) {
      for (const [f, n] of [[fProp, "proposal"], [fSurat, "surat instansi"]]) if (!httpOk(f.value)) return toast(`Tautan ${n} harus diawali http:// atau https://`, "bad");
      if (fMulai.value && fSelesai.value && fSelesai.value < fMulai.value) return toast("Tanggal selesai tidak boleh sebelum tanggal mulai.", "bad");
      const data = {};
      if (!kunciLokasi) Object.assign(data, { instansi: fInst.value, alamat_instansi: fAlamat.value, kontak_instansi: fKontak.value,
        tanggal_mulai: fMulai.value, tanggal_selesai: fSelesai.value, judul: fJudul.value, lat: lat ?? "", lng: lng ?? "" });
      if (!kunciCalon) data.calon_pembimbing_id = fCalon.value;
      if (!kunciTautan) Object.assign(data, { link_proposal: fProp.value.trim(), link_surat: fSurat.value.trim() });
      await aksi("kp_daftar_simpan", { p_daftar: a.id, p_data: data },
        a.kelompok_id ? "Tersimpan. Data penilaian KP ikut diperbarui." : "Rencana KP tersimpan.", e.currentTarget);
    }
    const sub = !ketua ? "Hanya ketua yang dapat mengubah rencana." :
      a.status === "berangkat" ? "Sudah siap berangkat: lokasi & tanggal terkunci (hubungi admin KP bila perlu perubahan). Tautan proposal & surat masih bisa diperbarui." :
      a.status === "disetujui" ? "Lokasi & tanggal masih boleh diubah sampai Anda menekan “Siap berangkat”." :
      "Lengkapi rencana lalu ajukan. Data tetap bisa diubah selama belum siap berangkat.";
    return h("div", { class: "card" }, h("h2", { text: "Rencana KP" }), h("p", { class: "muted small", style: { margin: "-6px 0 12px" }, text: sub }),
      h("div", { class: "form-grid" },
        h("div", { class: "field span-all" }, h("label", { text: "Instansi tempat KP *" }), fInst),
        h("div", { class: "field span-all" }, h("label", { text: "Alamat instansi" }), fAlamat),
        h("div", { class: "field span-all" }, h("label", { text: "Kontak instansi / contact person" }), fKontak),
        h("div", { class: "field" }, h("label", { text: "Tanggal mulai *" }), fMulai),
        h("div", { class: "field" }, h("label", { text: "Tanggal selesai *" }), fSelesai),
        h("div", { class: "field span-all" }, h("label", { text: "Judul / tema KP" }), fJudul),
        h("div", { class: "field span-all" }, h("label", { text: "Calon dosen pembimbing *" }), fCalon,
          a.pembimbing && a.calon_pembimbing && a.pembimbing.id !== a.calon_pembimbing.id
            ? h("small", { class: "hint", text: `Ditetapkan Kaprodi/admin: ${a.pembimbing.nama}` }) : null),
        h("div", { class: "field span-all" }, h("label", { text: "Tautan proposal KP (Google Drive) *" }), fProp,
          h("small", { class: "hint", text: "Pastikan akses berbagi “Siapa saja di UGM yang memiliki link”. Boleh diperbarui kapan saja." })),
        h("div", { class: "field span-all" }, h("label", { text: "Tautan surat dari instansi (opsional)" }), fSurat),
        h("div", { class: "field span-all" }, h("label", { text: "Lokasi instansi di peta (opsional)" }), peta,
          h("div", { class: "kph-aksi" }, lblKoord, h("span", { class: "spacer" }), hapusTitik))),
      ketua && a.status !== "selesai" ? h("div", { class: "actions end", style: { marginTop: "14px" } },
        h("button", { class: "btn btn-primary", type: "button", text: "Simpan rencana", on: { click: simpan } })) : null);
  }
  async function muatDosen() {
    if (!dosen) dosen = await rpc("kp_hub_dosen");
    return dosen;
  }

  /* ---------- aksi status */
  function kartuAksi(a, ketua) {
    const isi = [];
    if (!ketua) {
      isi.push(h("p", { class: "muted small", text: "Pengajuan, siap berangkat, dan laporan akhir dikirim oleh ketua kelompok." }));
    } else if (["draf", "revisi"].includes(a.status)) {
      const menunggu = a.anggota.some((x) => x.status === "diundang");
      isi.push(h("p", { class: "muted small", text: menunggu ? "Masih ada undangan yang belum dijawab. Pengajuan dapat dikirim setelah semua anggota menjawab (atau undangannya dibatalkan)." :
        "Pastikan instansi, tanggal, calon pembimbing, dan tautan proposal sudah terisi." }),
        h("div", { class: "kph-aksi" },
          h("button", { class: "btn btn-primary", type: "button", text: a.status === "revisi" ? "Ajukan ulang" : "Ajukan ke Kaprodi/admin",
            on: { click: async (e) => { if (await dialog({ title: "Ajukan pendaftaran KP?", body: "Kaprodi/admin akan memeriksa dan menetapkan dosen pembimbing. Data rencana masih bisa diperbarui selama menunggu.", ok: "Ajukan" }))
              aksi("kp_daftar_ajukan", { p_daftar: a.id, p_ajukan: true }, "Pengajuan dikirim.", e.currentTarget); } } }),
          h("span", { class: "spacer" }), tombolHapus(a)));
    } else if (a.status === "diajukan") {
      isi.push(h("div", { class: "kph-aksi" },
        h("button", { class: "btn btn-outline", type: "button", text: "Tarik pengajuan",
          on: { click: (e) => aksi("kp_daftar_ajukan", { p_daftar: a.id, p_ajukan: false }, "Pengajuan ditarik (kembali draf).", e.currentTarget) } }),
        h("span", { class: "spacer" }), tombolHapus(a)));
    } else if (a.status === "disetujui") {
      isi.push(h("p", { class: "muted small", text: "Tekan “Siap berangkat” setelah lokasi, tanggal, dan anggota sudah pasti. Setelah itu lokasi, tanggal, dan anggota terkunci." }),
        h("button", { class: "btn btn-primary", type: "button", text: "Siap berangkat",
          on: { click: async (e) => { if (await dialog({ title: "Siap berangkat?", body: `Lokasi (${a.instansi || "—"}), tanggal (${tgl(a.tanggal_mulai)} – ${tgl(a.tanggal_selesai)}), dan anggota akan dikunci. Perubahan setelah ini hanya lewat admin KP.`, ok: "Ya, siap berangkat" }))
            aksi("kp_daftar_berangkat", { p_daftar: a.id }, "Selamat berangkat KP! Isi logbook setiap minggu.", e.currentTarget); } } }));
    } else if (["berangkat", "selesai"].includes(a.status)) {
      const fLap = h("input", { class: "input", type: "url", value: a.link_laporan || "", placeholder: "https://drive.google.com/…", "aria-label": "Tautan laporan akhir" });
      const fPos = h("input", { class: "input", type: "url", value: a.link_poster || "", placeholder: "https://drive.google.com/…", "aria-label": "Tautan poster" });
      isi.push(h("div", { class: "form-grid" },
        h("div", { class: "field span-all" }, h("label", { text: "Tautan laporan akhir *" }), fLap),
        h("div", { class: "field span-all" }, h("label", { text: "Tautan poster *" }), fPos)),
        h("div", { class: "actions end", style: { marginTop: "12px" } },
          h("button", { class: "btn btn-primary", type: "button", text: a.status === "selesai" ? "Perbarui tautan" : "Kirim & selesaikan KP",
            on: { click: (e) => {
              if (!fLap.value.trim() || !fPos.value.trim()) return toast("Tautan laporan akhir dan poster wajib diisi.", "bad");
              if (!httpOk(fLap.value) || !httpOk(fPos.value)) return toast("Tautan harus diawali http:// atau https://", "bad");
              aksi("kp_daftar_selesai", { p_daftar: a.id, p_data: { link_laporan: fLap.value.trim(), link_poster: fPos.value.trim() } }, "Laporan akhir & poster terkirim.", e.currentTarget);
            } } })));
    }
    const judul = { draf: "Ajukan", revisi: "Ajukan ulang", diajukan: "Menunggu persetujuan", disetujui: "Siap berangkat", berangkat: "Laporan akhir & poster", selesai: "Laporan akhir & poster" }[a.status] || "Status";
    return h("div", { class: "card" }, h("div", { class: "kph-aksi", style: { marginBottom: "10px" } }, h("h2", { style: { margin: 0 }, text: judul }), h("span", { class: "spacer" }), badge(STATUS, a.status)), isi);
  }
  function tombolHapus(a) {
    return h("button", { class: "btn btn-ghost", type: "button", text: "Hapus pengajuan",
      on: { click: async (e) => { if (await dialog({ title: "Hapus pengajuan KP?", body: "Pengajuan dan daftar anggotanya dihapus. Anggota bisa bergabung ke kelompok lain.", ok: "Hapus", danger: true }))
        aksi("kp_daftar_hapus", { p_daftar: a.id }, "Pengajuan dihapus.", e.currentTarget); } } });
  }

  /* ---------- logbook mingguan */
  function kartuLogbook(a) {
    const box = h("div", null, h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
    const bisaTulis = ["disetujui", "berangkat"].includes(a.status);
    async function muat() {
      let log;
      try { log = await rpc("kp_logbook_daftar", { p_daftar: a.id }); }
      catch (e) { return box.replaceChildren(h("div", { class: "notice bad", text: pesanError(e) })); }
      const milik = log.filter((l) => l.milik_saya);
      const berikut = milik.length ? Math.max(...milik.map((l) => l.minggu_ke)) + 1 : 1;
      box.replaceChildren(
        bisaTulis ? formLog(null, berikut) : h("p", { class: "muted small", text: "KP selesai — logbook tidak dapat ditambah." }),
        log.length ? h("ul", { class: "kph-log", style: { marginTop: "14px" } }, log.slice().reverse().map((l) => itemLog(l)))
          : h("p", { class: "muted", style: { marginTop: "12px" }, text: "Belum ada entri logbook." }));
    }
    function formLog(l, mingguDefault) {
      const fMinggu = h("input", { class: "input", type: "number", min: "1", max: "52", value: l ? l.minggu_ke : mingguDefault, "aria-label": "Minggu ke-" });
      const fTgl = h("input", { class: "input", type: "date", value: l ? (l.tanggal || "") : "", "aria-label": "Tanggal awal minggu" });
      const fIsi = h("textarea", { class: "input", rows: 3, maxlength: 4000, value: l ? l.kegiatan : "", placeholder: "Kegiatan minggu ini, hasil, kendala…", "aria-label": "Uraian kegiatan" });
      const fLink = h("input", { class: "input", type: "url", value: l ? (l.link || "") : "", placeholder: "opsional — tautan dokumentasi (Drive)", "aria-label": "Tautan dokumentasi" });
      const simpan = h("button", { class: "btn btn-primary btn-sm", type: "button", text: l ? "Simpan perubahan" : "+ Tambah logbook",
        on: { click: async (e) => {
          if (!fIsi.value.trim()) return toast("Uraian kegiatan wajib diisi.", "bad");
          if (!httpOk(fLink.value)) return toast("Tautan harus diawali http:// atau https://", "bad");
          e.currentTarget.disabled = true;
          try {
            await rpc("kp_logbook_simpan", { p_daftar: a.id, p_data: { id: l ? l.id : "", minggu_ke: fMinggu.value, tanggal: fTgl.value, kegiatan: fIsi.value, link: fLink.value.trim() } });
            toast(l ? "Logbook diperbarui." : "Logbook tersimpan.", "ok");
            muat();
          } catch (err) { toast(pesanError(err), "bad"); e.currentTarget.disabled = false; }
        } } });
      return h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Minggu ke-" }), fMinggu),
        h("div", { class: "field" }, h("label", { text: "Tanggal (awal minggu)" }), fTgl),
        h("div", { class: "field span-all" }, h("label", { text: "Kegiatan" }), fIsi),
        h("div", { class: "field span-all" }, h("label", { text: "Tautan dokumentasi (opsional)" }), fLink),
        h("div", { class: "span-all actions end" }, l ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Batal", on: { click: muat } }) : null, simpan));
    }
    function itemLog(l) {
      const li = h("li", { class: l.diperiksa_at ? "diperiksa" : "" },
        h("div", { class: "kph-log-head" }, h("b", { text: `Minggu ke-${l.minggu_ke}` }), l.tanggal ? h("span", { class: "muted small", text: tgl(l.tanggal) }) : null,
          h("span", { class: "muted small", text: "· " + l.nama }),
          h("span", { style: { flex: 1 } }),
          l.diperiksa_at ? h("span", { class: "badge ok", text: "Diperiksa" }) : h("span", { class: "badge dim", text: "Belum diperiksa" })),
        h("div", { class: "kph-log-isi", text: l.kegiatan }),
        l.link ? h("a", { href: l.link, target: "_blank", rel: "noopener noreferrer", class: "small", text: "Dokumentasi ↗" }) : null,
        l.diperiksa_at ? h("div", { class: "kph-catatan" }, h("b", { text: `${l.diperiksa_oleh || "Dosen"} · ${tglJam(l.diperiksa_at)}` }), l.catatan_dosen ? h("div", { text: l.catatan_dosen }) : null) : null,
        l.milik_saya && !l.diperiksa_at && bisaTulis ? h("div", { class: "kph-aksi", style: { marginTop: "8px" } },
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ubah", on: { click: () => li.replaceChildren(formLog(l)) } }),
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus", on: { click: async (e) => {
            if (!(await dialog({ title: `Hapus logbook minggu ke-${l.minggu_ke}?`, ok: "Hapus", danger: true }))) return;
            e.currentTarget.disabled = true;
            try { await rpc("kp_logbook_hapus", { p_id: l.id }); toast("Logbook dihapus.", "ok"); muat(); }
            catch (err) { toast(pesanError(err), "bad"); }
          } } })) : null);
      return li;
    }
    muat();
    return h("div", { class: "card" }, h("h2", { text: "Logbook mingguan" }),
      h("p", { class: "muted small", style: { margin: "-6px 0 12px" }, text: "Setiap anggota mengisi logbook masing-masing. Entri yang sudah diperiksa dosen pembimbing tidak dapat diubah." }), box);
  }

})();
