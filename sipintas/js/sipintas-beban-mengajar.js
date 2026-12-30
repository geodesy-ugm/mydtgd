/* ==========================================================================
   SIPINTAS — Pembagian Beban Mengajar (tab Dashboard Eksekutif, khusus superadmin)
   --------------------------------------------------------------------------
   Pengganti "Pembagian Beban Mengajar.xlsx". Tiga tampilan:
     1. Matriks  — baris dosen, kolom kelas mata kuliah, per lembar seperti di Excel
        (Sem 2, IUP Sem 2, …, S2, S2 MBR, S3). Mode "Ubah matriks": klik sel = 1,
        ketik pecahan pertemuan (4/14); tersimpan otomatis, bisa diurungkan.
     2. Rekap per dosen (= lembar Matriks-Gab) + grafik, rincian, dan daftar yang perlu diperiksa.
     3. Setahun (= lembar BM Gabungan): Gasal, Genap, rerata; sarjana saja dan semua prodi.
   Rumus:  jumlah pengampu = jumlah isian kolom (termasuk dosen luar)
           beban           = jumlah kelas × isian × SKS ÷ jumlah pengampu
   Data: RPC sipintas.bm_* (migrasi 20261230000300; memeriksa superadmin di server).
     Nama, kode, SKS, sifat MK dibaca langsung dari SIPORTO; dosen dari Pengguna & Akses.
   Dipanggil dari sipintas-eksekutif.js dengan alat bantu grafiknya (api.eks). DOM dibangun dengan textContent.
   ========================================================================== */
(function () {
  "use strict";

  const PROGRAM = [
    { id: "S1", nama: "S1 Reguler", perSemester: true, kelas: "A, B" },
    { id: "IUP", nama: "S1 IUP", perSemester: true, kelas: "IUP" },
    { id: "S2", nama: "S2", perSemester: false, kelas: "A" },
    { id: "MBR", nama: "S2 MBR", perSemester: false, kelas: "A" },
    { id: "S3", nama: "S3", perSemester: false, kelas: "A" },
  ];
  const SARJANA = ["S1", "IUP"], SEMUA = PROGRAM.map((p) => p.id);
  const LUAR = "luar";                    // kunci baris "dosen luar"
  const SIFAT = { W: "Wajib", PW: "Pilihan wajib", P: "Pilihan", U: "Universitas" };

  /* ------------------------------------------------------------ angka & isian */
  const des2 = (v) => Number(v || 0).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const ringkas = (v) => Number(v || 0).toLocaleString("id-ID", { maximumFractionDigits: 2 });
  const strip = (v) => (Math.abs(v || 0) < 1e-9 ? "–" : des2(v));
  const nilai = (v) => { if (!v) return 0; const [a, b] = String(v).split("/"); return Number(a) / Number(b || 1); };
  const tulis = (v) => (v ? String(v).replace(".", ",") : "");
  const bulat = (v) => Math.abs(v - Math.round(v)) < 1e-6;
  /** Isian yang diketik → { v: teks baku | null (kosong) } atau { galat }. Aturan sama dengan private.bm_isian di server. */
  function rapikan(mentah) {
    const v = String(mentah ?? "").replace(/\s/g, "").replace(/,/g, ".");
    if (!v) return { v: null };
    if (!/^\d{1,3}(\.\d{1,4})?(\/[1-9]\d{0,2})?$/.test(v)) return { galat: `Isian “${String(mentah).trim()}” tidak dikenali. Tulis 1, 0,5, atau pecahan pertemuan seperti 4/14.` };
    const n = nilai(v);
    if (!n) return { v: null };
    if (n > 20) return { galat: "Isian terlalu besar (maksimal 20)." };
    return { v };
  }

  /* ------------------------------------------------------------ semester & lembar */
  const labelSem = (k) => `${k.endsWith("-1") ? "Gasal" : "Genap"} ${k.slice(0, 4)}/${+k.slice(0, 4) + 1}`;
  const pasangan = (k) => k.slice(0, 4) + (k.endsWith("-1") ? "-2" : "-1");
  const semBerikut = (k) => (k.endsWith("-1") ? k.slice(0, 4) + "-2" : `${+k.slice(0, 4) + 1}-1`);
  const kunciLembar = (k) => (k.ke ? `${k.program}-${k.ke}` : k.program);
  const prog = (id) => PROGRAM.find((p) => p.id === id);
  function buatLembar(program, ke) {
    const p = prog(program);
    return { key: ke ? `${program}-${ke}` : program, program, ke, urut: ke ? ke * 10 + SEMUA.indexOf(program) : 1000 + SEMUA.indexOf(program),
      pendek: program === "S1" ? `Sem ${ke}` : program === "IUP" ? `IUP Sem ${ke}` : p.nama,
      judul: ke ? `${p.nama} · Semester ${ke}` : p.nama };
  }

  window.SipintasBebanMengajar = function (api) {
    const { h, toast, pesanError, dialog, q, SP } = api;
    const { kartuGrafik, grafikTumpukH, segmen, pilih, lebarIsi, namaBerkas, SERI } = api.eks;
    const WARNA = Object.fromEntries(PROGRAM.map((p, i) => [p.id, SERI[i]]));

    /* ============================================================ status tampilan */
    const st = Object.assign({ sem: "", tampilan: "matriks", lembar: "", hitung: SEMUA.slice(), urut: "beban" },
      (() => { try { return JSON.parse(sessionStorage.getItem("sipintas.bm") || "{}"); } catch (_) { return {}; } })());
    if (!Array.isArray(st.hitung) || !st.hitung.length) st.hitung = SEMUA.slice();
    const simpanSt = () => { try { sessionStorage.setItem("sipintas.bm", JSON.stringify(st)); } catch (_) { /* abaikan */ } };

    let D = null, akar = null, ubah = false, sel = null, ref = null, bar = null;
    let sunting = null;                                  // sel yang isiannya sedang diketik di bilah bawah: { k, o }
    const riwayat = [];                                  // perubahan sel untuk "Urungkan"
    const antre = new Map();                             // perubahan yang belum terkirim: "kelas|dosen" → { k, o, v }
    let tSimpan = 0, sedangSimpan = null, galatSimpan = "", tersimpan = null;
    window.addEventListener("beforeunload", (e) => { if (antre.size || sedangSimpan) { e.preventDefault(); e.returnValue = ""; } });

    /* ============================================================ data */
    async function ambil(kode) {
      const raw = await q(SP().rpc("bm_data", { p_semester: kode || null }));
      const isi = new Map(raw.kelas.map((k) => [k.id, new Map()]));
      raw.isi.forEach(([k, o, v]) => { if (isi.has(k)) isi.get(k).set(o, v); });
      D = { ...raw, isi, dosenMap: new Map(raw.dosen.map((d) => [d.id, d])) };
      st.sem = D.semester || ""; simpanSt();
    }
    async function muat(kode = st.sem) {
      const el = akar;
      el.replaceChildren(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: "Memuat matriks beban mengajar…" })));
      try { await ambil(kode); }
      catch (e) {
        const belum = /PGRST202|Could not find the function|schema cache/i.test(`${e && e.code} ${e && e.message}`);
        el.replaceChildren(h("div", { class: "notice " + (belum ? "warn" : "bad"), text: belum
          ? "Fitur ini belum aktif di database. Jalankan migrasi 20261230000300_beban_mengajar.sql di SQL Editor Supabase, lalu muat ulang."
          : "Matriks tidak dapat dimuat: " + pesanError(e) }),
          h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: () => muat(kode) } }));
        return;
      }
      if (el === akar) gambar();
    }
    /** Muat ulang setelah susunan matriks berubah, tanpa layar memuat. */
    async function segarkanData() { await ambil(D.semester); riwayat.length = 0; gambar(); }

    const semAktif = () => D.daftar.find((s) => s.kode === D.semester) || null;
    const terkunci = () => !!(semAktif() || {}).dikunci;
    const adaMatriks = (kode) => D.daftar.some((s) => s.kode === kode);
    const sksOf = (k) => Number(k.sks_khusus ?? k.sks ?? 0);
    const sifatOf = (k) => k.sifat_khusus || k.sifat || "";
    const isiSel = (k, o) => (o === LUAR ? k.luar : D.isi.get(k.id).get(o)) || null;
    const pengampu = (k) => { let n = nilai(k.luar); D.isi.get(k.id).forEach((v) => { n += nilai(v); }); return n; };
    const beban = (k, v) => { const n = pengampu(k); return n ? (k.n * nilai(v) * sksOf(k)) / n : 0; };
    const namaOf = (id) => (id === LUAR ? "Dosen luar" : (D.dosenMap.get(id) || {}).nama || "(tidak dikenal)");
    /** Kolom satu lembar: kelas MK yang sama berdampingan, urut menurut susunan lalu kode. */
    function kolomLembar(key, sem = D.semester) {
      const xs = D.kelas.filter((k) => k.semester === sem && kunciLembar(k) === key), u = new Map();
      xs.forEach((k) => u.set(k.mk_id, Math.min(u.get(k.mk_id) ?? 1e9, k.urutan)));
      return xs.sort((a, b) => u.get(a.mk_id) - u.get(b.mk_id) || a.kode.localeCompare(b.kode) || a.kelas.localeCompare(b.kelas, "id", { numeric: true }));
    }
    /** Semua lembar satu semester (yang lazim untuk Gasal/Genap + yang sudah berisi). */
    function daftarLembar(sem = D.semester) {
      const peta = new Map(), awal = sem.endsWith("-1") ? 1 : 2;
      const taruh = (l) => { if (!peta.has(l.key)) peta.set(l.key, l); };
      PROGRAM.forEach((p) => (p.perSemester ? [0, 2, 4, 6].forEach((x) => taruh(buatLembar(p.id, x + awal))) : taruh(buatLembar(p.id, null))));
      D.kelas.filter((k) => k.semester === sem).forEach((k) => taruh(buatLembar(k.program, k.ke)));
      return [...peta.values()].sort((a, b) => a.urut - b.urut).map((l) => ({ ...l, kolom: kolomLembar(l.key, sem) }));
    }
    /** Kelompokkan kolom per mata kuliah (untuk judul gabungan kelas A/B). */
    function perMk(kolom) {
      const out = [];
      kolom.forEach((k) => { const g = out[out.length - 1]; if (g && g.mk_id === k.mk_id) g.kelas.push(k); else out.push({ mk_id: k.mk_id, nama: k.nama, kode: k.kode, kelas: [k] }); });
      return out;
    }
    /** Beban semua dosen satu semester: Map id → { lembar, program, kelas, rinci }. Kunci "luar" = dosen luar. */
    function rekap(sem = D.semester) {
      const R = new Map();
      const tambah = (id, k, v, n) => {
        if (!R.has(id)) R.set(id, { lembar: {}, program: {}, kelas: {}, rinci: [] });
        const r = R.get(id), b = n ? (k.n * nilai(v) * sksOf(k)) / n : 0, key = kunciLembar(k);
        r.lembar[key] = (r.lembar[key] || 0) + b; r.program[k.program] = (r.program[k.program] || 0) + b;
        r.kelas[k.program] = (r.kelas[k.program] || 0) + k.n * nilai(v); r.rinci.push({ k, v, n, b });
      };
      D.kelas.filter((k) => k.semester === sem).forEach((k) => {
        const n = pengampu(k);
        D.isi.get(k.id).forEach((v, o) => tambah(o, k, v, n));
        if (k.luar) tambah(LUAR, k, k.luar, n);
      });
      return R;
    }
    const jumlah = (obj, daftar) => daftar.reduce((a, p) => a + ((obj || {})[p] || 0), 0);

    /* ============================================================ simpan otomatis */
    function jadwalSimpan() { clearTimeout(tSimpan); tSimpan = setTimeout(simpan, 600); statusSimpan(); }
    async function simpan() {
      clearTimeout(tSimpan);
      if (sedangSimpan) return sedangSimpan.then(() => (antre.size && !galatSimpan ? simpan() : undefined));
      if (!antre.size) return;
      const kirim = [...antre.entries()], sem = D.semester;
      antre.clear(); galatSimpan = "";
      sedangSimpan = (async () => {
        try {
          await q(SP().rpc("bm_simpan_isi", { p_semester: sem, p_baris: kirim.map(([, x]) => ({ k: x.k, o: x.o === LUAR ? null : x.o, v: x.v })) }));
          tersimpan = new Date();
        } catch (e) {
          kirim.forEach(([key, x]) => { if (!antre.has(key)) antre.set(key, x); });   // kembalikan yang belum ditimpa isian lebih baru
          galatSimpan = pesanError(e);
          if (!bar || !document.body.contains(bar.el)) toast("Perubahan matriks belum tersimpan: " + galatSimpan, "bad");
        }
      })();
      statusSimpan();
      await sedangSimpan; sedangSimpan = null; statusSimpan();
      if (antre.size && !galatSimpan) jadwalSimpan();
    }
    /** Pastikan semua perubahan sel sudah tersimpan sebelum tindakan lain. Kembalian false = gagal. */
    async function tuntaskan() {
      while (antre.size || sedangSimpan) { await simpan(); if (galatSimpan) { toast("Perubahan terakhir belum tersimpan: " + galatSimpan, "bad"); return false; } }
      return true;
    }
    function statusSimpan() {
      if (!bar) return;
      const jam = tersimpan && tersimpan.toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" });
      const teks = galatSimpan ? "Belum tersimpan: " + galatSimpan : antre.size || sedangSimpan ? "Menyimpan…" : jam ? `Tersimpan ${jam}` : "Tersimpan otomatis";
      bar.status.replaceChildren(h("span", { class: galatSimpan ? "bad-text" : "muted", text: teks }),
        ...(galatSimpan ? [h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Coba lagi", on: { click: simpan } }),
          h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Buang & muat ulang", on: { click: () => { antre.clear(); galatSimpan = ""; muat(D.semester); } } })] : []));
      bar.urung.disabled = !riwayat.length;
    }
    /** Ubah satu sel (o = id dosen atau "luar"). Kembalian false bila isian tidak dikenali. */
    function terapkan(k, o, mentah, urung = false) {
      const r = rapikan(mentah);
      if (r.galat) { toast(r.galat, "bad"); return false; }
      const lama = isiSel(k, o);
      if (lama === r.v) return true;
      if (o === LUAR) k.luar = r.v; else if (r.v) D.isi.get(k.id).set(o, r.v); else D.isi.get(k.id).delete(o);
      if (!urung) { riwayat.push({ k: k.id, o, lama }); if (riwayat.length > 200) riwayat.shift(); }
      antre.set(`${k.id}|${o}`, { k: k.id, o, v: r.v });
      jadwalSimpan(); segarkan(); infoBar();
      return true;
    }
    function urungkan() {
      const x = riwayat.pop(); if (!x) return;
      const k = D.kelas.find((y) => y.id === x.k); if (!k) return;
      if (kunciLembar(k) !== st.lembar) { st.lembar = kunciLembar(k); simpanSt(); gambar(); }
      terapkan(k, x.o, x.lama || "", true); pilihSel(k.id, x.o, true);
    }

    /* ============================================================ kerangka */
    function tampil() {
      akar = h("div", { class: "bm" });
      if (D) gambar(); else muat();
      return akar;
    }
    function gambar() {
      if (!D.semester) { akar.replaceChildren(kosongSemua()); return; }
      if (terkunci()) ubah = false;
      ref = null; bar = null; sunting = null;
      const catatan = (semAktif() || {}).catatan;
      const isi = st.tampilan === "rekap" ? tampilRekap() : st.tampilan === "setahun" ? tampilSetahun() : tampilMatriks();
      akar.replaceChildren(bilah(), ...(catatan ? [h("p", { class: "bm-catatan small" }, h("b", { text: "Catatan: " }), catatan)] : []), isi);
      if (ref) { segarkan(); ukur(); }
      infoBar(); statusSimpan();
    }
    const btn = (teks, kelas, klik, lain) => h("button", { class: "btn " + kelas, type: "button", text: teks, on: { click: klik }, ...(lain || {}) });
    function kosongSemua() {
      return h("div", { class: "empty" }, h("h3", { text: "Belum ada matriks beban mengajar" }),
        h("p", { class: "muted bm-jarak", text: "Buat matriks untuk satu semester, lalu tambahkan mata kuliah dari SIPORTO." }),
        btn("Buat matriks semester", "btn-primary", () => dialogSemesterBaru()));
    }
    function bilah() {
      const ganti = async (v) => { if (await tuntaskan()) { ubah = false; sel = null; riwayat.length = 0; muat(v); } else gambar(); };
      const lihat = async (v) => { st.tampilan = v; simpanSt(); sel = null; gambar(); };
      return h("div", { class: "toolbar eks-filter bm-bilah" },
        pilih(D.semester, D.daftar.map((s) => [s.kode, s.label + (s.dikunci ? " (dikunci)" : "")]), ganti, "Semester"),
        segmen(st.tampilan, [["matriks", "Matriks"], ["rekap", "Rekap per dosen"], ["setahun", "Setahun"]], lihat, "Tampilan"),
        h("div", { class: "actions bm-aksi" },
          btn("Semester baru", "btn-ghost btn-sm", () => dialogSemesterBaru()),
          btn("Pengaturan", "btn-ghost btn-sm", dialogPengaturan),
          btn("Unduh Excel", "btn-outline btn-sm", unduhExcel, { title: "Semua lembar, rekap, dan rumusnya" }),
          st.tampilan !== "matriks" ? null
            : terkunci() ? h("span", { class: "badge dim", title: "Buka kunci lewat Pengaturan", text: "Dikunci" })
              : ubah ? btn("Selesai mengubah", "btn-primary btn-sm", selesaiUbah) : btn("Ubah matriks", "btn-primary btn-sm", () => { ubah = true; sel = null; gambar(); })));
    }
    async function selesaiUbah() { if (await tuntaskan()) { ubah = false; sel = null; gambar(); } }

    /* ============================================================ 1. MATRIKS */
    /** Baris matriks. Saat melihat: dosen tugas belajar & purna tugas hanya tampil bila punya isian semester ini. */
    function barisMatriks() {
      const punya = new Set();
      D.kelas.forEach((k) => { if (k.semester === D.semester) D.isi.get(k.id).forEach((_, o) => punya.add(o)); });
      const tampak = D.dosen.filter((d) => ubah || d.status === "Aktif" || punya.has(d.id));
      const tetap = tampak.filter((d) => d.status !== "Pensiun").map((d, i) => ({ ...d, no: i + 1 }));
      return { tetap, purna: tampak.filter((d) => d.status === "Pensiun") };
    }
    const labelKelas = (g, k) => (g.kelas.length > 1 || !["A", "IUP"].includes(k.kelas) ? k.kelas : "");

    function tampilMatriks() {
      const semua = daftarLembar(), tampak = ubah ? semua : semua.filter((l) => l.kolom.length);
      if (!tampak.length) return h("div", { class: "empty" }, h("h3", { text: `Matriks ${labelSem(D.semester)} masih kosong` }),
        h("p", { class: "muted bm-jarak", text: terkunci() ? "Semester ini dikunci." : "Tambahkan mata kuliah dari SIPORTO, lalu isi pembagian dosennya." }),
        terkunci() ? null : btn("Ubah matriks", "btn-primary", () => { ubah = true; gambar(); }));
      if (!tampak.some((l) => l.key === st.lembar)) st.lembar = tampak[0].key;
      const l = tampak.find((x) => x.key === st.lembar);
      const pil = h("div", { class: "chips bm-lembar", role: "tablist", "aria-label": "Lembar matriks" }, tampak.map((x) =>
        h("button", { type: "button", role: "tab", class: "chip" + (x === l ? " active" : "") + (x.kolom.length ? "" : " bm-kosong"), "aria-selected": String(x === l), title: x.judul, "aria-label": `${x.judul}, ${x.kolom.length} kelas`,
          on: { click: () => { st.lembar = x.key; simpanSt(); sel = null; gambar(); } } }, x.pendek, h("span", { class: "count", text: x.kolom.length }))));
      const g = perMk(l.kolom);
      const kepala = h("div", { class: "eks-card-head" },
        h("div", null, h("h3", { text: l.judul }), h("p", { class: "muted small", text: l.kolom.length
          ? `${g.length} mata kuliah · ${l.kolom.length} kelas · ${ringkas(l.kolom.reduce((a, k) => a + k.n * sksOf(k), 0))} SKS` : "Belum ada mata kuliah di lembar ini." })),
        ubah ? h("div", { class: "actions" }, btn("Tambah mata kuliah", "btn-outline btn-sm", () => dialogTambah(l))) : null);
      const kartu = h("section", { class: "card eks-card bm-kartu", "aria-label": l.judul }, kepala,
        l.kolom.length ? tabelMatriks(l, g) : null,
        l.kolom.length ? h("p", { class: "muted small eks-cat", text: "1 = mengampu penuh. Pecahan = sebagian pertemuan (4/14 = 4 dari 14 pertemuan). Beban = jumlah kelas × isian × SKS ÷ jumlah pengampu. Klik nama dosen untuk rinciannya." }) : null);
      if (ubah) bar = buatBar();
      return h("div", null, pil, kartu, bar ? bar.el : null, kartuPeriksa());
    }

    function tabelMatriks(l, g) {
      const { tetap, purna } = barisMatriks(), kolom = l.kolom, adaLabel = g.some((x) => x.kelas.some((k) => labelKelas(x, k)));
      ref = { kolom, baris: [], sel: new Map(), pengampu: new Map(), dosenKelas: new Map(), dosenBeban: new Map() };
      const kelasAkhir = new Set(g.map((x) => x.kelas[x.kelas.length - 1].id));       // garis pemisah antar mata kuliah
      const tepi = (k) => (kelasAkhir.has(k.id) ? " bm-tepi" : "");
      const sisa = () => [h("td", { class: "bm-hasil" }), h("td", { class: "bm-hasil bm-hasil-sks" })];
      const barisKepala = [
        h("tr", { class: "bm-r-nama" }, h("th", { class: "bm-nama", scope: "col", text: "Nama dosen" }),
          g.map((x) => h("th", { class: "bm-mk bm-tepi", scope: "colgroup", colspan: x.kelas.length, dataset: { ks: x.kelas.map((k) => k.id).join(" ") } },
            ubah ? h("button", { type: "button", class: "bm-mk-btn", title: `Atur ${x.nama} (${x.kode}): SKS, jumlah kelas, dosen luar`, on: { click: () => dialogMk(l, x) } }, h("span", { class: "bm-tegak", text: x.nama }))
              : h("span", { class: "bm-tegak", title: `${x.nama} · ${x.kode}`, text: x.nama }))),
          h("th", { class: "bm-hasil", scope: "col" }, h("span", { class: "bm-tegak", text: "Jumlah kelas" })), h("th", { class: "bm-hasil bm-hasil-sks", scope: "col" }, h("span", { class: "bm-tegak", text: "Beban mengajar (SKS)" }))),
        adaLabel ? h("tr", { class: "bm-r-kelas" }, h("th", { class: "bm-nama", scope: "row", text: "Kelas" }), g.flatMap((x) => x.kelas.map((k) => h("td", { class: tepi(k), dataset: { k: k.id, mk: x.mk_id, f: "Label kelas " + k.kelas }, text: labelKelas(x, k) }))), sisa()) : null,
        h("tr", { class: "bm-r-sifat" }, h("th", { class: "bm-nama", scope: "row", text: "Sifat" }), g.map((x) => h("td", { class: "bm-tepi", colspan: x.kelas.length, dataset: { mk: x.mk_id, f: "Sifat" }, title: SIFAT[sifatOf(x.kelas[0])] || "Belum diisi di SIPORTO", text: sifatOf(x.kelas[0]) || "–" })), sisa()),
        h("tr", { class: "bm-r-sks" }, h("th", { class: "bm-nama", scope: "row", text: "SKS" }), g.map((x) => { const k = x.kelas[0], beda = k.sks_khusus != null;
          return h("td", { class: "bm-tepi" + (beda ? " bm-beda" : ""), colspan: x.kelas.length, dataset: { mk: x.mk_id, f: "SKS" }, title: beda ? `Di SIPORTO ${k.sks ?? "belum diisi"} SKS` : null, text: ringkas(sksOf(k)) + (beda ? "*" : "") }); }), sisa()),
        h("tr", { class: "bm-r-n" }, h("th", { class: "bm-nama", scope: "row", text: "Jumlah kelas" }), kolom.map((k) => h("td", { class: tepi(k), dataset: { k: k.id, mk: k.mk_id, f: "Jumlah kelas " + k.kelas }, text: k.n })), sisa()),
        h("tr", { class: "bm-r-pengampu" }, h("th", { class: "bm-nama", scope: "row", text: "Jumlah pengampu" }), kolom.map((k) => { const td = h("td", { class: tepi(k), dataset: { k: k.id } }); ref.pengampu.set(k.id, td); return td; }), sisa()),
      ];
      const buatBaris = (d, kelas = "") => {
        ref.baris.push(d.id);
        const tdK = h("td", { class: "bm-hasil" }), tdB = h("td", { class: "bm-hasil bm-hasil-sks" });
        ref.dosenKelas.set(d.id, tdK); ref.dosenBeban.set(d.id, tdB);
        return h("tr", { class: kelas },
          h("th", { class: "bm-nama", scope: "row" }, h("span", { class: "bm-no", text: d.no || "" }),
            d.id === LUAR ? h("span", { class: "bm-dosen", title: "Permintaan dosen dari luar departemen (baris tanpa nama di Excel)", text: "Dosen luar" })
              : h("button", { type: "button", class: "bm-dosen", title: `${d.gelar} — lihat rincian`, on: { click: () => dialogRincian(d.id) } }, d.nama),
            d.status && !["Aktif", "Pensiun"].includes(d.status) ? h("span", { class: "bm-tag", title: `Status di Pengguna & Akses: ${d.status}`, text: d.status === "Tugas Belajar" ? "TB" : d.status }) : null),
          kolom.map((k) => { const td = h("td", { class: "bm-sel" + tepi(k), dataset: { k: k.id, o: d.id }, tabindex: ubah ? -1 : null }); ref.sel.set(`${k.id}|${d.id}`, td); return td; }), tdK, tdB);
      };
      const kaki = { kelas: h("td", { class: "bm-hasil" }), beban: h("td", { class: "bm-hasil bm-hasil-sks" }) };
      ref.kaki = kaki;
      const tabel = h("table", { class: "bm-tabel" + (ubah ? " bm-ubah" : "") },
        h("thead", null, barisKepala),
        h("tbody", null, tetap.map((d) => buatBaris(d)),
          purna.length ? h("tr", { class: "bm-seksi" }, h("th", { colspan: kolom.length + 3, scope: "colgroup" }, h("span", { text: "Purna tugas yang diperbantukan" }))) : null,
          purna.map((d) => buatBaris(d, "bm-purna")), buatBaris({ id: LUAR }, "bm-luar")),
        h("tfoot", null, h("tr", null, h("th", { class: "bm-nama", scope: "row", text: "Jumlah" }), h("td", { colspan: kolom.length }), kaki.kelas, kaki.beban)));
      ref.tabel = tabel;
      ref.gulir = h("div", { class: "bm-gulir" }, tabel);
      sorotKolom(tabel);
      if (ubah) {
        tabel.addEventListener("click", klikSel); tabel.addEventListener("keydown", tombolSel);
        tabel.addEventListener("click", (e) => { const td = e.target.closest("td[data-mk]"); if (td) dialogMk(l, g.find((x) => x.mk_id === td.dataset.mk), td.dataset.f); });
      }
      return ref.gulir;
    }

    /** Perbarui isi sel dan hasil hitung tanpa membangun ulang tabel. */
    function segarkan() {
      if (!ref) return;
      const jml = new Map(ref.baris.map((o) => [o, [0, 0]]));
      ref.kolom.forEach((k) => {
        const n = pengampu(k), tdP = ref.pengampu.get(k.id);
        tdP.textContent = ringkas(n);
        tdP.classList.toggle("bm-nol", !n); tdP.classList.toggle("bm-ganjil", !!n && !bulat(n));
        tdP.title = !n ? "Belum ada pengampu" : !bulat(n) ? "Jumlah pecahan tidak bulat. Periksa pembagian pertemuannya." : "";
        ref.baris.forEach((o) => {
          const v = isiSel(k, o), td = ref.sel.get(`${k.id}|${o}`), b = v ? (k.n * nilai(v) * sksOf(k)) / n : 0;
          if (td.textContent !== tulis(v)) td.textContent = tulis(v);
          td.classList.toggle("bm-isi", !!v); td.classList.toggle("bm-pecah", !!v && v !== "1");
          td.classList.toggle("bm-pilih", !!sel && sel.k === k.id && sel.o === o);
          const siapa = `${namaOf(o)}, ${k.nama} kelas ${k.kelas}`;
          td.setAttribute("aria-label", `${siapa}: ${v ? tulis(v) : "kosong"}`);
          td.title = v ? `${namaOf(o)} · ${k.nama} ${k.kelas}\n${rumus(k, v, n)}${o === LUAR && k.luar_dari ? "\nAsal: " + k.luar_dari : ""}` : ubah ? "" : `${namaOf(o)} · ${k.nama} ${k.kelas}`;
          if (v) { const j = jml.get(o); j[0] += k.n * nilai(v); j[1] += b; }
        });
      });
      let a = 0, c = 0;
      jml.forEach(([kls, sks], o) => { ref.dosenKelas.get(o).textContent = kls ? ringkas(kls) : "–"; ref.dosenBeban.get(o).textContent = strip(sks); a += kls; c += sks; });
      ref.kaki.kelas.textContent = ringkas(a); ref.kaki.beban.textContent = des2(c);
      if (ubah) {   // satu sel saja yang masuk urutan Tab
        ref.sel.forEach((td) => { if (td.tabIndex !== -1) td.tabIndex = -1; });
        const td = (sel && ref.sel.get(`${sel.k}|${sel.o}`)) || ref.sel.values().next().value;
        if (td) td.tabIndex = 0;
      }
    }
    const rumus = (k, v, n = pengampu(k)) => `${k.n} kelas × ${tulis(v)} × ${ringkas(sksOf(k))} SKS ÷ ${ringkas(n)} pengampu = ${des2(beban(k, v))} SKS`;

    /** Tabel muat di layar → judul MK menempel di atas saat digulir; tidak muat → gulir ke samping, kolom nama menempel. */
    function ukur() {
      const r = ref;
      const cek = () => { if (r.gulir.clientWidth) r.gulir.classList.toggle("bm-lebar", r.tabel.offsetWidth > r.gulir.clientWidth + 1); };
      requestAnimationFrame(cek);
      if (window.ResizeObserver) { const ro = new ResizeObserver(() => { if (document.body.contains(r.gulir)) cek(); else ro.disconnect(); }); ro.observe(r.gulir.parentElement); }
    }
    function sorotKolom(tabel) {
      let kini = "";
      const set = (id) => {
        if (id === kini) return; kini = id;
        tabel.querySelectorAll(".bm-sorot").forEach((x) => x.classList.remove("bm-sorot"));
        if (!id) return;
        tabel.querySelectorAll(`[data-k="${id}"]`).forEach((x) => x.classList.add("bm-sorot"));
        tabel.querySelectorAll("[data-ks]").forEach((x) => { if (x.dataset.ks.split(" ").includes(id)) x.classList.add("bm-sorot"); });
      };
      tabel.addEventListener("pointerover", (e) => { const td = e.target.closest("[data-k]"); set(td ? td.dataset.k : ""); });
      tabel.addEventListener("pointerleave", () => set(""));
    }

    /* ---------------------------------------------------- mengubah sel */
    const kelasOf = (id) => D.kelas.find((k) => k.id === id);
    function pilihSel(k, o, fokus) {
      sel = { k, o }; segarkan(); infoBar();
      const td = ref && ref.sel.get(`${k}|${o}`);
      if (td && fokus) { td.focus({ preventScroll: true }); td.scrollIntoView({ block: "nearest", inline: "nearest" }); }
    }
    function klikSel(e) {
      const td = e.target.closest("td.bm-sel"); if (!td) return;
      const { k: id, o } = td.dataset, k = kelasOf(id), v = isiSel(k, o);
      pilihSel(id, o, true);
      if (v && v !== "1") { bar.isian.focus(); bar.isian.select(); return; }   // pecahan tidak terhapus karena salah klik
      terapkan(k, o, v ? "" : "1");
    }
    function tombolSel(e) {
      const td = e.target.closest("td.bm-sel"); if (!td) return;
      const { k: id, o } = td.dataset, k = kelasOf(id);
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "z") { e.preventDefault(); return urungkan(); }
      if (e.ctrlKey || e.metaKey || e.altKey) return;
      const geser = { ArrowRight: [1, 0], ArrowLeft: [-1, 0], ArrowDown: [0, 1], ArrowUp: [0, -1] }[e.key];
      if (geser) {
        e.preventDefault();
        const x = ref.kolom.findIndex((y) => y.id === id) + geser[0], y = ref.baris.indexOf(o) + geser[1];
        if (ref.kolom[x] && ref.baris[y]) pilihSel(ref.kolom[x].id, ref.baris[y], true);
      } else if (e.key === " ") { e.preventDefault(); pilihSel(id, o, true); terapkan(k, o, isiSel(k, o) ? "" : "1"); }
      else if (e.key === "Delete" || e.key === "Backspace") { e.preventDefault(); pilihSel(id, o, true); terapkan(k, o, ""); }
      else if (e.key === "Enter" || e.key === "F2") { e.preventDefault(); pilihSel(id, o); bar.isian.focus(); bar.isian.select(); }
      else if (/^\d$/.test(e.key)) { e.preventDefault(); pilihSel(id, o); bar.isian.focus(); bar.isian.value = e.key; sunting = { k: id, o }; }
    }
    /** Bilah bawah mode ubah: sel terpilih + rumusnya, isian, urungkan, status simpan. */
    function buatBar() {
      const info = h("div", { class: "bm-bar-info" });
      const isian = h("input", { class: "input bm-isian", type: "text", inputmode: "text", autocomplete: "off", placeholder: "1 atau 4/14", "aria-label": "Isian sel terpilih", disabled: true });
      const pakai = () => {   // terapkan ketikan ke sel yang disunting; false = isian ditolak
        const x = sunting; if (!x) return true;
        const k = kelasOf(x.k), teks = isian.value;
        if (!k) { sunting = null; return true; }
        if (rapikan(teks).galat) { terapkan(k, x.o, teks); return false; }
        sunting = null; return terapkan(k, x.o, teks);
      };
      isian.addEventListener("input", () => { if (sel) sunting = { ...sel }; });
      isian.addEventListener("keydown", (e) => {
        if (!sel) return;
        if (e.key === "Enter") { e.preventDefault(); if (!pakai()) return isian.select(); pilihSel(sel.k, ref.baris[ref.baris.indexOf(sel.o) + 1] || sel.o, true); }
        else if (e.key === "Escape") { e.preventDefault(); sunting = null; pilihSel(sel.k, sel.o, true); }
      });
      isian.addEventListener("blur", () => { if (!pakai()) { sunting = null; infoBar(); } });
      const urung = btn("Urungkan", "btn-ghost btn-sm", urungkan, { title: "Batalkan perubahan sel terakhir (Ctrl+Z)" });
      const status = h("span", { class: "small bm-status", role: "status" });
      const el = h("div", { class: "sticky-aksi bm-bar" }, info, isian, h("div", { class: "actions bm-bar-kanan" }, status, urung, btn("Selesai", "btn-primary btn-sm", selesaiUbah)));
      return { el, info, isian, urung, status };
    }
    function infoBar() {
      if (!bar) return;
      const k = sel && kelasOf(sel.k);
      bar.isian.disabled = !k;
      if (!k) {
        bar.isian.value = "";
        bar.info.replaceChildren(h("span", { class: "small", text: "Klik sel untuk memberi atau menghapus angka 1. Untuk sebagian pertemuan, pilih sel lalu ketik pecahannya, misalnya 4/14. Klik nama mata kuliah, SKS, atau jumlah kelas untuk mengubahnya." }));
        return;
      }
      const v = isiSel(k, sel.o);
      if (!sunting) bar.isian.value = tulis(v);
      bar.info.replaceChildren(h("b", { text: `${namaOf(sel.o)} · ${k.nama} ${k.kelas}` }), h("span", { class: "small muted", text: v ? rumus(k, v) : "kosong" }));
    }

    /* ============================================================ 2. REKAP PER DOSEN */
    const pilUrut = (ubahUrut) => pilih(st.urut, [["beban", "Urut: beban tertinggi"], ["excel", "Urut: seperti di Excel"], ["nama", "Urut: nama"]], (v) => { st.urut = v; simpanSt(); ubahUrut(); }, "Urutkan");
    const aktifOnly = (d) => d.status !== "Pensiun";
    function urutkanDosen(xs, nilaiOf) {
      if (st.urut === "beban") return xs.slice().sort((a, b) => nilaiOf(b) - nilaiOf(a));
      if (st.urut === "nama") return xs.slice().sort((a, b) => a.nama.localeCompare(b.nama, "id"));
      return xs;   // urutan dari server = masa kerja, sama dengan Excel
    }
    function tampilRekap() {
      const R = rekap(), P = PROGRAM.filter((p) => st.hitung.includes(p.id)), dipakai = P.map((p) => p.id);
      const tot = (id) => jumlah((R.get(id) || {}).program, dipakai);
      const kls = (id) => jumlah((R.get(id) || {}).kelas, dipakai);
      const tetap = D.dosen.filter((d) => aktifOnly(d) && (d.status === "Aktif" || tot(d.id) > 0));
      const sembunyi = D.dosen.filter((d) => aktifOnly(d) && d.status !== "Aktif" && !tot(d.id));
      const purna = D.dosen.filter((d) => !aktifOnly(d) && tot(d.id) > 0);
      const urut = urutkanDosen(tetap, (d) => tot(d.id));
      const totTetap = tetap.reduce((a, d) => a + tot(d.id), 0), totPurna = purna.reduce((a, d) => a + tot(d.id), 0), totLuar = tot(LUAR);
      const nAktif = D.dosen.filter((d) => d.status === "Aktif").length, s = semAktif(), normal = nAktif * Number(s.sks_normal);
      const maks = tetap.reduce((m, d) => (!m || tot(d.id) > tot(m.id) ? d : m), null), min = tetap.reduce((m, d) => (!m || tot(d.id) < tot(m.id) ? d : m), null);
      const ket = dipakai.length === SEMUA.length ? "semua prodi" : P.map((p) => p.nama).join(", ");

      const chip = h("div", { class: "eks-chips", role: "group", "aria-label": "Program yang dihitung" }, h("span", { class: "muted small", text: "Hitung:" }), PROGRAM.map((p) => {
        const on = st.hitung.includes(p.id);
        return h("button", { type: "button", class: "eks-chip" + (on ? " on" : ""), "aria-pressed": String(on), title: on ? "Klik untuk tidak menghitung" : "Klik untuk menghitung", on: { click: () => {
          const baru = on ? st.hitung.filter((x) => x !== p.id) : SEMUA.filter((x) => x === p.id || st.hitung.includes(x));
          if (!baru.length) return toast("Pilih minimal satu program.", "bad");
          st.hitung = baru; simpanSt(); gambar();
        } } }, h("i", { style: { background: on ? WARNA[p.id] : "transparent", borderColor: WARNA[p.id] } }), p.nama);
      }));
      const filter = h("div", { class: "toolbar eks-filter" }, chip, pilUrut(gambar));
      const ubin = (nilaiT, label, kecil, kelas = "") => h("div", { class: "stat " + kelas }, h("b", { text: nilaiT }), h("span", { text: label }), kecil ? h("small", { class: "eks-delta", text: kecil }) : null);
      const lebih = totTetap - normal;
      const stats = h("div", { class: "stats eks-stats" },
        ubin(des2(tetap.length ? totTetap / tetap.length : 0), "SKS rata-rata per dosen", `${tetap.length} dosen tetap`),
        ubin(des2(maks ? tot(maks.id) : 0), "SKS tertinggi", maks ? maks.nama : "", "warn"),
        ubin(des2(min ? tot(min.id) : 0), "SKS terendah", min ? min.nama : ""),
        ubin(des2(totTetap), "SKS total dosen tetap", `purna tugas ${des2(totPurna)} · dosen luar ${des2(totLuar)}`),
        ubin((lebih > 0 ? "+" : lebih < 0 ? "−" : "") + des2(Math.abs(lebih)), lebih >= 0 ? "SKS di atas beban normal" : "SKS di bawah beban normal", `normal ${nAktif} dosen aktif × ${ringkas(s.sks_normal)} = ${ringkas(normal)} SKS`));

      const kode = (d) => `${d.nama}${d.kode ? ` (${d.kode})` : ""}`;
      const brs = urut.filter((d) => tot(d.id) > 0).map((d) => ({ id: d.id, label: kode(d), judul: d.gelar, nilai: P.map((p) => R.get(d.id).program[p.id] || 0), total: tot(d.id) }));
      const seri = P.map((p) => ({ nama: p.nama, warna: WARNA[p.id] }));
      const kartu = brs.length ? kartuGrafik({
        id: "mengajar", judul: "Beban mengajar per dosen", sub: `${s.label} · ${ket} · SKS; klik batang untuk rincian`,
        gambar: grafikTumpukH({ baris: brs, seri, lebar: lebarIsi(), onKlik: (x) => dialogRincian(x.id), aria: "Beban mengajar per dosen dalam SKS", fmt: des2, satuan: "SKS", tik: 6,
          garis: Number(s.sks_normal) ? { nilai: Number(s.sks_normal), label: `Normal ${ringkas(s.sks_normal)} SKS` } : null }),
        legend: seri.map((x) => ({ label: x.nama, warna: x.warna })),
        png: () => ({ judul: "Beban mengajar per dosen (SKS)", sub: `${s.label} · ${ket}`, nama: namaBerkas(`Beban mengajar ${s.label.replace("/", "-")}`) }),
      }) : h("div", { class: "notice info", text: `Belum ada pembagian dosen di ${s.label}.` });

      return h("div", null, filter, stats, kartu, tabelRekap({ R, urut, purna, sembunyi, dipakai, tot, kls }), kartuPeriksa());
    }
    function tabelRekap({ R, urut, purna, sembunyi, dipakai, tot, kls }) {
      const lb = daftarLembar().filter((l) => l.kolom.length), grup = PROGRAM.map((p) => ({ p, l: lb.filter((x) => x.program === p.id) })).filter((g) => g.l.length);
      const kol = grup.flatMap((g) => g.l), redup = (l) => (dipakai.includes(l.program) ? "" : " bm-redup");
      const adaSarjana = grup.filter((g) => SARJANA.includes(g.p.id)).length > 1;
      const sar = (id) => jumlah((R.get(id) || {}).program, SARJANA.filter((x) => dipakai.includes(x)));
      const sel1 = (v, kelas = "") => h("td", { class: "num" + kelas + (v ? "" : " bm-nihil"), text: strip(v) });
      const baris = (d, no, kelas = "") => h("tr", { class: (d.id === LUAR ? "" : "click ") + kelas, tabindex: d.id === LUAR ? null : 0,
        on: d.id === LUAR ? {} : { click: () => dialogRincian(d.id), keydown: (e) => e.key === "Enter" && dialogRincian(d.id) } },
        h("td", { class: "num bm-nomor", text: no || "" }),
        h("td", { class: "bm-kol-nama", title: d.gelar || null }, h("b", { text: d.nama }), d.kode ? h("span", { class: "muted small", text: " " + d.kode }) : null,
          d.status && !["Aktif", "Pensiun"].includes(d.status) ? h("span", { class: "bm-tag", title: `Status di Pengguna & Akses: ${d.status}`, text: d.status === "Tugas Belajar" ? "TB" : d.status }) : null),
        kol.map((l) => sel1((R.get(d.id) || { lembar: {} }).lembar[l.key] || 0, redup(l))),
        adaSarjana ? sel1(sar(d.id), " bm-sub") : null, h("td", { class: "num bm-sub", text: kls(d.id) ? ringkas(kls(d.id)) : "–" }), h("td", { class: "num bm-total", text: strip(tot(d.id)) }));
      const jml = (xs, judul, kelas = "") => h("tr", { class: kelas }, h("td"), h("td", { text: judul }),
        kol.map((l) => h("td", { class: "num" + redup(l), text: strip(xs.reduce((a, id) => a + ((R.get(id) || { lembar: {} }).lembar[l.key] || 0), 0)) })),
        adaSarjana ? h("td", { class: "num", text: strip(xs.reduce((a, id) => a + sar(id), 0)) }) : null,
        h("td", { class: "num", text: ringkas(xs.reduce((a, id) => a + kls(id), 0)) }), h("td", { class: "num bm-total", text: strip(xs.reduce((a, id) => a + tot(id), 0)) }));
      const idT = urut.map((d) => d.id), idP = purna.map((d) => d.id), n = kol.length + (adaSarjana ? 5 : 4);
      return h("section", { class: "card eks-card" },
        h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: "Rekap gabungan" }), h("p", { class: "muted small", text: `${semAktif().label} · beban dalam SKS per lembar; klik baris untuk rincian` }))),
        h("div", { class: "table-wrap" }, h("table", { class: "data eks-data bm-rekap" },
          h("thead", null,
            h("tr", null, h("th", { rowspan: 2, class: "num", text: "No" }), h("th", { rowspan: 2, text: "Dosen" }),
              grup.map((g) => (g.p.perSemester ? h("th", { colspan: g.l.length, class: "bm-grup" + redup(g.l[0]), text: g.p.nama }) : h("th", { rowspan: 2, class: "num bm-grup" + redup(g.l[0]), text: g.p.nama }))),
              adaSarjana ? h("th", { rowspan: 2, class: "num bm-grup", text: "Sarjana" }) : null, h("th", { rowspan: 2, class: "num bm-grup", text: "Kelas" }), h("th", { rowspan: 2, class: "num bm-grup", text: "Total SKS" })),
            h("tr", null, grup.filter((g) => g.p.perSemester).flatMap((g) => g.l.map((l) => h("th", { class: "num" + redup(l), text: `Sem ${l.ke}` }))))),
          h("tbody", null, urut.map((d, i) => baris(d, i + 1)), jml(idT, "Jumlah dosen tetap", "bm-jml"),
            purna.length ? h("tr", { class: "bm-seksi" }, h("td", { colspan: n, text: "Purna tugas yang diperbantukan" })) : null, purna.map((d) => baris(d)),
            baris({ id: LUAR, nama: "Dosen luar" }, "", "bm-luar"), jml([...idT, ...idP, LUAR], "Jumlah seluruhnya", "bm-jml")))),
        sembunyi.length ? h("p", { class: "muted small eks-cat", text: `Tidak ditampilkan karena tanpa beban: ${sembunyi.map((d) => `${d.nama} (${d.status})`).join(", ")}.` }) : null);
    }

    /* ------------------------------------------------------------ yang perlu diperiksa */
    function periksa() {
      const kls = D.kelas.filter((k) => k.semester === D.semester), lembar = (k) => buatLembar(k.program, k.ke).pendek, out = [];
      const nm = (k) => `${k.nama} ${k.kelas} (${lembar(k)})`, sekali = (xs) => { const s = new Set(); return xs.filter((k) => { const x = kunciLembar(k) + k.mk_id; return s.has(x) ? false : s.add(x); }); };
      const taruh = (judul, xs, teks, aksi) => { if (xs.length) out.push({ judul, xs, teks, aksi }); };
      taruh("Belum ada pengampu", kls.filter((k) => !pengampu(k)), nm);
      taruh("Jumlah pengampu tidak bulat, periksa pecahan pertemuannya", kls.filter((k) => pengampu(k) && !bulat(pengampu(k))), (k) => `${nm(k)}: ${ringkas(pengampu(k))}`);
      taruh("SKS berbeda dengan SIPORTO", sekali(kls.filter((k) => k.sks_khusus != null)), (k) => `${k.nama} (${lembar(k)}): ${ringkas(k.sks_khusus)} di sini, ${k.sks ?? "kosong"} di SIPORTO`,
        terkunci() ? null : ["Ikuti SIPORTO", async (k) => { await q(SP().rpc("bm_ubah_kelas", { p_id: k.id, p: { sks: "" } })); }]);
      taruh("SKS belum diisi di SIPORTO", sekali(kls.filter((k) => !sksOf(k))), (k) => `${k.nama} (${lembar(k)})`);
      taruh("Mata kuliah sudah nonaktif di SIPORTO", sekali(kls.filter((k) => !k.mk_aktif)), (k) => `${k.nama} (${lembar(k)})`);
      const R = rekap(), punya = (d) => R.has(d.id);
      taruh("Punya beban, tetapi statusnya di Pengguna & Akses bukan Aktif", D.dosen.filter((d) => !["Aktif", "Pensiun"].includes(d.status) && punya(d)), (d) => `${d.nama}: ${d.status}`);
      taruh("Dosen aktif tanpa beban mengajar", D.dosen.filter((d) => d.status === "Aktif" && !punya(d)), (d) => d.nama);
      taruh("Hanya terisi di baris dosen luar (tidak menambah beban dosen mana pun)", kls.filter((k) => k.luar && !D.isi.get(k.id).size), nm);
      return out;
    }
    function kartuPeriksa() {
      const xs = periksa(); if (!xs.length) return null;
      return h("details", { class: "card eks-card bm-periksa" },
        h("summary", null, h("b", { text: "Perlu diperiksa" }), h("span", { class: "badge warn", text: `${xs.length} hal` })),
        xs.map((x) => h("div", { class: "bm-periksa-grup" }, h("h4", { text: `${x.judul} (${x.xs.length})` }),
          h("ul", null, x.xs.map((y) => h("li", null, x.teks(y), x.aksi ? btn(x.aksi[0], "btn-ghost btn-sm", async (e) => {
            e.target.disabled = true;
            try { if (await tuntaskan()) { await x.aksi[1](y); await segarkanData(); toast(`${y.nama} sekarang mengikuti SIPORTO.`, "ok"); const el = akar.querySelector(".bm-periksa"); if (el) el.open = true; } }
            catch (err) { toast(pesanError(err), "bad"); }
          }) : null))))));
    }

    /* ============================================================ 3. SETAHUN */
    function tampilSetahun() {
      const th = D.semester.slice(0, 4), S = [`${th}-1`, `${th}-2`], ada = S.map(adaMatriks), R = S.map((x, i) => (ada[i] ? rekap(x) : null));
      const v = (i, id, daftar) => (R[i] ? jumlah((R[i].get(id) || {}).program, daftar) : null);
      const rerata = (a, b) => (a === null || b === null ? null : (a + b) / 2);
      const baris = (d) => { const s = [v(0, d.id, SARJANA), v(1, d.id, SARJANA)], a = [v(0, d.id, SEMUA), v(1, d.id, SEMUA)]; return [s[0], s[1], rerata(...s), a[0], a[1], rerata(...a)]; };
      const beban2 = (d) => { const b = baris(d); return b[5] ?? (b[3] || 0) + (b[4] || 0); };
      const tetap = D.dosen.filter((d) => aktifOnly(d) && (d.status === "Aktif" || beban2(d) > 0)), purna = D.dosen.filter((d) => !aktifOnly(d) && beban2(d) > 0);
      const urut = urutkanDosen(tetap, beban2);
      const td = (x, i) => h("td", { class: "num" + (i % 3 === 2 ? " bm-total" : "") + (x ? "" : " bm-nihil") + (i === 3 ? " bm-grup" : ""), text: x === null ? "" : strip(x) });
      const tr = (d, no) => h("tr", { class: "click", tabindex: 0, on: { click: () => dialogRincian(d.id), keydown: (e) => e.key === "Enter" && dialogRincian(d.id) } },
        h("td", { class: "num bm-nomor", text: no || "" }), h("td", { class: "bm-kol-nama", title: d.gelar }, h("b", { text: d.nama }), d.kode ? h("span", { class: "muted small", text: " " + d.kode }) : null), baris(d).map(td));
      const semuaBaris = tetap.map(baris), rata = [0, 1, 2, 3, 4, 5].map((i) => (semuaBaris.some((b) => b[i] === null) || !tetap.length ? null : semuaBaris.reduce((a, b) => a + b[i], 0) / tetap.length));
      const kurang = S.filter((_, i) => !ada[i]);
      return h("div", null,
        kurang.length ? h("div", { class: "notice info" }, h("span", { text: `Matriks ${kurang.map(labelSem).join(" dan ")} belum ada, jadi rerata setahun belum bisa dihitung.` }),
          btn(`Buat ${labelSem(kurang[0])}`, "btn-outline btn-sm", () => dialogSemesterBaru(kurang[0]))) : null,
        h("section", { class: "card eks-card" },
          h("div", { class: "eks-card-head" }, h("div", null, h("h3", { text: `Beban mengajar tahun akademik ${th}/${+th + 1}` }), h("p", { class: "muted small", text: "SKS per semester dan reratanya. Sarjana = S1 Reguler + IUP; semua prodi ditambah S2, S2 MBR, dan S3." })),
            h("div", { class: "actions" }, pilUrut(gambar))),
          h("div", { class: "table-wrap" }, h("table", { class: "data eks-data bm-rekap" },
            h("thead", null, h("tr", null, h("th", { rowspan: 2, class: "num", text: "No" }), h("th", { rowspan: 2, text: "Dosen" }), h("th", { colspan: 3, class: "bm-grup", text: "Sarjana" }), h("th", { colspan: 3, class: "bm-grup", text: "Semua prodi" })),
              h("tr", null, [0, 1].flatMap((g) => ["Gasal", "Genap", "Rerata"].map((x, i) => h("th", { class: "num" + (g && !i ? " bm-grup" : ""), text: x }))))),
            h("tbody", null, urut.map((d, i) => tr(d, i + 1)), h("tr", { class: "bm-jml" }, h("td"), h("td", { text: `Rata-rata ${tetap.length} dosen tetap` }), rata.map(td)),
              purna.length ? h("tr", { class: "bm-seksi" }, h("td", { colspan: 8, text: "Purna tugas yang diperbantukan" })) : null, purna.map((d) => tr(d)))))));
    }

    /* ============================================================ dialog */
    function bukaDialog({ eyebrow, judul, isi, kaki, lebar }) {
      const dlg = document.getElementById("dialog"), tutup = () => { dlg.classList.remove("dlg-lebar"); dlg.close(); };
      if (dlg.open) dlg.close();
      dlg.classList.toggle("dlg-lebar", !!lebar);
      dlg.replaceChildren(h("div", { class: "dlg-body" }, h("div", null, eyebrow ? h("p", { class: "eyebrow", text: eyebrow }) : null, h("h2", { text: judul })), isi), h("div", { class: "dlg-foot" }, kaki(tutup)));
      dlg.oncancel = () => dlg.classList.remove("dlg-lebar");
      dlg.showModal();
      return tutup;
    }
    const isianForm = (label, el, hint) => h("div", { class: "field" }, h("label", { text: label }), el, hint ? h("span", { class: "hint", text: hint }) : null);
    const input = (nilaiA, lain) => h("input", { class: "input", value: nilaiA ?? "", autocomplete: "off", ...(lain || {}) });
    /** Tutup dialog yang terbuka lalu minta konfirmasi. */
    function konfirmasi(opsi) { const dlg = document.getElementById("dialog"); dlg.classList.remove("dlg-lebar"); if (dlg.open) dlg.close(); return dialog(opsi); }
    /** Jalankan tindakan tombol dialog: tuntaskan simpanan sel, kunci tombol, tampilkan galat. */
    async function jalankan(tombol, fn) {
      tombol.disabled = true;
      try { if (await tuntaskan()) await fn(); } catch (e) { toast(pesanError(e), "bad"); } finally { tombol.disabled = false; }
    }

    /** Rincian beban satu dosen: tiap kelas beserta rumusnya. */
    function dialogRincian(id) {
      const d = D.dosenMap.get(id), r = rekap().get(id) || { rinci: [], program: {}, kelas: {} };
      const xs = r.rinci.slice().sort((a, b) => buatLembar(a.k.program, a.k.ke).urut - buatLembar(b.k.program, b.k.ke).urut || a.k.urutan - b.k.urutan || a.k.kelas.localeCompare(b.k.kelas));
      const perProg = PROGRAM.filter((p) => r.program[p.id]).map((p) => `${p.nama} ${des2(r.program[p.id])}`).join(" · ");
      bukaDialog({ eyebrow: `Beban mengajar · ${semAktif().label}`, judul: d.gelar, lebar: true,
        isi: h("div", { class: "bm-rinci" }, h("p", null, h("b", { text: `${des2(jumlah(r.program, SEMUA))} SKS` }), h("span", { class: "muted", text: xs.length ? ` dari ${ringkas(jumlah(r.kelas, SEMUA))} kelas. ${perProg}` : " · belum ada pembagian kelas" })),
          xs.length ? h("div", { class: "table-wrap" }, h("table", { class: "data eks-data" },
            h("thead", null, h("tr", null, ["Lembar", "Mata kuliah", "Kelas", "Isian", "SKS", "Jml. kelas", "Pengampu", "Beban"].map((t, i) => h("th", { class: i > 2 ? "num" : "", text: t })))),
            h("tbody", null, xs.map((x) => h("tr", null, h("td", { class: "nowrap", text: buatLembar(x.k.program, x.k.ke).pendek }), h("td", null, x.k.nama, h("div", { class: "muted small", text: x.k.kode })), h("td", { text: x.k.kelas }),
              h("td", { class: "num", text: tulis(x.v) }), h("td", { class: "num", text: ringkas(sksOf(x.k)) }), h("td", { class: "num", text: x.k.n }), h("td", { class: "num", text: ringkas(x.n) }), h("td", { class: "num bm-total", text: des2(x.b) }))),
              h("tr", { class: "bm-jml" }, h("td", { colspan: 7, text: "Jumlah" }), h("td", { class: "num bm-total", text: des2(jumlah(r.program, SEMUA)) }))))) : null,
          xs.length ? h("p", { class: "muted small", text: "Beban = jumlah kelas × isian × SKS ÷ jumlah pengampu." }) : null),
        kaki: (tutup) => [btn("Tutup", "btn-primary", tutup)] });
    }

    /** Atur satu mata kuliah di lembar ini: SKS, sifat, kelas-kelasnya, dosen luar, urutan, hapus. fokus = label isian yang langsung dipilih. */
    async function dialogMk(l, g, fokus) {
      if (!(await tuntaskan())) return;
      const k0 = g.kelas[0], asal = k0.sks === null ? "belum diisi" : `${k0.sks} SKS`;
      const fSks = input(String(sksOf(k0)).replace(".", ","), { inputmode: "decimal", "aria-label": "SKS" });
      const fSifat = h("select", { class: "input", "aria-label": "Sifat" }, h("option", { value: "", text: "Belum diisi" }), Object.entries(SIFAT).map(([v, t]) => h("option", { value: v, text: `${v} (${t})`, selected: sifatOf(k0) === v })));
      const brs = g.kelas.map((k) => ({ k,
        kelas: input(k.kelas, { maxlength: 5, "aria-label": `Label kelas ${k.kelas}` }), n: input(k.n, { inputmode: "numeric", "aria-label": `Jumlah kelas ${k.kelas}` }),
        luar: input(tulis(k.luar), { placeholder: "–", "aria-label": `Dosen luar kelas ${k.kelas}` }), luar_dari: input(k.luar_dari, { placeholder: "mis. FMIPA", maxlength: 120, "aria-label": `Asal dosen luar kelas ${k.kelas}` }),
        catatan: input(k.catatan, { maxlength: 500, "aria-label": `Catatan kelas ${k.kelas}` }) }));
      const semuaMk = perMk(l.kolom), posisi = semuaMk.findIndex((x) => x.mk_id === g.mk_id);
      const hapus = (k) => async (e) => {
        const isiAda = D.isi.get(k.id).size, tombol = e.target;
        const ok = await konfirmasi({ title: `Hapus ${k.nama} kelas ${k.kelas}?`, ok: "Hapus kelas", danger: true, body: isiAda ? `${isiAda} isian dosen di kelas ini ikut terhapus. Tidak bisa diurungkan.` : "Kelas ini belum berisi dosen." });
        if (!ok) return dialogMk(l, g);
        await jalankan(tombol, async () => { await q(SP().rpc("bm_hapus_kelas", { p_id: k.id })); sel = null; await segarkanData(); toast("Kelas dihapus.", "ok"); });
      };
      const geser = (arah) => async (e) => jalankan(e.target, async () => {
        const xs = semuaMk.slice(); xs.splice(posisi + arah, 0, xs.splice(posisi, 1)[0]);
        await q(SP().rpc("bm_urutkan", { p_semester: D.semester, p_ids: xs.flatMap((x) => x.kelas.map((k) => k.id)) }));
        await segarkanData(); const lb = daftarLembar().find((x) => x.key === l.key); dialogMk(lb, perMk(lb.kolom).find((x) => x.mk_id === g.mk_id));
      });
      const tambahKelas = async (e) => jalankan(e.target, async () => {
        const ada = new Set(g.kelas.map((k) => k.kelas)); let baru = l.program === "IUP" ? "IUP2" : "A";
        for (let i = 0; ada.has(baru) && i < 26; i++) baru = l.program === "IUP" ? `IUP${i + 2}` : String.fromCharCode(65 + i);
        await q(SP().rpc("bm_tambah_kelas", { p_semester: D.semester, p_program: l.program, p_ke: l.ke, p_mk: [g.mk_id], p_kelas: [baru], p_pengampu: false }));
        await segarkanData(); const lb = daftarLembar().find((x) => x.key === l.key); dialogMk(lb, perMk(lb.kolom).find((x) => x.mk_id === g.mk_id));
        toast(`Kelas ${baru} ditambahkan.`, "ok");
      });
      const simpanMk = (tutup) => async (e) => jalankan(e.target, async () => {
        const kirim = [];
        const mk = {}; if (fSks.value.trim().replace(",", ".") !== String(sksOf(k0))) mk.sks = fSks.value.trim(); if (fSifat.value !== sifatOf(k0)) mk.sifat = fSifat.value;
        if (Object.keys(mk).length) kirim.push([k0.id, mk]);
        for (const b of brs) {
          const p = {}, teks = (f) => b[f].value.trim();
          const luar = rapikan(teks("luar")); if (luar.galat) { b.luar.focus(); throw new Error(luar.galat); }
          if (teks("kelas").toUpperCase() !== b.k.kelas) p.kelas = teks("kelas"); if (teks("n") !== String(b.k.n)) p.n = teks("n");
          if (luar.v !== (b.k.luar || null)) p.luar = luar.v || ""; if (teks("luar_dari") !== (b.k.luar_dari || "")) p.luar_dari = teks("luar_dari"); if (teks("catatan") !== (b.k.catatan || "")) p.catatan = teks("catatan");
          if (Object.keys(p).length) kirim.push([b.k.id, p]);
        }
        try { for (const [id, p] of kirim) await q(SP().rpc("bm_ubah_kelas", { p_id: id, p })); }
        catch (err) { await segarkanData(); throw err; }
        tutup(); if (kirim.length) { await segarkanData(); toast("Pengaturan mata kuliah tersimpan.", "ok"); }
      });
      bukaDialog({ eyebrow: `${l.judul} · ${g.kode}`, judul: g.nama, lebar: true,
        isi: h("div", { class: "bm-form" },
          h("div", { class: "form-grid" }, isianForm("SKS", fSks, `Di SIPORTO: ${asal}. Berlaku untuk semua kelas mata kuliah ini di lembar ini.`), isianForm("Sifat", fSifat, `Di SIPORTO: ${k0.sifat ? `${k0.sifat} (${SIFAT[k0.sifat]})` : "belum diisi"}.`)),
          h("div", { class: "table-wrap" }, h("table", { class: "data bm-tabel-kelas" }, h("thead", null, h("tr", null, ["Kelas", "Jumlah kelas", "Dosen luar", "Asal dosen luar", "Catatan", ""].map((t) => h("th", { text: t })))),
            h("tbody", null, brs.map((b) => h("tr", null, [b.kelas, b.n, b.luar, b.luar_dari, b.catatan].map((x) => h("td", null, x)), h("td", null, btn("Hapus", "btn-danger btn-sm", hapus(b.k)))))))),
          h("p", { class: "hint", text: "Jumlah kelas lebih dari 1 bila satu kolom mewakili beberapa kelas paralel dengan pengampu yang sama. Dosen luar = jumlah dosen yang diminta dari luar departemen." }),
          h("div", { class: "actions" }, btn("Tambah kelas", "btn-outline btn-sm", tambahKelas), posisi > 0 ? btn("Geser ke kiri", "btn-ghost btn-sm", geser(-1)) : null, posisi < semuaMk.length - 1 ? btn("Geser ke kanan", "btn-ghost btn-sm", geser(1)) : null)),
        kaki: (tutup) => [btn("Batal", "btn-outline", tutup), btn("Simpan", "btn-primary", simpanMk(tutup))] });
      const el = fokus && document.querySelector(`#dialog [aria-label="${fokus}"]`);
      if (el) { el.focus(); if (el.select) el.select(); }
    }

    /** Tambah mata kuliah dari katalog SIPORTO ke satu lembar. */
    async function dialogTambah(l) {
      if (!(await tuntaskan())) return;
      let kat;
      try { kat = await q(SP().rpc("bm_katalog", { p_program: l.program, p_semester: D.semester })); } catch (e) { return toast(pesanError(e), "bad"); }
      const kur = [...new Map(kat.map((m) => [m.kurikulum, m.tahun])).entries()].sort((a, b) => b[1] - a[1]).map(([id]) => id);
      const adaKe = l.ke && kat.some((m) => m.kurikulum === kur[0] && m.ke === l.ke), adaTawar = kat.some((m) => m.tawar);
      const f = { cari: "", kur: kur[0] || "", ke: adaKe ? String(l.ke) : "", tawar: false }, pilihan = new Set(), sudah = new Set(l.kolom.map((k) => k.mk_id));
      const tbody = h("tbody"), info = h("p", { class: "muted small" }), semua = h("input", { type: "checkbox", "aria-label": "Pilih semua yang tampil" });
      const fKelas = input(prog(l.program).kelas, { "aria-label": "Kelas" }), fIsi = h("input", { type: "checkbox", checked: adaTawar });
      const okBtn = btn("Tambahkan", "btn-primary", null);
      const tampak = () => kat.filter((m) => (!f.kur || m.kurikulum === f.kur) && (!f.ke || String(m.ke || "") === f.ke) && (!f.tawar || m.tawar) && (!f.cari || `${m.kode} ${m.nama}`.toLowerCase().includes(f.cari)));
      const gambarT = () => {
        const xs = tampak();
        tbody.replaceChildren(...(xs.length ? xs.map((m) => {
          const cb = h("input", { type: "checkbox", checked: pilihan.has(m.id), "aria-label": `Pilih ${m.nama}`, on: { change: () => { cb.checked ? pilihan.add(m.id) : pilihan.delete(m.id); hitungT(); } } });
          return h("tr", { class: "click", on: { click: (e) => { if (e.target !== cb) { cb.checked = !cb.checked; cb.dispatchEvent(new Event("change")); } } } }, h("td", null, cb), h("td", { class: "nowrap small", text: m.kode }),
            h("td", null, h("b", { text: m.nama }), sudah.has(m.id) ? h("span", { class: "badge dim bm-kiri", text: "sudah ada" }) : null), h("td", { class: "num", text: m.sks ?? "–" }), h("td", { class: "num", text: m.ke ?? "–" }), h("td", { text: m.sifat || "–" }),
            h("td", { class: "small", text: m.tawar ? (m.pengampu.length ? m.pengampu.join(", ") : "tanpa pengampu") : "–" }));
        }) : [h("tr", null, h("td", { colspan: 7, class: "muted", text: "Tidak ada mata kuliah yang cocok." }))]));
        hitungT();
      };
      const hitungT = () => {
        const xs = tampak(), n = pilihan.size;
        semua.checked = xs.length > 0 && xs.every((m) => pilihan.has(m.id)); semua.indeterminate = !semua.checked && xs.some((m) => pilihan.has(m.id));
        okBtn.disabled = !n; okBtn.textContent = n ? `Tambahkan ${n} mata kuliah` : "Tambahkan"; info.textContent = `${xs.length} mata kuliah tampil`;
      };
      semua.addEventListener("change", () => { tampak().forEach((m) => (semua.checked ? pilihan.add(m.id) : pilihan.delete(m.id))); gambarT(); });
      const keAda = [...new Set(kat.map((m) => m.ke).filter(Boolean))].sort((a, b) => a - b);
      const tutup = bukaDialog({ eyebrow: `${labelSem(D.semester)} · ${l.judul}`, judul: "Tambah mata kuliah dari SIPORTO", lebar: true,
        isi: h("div", { class: "bm-form" },
          h("div", { class: "toolbar" }, h("input", { class: "input grow", type: "search", placeholder: "Cari kode atau nama…", "aria-label": "Cari mata kuliah", on: { input: (e) => { f.cari = e.target.value.trim().toLowerCase(); gambarT(); } } }),
            kur.length > 1 ? pilih(f.kur, [...kur.map((x) => [x, `Kurikulum ${x.split("-")[1]}`]), ["", "Semua kurikulum"]], (v) => { f.kur = v; gambarT(); }, "Kurikulum") : null,
            keAda.length ? pilih(f.ke, [["", "Semua semester"], ...keAda.map((x) => [String(x), `Semester ${x}`])], (v) => { f.ke = v; gambarT(); }, "Semester kurikulum") : null,
            adaTawar ? h("label", { class: "eks-cek" }, h("input", { type: "checkbox", on: { change: (e) => { f.tawar = e.target.checked; gambarT(); } } }), ` Hanya yang ditawarkan ${labelSem(D.semester)}`) : null),
          h("div", { class: "table-wrap bm-pilih-mk" }, h("table", { class: "data" }, h("thead", null, h("tr", null, h("th", null, semua), ["Kode", "Mata kuliah", "SKS", "Smt", "Sifat", "Pengampu di SIPORTO"].map((t, i) => h("th", { class: i === 2 || i === 3 ? "num" : "", text: t })))), tbody)), info,
          h("div", { class: "form-grid" }, isianForm("Kelas", fKelas, "Pisahkan dengan koma; tiap kelas menjadi satu kolom."),
            adaTawar ? h("div", { class: "field" }, h("label", { class: "cek" }, fIsi, h("span", { text: "Isi angka 1 untuk pengampu yang tercatat di SIPORTO" }))) : null),
          h("p", { class: "hint" }, "Mata kuliah belum ada? Tambahkan di ", h("a", { href: "../siporto/", text: "SIPORTO → Kelola → Mata kuliah" }), ", lalu buka lagi dialog ini.")),
        kaki: (t) => [btn("Batal", "btn-outline", t), okBtn] });
      okBtn.onclick = () => jalankan(okBtn, async () => {
        const kelas = [...new Set(fKelas.value.split(/[,;\s]+/).map((x) => x.trim().toUpperCase()).filter(Boolean))];
        if (!kelas.length || kelas.some((x) => !/^[A-Z0-9]{1,5}$/.test(x))) { fKelas.focus(); throw new Error("Tulis label kelas, misalnya A, B."); }
        const urut = kat.filter((m) => pilihan.has(m.id)).sort((a, b) => a.kode.localeCompare(b.kode)).map((m) => m.id);
        const r = await q(SP().rpc("bm_tambah_kelas", { p_semester: D.semester, p_program: l.program, p_ke: l.ke, p_mk: urut, p_kelas: kelas, p_pengampu: adaTawar && fIsi.checked }));
        tutup(); await segarkanData();
        toast(`${r.ditambah} kelas ditambahkan${r.dilewati ? `, ${r.dilewati} sudah ada` : ""}${r.isi ? `, ${r.isi} isian pengampu dari SIPORTO` : ""}.`, "ok");
      }).then(() => { okBtn.disabled = !pilihan.size; });
      gambarT();
    }

    /** Matriks semester baru: menyalin semester lain atau mulai kosong. */
    async function dialogSemesterBaru(kode) {
      if (D.semester && !(await tuntaskan())) return;
      const terbaru = D.daftar[0] && D.daftar[0].kode, th0 = +(terbaru || D.semester_siporto || `${new Date().getFullYear()}-1`).slice(0, 4);
      let awal = kode || (terbaru ? semBerikut(terbaru) : D.semester_siporto || `${th0}-1`);
      while (adaMatriks(awal)) awal = semBerikut(awal);
      const fTh = h("select", { class: "input", "aria-label": "Tahun akademik" }, [...new Set([+awal.slice(0, 4), th0 - 1, th0, th0 + 1, th0 + 2])].sort().map((t) => h("option", { value: t, text: `${t}/${t + 1}`, selected: String(t) === awal.slice(0, 4) })));
      const fG = h("select", { class: "input", "aria-label": "Semester" }, [["1", "Gasal"], ["2", "Genap"]].map(([v, t]) => h("option", { value: v, text: t, selected: awal.endsWith(v) })));
      const fSalin = h("select", { class: "input", "aria-label": "Isi awal" }), fIsi = h("input", { type: "checkbox", checked: true }), lblIsi = h("label", { class: "cek" }, fIsi, h("span", { text: "Sertakan pembagian dosennya" }));
      const isiSalin = () => {   // semester sejenis (Gasal ke Gasal) didahulukan dan jadi bawaan
        const g = fG.value, xs = D.daftar.slice().sort((a, b) => (b.kode.endsWith(g) - a.kode.endsWith(g)) || b.kode.localeCompare(a.kode));
        fSalin.replaceChildren(...xs.map((s) => h("option", { value: s.kode, text: `Salin dari ${s.label}` })), h("option", { value: "", text: "Mulai kosong" }));
        fSalin.value = xs[0] && xs[0].kode.endsWith(g) ? xs[0].kode : ""; lblIsi.hidden = !fSalin.value;
      };
      fG.addEventListener("change", isiSalin); fSalin.addEventListener("change", () => { lblIsi.hidden = !fSalin.value; }); isiSalin();
      bukaDialog({ judul: "Matriks semester baru",
        isi: h("div", { class: "bm-form" }, h("div", { class: "form-grid" }, isianForm("Tahun akademik", fTh), isianForm("Semester", fG)), isianForm("Isi awal", fSalin, "Salinan membawa mata kuliah, kelas, SKS, dan dosen luar. Semester asal tidak berubah."), lblIsi),
        kaki: (tutup) => [btn("Batal", "btn-outline", tutup), btn("Buat matriks", "btn-primary", (e) => jalankan(e.target, async () => {
          const baru = `${fTh.value}-${fG.value}`;
          const r = await q(SP().rpc("bm_buat_semester", { p_kode: baru, p_salin: fSalin.value || null, p_isi: fIsi.checked }));
          tutup(); st.tampilan = "matriks"; ubah = !r.kelas; sel = null; riwayat.length = 0; await muat(baru);
          toast(r.kelas ? `${labelSem(baru)} dibuat dengan ${r.kelas} kelas.` : `${labelSem(baru)} dibuat. Tambahkan mata kuliahnya.`, "ok");
        }))] });
    }

    function dialogPengaturan() {
      const s = semAktif(), fN = input(String(Number(s.sks_normal)).replace(".", ","), { inputmode: "decimal", disabled: s.dikunci, "aria-label": "Beban normal" });
      const fC = h("textarea", { class: "input", rows: 3, maxlength: 1000, disabled: s.dikunci, "aria-label": "Catatan", text: s.catatan || "" });
      const atur = (p) => q(SP().rpc("bm_atur_semester", { p_kode: s.kode, p }));
      const kunci = (tutup) => (e) => jalankan(e.target, async () => { await atur({ dikunci: !s.dikunci }); tutup(); await segarkanData(); toast(s.dikunci ? "Kunci dibuka. Matriks bisa diubah lagi." : "Matriks dikunci.", "ok"); });
      const hapus = async (e) => {
        const tombol = e.target, ok = await konfirmasi({ title: `Hapus matriks ${s.label}?`, ok: "Hapus matriks", danger: true, body: `${s.kelas} kelas dan seluruh pembagian dosennya akan terhapus. Tidak bisa diurungkan.` });
        if (ok) await jalankan(tombol, async () => { await q(SP().rpc("bm_hapus_semester", { p_kode: s.kode })); ubah = false; sel = null; riwayat.length = 0; await muat(""); toast(`Matriks ${s.label} dihapus.`, "ok"); });
      };
      bukaDialog({ eyebrow: s.label, judul: "Pengaturan matriks",
        isi: h("div", { class: "bm-form" }, isianForm("Beban normal per dosen (SKS)", fN, "Dipakai untuk menghitung kelebihan mengajar: jumlah dosen aktif × beban normal."), isianForm("Catatan", fC),
          h("div", { class: "actions" }, h("span", { class: "small muted", text: s.dikunci ? "Matriks dikunci, tidak bisa diubah." : "Kunci setelah pembagian disepakati agar tidak berubah tanpa sengaja." }))),
        kaki: (tutup) => [s.dikunci ? null : btn("Hapus", "btn-danger", hapus), btn(s.dikunci ? "Buka kunci" : "Kunci matriks", "btn-outline", kunci(tutup)),
          s.dikunci ? btn("Tutup", "btn-primary", tutup) : btn("Simpan", "btn-primary", (e) => jalankan(e.target, async () => { await atur({ sks_normal: fN.value.trim().replace(",", "."), catatan: fC.value }); tutup(); await segarkanData(); toast("Pengaturan tersimpan.", "ok"); }))] });
    }

    /* ============================================================ unduh Excel */
    function muatSkrip(src) {
      return new Promise((ok, gagal) => { if (window.BebanMengajarXlsx) return ok(); const el = h("script", { src }); el.onload = ok; el.onerror = () => { el.remove(); gagal(new Error("Modul Excel gagal dimuat. Periksa koneksi, lalu coba lagi.")); }; document.head.append(el); });
    }
    async function unduhExcel(e) {
      const tombol = e.target;
      await jalankan(tombol, async () => {
        await muatSkrip("js/beban-mengajar-xlsx.js");
        const lain = pasangan(D.semester), Rl = adaMatriks(lain) ? rekap(lain) : null, R = rekap();
        const punya = (id) => R.has(id) || (Rl && Rl.has(id));
        const dosen = D.dosen.filter((d) => d.status === "Aktif" || punya(d.id));
        const blob = window.BebanMengajarXlsx.buat({
          semester: D.semester, label: semAktif().label, labelLain: labelSem(lain), sksNormal: Number(semAktif().sks_normal), nAktif: D.dosen.filter((d) => d.status === "Aktif").length,
          dosen: dosen.map((d) => ({ id: d.id, nama: d.gelar, purna: d.status === "Pensiun", hitung: d.status !== "Pensiun" && (d.status === "Aktif" || R.has(d.id)) })),
          lembar: daftarLembar().filter((l) => l.kolom.length).map((l) => ({ nama: l.pendek, judul: l.judul, program: l.program, ke: l.ke,
            kolom: perMk(l.kolom).flatMap((g) => g.kelas.map((k) => ({ nama: g.kelas.length > 1 ? `${k.nama} (${k.kelas})` : k.nama, sifat: sifatOf(k), sks: sksOf(k), n: k.n, luar: k.luar, isi: D.isi.get(k.id),
              ket: [k.luar && k.luar_dari ? `dosen luar dari ${k.luar_dari}` : "", k.catatan || ""].filter(Boolean).join("; ") }))) })),
          lain: Rl ? Object.fromEntries(dosen.map((d) => { const p = (Rl.get(d.id) || {}).program; return [d.id, [jumlah(p, SARJANA), jumlah(p, SEMUA)]]; })) : null,
        });
        const a = h("a", { href: URL.createObjectURL(blob), download: `Pembagian Beban Mengajar ${semAktif().label.replace("/", "-")}.xlsx` });
        document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
      });
    }

    /* ============================================================ antarmuka untuk sipintas-eksekutif.js */
    const info = () => "Khusus superadmin · mata kuliah dari SIPORTO · dosen dari Pengguna & Akses";
    const muatUlang = async () => { if (await tuntaskan()) muat(D ? D.semester : ""); };
    return { tampil, info, muatUlang };
  };
})();
