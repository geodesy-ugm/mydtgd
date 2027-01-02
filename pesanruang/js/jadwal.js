/* ==========================================================================
   Simulasi Jadwal — kerangka halaman jadwal.html (bagian dari Pesan Ruang, MyDTGD v2.0)
   --------------------------------------------------------------------------
   Pembagian berkas:
     jadwal-aturan.js  mesin aturan (bentrok dosen/mahasiswa/ruang/kapasitas), tanpa DOM
     jadwal.js         data, rute, modal, pemilih simulasi, antrean simpan            ← berkas ini
     jadwal-data.js    langkah 1: kalender semester, impor SIPORTO, MK, kelas, dosen, ruang luar
     jadwal-atur.js    aturan jadwal (urutan prioritas, jadwal pasti FT, jam kosong, ruang prioritas) dan tabel MK yang bisa diulang
     jadwal-plot.js    langkah 2: papan jadwal (seret & letakkan)
     jadwal-ujian.js   tab ujian: papan UTS/UAS
     jadwal-terbit.js  langkah 3: final, terbitkan ke Pesan Ruang, unduh Excel (jadwal-xlsx.js)
   Semua data lewat RPC pesanruang.jd_* (khusus pengelola jadwal; ditegakkan di database, bukan di sini).
   Semua teks dari database di-escape sebelum masuk ke HTML.
   ========================================================================== */
(function () {
  "use strict";
  const U = window.PR, A = window.JadwalAturan;
  const { esc } = U;
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];

  const J = (window.Jadwal = {
    D: null,                 // data jd_data satu semester
    K: null,                 // konteks aturan (JadwalAturan.siapkan)
    ubah: false,             // boleh mengubah
    rute: { tab: "kuliah", langkah: "mk", ujian: "uts", bagian: "plot" },
    pilihan: {},             // id simulasi terpilih per jenis
    halaman: {},             // perender tiap langkah, diisi berkas lain
    $, $$,
  });
  J.PROGRAM = { S1: "S1", IUP: "IUP", S2: "S2", MBR: "S2 MBR", S3: "S3" };
  J.SIFAT = { W: "Wajib", PW: "Pilihan wajib", P: "Pilihan", U: "Universitas" };
  J.JENIS = { kuliah: "Jadwal kuliah", uts: "UTS", uas: "UAS" };

  /* ------------------------------------------------------------------ bantu */
  J.simpanLokal = (k, v) => { try { localStorage.setItem(`jadwal.${k}`, JSON.stringify(v)); } catch (_) { /* abaikan */ } };
  J.bacaLokal = (k, bawaan) => { try { const v = JSON.parse(localStorage.getItem(`jadwal.${k}`)); return v == null ? bawaan : v; } catch (_) { return bawaan; } };
  J.toast = (teks, jenis = "") => {
    const t = document.createElement("div");
    t.className = `toast ${jenis}`; t.textContent = teks;
    $("#toastZone").append(t);
    setTimeout(() => t.remove(), jenis === "bad" ? 7000 : 3600);
  };
  J.galat = (e) => {
    const m = (e && e.message) || "";
    if (/Could not find the function|PGRST202|42883/i.test(m + (e && e.code))) return "Fungsi Simulasi Jadwal di database belum lengkap. Jalankan migrasi pesanruang_jadwal (20270101000100 sampai 20270101000400) berurutan di SQL Editor Supabase.";
    return U.pesanError(e);
  };
  J.swal = (o) => Swal.fire({ confirmButtonColor: "#1b5fd1", cancelButtonText: "Batal", ...o });
  J.tanya = async (judul, teks, tombol, bahaya) => (await J.swal({ title: judul, html: teks, icon: bahaya ? "warning" : "question", showCancelButton: true, confirmButtonText: tombol, confirmButtonColor: bahaya ? "#c53030" : "#1b5fd1" })).isConfirmed;
  J.angka = (n, satuan) => `${n.toLocaleString("id-ID")} ${satuan}`;
  J.tgl = (s) => U.tglPendek(U.dariIso(s));
  J.hariTgl = (s) => `${U.HARI[U.dariIso(s).getDay()]}, ${U.tglPendek(U.dariIso(s))}`;
  J.waktu = (t) => new Date(t).toLocaleString("id-ID", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
  J.kelasWarna = (m) => (m.program === "IUP" ? "kiup" : m.program === "S2" ? "ks2" : m.program === "MBR" ? "kmbr" : m.program === "S3" ? "ks3" : !m.ke ? "k0" : m.ke <= 2 ? "k12" : m.ke <= 4 ? "k34" : m.ke <= 6 ? "k56" : "k78");
  J.kodeDosen = (ids) => ids.map((d) => A.kodeDosen(J.K, d)).join("/");

  /** Panggil RPC pengubah: tampilkan galat, kembalikan hasil atau undefined. */
  J.panggil = async (nama, args, sukses) => {
    document.body.classList.add("jd-sibuk");
    try {
      const h = await U.rpc(nama, args);
      if (sukses) J.toast(sukses, "ok");
      return h == null || h === "" ? true : h;                               // fungsi void: kosong = berhasil
    } catch (e) {
      J.toast(J.galat(e), "bad");
      return undefined;
    } finally { document.body.classList.remove("jd-sibuk"); }
  };

  /* ------------------------------------------------------------------ modal tunggal */
  let fokusAwal = null, saatTutup = null;
  J.modal = (judul, html, { sempit = false, tutup = null } = {}) => {
    if (!$("#modalUtama").classList.contains("buka")) fokusAwal = document.activeElement;
    $("#modalJudul").textContent = judul;
    $("#modalIsi").innerHTML = `<div>${html}</div>`;                       // wadah baru tiap kali, jadi pendengar dialog lama ikut hilang
    $(".modal-content", $("#modalUtama")).classList.toggle("lebar", !sempit);
    $("#modalUtama").classList.add("buka");
    document.body.classList.add("modal-open");
    saatTutup = tutup;
    const f = $("#modalIsi [autofocus]") || $("#modalUtama .close");
    setTimeout(() => f.focus({ preventScroll: true }), 30);
    return $("#modalIsi").firstElementChild;
  };
  J.tutupModal = () => {
    if (!$("#modalUtama").classList.contains("buka")) return;
    $("#modalUtama").classList.remove("buka");
    document.body.classList.remove("modal-open");
    $("#modalIsi").innerHTML = "";
    const f = saatTutup; saatTutup = null; if (f) f();
    if (fokusAwal && document.contains(fokusAwal)) fokusAwal.focus({ preventScroll: true });
  };

  /* ------------------------------------------------------------------ data */
  function susunSimulasi(s) {
    s.pos = new Map(s.posisi.map(([kelas, ke, h, slot, r, a, k]) => [`${kelas}:${ke}`, { h, s: slot, r, a, k }]));
    s.uji = new Map(s.ujian.map(([mk, t, i, r, k]) => [mk, { t, i, r, k }]));
    s.izinSet = new Set(s.izin.map((x) => x.kunci));
    delete s.posisi; delete s.ujian;
    return s;
  }
  function pasang(D) {
    J.D = D; J.ubah = D.saya.ubah;
    D.simulasi.forEach(susunSimulasi);
    J.Antre.sambung(D);
    J.K = D.semester ? A.siapkan(D) : null;
    J.unit = J.K ? A.unitUjian(J.K) : null;
    ["kuliah", "uts", "uas"].forEach((jenis) => {
      const xs = D.simulasi.filter((s) => s.jenis === jenis), lama = J.pilihan[jenis] || (D.semester && J.bacaLokal(`sim.${D.semester.kode}.${jenis}`, null));
      const s = xs.find((x) => x.id === lama) || xs.find((x) => x.final) || xs[xs.length - 1];
      J.pilihan[jenis] = s ? s.id : null;
    });
    J.hitungUlang();
  }
  /** Muat ulang dari database lalu gambar ulang. Dipakai setelah data induk (MK/kelas/ruang/semester) berubah. */
  J.muat = async (kode) => {
    await J.Antre.tuntas();
    const D = await U.rpc("jd_data", { p_semester: kode || (J.D && J.D.semester && J.D.semester.kode) || null });
    pasang(D);
    if (D.semester) J.simpanLokal("semester", D.semester.kode);
    J.gambar();
  };
  J.sim = (jenis) => J.D.simulasi.find((s) => s.id === J.pilihan[jenis]) || null;
  J.pilihSim = (jenis, id) => { J.pilihan[jenis] = id; J.simpanLokal(`sim.${J.D.semester.kode}.${jenis}`, id); J.hitungUlang(); J.gambar(); };

  /** Aturan ujian satu simulasi (sesi, batas per hari, isi ruang, masa ujian, hari libur). */
  J.aturanUjian = (s) => {
    const c = J.D.semester;
    return { ...s.pengaturan, mulai: s.jenis === "uts" ? c.uts_mulai : c.uas_mulai, selesai: s.jenis === "uts" ? c.uts_selesai : c.uas_selesai, libur: new Set(c.libur.map((l) => l.t)) };
  };
  /** Hitung ulang masalah semua simulasi yang tampil (cepat: ratusan blok < 10 ms). */
  J.hitungUlang = (hanya) => {
    if (!J.K) return;
    J.D.simulasi.forEach((s) => {
      if (hanya && s !== hanya) return;
      s.hasil = s.jenis === "kuliah" ? A.periksa(J.K, s.pos, s.izinSet) : A.periksaUjian(J.K, J.unit, s.uji, J.aturanUjian(s), s.izinSet);
      s.terpasang = s.jenis === "kuliah" ? [...s.pos.keys()].filter((k) => J.K.blok.has(k)).length : [...s.uji.keys()].filter((k) => J.unit.has(k)).length;
      s.jumlah = s.jenis === "kuliah" ? J.K.blok.size : J.unit.size;
    });
  };

  /* ------------------------------------------------------------------ antrean simpan posisi
     Perubahan dikumpulkan 0,5 detik lalu dikirim bersama per simulasi; versi simulasi mencegah dua orang saling menimpa. */
  const letak = (sim) => (sim.jenis === "kuliah" ? sim.pos : sim.uji);
  J.Antre = {
    peta: new Map(),                                                         // "<id simulasi>|<kunci>" -> [simulasi, kunci, letak | null]
    timer: 0, jalan: null, gagal: false, teks: "", buruk: false,
    catat(sim, kunci) {
      kunci.forEach((k) => this.peta.set(`${sim.id}|${k}`, [sim, k, letak(sim).get(k) || null]));
      this.status("Menyimpan…");
      clearTimeout(this.timer); this.timer = setTimeout(() => this.kirim(), 500);
    },
    baris([sim, k, p]) {
      if (sim.jenis !== "kuliah") return p ? { m: k, t: p.t, i: p.i, r: p.r, q: !!p.k } : { m: k, t: null };
      const [kelas, ke] = k.split(":");
      return p ? { k: kelas, n: Number(ke), h: p.h, s: p.s, r: p.r, a: p.a, q: !!p.k } : { k: kelas, n: Number(ke), h: null };
    },
    async kirim() {
      if (this.jalan) return this.jalan;
      if (!this.peta.size) return undefined;
      clearTimeout(this.timer);
      const sim = this.peta.values().next().value[0], isi = [...this.peta].filter(([, x]) => x[0] === sim);
      isi.forEach(([kk]) => this.peta.delete(kk));
      this.jalan = (async () => {
        try {
          sim.versi = await U.rpc(sim.jenis === "kuliah" ? "jd_simpan_posisi" : "jd_simpan_ujian", { p_simulasi: sim.id, p_versi: sim.versi, p_baris: isi.map(([, x]) => this.baris(x)) });
          sim.diubah = new Date().toISOString(); sim.pengubah = J.D.saya.nama;
          this.gagal = false; this.status(`Tersimpan ${new Date().toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" })}`);
        } catch (e) {
          if (["40001", "P0002", "55000"].includes(e.code)) {                  // diubah orang lain, kelas dihapus, atau sudah final: muat ulang
            [...this.peta.keys()].filter((kk) => kk.startsWith(`${sim.id}|`)).forEach((kk) => this.peta.delete(kk));
            this.gagal = false; this.status("");
            await J.swal({ icon: "warning", title: "Perubahan terakhir belum tersimpan", text: J.galat(e), confirmButtonText: "Muat ulang", allowOutsideClick: false });
            setTimeout(() => J.muat().catch((x) => J.toast(J.galat(x), "bad")), 0);
          } else {                                                             // jaringan: simpan di antrean, tawarkan coba lagi
            isi.forEach(([kk, x]) => { if (!this.peta.has(kk)) this.peta.set(kk, x); });
            this.gagal = true; this.status(`Belum tersimpan: ${J.galat(e)}`, true);
          }
        }
      })();
      await this.jalan; this.jalan = null;
      if (this.peta.size && !this.gagal) return this.kirim();
      return undefined;
    },
    async tuntas() { clearTimeout(this.timer); while (this.peta.size || this.jalan) { await (this.jalan || this.kirim()); if (this.gagal) break; } },
    /** Setelah data dimuat ulang: perubahan yang belum terkirim dipasang lagi ke simulasi yang baru dimuat. */
    sambung(D) {
      [...this.peta].forEach(([kk, x]) => { const s = D.simulasi.find((y) => y.id === x[0].id); if (!s || s.final) { this.peta.delete(kk); return; } x[0] = s; if (x[2]) letak(s).set(x[1], x[2]); else letak(s).delete(x[1]); });
    },
    status(teks, buruk) {
      this.teks = teks; this.buruk = !!buruk;
      $$("[data-status-simpan]").forEach((el) => { el.textContent = teks; el.classList.toggle("bad", !!buruk); });
      $$("[data-coba-lagi]").forEach((el) => { el.hidden = !buruk; });
    },
  };
  window.addEventListener("beforeunload", (e) => { if (J.Antre.peta.size || J.Antre.jalan) { e.preventDefault(); e.returnValue = ""; } });

  /* ------------------------------------------------------------------ rute & kerangka */
  function bacaHash() {
    const [tab, a, b] = location.hash.replace(/^#/, "").split("/");
    if (tab === "ujian") Object.assign(J.rute, { tab: "ujian", ujian: a === "uas" ? "uas" : "uts", bagian: b === "terbit" ? "terbit" : "plot" });
    else if (tab === "kuliah") Object.assign(J.rute, { tab: "kuliah", langkah: ["mk", "plot", "terbit"].includes(a) ? a : "mk" });
  }
  J.ke = (r) => {
    Object.assign(J.rute, r);
    const q = J.rute, h = q.tab === "ujian" ? `#ujian/${q.ujian}/${q.bagian}` : `#kuliah/${q.langkah}`;
    if (location.hash !== h) history.replaceState(null, "", h);
    J.gambar();
  };

  const LANGKAH = [["mk", "Mata kuliah & dosen"], ["plot", "Plot jadwal"], ["terbit", "Finalkan & terbitkan"]];
  const LANGKAH_UJIAN = [["plot", "Plot ujian"], ["terbit", "Finalkan & terbitkan"]];
  function ringkasLangkah(id, jenis) {
    const D = J.D, s = J.sim(jenis);
    if (id === "mk") {
      const kosong = D.kelas.filter((k) => !k.dosen.length && !k.luar).length;
      return D.mk.length ? `${D.mk.length} MK, ${D.kelas.length} kelas${kosong ? `, ${kosong} belum ada dosen` : ""}` : "Belum ada mata kuliah";
    }
    if (id === "plot") return !s ? "Belum ada simulasi" : `${s.terpasang} dari ${s.jumlah} ${jenis === "kuliah" ? "pertemuan" : "ujian"}${s.hasil.keras.length ? `, ${s.hasil.keras.length} bentrok` : s.terpasang ? ", tanpa bentrok" : ""}`;
    const f = D.simulasi.find((x) => x.jenis === jenis && x.final);
    return !f ? "Belum ada yang final" : `Final: ${f.nama}${f.terbit_at ? ", sudah terbit" : ", belum terbit"}`;
  }
  J.segarkanLangkah = () => {
    const jenis = J.rute.tab === "kuliah" ? "kuliah" : J.rute.ujian;
    $$(".jd-langkah [data-langkah]").forEach((b) => { const t = ringkasLangkah(b.dataset.langkah, jenis), k = $("small", b); k.textContent = t; k.classList.toggle("bad", /bentrok/.test(t) && !/tanpa/.test(t)); });
  };
  function htmlLangkah() {
    const ujian = J.rute.tab === "ujian", aktif = ujian ? J.rute.bagian : J.rute.langkah;
    return `<div class="jd-langkah-baris">
      ${ujian ? `<div class="jd-belah" role="group" aria-label="Jenis ujian">${["uts", "uas"].map((u) => `<button type="button" data-ujian="${u}" class="${J.rute.ujian === u ? "aktif" : ""}" aria-pressed="${J.rute.ujian === u}">${u.toUpperCase()}</button>`).join("")}</div>` : ""}
      <ol class="jd-langkah">${(ujian ? LANGKAH_UJIAN : LANGKAH).map(([id, nama], i) => `<li><button type="button" data-langkah="${id}" class="${aktif === id ? "aktif" : ""}" ${aktif === id ? 'aria-current="step"' : ""}>
        <b>${i + 1}</b><span>${nama}<small></small></span></button></li>`).join("")}</ol></div><div id="jdIsi"></div>`;
  }

  /** Gambar ulang halaman menurut rute. */
  J.gambar = () => {
    const D = J.D, isi = $("#isi");
    $("#jdAtas").hidden = false;
    $$(".jd-tab [data-tab]").forEach((b) => { const on = b.dataset.tab === J.rute.tab; b.classList.toggle("aktif", on); b.setAttribute("aria-current", on ? "page" : "false"); });
    const sel = $("#pilihSemester");
    sel.innerHTML = D.daftar.map((s) => `<option value="${esc(s.kode)}"${D.semester && s.kode === D.semester.kode ? " selected" : ""}>${esc(s.label)}</option>`).join("") + (J.ubah ? '<option value="+">Siapkan semester lain…</option>' : "");
    sel.hidden = !D.daftar.length; $("label[for=pilihSemester]").hidden = !D.daftar.length; $("#btnKalender").hidden = !D.semester; $("#btnAturan").hidden = !D.semester;
    if (J.halaman.bersih) J.halaman.bersih();
    if (!D.semester) { J.halaman.awal(isi); return; }
    isi.innerHTML = htmlLangkah();
    J.segarkanLangkah();
    const jenis = J.rute.tab === "kuliah" ? "kuliah" : J.rute.ujian, wadah = $("#jdIsi"), bagian = J.rute.tab === "kuliah" ? J.rute.langkah : J.rute.bagian;
    if (bagian === "terbit") J.halaman.terbit(wadah, jenis);
    else if (jenis === "kuliah") J.halaman[bagian](wadah);
    else J.halaman.ujian(wadah, jenis);
  };

  /* ------------------------------------------------------------------ pemilih simulasi (dipakai papan kuliah & ujian) */
  J.htmlSimulasi = (jenis) => {
    const xs = J.D.simulasi.filter((s) => s.jenis === jenis), s = J.sim(jenis);
    return `<div class="jd-sim">
      <label class="sr" for="pilihSim">Simulasi</label>
      <select id="pilihSim" ${xs.length ? "" : "hidden"}>${xs.map((x) => `<option value="${x.id}"${s && x.id === s.id ? " selected" : ""}>${esc(x.nama)}${x.final ? " (final)" : ""}</option>`).join("")}</select>
      ${J.ubah ? `<button type="button" class="btn-mini" data-sim="baru">Simulasi baru</button>
      ${s ? `<button type="button" class="btn-mini" data-sim="salin">Salin</button><button type="button" class="btn-mini" data-sim="nama">Ganti nama</button>${s.final ? "" : '<button type="button" class="btn-mini bahaya" data-sim="hapus">Hapus</button>'}` : ""}` : ""}
      ${s ? `<button type="button" class="btn-mini" data-sim="unduh" title="Unduh ${esc(s.nama)} ke Excel, juga bila belum final">Unduh Excel</button>` : ""}
      ${s && jenis === "kuliah" ? '<button type="button" class="btn-mini" data-sim="okupansi" title="Perkiraan okupansi ruang tiap simulasi">Okupansi</button>' : ""}
      ${s ? `<span class="jd-sim-kanan">${J.ubah && !s.final ? `<span class="jd-simpan${J.Antre.buruk ? " bad" : ""}" data-status-simpan role="status">${esc(J.Antre.teks || "")}</span><button type="button" class="btn-mini" data-coba-lagi ${J.Antre.buruk ? "" : "hidden"}>Simpan lagi</button>
        <button type="button" class="btn-mini" id="btnUrung" title="Urungkan (Ctrl+Z)">Urungkan</button><button type="button" class="btn-mini" id="btnUlang" title="Ulangi (Ctrl+Y)">Ulangi</button>` : ""}<button type="button" class="btn-mini jd-tombol-masalah" id="btnMasalah" aria-controls="panelMasalah"></button></span>` : ""}
    </div>${s && s.final ? `<div class="jd-pita final"><span><strong>${esc(s.nama)} sudah final.</strong> Papan dikunci agar tetap sama dengan yang diterbitkan.</span>${J.ubah ? '<button type="button" class="btn-mini" data-sim="buka">Buka kembali untuk diubah</button>' : ""}</div>` : ""}`;
  };
  const namaBaru = (jenis) => { const ada = new Set(J.D.simulasi.filter((s) => s.jenis === jenis).map((s) => s.nama.toLowerCase())); let n = 1; while (ada.has(`simulasi ${n}`)) n++; return `Simulasi ${n}`; };
  async function mintaNama(judul, isi, tombol) {
    const r = await J.swal({ title: judul, input: "text", inputValue: isi, inputAttributes: { maxlength: 80, "aria-label": "Nama simulasi" }, showCancelButton: true, confirmButtonText: tombol, inputValidator: (v) => (v.trim() ? undefined : "Nama simulasi wajib diisi.") });
    return r.isConfirmed ? r.value.trim() : null;
  }
  J.aksiSimulasi = async (aksi, jenis) => {
    const s = J.sim(jenis), kode = J.D.semester.kode;
    await J.Antre.tuntas();
    if (aksi === "unduh") { J.unduhExcel(s); return; }
    if (aksi === "okupansi") { J.halaman.okupansi(); return; }
    if (aksi === "baru" || aksi === "salin") {
      const nama = await mintaNama(aksi === "baru" ? "Simulasi baru" : `Salin ${s.nama}`, namaBaru(jenis), aksi === "baru" ? "Buat" : "Salin");
      if (!nama) return;
      const id = await J.panggil("jd_buat_simulasi", { p_semester: kode, p_jenis: jenis, p_nama: nama, p_salin: aksi === "salin" ? s.id : null }, aksi === "baru" ? `${nama} dibuat.` : `${s.nama} disalin menjadi ${nama}.`);
      if (id) { J.pilihan[jenis] = id; J.simpanLokal(`sim.${kode}.${jenis}`, id); await J.muat(); }
    } else if (aksi === "nama") {
      const nama = await mintaNama("Ganti nama simulasi", s.nama, "Simpan");
      if (nama && nama !== s.nama && await J.panggil("jd_ubah_simulasi", { p_id: s.id, p: { nama } }, "Nama simulasi diganti.")) await J.muat();
    } else if (aksi === "hapus") {
      if (await J.tanya(`Hapus ${esc(s.nama)}?`, `${s.terpasang} ${jenis === "kuliah" ? "pertemuan" : "ujian"} yang sudah diletakkan ikut terhapus. Mata kuliah, kelas, dan dosen tidak terpengaruh.`, "Hapus simulasi", true)
          && await J.panggil("jd_hapus_simulasi", { p_id: s.id }, `${s.nama} dihapus.`)) { J.pilihan[jenis] = null; await J.muat(); }
    } else if (aksi === "buka") {
      const terbit = s.terbit_at ? " Agenda yang sudah terbit di Pesan Ruang tetap ada sampai Anda menerbitkan ulang." : "";
      if (await J.tanya(`Buka kembali ${esc(s.nama)}?`, `Simulasi ini tidak lagi final dan bisa diubah.${terbit}`, "Buka kembali") && await J.panggil("jd_final", { p_simulasi: s.id, p_final: false }, `${s.nama} dibuka kembali.`)) await J.muat();
    }
  };

  /** Semua masalah yang mengenai satu kotak, urut dari yang didahulukan. */
  J.masalahKotak = (hasil, k) => [...hasil.keras, ...hasil.lunak, ...hasil.imbauan].filter((m) => A.kena(m, k));
  J.kelasMasalah = (m) => (m.keras ? "keras" : m.tk === 2 ? "lunak" : "imbau");
  /** Nilai satu letak: 4 boleh, 3 ada imbauan, 2 perhatian, 1 bentrok (0 tidak mungkin). NILAI = kelas CSS sel dan petunjuk geser. */
  J.nilai = (c) => (c.keras.length ? 1 : c.lunak.length ? 2 : c.imbauan.length ? 3 : 4);
  J.NILAI = ["larang", "larang", "hati", "imbau", "boleh"];
  /** Isi tombol penghitung masalah di papan kuliah dan ujian. */
  J.isiTombolMasalah = (el, { keras, lunak, imbauan }, buka) => {
    el.innerHTML = `<b class="${keras.length ? "bad" : "ok"}">${keras.length}</b> bentrok <b class="${lunak.length ? "warn" : ""}">${lunak.length}</b> perhatian <b class="${imbauan.length ? "info" : ""}">${imbauan.length}</b> imbauan`;
    el.setAttribute("aria-expanded", String(buka));
  };

  /* ------------------------------------------------------------------ tooltip */
  const tip = () => $("#tip");
  J.tipTampil = (html, x, y) => {
    const t = tip(); t.hidden = false; t.innerHTML = html;
    const r = t.getBoundingClientRect();
    t.style.left = `${Math.max(8, Math.min(x + 14, innerWidth - r.width - 8))}px`;
    t.style.top = `${y + 18 + r.height > innerHeight ? Math.max(8, y - r.height - 12) : y + 18}px`;
  };
  J.tipTutup = () => { tip().hidden = true; };

  /* ------------------------------------------------------------------ mulai */
  function layarPesan(judul, teks, tombol = "") {
    $("#isi").innerHTML = `<div class="jd-pesan"><h2>${esc(judul)}</h2><p>${esc(teks)}</p>${tombol || '<a class="btn-mini primer" href="./">Kembali ke Agenda Ruang</a>'}</div>`;
  }
  function profil(sesi) {
    const u = sesi.user, meta = u.user_metadata || {}, nama = (J.D && J.D.saya.nama) || meta.full_name || u.email;
    $("#userMenu").hidden = false;
    $("#userName").textContent = nama.split(" ")[0]; $("#userFull").textContent = nama; $("#userEmail").textContent = u.email;
    const url = meta.avatar_url || meta.picture, av = $("#userAvatar");
    if (url && /^https:\/\//.test(url)) av.style.backgroundImage = `url("${url.replace(/"/g, "")}")`;
    else av.textContent = nama.split(/\s+/).slice(0, 2).map((x) => x[0]).join("").toUpperCase();
    if (J.D) $("#userRoles").innerHTML = `<span class="badge gold">${J.D.saya.superadmin ? "Superadmin" : J.ubah ? "Pengelola jadwal" : "Hanya melihat"}</span>`;
  }
  function pasangKontrol() {
    $(".jd-tab").addEventListener("click", (e) => { const b = e.target.closest("[data-tab]"); if (b) J.ke({ tab: b.dataset.tab }); });
    $("#isi").addEventListener("click", (e) => {
      const l = e.target.closest("[data-langkah]"), u = e.target.closest("[data-ujian]"), s = e.target.closest("[data-sim]");
      if (l) J.ke(J.rute.tab === "kuliah" ? { langkah: l.dataset.langkah } : { bagian: l.dataset.langkah });
      else if (u) J.ke({ ujian: u.dataset.ujian });
      else if (s) J.aksiSimulasi(s.dataset.sim, J.rute.tab === "kuliah" ? "kuliah" : J.rute.ujian);
      else if (e.target.closest("[data-coba-lagi]")) { J.Antre.gagal = false; J.Antre.status("Menyimpan…"); J.Antre.kirim(); }
    });
    $("#isi").addEventListener("change", (e) => { if (e.target.id === "pilihSim") J.pilihSim(J.rute.tab === "kuliah" ? "kuliah" : J.rute.ujian, e.target.value); });
    $("#pilihSemester").addEventListener("change", async (e) => {
      if (e.target.value === "+") { e.target.value = J.D.semester.kode; J.halaman.kalender(true); return; }
      J.pilihan = {};
      try { await J.muat(e.target.value); } catch (x) { J.toast(J.galat(x), "bad"); }
    });
    $("#btnKalender").addEventListener("click", () => J.halaman.kalender(false));
    $("#btnAturan").addEventListener("click", () => J.halaman.aturan());
    $("#modalUtama").addEventListener("click", (e) => { if (e.target.closest("[data-tutup]")) J.tutupModal(); });
    document.addEventListener("keydown", (e) => { if (e.key === "Escape" && !Swal.isVisible() && $("#saranDosen").hidden) J.tutupModal(); });
    const menu = $("#userDropdown"), pemicu = $("#userTrigger");
    pemicu.addEventListener("click", (e) => { e.stopPropagation(); menu.hidden = !menu.hidden; pemicu.setAttribute("aria-expanded", String(!menu.hidden)); });
    document.addEventListener("click", (e) => { if (!menu.hidden && !menu.contains(e.target)) { menu.hidden = true; pemicu.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").addEventListener("click", async () => { await J.Antre.tuntas(); await MyDTGD.keluar(); location.href = "../"; });
    window.addEventListener("hashchange", () => { bacaHash(); if (J.D) J.gambar(); });
  }
  async function mulai() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !MyDTGD.db || !window.Swal) return layarPesan("Halaman tidak termuat lengkap", "Periksa koneksi internet lalu muat ulang halaman.");
    const sesi = await MyDTGD.wajibMasuk();
    profil(sesi); bacaHash(); pasangKontrol();
    try {
      await J.muat(J.bacaLokal("semester", null));
      profil(sesi);
    } catch (e) {
      if (e.code === "42501") layarPesan("Halaman ini khusus pengelola jadwal", `Akun ${sesi.user.email} tidak memiliki akses Simulasi Jadwal. Superadmin dapat menambahkannya di Pengguna & Akses.`);
      else layarPesan("Simulasi Jadwal belum bisa dibuka", J.galat(e));
    }
    MyDTGD.db.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.href = "../"; });
    return undefined;
  }
  if (document.readyState === "complete") mulai(); else document.addEventListener("DOMContentLoaded", mulai);   // setelah semua berkas defer
})();
