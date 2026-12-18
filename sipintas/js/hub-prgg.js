/* ==========================================================================
   SIPINTAS — Hub Mahasiswa · tab PRGG (hub.html#/prgg) · JEMBATAN untuk mahasiswa (pola-jembatan-mydtgd.md)
   --------------------------------------------------------------------------
   Pendaftaran PRGG per angkatan (kelompok berlaku untuk PRGG I & II), dua tahap yang dibuka admin:
     Tahap I  - usulan mandiri: ketua membuat kelompok, mengundang anggota lewat NIM (anggota menerima/menolak),
                mengisi tema & calon dosen pembimbing, lalu mengajukan. Admin/Kaprodi menyetujui (boleh mengalihkan
                pembimbing), meminta revisi, atau menolak.
     Tahap II - tema dosen: mahasiswa memilih (bidding) beberapa tema berurutan prioritas; admin menempatkan
                mahasiswa ke tema sesuai kuota -> menjadi kelompok.
   Setelah disetujui/ditempatkan: kelompok masuk penilaian SIPINTAS PRGG; ganti anggota (ketua buka kunci -> anggota
   minta keluar -> ketua setujui), log bimbingan (diperiksa pembimbing), dan tautan dokumen per mata kuliah
   (PRGG I: proposal, laporan pendahuluan, laporan antara; PRGG II: laporan akhir, poster, produk).
   Semua lewat RPC sipintas.prgg_* (tabel tidak dibaca langsung). Berkas tetap di Google Drive — hanya tautannya.
   Status: DRAF — aplikasi core 'prggdaftar' belum punya akses dasar (superadmin & mahasiswa uji coba).
   ========================================================================== */
(function () {
  "use strict";
  /** Tanggal "YYYY-MM-DD" menurut jam perangkat (WIB), bukan UTC: toISOString() mundur sehari sebelum 07.00 WIB. */
  const tglLokal = (ms = Date.now()) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`; };

  let A, me = null, dosenCache = null;
  const h = (...a) => A.h(...a);

  const STATUS = {
    draf: ["Draf", "dim"], diajukan: ["Menunggu persetujuan", "warn"], revisi: ["Perlu revisi", "bad"],
    disetujui: ["Disetujui", "ok"], ditolak: ["Ditolak", "bad"],
  };
  const ST_ANGGOTA = { diundang: ["Menunggu jawaban", "warn"], diterima: ["Bergabung", "ok"], ditolak: ["Menolak", "dim"], minta_keluar: ["Minta keluar", "bad"] };
  const ST_BID = { menunggu: ["Menunggu penempatan", "warn"], diterima: ["Ditempatkan", "ok"], tidak: ["Tidak ditempatkan", "dim"] };
  const badge = (map, s) => { const [t, c] = map[s] || [s, "dim"]; return h("span", { class: "badge " + c, text: t }); };
  const TAUTAN = [["link_proposal", "Proposal"], ["link_lap_pendahuluan", "Laporan pendahuluan"], ["link_lap_antara", "Laporan antara"],
    ["link_lap_akhir", "Laporan akhir"], ["link_poster", "Poster"], ["link_produk", "Produk (opsional)"]];
  /** Tautan yang diminta per mata kuliah: PRGG I = 3 pertama, PRGG II = 3 terakhir; satu mata kuliah = semua. */
  const tautanMk = (mk, nMk) => (nMk < 2 ? TAUTAN : mk.urutan === 1 ? TAUTAN.slice(0, 3) : TAUTAN.slice(3));
  const namaDosen = (d) => (d ? `${d.kode ? d.kode + " · " : ""}${d.nama}` : "—");

  (window.HubModul = window.HubModul || {}).prgg = {
    async tampilkan(ctx) { A = ctx.api; await muat(); },
  };

  async function muat() {
    try { me = await A.rpc("prgg_hub_saya"); }
    catch (e) { return A.halamanError("Tidak dapat memuat Pendaftaran PRGG", A.pesanError(e)); }
    if (!me) {
      return A.halamanError("Belum dibuka untuk akun Anda",
        "Pendaftaran PRGG lewat MyDTGD masih dalam uji coba dan belum dibuka untuk akun Anda. Untuk saat ini pendaftaran PRGG tetap lewat Google Form Kaprodi.");
    }
    render();
  }
  /** Jalankan RPC; toast; muat ulang tab. */
  async function aksi(fn, args, pesanOk, tombol) {
    if (tombol) tombol.disabled = true;
    try {
      const r = await A.rpc(fn, args);
      if (pesanOk) A.toast(pesanOk, "ok");
      await muat();
      return r ?? true;
    } catch (e) {
      A.toast(A.pesanError(e), "bad");
      if (tombol && tombol.isConnected) tombol.disabled = false;
      return false;
    }
  }
  async function muatDosen() {
    if (!dosenCache) dosenCache = await A.rpc("prgg_hub_dosen");
    return dosenCache;
  }

  /* ------------------------------------------------------------------ halaman utama */
  const DRAF = () => h("div", { class: "notice info kph-draf" },
    h("span", null, h("b", { text: "Uji coba. " }),
      "Pendaftaran PRGG lewat MyDTGD masih dicoba terbatas. Selama uji coba, pendaftaran resmi tetap lewat Google Form Kaprodi."));

  function render() {
    const head = A.kepala("SIPINTAS · PRGG", "Pendaftaran PRGG",
      "Bentuk kelompok dan ajukan tema sendiri (Tahap I) atau pilih tema dari dosen (Tahap II). Setelah disetujui, catat bimbingan dan kirim dokumen PRGG I & II.");
    const P = me.periode;
    if (!me.mahasiswa) {
      return A.tampil(head, DRAF(), P ? kartuPeriode(P) : null,
        h("div", { class: "card" }, h("h2", { text: "Anda tidak terdaftar sebagai mahasiswa" }),
          h("p", { class: "muted", text: "Pendaftaran PRGG dibuat oleh mahasiswa. " +
            (me.verifikator ? "Sebagai verifikator, pengajuan, tema dosen, dan bidding diatur di SIPINTAS → PRGG → Admin → tab Pendaftaran (draf)." : "") }),
          me.verifikator ? h("a", { class: "btn btn-primary", href: "./#/prgg/admin", style: { marginTop: "12px" }, text: "Buka Admin PRGG" }) : null),
        alurCard());
    }
    if (!P) {
      return A.tampil(head, DRAF(), h("div", { class: "card" }, h("h2", { text: "Pendaftaran PRGG belum dibuka" }),
        h("p", { class: "muted", text: "Belum ada periode pendaftaran PRGG. Pantau pengumuman Kaprodi; halaman ini akan aktif saat Tahap I atau Tahap II dibuka." })),
      alurCard());
    }
    const a = me.aktif;
    A.tampil(head, DRAF(), kartuPeriode(P),
      (me.undangan || []).map(kartuUndangan),
      a ? halamanKelompok(a) : pilihJalur(P),
      (me.riwayat || []).length ? riwayatCard() : null);
  }

  function kartuPeriode(P) {
    const chip = (judul, buka, batas, belum) => h("div", { class: "hb-chip " + (buka ? "buka" : "") },
      h("small", { text: judul }), h("b", { text: buka ? "Dibuka" : belum || "Ditutup" }), batas && buka ? h("small", { text: "s.d. " + A.tgl(batas) }) : null);
    return h("div", { class: "card hb-periode" },
      h("div", { class: "hb-periode-kepala" }, h("div", null, h("p", { class: "eyebrow", text: "Periode pendaftaran" }), h("h2", { text: P.nama }),
        h("p", { class: "muted small", text: `Kelompok ${P.anggota_min}–${P.anggota_maks} mahasiswa · berlaku untuk ${P.mk.map((m) => m.nama).join(" & ") || "PRGG"}` }))),
      h("div", { class: "hb-chips" },
        chip("Tahap I · usulan mandiri", P.tahap1_buka, P.batas_tahap1),
        chip("Tahap II · tema dosen", P.tahap2_buka, P.batas_tahap2, P.tema_buka ? "Dosen menyiapkan tema" : "Belum dibuka")),
      P.catatan ? h("p", { class: "small", style: { marginTop: "10px", whiteSpace: "pre-wrap" }, text: P.catatan }) : null);
  }

  function alurCard() {
    return h("div", { class: "card" }, h("h2", { text: "Alur pendaftaran PRGG" }),
      h("ol", { class: "kk-list", style: { maxHeight: "none" } },
        h("li", { text: "Tahap I (usulan mandiri): ketua membuat kelompok dan mengundang anggota lewat NIM; anggota menerima atau menolak. Ketua mengisi tema dan calon dosen pembimbing, lalu mengajukan." }),
        h("li", { text: "Tahap II (tema dosen): mahasiswa yang belum berkelompok memilih beberapa tema dosen berurutan prioritas. Admin/Kaprodi menempatkan mahasiswa ke tema sesuai kuota menjadi satu kelompok." }),
        h("li", { text: "Admin/Kaprodi menyetujui calon pembimbing atau mengarahkan ke dosen lain (mempertimbangkan beban bimbingan). Kelompok langsung masuk penilaian PRGG I & II." }),
        h("li", { text: "Setelah disetujui: catat log bimbingan (diperiksa dosen pembimbing) dan kirim tautan dokumen — PRGG I: proposal, laporan pendahuluan, laporan antara; PRGG II: laporan akhir, poster, produk." }),
        h("li", { text: "Ganti anggota: ketua membuka kunci anggota → anggota mengajukan keluar → ketua menyetujui." })));
  }

  function kartuUndangan(d) {
    return h("div", { class: "card kph-undangan" },
      h("h2", { text: `Undangan kelompok PRGG dari ${d.ketua.nama}` }),
      h("p", { class: "muted", text: `${d.ketua.nim || ""} · ${d.anggota.filter((x) => x.status === "diterima").length} anggota sudah bergabung` +
        (d.judul ? ` · tema: ${d.judul}` : "") }),
      h("div", { class: "kph-aksi", style: { marginTop: "12px" } },
        h("button", { class: "btn btn-primary", type: "button", text: "Terima & bergabung",
          on: { click: (e) => aksi("prgg_daftar_respons", { p_daftar: d.id, p_terima: true }, "Anda bergabung ke kelompok.", e.currentTarget) } }),
        h("button", { class: "btn btn-outline", type: "button", text: "Tolak",
          on: { click: async (e) => { const b = e.currentTarget; if (await A.dialog({ title: "Tolak undangan?", ok: "Tolak", danger: true })) aksi("prgg_daftar_respons", { p_daftar: d.id, p_terima: false }, "Undangan ditolak.", b); } } })));
  }

  function riwayatCard() {
    return h("div", { class: "card" }, h("h2", { text: "Riwayat pengajuan" }),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Status", "Periode", "Tema", "Catatan verifikator"].map((t) => h("th", { text: t })))),
        h("tbody", null, me.riwayat.map((r) => h("tr", null, h("td", null, badge(STATUS, r.status)), h("td", { class: "nowrap", text: r.periode || "—" }),
          h("td", { text: r.judul || "—" }), h("td", { class: "small", text: r.catatan_admin || "—" })))))));
  }

  /* ------------------------------------------------------------------ belum berkelompok: dua jalur */
  function pilihJalur(P) {
    const kartuT1 = h("div", { class: "card hb-jalur" },
      h("p", { class: "eyebrow", text: "Tahap I" }), h("h2", { text: "Usulkan kelompok & tema sendiri" }),
      h("p", { class: "muted", text: "Anda menjadi ketua: undang anggota lewat NIM, isi tema dan calon dosen pembimbing, lalu ajukan ke Kaprodi/admin." }),
      me.kelompok_lain ? h("p", { class: "notice info", text: `Anda sudah tercatat di kelompok PRGG ${me.kelompok_lain} periode ini (diatur admin).` })
        : P.tahap1_buka
          ? h("button", { class: "btn btn-primary", type: "button", style: { marginTop: "12px" }, text: "+ Buat kelompok (saya ketua)",
              on: { click: async (e) => {
                const b = e.currentTarget;
                const ok = await A.dialog({ title: "Buat kelompok PRGG?", body: "Anda akan menjadi ketua kelompok. Undangan kelompok lain yang masih menunggu akan otomatis ditolak.", ok: "Buat kelompok" });
                if (ok) aksi("prgg_daftar_buat", {}, "Kelompok dibuat. Undang anggota kelompok Anda.", b);
              } } })
          : h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Tahap I sedang ditutup." }),
      h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Bila Anda anggota, tunggu undangan dari ketua — undangan tampil di halaman ini." }));
    const kartuT2 = h("div", { class: "card hb-jalur" },
      h("p", { class: "eyebrow", text: "Tahap II" }), h("h2", { text: "Pilih tema dari dosen" }),
      h("p", { class: "muted", text: `Pilih hingga ${P.bid_maks} tema berurutan prioritas. Admin/Kaprodi menempatkan mahasiswa ke tiap tema sesuai kuota; satu tema menjadi satu kelompok.` }),
      (me.bid || []).length ? h("ul", { class: "hb-bidku" }, me.bid.map((b) => h("li", null, h("b", { text: `${b.prioritas}.` }), " ", b.judul,
        h("small", { class: "muted", text: " · " + namaDosen(b.dosen) }), " ", badge(ST_BID, b.status)))) : null,
      !me.boleh_bid && me.alasan_bid ? h("p", { class: "muted small", style: { marginTop: "10px" }, text: me.alasan_bid }) : null);
    const isiTema = h("div");
    if (P.tahap2_buka || (me.bid || []).length) panelTema(P, isiTema);
    return h("div", null, h("div", { class: "hb-jalur-grid" }, kartuT1, kartuT2), isiTema, alurCard());
  }

  /* ---------- Tahap II: daftar tema + pilihan saya */
  async function panelTema(P, box) {
    box.replaceChildren(h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
    let tema;
    try { tema = await A.rpc("prgg_hub_tema"); } catch (e) { return box.replaceChildren(h("div", { class: "notice bad", text: A.pesanError(e) })); }
    const bisa = me.boleh_bid;
    // pilihan berurutan (dari bid yang tersimpan)
    let pilihan = (me.bid || []).filter((b) => b.status !== "tidak").map((b) => ({ tema_id: b.tema_id, alasan: b.alasan || "" }));
    let berubah = false;
    const daftarBox = h("div"), temaBox = h("div", { class: "hb-tema-grid" });
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan pilihan", disabled: true });
    const btnTarik = h("button", { class: "btn btn-ghost", type: "button", text: "Tarik semua pilihan" });
    const cariTema = (id) => tema.find((t) => t.id === id) || {};
    function segar() {
      btnSimpan.disabled = !bisa || !berubah;
      btnTarik.hidden = !bisa || !(me.bid || []).length;
      daftarBox.replaceChildren(pilihan.length
        ? h("ol", { class: "hb-pilihan" }, pilihan.map((p, i) => {
            const t = cariTema(p.tema_id);
            const fAlasan = h("input", { class: "input", maxlength: 500, value: p.alasan, disabled: !bisa, placeholder: "Alasan singkat (opsional)",
              "aria-label": `Alasan pilihan ke-${i + 1}`, on: { input: (e) => { p.alasan = e.target.value; berubah = true; btnSimpan.disabled = !bisa; } } });
            const geser = (d) => { const j = i + d; if (j < 0 || j >= pilihan.length) return; [pilihan[i], pilihan[j]] = [pilihan[j], pilihan[i]]; berubah = true; segar(); };
            return h("li", null,
              h("span", { class: "hb-no", text: i + 1 }),
              h("div", { class: "hb-pilihan-isi" }, h("b", { text: t.judul || "(tema tidak tersedia)" }), h("small", { class: "muted", text: namaDosen(t.dosen) }), fAlasan),
              bisa ? h("div", { class: "hb-geser" },
                h("button", { class: "btn btn-sm btn-ghost", type: "button", title: "Naikkan prioritas", "aria-label": "Naikkan prioritas", text: "▲", disabled: i === 0, on: { click: () => geser(-1) } }),
                h("button", { class: "btn btn-sm btn-ghost", type: "button", title: "Turunkan prioritas", "aria-label": "Turunkan prioritas", text: "▼", disabled: i === pilihan.length - 1, on: { click: () => geser(1) } }),
                h("button", { class: "btn btn-sm btn-ghost", type: "button", title: "Hapus dari pilihan", "aria-label": "Hapus dari pilihan", text: "✕",
                  on: { click: () => { pilihan.splice(i, 1); berubah = true; segar(); } } })) : null);
          }))
        : h("p", { class: "muted", text: bisa ? "Belum ada tema yang dipilih. Klik “Pilih” pada kartu tema di bawah." : "Tidak ada pilihan." }));
      temaBox.replaceChildren(...(tema.length ? tema.map((t) => {
        const ke = pilihan.findIndex((p) => p.tema_id === t.id);
        const penuh = pilihan.length >= P.bid_maks;
        return h("article", { class: "card hb-tema" + (ke >= 0 ? " dipilih" : "") + (t.terisi ? " terisi" : "") },
          h("div", { class: "hb-tema-kepala" },
            t.kbk ? h("span", { class: "badge dim", text: t.kbk }) : null,
            t.terisi ? h("span", { class: "badge ok", text: "Terisi" }) : null,
            ke >= 0 ? h("span", { class: "badge", text: `Pilihan ke-${ke + 1}` }) : null),
          h("h3", { text: t.judul }),
          h("p", { class: "small", text: namaDosen(t.dosen) }),
          t.deskripsi ? h("p", { class: "muted small hb-desk", text: t.deskripsi }) : null,
          h("div", { class: "kph-aksi", style: { marginTop: "auto" } },
            h("span", { class: "small muted", text: `Kuota ${t.kuota} mahasiswa · ${t.peminat} peminat` }), h("span", { class: "spacer" }),
            bisa && !t.terisi ? (ke >= 0
              ? h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Batalkan", on: { click: () => { pilihan.splice(ke, 1); berubah = true; segar(); } } })
              : h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Pilih", disabled: penuh, title: penuh ? `Maksimal ${P.bid_maks} pilihan` : "",
                  on: { click: () => { pilihan.push({ tema_id: t.id, alasan: "" }); berubah = true; segar(); } } })) : null));
      }) : [h("p", { class: "muted", text: P.tahap2_buka ? "Belum ada tema dari dosen." : "Bidding belum dibuka." })]));
    }
    btnSimpan.onclick = async () => {
      if (!pilihan.length) return A.toast("Pilih minimal satu tema, atau gunakan “Tarik semua pilihan”.", "bad");
      await aksi("prgg_bid_simpan", { p_pilihan: pilihan.map((p) => ({ tema_id: p.tema_id, alasan: p.alasan })) }, "Pilihan tema tersimpan.", btnSimpan);
    };
    btnTarik.onclick = async () => {
      if (await A.dialog({ title: "Tarik semua pilihan tema?", body: "Anda tidak lagi ikut bidding Tahap II (bisa memilih lagi selama masih dibuka).", ok: "Tarik", danger: true })) {
        aksi("prgg_bid_simpan", { p_pilihan: [] }, "Semua pilihan ditarik.", btnTarik);
      }
    };
    segar();
    box.replaceChildren(
      h("div", { class: "card" }, h("div", { class: "kph-aksi", style: { marginBottom: "8px" } }, h("h2", { style: { margin: 0 }, text: `Pilihan tema saya (maks. ${P.bid_maks})` }), h("span", { class: "spacer" }),
        P.batas_tahap2 ? h("span", { class: "badge warn", text: "Batas " + A.tgl(P.batas_tahap2) }) : null),
        h("p", { class: "muted small", style: { margin: "0 0 12px" }, text: "Urutan = prioritas (1 paling diinginkan). Pilihan dapat diubah selama Tahap II dibuka dan Anda belum ditempatkan." }),
        daftarBox, bisa ? h("div", { class: "actions end", style: { marginTop: "12px" } }, btnTarik, btnSimpan) : null),
      h("h2", { class: "hb-subjudul", text: `Tema dari dosen (${tema.length})` }),
      temaBox);
  }

  /* ------------------------------------------------------------------ kelompok aktif */
  const meId = (a) => { const m = a.anggota.find((x) => x.nim === me.nim); return m ? m.mahasiswa_id : null; };
  function tahap(a) {
    if (a.sumber === "tema") return { daftar: ["Pilih tema dosen", "Ditetapkan admin", "Bimbingan & dokumen"], kini: 2 };
    const nTerima = a.anggota.filter((x) => ["diterima", "minta_keluar"].includes(x.status)).length;
    const lengkap = !a.anggota.some((x) => x.status === "diundang") && nTerima >= (a.periode.anggota_min || 1);
    const kini = { diajukan: 2, disetujui: 4 }[a.status] ?? (lengkap ? 1 : 0);
    return { daftar: ["Bentuk kelompok", "Tema & calon pembimbing", "Diajukan", "Disetujui", "Bimbingan & dokumen"], kini };
  }

  function halamanKelompok(a) {
    const ketua = a.ketua.id === meId(a);
    const t = tahap(a);
    const stepper = h("ol", { class: "kph-tahap hb-tahap", style: { "--n": t.daftar.length }, "aria-label": "Tahap pendaftaran" },
      t.daftar.map((x, i) => h("li", { class: i < t.kini ? "selesai" : i === t.kini ? "kini" : "", "aria-current": i === t.kini ? "step" : null, text: x })));
    const info = [];
    if (a.status === "revisi") info.push(h("div", { class: "notice warn" }, h("span", null, h("b", { text: "Perlu revisi: " }), a.catatan_admin || "")));
    if (a.status === "diajukan") info.push(h("div", { class: "notice info" }, h("span", { text: `Diajukan ${A.tglJam(a.diajukan_at)}. Menunggu keputusan Kaprodi/admin. Tema dan calon pembimbing masih bisa diperbarui.` })));
    if (a.status === "disetujui") {
      const pb = a.pembimbing || [];
      const satu = pb.length && pb.every((x) => x.id === pb[0].id);
      info.push(h("div", { class: "notice ok" }, h("span", null,
        h("b", { text: a.sumber === "tema" ? "Ditempatkan. " : "Disetujui. " }),
        `Kelompok PRGG ${a.kelompok_no ?? "—"} · dosen pembimbing: `,
        satu ? pb[0].nama : pb.map((x) => `${x.mk ? x.mk + ": " : ""}${x.nama}`).join(" · ") || "—",
        a.catatan_admin ? ` · Catatan: ${a.catatan_admin}` : "")));
    }
    const sudah = a.status === "disetujui";
    return h("div", null, stepper, info,
      h("div", { class: "kph-grid" },
        h("div", { class: "kph-kolom" }, kartuUsulan(a, ketua), sudah ? kartuDokumen(a, ketua) : null, sudah ? kartuBimbingan(a) : null),
        h("div", { class: "kph-kolom" }, kartuAnggota(a, ketua), kartuAksi(a, ketua))));
  }

  /* ---------- tema & calon pembimbing */
  function kartuUsulan(a, ketua) {
    const bisaUbah = ketua && a.sumber === "mandiri" && ["draf", "revisi", "diajukan"].includes(a.status);
    if (!bisaUbah) {
      return h("div", { class: "card" }, h("h2", { text: a.sumber === "tema" ? "Tema dosen" : "Tema PRGG" }),
        h("dl", { class: "kv" },
          h("dt", { text: "Tema" }), h("dd", { text: a.judul || "—" }),
          a.kelompok_judul && a.kelompok_judul !== a.judul ? [h("dt", { text: "Judul di penilaian" }), h("dd", { text: a.kelompok_judul })] : null,
          h("dt", { text: "Uraian" }), h("dd", { style: { whiteSpace: "pre-wrap" }, text: a.deskripsi || "—" }),
          h("dt", { text: a.sumber === "tema" ? "Dosen pengusul" : "Calon pembimbing" }), h("dd", { text: namaDosen(a.sumber === "tema" && a.tema ? a.tema.dosen : a.calon_pembimbing) })),
        a.status === "disetujui" ? h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Judul kelompok selanjutnya diperbarui oleh dosen pembimbing atau admin PRGG di SIPINTAS." })
          : !ketua ? h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Hanya ketua yang dapat mengubah tema dan calon pembimbing." }) : null);
    }
    const fJudul = h("textarea", { class: "input", rows: 2, maxlength: 500, value: a.judul || "", "aria-label": "Tema / judul PRGG" });
    const fDesk = h("textarea", { class: "input", rows: 4, maxlength: 3000, value: a.deskripsi || "", placeholder: "Latar belakang singkat, lokasi/objek, metode/data yang direncanakan…", "aria-label": "Uraian singkat" });
    const fCalon = h("select", { class: "input", "aria-label": "Calon dosen pembimbing" },
      h("option", { value: "", text: "— pilih calon dosen pembimbing —" }),
      a.calon_pembimbing ? h("option", { value: a.calon_pembimbing.id, text: namaDosen(a.calon_pembimbing), selected: true }) : null);
    muatDosen().then((ds) => {
      const pilih = fCalon.value;
      fCalon.replaceChildren(h("option", { value: "", text: "— pilih calon dosen pembimbing —" }),
        ...ds.map((d) => h("option", { value: d.orang_id, text: namaDosen({ kode: d.kode, nama: d.nama }), selected: d.orang_id === pilih })));
    }).catch(() => {});
    async function simpan(e) {
      if (!fJudul.value.trim()) return A.toast("Tema/judul PRGG wajib diisi.", "bad");
      await aksi("prgg_daftar_simpan", { p_daftar: a.id, p_data: { judul: fJudul.value, deskripsi: fDesk.value, calon_pembimbing_id: fCalon.value } },
        "Tema & calon pembimbing tersimpan.", e.currentTarget);
    }
    return h("div", { class: "card" }, h("h2", { text: "Tema & calon pembimbing" }),
      h("p", { class: "muted small", style: { margin: "-6px 0 12px" }, text: "Isi tema yang diusulkan kelompok dan pilih calon dosen pembimbing. Kaprodi/admin dapat mengarahkan ke dosen lain sesuai beban bimbingan." }),
      h("div", { class: "form-grid" },
        h("div", { class: "field span-all" }, h("label", { text: "Tema / judul PRGG *" }), fJudul),
        h("div", { class: "field span-all" }, h("label", { text: "Uraian singkat" }), fDesk),
        h("div", { class: "field span-all" }, h("label", { text: "Calon dosen pembimbing *" }), fCalon)),
      h("div", { class: "actions end", style: { marginTop: "14px" } }, h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } })));
  }

  /* ---------- anggota (sama dengan KP; maks. sesuai pengaturan periode) */
  function kartuAnggota(a, ketua) {
    const maks = a.periode.anggota_maks || 5;
    const tutup = a.status === "ditolak";
    const saya = a.anggota.find((x) => x.nim === me.nim);
    const nAktif = a.anggota.filter((x) => ["diundang", "diterima", "minta_keluar"].includes(x.status)).length;
    const daftar = h("ul", { class: "kph-anggota" }, a.anggota.map((x) => {
      const tombol = [];
      if (ketua && !tutup) {
        if (["diundang", "ditolak"].includes(x.status)) {
          tombol.push(h("button", { class: "btn btn-sm btn-ghost", type: "button", text: x.status === "diundang" ? "Batalkan undangan" : "Hapus",
            on: { click: (e) => aksi("prgg_daftar_batal_undang", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id }, "Undangan dihapus.", e.currentTarget) } }));
        }
        if (x.status === "minta_keluar") {
          tombol.push(h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Setujui keluar",
            on: { click: async (e) => { const b = e.currentTarget; if (await A.dialog({ title: `Setujui ${x.nama} keluar?`, body: "Mahasiswa ini dikeluarkan dari kelompok (dan dari penilaian PRGG bila sudah disetujui).", ok: "Setujui keluar", danger: true }))
              aksi("prgg_daftar_putus_keluar", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id, p_setuju: true }, `${x.nama} keluar dari kelompok.`, b); } } }));
          tombol.push(h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Tolak",
            on: { click: (e) => aksi("prgg_daftar_putus_keluar", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id, p_setuju: false }, "Pengajuan keluar ditolak.", e.currentTarget) } }));
        }
        if (x.status === "diterima" && !x.ketua) {
          tombol.push(h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Jadikan ketua",
            on: { click: async (e) => { const b = e.currentTarget; if (await A.dialog({ title: `Serahkan peran ketua ke ${x.nama}?`, body: "Ketua baru yang mengelola anggota, mengajukan, dan mengirim tautan dokumen.", ok: "Serahkan" }))
              aksi("prgg_daftar_serah_ketua", { p_daftar: a.id, p_mahasiswa: x.mahasiswa_id }, `${x.nama} kini ketua kelompok.`, b); } } }));
        }
      }
      return h("li", { class: x.status },
        h("span", { class: "avatar", "aria-hidden": "true", text: A.inisial(x.nama) }),
        h("span", { class: "kph-nama" }, h("b", { text: x.nama }), h("small", { text: `${x.nim || ""}${x.ketua ? " · Ketua" : ""}${x.nim === me.nim ? " · Anda" : ""}` })),
        badge(ST_ANGGOTA, x.status), tombol);
    }));
    const isi = [daftar];
    const bolehUndang = ketua && !tutup && (a.status !== "disetujui" || !a.kunci_anggota);
    if (ketua && !tutup) {
      if (bolehUndang && nAktif < maks) {
        const fNim = h("input", { class: "input", placeholder: "NIM anggota, mis. 22/498460/TK/54677", "aria-label": "NIM anggota yang diundang" });
        const btn = h("button", { class: "btn btn-primary", type: "button", text: "Undang",
          on: { click: async (e) => {
            if (!fNim.value.trim()) return A.toast("Isi NIM anggota.", "bad");
            if (await aksi("prgg_daftar_undang", { p_daftar: a.id, p_nim: fNim.value.trim() }, "Undangan dikirim. Anggota menerima/menolak dari Hub Mahasiswa.", e.currentTarget)) fNim.value = "";
          } } });
        fNim.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); btn.click(); } });
        isi.push(h("div", { class: "kph-undang" }, fNim, btn));
      } else if (nAktif >= maks) isi.push(h("p", { class: "muted small", style: { marginTop: "10px" }, text: `Kelompok sudah ${maks} orang (maksimal).` }));
      else if (!bolehUndang) isi.push(h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Kelompok sudah disetujui: buka kunci anggota untuk mengganti/menambah anggota." }));
      isi.push(h("div", { class: "kph-aksi", style: { marginTop: "12px" } },
        h("span", { class: "small muted", text: a.kunci_anggota ? "🔒 Daftar anggota dikunci — anggota tidak bisa mengajukan keluar." : "🔓 Kunci dibuka — anggota dapat mengajukan keluar." }),
        h("span", { class: "spacer" }),
        h("button", { class: "btn btn-sm btn-outline", type: "button", text: a.kunci_anggota ? "Buka kunci anggota" : "Kunci kembali",
          on: { click: (e) => aksi("prgg_daftar_kunci", { p_daftar: a.id, p_kunci: !a.kunci_anggota }, a.kunci_anggota ? "Kunci dibuka. Anggota yang ingin keluar dapat mengajukannya." : "Daftar anggota dikunci.", e.currentTarget) } })));
    } else if (saya && !ketua && !tutup) {
      isi.push(h("div", { class: "kph-aksi", style: { marginTop: "12px" } },
        saya.status === "minta_keluar"
          ? [h("span", { class: "small muted", text: "Pengajuan keluar Anda menunggu persetujuan ketua." }), h("span", { class: "spacer" }),
             h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Batalkan pengajuan keluar",
               on: { click: (e) => aksi("prgg_daftar_minta_keluar", { p_daftar: a.id, p_minta: false }, "Pengajuan keluar dibatalkan.", e.currentTarget) } })]
          : a.kunci_anggota
            ? h("span", { class: "small muted", text: "🔒 Daftar anggota dikunci ketua. Untuk keluar, minta ketua membuka kunci." })
            : [h("span", { class: "small muted", text: "🔓 Ketua membuka kunci anggota." }), h("span", { class: "spacer" }),
               h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Ajukan keluar",
                 on: { click: async (e) => { const b = e.currentTarget; if (await A.dialog({ title: "Ajukan keluar dari kelompok?", body: "Ketua kelompok perlu menyetujui pengajuan ini.", ok: "Ajukan keluar", danger: true }))
                   aksi("prgg_daftar_minta_keluar", { p_daftar: a.id, p_minta: true }, "Pengajuan keluar dikirim ke ketua.", b); } } })]));
    }
    const nGabung = a.anggota.filter((x) => ["diterima", "minta_keluar"].includes(x.status)).length;
    return h("div", { class: "card" }, h("h2", { text: `Anggota kelompok (${nGabung}/${maks})` }), isi);
  }

  /* ---------- aksi status */
  function kartuAksi(a, ketua) {
    const P = a.periode;
    const isi = [];
    if (a.status === "disetujui") {
      isi.push(h("p", { class: "muted small", text: "Kelompok sudah masuk penilaian PRGG. Dosen penguji ditetapkan admin PRGG. Catat bimbingan dan kirim tautan dokumen di kartu sebelah." }));
    } else if (!ketua) {
      isi.push(h("p", { class: "muted small", text: "Pengajuan dikirim oleh ketua kelompok." }));
    } else if (["draf", "revisi"].includes(a.status)) {
      const menunggu = a.anggota.some((x) => x.status === "diundang");
      isi.push(h("p", { class: "muted small", text: !P.tahap1_buka ? "Tahap I sedang ditutup — pengajuan belum dapat dikirim." :
          menunggu ? "Masih ada undangan yang belum dijawab. Pengajuan dapat dikirim setelah semua anggota menjawab (atau undangannya dibatalkan)." :
          `Pastikan minimal ${P.anggota_min} anggota sudah bergabung, tema dan calon pembimbing terisi.` }),
        h("div", { class: "kph-aksi" },
          h("button", { class: "btn btn-primary", type: "button", text: a.status === "revisi" ? "Ajukan ulang" : "Ajukan ke Kaprodi/admin", disabled: !P.tahap1_buka,
            on: { click: async (e) => { const b = e.currentTarget; if (await A.dialog({ title: "Ajukan kelompok PRGG?", body: "Kaprodi/admin akan memeriksa dan menetapkan dosen pembimbing. Tema masih bisa diperbarui selama menunggu.", ok: "Ajukan" }))
              aksi("prgg_daftar_ajukan", { p_daftar: a.id, p_ajukan: true }, "Pengajuan dikirim.", b); } } }),
          h("span", { class: "spacer" }), tombolHapus(a)));
    } else if (a.status === "diajukan") {
      isi.push(h("div", { class: "kph-aksi" },
        h("button", { class: "btn btn-outline", type: "button", text: "Tarik pengajuan",
          on: { click: (e) => aksi("prgg_daftar_ajukan", { p_daftar: a.id, p_ajukan: false }, "Pengajuan ditarik (kembali draf).", e.currentTarget) } }),
        h("span", { class: "spacer" }), tombolHapus(a)));
    }
    const judul = { draf: "Ajukan", revisi: "Ajukan ulang", diajukan: "Menunggu persetujuan", disetujui: "Status kelompok" }[a.status] || "Status";
    return h("div", { class: "card" }, h("div", { class: "kph-aksi", style: { marginBottom: "10px" } }, h("h2", { style: { margin: 0 }, text: judul }), h("span", { class: "spacer" }), badge(STATUS, a.status)), isi);
  }
  function tombolHapus(a) {
    return h("button", { class: "btn btn-ghost", type: "button", text: "Hapus pengajuan",
      on: { click: async (e) => { const b = e.currentTarget; if (await A.dialog({ title: "Hapus pengajuan PRGG?", body: "Pengajuan dan daftar anggotanya dihapus. Anggota bisa bergabung ke kelompok lain atau ikut Tahap II.", ok: "Hapus", danger: true }))
        aksi("prgg_daftar_hapus", { p_daftar: a.id }, "Pengajuan dihapus.", b); } } });
  }

  /* ---------- dokumen per mata kuliah */
  function kartuDokumen(a, ketua) {
    const mks = a.periode.mk || [];
    const kotak = mks.map((mk) => {
      const t = (a.tautan || []).find((x) => x.mk_id === mk.id) || {};
      const kolom = tautanMk(mk, mks.length);
      if (!ketua) {
        const ada = kolom.filter(([k]) => t[k]);
        return h("div", { class: "hb-dok" }, h("h3", { text: mk.nama }),
          ada.length ? h("div", { class: "prgg-links" }, ada.map(([k, l]) => h("a", { href: t[k], target: "_blank", rel: "noopener noreferrer", text: l })))
            : h("p", { class: "muted small", text: "Belum ada tautan." }));
      }
      const f = Object.fromEntries(kolom.map(([k, l]) => [k, h("input", { class: "input", type: "url", value: t[k] || "", placeholder: "https://drive.google.com/…", "aria-label": `${l} ${mk.nama}` })]));
      const simpan = h("button", { class: "btn btn-sm btn-primary", type: "button", text: `Simpan tautan ${mk.nama}`, on: { click: (e) => {
        const salah = kolom.find(([k]) => !A.httpOk(f[k].value));
        if (salah) return A.toast(`Tautan ${salah[1]} harus diawali http:// atau https://`, "bad");
        aksi("prgg_daftar_tautan", { p_daftar: a.id, p_mk_id: mk.id, p_data: Object.fromEntries(kolom.map(([k]) => [k, f[k].value.trim()])) },
          `Tautan ${mk.nama} tersimpan.`, e.currentTarget);
      } } });
      return h("div", { class: "hb-dok" }, h("h3", { text: mk.nama + (mk.semester_ke ? ` · semester ${mk.semester_ke}` : "") }),
        h("div", { class: "form-grid" }, kolom.map(([k, l]) => h("div", { class: "field span-all" }, h("label", { text: l }), f[k]))),
        h("div", { class: "actions end", style: { marginTop: "10px" } }, simpan));
    });
    return h("div", { class: "card" }, h("h2", { text: "Dokumen PRGG" }),
      h("p", { class: "muted small", style: { margin: "-6px 0 12px" }, text: (ketua ? "Ketua mengirim tautan Google Drive (akses “Siapa saja di UGM yang memiliki link”). " : "Tautan dikirim oleh ketua kelompok. ") +
        "Tautan langsung terlihat oleh dosen pembimbing & penguji di penilaian PRGG." }),
      kotak);
  }

  /* ---------- log bimbingan */
  function kartuBimbingan(a) {
    const mks = a.periode.mk || [];
    const box = h("div", null, h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
    async function muatLog() {
      let log;
      try { log = await A.rpc("prgg_bimbingan_daftar", { p_daftar: a.id }); }
      catch (e) { return box.replaceChildren(h("div", { class: "notice bad", text: A.pesanError(e) })); }
      box.replaceChildren(formLog(null),
        log.length ? h("ul", { class: "kph-log", style: { marginTop: "14px" } }, log.slice().reverse().map(itemLog))
          : h("p", { class: "muted", style: { marginTop: "12px" }, text: "Belum ada catatan bimbingan." }));
    }
    function formLog(l) {
      const hariIni = tglLokal();
      const fTgl = h("input", { class: "input", type: "date", value: l ? l.tanggal : hariIni, "aria-label": "Tanggal bimbingan" });
      const fMk = mks.length > 1 ? h("select", { class: "input", "aria-label": "Mata kuliah" },
        mks.map((m) => h("option", { value: m.id, text: m.nama, selected: l ? l.mk_id === m.id : m.urutan === 1 }))) : null;
      const fTopik = h("textarea", { class: "input", rows: 3, maxlength: 4000, value: l ? l.topik : "", placeholder: "Topik yang dibahas, hasil/arahan dosen, tindak lanjut…", "aria-label": "Topik & hasil bimbingan" });
      const fLink = h("input", { class: "input", type: "url", value: l ? (l.link || "") : "", placeholder: "opsional — tautan catatan/dokumen (Drive)", "aria-label": "Tautan catatan bimbingan" });
      const simpan = h("button", { class: "btn btn-primary btn-sm", type: "button", text: l ? "Simpan perubahan" : "+ Catat bimbingan",
        on: { click: async (e) => {
          if (!fTgl.value) return A.toast("Tanggal bimbingan wajib diisi.", "bad");
          if (!fTopik.value.trim()) return A.toast("Topik/hasil bimbingan wajib diisi.", "bad");
          if (!A.httpOk(fLink.value)) return A.toast("Tautan harus diawali http:// atau https://", "bad");
          e.currentTarget.disabled = true;
          try {
            await A.rpc("prgg_bimbingan_simpan", { p_daftar: a.id, p_data: { id: l ? l.id : "", tanggal: fTgl.value, mk_id: fMk ? fMk.value : (mks[0] ? mks[0].id : ""), topik: fTopik.value, link: fLink.value.trim() } });
            A.toast(l ? "Catatan bimbingan diperbarui." : "Bimbingan tercatat.", "ok");
            muatLog();
          } catch (err) { A.toast(A.pesanError(err), "bad"); e.currentTarget.disabled = false; }
        } } });
      return h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
        fMk ? h("div", { class: "field" }, h("label", { text: "Mata kuliah" }), fMk) : null,
        h("div", { class: "field span-all" }, h("label", { text: "Topik & hasil bimbingan" }), fTopik),
        h("div", { class: "field span-all" }, h("label", { text: "Tautan (opsional)" }), fLink),
        h("div", { class: "span-all actions end" }, l ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Batal", on: { click: muatLog } }) : null, simpan));
    }
    function itemLog(l) {
      const li = h("li", { class: l.diperiksa_at ? "diperiksa" : "" },
        h("div", { class: "kph-log-head" }, h("b", { text: A.tgl(l.tanggal) }), l.mk && mks.length > 1 ? h("span", { class: "badge dim", text: l.mk }) : null,
          h("span", { class: "muted small", text: "· dicatat " + l.nama }), h("span", { style: { flex: 1 } }),
          l.diperiksa_at ? h("span", { class: "badge ok", text: "Diperiksa" }) : h("span", { class: "badge dim", text: "Belum diperiksa" })),
        h("div", { class: "kph-log-isi", text: l.topik }),
        l.link ? h("a", { href: l.link, target: "_blank", rel: "noopener noreferrer", class: "small", text: "Tautan ↗" }) : null,
        l.diperiksa_at ? h("div", { class: "kph-catatan" }, h("b", { text: `${l.diperiksa_oleh || "Dosen"} · ${A.tglJam(l.diperiksa_at)}` }), l.catatan_dosen ? h("div", { text: l.catatan_dosen }) : null) : null,
        l.milik_saya && !l.diperiksa_at ? h("div", { class: "kph-aksi", style: { marginTop: "8px" } },
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ubah", on: { click: () => li.replaceChildren(formLog(l)) } }),
          h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus", on: { click: async (e) => {
            const b = e.currentTarget;
            if (!(await A.dialog({ title: `Hapus catatan bimbingan ${A.tgl(l.tanggal)}?`, ok: "Hapus", danger: true }))) return;
            b.disabled = true;
            try { await A.rpc("prgg_bimbingan_hapus", { p_id: l.id }); A.toast("Catatan dihapus.", "ok"); muatLog(); }
            catch (err) { A.toast(A.pesanError(err), "bad"); b.disabled = false; }
          } } })) : null);
      return li;
    }
    muatLog();
    return h("div", { class: "card" }, h("h2", { text: "Log bimbingan" }),
      h("p", { class: "muted small", style: { margin: "-6px 0 12px" }, text: "Setiap anggota dapat mencatat bimbingan. Catatan yang sudah diperiksa dosen pembimbing tidak dapat diubah." }), box);
  }
})();
